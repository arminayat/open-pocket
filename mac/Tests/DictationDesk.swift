import Foundation

/// A Pocket, a dictation app, Pocket Mic and a Mac that aren't there, and what happened to them.
@MainActor
final class Desk {
    let settings: SettingsStore, dictation: DictationController, device = FakeDevice(), app = FakeApp()
    var log: [String] = [], news: [String] = [], offers = 0
    /// How long it waited each time, in milliseconds.
    private(set) var pauses: [Int] = []
    var clock = Date(timeIntervalSince1970: 1_790_000_000)
    var mode = SwitchMode.normal, isLate = false, isReleased = false, ignoresStop = false, isTrusted = true, canReach = true, hasHex = true
    var front: MacApp? = MacApp(bundleID: "com.example.notes", name: "Notes")
    /// What Hex writes down; nil when it doesn't answer.
    var words: String? = ""
    private(set) var isRecording = false, copied: String?, written = Data(), lastSound = Data()
    /// How many samples all that was said has.
    private(set) var spoken = 0
    private var count = 0, decoder = MP3Decoder()
    /// What a dictation still does when its check is over needs its desk.
    private static var all: [Desk] = []

    init() {
        UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName)
        settings = SettingsStore()
        settings.choose(app: .hex)
        settings.reduceBoom = false
        dictation = DictationController(settings: settings, hooks: .init())
        var hooks = DictationController.Hooks()
        hooks.mode = { [unowned self] in mode }
        hooks.isLate = { [unowned self] in isLate }
        hooks.isReleased = { [unowned self] in isReleased }
        hooks.stopRecording = { [unowned self] in
            log.append("stop recording")
            if !ignoresStop, isRecording { press() }
        }
        hooks.hasMicrophone = { true }
        hooks.isInUse = { [unowned self] in app.isListening }
        hooks.output = device.output
        app.say = { [unowned self] in log.append($0) }
        hooks.driver = { [unowned self] settings in
            app.canCancel = settings.app.viaHex
            return app
        }
        hooks.hasHex = { [unowned self] in hasHex }
        hooks.write = { [unowned self] file in
            written = try Data(contentsOf: file)
            guard let words else { throw HexControl.Failure(message: "Hex isn’t answering.") }
            return words
        }
        hooks.isTrusted = { [unowned self] in isTrusted }
        hooks.pressReturn = { [unowned self] in log.append("return") }
        hooks.frontApp = { [unowned self] in front }
        hooks.bringToFront = { [unowned self] app in
            guard canReach else { return false }
            log.append("front \(app.name)")
            front = app
            return true
        }
        hooks.copy = { [unowned self] in copied = $0 }
        hooks.tick = { [unowned self] in log.append("tick") }
        hooks.stayAwake = { nil }
        hooks.tell = { [unowned self] title, _, offersText in
            news.append(title)
            if offersText { offers += 1 }
        }
        hooks.forgetNews = { [unowned self] in log.append("forget") }
        hooks.pause = { [unowned self] ms in
            pauses.append(ms)
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        hooks.now = { [unowned self] in clock }
        dictation.hooks = hooks
        dictation.onTyped = { [unowned self] in log.append("typed \($0)") }
        dictation.onThought = { [unowned self] in log.append("thought") }
        Self.all.append(self)
    }

    var phase: DictationController.Phase { dictation.phase }

    /// The recordings are called 1, 2, and so on.
    func press() {
        isRecording.toggle()
        if isRecording {
            (count, lastSound, decoder) = (count + 1, Data(), MP3Decoder())
            decoder.onPCM = { [unowned self] in spoken += Int($0.frameLength) }
        }
        dictation.handle(event: isRecording ? "MCU&STA&\(count)" : "MCU&STO")
    }

    /// Less than half a second of sound.
    func talk() {
        let sound = (0..<12).reduce(into: Data()) { data, _ in data += SoundChecks.frame }
        lastSound += sound
        for at in stride(from: 0, to: sound.count, by: 134) {
            let packet = sound.subdata(in: at..<min(at + 134, sound.count))
            decoder.feed(packet)
            dictation.handle(audio: packet)
        }
    }

    func dictate(seconds: TimeInterval) async {
        press()
        talk()
        clock += seconds
        press()
        await until("done") { phase == .idle }
    }
}

@MainActor
final class FakeApp: DictationDriver {
    /// How often it's asked until it listens to Pocket Mic.
    var listensAfter = 0
    var startFails: String?, stopFails: String?, stopsEarly = false, types = true, canCancel = true
    /// Its text isn't there yet.
    var isBusy = false
    var say: (String) -> Void = { _ in }
    private var asked = 0, isOn = false

    var isListening: Bool {
        guard isOn else { return false }
        asked += 1
        return asked > listensAfter
    }

    func start() async throws {
        if let startFails { throw HexControl.Failure(message: startFails) }
        (asked, isOn) = (0, true)
        say("start")
    }

    func stop() async throws {
        isOn = false
        say("stop")
        if let stopFails { throw HexControl.Failure(message: stopFails) }
        if stopsEarly { throw StoppedEarly() }
    }

    func cancel() async -> Bool {
        guard canCancel else { return false }
        if isOn { say("cancel") }
        isOn = false
        return true
    }

    nonisolated func release() { MainActor.assumeIsolated { say("release") } }

    func untilTyped() async -> Bool {
        while isBusy { try? await Task.sleep(nanoseconds: 1_000_000) }
        return types
    }
}
