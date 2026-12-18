import CoreGraphics
import Foundation

/// Ready-made gesture actions. Adding one replaces your actions for the same gesture, spot and
/// app and keeps the rest. Single taps stay free: grip shifts look like them.
struct GesturePreset: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let rules: [GestureRule]

    static let all = [media, presentation, meetings]

    static let media = GesturePreset(
        id: "media", title: "Media remote", detail: "In any app: 2 taps play or pause, 3 taps skip ahead, a swipe goes back.",
        symbol: "playpause", rules: [
            rule(.tap2, .media(.playPause)), rule(.tap3, .media(.next)), rule(.swipe, .media(.previous)),
        ])

    static let presentation = GesturePreset(
        id: "presentation", title: "Presentation remote", detail: "In Keynote and PowerPoint: 2 taps for the next slide, 3 taps to go back.",
        symbol: "play.rectangle", rules: [keynote, powerPoint].flatMap { app in
            [rule(.tap2, .keys(.rightArrow), in: app), rule(.tap3, .keys(.leftArrow), in: app)]
        })

    /// Zoom: ⇧⌘A mutes, ⇧⌘V is the camera. Teams: ⇧⌘M and ⇧⌘O. Slack huddles: ⇧⌘Space mutes.
    static let meetings = GesturePreset(
        id: "meetings", title: "Meeting controls",
        detail: "2 taps mute or unmute in Zoom, Teams and Slack huddles. 3 taps turn the camera on or off in Zoom and Teams.",
        symbol: "video", rules: [
            rule(.tap2, .keys(.commandShift(0, "A")), in: zoom), rule(.tap3, .keys(.commandShift(9, "V")), in: zoom),
            rule(.tap2, .keys(.commandShift(46, "M")), in: teams), rule(.tap3, .keys(.commandShift(31, "O")), in: teams),
            rule(.tap2, .keys(.commandShift(49, "Space")), in: slack),
        ])

    static let keynote = GestureApp(bundleID: "com.apple.iWork.Keynote", name: "Keynote")
    static let powerPoint = GestureApp(bundleID: "com.microsoft.Powerpoint", name: "PowerPoint")
    static let zoom = GestureApp(bundleID: "us.zoom.xos", name: "Zoom")
    static let teams = GestureApp(bundleID: "com.microsoft.teams2", name: "Microsoft Teams")
    static let slack = GestureApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack")

    private static func rule(_ gesture: GestureKind, _ action: GestureAction, in app: GestureApp? = nil) -> GestureRule {
        GestureRule(gesture: gesture, location: nil, minConfidence: 0.7, action: action, app: app)
    }
}

extension Shortcut {
    /// Real arrow keys carry these flags, and some apps look for them.
    private static let arrowFlags = CGEventFlags([.maskNumericPad, .maskSecondaryFn]).rawValue
    static let rightArrow = Shortcut(keyCode: 124, modifiers: arrowFlags, display: "→")
    static let leftArrow = Shortcut(keyCode: 123, modifiers: arrowFlags, display: "←")

    static func commandShift(_ keyCode: UInt16, _ key: String) -> Shortcut {
        Shortcut(keyCode: keyCode, modifiers: CGEventFlags([.maskCommand, .maskShift]).rawValue, display: "⇧⌘" + key)
    }
}

extension GestureRuleStore {
    func add(_ preset: GesturePreset) {
        var next = rules
        for rule in preset.rules {
            next.removeAll { $0.sameSlot(as: rule) }
            var fresh = rule
            fresh.id = UUID()
            next.append(fresh)
        }
        rules = next
    }

    func remove(_ preset: GesturePreset) {
        rules.removeAll { r in preset.rules.contains { $0.sameSlot(as: r) && $0.action == r.action } }
    }

    /// Every action in the preset is here and on.
    func contains(_ preset: GesturePreset) -> Bool {
        preset.rules.allSatisfy { p in rules.contains { $0.enabled && $0.sameSlot(as: p) && $0.action == p.action } }
    }
}
