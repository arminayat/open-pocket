import Foundation

/// Offline checks for per-app gesture rules, presets and the battery warning rule.
/// Uses this binary's own defaults domain and removes it at the end.
@main
struct GestureChecks {
    static let zoom = GesturePreset.zoom
    static let safari = GestureApp(bundleID: "com.apple.Safari", name: "Safari")

    static func main() throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        let store = GestureRuleStore()

        // An app's own rule replaces the any-app rule for that gesture, and only in that app.
        store.rules = [
            GestureRule(gesture: .tap2, location: nil, minConfidence: 0.7, action: .media(.playPause)),
            GestureRule(gesture: .tap2, location: nil, minConfidence: 0.7, action: .keys(.commandShift(0, "A")), app: zoom),
            GestureRule(gesture: .tap3, location: nil, minConfidence: 0.7, action: .keys(.commandShift(9, "V")), app: zoom),
        ]
        func decide(_ kind: GestureKind, _ confidence: Double = 0.9, at spot: TapLocation? = nil, sure: Double = 0.9,
                    in app: GestureApp?) -> (GestureRule?, GestureOutcome) {
            store.decide(kind: kind, confidence: confidence, location: spot, locationConfidence: sure, app: app)
        }
        precondition(decide(.tap2, in: zoom).0?.app == zoom)
        precondition(decide(.tap2, in: safari).0?.action == .media(.playPause))
        precondition(decide(.tap2, in: nil).0?.action == .media(.playPause))
        let elsewhere = decide(.tap3, in: safari)
        precondition(elsewhere.0 == nil && elsewhere.1.text.contains("other apps") && elsewhere.1.text.contains("Safari"))
        // Unsure in Zoom stays unsure; it doesn't fall back to play/pause.
        let unsure = decide(.tap2, 0.5, in: zoom)
        precondition(unsure.0 == nil && unsure.1.headline == "Skipped")

        // Inside an app, a spot on the Pocket still beats anywhere.
        store.rules.append(GestureRule(gesture: .tap2, location: .top, minConfidence: 0.7, action: .media(.mute), app: zoom))
        precondition(decide(.tap2, at: .top, in: zoom).0?.action == .media(.mute))
        precondition(decide(.tap2, at: .bottom, in: zoom).0?.action == .keys(.commandShift(0, "A")))
        // Disabled app rules don't shadow the any-app rule.
        store.rules = store.rules.map { var r = $0; if r.app != nil { r.enabled = false }; return r }
        precondition(decide(.tap2, in: zoom).0?.action == .media(.playPause))

        // Rules saved before per-app rules load as "any app".
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","gesture":"tap2","minConfidence":0.7,"action":{"media":{"_0":"next"}},"enabled":true}]"#
        let loaded = try JSONDecoder().decode([GestureRule].self, from: Data(old.utf8))
        precondition(loaded.count == 1 && loaded[0].app == nil && loaded[0].action == .media(.next))
        let roundTrip = try JSONDecoder().decode([GestureRule].self, from: JSONEncoder().encode(store.rules))
        precondition(roundTrip == store.rules)

        // Presets replace the same gesture, spot and app, and keep everything else.
        store.rules = GestureRuleStore.defaults
        store.add(.media)
        precondition(store.contains(.media))
        precondition(store.rules.filter { $0.gesture == .tap2 && $0.app == nil }.count == 1)
        precondition(store.rules.contains { $0.gesture == .tap1 && !$0.enabled }, "the disabled single-tap rule stays")
        store.add(.media)
        precondition(store.rules.count == 4, "adding twice doesn't duplicate")
        store.add(.meetings)
        precondition(store.contains(.meetings) && store.contains(.media))
        precondition(decide(.tap2, in: GesturePreset.teams).0?.action == .keys(.commandShift(46, "M")))
        precondition(decide(.tap3, in: GesturePreset.slack).0?.action == .media(.next), "Slack has no 3-tap action; any-app wins")
        store.add(.presentation)
        precondition(decide(.tap2, in: GesturePreset.keynote).0?.action == .keys(.rightArrow))
        precondition(Shortcut.rightArrow.modifiers & (1 << 21) != 0, "arrows carry the numeric-pad flag like real keys")
        store.remove(.meetings)
        precondition(!store.contains(.meetings) && store.contains(.media) && store.contains(.presentation))
        precondition(!store.rules.contains { $0.app == zoom })

        // Battery warnings: 20% then 10%, each once, until charged past 30%.
        var warnedAt: Int?
        var sent: [Int] = []
        for level in [45, 25, 20, 19, 18, 10, 9, 5, 29, 20, 30, 18, 8] {
            let step = BatteryWarnings.step(level: level, warnedAt: warnedAt)
            warnedAt = step.warnedAt
            if let warn = step.warn { sent.append(warn) }
        }
        precondition(sent == [20, 10, 20, 10], "got \(sent)")
        precondition(BatteryWarnings.step(level: 7, warnedAt: nil).warn == 10, "a first reading under 10% warns at 10, not 20")

        // One start per recording: a second `STA` stops the Pocket like a button press.
        var pocket = RecorderState()
        pocket.handle("MCU&STE&0")
        precondition(pocket.start())
        pocket.handle("MCU&STE&0")                                   // a late answer to another question
        precondition(!pocket.start(), "still waiting for the Pocket to start")
        pocket.handle("MCU&STA&20261223201500")
        precondition(pocket.recording && !pocket.start())
        pocket.handle("MCU&STO")
        precondition(!pocket.recording && pocket.start(), "a new recording may start after the last one")
        pocket.startTimedOut()
        precondition(pocket.start(), "an unanswered start can be tried again")
        pocket.handle("DISCONNECTED")
        pocket.handle("MCU&STE&1")
        precondition(pocket.recording && !pocket.start(), "already recording when the Mac connected")

        print("gesture checks passed")
    }
}
