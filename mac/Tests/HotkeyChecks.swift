import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// Shortcuts as they are recorded, saved and pressed. The events are only made, never sent to an app.
@MainActor
enum HotkeyChecks {
    static func event(_ code: Int, _ flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .flagsChanged) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: UInt16(code))!
    }

    static func run() throws {
        for (code, name, side) in [(kVK_Option, "Left Option", NX_DEVICELALTKEYMASK),
                                   (kVK_RightOption, "Right Option", NX_DEVICERALTKEYMASK)] {
            var capture = ShortcutCapture()
            check(capture.record(event(code)) == nil, "Ignore a release without a press")
            check(capture.record(event(code, .option)) == nil, "Wait for a possible chord")
            let shortcut = capture.record(event(code))!
            check(shortcut.keyCode == code && shortcut.display == name && shortcut.modifiers == 0)
            let saved = try JSONEncoder().encode(shortcut)
            let loaded = try JSONDecoder().decode(Shortcut.self, from: saved)
            check(loaded == shortcut)

            let press = Hotkey.keyboardEvent(loaded, down: true)!
            let release = Hotkey.keyboardEvent(loaded, down: false)!
            for e in [press, release] {
                check(e.type == .flagsChanged && e.getIntegerValueField(.keyboardEventKeycode) == code)
            }
            check(press.flags.contains(.maskAlternate) && press.flags.rawValue & UInt64(side) != 0)
            check(!release.flags.contains(.maskAlternate) && release.flags.rawValue & UInt64(side) == 0)
            check(capture.record(NSEvent(cgEvent: press)!) == nil)
            check(capture.record(NSEvent(cgEvent: release)!) == shortcut)

            check(capture.record(event(code, .option)) == nil)
            let chord = capture.record(event(kVK_Space, .option, type: .keyDown))!
            check(chord.display == "⌥Space" && chord.keyCode == kVK_Space)
            check(capture.record(event(code)) == nil)
            let down = Hotkey.keyboardEvent(chord, down: true)!
            check(down.type == .keyDown && down.flags == .maskAlternate)
            check(Hotkey.keyboardEvent(chord, down: false)?.type == .keyUp)
        }

        var capture = ShortcutCapture()
        for change in [event(kVK_Option, .option), event(kVK_Shift, [.option, .shift]),
                       event(kVK_Shift, .option), event(kVK_Option)] {
            check(capture.record(change) == nil, "A modifier combination is not Option alone")
        }
        check(capture.record(event(kVK_Option, .option)) == nil)
        check(capture.record(event(kVK_RightOption)) == nil, "Require a matching release")
        check(capture.record(event(kVK_ANSI_A, type: .keyDown)) == nil)
        check(capture.record(event(kVK_F1, type: .keyDown))?.display == "F1")
    }
}
