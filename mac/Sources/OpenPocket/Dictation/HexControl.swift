import Foundation

/// Drives Hex (anoma.ly/hex) through its local API instead of a hotkey: `POST /control` on
/// 127.0.0.1 with the bearer token from Hex's owner-only `local-api.json` (wire format version 6,
/// github.com/anomalyco/hex docs/cli.md). Open Pocket asks Hex to dictate from Pocket Mic for that
/// one dictation (`mic`, Labs › Pick the microphone from the CLI), so Hex's saved microphone and the
/// system default input stay as they are, and no key is pressed. History is only read.
enum HexControl {
    enum State: Equatable {
        /// Hex isn't installed or running (no discovery file, or nothing answers).
        case notRunning
        /// Running, but the lab that lets Open Pocket pick the microphone is off.
        case needsMicLab
        case ready
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// How Pocket Mic appears in Hex's microphone list.
    static let micName = "Pocket Mic"
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/hex")
    private static let version = 6

    static func state() async -> State {
        guard let reply = try? await send(["command": "status"]) else { return .notRunning }
        let labs = reply["labs"] as? [String] ?? []
        return labs.contains("dictation-mic") ? .ready : .needsMicLab
    }

    /// Turns on Labs › Pick the microphone from the CLI. Only on the person's click.
    static func enableMicLab() async throws {
        try check(await send(["command": "settings-set", "key": "labs.dictation_mic", "value": true]))
    }

    static func startDictation() async throws {
        try check(await send(["command": "dictation", "action": "start", "mic": micName]))
    }

    static func stopDictation() async throws {
        try check(await send(["command": "dictation", "action": "stop"]))
    }

    static func cancelDictation() async {
        _ = try? await send(["command": "dictation", "action": "cancel"])
    }

    private static func check(_ reply: [String: Any]) throws {
        guard reply["status"] as? String == "error" else { return }
        let code = reply["code"] as? String ?? ""
        switch code {
        case "disabled":
            throw Failure(message: "Hex needs Labs › Pick the microphone from the CLI. Turn it on in Open Pocket's Setup.")
        case "not-found":
            throw Failure(message: "Hex can't find Pocket Mic. Check that it's installed in Setup.")
        default:
            throw Failure(message: "Hex refused: \(reply["message"] as? String ?? code)")
        }
    }

    // MARK: - Transport

    private struct Discovery: Decodable { let port: Int; let token: String }

    private static func discovery() throws -> Discovery {
        let url = folder.appendingPathComponent("local-api.json")
        guard let data = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(Discovery.self, from: data),
              (1...65535).contains(d.port), !d.token.isEmpty else {
            throw Failure(message: "Hex isn't running. Open Hex, then try again.")
        }
        return d
    }

    private static func send(_ command: [String: Any]) async throws -> [String: Any] {
        let d = try discovery()
        var body = command
        body["version"] = version
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(d.port)/control")!, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("Bearer \(d.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw Failure(message: "Hex isn't answering. Open Hex, then try again.") }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(message: "Hex didn't accept the request. Update Hex, then try again.")
        }
        return reply
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    // MARK: - History

    /// The first Hex dictation saved between `start` and two minutes after `end`, from `history.json`.
    static func text(start: Date, end: Date) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("history.json")),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let entries = root["entries"] as? [[String: Any]] else { return nil }
        let from = (start.timeIntervalSince1970 - 2) * 1000
        let to = (end.timeIntervalSince1970 + 120) * 1000
        return entries
            .compactMap { e -> (Double, String)? in
                guard let t = (e["timestamp_ms"] as? NSNumber)?.doubleValue, t >= from, t <= to,
                      let text = e["final_text"] as? String, !text.isEmpty else { return nil }
                return (t, text)
            }
            .min { $0.0 < $1.0 }?.1
    }
}
