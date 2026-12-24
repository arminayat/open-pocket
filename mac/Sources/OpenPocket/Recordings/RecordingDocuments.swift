import Foundation

/// The files the Mac adds to the library, in the exact form Open Pocket on iPhone reads. Every document is parsed again
/// before it counts, so nothing gets out that another device would refuse.
extension RecordingArchive {
    struct Document {
        let leaf: String
        let data: Data
    }

    /// A transcript as it is stored: older versions of the iPhone app read only the plain one from a provider they know,
    /// times and transcripts from other apps go into `lines`.
    static func transcriptDocuments(_ transcript: TranscriptText, provider: String, model: String, updatedAt: String) throws -> [Document] {
        var documents: [Document] = []
        let isProvider = transcriptionProviders.contains(provider), hasLines = !transcript.marks.isEmpty || !isProvider
        if isProvider {
            let plain = try document(.transcript, ["text": transcript.text, "provider": provider, "model": model], updatedAt)
            documents += hasLines ? [plain] : [plain, copy(of: plain, transcript.text)]
        }
        if hasLines {
            let lines = try document(.lines, ["text": transcript.text, "source": provider, "model": model,
                                              "marks": transcript.marks, "speakers": transcript.speakers], updatedAt)
            documents += [lines, copy(of: lines, transcript.readable(times: true))]
        }
        return documents
    }

    static func summaryDocuments(title: String, text: String, provider: String, model: String, updatedAt: String) throws -> [Document] {
        let summary = try document(.summary, ["title": title, "text": text, "provider": provider, "model": model], updatedAt)
        return [summary, copy(of: summary, "# \(title)\n\n\(text)\n")]
    }

    static func noteDocuments(_ text: String, updatedAt: String) throws -> [Document] {
        let note = try document(.note, ["text": text, "revision": UUID().uuidString.lowercased()], updatedAt)
        return [note, copy(of: note, text)]
    }

    /// What a finished download is, by its own checksum.
    static func manifest(id: String, date: String, stamp: String, seconds: Int, audio: URL) throws -> Manifest {
        let bytes = (try audio.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        let sha = try ICloudPolicy.stream(audio, bytes: Int64(bytes))
        return Manifest(id: id, date: date, timestamp: stamp, durationSeconds: Double(seconds), bytes: bytes, sha256: sha)
    }

    static func manifestDocument(_ m: Manifest) throws -> Document {
        let data = try json(["schema": 1, "id": m.id, "date": m.date, "timestamp": m.timestamp, "bytes": m.bytes, "sha256": m.sha256,
                             "durationSeconds": m.durationSeconds == m.durationSeconds.rounded() ? Int(m.durationSeconds) : m.durationSeconds])
        guard try parseManifest(data) == m else { throw Invalid() }
        return Document(leaf: "recording.json", data: data)
    }

    private static func document(_ kind: Kind, _ fields: [String: Any], _ updatedAt: String) throws -> Document {
        let data = try json(fields.merging(["schema": 1, "kind": kind.rawValue, "updatedAt": updatedAt]) { $1 })
        let document = Document(leaf: "\(kind.rawValue)-\(digest(data)).json", data: data)
        _ = try parseArtifact(data, leaf: document.leaf)
        return document
    }

    /// One copy to read in Finder and Files; Open Pocket only reads the JSON document.
    private static func copy(of document: Document, _ text: String) -> Document {
        let isTranscript = document.leaf.hasPrefix("transcript") || document.leaf.hasPrefix("lines")
        return Document(leaf: document.leaf.dropLast(4) + (isTranscript ? "txt" : "md"), data: Data(text.utf8))
    }

    private static func json(_ value: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// The time of a change, always later than the version it replaces, whatever the clock says.
    static func now(after previous: String? = nil, _ now: Date = Date()) -> String {
        let before = previous.flatMap(date).map { ($0.timeIntervalSince1970 * 1000).rounded() + 1 } ?? 0
        let milliseconds = max((now.timeIntervalSince1970 * 1000).rounded(.down), before)
        // A little more than the exact millisecond, because the formatter cuts off the rest.
        return text(of: Date(timeIntervalSince1970: (milliseconds + 0.3) / 1000))
    }

    /// `2026-12-23/14.05`: a folder per day, then one per recording, in this Mac's time zone. `disambiguate` adds a
    /// short checksum when another recording already has that name.
    static func folderName(_ m: Manifest, disambiguate: Bool = false, zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd/HH.mm"
        return format.string(from: m.startedAt) + (disambiguate ? " (\(m.sha256.prefix(6)))" : "")
    }
}
