import AppKit
import Foundation
import UniformTypeIdentifiers

/// The library on this Mac: the one Open Pocket on iPhone keeps in iCloud, or a folder of its own in the download without
/// iCloud. Kept current while the app runs. A change shows at once and is saved in the background. Main thread.
final class RecordingsStore: ObservableObject {
    enum Source: Equatable {
        case iCloud(String)
        /// The Developer ID download has no iCloud container and keeps its recordings in Application Support.
        case mac
        /// A local folder laid out like the container's `Documents/` (`--recordings-folder`).
        case folder(URL)
        /// `--snapshot` renders: nothing is read or saved.
        case preview
    }

    enum Status: Equatable { case idle, signedOut, unavailable, looking, ready }

    /// Shared with Open Pocket on iPhone (plugins/with-icloud.js).
    static let containerID = "iCloud.com.nestorcodecrafters.openpocket"

    static var launchSource: Source {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--recordings-folder"), i + 1 < args.count {
            return .folder(URL(fileURLWithPath: args[i + 1]))
        }
        if args.contains("--snapshot") { return .preview }
        return Distribution.appStore ? .iCloud(containerID) : .mac
    }

    @Published private(set) var status: Status = .idle
    /// Everything that isn't deleted, newest first.
    @Published private(set) var snapshot = LibrarySnapshot()
    /// The list a person reads, and what is kept out of its way.
    @Published private(set) var listed: [LibraryRecording] = []
    @Published private(set) var clutter: [LibraryRecording] = []
    @Published private(set) var selection: String?
    /// A change that couldn't be saved.
    @Published var problem: String?

    let player = RecordingPlayer()
    let records: SharedRecords
    /// After every look at the library, and after every change.
    var onChange: (() -> Void)?

    private let source: Source
    private var library: Library?
    private var connected = Date.distantFuture
    private var watcher: ICloudWatcher?
    private var identityObserver: NSObjectProtocol?
    private let queue = DispatchQueue(label: "recordings.library", qos: .userInitiated)
    private var isScanning = false
    private var scanAgain = false
    /// Goes up with every change, so a scan that began before it isn't shown.
    private var version = 0
    /// Deletions that failed this session, so they aren't tried over and over.
    private var failedDeletions = Set<String>()
    /// Transcripts this Mac wrote this session. The next correction replaces them for good.
    private var ownTranscripts: [String: [String]] = [:]

    /// Used on `queue` only.
    private final class Library: @unchecked Sendable {
        let folder: ArchiveFolder
        let writer: LibraryWriter
        let cache = ArtifactCache()

        init(_ root: URL) {
            let folder = ArchiveFolder(root: root)
            self.folder = folder
            writer = LibraryWriter(root: root, known: folder.known)
        }

        func scan() -> LibrarySnapshot { LibraryBuilder.build(files: folder.list(), cache: cache, read: folder.read) }
    }

    init(source: Source) {
        self.source = source
        records = SharedRecords(file: Self.file("records.json", for: source))
    }

    /// Where this Mac keeps something of its own about the library; nil where nothing may be saved.
    func supportFile(_ name: String) -> URL? { Self.file(name, for: source) }

    private static func file(_ name: String, for source: Source) -> URL? {
        switch source {
        case .iCloud, .mac: return support.appendingPathComponent(name)
        case .folder(let url): return url.deletingLastPathComponent().appendingPathComponent(name)
        case .preview: return nil
        }
    }

    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("OpenPocket", isDirectory: true)

    var selected: LibraryRecording? { snapshot.recordings.first { $0.id == selection } }
    /// Recordings are shared with the person's other devices, not only kept on this Mac.
    var isShared: Bool { source != .mac }
    var folder: ArchiveFolder? { library?.folder }
    /// Whether the library is known well enough to tell a new recording from one that is only still arriving. A file iCloud
    /// never delivers doesn't hold that up for more than ten minutes.
    var isSettled: Bool {
        status == .ready && watcher?.gathered ?? true && (snapshot.unknown == 0 || Date().timeIntervalSince(connected) > 600)
    }

    func select(_ id: String?) {
        selection = id
        player.select(selected, in: folder, watcher: watcher)
    }

    /// The recording's audio in Finder, or its folder while the audio is still only in iCloud.
    func showInFinder(_ recording: LibraryRecording) {
        guard let folder, let path = recording.audioPath else { return }
        let isHere = folder.isDownloaded(path), url = folder.url(path)
        if !isHere { folder.startDownloading(path) }
        NSWorkspace.shared.activateFileViewerSelecting([isHere ? url : url.deletingLastPathComponent()])
    }

    /// Apps on this Mac that open audio. Apple's own only play it.
    static var audioApps: [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: UTType.mp3).filter {
            guard let id = Bundle(url: $0)?.bundleIdentifier else { return false }
            return !id.hasPrefix("com.apple.") && id != Bundle.main.bundleIdentifier
        }
    }

    func open(_ recording: LibraryRecording, with app: URL) {
        guard let folder, let path = recording.audioPath else { return }
        NSWorkspace.shared.open([folder.url(path)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func showLibraryInFinder() { if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder.root]) } }

    // MARK: Finding the library

    func connect() {
        guard library == nil, status != .looking else { return }
        failedDeletions = []
        switch source {
        case .preview: return
        case .mac: attach(Self.support.appendingPathComponent("Library/Documents", isDirectory: true))
        case .folder(let url): attach(url)
        case .iCloud(let id):
            if identityObserver == nil {
                identityObserver = NotificationCenter.default.addObserver(forName: .NSUbiquityIdentityDidChange,
                                                                          object: nil, queue: .main) { [weak self] _ in
                    self?.disconnect()
                    self?.connect()
                }
            }
            guard FileManager.default.ubiquityIdentityToken != nil else { status = .signedOut; return }
            status = .looking
            // Apple says not to look the container up on the main thread; it can take a while.
            queue.async { [weak self] in
                let container = FileManager.default.url(forUbiquityContainerIdentifier: id)
                DispatchQueue.main.async {
                    guard let self, self.status == .looking, self.library == nil else { return }
                    guard let container else { self.status = .unavailable; return }
                    let watcher = ICloudWatcher()
                    watcher.onChange = { [weak self] in self?.scan() }
                    self.watcher = watcher
                    watcher.start()
                    // The first recording of any device creates Documents/; until then the library is just empty.
                    self.attach(container.appendingPathComponent("Documents", isDirectory: true))
                }
            }
        }
    }

    private func attach(_ root: URL) {
        library = Library(root)
        connected = Date()
        status = .looking
        scan()
    }

    private func disconnect() {
        watcher?.stop()
        watcher = nil
        library = nil
        status = .idle
        show(LibrarySnapshot())
        select(nil)
    }

    // MARK: Looking

    /// Lists and reads on a background queue; changes that arrive meanwhile get one more pass.
    func scan() {
        guard let library else { return }
        if isScanning { scanAgain = true; return }
        isScanning = true
        let started = version, began = Date()
        queue.async {
            let (notes, unread) = library.writer.deviceNotes(), found = library.scan()
            DispatchQueue.main.async {
                self.isScanning = false
                guard self.library === library else { return }
                if started == self.version { self.finish(found, notes, unread, library) } else { self.scanAgain = true }
                guard self.scanAgain else { return }
                self.scanAgain = false
                // While iCloud is busy, looking takes at most a third of the time.
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, Date().timeIntervalSince(began) * 2)) { self.scan() }
            }
        }
    }

    private func finish(_ found: LibrarySnapshot, _ notes: [String: DeviceNote], _ unread: Set<String>, _ library: Library) {
        let isNews = records.adopt(notes, unread: unread)
        if !unread.contains(records.id), records.note.differs(from: notes[records.id]) {
            var note = records.note
            note.updatedAt = RecordingArchive.now()
            let id = records.id
            queue.async { try? library.writer.writeNote(note, id: id) }
        }
        applyDeletions(found, library)
        prune(found, library)
        show(found)
        if watcher?.gathered ?? true || !found.recordings.isEmpty { status = .ready }
        if selected == nil { select(listed.first?.id) } else { player.select(selected, in: library.folder, watcher: watcher) }
        if isNews { objectWillChange.send() }
        onChange?()
    }

    /// Without what was deleted on any device. Audio alone may be deleted too.
    private func show(_ found: LibrarySnapshot) {
        var next = found
        next.recordings = found.recordings.compactMap { item in
            guard let deletion = records.deletions[item.manifest.id] else { return item }
            guard deletion.keepText else { return nil }
            var kept = item
            kept.audioPath = nil
            return kept
        }
        if next != snapshot { snapshot = next }
        sort()
    }

    private func sort() {
        let isClutter = { [dictations = records.dictations] in Clutter.contains($0, dictations: dictations) }
        let (away, list) = (snapshot.recordings.filter(isClutter), snapshot.recordings.filter { !isClutter($0) })
        if list != listed { listed = list }
        if away != clutter { clutter = away }
    }

    private func applyDeletions(_ found: LibrarySnapshot, _ library: Library) {
        var work: [(sha: String, folder: String, keepText: Bool)] = []
        for item in found.recordings {
            guard let deletion = records.deletions[item.manifest.id], !deletion.keepText || item.audioPath != nil else { continue }
            for folder in item.folders where !failedDeletions.contains("\(folder) \(deletion.keepText)") {
                work.append((item.id, folder, deletion.keepText))
            }
        }
        guard !work.isEmpty else { return }
        queue.async {
            var failed: [String] = [], reason: Error?, isNews = false
            for item in work {
                do {
                    try library.writer.remove(item.sha, in: item.folder, keepText: item.keepText)
                    isNews = true
                } catch is LibraryWriter.Moved { isNews = true }
                // iCloud was asked for it, and the watcher tells when it is here.
                catch ICloudError.pending {}
                catch { failed.append("\(item.folder) \(item.keepText)"); reason = error }
            }
            DispatchQueue.main.async {
                self.failedDeletions.formUnion(failed)
                if let reason { self.problem = "Not everything you deleted is gone from the library yet. Open Pocket tries again the next time it starts. \(Self.text(of: reason))" }
                if isNews { self.scan() }
            }
        }
    }

    /// Earlier versions of a transcript stay for a day after they were replaced, in case two devices edited the same one.
    private func prune(_ found: LibrarySnapshot, _ library: Library) {
        let old = found.replaced.filter { Date().timeIntervalSince($0.since) > 86_400 }
        guard !old.isEmpty else { return }
        queue.async { for item in old where library.writer.isUploaded(item.by) { try? library.writer.removeTranscript(item.path) } }
    }

    // MARK: Changing

    /// One recording's new documents, and how it looks with them.
    struct Change {
        let recording: LibraryRecording
        let documents: [RecordingArchive.Document]
        let apply: (inout LibraryRecording) -> Void
    }

    /// Shows changes at once and saves them. Should that fail, the next look brings back what is saved, and `failed` gets
    /// the chance to keep what the person typed.
    func save(_ changes: [Change], failed: (() -> Void)? = nil) {
        guard !changes.isEmpty else { return }
        version += 1
        var next = snapshot
        for change in changes {
            guard let index = next.recordings.firstIndex(where: { $0.id == change.recording.id }) else { continue }
            change.apply(&next.recordings[index])
        }
        snapshot = next
        sort()
        player.select(selected, in: folder, watcher: watcher)
        onChange?()
        guard let library else { return }
        let own = ownTranscripts
        queue.async {
            var failure: Error?, written: [String: [String]] = [:]
            for change in changes {
                let id = change.recording.id
                do {
                    let folder: String
                    do { folder = try library.writer.put(change.documents, for: id, in: change.recording.folders) }
                    catch is LibraryWriter.Moved {
                        let folders = library.scan().recordings.first { $0.id == id }?.folders ?? []
                        folder = try library.writer.put(change.documents, for: id, in: folders)
                    }
                    let transcripts = change.documents.map(\.leaf).filter { $0.hasSuffix(".json") && ($0.hasPrefix("transcript-") || $0.hasPrefix("lines-")) }
                    guard !transcripts.isEmpty else { continue }
                    for leaf in own[id] ?? [] where !transcripts.contains(leaf) { try? library.writer.removeTranscript("\(folder)/\(leaf)") }
                    written[id] = transcripts
                } catch { failure = error }
            }
            DispatchQueue.main.async {
                self.ownTranscripts.merge(written) { $1 }
                if let failure {
                    self.problem = "This change couldn’t be saved. \(Self.text(of: failure))"
                    failed?()
                }
                self.scan()
            }
        }
    }

    private static func text(of error: Error) -> String {
        guard case ICloudError.pending = error else { return error.localizedDescription }
        return "iCloud is still bringing this recording to your Mac. Try again in a moment."
    }

    /// Waits for what is being saved, before the app quits.
    func finishSaving(within seconds: Double = 5) {
        let isDone = DispatchSemaphore(value: 0)
        queue.async { isDone.signal() }
        _ = isDone.wait(timeout: .now() + seconds)
    }

    /// A whole new transcript is about to replace this one, so it stays for a day like one from another device.
    func keepTranscript(of id: String) { ownTranscripts[id] = nil }

    /// Adds a recording that came from the Pocket. The file is moved.
    func add(_ audio: URL, _ manifest: RecordingArchive.Manifest) async throws {
        guard let library else { throw ICloudError.unavailable }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async { done.resume(with: Result { _ = try library.writer.add(audio, manifest) }) }
        }
        await MainActor.run {
            version += 1
            scan()
        }
    }

    /// Deletes recordings here, in iCloud, and on every other device and the Pocket once they connect.
    func delete(_ items: [LibraryRecording], keepText: Bool) {
        do { try records.delete(items.map(\.manifest.id), keepText: keepText) }
        catch {
            problem = "Nothing was deleted: this Mac couldn’t save the change. Free some storage and try again."
            return
        }
        version += 1
        // The next recording in the list takes the place of a deleted one, so a person can go on from there.
        let gone = keepText ? [] : Set(items.map(\.id)), order = (listed + clutter).map(\.id)
        let at = selection.flatMap { order.firstIndex(of: $0) }
        show(snapshot)
        if let selection, gone.contains(selection) {
            let next = at.flatMap { at in order[at...].first { !gone.contains($0) } ?? order[..<at].last { !gone.contains($0) } }
            select(next)
        } else { player.select(selected, in: folder, watcher: watcher) }
        onChange?()
        scan()
    }

    /// What this Mac does by itself, for the other devices.
    func describe(transcribes: Bool, fetches: Bool, usesPocket: Bool) {
        let name = Host.current().localizedName ?? "Mac"
        if records.describe(name: name, transcribes: transcribes, fetches: fetches, usesPocket: usesPocket) { scan() }
    }

    func addDictations(_ ids: [String]) {
        guard !Set(ids).isSubset(of: records.dictations) else { return }
        records.addDictations(ids)
        sort()
        scan()
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(status: Status, snapshot: LibrarySnapshot = LibrarySnapshot(), selection: String? = nil) {
        self.status = status
        self.snapshot = snapshot
        sort()
        self.selection = selection ?? listed.first?.id
        player.applyPreview(duration: selected?.manifest.durationSeconds ?? 0)
    }
}
