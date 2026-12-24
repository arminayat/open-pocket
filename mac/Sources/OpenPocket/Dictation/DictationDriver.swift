import AppKit
import CoreAudio

/// How a dictation app is told when to listen. What it makes of the sound is its own business.
protocol DictationDriver: AnyObject {
    @MainActor func start() async throws
    /// Throws when it is known that nothing will be typed.
    @MainActor func stop() async throws
    /// Nothing is to be typed. False when this app can't be told that.
    @MainActor func cancel() async -> Bool
    /// Lets go of whatever was held down or switched for it.
    func release()
    /// Waits until the text is in place, after `stop`. False when none came.
    @MainActor func untilTyped() async -> Bool
}

/// The app had ended the dictation by itself before, for example because its own shortcut was pressed or its time limit was
/// reached. What it typed until then, if anything, isn't known.
struct StoppedEarly: LocalizedError {
    var errorDescription: String? { "It stopped listening before you pressed the button, so some of your words may be missing." }
}

/// Hex, asked through its local API: it records this one dictation from Pocket Mic, so no key is pressed and the Mac's
/// microphone stays as it is.
final class HexDriver: DictationDriver {
    private var isListening = false
    private var stopped = Date()
    private var clipboard = 0

    func start() async throws {
        try await HexControl.startDictation()
        isListening = true
    }

    func stop() async throws {
        (isListening, stopped, clipboard) = (false, Date(), NSPasteboard.general.changeCount)
        guard try await HexControl.stopDictation() else { throw StoppedEarly() }
    }

    func cancel() async -> Bool {
        if isListening { await HexControl.cancelDictation() }
        isListening = false
        return true
    }

    func release() {}

    func untilTyped() async -> Bool {
        while await HexControl.pendingJobs() != 0 {
            guard Date().timeIntervalSince(stopped) < 60 else { return false }
            await sleep(ms: 100)
        }
        // Without words Hex pastes nothing. Into some apps it types instead of pasting, and then only its history shows it.
        for _ in 0..<10 {
            if NSPasteboard.general.changeCount != clipboard || HexControl.text(from: stopped, to: Date()) != nil { return true }
            await sleep(ms: 100)
        }
        return false
    }
}

/// Any other app: its hotkey, and Pocket Mic as the Mac's microphone in the meantime.
final class HotkeyDriver: DictationDriver {
    private let shortcut: Shortcut
    private let style: HotkeyStyle
    private let settings: SettingsStore
    private var isPressed = false
    private var hasSwitched = false
    private var clipboard = 0

    /// A change of the settings during the dictation must not strand the key that was pressed.
    init(shortcut: Shortcut, settings: SettingsStore) {
        (self.shortcut, style, self.settings) = (shortcut, settings.style, settings)
    }

    func start() async throws {
        if settings.switchInput, let mic = AudioDevices.pocketMic {
            hasSwitched = true
            InputSwitch.engage(mic)
            await sleep(ms: 150)   // macOS needs a moment to apply it
        }
        isPressed = true
        Hotkey.begin(shortcut, style: style)
    }

    func stop() async throws {
        clipboard = NSPasteboard.general.changeCount
        letGo()
    }

    func cancel() async -> Bool { false }

    func release() {
        letGo()
        guard hasSwitched else { return }
        hasSwitched = false
        InputSwitch.release(choice: settings.returnInputUID)
    }

    private func letGo() {
        guard isPressed else { return }
        isPressed = false
        Hotkey.end(shortcut, style: style)
    }

    /// These apps say nothing, but they paste: the clipboard changes. What is in it isn't read.
    func untilTyped() async -> Bool {
        for _ in 0..<600 {
            if NSPasteboard.general.changeCount != clipboard { return true }
            await sleep(ms: 50)
        }
        return false
    }
}
