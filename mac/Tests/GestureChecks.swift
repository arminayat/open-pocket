import Foundation

/// Per-app gesture rules, presets and the battery warning rule.
/// Uses this binary's own defaults domain and removes it at the end.
@MainActor
enum GestureChecks {
    static let zoom = GesturePreset.zoom
    static let safari = GestureApp(bundleID: "com.apple.Safari", name: "Safari")

    static func run() throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        let store = GestureRuleStore()
        listening(store)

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
        check(decide(.tap2, in: zoom).0?.app == zoom)
        check(decide(.tap2, in: safari).0?.action == .media(.playPause))
        check(decide(.tap2, in: nil).0?.action == .media(.playPause))
        let elsewhere = decide(.tap3, in: safari)
        check(elsewhere.0 == nil && elsewhere.1.text.contains("other apps") && elsewhere.1.text.contains("Safari"))
        // Unsure in Zoom stays unsure; it doesn't fall back to play/pause.
        let unsure = decide(.tap2, 0.5, in: zoom)
        check(unsure.0 == nil && unsure.1.headline == "Skipped")

        // Inside an app, a spot on the Pocket still beats anywhere.
        store.rules.append(GestureRule(gesture: .tap2, location: .top, minConfidence: 0.7, action: .media(.mute), app: zoom))
        check(decide(.tap2, at: .top, in: zoom).0?.action == .media(.mute))
        check(decide(.tap2, at: .bottom, in: zoom).0?.action == .keys(.commandShift(0, "A")))
        // Disabled app rules don't shadow the any-app rule.
        store.rules = store.rules.map { var r = $0; if r.app != nil { r.enabled = false }; return r }
        check(decide(.tap2, in: zoom).0?.action == .media(.playPause))

        // Rules saved before per-app rules load as "any app".
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","gesture":"tap2","minConfidence":0.7,"action":{"media":{"_0":"next"}},"enabled":true}]"#
        let loaded = try JSONDecoder().decode([GestureRule].self, from: Data(old.utf8))
        check(loaded.count == 1 && loaded[0].app == nil && loaded[0].action == .media(.next))
        let roundTrip = try JSONDecoder().decode([GestureRule].self, from: JSONEncoder().encode(store.rules))
        check(roundTrip == store.rules)

        // Presets replace the same gesture, spot and app, and keep everything else.
        store.rules = GestureRuleStore.defaults
        store.add(.media)
        check(store.contains(.media))
        check(store.rules.filter { $0.gesture == .tap2 && $0.app == nil }.count == 1)
        check(store.rules.contains { $0.gesture == .tap1 && !$0.enabled }, "the disabled single-tap rule stays")
        store.add(.media)
        check(store.rules.count == 4, "adding twice doesn't duplicate")
        store.add(.meetings)
        check(store.contains(.meetings) && store.contains(.media))
        check(decide(.tap2, in: GesturePreset.teams).0?.action == .keys(.commandShift(46, "M")))
        check(decide(.tap3, in: GesturePreset.slack).0?.action == .media(.next), "Slack has no 3-tap action; any-app wins")
        store.add(.presentation)
        check(decide(.tap2, in: GesturePreset.keynote).0?.action == .keys(.rightArrow))
        check(Shortcut.rightArrow.modifiers & (1 << 21) != 0, "arrows carry the numeric-pad flag like real keys")
        store.remove(.meetings)
        check(!store.contains(.meetings) && store.contains(.media) && store.contains(.presentation))
        check(!store.rules.contains { $0.app == zoom })

        // Battery warnings: 20% then 10%, each once, until charged past 30%.
        var warnedAt: Int?
        var sent: [Int] = []
        for level in [45, 25, 20, 19, 18, 10, 9, 5, 29, 20, 30, 18, 8] {
            let step = BatteryWarnings.step(level: level, warnedAt: warnedAt)
            warnedAt = step.warnedAt
            if let warn = step.warn { sent.append(warn) }
        }
        check(sent == [20, 10, 20, 10], "got \(sent)")
        check(BatteryWarnings.step(level: 7, warnedAt: nil).warn == 10, "a first reading under 10% warns at 10, not 20")
    }

    /// Gestures listen only to what they or the side button started.
    static func listening(_ rules: GestureRuleStore) {
        let ble = PocketBLE(), gestures = GestureController(ble: ble, rules: rules)
        let start = "MCU&STA&20261224080000"
        func pocket(_ event: String? = nil, for purpose: RecorderState.Purpose? = nil) {
            var recorder = RecorderState()
            if let purpose { _ = recorder.want(purpose); recorder.handle("MCU&STE&0") }
            if let event { recorder.handle(event) }
            ble.applyPreview(name: "PKT", battery: 80, firmware: "1", mode: .call, recorder: recorder)
            if let event { gestures.handle(event: event) }
        }
        pocket()
        gestures.setEnabled(true)
        check(gestures.status == .starting && ble.recorder.isStarting)
        pocket(start, for: .gestures)
        check(gestures.isListening)
        pocket("MCU&STO")
        check(gestures.status == .paused)
        pocket(start, for: .recording)
        check(gestures.status == .paused, "“Record” makes a recording, whose taps mean nothing")
        pocket("MCU&STO")
        pocket(start)
        check(gestures.isListening, "the side button goes on")
        // Turned on while the person records.
        gestures.setEnabled(false)
        pocket(start)
        check(gestures.status == .off)
        gestures.setEnabled(true)
        gestures.handle(event: "MCU&STE&1")
        check(gestures.status == .waiting)
        pocket("MCU&STO")
        check(gestures.status == .starting, "once it has ended")
        // One that runs since before the connection may be their own.
        pocket("MCU&STE&1")
        check(gestures.isListening)
        // The link drops for a moment, or the Mac was locked.
        func again() {
            pocket("DISCONNECTED")
            check(gestures.status == .notConnected)
            for event in ["MCU&SK&OK", "MCU&REC&CALL"] { gestures.handle(event: event) }
            check(gestures.status == .starting)
        }
        again()
        pocket("MCU&STE&1")
        check(gestures.isListening, "still their own")
        pocket("MCU&STO")
        pocket(start, for: .recording)
        again()
        pocket("MCU&STE&1")
        check(gestures.status == .waiting, "still the person's")
        again()
        pocket("MCU&STE&1")
        check(gestures.status == .waiting, "also after the next drop")
        again()
        // It ended while the link was gone.
        pocket("MCU&STE&0")
        pocket(start, for: .gestures)
        check(gestures.isListening)
        again()
        pocket("MCU&STE&1")
        check(gestures.isListening, "what began after it is theirs again")
        pocket("MCU&STO")
        pocket(start, for: .recording)
        pocket("MCU&STO")
        pocket(start)
        again()
        pocket("MCU&STE&1")
        check(gestures.isListening, "and so is what the side button began since then")
        // The link drops, or the Mac is locked, while they are paused.
        pocket("MCU&STO")
        again()
        pocket("MCU&STE&1")
        check(gestures.status == .waiting, "what began meanwhile is the person's")
        gestures.setEnabled(false)
        gestures.setEnabled(true)
        pocket("MCU&STE&1")
        check(gestures.status == .waiting, "also after turning them off and on")
        again()
        pocket("MCU&STE&0")
        again()
        pocket("MCU&STE&1")
        check(gestures.isListening, "that one had ended, so this one is theirs")
        pocket("MCU&STO")
        again()
        pocket(start)
        again()
        pocket("MCU&STE&1")
        check(gestures.isListening, "the side button was heard after the drop")
        pocket("MCU&STO")
        // The app was opened again, and the first attempt to connect failed.
        let reopened = GestureController(ble: ble, rules: rules)
        for event in ["DISCONNECTED", "MCU&SK&OK", "MCU&REC&CALL", "MCU&STE&1"] { reopened.handle(event: event) }
        check(reopened.isListening, "it may be their own from before")
        // “Record” while they are about to begin.
        again()
        pocket(start, for: .recording)
        check(gestures.status == .waiting)
        pocket("MCU&STO")
        check(gestures.status == .starting, "then it's their turn")
        gestures.setEnabled(false)
    }
}
