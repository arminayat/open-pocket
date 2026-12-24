import Foundation

/// Transcripts from Hex that versions before 24 December 2026 kept only on this Mac (`transcripts/<audio checksum>.json`).
/// They move into the library, where the person's other devices have them too.
final class EarlierTranscripts {
    struct Entry: Decodable {
        let text: String
        let model: String
    }

    private let folder: URL
    private var files: [String: URL] = [:]
    private var saved = Set<String>()

    init(folder: URL = RecordingsStore.support.appendingPathComponent("transcripts", isDirectory: true)) {
        self.folder = folder
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "json" { files[file.deletingPathExtension().lastPathComponent] = file }
    }

    /// Hands over each transcript whose recording has none. A file is deleted only once a later start finds its recording
    /// with a transcript, so nothing is lost when saving fails.
    func move(into recordings: [LibraryRecording], save: (LibraryRecording, Entry) -> Void) {
        guard !files.isEmpty else { return }
        for recording in recordings {
            guard let file = files[recording.id], !saved.contains(recording.id) else { continue }
            if recording.transcript != nil {
                try? FileManager.default.removeItem(at: file)
                files[recording.id] = nil
            } else if let entry = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Entry.self, from: $0) }) {
                saved.insert(recording.id)
                save(recording, entry)
            }
        }
    }
}
