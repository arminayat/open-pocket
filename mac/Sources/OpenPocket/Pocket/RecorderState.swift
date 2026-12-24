import Foundation

/// Whether the Pocket is recording, followed from its own messages, and what this Mac waits for.
///
/// The Pocket takes `STA` like a press of its button: while it records, `STA` stops it. So it's asked first (`STE`), and
/// `STA` goes out only on the answer that it's idle. What waits for an answer or a new link gives up after a while, so
/// nothing starts by itself when the Pocket comes back much later.
struct RecorderState: Equatable {
    /// What the app starts a recording for.
    enum Purpose { case recording, gestures }
    /// What follows from a message: a command for the Pocket, or a message for the rest of the app.
    enum Next: Equatable { case send(String), pass(String) }
    /// Takes the place of a press during a transfer when the Pocket stopped, or stayed away, before this Mac could listen.
    static let missed = "MISSED"

    private enum Waiting: Equatable {
        /// For the answer whether it's idle.
        case asked(Purpose)
        /// For the recording to begin; `again` after `STA` stopped one that was running after all.
        case sent(Purpose, again: Bool)
        /// The button was pressed during a transfer. It counts once the link is free of that, if the Pocket still records.
        case pressed(String)
        /// The recording a person wanted didn't begin. If they press the button instead now, that is it.
        case failed

        var purpose: Purpose? {
            switch self {
            case .asked(let purpose), .sent(let purpose, _): return purpose
            case .pressed: return nil
            case .failed: return .recording
            }
        }
    }

    private(set) var recording = false
    /// When the recording began; nil when it had begun before this Mac was listening.
    private(set) var since: Date?
    /// What the app started the recording for; nil when it was started on the Pocket.
    private(set) var purpose: Purpose?
    /// This Mac hears the recording only from some moments after its start, because of a transfer.
    private(set) var isLate = false
    private var waiting: Waiting?
    /// `expire` has something to do then.
    private(set) var deadline: Date?

    /// The app asked for a recording that hasn't begun yet.
    var isStarting: Bool { !recording && !hasFailed && waiting?.purpose != nil }
    /// The person asked the app for a recording, and none began.
    var hasFailed: Bool { waiting == .failed }
    /// The answer to `STE` is needed, also over a new link.
    var needsAnswer: Bool {
        switch waiting {
        case .asked, .pressed: return true
        default: return false
        }
    }

    /// The app wants a recording. True when the Pocket is to be asked now whether it's idle.
    mutating func want(_ purpose: Purpose, now: Date = Date()) -> Bool {
        expire(now: now)
        guard waiting == nil || hasFailed else { return false }
        wait(for: .asked(purpose), 20, now)
        return true
    }

    /// The button was pressed during a transfer, whose sound can't be told from live sound.
    mutating func hold(_ press: String, now: Date = Date()) { wait(for: .pressed(press), 20, now) }

    /// The app no longer wants a recording. After `STA` it begins anyway, and `purpose` then tells whose it is.
    mutating func cancel(_ purpose: Purpose) { if waiting == .asked(purpose) { forget() } }

    /// Nothing is waited for any more.
    mutating func forget() { (waiting, deadline) = (nil, nil) }

    /// Gives up what has waited too long, and says so for a minute.
    @discardableResult
    mutating func expire(now: Date = Date()) -> Next? {
        guard let end = deadline, now >= end else { return nil }
        let before = self
        forget()
        guard now < end + 60 else { return nil }
        if case .pressed = before.waiting { return .pass(Self.missed) }
        if before.isStarting, before.waiting?.purpose == .recording { (waiting, deadline) = (.failed, end + 60) }
        return nil
    }

    /// A message from the Pocket, or `DISCONNECTED`. Returns what to do next.
    @discardableResult
    mutating func handle(_ event: String, now: Date = Date()) -> Next? {
        let expired = expire(now: now)
        let before = self
        if event.hasPrefix("MCU&STA") {
            self = RecorderState()
            recording = true
            // The message names the recording by its start.
            since = PocketWire.start(of: String(event.dropFirst("MCU&STA&".count))) ?? now
            purpose = before.waiting?.purpose ?? (before.since == nil ? before.purpose : nil)
            isLate = before.waiting == .pressed(event)
        } else if event.hasPrefix("MCU&STO") {
            self = RecorderState()
            switch before.waiting {
            case .asked, .failed: (waiting, deadline) = (before.waiting, before.deadline)
            case .sent(let purpose, again: false):
                // It was recording after all, and `STA` stopped that. The person wants a recording, so it starts again.
                wait(for: .sent(purpose, again: true), 8, now)
                return .send("STA")
            case .sent(.recording, _): wait(for: .failed, 60, now)
            case .pressed: return .pass(Self.missed)
            default: break
            }
        } else if event == "DISCONNECTED" {
            self = RecorderState()
            switch before.waiting {
            case .asked, .pressed, .failed: (waiting, deadline) = (before.waiting, before.deadline)
            // Whether `STA` still got there isn't known, so nothing begins by itself any more.
            case .sent(.recording, _): wait(for: .failed, 60, now)
            default: break
            }
        } else if event.hasPrefix("MCU&STE&") {
            recording = !event.hasSuffix("&0")
            if !recording { (since, purpose) = (nil, nil) }
            switch before.waiting {
            case .asked(let purpose) where !recording:
                wait(for: .sent(purpose, again: false), 8, now)
                return .send("STA")
            // The answer to an earlier question.
            case .sent where !recording, .failed where !recording: break
            case .sent(let purpose, _):
                self.purpose = purpose
                forget()
            case .pressed(let press):
                // It stays noted until then, so that the recording counts as late.
                if recording { return .pass(press) }
                forget()
                return .pass(Self.missed)
            default: forget()
            }
        }
        return expired
    }

    private mutating func wait(for next: Waiting, _ seconds: TimeInterval, _ now: Date) {
        (waiting, deadline) = (next, now + seconds)
    }

    /// When to ask whether it should still be recording, and with which words. `again` after the person said it should.
    func question(hours: Int, again: Bool = false, now: Date = Date()) -> (seconds: TimeInterval, body: String) {
        func label(_ hours: Int) -> String { hours == 1 ? "1 hour" : "\(hours) hours" }
        let step = Double(hours) * 3600
        guard let since else { return (step, "Your Pocket has been recording for more than \(label(hours)).") }
        let passed = max(0, now.timeIntervalSince(since))
        // At the next full step: after 2 hours, then after 4 if it goes on, unless that is almost there.
        let count = max(1, ((passed + (again ? step / 2 : 0)) / step).rounded(.up))
        return (count * step - passed, "Your Pocket started recording \(label(hours * Int(count))) ago.")
    }
}
