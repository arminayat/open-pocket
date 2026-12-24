import Foundation

/// Thoughts: recordings begun with two quick presses of the Pocket's button. This Mac fetches each one and has Hex write it
/// down, however short it is and whatever is set for other recordings, and says when the words are there. Main thread.
final class Thoughts {
    struct Hooks {
        /// Has the Pocket record.
        var record: () -> Void = {}
        /// By recording ID.
        var find: (String) -> LibraryRecording? = { _ in nil }
        var transcribe: (LibraryRecording) -> Void = { _ in }
        /// Why Hex couldn't.
        var failure: (LibraryRecording) -> String? = { _ in nil }
        /// Adds a reminder, if the person wants that. Whether it did.
        var remind: @MainActor (_ text: String, LibraryRecording) async -> Bool = { _, _ in false }
        /// It is being recorded now.
        var tick: () -> Void = {}
        var tell: (_ title: String, _ body: String) -> Void = { _, _ in }
        /// Takes the last message away.
        var forget: () -> Void = {}
        var now: () -> Date = { Date() }
    }

    private static let key = "thoughts"
    /// Without a tick by then, something is wrong, and the person may be talking already.
    private let patience: TimeInterval
    private let hooks: Hooks
    /// The Pocket was asked for one that hasn't begun yet. Until then it may still come; `RecorderState` gives up a little earlier.
    private var comesUntil: Date?
    private var warning: DispatchWorkItem?
    /// Given to Hex since the app started.
    private var asked = Set<String>()

    /// The recording the last message was about.
    private(set) var latest: String?
    /// The recordings that still need their words, by ID.
    private(set) var waiting: [String] = UserDefaults.standard.stringArray(forKey: Thoughts.key) ?? [] {
        didSet { UserDefaults.standard.set(waiting, forKey: Self.key) }
    }

    init(patience: TimeInterval = 4, hooks: Hooks) { (self.patience, self.hooks) = (patience, hooks) }

    func begin() {
        comesUntil = hooks.now() + 90
        hooks.record()
        warning?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.comesUntil != nil else { return }
            self.latest = nil
            // The request still stands, so one press is enough, and a second one would end the thought.
            self.hooks.tell("Your thought isn’t being recorded yet", "Press your Pocket’s button once, and talk after the tick.")
        }
        warning = work
        DispatchQueue.main.asyncAfter(deadline: .now() + patience, execute: work)
    }

    /// A message from the Pocket, once `pocket` has taken it in.
    func handle(_ event: String, _ pocket: RecorderState) {
        if event.hasPrefix("MCU&STA&"), pocket.purpose == .recording {
            let stamp = String(event.dropFirst("MCU&STA&".count))
            if let day = PocketDownloads.day(of: stamp) { started("\(day)/\(stamp)") }
        } else if event.hasPrefix("MCU&STE&"), pocket.recording {
            // It began while the link was down, so nobody knows its name, and it is a recording like any other.
            started(nil)
        }
    }

    private func started(_ id: String?) {
        guard let end = comesUntil else { return }
        comesUntil = nil
        guard hooks.now() < end else { return }
        if let id { waiting = (waiting + [id]).suffix(20) }
        if latest == nil { hooks.forget() }   // that it isn't being recorded yet
        hooks.tick()
    }

    /// The library or Hex's work changed.
    func changed() {
        for id in waiting {
            guard let recording = hooks.find(id) else { continue }
            if let text = recording.spoken { finish(id, recording, text) }
            else if recording.transcript != nil { finish(id, recording, "", "Hex found no words in it.") }
            else if asked.insert(id).inserted { hooks.transcribe(recording) }
            else if let why = hooks.failure(recording) { finish(id, recording, "", why) }
        }
    }

    private func finish(_ id: String, _ recording: LibraryRecording, _ text: String, _ problem: String? = nil) {
        waiting.removeAll { $0 == id }
        latest = id
        if let problem { return hooks.tell("Thought saved without its words", problem) }
        Task { @MainActor [hooks] in
            let isInReminders = await hooks.remind(text, recording)
            hooks.tell(isInReminders ? "Thought saved, also in Reminders" : "Thought saved", text.opening(140))
        }
    }
}
