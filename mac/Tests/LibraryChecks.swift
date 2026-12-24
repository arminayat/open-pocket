import Foundation

/// Checks for everything the Mac adds to the library or deletes from it, in a temporary folder with made-up recordings.
@MainActor
enum LibraryChecks {
    typealias A = RecordingArchive
    static let files = FileManager.default
    static let base = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("openpocket-library-\(UUID().uuidString)")
    static let root = base.appendingPathComponent("Documents")
    static let writer = LibraryWriter(root: root)

    static func run() throws {
        defer { try? files.removeItem(at: base) }
        try files.createDirectory(at: base, withIntermediateDirectories: true)
        try documents()
        try adding()
        try editing()
        try deleting()
        try devices()
        try records()
    }

    static func scan() -> LibrarySnapshot {
        let folder = ArchiveFolder(root: root)
        return LibraryBuilder.build(files: folder.list(), read: folder.read)
    }

    static func tree() -> [String] {
        ((files.enumerator(atPath: root.path)?.allObjects as? [String]) ?? []).filter { $0.contains(".") && !$0.hasSuffix(".DS_Store") }
            .filter { var isFolder: ObjCBool = false; return files.fileExists(atPath: root.appendingPathComponent($0).path, isDirectory: &isFolder) && !isFolder.boolValue }.sorted()
    }

    static func audio(_ text: String) throws -> URL {
        let file = base.appendingPathComponent("\(UUID().uuidString).mp3")
        try Data(text.utf8).write(to: file)
        return file
    }

    static func manifest(_ stamp: String, _ file: URL, seconds: Int = 60) throws -> A.Manifest {
        let clock = A.wallClock(stamp), date = "\(clock.prefix(4))-\(clock.dropFirst(4).prefix(2))-\(clock.dropFirst(6).prefix(2))"
        return try A.manifest(id: "\(date)/\(stamp)", date: date, stamp: stamp, seconds: seconds, audio: file)
    }

    static func documents() throws {
        let lines = [TranscriptLine(text: "Shall we begin?", start: 0.4, end: 1.6, speaker: 0), TranscriptLine(text: "Yes.", start: 2, end: 2.4, speaker: 1)]
        let transcript = TranscriptText(lines: lines, speakers: ["Anna", ""])
        let at = A.now()
        let provider = try A.transcriptDocuments(transcript, provider: "openai", model: "whisper-1", updatedAt: at)
        check(provider.map { $0.leaf.prefix(6) } == ["transc", "lines-", "lines-"], "older versions of the app still get the plain transcript")
        check(String(data: provider[2].data, encoding: .utf8) == "[0:00] Anna: Shall we begin?\n[0:02] Speaker 2: Yes.", "copy for reading")
        check(try A.parseArtifact(provider[1].data, leaf: provider[1].leaf).transcript == transcript, "times and speakers survive")
        let hex = try A.transcriptDocuments(TranscriptText(text: "Only words."), provider: "hex", model: "parakeet", updatedAt: at)
        check(hex.count == 2 && hex[0].leaf.hasPrefix("lines-") && hex[1].leaf.hasSuffix(".txt"), "Hex isn't a provider older versions know")
        let summary = try A.summaryDocuments(title: "Launch", text: "January.", provider: "openai", model: "gpt-5", updatedAt: at)
        check(String(data: summary[1].data, encoding: .utf8) == "# Launch\n\nJanuary.\n", "summary for reading")
        check((try? A.summaryDocuments(title: "", text: "x", provider: "openai", model: "m", updatedAt: at)) == nil, "nothing the iPhone would refuse")
        check((try? A.noteDocuments("Hi", updatedAt: "2026-12-24")) == nil, "nor a time it can't compare")
        let later = A.now(after: "2099-01-01T00:00:00.999Z")
        check(later == "2099-01-01T00:00:01.000Z", "a change is later than what it replaces, whatever the clock says")
    }

    static func adding() throws {
        let first = try audio("first"), one = try manifest("20261223130500", first)
        check(try writer.add(first, one) == "2026-12-23/14.05", "day and local time")
        check(!files.fileExists(atPath: first.path), "the download was moved")
        let twin = try audio("twin"), two = try manifest("20261223130542", twin)
        check(try writer.add(twin, two) == "2026-12-23/14.05 (\(two.sha256.prefix(6)))", "another one in the same minute")
        let again = try audio("first")
        check(try writer.add(again, one) == "2026-12-23/14.05" && scan().recordings.count == 2, "the same one again changes nothing")
        // An interrupted copy of the iPhone: the audio is there, the rest isn't.
        try files.removeItem(at: root.appendingPathComponent("2026-12-23/14.05/recording.json"))
        check(try writer.add(try audio("first"), one) == "2026-12-23/14.05", "finishes what was begun")
        try files.createDirectory(at: root.appendingPathComponent("2026-12-24/09.00"), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: root.appendingPathComponent("2026-12-24/09.00/recording.json"))
        let third = try audio("third"), three = try manifest("20261224080000", third)
        check(try writer.add(third, three) == "2026-12-24/09.00 (\(three.sha256.prefix(6)))", "a folder nobody can read stays alone")
        check(scan().unreadable == 1 && scan().recordings.first?.id == three.sha256, "newest first")
        let bad = A.Manifest(id: "2026-12-24/x", date: "2026-12-24", timestamp: "x", durationSeconds: 1, bytes: 5, sha256: three.sha256)
        check((try? writer.add(try audio("third"), bad)) == nil, "a name no other device could read")

        // Folders people or the iPhone named: what is listed can be written to as well.
        for name in ["👨‍👩‍👧 Dinner", "Zürich – 🏴󠁧󠁢󠁥󠁮󠁧󠁿"] {
            try files.moveItem(at: root.appendingPathComponent("2026-12-24/09.00 (\(three.sha256.prefix(6)))"), to: root.appendingPathComponent(name))
            let found = scan().recordings.first { $0.id == three.sha256 }
            check(found?.folders == [name], name)
            try writer.put(try A.noteDocuments(name, updatedAt: A.now()), for: three.sha256, in: [name])
            try files.moveItem(at: root.appendingPathComponent(name), to: root.appendingPathComponent("2026-12-24/09.00 (\(three.sha256.prefix(6)))"))
        }
        for name in ["a:b", ".a", " a", "a\u{7}b", "a/b/c", String(repeating: "a", count: 201), ""] { check(!A.validFolder(name), name) }
    }

    static func editing() throws {
        var item = scan().recordings.first { $0.manifest.timestamp == "20261223130500" }!
        let old = "2026-12-01T10:00:00.000Z", new = "2026-12-02T10:00:00.000Z"
        try writer.put(try A.transcriptDocuments(TranscriptText(text: "Hello Jon."), provider: "groq", model: "whisper", updatedAt: old), for: item.id, in: item.folders)
        try writer.put(try A.transcriptDocuments(TranscriptText(text: "Hello John."), provider: "groq", model: "whisper", updatedAt: new), for: item.id, in: item.folders)
        // The iPhone gives the folder a title.
        try files.moveItem(at: root.appendingPathComponent("2026-12-23/14.05"), to: root.appendingPathComponent("2026-12-23/14.05 – Launch"))
        do {
            try writer.put(try A.noteDocuments("Mine", updatedAt: old), for: item.id, in: item.folders)
            check(false, "a renamed folder is not made again")
        } catch is LibraryWriter.Moved {}
        let found = scan()
        item = found.recordings.first { $0.id == item.id }!
        check(item.title == "Launch" && item.transcript?.text == "Hello John.", "newest version, and the folder's title")
        check(found.replaced.count == 1 && writer.isUploaded(found.replaced[0].by) && -found.replaced[0].since.timeIntervalSinceNow < 60,
              "the earlier version is known, and that it was replaced only now, whatever date the newer one carries")
        for path in [found.replaced[0].path, found.replaced[0].by] {
            try files.setAttributes([.modificationDate: A.date("2026-12-03T10:00:00.000Z")!], ofItemAtPath: root.appendingPathComponent(path).path)
        }
        check(scan().replaced.map(\.since) == [A.date("2026-12-03T10:00:00.000Z")!], "from the file system")
        try writer.removeTranscript(found.replaced[0].path)
        check(scan().replaced.isEmpty && tree().filter { $0.contains("transcript-") }.count == 2, "with its copy for reading")
        check((try? writer.removeTranscript("2026-12-23/14.05 – Launch/recording.json")) == nil, "only transcripts are deleted alone")
        try writer.put(try A.noteDocuments("Mine", updatedAt: old), for: item.id, in: item.folders)
        check(scan().recordings.first { $0.id == item.id }?.written == "Mine", "notes")
    }

    static func deleting() throws {
        let item = scan().recordings.first { $0.title == "Launch" }!
        let other = root.appendingPathComponent("\(item.folders[0])/contract.pdf")
        try Data("pdf".utf8).write(to: other)
        try writer.remove(item.id, in: item.folders[0], keepText: true)
        let kept = scan().recordings.first { $0.id == item.id }
        check(kept?.audioPath == nil && kept?.transcript?.text == "Hello John.", "only the audio")
        check((try? writer.remove(String(repeating: "a", count: 64), in: item.folders[0], keepText: false)) == nil, "never another recording")
        try writer.remove(item.id, in: item.folders[0], keepText: false)
        check(files.fileExists(atPath: other.path) && !tree().contains { $0.hasPrefix("2026-12-23/14.05 – Launch/") && !$0.hasSuffix(".pdf") }, "a person's own file stays")
        let twin = scan().recordings.first { $0.manifest.timestamp == "20261223130542" }!
        try files.removeItem(at: other.deletingLastPathComponent())
        try writer.remove(twin.id, in: twin.folders[0], keepText: false)
        check(!files.fileExists(atPath: root.appendingPathComponent("2026-12-23").path) && files.fileExists(atPath: root.path), "empty folders go, the library stays")
    }

    static func devices() throws {
        let mine = UUID().uuidString.lowercased(), phone = UUID().uuidString.lowercased()
        check(writer.deviceNotes().notes.isEmpty, "no notes yet")
        var note = DeviceNote(name: "Mac", transcribes: true, usesPocket: true, updatedAt: A.now())
        try writer.writeNote(note, id: mine)
        note.name = "iPhone"
        try writer.writeNote(note, id: phone)
        let notes = writer.deviceNotes().notes
        check(notes.count == 2 && notes[mine]?.name == "Mac", "next to the library")
        let theirs = base.appendingPathComponent("devices/\(phone).json")
        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: theirs.path)
        check(writer.deviceNotes().notes.count == 1 && writer.deviceNotes().unread == [phone], "one that can't be read isn't missing")
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: theirs.path)
        check(!scan().recordings.contains { $0.folders.contains { $0.contains("devices") } } && !tree().contains { $0.contains("devices") }, "and out of its sight")
        check(DeviceNote.other(\.transcribes, in: notes, but: mine)?.name == "iPhone", "another device transcribes")
        check(DeviceNote.other(\.transcribes, in: notes, but: mine, now: Date().addingTimeInterval(22 * 86_400)) == nil, "one that has gone silent doesn't")
        check((try? writer.writeNote(note, id: "../x")) == nil, "no other name")
        // A note that never reads back as it was written would be written over and over.
        for name in ["Mia’s Mac", " \tMac\u{0} 👨‍👩‍👧 ", String(repeating: "a", count: 79) + " b", String(repeating: "👨‍👩‍👧", count: 90)] {
            let records = SharedRecords(file: nil)
            _ = records.describe(name: name, transcribes: true, fetches: true, usesPocket: true)
            var note = records.note
            note.updatedAt = A.now()
            try writer.writeNote(note, id: mine)
            check(!records.note.differs(from: writer.deviceNotes().notes[mine]), name)
        }
    }

    static func records() throws {
        let file = base.appendingPathComponent("records.json"), id = "2026-12-23/20261223130500"
        let mine = SharedRecords(file: file)
        try mine.delete([id], keepText: true)
        try mine.correct("Jon", "John")
        mine.addDictations(["2026-12-24/a", "2026-12-24/b"])
        let again = SharedRecords(file: file)
        check(again.id == mine.id && again.deletions[id]?.keepText == true && again.corrections.first?.right == "John" && again.dictations.count == 2, "kept on this Mac")
        let phone = DeviceNote(name: "iPhone", dictations: ["2026-12-24/c"], deletions: [Deletion(id: id, deletedAt: A.now(), keepText: false)],
                               corrections: [WordCorrection(wrong: "jon", right: nil, updatedAt: "2099-01-01T00:00:00.000Z")], updatedAt: A.now())
        check(again.adopt(["x": phone]) && again.deletions[id]?.keepText == false, "deleting all of it wins")
        check(again.corrections.map(\.right) == [nil] && again.dictations.count == 3, "the newest decision about a word wins")
        check(again.note.dictations.count == 2, "each device only tells its own dictations")
        check(!again.adopt(["x": phone]), "the same notes again are no news")
        check(!again.adopt([:], unread: ["x"]) && again.others["x"] != nil, "one that is still on its way counts as before")
        try again.correct("Jon", "John")
        check(again.corrections.first?.right == "John", "a decision made now is the newest, whatever the other clock said")
        let blocked = SharedRecords(file: URL(fileURLWithPath: "/dev/null/records.json"))
        check((try? blocked.delete([id], keepText: false)) == nil && blocked.deletions.isEmpty, "nothing is deleted that can't be remembered")
    }
}
