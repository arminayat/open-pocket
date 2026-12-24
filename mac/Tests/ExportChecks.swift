import Foundation

/// Notes in a folder the person chose: written once, kept as the person changed them, and never brought back.
@MainActor
enum ExportChecks {
    static func run() async throws {
        let library = try SampleLibrary(), files = FileManager.default
        defer { library.remove() }
        try library.add("20261224081212", said: TranscriptText(text: "Shall we begin?"), title: "Launch", summary: "In January.\n\nTo-dos:\n- Call Mia [2026-12-28]")
        try library.add("20261223080000", said: TranscriptText(text: "Only words."))
        try library.add("20261222080000")
        let vault = library.base.appendingPathComponent("Vault"), notes = vault.appendingPathComponent("Open Pocket")
        try files.createDirectory(at: vault.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)

        let settings = library.base.appendingPathComponent("export.json"), export = NotesExport(file: settings)
        export.recordings = { library.recordings }
        export.folder = { ArchiveFolder(root: library.root) }
        func names() -> [String] { ((try? files.contentsOfDirectory(atPath: notes.path)) ?? []).filter { $0.hasSuffix(".md") }.sorted() }
        func read(_ name: String) -> String { (try? String(contentsOf: notes.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        func write() async { export.use(vault); await until("written") { export.progress == nil && export.problem == nil } }

        await write()
        let launch = "2026-12-24 09.12 Launch.md", words = "2026-12-23 09.00.md"
        check(export.isOn && export.place == "Vault › Open Pocket", "a folder of its own in a vault")
        check(names() == [words, launch], "every recording with something to read: \(names())")
        check(read(launch).contains("In January.") && read(launch).contains("- [ ] Call Mia") && read(launch).contains("Shall we begin?"))
        check(NotesExport(file: settings).records == export.records, "kept for the next start")

        // The person changed one note and deleted the other; then both recordings change.
        try Data((read(launch) + "\nMy own words.\n").utf8).write(to: notes.appendingPathComponent(launch))
        try files.removeItem(at: notes.appendingPathComponent(words))
        for stamp in ["20261224081212", "20261223080000"] {
            let r = library.recording(stamp)
            try library.writer.put(try RecordingArchive.noteDocuments("Later", updatedAt: RecordingArchive.now()), for: r.id, in: r.folders)
        }
        await write()
        check(names() == [launch] && read(launch).hasSuffix("\nMy own words.\n") && !read(launch).contains("Later"), "both stay as the person left them")

        // A new one still arrives, and changes as long as nobody touched it.
        try library.add("20261224100000", said: TranscriptText(text: "New."))
        await write()
        let new = library.recording("20261224100000")
        try library.writer.put(try RecordingArchive.noteDocuments("Mine", updatedAt: RecordingArchive.now()), for: new.id, in: new.folders)
        await write()
        check(names().count == 2 && read("2026-12-24 11.00.md").contains("Mine"))

        // A transcript carries the recording's time, which may be older than the person's notes.
        try library.add("20261224103000")
        let noted = library.recording("20261224103000")
        try library.writer.put(try RecordingArchive.noteDocuments("Ask Mia", updatedAt: RecordingArchive.now()), for: noted.id, in: noted.folders)
        await write()
        try library.writer.put(try RecordingArchive.transcriptDocuments(TranscriptText(text: "Said later."), provider: "hex", model: "m",
                                                                        updatedAt: "2026-12-24T10:30:00.000Z"), for: noted.id, in: noted.folders)
        await write()
        check(read("2026-12-24 11.30.md").contains("Ask Mia") && read("2026-12-24 11.30.md").contains("Said later."), "joins the note")

        // Another device writes summaries, so a fresh transcript waits for its title. An old one doesn't, whatever its date says.
        export.isSummarizedElsewhere = { true }
        try library.add("20261220080000", said: TranscriptText(text: "Fresh."))
        try library.add("20261219080000", said: TranscriptText(text: "Old."))
        for (stamp, age) in [("20261220080000", 60.0), ("20261219080000", 3600)] {
            let folder = library.root.appendingPathComponent(library.recording(stamp).folders[0])
            for file in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                try files.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: file.path)
            }
        }
        await write()
        check(names().contains("2026-12-19 09.00.md") && !names().contains("2026-12-20 09.00.md"), "waits for its title: \(names())")

        // The vault is renamed: it is still the one that was chosen.
        export.isSummarizedElsewhere = { false }
        await write()
        let count = names().count, renamed = library.base.appendingPathComponent("Archive")
        try files.moveItem(at: vault, to: renamed)
        try library.add("20261218080000", said: TranscriptText(text: "After the move."))
        export.setAudio(false)
        await until("in the renamed vault") { export.progress == nil && export.records.name == "Archive" }
        check(((try? files.contentsOfDirectory(atPath: renamed.appendingPathComponent("Open Pocket").path)) ?? []).count == count + 1)
        check(export.place == "Archive › Open Pocket" && export.records.path == renamed.standardizedFileURL.path, export.records.path)
        try files.moveItem(at: renamed, to: vault)

        export.setAudio(true)
        await until("with the audio") { export.progress == nil && files.fileExists(atPath: notes.appendingPathComponent("Audio/2026-12-24 11.00.00.mp3").path) }
        check(read("2026-12-24 11.00.md").contains("](Audio/2026-12-24%2011.00.00.mp3)"), "the note plays it")
        export.stop()
        check(!export.isOn && names().count == count + 1, "what was written stays: \(names())")
    }
}
