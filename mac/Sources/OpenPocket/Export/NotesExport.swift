import AppKit
import Foundation

/// Every recording with something to read as a Markdown note in a folder the person chose: an Obsidian vault, or any other.
/// The files are written by the code the iPhone uses too (`NoteExport`), so both can export into one vault. Main thread.
final class NotesExport: ObservableObject {
    struct Records: Codable, Equatable {
        /// Access to the chosen folder; nil when nothing is exported.
        var bookmark: Data?
        var name = ""
        /// The folder `exported` is about; choosing it again doesn't bring back notes the person deleted there.
        var path = ""
        /// Notes go to a folder of their own in an Obsidian vault.
        var isVault = false
        /// The version of each recording its note was written from; empty when it has to be written once more.
        var exported: [String: String] = [:]
        /// Copy the MP3 beside each note.
        var audio = false
    }

    struct Progress: Equatable { var done: Int; var total: Int }

    /// One note to write.
    private struct Job {
        let note: RecordingNote
        let version: String
        let known: Bool
        let audio: URL?
        /// The audio is still on its way from iCloud, so the note is written once more later.
        let isPartial: Bool
    }

    @Published private(set) var records = Records()
    @Published private(set) var progress: Progress?
    /// Notes iCloud still has to download before they can be compared.
    @Published private(set) var waiting = 0
    @Published var problem: String?

    /// What can be exported now, newest first.
    var recordings: () -> [LibraryRecording] = { [] }
    /// Another device writes summaries, so a new recording waits for its own a little.
    var isSummarizedElsewhere: () -> Bool = { false }
    var folder: () -> ArchiveFolder? = { nil }

    private let file: URL?
    private let queue = DispatchQueue(label: "notes.export", qos: .utility)
    private var timer: Timer?
    private var again = false
    /// How long a note without a title waits for its summary from another device, once its transcript is there.
    static let patience: TimeInterval = 10 * 60

    /// `file` is nil where nothing may be saved, as in `--snapshot` renders.
    init(file: URL?) {
        self.file = file
        if let data = file.flatMap({ try? Data(contentsOf: $0) }), let stored = try? JSONDecoder().decode(Records.self, from: data) { records = stored }
    }

    var isOn: Bool { records.bookmark != nil }
    /// `Vault › Open Pocket`
    var place: String { records.isVault ? "\(records.name) › Open Pocket" : records.name }

    // MARK: Choosing

    func chooseFolder() {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.message = "Choose your Obsidian vault, or any other folder."
        panel.prompt = "Export here"
        if panel.runModal() == .OK, let url = panel.url { use(url) }
    }

    func use(_ url: URL) {
        do {
            let bookmark = try NoteExport.bookmark(for: url), opened = try NoteExport(bookmark: bookmark)
            let isSame = opened.path == records.path
            records = Records(bookmark: bookmark, name: opened.name, path: opened.path,
                              isVault: opened.notes.isVault, exported: isSame ? records.exported : [:], audio: records.audio)
            (problem, waiting) = (nil, 0)
            save()
            run()
        } catch { problem = "The folder couldn’t be opened. \(error.localizedDescription)" }
    }

    /// Notes that were written stay where they are.
    func stop() {
        records.bookmark = nil
        (problem, waiting) = (nil, 0)
        save()
    }

    func setAudio(_ on: Bool) {
        records.audio = on
        // Notes that are already there get their audio too.
        if on { records.exported = records.exported.mapValues { _ in "" } }
        save()
        run()
    }

    // MARK: Writing

    /// The library changed. An edit in progress isn't written word by word.
    func changed() {
        guard isOn else { return }
        look(after: 4)
    }

    private func look(after seconds: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.run() }
    }

    private func run() {
        timer?.invalidate()
        guard let bookmark = records.bookmark else { return }
        guard progress == nil else { again = true; return }
        let jobs = due()
        guard !jobs.isEmpty else { return }
        progress = Progress(done: 0, total: jobs.count)
        let path = records.path
        queue.async { [weak self] in
            var written: [String: String] = [:], waits = 0, failed = 0, problem: String?, opened: Opened?
            do {
                let export = try NoteExport(bookmark: bookmark)
                opened = Opened(renewed: export.renewed, name: export.name, path: export.path)
                for (index, job) in jobs.enumerated() {
                    // Another folder, or none, was chosen meanwhile.
                    let goesOn = DispatchQueue.main.sync { () -> Bool in
                        guard let self, self.records.path == path, self.isOn else { return false }
                        self.progress?.done = index
                        return true
                    }
                    guard goesOn else { break }
                    do {
                        switch try export.write(job.note, known: job.known, audio: job.audio) {
                        case .waiting: waits += 1
                        case .written, .unchanged, .edited, .gone: written[job.note.id] = job.isPartial ? "" : job.version
                        }
                    } catch { failed += 1 }
                }
            } catch { problem = error.localizedDescription }
            if failed > 0 { problem = "\(failed == 1 ? "One note" : "\(failed) notes") couldn’t be written. Open Pocket tries again later." }
            DispatchQueue.main.async { self?.finish(written, in: path, opened, waits: waits, problem: problem) }
        }
    }

    /// The folder as it was found. It may have been renamed or moved since it was chosen.
    private struct Opened { let renewed: Data?, name: String, path: String }

    private func finish(_ written: [String: String], in path: String, _ opened: Opened?, waits: Int, problem: String?) {
        progress = nil
        if records.path == path {
            records.exported.merge(written) { $1 }
            if let opened {
                (records.name, records.path) = (opened.name, opened.path)
                if let renewed = opened.renewed, isOn { records.bookmark = renewed }
            }
            (waiting, self.problem) = (waits, problem)
            save()
        }
        if again { again = false; look(after: 1) } else if waits > 0 || problem != nil { look(after: 60) }
    }

    private func due() -> [Job] {
        let folder = folder(), waits = isSummarizedElsewhere(), now = Date()
        var jobs: [Job] = []
        var isEarly = false
        for recording in recordings() {
            guard recording.hasText else { continue }
            let id = recording.manifest.id, last = records.exported[id], version = recording.version
            guard last != version else { continue }
            if waits, recording.summary == nil, recording.written == nil, now.timeIntervalSince(recording.transcribedAt ?? now) < Self.patience {
                isEarly = true
                continue
            }
            var audio: URL?, isPartial = false
            if records.audio, let path = recording.audioPath, let folder {
                if folder.isDownloaded(path) { audio = folder.url(path) } else {
                    // Written without it already; the rest waits for the audio.
                    folder.startDownloading(path)
                    if last == "" { continue }
                    isPartial = true
                }
            }
            jobs.append(Job(note: recording.exportNote, version: version, known: last != nil, audio: audio, isPartial: isPartial))
        }
        if jobs.isEmpty, isEarly { look(after: 60) }
        return jobs
    }

    private func save() {
        guard let file else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: file, options: .atomic)
        } catch { problem = "The export settings couldn’t be saved. Free some storage and try again." }
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(_ records: Records) { self.records = records }
}

extension LibraryRecording {
    /// When each part with something to read was changed. A new part may carry an older date than the others.
    private var changes: [String] {
        [spoken == nil ? nil : transcript?.updatedAt, summary?.updatedAt, written == nil ? nil : note?.updatedAt].map { $0 ?? "" }
    }

    var version: String { changes.joined(separator: " ") }

    var exportNote: RecordingNote {
        let text = spoken == nil ? nil : transcript?.transcript
        return RecordingNote(id: manifest.id, recordedAt: manifest.startedAt.timeIntervalSince1970, seconds: manifest.durationSeconds,
                             title: givenTitle, summary: summary?.text, notes: written,
                             lines: text?.lines.map { .init(text: $0.text, start: $0.start, speaker: $0.speaker) } ?? [], speakers: text?.speakers ?? [],
                             updated: changes.max() ?? "")
    }
}
