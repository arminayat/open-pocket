import Foundation

/// What the Pocket is doing, in words, and the one thing to do about it. The same words as on the iPhone
/// (`src/lib/pocket/recorder-status.ts`), where the situation is the same.
struct RecorderStatus: Equatable {
    enum Action { case record, stop, connect, setUp, turnOnBluetooth, allowBluetooth }
    /// Recordings that don't come by themselves: whether they should is still open, or the person said no.
    enum Offer { case decide, fetch }
    enum Tone { case ready, recording, away }

    var title: String
    /// Nil while the time of a recording counts up in its place.
    var detail: String?
    var action: Action?
    var tone = Tone.away
    /// 0 to 1
    var progress: Double?
    var offer: Offer?

    struct Situation {
        var link = PocketBLE.Status.connected
        /// The device that probably has the Pocket, when it wasn't found for a while.
        var holder: DeviceNote?
        var recorder = RecorderState()
        var battery: Int?
        /// The app that gets the words while the Pocket is this Mac's microphone.
        var dictatesInto: String?
        var isGesturing = false
        var receiving: PocketDownloads.Receiving?
        var waiting = 0
        var isAskingICloud = false
        /// Whether recordings come without being asked for; nil while that is open.
        var fetches: Bool?
        var problem: String?
    }

    init(_ now: Situation) {
        title = "Looking for your Pocket…"
        // It may take a new link first, after a transfer.
        if now.recorder.isStarting, [.searching, .connecting, .connected].contains(now.link) { (title, tone) = ("Starting…", .ready); return }
        switch now.link {
        case .noKey: (title, detail, action) = ("Connect your Pocket", "Once connected, new recordings arrive here by themselves.", .setUp)
        case .bluetoothOff: (title, detail, action) = ("Bluetooth is off", "Turn it on to reach your Pocket.", .turnOnBluetooth)
        case .unauthorized: (title, detail, action) = ("Bluetooth isn’t allowed", "Allow it in System Settings, so your Pocket can connect.", .allowBluetooth)
        case .keyRejected: (title, detail, action) = ("Your Pocket has another key", "Sign in again, or pair it anew.", .setUp)
        case .released: (title, detail, action) = ("Released for your iPhone", "This Mac leaves your Pocket alone.", .connect)
        case .notAnswering: (title, detail) = ("Your Pocket isn’t answering", "Quit the official Pocket app if it’s open.")
        case .searching:
            detail = now.holder.map { other in
                // Of these devices only Macs keep the Pocket for themselves.
                other.usesPocket ? "If \(other.called) has it, click Release for iPhone in Open Pocket’s settings there."
                    : "If \(other.called) has it, turn on Share Pocket with my Mac in Open Pocket there, then close the app."
            } ?? (now.fetches == false ? "It connects when it’s near" : "New recordings arrive when it’s near")
        case .connecting: title = "Connecting to your Pocket…"
        case .connected: connected(now)
        }
    }

    private mutating func connected(_ now: Situation) {
        tone = .ready
        if now.recorder.recording {
            (tone, action) = (.recording, .stop)
            if now.isGesturing { (title, detail, action) = ("Listening for gestures", "Pocket feels taps through its contact microphone.", nil); return }
            if let app = now.dictatesInto { (title, detail) = ("Listening", "What you say goes to \(app)."); return }
            title = "Recording"
            if now.recorder.since == nil { detail = "Started on your Pocket" }
            return
        }
        action = .record
        if now.recorder.hasFailed { (title, detail) = ("Your Pocket didn’t start", "Press the button on it to record."); return }
        if let receiving = now.receiving {
            title = now.waiting > 1 ? "Saving \(now.waiting) recordings" : "Saving a recording"
            progress = receiving.fraction
            detail = receiving.left().map { Self.timeLeft($0) } ?? (receiving.fraction > 0 ? "\(Int(receiving.fraction * 100))%" : "Just a moment")
            return
        }
        title = "Pocket is ready"
        let count = now.waiting == 1 ? "1 recording" : "\(now.waiting) recordings"
        if now.waiting > 0, now.fetches != true {
            title = "\(count) on your Pocket"
            offer = now.fetches == nil ? .decide : .fetch
            detail = offer == .decide ? "Bring \(now.waiting == 1 ? "it" : "them") to this Mac? New ones then come by themselves." : "“Get new recordings” is off"
        } else if let problem = now.problem { detail = problem } else if now.isAskingICloud {
            detail = "Checking iCloud for \(now.waiting == 1 ? "a new recording" : "\(now.waiting) new recordings")…"
        } else if let battery = now.battery {
            detail = battery <= BatteryWarnings.lowLevel ? "Low battery: \(battery)%" : "Connected · \(battery)%"
        } else { detail = now.fetches == true ? "New recordings arrive by themselves" : "Connected" }
    }

    /// In one line, for the menu bar.
    func line(since: Date?) -> String {
        let start = tone == .recording ? since.map { "since \($0.formatted(date: .omitted, time: .shortened))" } : nil
        return [title, detail ?? start].compactMap { $0 }.joined(separator: " · ")
    }

    static func timeLeft(_ seconds: Double) -> String {
        switch seconds {
        case ..<15: return "Just a moment"
        case ..<75: return "About a minute left"
        case ..<5400: return "About \(Int((seconds / 60).rounded())) minutes left"
        default: return "About \(Int((seconds / 3600).rounded())) hours left"
        }
    }
}
