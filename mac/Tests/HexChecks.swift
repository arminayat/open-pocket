import Foundation

/// The order in which recordings go to Hex, with a stand-in for it, and what became of earlier transcripts.
@MainActor
enum HexChecks {
    static var recordings: [LibraryRecording] = []
    static var isOn = false, isCovered = false, isReachable = true, isHeld = false
    static var begun: [String] = [], saved: [String] = [], dates: [String: Date] = [:], files: [URL] = []
    /// What the stand-in does next; nil keeps it busy.
    static var answer: Result<String, Error>?

    /// Before Return is pressed, a text of this dictation has to be there. Hex types into some apps without the clipboard.
    private static func typed() {
        let stopped = Date(timeIntervalSince1970: 1_798_000_000)
        func history(_ entries: (after: Double, text: String)...) -> Data {
            let list = entries.map { ["timestamp_ms": (stopped.timeIntervalSince1970 + $0.after) * 1000, "final_text": $0.text] as [String: Any] }
            return (try? JSONSerialization.data(withJSONObject: ["entries": list])) ?? Data()
        }
        check(HexControl.hasText(in: history((-60, "One before."), (0.4, "This one.")), since: stopped))
        check(!HexControl.hasText(in: history((-60, "One before.")), since: stopped), "an earlier one doesn't count")
        check(!HexControl.hasText(in: history((0.4, "")), since: stopped) && !HexControl.hasText(in: history(), since: stopped), "without words")
        check(!HexControl.hasText(in: Data("no history".utf8), since: stopped), "a file it can't read")
    }

    static func run() async throws {
        typed()
        let day = 86_400.0, stamps = ["20261222090000", "20261222080000", "20261221080000", "20261220080000"]
        recordings = stamps.enumerated().map { index, stamp in
            var r = LibraryRecording(manifest: RecordingsChecks.manifest(stamp, sha: String(repeating: "\(index)", count: 64)))
            (r.audioPath, r.savedAt) = ("\(stamp)/audio.mp3", Date())
            return r
        }
        let ids = recordings.map(\.id), dictation = recordings[3].manifest.id
        var hooks = HexQueue.Hooks()
        hooks.recordings = { recordings }
        hooks.dictations = { [dictation] }
        hooks.isOn = { isOn }
        hooks.isCovered = { isCovered }
        hooks.isReachable = { isReachable }
        hooks.isHeld = { isHeld }
        hooks.audio = { r in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp3")
            try Data(r.id.utf8).write(to: file)
            files.append(file)
            return file
        }
        hooks.transcribe = { audio, progress in
            begun.append(String(decoding: try Data(contentsOf: audio), as: UTF8.self))
            progress(0.5)
            while answer == nil { try await Task.sleep(nanoseconds: 2_000_000) }
            return (TranscriptText(text: try answer!.get()), "parakeet")
        }
        hooks.save = { r, text, _, date in
            saved.append(r.id)
            dates[r.id] = date
            if let at = recordings.firstIndex(where: { $0.id == r.id }) { recordings[at].transcript = transcript(text.text, date) }
        }
        var queue = HexQueue(hooks: hooks)

        // Off: only what was asked for.
        queue.changed()
        check(queue.jobs.isEmpty && queue.left == 0)
        queue.transcribe(recordings[2])
        await until("it began") { queue.jobs[ids[2]] == .transcribing(0.5) }
        check(queue.working == ids[2])

        // On: that one first, then the newest, and never a dictation.
        isOn = true
        queue.changed()
        check(queue.left == 3)
        answer = .success("Hello.")
        await until("all are done") { saved.count == 3 }
        check(begun == [ids[2], ids[0], ids[1]] && queue.jobs.isEmpty && queue.left == 0, "the one asked for, then the newest")
        await until("no copies stay") { files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) } }
        let began = recordings.map(\.manifest.startedAt)
        check(dates[ids[0]] == began[0] - 1 && dates[ids[1]] == began[1] - 1 && dates[ids[2]] == began[2] + 1,
              "a first one counts from the recording's start, so that the iPhone's or a corrected one wins over it")

        // It couldn't be saved: that isn't tried over and over.
        recordings[0].transcript = nil
        (answer, begun, saved) = (nil, [], [])
        queue.changed()
        check(queue.left == 0 && queue.working == nil)

        // Stopped by the person: not again by itself, but when asked.
        queue = HexQueue(hooks: hooks)
        queue.changed()
        await until("it begins") { queue.working == ids[0] && begun.count == 1 }
        queue.cancel(ids[0])
        await until("it stops") { queue.working == nil }
        queue.changed()
        check(queue.jobs.isEmpty && queue.left == 0, "and stays stopped")
        queue.transcribe(recordings[0])
        await until("asked for") { begun.count == 2 }

        // Deleted meanwhile.
        let last = recordings
        recordings.removeFirst()
        answer = .success("Hello.")
        await until("finished") { queue.working == nil }
        check(saved.isEmpty, "nothing is saved for a deleted recording")
        recordings = last

        // Hex has a problem: it waits, and says so. What the person asked for says so itself.
        struct Broken: LocalizedError { var errorDescription: String? { "This file is broken." } }
        answer = .failure(HexControl.Failure(message: "Choose a model in Hex.", isAboutHex: true))
        recordings[1].transcript = nil
        queue = HexQueue(hooks: hooks)
        queue.changed()
        await until("the problem is shown") { queue.problem == "Choose a model in Hex." }
        check(queue.jobs.isEmpty && queue.left == 2, "both wait")
        queue.transcribe(recordings[1])
        await until("failed") { queue.jobs[ids[1]] == .failed("Choose a model in Hex.") }
        answer = .failure(Broken())
        queue.transcribe(recordings[1])
        await until("broken") { queue.jobs[ids[1]] == .failed("This file is broken.") }

        // Hex is only just opening.
        (answer, isReachable) = (.success("Hello."), false)
        queue.transcribe(recordings[1])
        check(queue.jobs[ids[1]] == .waiting)
        isReachable = true
        await until("once it’s there") { recordings[1].transcript != nil }

        // Another device does this, too: only what this Mac fetched itself, and what was left over for a day.
        (isOn, isCovered, isHeld) = (true, true, true)
        for index in 0..<3 { recordings[index].transcript = nil }
        recordings[1].savedAt = Date() - 2 * day
        let second = HexQueue(hooks: hooks)
        second.fetched(recordings[0].manifest.id)
        check((0..<3).map { second.isExpected(recordings[$0]) } == [true, true, false])
        begun = []
        second.changed()
        try await Task.sleep(nanoseconds: 50_000_000)
        check(begun.isEmpty && second.left == 2, "dictating goes first")
        (isHeld, isOn, answer) = (false, true, nil)
        second.changed()
        await until("now") { begun.count == 1 }
        isOn = false
        second.changed()
        await until("switched off") { second.working == nil && second.left == 0 }

        await again(HexQueue(hooks: hooks))
        try earlier()
    }

    /// A transcript that is there already only gives way to one with words, and only while it is the one the person saw.
    static func again(_ queue: HexQueue) async {
        let id = recordings[0].id
        func ask(_ index: Int = 0) async {
            (answer, saved) = (nil, [])
            queue.transcribe(recordings[index])
            await until("it began") { queue.jobs[recordings[index].id] == .transcribing(0.5) }
        }
        func finish(_ text: String) async {
            answer = .success(text)
            await until("it ended") { queue.working == nil }
        }
        recordings[0].transcript = transcript("Hello Jon.", Date() - 60)
        await ask()
        recordings[0].transcript = transcript("Hello John.")
        await finish("Hello Jon.")
        check(saved.isEmpty && queue.jobs[id] == .failed("This transcript changed while Hex was working, so it was kept. Transcribe it again to replace it."),
              "a correction made meanwhile stays")
        await ask()
        await finish(" ")
        check(saved.isEmpty && queue.jobs[id] == .failed("Hex found no words this time, so the transcript stays as it was."), "nothing never replaces words")
        queue.cancel(id)
        check(queue.jobs.isEmpty, "the person has read it")
        await ask()
        await finish("Hello John Smith.")
        check(saved == [id] && abs(dates[id]!.timeIntervalSinceNow) < 60 && queue.jobs.isEmpty, "a new one counts from now")

        recordings[1].transcript = nil
        await ask(1)
        recordings[1].transcript = transcript("From the iPhone.")
        await finish("From Hex.")
        check(saved.isEmpty && queue.jobs.isEmpty, "another device was faster")
        // Once without words, a recording may get some.
        recordings[1].transcript = transcript("")
        await ask(1)
        await finish("")
        check(saved.isEmpty && queue.jobs.isEmpty, "still none")
        await ask(1)
        await finish("Words.")
        check(saved == [recordings[1].id])
    }

    static func transcript(_ text: String, _ date: Date = Date()) -> RecordingArchive.Artifact {
        let document = try! RecordingArchive.transcriptDocuments(TranscriptText(text: text), provider: "hex", model: "parakeet", updatedAt: RecordingArchive.now(after: nil, date))[0]
        return try! RecordingArchive.parseArtifact(document.data, leaf: document.leaf)
    }

    /// Transcripts from before 24 December move into the library, and nothing is deleted before they are there.
    static func earlier() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-earlier-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var recording = recordings[0]
        recording.transcript = nil
        let file = folder.appendingPathComponent("\(recording.id).json")
        try Data(#"{"text":"Hi.","model":"parakeet","createdAt":"2026-12-20T10:00:00Z"}"#.utf8).write(to: file)
        var moved: [String] = []
        let first = EarlierTranscripts(folder: folder)
        for _ in 0..<2 { first.move(into: [recording]) { moved.append($1.text) } }
        check(moved == ["Hi."] && FileManager.default.fileExists(atPath: file.path), "once, and the file stays until it’s saved")
        recording.transcript = transcript("Hi.")
        EarlierTranscripts(folder: folder).move(into: [recording]) { moved.append($1.text) }
        check(moved.count == 1 && !FileManager.default.fileExists(atPath: file.path))
    }
}
