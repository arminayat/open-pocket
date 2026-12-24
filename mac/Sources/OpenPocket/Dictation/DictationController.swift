import Combine
import Foundation

/// Press, talk, press: the Pocket becomes the dictation app's microphone.
///
/// At the first press the dictation app is told to listen to Pocket Mic (`DictationDriver`), and the Pocket's live sound is
/// played there from the first word on, however long the app takes to listen (`PocketMicPlayer`). At the second press the rest
/// is played, the app is told to stop, and it types. The words are the app's business. Open Pocket answers for the sound: what
/// didn't get to the app is kept, and the person is told.
///
/// Two more things can be switched on: a press right after the end sends what was typed, and two quick presses record a
/// thought. Only the person stops the Pocket, except for the recording that a press for sending begins.
/// Main thread.
final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, starting, listening, finishing }

    /// Of the newest dictation.
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startedAt: Date?
    @Published private(set) var levels = DictationController.silence
    /// Where the text goes; nil while Open Pocket itself is in front.
    @Published private(set) var targetApp: String?
    /// What the person should know about the last press.
    @Published var notice: String?
    /// The last dictation that wasn't typed.
    @Published private(set) var kept: KeptDictation?
    /// Whether Hex can take a dictation; refreshed by `AppModel` while Hex is the chosen app.
    @Published var hexState: HexControl.State = .notRunning
    /// The recording on the Pocket, by its name, that nobody needs: the dictation app got all of it, or a press sent it.
    var onTyped: (String) -> Void = { _ in }
    /// Two quick presses: the person has a thought to record.
    var onThought: () -> Void = {}

    var hooks: Hooks
    let settings: SettingsStore
    /// Takes the sound that arrives.
    private var talking: Dictation?
    /// The last one that was to be typed.
    private var last: Dictation?
    /// The one the dictation app is busy with.
    private var typing: Dictation?
    /// One after another: the next one waits, with its sound, until the dictation app is done with this one.
    private var work: Task<Void, Never>?
    /// The recording a press for sending began, by its name, until the Pocket has stopped it.
    private var extra: String?
    /// The notice is about something that keeps dictation from working, so it goes when that is solved.
    private var isBlocked = false

    /// A press this soon after the end sends. The Pocket's messages take longer than a double click.
    static let sendsWithin: TimeInterval = 2
    /// Two presses this close together at the start are for a thought. A short word, such as “yes”, takes longer.
    static let thoughtWithin: TimeInterval = 1
    /// A shorter dictation may be a press by accident, so its failure isn't worth a notification.
    private static let accident: TimeInterval = 2
    /// When the newest dictation was over.
    var endedAt: Date? { last?.ended }

    private static let silence = [Float](repeating: 0, count: 48)
    private static let wasSending = "Your Pocket was still sending a recording when you pressed its button."
    /// Shorter ones count as a press by accident and aren't fetched (`Clutter`), and how long this one was isn't known.
    private static let isKept = "Everything you said is kept as a recording if it was longer than 4 seconds."

    init(settings: SettingsStore, hooks: Hooks) { (self.settings, self.hooks) = (settings, hooks) }

    /// Only Hex can be told to type nothing after all.
    private var hasThoughts: Bool { settings.savesThoughts && settings.app.viaHex }

    /// Without Pocket Mic this Mac isn't a microphone, so a press makes an ordinary recording.
    private var isMicrophone: Bool { !settings.paused && !settings.recordingsOnly && hooks.hasMicrophone() }

    /// What keeps dictation from working right now, if anything, and what helps. A closed Hex doesn't: it's opened.
    func blocker() -> (what: String, fix: String)? {
        if !settings.app.isChosen { return ("No dictation app is chosen yet", "Choose one in Setup to dictate.") }
        if settings.app.viaHex {
            switch hexState {
            case .notInstalled: return ("Hex isn’t installed", "Get it in Setup to dictate.")
            case .needsMicLab: return ("Hex doesn’t let Open Pocket choose its microphone yet", "Allow that in Setup to dictate.")
            case .notRunning, .ready: return nil
            }
        }
        if !hooks.isTrusted() { return ("Open Pocket can’t press your hotkey yet", "Allow it under Accessibility in Setup to dictate.") }
        if settings.shortcut == nil { return ("No hotkey is set for \(settings.app.called) yet", "Set it in Setup to dictate.") }
        return nil
    }

    /// Takes the notice away once the person did what it says.
    func checkBlocker() {
        if isBlocked, blocker() == nil { (isBlocked, notice) = (false, nil) }
    }

    func finishNow() { hooks.stopRecording() }

    /// The app quits: no key stays down, and the Mac gets its microphone back.
    func quit() { typing?.driver?.release() }

    // MARK: The button

    func handle(event: String) {
        if event.hasPrefix("MCU&STA") {
            pressed(String(event.dropFirst("MCU&STA&".count)))
        } else if event.hasPrefix("MCU&STO") {
            stopped(isComplete: true)
        } else if event == "DISCONNECTED" {
            stopped(isComplete: false)
        } else if event == RecorderState.missed, isMicrophone, hooks.mode() != .call {
            tell("Nothing was typed", "\(Self.wasSending) \(Self.isKept)\(hasThoughts ? " For a thought, press twice again." : "")")
        }
    }

    func handle(audio data: Data) { talking?.hear(data) }

    /// The Pocket began a recording.
    private func pressed(_ name: String) {
        guard isMicrophone, talking?.name != name else { return }
        if hooks.mode() == .call {
            if hooks.hasGestures() { return }
            notice = "The switch is in call mode (contact mic), so this is saved as a recording, not dictated. Slide it to normal for voice."
            return
        }
        // Its end was missed.
        if talking?.ended == nil { talking?.end(at: hooks.now(), isComplete: false) }
        (talking, extra) = (nil, nil)
        if sends(name) { return }
        (notice, isBlocked) = (nil, false)
        if let (what, fix) = blocker() {
            let recording = Dictation(name: name, began: hooks.now(), isCut: hooks.isLate())
            talking = recording
            return onlyRecord(recording, "\(what).", fix: fix)
        }
        guard let driver = hooks.driver(settings) else { return }
        let player = PocketMicPlayer(reduceBoom: settings.reduceBoom, output: hooks.output)
        let new = Dictation(name: name, began: hooks.now(), isCut: hooks.isLate(), driver: driver, player: player)
        player.onLevel = { [weak self, weak new] level in
            guard let self, self.talking === new else { return }
            self.levels = self.levels.dropFirst() + [level]
        }
        (talking, last) = (new, new)
        (levels, startedAt, phase) = (Self.silence, new.began, .starting)
        if kept?.state == .copied { kept = nil }
        log.info("dictation start")
        let before = work
        work = Task { @MainActor in
            await before?.value
            await self.type(new, player, driver)
        }
    }

    /// The Pocket's recording ended, or the connection broke off and it goes on without this Mac.
    private func stopped(isComplete: Bool) {
        guard extra == nil else {
            if isComplete { extra = nil }
            return
        }
        guard let talking, talking.ended == nil else { return }
        let now = hooks.now()
        // One that is cut was longer than this Mac knows.
        let isThought = isComplete && !talking.isCut && hasThoughts && now.timeIntervalSince(talking.began) < Self.thoughtWithin
        talking.end(at: now, isComplete: isComplete, isThought: isThought)
        if last === talking, phase != .idle { phase = isThought ? .idle : .finishing }
        guard isThought else {
            Task { @MainActor in
                await hooks.pause(400)   // sound still arrives after the second press
                if self.talking === talking { self.talking = nil }
            }
            return
        }
        log.info("two presses within \(talking.seconds, privacy: .public) s")
        self.talking = nil
        Task { @MainActor in
            // The Pocket names recordings by the second they begin in, so two mustn't begin in the same one.
            await hooks.pause(1100 - Int(talking.seconds * 1000))
            if self.talking == nil { onThought() }
        }
    }

    // MARK: Typing

    /// One dictation from its first press until the dictation app has it, or until it is clear that it won't.
    @MainActor
    private func type(_ d: Dictation, _ player: PocketMicPlayer, _ driver: DictationDriver) async {
        let awake = hooks.stayAwake()
        typing = d
        defer {
            withExtendedLifetime(awake) {}
            player.stop()
            driver.release()
            typing = nil
            if last === d { (phase, startedAt, levels) = (.idle, nil, Self.silence) }
        }
        do {
            // For a thought no other app is to come to the front.
            if let app = settings.dictatesInto, hooks.frontApp()?.bundleID != app.bundleID { await untilSure(d) }
            // Two presses may be over before it is this one's turn.
            if !d.isThought, await !reachTarget() { throw Unreachable(app: settings.dictatesInto?.name ?? "") }
            if !d.isThought { try await driver.start() }
        } catch {
            d.close(isTyped: false)
            return onlyRecord(d, error.localizedDescription)
        }
        let isHeard = await untilHeard(d)
        if isHeard, !d.isThought {
            player.play()
            if d.ended == nil, last === d { phase = .listening }
        }
        await untilSilent(d)
        if d.isThought {
            _ = await driver.cancel()
            return d.close(isTyped: false)
        }

        var failure: Failure?
        if !player.hasSound { failure = .init(why: d.isCut ? Self.wasSending : "No sound arrived from your Pocket.") }
        else if !isHeard { failure = .init(title: "\(settings.app.called.startingSentence) didn’t hear your Pocket", why: unheardFix) }
        else if await !player.finish() { failure = .init(why: player.problem?.localizedDescription ?? "The sound couldn’t go to Pocket Mic.") }

        var isAway = false
        if failure == nil { isAway = await !reachTarget() }
        let front = hooks.frontApp()
        if failure != nil || isAway, await driver.cancel() {
            failure = failure ?? .init(why: Unreachable(app: settings.dictatesInto?.name ?? "").localizedDescription)
        } else {
            // In an app the person didn't choose, nothing is sent.
            d.target = isAway ? nil : front
            do { try await driver.stop() } catch {
                let title = error is StoppedEarly ? "\(settings.app.called.startingSentence) stopped early" : "Nothing was typed"
                failure = failure ?? .init(title: title, why: error.localizedDescription)
            }
        }
        await hooks.pause(300)   // the app closes its microphone before the Mac's input goes back
        log.info("dictation \(failure == nil ? "sent" : "failed", privacy: .public)\(d.isComplete ? "" : ", disconnected", privacy: .public)")
        close(d, failure)
        if failure == nil, isAway {
            tell("Typed into \(front?.name ?? "another app")", Unreachable(app: settings.dictatesInto?.name ?? "").localizedDescription)
        }
    }

    private struct Failure { var title = "Nothing was typed"; let why: String }

    private struct Unreachable: LocalizedError {
        let app: String
        var errorDescription: String? { "\(app) couldn’t be brought to the front." }
    }

    /// All of its sound has arrived.
    @MainActor
    private func untilSilent(_ d: Dictation) async {
        await d.untilEnded()
        while talking === d { await hooks.pause(20) }
    }

    /// Gives a second press its chance: two are for a thought.
    @MainActor
    private func untilSure(_ d: Dictation) async {
        var left = hasThoughts ? Self.thoughtWithin - hooks.now().timeIntervalSince(d.began) : 0
        while left > 0, d.ended == nil {
            await hooks.pause(50)
            left -= 0.05
        }
    }

    /// The text goes into whatever is in front, so the app the person chose for it has to be.
    @MainActor
    private func reachTarget() async -> Bool {
        if let app = settings.dictatesInto, await !hooks.bringToFront(app) { return false }
        targetApp = hooks.frontApp().flatMap { $0.isOpenPocket ? nil : $0.name }
        return true
    }

    /// Waits until the dictation app listens: what is played before that is lost. When it doesn't, the person is told soon
    /// and not when they are done talking.
    @MainActor
    private func untilHeard(_ d: Dictation) async -> Bool {
        await hooks.pause(250)
        var waited = 250
        while !hooks.isInUse() {
            if d.isThought || (d.ended != nil && waited >= 3000) { return false }
            if d.ended == nil, waited == 3000 {
                tell("\(settings.app.called.startingSentence) doesn’t hear your Pocket", "\(unheardFix) What you say is kept.")
            }
            await hooks.pause(50)
            waited += 50
        }
        if waited > 3000 {
            notice = nil
            hooks.forgetNews()
        }
        await hooks.pause(100)
        return true
    }

    private var unheardFix: String {
        settings.app.viaHex ? "Update Hex, or quit it and open it again."
            : "In \(settings.app.called)’s settings, set the microphone to \(settings.switchInput ? "System default" : "Pocket Mic")."
    }

    /// Tells what became of it.
    private func close(_ d: Dictation, _ failure: Failure?) {
        d.close(isTyped: failure == nil)
        if let failure { return keep(d, failure, isNews: true) }
        History.record(start: d.began, end: d.ended ?? hooks.now())
        if d.isComplete, !d.isCut { onTyped(d.name) }
        if !d.isComplete, !hooks.isReleased() {
            tell("Not typing any more", "The connection to your Pocket broke off. It keeps the rest as a recording. Press its button to stop.")
        } else if d.isCut {
            tell("The first words are missing", "\(Self.wasSending) \(Self.isKept)")
        }
    }

    // MARK: Sending

    /// Whether this press sends the last dictation instead of beginning one.
    private func sends(_ name: String) -> Bool {
        guard settings.pressAgainSends, let last, let ended = last.ended, last.isComplete, !last.isThought, !last.isSent else { return false }
        let gap = hooks.now().timeIntervalSince(ended)
        // After a failure the person tries again.
        guard gap < Self.sendsWithin, last.isTyped != false else { return false }
        // Whoever is in another app by now wants to dictate there.
        if let target = last.target, hooks.frontApp()?.bundleID != target.bundleID { return false }
        log.info("pressed again after \(gap, privacy: .public) s")
        last.isSent = true
        stop(extra: name)
        Task { @MainActor in
            // Why nothing was typed has been told already.
            if await last.untilClosed(), let driver = last.driver { await self.send(last, typedBy: driver) }
        }
        return true
    }

    @MainActor
    private func send(_ d: Dictation, typedBy driver: DictationDriver) async {
        guard await driver.untilTyped() else { return tell("Not sent", "\(settings.app.called.startingSentence) typed nothing.") }
        await hooks.pause(250)   // the app in front takes the text in
        guard hooks.isTrusted() else { return tell("Not sent", "Open Pocket isn’t allowed to press Return yet. Allow it on its Dictate page.") }
        guard let target = d.target, hooks.frontApp()?.bundleID == target.bundleID else {
            return tell("Not sent", "\((d.target ?? settings.dictatesInto)?.name ?? "The app") isn’t in front, so Open Pocket didn’t press Return.")
        }
        guard !target.isOpenPocket else { return tell("Not sent", "Open Pocket itself was in front. Click where the text should go first.") }
        hooks.pressReturn()
        hooks.tick()
    }

    /// The press for sending also began a recording, which nobody wants.
    private func stop(extra name: String) {
        extra = name
        onTyped(name)
        Task { @MainActor in
            for _ in 0..<3 where self.extra == name {
                self.hooks.stopRecording()
                await self.hooks.pause(800)
            }
            guard self.extra == name else { return }
            self.extra = nil
            self.tell("Check your Pocket", "It may still be recording. If it is, press its button to stop it.")
        }
    }

    // MARK: What wasn't typed

    /// The Pocket goes on, but nothing is typed. The person looks at another app, so a notification says it.
    private func onlyRecord(_ d: Dictation, _ why: String, fix: String = "") {
        Task { @MainActor in
            await self.untilSure(d)
            if d.isThought { return }
            let isOver = d.ended != nil
            if !isOver {
                let now = "\(why) Your Pocket saves this as a recording."
                (self.notice, self.isBlocked) = (fix.isEmpty ? now : "\(now) \(fix)", !fix.isEmpty)
                self.hooks.tell("Recording, not typing", "\(now) Press the button again to stop.", false)
                await self.untilSilent(d)
                self.hooks.forgetNews()
            }
            self.keep(d, .init(why: why), isNews: isOver)
        }
    }

    /// Its sound stays in memory, so that Hex can still make text of it. `isNews`: the person doesn't know yet.
    private func keep(_ d: Dictation, _ failure: Failure, isNews: Bool) {
        guard d.seconds > Self.accident || d.isSent || d.isCut else {
            // The button may have been pressed by accident, so only the Dictate page says why.
            if isNews, talking?.ended != nil || talking == nil { notice = "\(failure.title). \(failure.why)" }
            return
        }
        guard !d.sound.isEmpty, hooks.hasHex() else {
            if isNews { tell(failure.title, "\(failure.why) What you said is kept as a recording on your Pocket.") }
            return
        }
        kept = KeptDictation(began: d.began, seconds: d.seconds, sound: d.sound, title: failure.title, why: failure.why)
        notice = nil
        hooks.tell(failure.title, "\(failure.why) What you said is kept.", true)
    }

    /// Has Hex write down what wasn't typed, and puts it on the clipboard.
    func copyKept() {
        guard let item = kept, item.state != .writing else { return }
        kept?.state = .writing
        Task { @MainActor in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString).mp3")
            defer { try? FileManager.default.removeItem(at: file) }
            let state: KeptDictation.State
            do {
                try item.sound.write(to: file)
                let text = try await self.hooks.write(file)
                guard self.kept?.began == item.began else { return }
                if !text.isEmpty { self.hooks.copy(text) }
                state = text.isEmpty ? .failed("Hex found no words in it.") : .copied
            } catch { state = .failed(error.localizedDescription) }
            guard self.kept?.began == item.began else { return }
            self.kept?.state = state
            // Its card says so too.
            if self.hooks.frontApp()?.isOpenPocket == true { return self.hooks.forgetNews() }
            if case .failed(let why) = state { self.hooks.tell("No text", why, false) } else { self.hooks.tell("Copied", "Paste it with ⌘V.", false) }
        }
    }

    func forgetKept() {
        kept = nil
        hooks.forgetNews()
    }

    private func tell(_ title: String, _ body: String) {
        notice = body
        hooks.tell(title, body, false)
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(listening: Bool, notice: String? = nil, kept: KeptDictation? = nil, hexState: HexControl.State = .notRunning) {
        phase = listening ? .listening : .idle
        startedAt = listening ? Date().addingTimeInterval(-6) : nil
        targetApp = listening ? settings.dictatesInto?.name ?? "Terminal" : nil
        self.hexState = hexState
        levels = listening ? levels.indices.map { i in i < 30 ? Float(abs(sin(Double(i) * 1.7))) * 0.9 + 0.1 : 0.05 } : levels
        (self.notice, self.kept) = (notice, kept)
    }
}

/// What was said in a dictation that wasn't typed. It's gone when Open Pocket quits; the recording is on the Pocket too.
struct KeptDictation: Equatable {
    enum State: Equatable { case waiting, writing, copied, failed(String) }

    let began: Date
    let seconds: TimeInterval
    /// MP3
    let sound: Data
    /// What went wrong, in short.
    let title: String
    /// More about it, or what helps.
    let why: String
    var state = State.waiting
}
