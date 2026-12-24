import AVFoundation
import AppKit
import Combine

/// Press, talk, press: the Pocket becomes the dictation app's microphone.
///
/// On the Pocket's STA: switch the default input to Pocket Mic, press the
/// dictation app's hotkey, then play the Pocket's live MP3 into Pocket Mic
/// (buffered from the press, so the first words survive while the app opens
/// its mic). On STO: let the audio drain, press the hotkey again, restore the input.
/// Hex is asked through its local API instead (`HexControl`): it records that one dictation
/// from Pocket Mic, so neither the input switch nor the hotkey is needed.
/// Only the person stops the Pocket. When a press can't be typed, it goes on as an ordinary recording and they are told.
final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, starting, listening, finishing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startedAt: Date?
    @Published private(set) var levels: [Float] = Array(repeating: 0, count: 48)
    @Published private(set) var targetApp: String?
    @Published var notice: String?
    /// Whether Hex can take a dictation; refreshed by `AppModel` while Hex is the chosen app.
    @Published var hexState: HexControl.State = .notRunning
    /// The recording on the Pocket, by its name, once the dictation app got all of it.
    var onTyped: (String) -> Void = { _ in }

    private let settings: SettingsStore
    private let ble: PocketBLE
    private var talking = false
    private var live = false
    /// The recording this dictation is, by its name.
    private var recording = ""
    /// Its first words are missing, so it stays a recording too.
    private var isCut = false
    /// The notice is about something that keeps dictation from working, so it goes when that is solved.
    private var isBlocked = false
    private var buffered: [Data] = []
    private var decoder: MP3Decoder?
    private var player: PocketMicPlayer?
    // A settings change during dictation must not strand the key we pressed.
    private var activeHotkey: (shortcut: Shortcut, style: HotkeyStyle)?
    private var startTask: Task<Void, Never>?
    private var finishing = false
    private var hexActive = false
    /// This dictation moved the Mac's input to Pocket Mic and must move it back.
    private var switchedInput = false

    private static let settleMs = 150    // let CoreAudio apply the input switch
    private static let micOpenMs = 350   // the dictation app needs a moment to open its mic
    private static let tailMs = 400      // audio still arriving after STO
    private static let notification = "dictation"
    private static let wasSending = "Your Pocket was still sending a recording when you pressed its button."
    /// Shorter ones count as a press by accident and aren't fetched (`Clutter`), and how long this one was isn't known.
    private static let isKept = "Everything you said is kept as a recording if it was longer than 4 seconds."

    init(settings: SettingsStore, ble: PocketBLE) {
        self.settings = settings
        self.ble = ble
        InputSwitch.recover(choice: settings.returnInputUID, switching: settings.switchInput)
    }

    /// True while gestures own call mode; side-button presses there aren't dictation.
    var gesturesActive: () -> Bool = { false }
    /// Whether macOS lets Open Pocket press keys.
    var isTrusted: () -> Bool = { Hotkey.isTrusted() }

    /// Where the Pocket's sound goes. Without it this Mac isn't a microphone, so a press makes an ordinary recording.
    private var microphone: AudioDeviceID? { settings.paused || settings.recordingsOnly ? nil : AudioDevices.pocketMic }

    /// What keeps dictation from working right now, if anything, and what helps.
    func blocker() -> (what: String, fix: String)? {
        if !settings.app.isChosen { return ("No dictation app is chosen yet", "Choose one in Setup to dictate.") }
        if settings.app.viaHex {
            switch hexState {
            case .notInstalled: return ("Hex isn’t installed", "Get it in Setup to dictate.")
            case .notRunning: return ("Hex isn’t open", "Open Hex to dictate.")
            case .needsMicLab: return ("Hex doesn’t let Open Pocket choose its microphone yet", "Allow that in Setup to dictate.")
            case .ready: return nil
            }
        }
        if !isTrusted() { return ("Open Pocket can’t press your hotkey yet", "Allow it under Accessibility in Setup to dictate.") }
        if settings.shortcut == nil { return ("No hotkey is set for \(settings.app.called) yet", "Set it in Setup to dictate.") }
        return nil
    }

    /// Takes the notice away once the person did what it says.
    func checkBlocker() {
        if isBlocked, blocker() == nil { (isBlocked, notice) = (false, nil) }
    }

    func finishNow() { ble.stopRecording() }

    /// Sample state for `--snapshot` renders.
    func applyPreview(listening: Bool) {
        phase = listening ? .listening : .idle
        startedAt = listening ? Date().addingTimeInterval(-6) : nil
        targetApp = listening ? "Terminal" : nil
        levels = listening ? (0..<levels.count).map { i in i < 30 ? Float(abs(sin(Double(i) * 1.7))) * 0.9 + 0.1 : 0.05 } : levels
    }

    func handle(event: String) {
        if event.hasPrefix("MCU&STA") {
            begin(String(event.dropFirst("MCU&STA&".count)))
        } else if event.hasPrefix("MCU&STO") {
            if !talking { Notifications.shared.cancel(Self.notification) }
            Task { await finish(isComplete: true) }
        } else if event == "DISCONNECTED", talking {
            Task { await finish(isComplete: false) }
        } else if event == RecorderState.missed, microphone != nil, ble.mode != .call {
            tell("Nothing was typed", "\(Self.wasSending) \(Self.isKept)")
        }
    }

    func handle(audio data: Data) {
        guard talking else { return }
        if live, let decoder { decoder.feed(data) } else { buffered.append(data) }
    }

    private func begin(_ name: String) {
        guard let mic = microphone else { return }
        if ble.mode == .call {
            if gesturesActive() { return }
            notice = "The switch is in call mode (contact mic), so this is saved as a recording, not dictated. Slide it to normal for voice."
            return
        }
        guard !talking, !finishing else {
            return onlyRecords("\(settings.app.called.startingSentence) is still busy with your last dictation, so your Pocket saves this as a recording.")
        }
        if let (what, fix) = blocker() {
            onlyRecords("\(what), so your Pocket saves this as a recording.", fix: fix)
            isBlocked = true
            return
        }
        let viaHex = settings.app.viaHex
        let shortcut = settings.shortcut
        talking = true
        live = false
        buffered = []
        (recording, isCut) = (name, ble.recorder.isLate)
        (notice, isBlocked) = (nil, false)
        phase = .starting
        startedAt = Date()
        targetApp = NSWorkspace.shared.frontmostApplication?.localizedName
        let style = settings.style
        let switching = settings.switchInput
        log.info("dictation start")
        startTask = Task { @MainActor in
            if viaHex {
                do { try await HexControl.startDictation() } catch {
                    self.abandon(error.localizedDescription)
                    return
                }
                self.hexActive = true
            } else if let shortcut {
                if switching {
                    self.switchedInput = true
                    InputSwitch.engage(mic)
                    await sleep(ms: Self.settleMs)
                }
                self.activeHotkey = (shortcut, style)
                Hotkey.begin(shortcut, style: style)
            }
            await sleep(ms: Self.micOpenMs)
            self.startPlayback(into: mic)
        }
    }

    /// The dictation app refused to start.
    @MainActor
    private func abandon(_ reason: String) {
        talking = false
        live = false
        buffered = []
        phase = .idle
        startedAt = nil
        onlyRecords("\(reason) Your Pocket saves this as a recording.")
    }

    /// The Pocket goes on, but nothing is typed. The person looks at another app, so a notification says it.
    private func onlyRecords(_ why: String, fix: String = "") {
        notice = fix.isEmpty ? why : "\(why) \(fix)"
        Notifications.shared.ask { [ble] in
            guard ble.recorder.recording else { return }
            Notifications.shared.show(Self.notification, title: "Recording, not typing", body: "\(why) Press the button again to stop.")
        }
    }

    private func startPlayback(into mic: AudioDeviceID) {
        let decoder = MP3Decoder()
        let player = PocketMicPlayer()
        decoder.onPCM = { [weak self, weak player] buffer in
            guard let self, let player else { return }
            if !player.isRunning {
                do {
                    try player.start(device: mic, format: buffer.format, reduceBoom: self.settings.reduceBoom)
                } catch {
                    self.notice = error.localizedDescription
                    return
                }
            }
            player.schedule(buffer)
            self.levels.removeFirst()
            self.levels.append(min(1, PocketMicPlayer.rms(buffer) * 6))
        }
        self.decoder = decoder
        self.player = player
        for chunk in buffered { decoder.feed(chunk) }
        buffered = []
        live = true
        phase = .listening
    }

    @MainActor
    private func finish(isComplete: Bool) async {
        guard talking, !finishing else { return }
        finishing = true
        phase = .finishing
        await sleep(ms: Self.tailMs)
        await startTask?.value
        guard talking else { finishing = false; return }   // the start was abandoned
        talking = false
        live = false
        await player?.drain(timeout: 5)
        // A player that couldn't start has left its reason.
        var failure = player?.isRunning == true ? nil : notice ?? (isCut ? Self.wasSending : "No sound arrived from your Pocket.")
        if hexActive {
            hexActive = false
            do { try await HexControl.stopDictation() } catch { failure = error.localizedDescription }
        } else {
            releaseHotkey()
        }
        await sleep(ms: 300)
        player?.stop()
        player = nil
        decoder = nil
        releaseInput()
        let began = startedAt ?? Date()
        if failure == nil {
            History.record(start: began, end: Date())
            if isComplete, !isCut { onTyped(recording) }
        }
        log.info("dictation \(failure == nil ? "sent" : "failed", privacy: .public)\(isComplete ? "" : ", disconnected", privacy: .public)")
        phase = .idle
        startedAt = nil
        levels = Array(repeating: 0, count: levels.count)
        finishing = false
        if let failure {
            if isCut {
                tell("Nothing was typed", "\(failure) \(Self.isKept)")
            } else if Date().timeIntervalSince(began) > 5 {   // a shorter one may be a press by accident
                tell("Nothing was typed", "\(failure) What you said is kept as a recording on your Pocket.")
            }
        } else if !isComplete, !ble.released {
            tell("Not typing any more", "The connection to your Pocket broke off. It keeps the rest as a recording. Press its button to stop.")
        } else if isCut {
            tell("The first words are missing", "\(Self.wasSending) \(Self.isKept)")
        }
    }

    private func tell(_ title: String, _ body: String) {
        notice = body
        Notifications.shared.ask { Notifications.shared.show(Self.notification, title: title, body: body) }
    }

    /// Moves the Mac's input back if this dictation switched it.
    func releaseInput() {
        guard switchedInput else { return }
        switchedInput = false
        InputSwitch.release(choice: settings.returnInputUID)
    }

    func releaseHotkey() {
        guard let activeHotkey else { return }
        self.activeHotkey = nil
        Hotkey.end(activeHotkey.shortcut, style: activeHotkey.style)
    }

    /// Debug: play an MP3 file through the same path in live-sized chunks, with no hotkey.
    func loopbackTest(file: URL) async -> String {
        guard let mic = AudioDevices.pocketMic else { return "Pocket Mic not installed" }
        guard let data = try? Data(contentsOf: file) else { return "cannot read \(file.path)" }
        talking = true
        startPlayback(into: mic)
        let t0 = Date()
        var i = 0
        while i < data.count {
            handle(audio: data.subdata(in: i..<min(i + 134, data.count)))
            i += 134
            await sleep(ms: 33)
        }
        let fed = Date().timeIntervalSince(t0)
        await player?.drain(timeout: 5)
        let done = Date().timeIntervalSince(t0)
        player?.stop()
        talking = false
        live = false
        phase = .idle
        return String(format: "fed %.2fs, played out at %.2fs", fed, done)
    }
}
