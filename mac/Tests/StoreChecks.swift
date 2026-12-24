import Foundation

/// What a person changes on the Recordings page, down to the files: nothing they typed gets lost, and nothing they didn't
/// see is replaced.
@MainActor
enum StoreChecks {
    static func run() async throws {
        let library = try SampleLibrary(), files = FileManager.default
        defer { library.remove() }
        let lines = [TranscriptLine(text: "Hello Jon.", start: 0, end: 1, speaker: 0), TranscriptLine(text: "Shall we begin?", start: 1, end: 2, speaker: 0)]
        try library.add("20261222090000", said: TranscriptText(lines: lines, speakers: ["Mia"]))
        try library.add("20261221090000", said: TranscriptText(text: "Only words."))
        let store = RecordingsStore(source: .folder(library.root)), page = RecordingsPage(store: store), undo = UndoManager()
        undo.groupsByEvent = false
        page.undo = undo
        store.connect()
        await until("the library is read") { store.status == .ready && store.listed.count == 2 }
        let id = store.listed[0].id, folder = library.root.appendingPathComponent(store.listed[0].folders[0])
        func said() -> String? { store.recording(id)?.transcript?.text }
        func onDisk() -> String? { library.recording("20261222090000").transcript?.text }
        func versions() -> Int { (try! files.contentsOfDirectory(atPath: folder.path)).filter { $0.hasPrefix("lines-") && $0.hasSuffix(".json") }.count }
        func edit(_ index: Int, _ text: String) {
            page.edit(index, store.recording(id)!.transcript!.transcript.lines[index])
            page.line?.text = text
        }
        /// As one step, like a click in the app.
        func step(_ action: () -> Void) {
            undo.beginUndoGrouping()
            action()
            undo.endUndoGrouping()
        }

        /// Until it is on disk and the app knows.
        func saved() async {
            store.finishSaving()
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        // Going on with something else saves, and quitting waits for it.
        page.open(id)
        edit(0, "Hello John.")
        step { page.open(store.listed[1].id) }
        store.finishSaving()
        check(onDisk() == "Hello John.\nShall we begin?" && page.offer == nil, "saved when the app quits right after")
        await saved()
        page.open(id)
        edit(1, "Shall we start?")
        step { page.commit() }
        await saved()
        check(versions() == 2, "each correction replaces the one before: \(versions())")
        undo.undo()
        check(said() == "Hello John.\nShall we begin?" && undo.canRedo)
        await saved()
        undo.redo()
        await saved()
        check(onDisk() == "Hello John.\nShall we start?" && versions() == 2)

        // A whole new transcript: it can be taken back, and what it replaced stays for a day.
        let item = store.recording(id)!
        step { store.setTranscript(TranscriptText(text: "From another app."), of: item, source: "other", model: "Text", date: Date(), undo: undo) }
        await saved()
        check(onDisk() == "From another app." && versions() == 3)
        undo.undo()
        await saved()
        check(onDisk() == "Hello John.\nShall we start?" && store.recording(id)?.transcript?.speakers == ["Mia"], "with its times and names")
        let first = store.listed[1]
        store.setTranscript(TranscriptText(text: "Pasted."), of: first, source: "other", model: "Text", date: first.firstVersion(isAsked: true), undo: nil)
        check(store.recording(first.id)?.transcript?.text == "Pasted.", "a change is always later than what it replaces")

        // The transcript is replaced while a line is corrected.
        edit(0, "Hello John Smith.")
        store.setTranscript(TranscriptText(text: "All new."), of: store.recording(id)!, source: "hex", model: "m", date: Date(), undo: nil)
        page.commit()
        check(said() == "All new." && store.problem?.contains("“Hello John Smith.”") == true, "the person still has what they wrote")
        store.problem = nil

        // Saving fails: what was typed is back in its editor.
        await saved()
        check(onDisk() == "All new.")
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        page.editNote()
        page.note?.text = "Ask Mia"
        step { page.commit() }
        check(page.note == nil && store.recording(id)?.written == "Ask Mia", "shown at once")
        await until("the failure is told") { store.problem?.hasPrefix("This change couldn’t be saved.") == true }
        check(page.note?.text == "Ask Mia")
        await until("what is saved is shown again") { store.recording(id)?.written == nil }

        // Deleting fails: it is said once, and not tried over and over.
        store.problem = nil
        page.cancel()
        store.delete([store.recording(id)!], keepText: false)
        check(store.listed.map(\.id) == [first.id] && store.selection == first.id, "gone, and the next one is shown")
        await until("the failure is told") { store.problem?.hasPrefix("Not everything you deleted is gone from the library yet.") == true }
        store.problem = nil
        store.scan()
        try await Task.sleep(nanoseconds: 300_000_000)
        check(store.problem == nil && files.fileExists(atPath: folder.appendingPathComponent("recording.json").path))
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let next = RecordingsStore(source: .folder(library.root))
        next.connect()
        await until("the next start deletes it") { next.status == .ready && !files.fileExists(atPath: folder.path) }
        check(next.listed.map(\.id) == [first.id] && next.problem == nil)
    }
}
