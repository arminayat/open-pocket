import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// Offline checks. Construct events locally without posting to any app.
@main
struct HotkeyChecks {
    static func event(_ code: Int, _ flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .flagsChanged) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: UInt16(code))!
    }

    static func main() throws {
        for (code, name, side) in [(kVK_Option, "Left Option", NX_DEVICELALTKEYMASK),
                                   (kVK_RightOption, "Right Option", NX_DEVICERALTKEYMASK)] {
            var capture = ShortcutCapture()
            precondition(capture.record(event(code)) == nil, "Ignore a release without a press")
            precondition(capture.record(event(code, .option)) == nil, "Wait for a possible chord")
            let shortcut = capture.record(event(code))!
            precondition(shortcut.keyCode == code && shortcut.display == name && shortcut.modifiers == 0)
            let saved = try JSONEncoder().encode(shortcut)
            let loaded = try JSONDecoder().decode(Shortcut.self, from: saved)
            precondition(loaded == shortcut)

            let press = Hotkey.keyboardEvent(loaded, down: true)!
            let release = Hotkey.keyboardEvent(loaded, down: false)!
            for e in [press, release] {
                precondition(e.type == .flagsChanged && e.getIntegerValueField(.keyboardEventKeycode) == code)
            }
            precondition(press.flags.contains(.maskAlternate) && press.flags.rawValue & UInt64(side) != 0)
            precondition(!release.flags.contains(.maskAlternate) && release.flags.rawValue & UInt64(side) == 0)
            precondition(capture.record(NSEvent(cgEvent: press)!) == nil)
            precondition(capture.record(NSEvent(cgEvent: release)!) == shortcut)

            precondition(capture.record(event(code, .option)) == nil)
            let chord = capture.record(event(kVK_Space, .option, type: .keyDown))!
            precondition(chord.display == "⌥Space" && chord.keyCode == kVK_Space)
            precondition(capture.record(event(code)) == nil)
            let down = Hotkey.keyboardEvent(chord, down: true)!
            precondition(down.type == .keyDown && down.flags == .maskAlternate)
            precondition(Hotkey.keyboardEvent(chord, down: false)?.type == .keyUp)
        }

        var capture = ShortcutCapture()
        for change in [event(kVK_Option, .option), event(kVK_Shift, [.option, .shift]),
                       event(kVK_Shift, .option), event(kVK_Option)] {
            precondition(capture.record(change) == nil, "A modifier combination is not Option alone")
        }
        precondition(capture.record(event(kVK_Option, .option)) == nil)
        precondition(capture.record(event(kVK_RightOption)) == nil, "Require a matching release")
        precondition(capture.record(event(kVK_ANSI_A, type: .keyDown)) == nil)
        precondition(capture.record(event(kVK_F1, type: .keyDown))?.display == "F1")
        print("Hotkey capture, storage and event checks passed.")
    }
}
