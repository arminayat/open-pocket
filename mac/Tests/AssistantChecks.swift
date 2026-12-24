import Foundation

/// What Claude, ChatGPT and other assistants get to read, how they ask for it, and who is turned away.
@MainActor
enum AssistantChecks {
    static func run() async throws {
        let library = try SampleLibrary()
        defer { library.remove() }
        try library.add("20261224081212", seconds: 67, said: TranscriptText(lines: [
            .init(text: "The packaging arrives in January.", start: 0, end: 4, speaker: 0), .init(text: "Then we launch in January, Ben.", start: 5, end: 8, speaker: 1),
        ], speakers: ["Anna", ""]), title: "Launch", summary: "## Plan\n\nThe launch moves to **January**.\n\nTo-dos:\n- Send the photos [2026-12-28]", notes: "Ask about paper.")
        try library.add("20261223200000", said: TranscriptText(text: "The café was closed."))
        try library.add("20261222080000")
        try listing(library.recordings)
        try searching(library.recordings)
        try reading(library.recordings)
        await talking(library.recordings)
        await refusing()
        try takingAway(in: library.base)
        requests()
        try extensionFile(in: library.base)
    }

    static func tools(_ recordings: [LibraryRecording], room: Int = 28_000) -> LibraryTools {
        LibraryTools(recordings: recordings, now: PocketWire.start(of: "20261224093000")!, zone: TimeZone(identifier: "Europe/Berlin")!, room: room)
    }

    static func failure(_ work: () throws -> Any?) -> String? {
        do { _ = try work(); return nil } catch { return (error as? LibraryTools.Failure)?.text }
    }

    // MARK: Tools

    static func listing(_ recordings: [LibraryRecording]) throws {
        let all = try tools(recordings).call("list_recordings", [:])!
        check(all.hasPrefix("Today is Thursday, 2026-12-24, 10:30 (Europe/Berlin). 3 recordings, newest first."))
        check(all.contains("- Thu 2026-12-24 09:12 · Launch · 1m 7s · with Anna · transcript, summary, notes · id 2026-12-24/20261224081212"), all)
        check(all.contains("- Wed 2026-12-23 21:00 · No title, begins “The café was closed.” · 1m 0s · transcript · id "), all)
        check(all.contains("no transcript yet"))
        let day = try tools(recordings).call("list_recordings", ["from": "2026-12-24", "to": "2026-12-24", "summaries": true])!
        check(day.contains("1 recording on 2026-12-24") && day.contains("The launch moves to **January**.") && day.contains("- Send the photos (due 2026-12-28)"))
        check(try tools(recordings).call("list_recordings", ["from": "2027-01-01"])!.contains("There are 3, the oldest from Tue 2026-12-22 09:00"))
        check(try tools([]).call("list_recordings", [:])!.contains("no recordings yet"))
        check(failure { try tools(recordings).call("list_recordings", ["from": "yesterday"]) } == "from must be a day such as 2026-12-23.")
        check(failure { try tools(recordings).call("list_recordings", ["since": "2026-12-23"]) }?.contains("no argument “since”") == true)
        check(try tools(recordings).call("delete_recording", [:]) == nil, "there is nothing that changes anything")
    }

    static func searching(_ recordings: [LibraryRecording]) throws {
        func search(_ query: String) throws -> String { try tools(recordings).call("search_recordings", ["query": query])! }
        let both = try search("“packaging” january")
        check(both.contains("1 recording with") && both.contains("- [0:00] Anna: The packaging arrives in January."))
        check(both.contains("- Summary: The launch moves to January."), "without Markdown’s signs")
        check(try search("cafe").contains("The café was closed."), "without accents")
        check(try search("cafe unicorn").contains("No recording has all of these words. 1 recording has 1 of the 2"))
        check(try search("unicorn").contains("matches words, not meaning"))
        check(try search("Anna launch").contains("1 recording with"), "a name counts, too")
        check(failure { try search(" ") } != nil)

        // The lines with every word, not the first ones with the most common one.
        let lines = (0..<200).map { TranscriptLine(text: $0 == 150 ? "The budget line." : "Line \($0).", start: Double($0), end: nil, speaker: nil) }
        var long = recordings[0]
        long.transcript = HexChecks.transcript("x")
        let document = try RecordingArchive.transcriptDocuments(TranscriptText(lines: lines), provider: "hex", model: "m", updatedAt: RecordingArchive.now())[0]
        long.transcript = try RecordingArchive.parseArtifact(document.data, leaf: document.leaf)
        let found = try tools([long]).call("search_recordings", ["query": "budget line"])!
        check(found.contains("[2:30] The budget line.") && found.components(separatedBy: "\n- [").count == 4 && found.contains("197 more places"), found)
    }

    static func reading(_ recordings: [LibraryRecording]) throws {
        let id = recordings[0].manifest.id, whole = try tools(recordings).call("get_recording", ["id": id])!
        check(whole.contains("## Summary") && whole.contains("Ask about paper.") && whole.hasSuffix("[0:05] Speaker 2: Then we launch in January, Ben."))
        check(try tools(recordings).call("get_recording", ["id": RecordingNote.link(id)]) == whole, "its link works, too")
        check(failure { try tools(recordings).call("get_recording", ["id": "x"]) }?.contains("no recording with the id “x”") == true)

        // In parts, nothing is lost or said twice, and no part is larger than it may be.
        let small = tools(recordings, room: 120)
        var parts: [String] = []
        repeat { parts.append(try small.call("get_recording", ["id": id, "part": parts.count + 1])!) } while parts.last!.contains("There is more: ask again with part \(parts.count + 1).")
        check(parts.count > 3 && parts.allSatisfy { $0.utf8.count < 320 } && failure { try small.call("get_recording", ["id": id, "part": parts.count + 1]) } != nil)
        for words in ["The launch moves", "Send the photos", "Ask about paper.", "The packaging arrives", "Then we launch"] {
            check(parts.filter { $0.contains(words) }.count == 1, words)
        }
        check(try tools(recordings).call("get_recording", ["id": id, "part": "1"]) == whole, "numbers may come as text")
    }

    // MARK: Protocol

    static func ask(_ message: [String: Any], headers: [String: String] = [:], _ recordings: [LibraryRecording] = []) async -> (status: Int, body: [String: Any], tool: String?) {
        let reply = await AssistantProtocol.reply(to: try! JSONSerialization.data(withJSONObject: message), headers: headers) { tools(recordings) }
        return (reply.status, reply.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:], reply.tool)
    }

    static func talking(_ recordings: [LibraryRecording]) async {
        func result(_ reply: (status: Int, body: [String: Any], tool: String?)) -> [String: Any] { reply.body["result"] as? [String: Any] ?? [:] }
        func code(_ reply: (status: Int, body: [String: Any], tool: String?)) -> Int? { (reply.body["error"] as? [String: Any])?["code"] as? Int }

        // The way until 2025: it begins with `initialize`.
        let hello = result(await ask(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]]))
        check(hello["protocolVersion"] as? String == "2025-06-18" && (hello["instructions"] as? String)?.components(separatedBy: "\n\n")[0].count ?? 999 < 512)
        check(await ask(["jsonrpc": "2.0", "method": "notifications/initialized"]).status == 202)
        let search: [String: Any] = ["name": "search_recordings", "arguments": ["query": "packaging"]]
        let found = await ask(["jsonrpc": "2.0", "id": "a", "method": "tools/call", "params": search], recordings)
        check(found.tool == "search_recordings" && found.body["id"] as? String == "a" && result(found)["isError"] as? Bool == false)
        check(((result(found)["content"] as? [[String: Any]])?[0]["text"] as? String)?.contains("Launch") == true)

        // The way since 2026: every message says which version it speaks, in its headers, too.
        let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [String: Any]()]
        var message: [String: Any] = ["jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": search.merging(["_meta": meta]) { $1 }]
        let headers = ["mcp-protocol-version": "2026-07-28", "mcp-method": "tools/call", "mcp-name": "search_recordings"]
        check(result(await ask(message, headers: headers, recordings))["resultType"] as? String == "complete")
        check(code(await ask(message, headers: headers.merging(["mcp-name": "get_recording"]) { $1 }, recordings)) == -32020, "the headers say something else")
        message["params"] = search.merging(["_meta": ["io.modelcontextprotocol/protocolVersion": "2031-01-01"]]) { $1 }
        let later = await ask(message, headers: headers)
        check(code(later) == -32022 && later.status == 400, "a version of the future")
        message = ["jsonrpc": "2.0", "id": 3, "method": "resources/list"]
        check(code(await ask(message)) == -32601)
        message = ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "delete_recording"]]
        check(code(await ask(message)) == -32602)
    }

    /// Only with the whole address, only from this Mac, and never for a page in a browser.
    static func refusing() async {
        func status(_ method: String = "POST", _ path: String = "/claude/secret", _ headers: [String: String] = ["host": "127.0.0.1:41000"]) async -> Int {
            let request = LocalRequest(method: method, path: path, headers: headers, body: Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8))
            return await AssistantAccess.answer(request, port: 41000, token: { $0 == .chatgpt ? "other" : "secret" }) { tools([]) }.response.status
        }
        let answers = [
            await status(), await status("POST", "/claude/Secret"), await status("POST", "/claude"), await status("POST", "/someone/secret"),
            await status("GET"), await status("POST", "/claude/secret", ["host": "evil.example:41000"]),
            await status("POST", "/claude/secret", ["host": "127.0.0.1:41000", "origin": "https://evil.example"]), await status("POST", "/claude/secret", [:]),
        ]
        check(answers == [200, 404, 404, 404, 405, 403, 403, 403], "\(answers)")
        let (wrong, right) = (await status("POST", "/chatgpt/secret"), await status("POST", "/chatgpt/other"))
        check(wrong == 404 && right == 200, "each app has its own")

        // Open Pocket shows that it knows the address without saying it. The value is from `openssl dgst -sha256 -hmac secret`.
        let number = "00112233445566778899aabbccddeeff"
        let asked = LocalRequest(method: "GET", path: "/claude/proof/\(number)", headers: ["host": "127.0.0.1:41000"], body: Data())
        let shown = await AssistantAccess.answer(asked, port: 41000, token: { _ in "secret" }) { tools([]) }
        check(shown.response.body == Data(#"{"proof":"877629bd5bfe88551920eb1d7a889724f2a498327372fe771e3413f36551115f"}"#.utf8) && shown.app == nil)
        let (short, posted) = (await status("GET", "/claude/proof/1"), await status("POST", "/claude/proof/\(number)"))
        check(short == 404 && posted == 404)
        for id in ["-1e400", "[1]", "null"] {
            let reply = await AssistantProtocol.reply(to: Data(#"{"jsonrpc":"2.0","id":\#(id),"method":"ping"}"#.utf8), headers: [:]) { tools([]) }
            check(reply.status == 400 && reply.body?.isEmpty == false, id)
        }
    }

    /// What the person takes away stays away, even if this Mac can't write it down.
    static func takingAway(in folder: URL) throws {
        let store = RecordingsStore(source: .preview), home = folder.appendingPathComponent("Support"), file = home.appendingPathComponent("assistants.json")
        let access = AssistantAccess(store: store, file: file)
        access.turn(true)
        let claude = access.address(for: .claude), chatGPT = access.address(for: .chatgpt)
        check(claude != chatGPT && AssistantAccess(store: store, file: file).address(for: .claude) == claude, "kept for the next start")
        access.disconnect(.claude)
        let next = AssistantAccess(store: store, file: file)
        check(next.isOn && next.address(for: .claude) == access.address(for: .claude) && next.address(for: .claude) != claude && next.address(for: .chatgpt) == chatGPT)
        // Nothing new can be written there; only what is there can go.
        let new = file.appendingPathExtension("new")
        try FileManager.default.createDirectory(at: new.appendingPathComponent("x"), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: new.path)
        access.turn(false)
        check(!AssistantAccess(store: store, file: file).isOn && access.problem == nil, "off stays off")
        access.turn(true)
        check(access.problem != nil, "and the person learns when on doesn’t last")
        access.turn(false)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: new.path)
    }

    static func requests() {
        func parse(_ text: String) -> String {
            switch LocalRequest.parse(Data(text.utf8)) {
            case .unfinished: return "unfinished"
            case .refused(let status): return "\(status)"
            case .request(let request): return "\(request.method) \(request.path) \(String(decoding: request.body, as: UTF8.self))"
            }
        }
        let head = "POST /a HTTP/1.1\r\nHost: x\r\nContent-Length: 4\r\n"
        check(parse(head + "\r\nbody and more") == "POST /a body" && parse(head + "\r\nbod") == "unfinished" && parse(head) == "unfinished")
        check(parse("GET / HTTP/1.1\r\n\r\n") == "GET / ")
        check(parse(head + "Content-Length: 5\r\n\r\nbody") == "400", "two lengths")
        check(parse("POST /a HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") == "411")
        check(parse("POST /a HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n") == "413")
        check(parse(String(repeating: "x", count: 20_000)) == "431")
        check(parse("hello\r\n\r\n") == "400")
    }

    // MARK: The file for Claude

    static func extensionFile(in folder: URL) throws {
        let script = Data("'use strict';\n".utf8), address = "http://127.0.0.1:41000/claude/secret"
        let file = folder.appendingPathComponent("test.mcpb"), out = folder.appendingPathComponent("unpacked")
        try ClaudeExtension.file(address: address, script: script, icon: Data([1, 2, 3]), version: "1.2.3").write(to: file)
        let unzip = Process()
        (unzip.executableURL, unzip.arguments) = (URL(fileURLWithPath: "/usr/bin/unzip"), ["-qq", file.path, "-d", out.path])
        try unzip.run()
        unzip.waitUntilExit()
        check(unzip.terminationStatus == 0, "a whole ZIP file")
        func json(_ name: String) throws -> [String: Any] { try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent(name))) as! [String: Any] }
        let manifest = try json("manifest.json"), about = try json("server/about.json")
        check(manifest["version"] as? String == "1.2.3" && (manifest["tools"] as? [Any])?.count == 3 && about["address"] as? String == address)
        check(try Data(contentsOf: out.appendingPathComponent("server/index.js")) == script)
    }
}
