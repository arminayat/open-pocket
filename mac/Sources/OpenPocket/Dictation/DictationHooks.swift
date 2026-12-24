import AppKit
import CoreAudio
import IOKit.pwr_mgt

extension DictationController {
    /// What dictation needs from the Pocket and the Mac. The checks put stand-ins here.
    struct Hooks {
        // The Pocket
        var mode: () -> SwitchMode = { .normal }
        /// The Mac joined the recording that just began in its middle.
        var isLate: () -> Bool = { false }
        /// The Mac let go of the Pocket on purpose.
        var isReleased: () -> Bool = { false }
        var stopRecording: () -> Void = {}
        /// Gestures own call mode; presses there aren't dictation.
        var hasGestures: () -> Bool = { false }

        // Pocket Mic
        var hasMicrophone: () -> Bool = { AudioDevices.pocketMic != nil }
        /// Whether an app listens to it. Asked before anything is played, which counts as well.
        var isInUse: () -> Bool = { AudioDevices.pocketMic.map(AudioDevices.isInUse) ?? false }
        var output: PocketMicPlayer.Output = { queue, rate in
            guard let mic = AudioDevices.pocketMic else { throw DeviceOutput.Failure(status: kAudioHardwareBadDeviceError) }
            return DeviceOutput(device: mic, rate: rate, queue: queue)
        }

        // The dictation app
        var driver: (SettingsStore) -> DictationDriver? = { settings in
            settings.app.viaHex ? HexDriver() : settings.shortcut.map { HotkeyDriver(shortcut: $0, settings: settings) }
        }
        /// Whether Hex is there to write down what wasn't typed, whichever app dictates.
        var hasHex: () -> Bool = { HexApp.url != nil }
        var write: @MainActor (_ mp3: URL) async throws -> String = { audio in
            try await HexControl.wake()
            let lines = try await HexTranscriber.transcribe(audio, progress: { _ in }).transcript.lines
            return lines.map(\.text).joined(separator: " ")
        }

        // The Mac
        /// Whether macOS lets Open Pocket press keys.
        var isTrusted: () -> Bool = { Hotkey.isTrusted() }
        var pressReturn: () -> Void = { Hotkey.begin(.returnKey, style: .toggle) }
        var frontApp: () -> MacApp? = { .frontmost }
        var bringToFront: @MainActor (MacApp) async -> Bool = { await $0.bringToFront() }
        var copy: (String) -> Void = {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString($0, forType: .string)
        }
        /// It was sent. Not the tick of a thought, after which one talks.
        var tick: () -> Void = { GestureFeedback.play("Pop") }
        /// Held during a dictation. Whoever talks to the Pocket doesn't touch the Mac, which would turn off its screen, lock,
        /// and with that let go of the Pocket.
        var stayAwake: () -> AnyObject? = { StayAwake() }
        /// A notification; `offersText` adds the button that has Hex write down what wasn't typed.
        var tell: (_ title: String, _ body: String, _ offersText: Bool) -> Void = { _, _, _ in }
        var forgetNews: () -> Void = {}
        var pause: @MainActor (_ ms: Int) async -> Void = { await sleep(ms: $0) }
        var now: () -> Date = { Date() }

        init() {}

        init(_ ble: PocketBLE) {
            mode = { ble.mode }
            isLate = { ble.recorder.isLate }
            isReleased = { ble.released }
            stopRecording = { ble.stopRecording() }
            tell = { title, body, offersText in
                Notifications.shared.ask {
                    Notifications.shared.show(DictationController.news, title: title, body: body, category: offersText ? DictationController.news : "")
                }
            }
            forgetNews = { Notifications.shared.cancel(DictationController.news) }
        }
    }

    /// The notification about the last press, and its button.
    private static let news = "dictation"

    /// `open` shows the Dictate page.
    func start(open: @escaping () -> Void) {
        InputSwitch.recover(choice: settings.returnInputUID, switching: settings.switchInput)
        Notifications.shared.register(Self.news, [.init(id: "dictation.copy", title: "Copy the text") { [weak self] in self?.copyKept() }])
        Notifications.shared.onOpen[Self.news] = open
    }
}

/// Counts as using the Mac for as long as it exists: the screen comes on and stays on. Not for longer than half an hour, which is
/// as long as Hex listens, so that a Mac whose owner forgot the second press still locks.
private final class StayAwake {
    private var activity: NSObjectProtocol?

    init() {
        let reason = "Dictating with a Pocket"
        var id = IOPMAssertionID(0)
        IOPMAssertionDeclareUserActivity(reason as CFString, kIOPMUserActiveLocal, &id)
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: reason)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1800) { [weak self] in self?.end() }
    }

    deinit { end() }

    private func end() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }
}
