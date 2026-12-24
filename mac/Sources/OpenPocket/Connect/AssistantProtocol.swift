import Foundation

/// How assistants talk to Open Pocket: the Model Context Protocol, in the revision without sessions (2026-07-28) and the
/// earlier ones that begin with `initialize`. Nothing is remembered from one message to the next.
enum AssistantProtocol {
    static let current = "2026-07-28"
    static let earlier = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let meta = "io.modelcontextprotocol"

    struct Reply {
        var status = 200
        var body: Data?
        /// The tool that was used, for “Last used today at 14:05”.
        var tool: String?
    }

    /// The answer to one message. `library` is only asked for when a tool is used.
    static func reply(to body: Data, headers: [String: String], library: () async throws -> LibraryTools) async -> Reply {
        guard let message = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else {
            return failure(nil, -32700, "Send one JSON-RPC message.", status: 400)
        }
        guard let method = message["method"] as? String else { return failure(nil, -32600, "The method is missing.", status: 400) }
        // Without an id it’s a notification, which isn’t answered.
        guard let id = message["id"] else { return Reply(status: 202) }
        // `-1e400` is read as minus infinity, which can't be written down again.
        guard id is String || (id as? NSNumber)?.doubleValue.isFinite == true else { return failure(nil, -32600, "The id must be text or a number.", status: 400) }
        let params = message["params"] as? [String: Any] ?? [:], about = params["_meta"] as? [String: Any] ?? [:]
        let version = about["\(meta)/protocolVersion"] as? String, header = headers["mcp-protocol-version"]
        if version == nil, method != "server/discover", header.map(earlier.contains) ?? true {
            return await answer(id, method, params, isCurrent: false, library)
        }
        // The version first: a later one may describe the client differently.
        if let version, version != current {
            return failure(id, -32022, "Unsupported protocol version", status: 400, data: ["supported": [current] + earlier, "requested": version])
        }
        guard let version, about["\(meta)/clientCapabilities"] is [String: Any] else {
            return failure(id, -32602, "_meta needs \(meta)/protocolVersion and \(meta)/clientCapabilities.", status: 400)
        }
        var expected = [("MCP-Protocol-Version", version), ("Mcp-Method", method)]
        if method == "tools/call" { expected.append(("Mcp-Name", params["name"] as? String ?? "")) }
        for (name, value) in expected {
            let given = headers[name.lowercased()].map(decoded)
            guard given == value else {
                return failure(id, -32020, "Header mismatch: \(name) is \(given.map { "“\($0)”" } ?? "missing"), the message has “\(value)”", status: 400)
            }
        }
        return await answer(id, method, params, isCurrent: true, library)
    }

    private static func answer(_ id: Any, _ method: String, _ params: [String: Any], isCurrent: Bool,
                               _ library: () async throws -> LibraryTools) async -> Reply {
        switch (method, isCurrent) {
        case ("server/discover", true): return result(id, discovery, isCurrent)
        case ("initialize", false):
            let asked = params["protocolVersion"] as? String ?? ""
            return result(id, ["protocolVersion": earlier.contains(asked) ? asked : earlier[0], "capabilities": ["tools": [String: Any]()],
                               "serverInfo": server, "instructions": LibraryTools.instructions], isCurrent)
        case ("ping", false): return result(id, [:], isCurrent)
        case ("tools/list", _): return result(id, isCurrent ? toolList : ["tools": tools], isCurrent)
        case ("tools/call", _):
            let name = params["name"] as? String ?? "", arguments = params["arguments"] ?? [String: Any]()
            guard LibraryTools.tools.contains(where: { $0.name == name }) else { return failure(id, -32602, "Unknown tool: \(name)") }
            guard let arguments = arguments as? [String: Any] else { return failure(id, -32602, "arguments must be an object.") }
            var content: [String: Any]
            do {
                let text = try await library().call(name, arguments) ?? ""
                content = ["content": [["type": "text", "text": text]], "isError": false]
            } catch {
                let text = (error as? LibraryTools.Failure)?.text ?? error.localizedDescription
                content = ["content": [["type": "text", "text": text]], "isError": true]
            }
            var reply = result(id, content, isCurrent)
            reply.tool = name
            return reply
        default: return failure(id, -32601, "Method not found: \(method)", status: isCurrent ? 404 : 200)
        }
    }

    // MARK: What never changes

    static var server: [String: Any] {
        ["name": "open-pocket", "title": "Open Pocket", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"]
    }

    static var tools: [[String: Any]] {
        LibraryTools.tools.map { tool in
            ["name": tool.name, "title": tool.title, "description": tool.text, "inputSchema": tool.schema,
             "annotations": ["title": tool.title, "readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false]]
        }
    }

    /// An assistant may keep these for an hour.
    private static let lasting: [String: Any] = ["ttlMs": 3_600_000, "cacheScope": "public"]
    static var toolList: [String: Any] { lasting.merging(["tools": tools]) { $1 } }
    static var discovery: [String: Any] {
        lasting.merging(["supportedVersions": [current] + earlier, "capabilities": ["tools": [String: Any]()], "instructions": LibraryTools.instructions]) { $1 }
    }

    // MARK: Messages

    private static func result(_ id: Any, _ value: [String: Any], _ isCurrent: Bool) -> Reply {
        let extra: [String: Any] = isCurrent ? ["resultType": "complete", "_meta": ["\(meta)/serverInfo": server]] : [:]
        return Reply(body: json(["jsonrpc": "2.0", "id": id, "result": value.merging(extra) { $1 }]))
    }

    private static func failure(_ id: Any?, _ code: Int, _ text: String, status: Int = 200, data: [String: Any]? = nil) -> Reply {
        var error: [String: Any] = ["code": code, "message": text], message: [String: Any] = ["jsonrpc": "2.0"]
        if let data { error["data"] = data }
        if let id { message["id"] = id }
        message["error"] = error
        return Reply(status: status, body: json(message))
    }

    private static func json(_ value: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// A header with other letters than ASCII comes as `=?base64?…?=`.
    private static func decoded(_ value: String) -> String {
        guard value.hasPrefix("=?base64?"), value.hasSuffix("?="), value.count >= 11,
              let data = Data(base64Encoded: String(value.dropFirst(9).dropLast(2))) else { return value }
        return String(decoding: data, as: UTF8.self)
    }
}
