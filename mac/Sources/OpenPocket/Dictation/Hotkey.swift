import AppKit
import ApplicationServices
import CoreGraphics
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt64   // CGEventFlags raw value
    var display: String

    static let openWhispr = Shortcut(
        keyCode: 47,
        modifiers: CGEventFlags([.maskCommand, .maskShift]).rawValue,
        display: "⌘⇧.")

    static func optionKey(_ code: UInt16) -> Shortcut? {
        switch Int(code) {
        case kVK_Option: return Shortcut(keyCode: code, modifiers: 0, display: "Left Option")
        case kVK_RightOption: return Shortcut(keyCode: code, modifiers: 0, display: "Right Option")
        default: return nil
        }
    }

    /// From a key press captured in the shortcut recorder.
    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard !flags.isEmpty || event.keyCode >= 96 /* F-keys */ else { return nil }
        var cg = CGEventFlags()
        var text = ""
        if flags.contains(.control) { cg.insert(.maskControl); text += "⌃" }
        if flags.contains(.option) { cg.insert(.maskAlternate); text += "⌥" }
        if flags.contains(.shift) { cg.insert(.maskShift); text += "⇧" }
        if flags.contains(.command) { cg.insert(.maskCommand); text += "⌘" }
        let key = Shortcut.keyNames[event.keyCode]
            ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
        self.init(keyCode: event.keyCode, modifiers: cg.rawValue, display: text + key)
    }

    init(keyCode: UInt16, modifiers: UInt64, display: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.display = display
    }

    private static let keyNames: [UInt16: String] = [
        49: "Space", 36: "↩", 48: "⇥", 53: "⎋", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}

/// One recording attempt. Wait for Option-up so Option+key still records the chord.
struct ShortcutCapture {
    private var pendingOption: Shortcut?

    mutating func record(_ event: NSEvent) -> Shortcut? {
        let pending = pendingOption
        pendingOption = nil
        guard event.type == .flagsChanged else { return Shortcut(event: event) }
        guard let option = Shortcut.optionKey(event.keyCode) else { return nil }

        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control, .function])
        if flags == .option && pending == nil {
            pendingOption = option
        } else if flags.isEmpty && pending == option {
            return option
        }
        return nil
    }
}

enum HotkeyStyle: String, Codable, CaseIterable, Identifiable {
    case toggle, hold
    var id: String { rawValue }
    var label: String { self == .toggle ? "Press to start and stop" : "Hold while talking" }
}

/// Presses the dictation app's hotkey. Needs the Accessibility permission to post key events
/// (shown as Device Control and Data Access on macOS 27).
enum Hotkey {
    /// Open Pocket only posts key events, so it checks that permission. In the sandboxed TestFlight
    /// build `AXIsProcessTrusted` stays false even with the toggle on; the post-event check doesn't.
    static func isTrusted() -> Bool {
        CGPreflightPostEventAccess() || AXIsProcessTrusted()
    }

    static func openAccessibilitySettings() {
        // Adds Open Pocket to the list (and asks once) so the person only has to turn it on.
        _ = CGRequestPostEventAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func keyboardEvent(_ s: Shortcut, down: Bool) -> CGEvent? {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: s.keyCode, keyDown: down) else { return nil }
        // Core Graphics creates flagsChanged with the correct side bit on press and clears
        // it on release. Overwriting those flags would turn both events into releases.
        if event.type != .flagsChanged {
            event.flags = CGEventFlags(rawValue: s.modifiers)
        }
        return event
    }

    private static func post(_ s: Shortcut, down: Bool) {
        keyboardEvent(s, down: down)?.post(tap: .cghidEventTap)
    }

    static func begin(_ s: Shortcut, style: HotkeyStyle) {
        post(s, down: true)
        if style == .toggle { post(s, down: false) }
    }

    static func end(_ s: Shortcut, style: HotkeyStyle) {
        if style == .toggle { post(s, down: true) }
        post(s, down: false)
    }
}
