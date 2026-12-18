import Foundation

/// Transcripts made on this Mac with Hex for recordings the iPhone hasn't transcribed. Kept only on this
/// Mac (Application Support/OpenPocket/transcripts/<audio sha256>.json); the iCloud folder stays read
/// only. Main thread.
final class MacTranscripts: ObservableObject {
    struct Entry: Codable, Equatable {
        let text: String
        let model: String
        let createdAt: Date
    }

    enum Job: Equatable {
        case downloading
        case transcribing(Double)
        case failed(String)
    }

    @Published private(set) var entries: [String: Entry] = [:]
    @Published private(set) var jobs: [String: Job] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    private let dir: URL

    init(dir: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("OpenPocket/transcripts", isDirectory: true)) {
        self.dir = dir
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let entry = try? Self.decoder.decode(Entry.self, from: data) {
                entries[file.deletingPathExtension().lastPathComponent] = entry
            }
        }
    }

    func transcribe(_ recording: LibraryRecording, in folder: ArchiveFolder) {
        let id = recording.id
        guard tasks[id] == nil, let path = recording.audioPath else { return }
        jobs[id] = .downloading
        tasks[id] = Task { @MainActor in
            defer { self.tasks[id] = nil }
            do {
                let copy = try await Self.localCopy(recording, path: path, folder: folder)
                defer { try? FileManager.default.removeItem(at: copy) }
                self.jobs[id] = .transcribing(0)
                let result = try await HexTranscriber.transcribe(copy) { fraction in
                    Task { @MainActor in if self.tasks[id] != nil { self.jobs[id] = .transcribing(fraction) } }
                }
                guard !result.text.isEmpty else { throw HexControl.Failure(message: "Hex heard no speech in this recording.") }
                try self.save(Entry(text: result.text, model: result.model, createdAt: Date()), for: id)
                self.jobs[id] = nil
            } catch is CancellationError {
                self.jobs[id] = nil
            } catch {
                self.jobs[id] = .failed(error.localizedDescription)
            }
        }
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel()
    }

    private func save(_ entry: Entry, for id: String) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Self.encoder.encode(entry).write(to: dir.appendingPathComponent("\(id).json"), options: .atomic)
        entries[id] = entry
    }

    /// Downloads the audio if needed, checks it against the recording and copies it out of iCloud, so
    /// a long transcription doesn't hold a coordinated read open.
    private static func localCopy(_ r: LibraryRecording, path: String, folder: ArchiveFolder) async throws -> URL {
        if !folder.isDownloaded(path) {
            folder.startDownloading(path)
            var waited = 0
            while !folder.isDownloaded(path) {
                try await Task.sleep(nanoseconds: 1_000_000_000)
                waited += 1
                if waited > 15 * 60 { throw HexControl.Failure(message: "The audio didn't download from iCloud. Try again.") }
            }
        }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("\(r.id).mp3")
        let ok: Bool = await Task.detached {
            folder.coordinatedRead(path) { url -> Bool in
                guard ArchiveFolder.digest(url, bytes: r.manifest.bytes) == r.manifest.sha256 else { return false }
                try? FileManager.default.removeItem(at: target)
                return (try? FileManager.default.copyItem(at: url, to: target)) != nil
            } ?? false
        }.value
        guard ok else {
            throw HexControl.Failure(message: "This audio doesn't match the recording yet. Open Pocket on your iPhone may still be uploading it.")
        }
        return target
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    /// Sample state for `--snapshot` renders.
    func applyPreview(_ id: String?, job: Job?) {
        guard let id else { return }
        jobs[id] = job
    }
}
