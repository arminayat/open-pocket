import Foundation

/// A library in a temporary folder, written and read the way the app does it.
@MainActor
final class SampleLibrary {
    typealias A = RecordingArchive
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("openpocket-sample-\(UUID().uuidString)")
    lazy var root = base.appendingPathComponent("Documents")
    lazy var writer = LibraryWriter(root: root)

    init() throws { try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true) }
    func remove() { try? FileManager.default.removeItem(at: base) }

    /// Newest first.
    var recordings: [LibraryRecording] {
        let folder = ArchiveFolder(root: root)
        return LibraryBuilder.build(files: folder.list(), read: folder.read).recordings
    }

    func recording(_ stamp: String) -> LibraryRecording { recordings.first { $0.manifest.timestamp == stamp }! }

    /// `stamp` is the start in UTC, as the Pocket names its recordings.
    func add(_ stamp: String, seconds: Int = 60, said: TranscriptText? = nil, title: String? = nil, summary: String? = nil, notes: String? = nil) throws {
        let audio = base.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data("audio \(stamp)".utf8).write(to: audio)
        let manifest = try LibraryChecks.manifest(stamp, audio, seconds: seconds), folder = try writer.add(audio, manifest)
        var documents: [A.Document] = []
        if let said { documents += try A.transcriptDocuments(said, provider: "groq", model: "whisper", updatedAt: A.now()) }
        if let summary { documents += try A.summaryDocuments(title: title ?? "", text: summary, provider: "openai", model: "gpt", updatedAt: A.now()) }
        if let notes { documents += try A.noteDocuments(notes, updatedAt: A.now()) }
        if !documents.isEmpty { try writer.put(documents, for: manifest.sha256, in: [folder]) }
    }
}
