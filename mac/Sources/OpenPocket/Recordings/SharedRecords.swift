import Foundation

/// What this Mac tells the person's other devices and what it learned from them: deleted recordings, corrected words and
/// dictations. A copy is kept in Application Support, because a decision has to be safe before anyone acts on it.
/// Main thread.
final class SharedRecords {
    /// This Mac's name among the devices, a random number.
    let id: String
    private(set) var note: DeviceNote
    private(set) var others: [String: DeviceNote] = [:]
    private(set) var deletions: [String: Deletion] = [:]
    /// Recordings the Pocket made while it was a microphone, on any Mac.
    private(set) var dictations: Set<String> = []
    private let file: URL?

    private struct Stored: Codable {
        var id: String
        var note: DeviceNote
    }

    /// `file` is nil where nothing may be saved, as in `--snapshot` renders.
    init(file: URL?) {
        self.file = file
        let stored = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        id = stored.flatMap { DeviceNote.isDevice($0.id) ? $0.id : nil } ?? UUID().uuidString.lowercased()
        note = stored?.note ?? DeviceNote()
        refresh()
    }

    var corrections: [WordCorrection] { note.corrections }

    /// Another device that does something by itself, such as `\.transcribes`.
    func other(_ job: KeyPath<DeviceNote, Bool>) -> DeviceNote? { DeviceNote.other(job, in: others, but: id) }

    /// Takes over what the devices' notes say. Of `unread` ones, still on their way from iCloud, the last version counts.
    /// True when that changed something here.
    func adopt(_ notes: [String: DeviceNote], unread: Set<String> = []) -> Bool {
        let before = (note, others)
        others = others.filter { unread.contains($0.key) }.merging(notes) { $1 }.filter { $0.key != id }
        note.deletions = Array(Deletion.merge(deletions, notes.values.flatMap(\.deletions)).values)
        note.corrections = WordCorrections.merge(note.corrections, notes.values.flatMap(\.corrections))
        // This Mac's own list, should the copy in Application Support ever get lost.
        add(notes[id]?.dictations ?? [])
        let isNew = note.content != before.0.content
        if isNew { try? save() }
        refresh()
        return isNew || others != before.1
    }

    /// Saved first: a recording that is deleted without a record of it would come back.
    func delete(_ ids: [String], keepText: Bool) throws {
        let now = RecordingArchive.now()
        try change { note in
            note.deletions = Array(Deletion.merge(deletions, ids.map { Deletion(id: $0, deletedAt: now, keepText: keepText) }).values)
        }
    }

    /// Without `right`, the word is no longer corrected.
    func correct(_ wrong: String, _ right: String?) throws {
        let last = note.corrections.first { $0.wrong.lowercased() == wrong.lowercased() }?.updatedAt
        let item = WordCorrection(wrong: wrong, right: right, updatedAt: RecordingArchive.now(after: last))
        try change { $0.corrections = WordCorrections.merge($0.corrections, [item]) }
    }

    func addDictations(_ ids: [String]) {
        guard !Set(ids).isSubset(of: note.dictations) else { return }
        add(ids)
        try? save()
        refresh()
    }

    /// What this Mac does by itself. True when that is new.
    func describe(name: String, transcribes: Bool, fetches: Bool, usesPocket: Bool) -> Bool {
        var next = note
        next.name = DeviceNote.cleaned(name)
        next.transcribes = transcribes
        next.fetches = fetches
        next.usesPocket = usesPocket
        guard next != note else { return false }
        note = next
        try? save()
        return true
    }

    private func change(_ edit: (inout DeviceNote) -> Void) throws {
        let before = note
        edit(&note)
        do { try save() } catch { note = before; throw error }
        refresh()
    }

    private func add(_ ids: [String]) {
        let known = Set(note.dictations)
        note.dictations = (note.dictations + ids.filter { !known.contains($0) }).suffix(DeviceNote.maxIDs)
    }

    private func refresh() {
        deletions = Dictionary(note.deletions.map { ($0.id, $0) }) { first, _ in first }
        dictations = Set(note.dictations).union(others.values.flatMap(\.dictations))
    }

    private func save() throws {
        guard let file else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Stored(id: id, note: note)).write(to: file, options: .atomic)
    }
}
