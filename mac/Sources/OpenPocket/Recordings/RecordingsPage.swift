import Combine
import Foundation

/// What the Recordings page is in the middle of: a line or a note being edited, a question, where to scroll. Main thread.
/// Edits are saved when the person goes on with something else, as in other Mac apps; Esc throws them away.
final class RecordingsPage: ObservableObject {
    struct LineEdit: Equatable {
        let recording: String
        let index: Int
        let before: TranscriptLine
        var text: String
        var voice = TranscriptText.Voice.same
        /// Typing the name of someone new.
        var newName: String?
    }
    struct NoteEdit: Equatable {
        let recording: String
        /// The version it began with.
        let revision: String?
        var text: String
    }
    enum Sheet: Identifiable, Equatable {
        case fixWord, otherApp(String)
        var id: String { if case .otherApp(let id) = self { return id } else { return "word" } }
    }
    struct Correction: Equatable { let wrong: String; let right: String }

    @Published var line: LineEdit?
    @Published var note: NoteEdit?
    @Published var sheet: Sheet?
    /// Recordings the person is asked about before they are deleted.
    @Published var deleting: [LibraryRecording] = []
    /// The recording whose transcript the person is asked about before Hex writes a new one.
    @Published var replacing: LibraryRecording?
    /// A word corrected in one place, which may be wrong elsewhere too.
    @Published var offer: Correction?
    /// The line whose speaker is being named.
    @Published var naming: Int?
    @Published var isClutterOpen = false
    /// The transcript scrolls along with the sound until the person scrolls themselves.
    @Published var isFollowing = true
    /// The line being heard, or found by a search.
    @Published private(set) var current: Int?
    /// The person clicked it, so it is in front of them and nothing has to move.
    private(set) var isCurrentChosen = false
    /// The line to scroll to once the recording is shown.
    @Published var target: Int?
    /// The recording to scroll to in the list, when it was opened from somewhere else.
    @Published var listTarget: String?

    private let store: RecordingsStore
    weak var undo: UndoManager?
    private var bag = Set<AnyCancellable>()
    private var known: (text: TranscriptText, lines: [TranscriptLine])?

    init(store: RecordingsStore) {
        self.store = store
        store.player.$position.combineLatest(store.player.$state).receive(on: RunLoop.main).sink { [weak self] in self?.moved(to: $0, $1) }.store(in: &bag)
    }

    /// A transcript's lines, kept: they are asked for with every letter typed and every moment played.
    func lines(of text: TranscriptText) -> [TranscriptLine] {
        if let known, known.text == text { return known.lines }
        let lines = text.lines
        known = (text, lines)
        return lines
    }

    // MARK: Going through the library

    func open(_ id: String, line: Int? = nil) {
        commit()
        store.select(id)
        (offer, naming, isFollowing) = (nil, nil, true)
        (current, target) = (line, line)
    }

    /// The one above or below in what is listed; the first when none of them is open.
    func neighbor(_ step: Int, in ids: [String]) -> String? {
        guard let at = store.selection.flatMap({ ids.firstIndex(of: $0) }) else { return ids.first }
        return ids.indices.contains(at + step) ? ids[at + step] : nil
    }

    private func moved(to position: TimeInterval, _ state: RecordingPlayer.State) {
        guard state == .playing, let text = store.selected?.transcript?.transcript else { return }
        let line = TranscriptText.line(at: position, in: lines(of: text))
        guard line != current else { return }
        isCurrentChosen = false
        current = line
    }

    // MARK: Listening

    func hear(_ index: Int, _ line: TranscriptLine) {
        guard let start = line.start else { return edit(index, line) }
        commit()
        (isFollowing, isCurrentChosen) = (true, true)
        current = index
        store.player.play(from: start)
    }

    // MARK: Editing

    func edit(_ index: Int, _ line: TranscriptLine) {
        guard let id = store.selection else { return }
        commit()
        store.player.pause()
        naming = nil
        self.line = LineEdit(recording: id, index: index, before: line, text: line.text)
    }

    func editNote() {
        guard let recording = store.selected else { return }
        commit()
        note = NoteEdit(recording: recording.id, revision: recording.note?.revision, text: recording.note?.text ?? "")
    }

    func cancel() { (line, note, naming) = (nil, nil, nil) }

    /// Saves what is being edited.
    func commit() {
        if let edit = line { line = nil; save(edit) }
        if let edit = note { note = nil; save(edit) }
    }

    private func save(_ edit: LineEdit) {
        guard let recording = store.recording(edit.recording) else { return }
        guard let transcript = recording.transcript?.transcript, transcript.lines.indices.contains(edit.index), transcript.lines[edit.index] == edit.before else {
            // Another device or Hex replaced the transcript meanwhile, so the line isn't there any more.
            if edit.text != edit.before.text { store.problem = "This transcript was replaced while you corrected a line, so your correction wasn’t saved. You wrote: “\(edit.text)”" }
            return
        }
        let name = edit.newName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        store.editTranscript(of: recording, transcript.editing(edit.index, text: edit.text, voice: name.isEmpty ? edit.voice : .named(name)),
                             named: "Edit Line", undo: undo) { [weak self] in
            // Nothing typed gets lost: it is back in its editor.
            if self?.line == nil { self?.line = edit }
        }
        offer = WordCorrections.changedWord(from: edit.before.text, to: edit.text).map { Correction(wrong: $0.wrong, right: $0.right) }
    }

    private func save(_ edit: NoteEdit) {
        guard let recording = store.recording(edit.recording) else { return }
        var text = edit.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Written on another device at the same time: both stay, and the person decides what to keep.
        if let other = recording.written, recording.note?.revision != edit.revision, !text.contains(other) {
            text = text.isEmpty ? other : "\(text)\n\n\(other)"
        }
        store.setNote(text, of: recording, undo: undo) { [weak self] in if self?.note == nil { self?.note = edit } }
    }

    func name(_ speaker: Int, _ name: String) {
        naming = nil
        guard let recording = store.selected, let transcript = recording.transcript?.transcript else { return }
        store.editTranscript(of: recording, transcript.naming(speaker, name.trimmingCharacters(in: .whitespacesAndNewlines)),
                             named: "Name Speaker", undo: undo)
    }

    func fix(_ correction: Correction) {
        offer = nil
        store.fixWord(correction.wrong, correction.right, undo: undo)
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(current: Int?, line: LineEdit? = nil, offer: Correction? = nil, isClutterOpen: Bool = false) {
        (self.current, self.line, self.offer, self.isClutterOpen) = (current, line, offer, isClutterOpen)
    }
}
