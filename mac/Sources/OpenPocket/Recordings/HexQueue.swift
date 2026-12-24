import Foundation

/// Recordings on their way to a transcript with Hex, one at a time: first the ones the person asked for, then, while it is
/// on, the newest without a transcript. Main thread.
final class HexQueue: ObservableObject {
    enum Job: Equatable {
        case waiting, downloading
        /// 0 to 1
        case transcribing(Double)
        case failed(String)
    }

    struct Hooks {
        /// Everything in the library, newest first.
        var recordings: () -> [LibraryRecording] = { [] }
        var dictations: () -> Set<String> = { [] }
        /// Whether to transcribe without being asked.
        var isOn: () -> Bool = { false }
        /// Another device transcribes new recordings by itself.
        var isCovered: () -> Bool = { false }
        /// Hex can take recordings.
        var isReachable: () -> Bool = { false }
        /// Someone is dictating, and that goes first.
        var isHeld: () -> Bool = { false }
        /// The Mac saves power; what the person asked for is done anyway.
        var isResting: () -> Bool = { false }
        /// A copy of a recording's audio, downloaded and checked. The queue deletes it.
        var audio: (LibraryRecording) async throws -> URL = { _ in throw CancellationError() }
        var transcribe: (_ audio: URL, _ progress: @escaping @MainActor (Double) -> Void) async throws -> (transcript: TranscriptText, model: String)
            = { _, _ in throw CancellationError() }
        /// The date is when the transcript counts as made.
        var save: (LibraryRecording, TranscriptText, _ model: String, Date) -> Void = { _, _, _, _ in }
    }

    /// A recording on its way, and the version of its transcript a new one may replace: the one there was when the person
    /// asked, or none.
    private struct Wanted {
        let id: String
        var isAsked: Bool
        var replaces: String?
    }

    /// By audio checksum.
    @Published private(set) var jobs: [String: Job] = [:]
    /// How many recordings it will do by itself, the one in progress included.
    @Published private(set) var left = 0
    /// What keeps Hex from working although it is running.
    @Published private(set) var problem: String?
    /// The recording being transcribed.
    @Published private(set) var working: String?

    private let hooks: Hooks
    private var asked: [Wanted] = []
    private var current: (wanted: Wanted, task: Task<Void, Never>)?
    private var timer: Timer?
    /// When a recording was last tried by itself. Whatever came of it, even a transcript that couldn't be saved, the next
    /// try is an hour later.
    private var tried: [String: Date] = [:]
    /// Stopped by the person, so they aren't started again by themselves.
    private var declined = Set<String>()
    /// Recording IDs this Mac fetched from the Pocket itself.
    private var own = Set<String>()
    private var pausedUntil = Date.distantPast
    /// Hex may just have been opened for what was asked for, and needs a moment.
    private var opensUntil = Date.distantPast

    init(hooks: Hooks) { self.hooks = hooks }

    // MARK: Asking

    /// The person wants this one, whatever the switch says.
    func transcribe(_ recording: LibraryRecording) {
        let id = recording.id, wanted = Wanted(id: id, isAsked: true, replaces: (find(id) ?? recording).transcript?.updatedAt)
        declined.remove(id)
        tried[id] = nil
        if current?.wanted.id == id { current?.wanted = wanted; return }
        guard !asked.contains(where: { $0.id == id }) else { return }
        asked.append(wanted)
        jobs[id] = .waiting
        opensUntil = Date().addingTimeInterval(30)
        changed()
    }

    func cancel(_ id: String) {
        declined.insert(id)
        asked.removeAll { $0.id == id }
        if current?.wanted.id == id { current?.task.cancel() } else { jobs[id] = nil }
        changed()
    }

    /// This Mac brought the recording into the library, so no other device transcribes it.
    func fetched(_ id: String) { own.insert(id) }

    /// Whether a recording gets its turn without being asked for.
    func isExpected(_ recording: LibraryRecording) -> Bool { waiting().contains { $0.id == recording.id } }

    // MARK: Working

    /// The library, a setting, Hex or the power changed.
    func changed() {
        if let current, !current.wanted.isAsked, !hooks.isOn() { current.task.cancel() }
        let next = waiting()
        if left != next.count { left = next.count }
        if !hooks.isOn(), problem != nil { problem = nil }
        guard current == nil else { return }
        timer?.invalidate()
        while let wanted = asked.first {
            if let recording = find(wanted.id), recording.audioPath != nil {
                if hooks.isReachable() || opensUntil < Date() { return begin(recording, wanted) }
                return look(after: 1)
            }
            asked.removeFirst()
            jobs[wanted.id] = nil
        }
        guard let first = next.first else { return }
        if hooks.isReachable(), !hooks.isHeld(), !hooks.isResting(), pausedUntil < Date() {
            return begin(first, Wanted(id: first.id, isAsked: false))
        }
        look(after: 60)
    }

    private func look(after seconds: TimeInterval) {
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.changed() }
    }

    /// Newest first. While another device does this by itself, only what this Mac fetched, and what was left over for a day.
    private func waiting() -> [LibraryRecording] {
        guard hooks.isOn() else { return [] }
        let dictations = hooks.dictations(), isCovered = hooks.isCovered(), now = Date()
        return hooks.recordings().filter { r in
            r.transcript == nil && r.audioPath != nil && !declined.contains(r.id)
                && tried[r.id].map { now.timeIntervalSince($0) > 3600 } ?? true
                && !Clutter.isThrowaway(id: r.manifest.id, seconds: r.manifest.durationSeconds, dictations: dictations)
                && (!isCovered || own.contains(r.manifest.id) || now.timeIntervalSince(r.savedAt ?? r.manifest.startedAt) > 86_400)
        }
    }

    private func find(_ id: String) -> LibraryRecording? { hooks.recordings().first { $0.id == id } }

    private func begin(_ recording: LibraryRecording, _ wanted: Wanted) {
        let id = recording.id
        jobs[id] = .downloading
        working = id
        let task = Task { @MainActor [weak self, hooks] in
            do {
                let audio = try await hooks.audio(recording)
                defer { try? FileManager.default.removeItem(at: audio) }
                try Task.checkCancellation()
                self?.jobs[id] = .transcribing(0)
                let result = try await hooks.transcribe(audio) { if self?.working == id { self?.jobs[id] = .transcribing($0) } }
                try Task.checkCancellation()
                self?.finish(id, result)
            } catch { self?.end(id, error) }
        }
        current = (wanted, task)
    }

    private func finish(_ id: String, _ result: (transcript: TranscriptText, model: String)) {
        // The recording may have been deleted meanwhile.
        guard let wanted = current?.wanted, let recording = find(id) else { return end(id, nil) }
        do {
            if let date = try Self.date(of: result.transcript, for: recording, wanted) {
                hooks.save(recording, result.transcript, result.model, date)
            }
            end(id, nil)
        } catch { end(id, error) }
    }

    /// When a new transcript counts as made; nil when what is there already stays. It never takes the place of one the
    /// person hasn't seen, and never of words when it has none itself.
    private static func date(of new: TranscriptText, for recording: LibraryRecording, _ wanted: Wanted) throws -> Date? {
        guard recording.transcript?.updatedAt == wanted.replaces else {
            // Another device was faster.
            guard wanted.replaces != nil else { return nil }
            throw HexControl.Failure(message: "This transcript changed while Hex was working, so it was kept. Transcribe it again to replace it.")
        }
        guard recording.transcript != nil else { return recording.firstVersion(isAsked: wanted.isAsked) }
        guard new.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return Date() }
        guard recording.spoken != nil else { return nil }
        throw HexControl.Failure(message: "Hex found no words this time, so the transcript stays as it was.")
    }

    private func end(_ id: String, _ error: Error?) {
        let isAsked = current?.wanted.isAsked == true
        current = nil
        working = nil
        asked.removeAll { $0.id == id }
        jobs[id] = nil
        switch error {
        case nil:
            problem = nil
            tried[id] = Date()
        case is CancellationError: break
        case let failure as HexControl.Failure where failure.isAboutHex && !isAsked:
            // The others would fail as well: wait for Hex.
            problem = failure.message
            pausedUntil = Date().addingTimeInterval(60)
        case let failure?:
            jobs[id] = .failed(failure.localizedDescription)
            tried[id] = Date()
        }
        changed()
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(jobs: [String: Job], left: Int) {
        self.jobs = jobs
        self.left = left
        working = jobs.first { if case .transcribing = $0.value { return true } else { return false } }?.key
    }
}
