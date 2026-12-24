import Foundation

/// Brings new recordings from the Pocket into the library while nobody needs the Pocket, and deletes there what was deleted
/// on any device. Main thread.
final class PocketDownloads: ObservableObject {
    struct Receiving: Equatable {
        let file: RecorderFile
        let began: Date
        var received = 0
        var expected = 0
        /// 0 to 1
        var fraction: Double { expected > 0 ? min(1, Double(received) / Double(expected)) : 0 }

        /// Seconds to go, once there is enough to tell.
        func left(now: Date = Date()) -> Double? {
            let passed = now.timeIntervalSince(began)
            return passed > 5 && received > 0 ? passed / Double(received) * Double(expected - received) : nil
        }
    }

    /// What is known about the person's recordings.
    struct Library {
        /// Nil until it can be told whether a recording is in it.
        var known: Set<String>?
        var deletions: [String: Deletion] = [:]
        var dictations: Set<String> = []
        /// Fetched however short they are and whatever is set.
        var wanted: Set<String> = []
        /// Other devices put recordings into it too, and theirs take a moment to arrive.
        var isShared = false
    }

    struct Hooks {
        /// Nil while no Pocket is connected.
        var session: () -> PocketSession? = { nil }
        /// Nobody records, dictates or uses gestures.
        var isFree: () -> Bool = { false }
        /// Whether to fetch recordings without being asked; nil while the person hasn't decided.
        var isOn: () -> Bool? = { false }
        var library: () -> Library = { Library() }
        var download: (_ file: RecorderFile, _ to: URL, _ progress: @escaping (Int, Int) -> Void) async throws -> Int = { _, _, _ in 0 }
        var save: (URL, RecordingArchive.Manifest) async throws -> Void = { _, _ in }
        /// Everything on the Pocket, for finding out which recordings were dictations made before the app kept a list.
        var listed: ([RecorderFile]) -> Void = { _ in }
    }

    @Published private(set) var receiving: Receiving?
    /// New on the Pocket and not fetched yet, newest first.
    @Published private(set) var waiting: [RecorderFile] = []
    /// Some of them may be on their way through iCloud already.
    @Published private(set) var isAskingICloud = false
    @Published private(set) var problem: String?

    private let hooks: Hooks
    /// How long recordings of other devices may take through iCloud before this Mac fetches them itself.
    private let patience: TimeInterval
    private var timer: Timer?
    private var task: Task<Void, Never>?
    /// What is on the Pocket. Asked for on every connection and after each recording, not in between: that costs its battery.
    private var files: [RecorderFile] = []
    private var hasSeenAll = false
    private var isOutdated = true
    private var firstSeen: [String: Date] = [:]
    /// Made while this Mac was connected, so no other device can have them.
    private var own = Set<String>()
    /// Put into the library. It takes a moment until they are found there.
    private var saved = Set<String>()
    /// Deleted by the person, but the Pocket didn't do it. The next connection tries again; until then they hold nothing up.
    private var kept = Set<String>()
    private var failures: [String: (count: Int, last: Date)] = [:]
    /// The person asked for what is on the Pocket now, whatever the setting says.
    private var isWanted = false
    /// The button was pressed during a transfer; it starts over after some quiet, longer each time.
    private var interruptions = 0
    private var quietUntil = Date.distantPast

    init(patience: TimeInterval = 180, hooks: Hooks) {
        self.patience = patience
        self.hooks = hooks
    }

    // MARK: What happens around it

    func connected() {
        (hasSeenAll, isOutdated, kept) = (false, true, [])
        look(after: 4)
    }

    func disconnected() {
        timer?.invalidate()
        isWanted = false
        if !waiting.isEmpty { waiting = [] }
        if isAskingICloud { isAskingICloud = false }
    }

    /// `stamp` names a recording the Pocket has just begun.
    func started(_ stamp: String) {
        if let day = Self.day(of: stamp) { own.insert("\(day)/\(stamp)") }
    }

    /// The Pocket needs a moment to put a recording away.
    func stopped() {
        isOutdated = true
        look(after: 2.5)
    }

    /// The library or the settings changed.
    func changed() { if task == nil, hooks.session() != nil { look(after: 1) } }

    /// The person asked for it.
    func fetchNow() {
        isWanted = true
        failures = [:]
        interruptions = 0
        quietUntil = .distantPast
        problem = nil
        isOutdated = true
        look(after: 0)
    }

    func look(after seconds: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: max(0.01, seconds), repeats: false) { [weak self] _ in self?.begin() }
    }

    private func begin() {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            let next = await self.work()
            self.task = nil
            if let next, self.hooks.session() != nil { self.look(after: next) }
        }
    }

    // MARK: Work

    /// Looks once and fetches what may be fetched. Returns when to look again, nil when nothing is left to do.
    @MainActor
    private func work() async -> TimeInterval? {
        guard let session = hooks.session(), hooks.isFree(), !session.isBusy, hooks.library().known != nil else { return 5 }
        let quiet = quietUntil.timeIntervalSinceNow
        guard quiet <= 0 else { return quiet + 0.1 }
        do {
            if isOutdated {
                // It is out of date again when a recording ends meanwhile.
                isOutdated = false
                let found = try await session.recordings(latestDays: hasSeenAll ? 2 : nil)
                // Of the days before those nothing new was said.
                files = found + (hasSeenAll ? files.filter { $0.date < found.map(\.date).min() ?? "z" } : [])
                hasSeenAll = true
                hooks.listed(files)
                for file in files where firstSeen[file.id] == nil { firstSeen[file.id] = Date() }
            }
            try await deleteDeleted(session)
            findNew()
            while let file = next() {
                guard hooks.isFree(), hooks.session() === session else { return 5 }
                try await fetch(file)
                findNew()
            }
            if isOutdated { return 2.5 }
            isWanted = false
            let isShared = hooks.library().isShared
            isAskingICloud = hooks.isOn() == true && waiting.contains { mustWait($0, isShared) }
            return isAskingICloud ? patience / 12 : waiting.isEmpty || hooks.isOn() != true ? nil : 15 * 60
        } catch {
            isOutdated = true
            return hooks.session() === session ? 30 : 5
        }
    }

    /// What isn't in the library. Asked anew after each recording, because iCloud may have delivered some meanwhile.
    private func findNew() {
        let library = hooks.library()
        let new = files.filter { file in
            library.known?.contains(file.id) == false && !saved.contains(file.id) && library.deletions[file.id] == nil
                && (library.wanted.contains(file.id) || !Clutter.isThrowaway(id: file.id, seconds: Double(file.seconds), dictations: library.dictations))
        }
        if new != waiting { waiting = new }
    }

    /// The recording to fetch now, if any.
    private func next() -> RecorderFile? {
        let library = hooks.library(), isOn = hooks.isOn() == true
        return waiting.first { file in
            guard isWanted || library.wanted.contains(file.id) || (isOn && !mustWait(file, library.isShared)) else { return false }
            guard let failure = failures[file.id] else { return true }
            return failure.count < 2 || Date().timeIntervalSince(failure.last) > 30 * 60
        }
    }

    /// Another device may have fetched it already, and it takes a moment to arrive through iCloud.
    private func mustWait(_ file: RecorderFile, _ isShared: Bool) -> Bool {
        isShared && !own.contains(file.id) && Date().timeIntervalSince(firstSeen[file.id] ?? Date()) < patience
    }

    @MainActor
    private func deleteDeleted(_ session: PocketSession) async throws {
        let deletions = hooks.library().deletions
        for file in files where deletions[file.id] != nil && !kept.contains(file.id) && hooks.isFree() {
            do {
                try await session.delete(file)
                files.removeAll { $0.id == file.id }
            } catch PocketFault.recording { return } catch let fault as PocketFault where ![.disconnected, .cancelled, .busy].contains(fault) {
                log.error("the Pocket kept a deleted recording: \(fault.message, privacy: .public)")
                kept.insert(file.id)
            }
        }
    }

    @MainActor
    private func fetch(_ file: RecorderFile) async throws {
        let part = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-\(UUID().uuidString).mp3")
        defer {
            receiving = nil
            try? FileManager.default.removeItem(at: part)
        }
        receiving = Receiving(file: file, began: Date())
        problem = nil
        do {
            _ = try await hooks.download(file, part) { [weak self] received, expected in
                guard let self, var now = self.receiving else { return }
                // Several times a second is enough for the eye.
                guard received == expected || received - now.received > max(4096, expected / 200) else { return }
                (now.received, now.expected) = (received, expected)
                self.receiving = now
            }
            let manifest = try await Task.detached {
                try RecordingArchive.manifest(id: file.id, date: file.date, stamp: file.stamp, seconds: file.seconds, audio: part)
            }.value
            try await hooks.save(part, manifest)
            saved.insert(file.id)
            failures[file.id] = nil
            interruptions = 0
        } catch {
            if !hooks.isFree() || error as? PocketFault == .cancelled {
                interruptions += 1
                quietUntil = Date().addingTimeInterval([20, 60, 180, 600][min(interruptions, 4) - 1])
            } else {
                failures[file.id] = ((failures[file.id]?.count ?? 0) + 1, Date())
                if error as? PocketFault != .disconnected { problem = error.localizedDescription }
            }
            throw error
        }
    }

    /// The day the Pocket files a recording under, from its name.
    static func day(of stamp: String) -> String? {
        guard let start = PocketWire.start(of: stamp) else { return nil }
        let clock = PocketWire.clock(start)
        return "\(clock.prefix(4))-\(clock.dropFirst(4).prefix(2))-\(clock.dropFirst(6).prefix(2))"
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(receiving: Receiving? = nil, waiting: [RecorderFile] = [], isAskingICloud: Bool = false, problem: String? = nil) {
        (self.receiving, self.waiting, self.isAskingICloud, self.problem) = (receiving, waiting, isAskingICloud, problem)
    }
}
