import Foundation

/// What a person, Hex or another app changes in a recording. Every change is a new version, so the latest one wins on every
/// device, and undoing one is a new version too.
extension RecordingsStore {
    /// New contents for parts of one recording; nil leaves a part as it is.
    struct Edit {
        let id: String
        var transcript: RecordingArchive.Artifact?
        var summary: RecordingArchive.Artifact?
        var note: String?
    }

    struct Problem: LocalizedError { let errorDescription: String? }

    func recording(_ id: String) -> LibraryRecording? { snapshot.recordings.first { $0.id == id } }

    // MARK: Transcripts

    /// A whole new transcript. `source` is `hex`, `other` or a provider; `date` is when it counts as made. Taking it back
    /// brings the one it replaced again.
    func setTranscript(_ text: TranscriptText, of recording: LibraryRecording, source: String, model: String, date: Date, undo: UndoManager?) {
        var artifact = RecordingArchive.Artifact(kind: .lines, text: text.text, updatedAt: "", provider: source, model: model)
        (artifact.marks, artifact.speakers) = (text.marks, text.speakers)
        keepTranscript(of: recording.id)
        apply([Edit(id: recording.id, transcript: artifact)], named: "Replace Transcript", date: date, undo: recording.transcript == nil ? nil : undo)
    }

    /// The same transcript with a line, a name or a word corrected.
    func editTranscript(of recording: LibraryRecording, _ text: TranscriptText, named name: String, undo: UndoManager?, failed: (() -> Void)? = nil) {
        guard var artifact = recording.transcript, artifact.transcript != text else { return }
        (artifact.text, artifact.marks, artifact.speakers) = (text.text, text.marks, text.speakers)
        apply([Edit(id: recording.id, transcript: artifact)], named: name, undo: undo, failed: failed)
    }

    /// Names given in any transcript, the most used first, to choose from instead of typing them again.
    var speakerNames: [String] {
        var uses: [String: Int] = [:]
        for name in snapshot.recordings.flatMap({ $0.transcript?.speakers ?? [] }) where !name.isEmpty { uses[name, default: 0] += 1 }
        return uses.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
    }

    // MARK: Notes

    func setNote(_ text: String, of recording: LibraryRecording, undo: UndoManager?, failed: (() -> Void)? = nil) {
        guard text != recording.note?.text ?? "" else { return }
        apply([Edit(id: recording.id, note: text)], named: "Edit Notes", undo: undo, failed: failed)
    }

    // MARK: Words

    /// How often a word would change, and in how many recordings.
    func uses(of wrong: String, _ right: String) -> (times: Int, recordings: Int) {
        let counts = snapshot.recordings.map { recording in
            [recording.transcript?.text, recording.summary?.title, recording.summary?.text].compactMap { $0 }
                .reduce(0) { $0 + WordCorrections.replace($1, wrong, right).count }
        }
        return (counts.reduce(0, +), counts.filter { $0 > 0 }.count)
    }

    /// Corrects a word in every transcript, title and summary, and in transcripts still to come.
    func fixWord(_ wrong: String, _ right: String, undo: UndoManager?) {
        let edits = snapshot.recordings.compactMap { recording -> Edit? in
            var edit = Edit(id: recording.id)
            if var transcript = recording.transcript {
                let text = transcript.transcript.correcting(wrong, right)
                if text != transcript.transcript { transcript.text = text.text; edit.transcript = transcript }
            }
            if var summary = recording.summary {
                let title = WordCorrections.replace(summary.title ?? "", wrong, right), text = WordCorrections.replace(summary.text, wrong, right)
                // A title has room for 80 characters.
                if title.count > 0, title.text.utf16.count <= 80 { summary.title = title.text }
                if text.count > 0 { summary.text = text.text }
                if summary != recording.summary { edit.summary = summary }
            }
            return edit.transcript == nil && edit.summary == nil ? nil : edit
        }
        apply(edits, correcting: (wrong, right), named: "Fix “\(wrong)”", undo: undo)
    }

    /// New transcripts keep the word as it is heard. What was corrected stays corrected.
    func forgetWord(_ wrong: String, undo: UndoManager?) { apply([], correcting: (wrong, nil), named: "Remove “\(wrong)”", undo: undo) }

    // MARK: Saving

    /// Shows and saves edits, and can take them back as one step.
    func apply(_ edits: [Edit], correcting word: (wrong: String, right: String?)? = nil, named name: String = "",
               date: Date = Date(), undo: UndoManager? = nil, failed: (() -> Void)? = nil) {
        let before = edits.compactMap { edit in
            recording(edit.id).map { Edit(id: edit.id, transcript: edit.transcript == nil ? nil : $0.transcript,
                                          summary: edit.summary == nil ? nil : $0.summary, note: edit.note == nil ? nil : $0.note?.text ?? "") }
        }
        let previous = word.flatMap { word in records.corrections.first { $0.wrong.lowercased() == word.wrong.lowercased() }?.right }
        do {
            let changes = try edits.compactMap { edit in try recording(edit.id).map { try change($0, edit, date) } }
            if let word { try records.correct(word.wrong, word.right) }
            save(changes, failed: failed)
            if changes.isEmpty { objectWillChange.send(); scan() }
        } catch {
            problem = "This change couldn’t be saved. \(error is RecordingArchive.Invalid ? "It is too long." : error.localizedDescription)"
            failed?()
            return
        }
        undo?.registerUndo(withTarget: self) { store in
            store.apply(before, correcting: word.map { ($0.wrong, previous) }, named: name, undo: undo)
        }
        undo?.setActionName(name)
    }

    private func change(_ recording: LibraryRecording, _ edit: Edit, _ date: Date) throws -> Change {
        var documents: [RecordingArchive.Document] = []
        var transcript: RecordingArchive.Artifact?, summary: RecordingArchive.Artifact?, note: RecordingArchive.Artifact?
        /// What the library holds once the documents are in it.
        func added(_ new: [RecordingArchive.Document]) throws -> RecordingArchive.Artifact? {
            documents += new
            return try new.last { $0.leaf.hasSuffix(".json") }.map { try RecordingArchive.parseArtifact($0.data, leaf: $0.leaf) }
        }
        if let next = edit.transcript {
            transcript = try added(RecordingArchive.transcriptDocuments(next.transcript, provider: next.provider ?? "other", model: next.model ?? "Text",
                                                                        updatedAt: RecordingArchive.now(after: recording.transcript?.updatedAt, date)))
        }
        if let next = edit.summary {
            summary = try added(RecordingArchive.summaryDocuments(title: next.title ?? "", text: next.text, provider: next.provider ?? "", model: next.model ?? "",
                                                                  updatedAt: RecordingArchive.now(after: recording.summary?.updatedAt, date)))
        }
        if let next = edit.note {
            note = try added(RecordingArchive.noteDocuments(next, updatedAt: RecordingArchive.now(after: recording.note?.updatedAt, date)))
        }
        return Change(recording: recording, documents: documents) { [transcript, summary, note] item in
            if let transcript { item.transcript = transcript }
            if let summary { item.summary = summary }
            if let note { item.note = note }
        }
    }

    // MARK: Audio

    /// A copy of a recording's audio outside the library, downloaded first if it is only in iCloud, and checked. The caller
    /// deletes it.
    @MainActor
    func audioCopy(of id: String) async throws -> URL {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("audio-\(UUID().uuidString).mp3")
        for second in 0..<(15 * 60) {
            // The iPhone may rename the folder in between, so the path is asked for each time.
            guard let folder, let recording = recording(id), let path = recording.audioPath else {
                throw Problem(errorDescription: "The audio of this recording is gone.")
            }
            if folder.isDownloaded(path) {
                let (bytes, sha) = (recording.manifest.bytes, recording.id)
                let copied: Bool? = await Task.detached {
                    folder.coordinatedRead(path) { url in
                        guard ArchiveFolder.digest(url, bytes: bytes) == sha else { return false }
                        try FileManager.default.copyItem(at: url, to: target)
                        return true
                    }
                }.value
                if copied == true { return target }
                // Nil when the file couldn't be opened, for example because its folder was just renamed.
                if copied == false || second > 10 {
                    throw Problem(errorDescription: "This audio doesn’t match the recording yet. Your iPhone may still be uploading it.")
                }
            } else if second % 30 == 0 { folder.startDownloading(path) }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw Problem(errorDescription: "The audio didn’t download from iCloud. Try again.")
    }
}
