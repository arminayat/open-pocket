import EventKit
import Foundation

@main
struct ExportChecks {
  static var cases = 0
  static func check(_ condition: Bool, _ name: String) {
    guard condition else { fatalError("Failed: \(name)") }
    cases += 1
  }

  static func main() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("openpocket-export-checks-\(UUID().uuidString)")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }

    // To-dos, by the same rules as the iPhone's `todos.ts`.
    let split = SummaryText.split("The team planned the week.\n\n## Beta\n- It ships on Friday\n\nTo-dos:\n- Send Katrin the contract [2026-10-30]\n- Book the room")
    check(split.body == "The team planned the week.\n\n## Beta\n- It ships on Friday", "summary without to-dos")
    check(split.todos == [.init(text: "Send Katrin the contract", due: "2026-10-30"), .init(text: "Book the room", due: nil)], "to-dos with dates")
    check(SummaryText.split("Gist.\nAction items:\n- [ ] Pay [2026-02-31]").todos == [.init(text: "Pay", due: nil)], "older heading, impossible date")
    check(SummaryText.split("Text.\n\nTo-dos:\nNone.").body == "Text.\n\nTo-dos:\nNone.", "nothing to do")

    // Links to a recording.
    check(RecordingNote.id(in: RecordingNote.link("2026-12-23/20261223130500")) == "2026-12-23/20261223130500", "a link and back")
    check(RecordingNote.id(in: "openpocket://oauth/callback") == nil && RecordingNote.id(in: "openpocket://recordings/") == nil, "other links")

    // The note.
    var note = RecordingNote(id: "2026-12-23/20261223130500", recordedAt: 1_798_031_100, seconds: 754, title: "Plans: a/b \"beta\"?",
      summary: "The gist.\n\nTo-dos:\n- Call Jon [2026-12-28]", notes: "My **own** notes", lines: [
        .init(text: "Hello there.", start: 0, speaker: 0), .init(text: "How are you?", start: 2.4, speaker: 0), .init(text: "Fine *thanks*.", start: 5, speaker: 1)],
      speakers: ["Katrin", ""], updated: "2026-12-23T14:00:00.000Z")
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    check(note.fileName(zone: berlin) == "2026-12-23 14.05 Plans a b beta.md", "file name: \(note.fileName(zone: berlin))")
    let expected = """
    ---
    title: "Plans: a/b \\"beta\\"?"
    date: 2026-12-23T14:05:00
    duration: "12:34"
    speakers: ["Katrin"]
    tags: [recording]
    recording: "openpocket://recordings/2026-12-23%2F20261223130500"
    updated: 2026-12-23T14:00:00.000Z
    openpocket: SUM
    ---

    ![Recording](Audio/2026-12-23%2014.05.00.mp3)

    The gist.

    ## To-dos

    - [ ] Call Jon 📅 2026-12-28

    ## Notes

    My **own** notes

    ## Transcript

    **Katrin** · 0:00\("  ")
    Hello there. How are you?

    **Speaker 2** · 0:05\("  ")
    Fine \\*thanks\\*.

    """
    let text = note.text(audio: note.audioName(zone: berlin), zone: berlin)
    let shown = text.replacingOccurrences(of: "openpocket: [0-9a-f]{16}", with: "openpocket: SUM", options: .regularExpression)
    check(shown == expected, "note text:\n\(shown)")
    let back = RecordingNote.read(text)!
    check(back.id == note.id && back.updated == note.updated && back.untouched && back.audio == "2026-12-23 14.05.00.mp3", "note read back")
    check(RecordingNote.read(text.replacingOccurrences(of: "gist", with: "point"))!.untouched == false, "an edited note is recognised")
    check(RecordingNote.read(text.replacingOccurrences(of: "openpocket: ", with: "x: "))!.untouched == false, "a note without its checksum counts as edited")
    check(RecordingNote.read("# Mine\n\nrecording: x") == nil && RecordingNote.read("---\ntitle: Mine\n---\nText") == nil, "other notes are not ours")

    // Any folder: written straight into it.
    let plain = root.appendingPathComponent("Notes"); try files.createDirectory(at: plain, withIntermediateDirectories: true)
    let folder = NoteFolder(plain)
    check(!folder.isVault && folder.folder == plain, "plain folder")
    func names(_ url: URL) -> [String] { ((try? files.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
    var result = try folder.export(note, index: folder.index(), known: false)
    let first = result.file!
    check(result.outcome == .written && names(plain) == [first], "first export")
    check(try folder.index().notes == [note.id: first], "found again by its recording")
    result = try folder.export(note, index: folder.index(), known: true)
    check(result.outcome == .unchanged, "nothing new")

    // A new title renames the untouched note, an older version changes nothing.
    note.title = "Plans 2"; note.updated = "2026-12-23T15:00:00.000Z"
    result = try folder.export(note, index: folder.index(), known: true)
    check(result.outcome == .written && names(plain) == [result.file!] && result.file!.hasSuffix(" Plans 2.md"), "renamed with its title: \(names(plain))")
    note.summary = "A better gist."; note.updated = "2026-12-23T15:30:00.000Z"
    result = try folder.export(note, index: folder.index(), known: true)
    check(result.file!.hasSuffix(" Plans 2.md") && names(plain).count == 1, "a title ending in a number keeps its name")
    var older = note; older.summary = "Old."; older.updated = "2026-12-23T14:30:00.000Z"
    check(try folder.export(older, index: folder.index(), known: false).outcome == .unchanged, "an older device never undoes a newer note")
    var other = note; other.lines = []
    check(try folder.export(other, index: folder.index(), known: false).outcome == .unchanged, "nor one that hasn't got everything yet")
    // An automatic transcript carries the recording's time, so it may join without a later date.
    note.lines.append(.init(text: "One more thing.", start: 9))
    result = try folder.export(note, index: folder.index(), known: true)
    check(result.outcome == .written, "a part with an older date joins the note")
    check(try String(contentsOf: plain.appendingPathComponent(result.file!), encoding: .utf8).contains("One more thing."), "with its words")

    // Audio: added to notes that are there when the option is turned on, and kept by devices without the option.
    let audio = root.appendingPathComponent("audio.mp3"); try Data("mp3".utf8).write(to: audio)
    result = try folder.export(note, index: folder.index(), known: true, audio: audio)
    check(result.outcome == .written && names(plain.appendingPathComponent("Audio")) == [note.audioName()], "audio beside the notes")
    note.updated = "2026-12-23T16:00:00.000Z"
    _ = try folder.export(note, index: folder.index(), known: true)
    check(try String(contentsOf: plain.appendingPathComponent(result.file!), encoding: .utf8).contains("![Recording](Audio/"), "the audio stays linked")

    // What the person did is never undone.
    let mine = plain.appendingPathComponent(result.file!)
    try (String(contentsOf: mine, encoding: .utf8) + "\nMy thoughts.\n").write(to: mine, atomically: true, encoding: .utf8)
    note.updated = "2026-12-23T17:00:00.000Z"
    check(try folder.export(note, index: folder.index(), known: true).outcome == .edited, "an edited note stays")
    check(try String(contentsOf: mine, encoding: .utf8).hasSuffix("My thoughts.\n"), "with every word")
    try files.removeItem(at: mine)
    check(try folder.export(note, index: folder.index(), known: true).outcome == .gone && names(plain) == ["Audio"], "a deleted note doesn't come back")

    // Two recordings in one minute with the same title.
    var twin = note; twin.id = "2026-12-23/20261223130530"; twin.recordedAt += 30
    _ = try folder.export(note, index: folder.index(), known: false)
    result = try folder.export(twin, index: folder.index(), known: false)
    check(result.file!.hasSuffix(" Plans 2 2.md") && names(plain).count == 3, "twins: \(names(plain))")
    twin.updated = "2026-12-23T18:00:00.000Z"
    check(try folder.export(twin, index: folder.index(), known: true).file == result.file, "a twin keeps its number")

    // An Obsidian vault gets a folder of its own; other notes in it are left alone.
    let vault = root.appendingPathComponent("Vault")
    try files.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
    try "Mine".write(to: vault.appendingPathComponent("2026-12-23 14.05 Mine.md"), atomically: true, encoding: .utf8)
    let inVault = NoteFolder(vault)
    check(inVault.isVault, "vault recognised"); check(try inVault.index().notes.isEmpty, "a new vault has no notes of ours")
    _ = try inVault.export(note, index: inVault.index(), known: false)
    check(names(vault.appendingPathComponent("Open Pocket")).count == 1 && names(vault).contains("2026-12-23 14.05 Mine.md"), "vault folder")

    // iCloud: a note that isn't downloaded yet may be this one, so nothing is written twice.
    let cloud = root.appendingPathComponent("Cloud"); try files.createDirectory(at: cloud, withIntermediateDirectories: true)
    try Data().write(to: cloud.appendingPathComponent(".\(note.fileName()).icloud"))
    check(try NoteFolder(cloud).export(note, index: NoteFolder(cloud).index(), known: false).outcome == .waiting, "waits for iCloud")
    // A folder that is gone is an error, not an empty folder.
    do { _ = try NoteFolder(root.appendingPathComponent("Gone")).index(); check(false, "missing folder") } catch { cases += 1 }

    check(SummaryText.components("2026-12-28")?.day == 28 && SummaryText.components("2026-02-31") == nil, "reminder dates")
    print("Export checks passed (\(cases) cases).")
  }
}
