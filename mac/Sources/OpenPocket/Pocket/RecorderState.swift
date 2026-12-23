/// Whether the Pocket is recording, followed from its own messages.
///
/// The Pocket treats a second `STA` like a press of its button and stops the recording, so `start()` allows
/// only one until the Pocket answers. Several parts of the app ask `STE`; a late "idle" answer can't slip a
/// second start through.
struct RecorderState: Equatable {
    private(set) var recording = false
    private(set) var startSent = false

    /// True when `STA` may be sent now.
    mutating func start() -> Bool {
        guard !recording, !startSent else { return false }
        startSent = true
        return true
    }

    /// The Pocket never answered `STA`.
    mutating func startTimedOut() { startSent = false }

    mutating func handle(_ event: String) {
        if event.hasPrefix("MCU&STA") {
            self = RecorderState(recording: true)
        } else if event.hasPrefix("MCU&STO") || event == "DISCONNECTED" {
            self = RecorderState()
        } else if event.hasPrefix("MCU&STE&") {
            recording = !event.hasSuffix("&0")
            if recording { startSent = false }
        }
    }

    private init(recording: Bool) { self.recording = recording }
    init() {}
}
