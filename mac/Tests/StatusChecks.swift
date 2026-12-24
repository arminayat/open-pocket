import Foundation

/// Whether the Pocket records, when to ask about it, and what the card says.
@MainActor
enum StatusChecks {
    static func run() {
        starting()
        waiting()
        asking()
        card()
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// `STA` stops a Pocket that records, like a press of its button, so it goes out only once the Pocket said it's idle.
    static func starting() {
        var pocket = RecorderState()
        check(pocket.want(.recording, now: now) && pocket.isStarting, "it's asked first")
        check(!pocket.want(.recording, now: now), "once")
        check(pocket.handle("MCU&STE&0", now: now) == .send("STA"))
        check(pocket.handle("MCU&STE&0", now: now) == nil, "a late answer to another question")
        check(!pocket.want(.recording, now: now), "still waiting for the Pocket to start")
        check(pocket.handle("MCU&STA&20261223201500", now: now) == nil)
        check(pocket.recording && pocket.purpose == .recording && !pocket.isStarting)
        pocket.handle("MCU&STO", now: now)
        check(!pocket.recording && pocket.purpose == nil && pocket.want(.recording, now: now), "a new recording may start after the last one")

        // It records already, whatever this Mac thinks.
        check(pocket.handle("MCU&STE&1", now: now) == nil && pocket.recording && pocket.purpose == nil, "so nothing is sent")
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("MCU&STE&0", now: now)
        check(pocket.handle("MCU&STO", now: now) == .send("STA"), "it stopped one that ran after all, so it starts again")
        check(pocket.handle("MCU&STO", now: now) == nil && pocket.hasFailed, "but not over and over")

        // The button pressed on the Pocket while it's asked.
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("MCU&STA&20261223201500", now: now)
        check(pocket.purpose == .recording && pocket.handle("MCU&STE&1", now: now) == nil && pocket.recording, "that is the recording")
        // Its beginning told twice, first by an answer.
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("MCU&STE&0", now: now)
        pocket.handle("MCU&STE&1", now: now)
        pocket.handle("MCU&STA&20261223201500", now: now)
        check(pocket.purpose == .recording && pocket.since == PocketWire.start(of: "20261223201500"))
        pocket.handle("MCU&STA&20261223203000", now: now)
        check(pocket.purpose == nil, "the next one is the person's own")
    }

    /// Over a new link, but never much later.
    static func waiting() {
        // “Record” during a transfer, which only a new link ends.
        var pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("DISCONNECTED", now: now + 1)
        check(pocket.needsAnswer && pocket.isStarting)
        check(pocket.handle("MCU&STE&0", now: now + 6) == .send("STA"))
        pocket.handle("MCU&STA&20261223201500", now: now + 7)
        check(pocket.purpose == .recording, "not a dictation")

        // A press during a transfer.
        pocket = RecorderState()
        pocket.hold("MCU&STA&20261223201500", now: now)
        pocket.handle("DISCONNECTED", now: now + 1)
        check(pocket.needsAnswer && !pocket.isStarting)
        check(pocket.handle("MCU&STE&1", now: now + 6) == .pass("MCU&STA&20261223201500"))
        pocket.handle("MCU&STA&20261223201500", now: now + 6)
        check(pocket.recording && pocket.isLate && !pocket.needsAnswer, "its first words are missing")
        pocket.handle("MCU&STO", now: now + 20)
        pocket.handle("MCU&STA&20261223203000", now: now + 30)
        check(pocket.recording && !pocket.isLate, "only that one's")
        // The Pocket stopped again before this Mac could listen, or didn't come back in time.
        pocket.hold("MCU&STA&20261223201500", now: now)
        check(pocket.handle("MCU&STE&0", now: now + 6) == .pass(RecorderState.missed) && !pocket.needsAnswer)
        pocket.hold("MCU&STA&20261223201500", now: now)
        check(pocket.handle("MCU&STO", now: now + 1) == .pass(RecorderState.missed) && !pocket.needsAnswer)
        pocket.hold("MCU&STA&20261223201500", now: now)
        check(pocket.expire(now: now + 19) == nil && pocket.expire(now: now + 20) == .pass(RecorderState.missed) && !pocket.needsAnswer)
        // Pressed twice more meanwhile: that recording is heard from its start.
        pocket.hold("MCU&STA&20261223201500", now: now)
        check(pocket.handle("MCU&STA&20261223201504", now: now + 4) == nil && pocket.recording && !pocket.isLate)

        // The link breaks after `STA` went out. Whether the Pocket began isn't known, so nothing is sent again, but a press counts,
        // also after one that ended what had begun.
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("MCU&STE&0", now: now)
        pocket.handle("DISCONNECTED", now: now + 1)
        check(pocket.hasFailed && !pocket.needsAnswer && pocket.deadline == now + 61)
        check(pocket.handle("MCU&STE&0", now: now + 6) == nil && pocket.handle("DISCONNECTED", now: now + 7) == nil && pocket.hasFailed)
        pocket.handle("MCU&STO", now: now + 12)
        pocket.handle("MCU&STA&20261223201500", now: now + 14)
        check(pocket.purpose == .recording && !pocket.hasFailed)

        // The Pocket was away for long.
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("DISCONNECTED", now: now + 1)
        check(pocket.handle("MCU&STE&0", now: now + 3600) == nil && !pocket.needsAnswer && !pocket.hasFailed, "nothing starts by itself")
        pocket.hold("MCU&STA&20261223201500", now: now)
        check(pocket.handle("MCU&STE&1", now: now + 3600) == nil && pocket.recording && pocket.since == nil, "nor does a dictation")

        // No answer.
        pocket = RecorderState()
        _ = pocket.want(.recording, now: now)
        pocket.handle("MCU&STE&0", now: now)
        pocket.expire(now: now + 7)
        check(pocket.isStarting && pocket.deadline == now + 8)
        pocket.expire(now: now + 8)
        check(!pocket.isStarting && pocket.hasFailed && pocket.deadline == now + 68)
        pocket.handle("MCU&STA&20261223201500", now: now + 20)
        check(pocket.purpose == .recording && !pocket.hasFailed, "the person pressed the button instead, for a recording")
        pocket.handle("MCU&STO", now: now + 30)
        _ = pocket.want(.recording, now: now + 40)
        pocket.expire(now: now + 60)
        check(pocket.hasFailed && pocket.want(.recording, now: now + 61) && !pocket.hasFailed, "it can be tried again")
        pocket.expire(now: now + 82)
        pocket.expire(now: now + 142)
        check(!pocket.hasFailed && pocket.deadline == nil, "said for a minute")

        // Gestures ask as well, and may be switched off while they do.
        pocket = RecorderState()
        _ = pocket.want(.gestures, now: now)
        pocket.cancel(.gestures)
        check(pocket.handle("MCU&STE&0", now: now) == nil)
        _ = pocket.want(.gestures, now: now)
        pocket.handle("MCU&STE&0", now: now)
        pocket.cancel(.gestures)
        pocket.handle("MCU&STA&20261223201500", now: now)
        check(pocket.purpose == .gestures, "whose recording it is stays known")
        pocket.handle("DISCONNECTED", now: now)
        check(pocket == RecorderState())
        _ = pocket.want(.gestures, now: now)
        pocket.expire(now: now + 30)
        check(pocket == RecorderState(), "only the person is told")
        _ = pocket.want(.gestures, now: now)
        pocket.handle("MCU&STE&0", now: now)
        pocket.handle("DISCONNECTED", now: now + 1)
        check(pocket == RecorderState(), "they ask again themselves")
    }

    /// “Still recording?”
    static func asking() {
        let start = PocketWire.start(of: "20261224080000")!
        var pocket = RecorderState()
        pocket.handle("MCU&STA&20261224080000")
        check(pocket.since == start)
        func ask(after minutes: Double, again: Bool = false) -> (minutes: Double, body: String) {
            let question = pocket.question(hours: 2, again: again, now: start + minutes * 60)
            return (question.seconds / 60, question.body)
        }
        check(ask(after: 1) == (119, "Your Pocket started recording 2 hours ago."))
        check(ask(after: 121, again: true) == (119, "Your Pocket started recording 4 hours ago."), "it should go on")
        check(ask(after: 230, again: true) == (130, "Your Pocket started recording 6 hours ago."), "not again in ten minutes")
        pocket.handle("DISCONNECTED")
        pocket.handle("MCU&STE&1")
        check(ask(after: 500) == (120, "Your Pocket has been recording for more than 2 hours."), "nobody saw it start")
    }

    static func card() {
        typealias Now = RecorderStatus.Situation
        func card(_ change: (inout Now) -> Void) -> RecorderStatus { var now = Now(); change(&now); return RecorderStatus(now) }
        let ready = card { $0.fetches = true; $0.battery = 80 }
        check(ready.title == "Pocket is ready" && ready.detail == "Connected · 80%" && ready.action == .record && ready.offer == nil)
        check(card { $0.battery = 15 }.detail == "Low battery: 15%")
        let asked = card { $0.waiting = 3 }
        check(asked.title == "3 recordings on your Pocket" && asked.offer == .decide && asked.action == .record, "nobody decided yet")
        check(card { $0.waiting = 1; $0.fetches = false }.offer == .fetch, "one by one")
        check(card { $0.waiting = 3; $0.fetches = true }.offer == nil, "they come by themselves")

        var recorder = RecorderState()
        recorder.handle("MCU&STA&20261224080000")
        let recording = card { $0.recorder = recorder; $0.waiting = 2 }
        check(recording.title == "Recording" && recording.detail == nil && recording.action == .stop && recording.offer == nil)
        check(recording.line(since: recorder.since).hasPrefix("Recording · since "), "in the menu")
        check(card { $0.recorder = recorder; $0.dictatesInto = "Hex" }.detail == "What you say goes to Hex.")
        check(card { $0.recorder = recorder; $0.isGesturing = true }.action == nil, "stopping it would end the gestures")

        check(card { $0.link = .searching; $0.holder = DeviceNote(name: "iPhone") }.detail
            == "If your iPhone has it, turn on Share Pocket with my Mac in Open Pocket there, then close the app.")
        check(card { $0.link = .searching; $0.holder = DeviceNote(name: "Studio", usesPocket: true) }.detail
            == "If Studio has it, click Release for iPhone in Open Pocket’s settings there.")
        check(card { $0.link = .noKey }.action == .setUp && card { $0.link = .released }.action == .connect && card { $0.link = .bluetoothOff }.action == .turnOnBluetooth)
        check(card { $0.link = .searching; $0.waiting = 3 }.offer == nil, "nothing to fetch without the Pocket")
        recorder = RecorderState()
        _ = recorder.want(.recording)
        check(card { $0.recorder = recorder }.title == "Starting…" && card { $0.recorder = recorder; $0.link = .searching }.title == "Starting…", "over a new link too")
        check(card { $0.recorder = recorder; $0.link = .released }.title == "Released for your iPhone")
        recorder.expire(now: Date() + 25)
        check(card { $0.recorder = recorder }.title == "Your Pocket didn’t start" && card { $0.recorder = recorder }.action == .record)
        check([10, 60, 600, 7200].map(RecorderStatus.timeLeft) == ["Just a moment", "About a minute left", "About 10 minutes left", "About 2 hours left"])
    }
}
