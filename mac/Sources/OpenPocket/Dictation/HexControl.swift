import AppKit
import Foundation

/// The person's real home folder. In the App Sandbox `homeDirectoryForCurrentUser` is the app's
/// container, so paths the entitlements' home-relative exceptions allow must start from this instead.
let userHome: URL = {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
        return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser
}()

/// The Hex app itself.
enum HexApp {
    static let bundleID = "anomaly.hex"
    static var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func open() {
        guard let url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        // It works from the menu bar; the person stays in Open Pocket.
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    static func get() { NSWorkspace.shared.open(URL(string: "https://anoma.ly/hex/")!) }
}

/// Drives Hex (anoma.ly/hex) through its local API instead of a hotkey: `POST /control` on
/// 127.0.0.1 with the bearer token from Hex's owner-only `local-api.json` (wire format version 6,
/// github.com/anomalyco/hex docs/cli.md). Open Pocket asks Hex to dictate from Pocket Mic for that
/// one dictation (`mic`, Labs › Pick the microphone from the CLI), so Hex's saved microphone and the
/// system default input stay as they are, and no key is pressed.
enum HexControl {
    enum State: Equatable {
        case notInstalled
        /// No discovery file, or nothing answers.
        case notRunning
        /// Running, but the lab that lets Open Pocket pick the microphone is off.
        case needsMicLab
        case ready
    }

    struct Failure: LocalizedError {
        let message: String
        /// Hex itself can't work right now, so the next try would fail as well.
        var isAboutHex = false
        var errorDescription: String? { message }
    }

    /// How Pocket Mic appears in Hex's microphone list.
    static let micName = "Pocket Mic"
    static let folder = userHome.appendingPathComponent("Library/Application Support/hex")
    private static let version = 6

    /// The model and language Hex dictates with, from `status`.
    static func dictationModel() async throws -> (id: String, language: String) {
        let model = try await send(["command": "status"])["model"] as? [String: Any]
        guard let id = model?["id"] as? String, !id.isEmpty else {
            throw Failure(message: "Hex has no speech model yet. Choose one in Hex.", isAboutHex: true)
        }
        return (id, model?["language"] as? String ?? "auto")
    }

    static func state() async -> State {
        guard let reply = try? await send(["command": "status"]) else { return HexApp.url == nil ? .notInstalled : .notRunning }
        let labs = reply["labs"] as? [String] ?? []
        return labs.contains("dictation-mic") ? .ready : .needsMicLab
    }

    /// Turns on Labs › Pick the microphone from the CLI. Only on the person's click.
    static func enableMicLab() async throws {
        // Hex's wire format takes every `settings-set` value as a string; a JSON `true` is a 400.
        try check(await send(["command": "settings-set", "key": "labs.dictation_mic", "value": "on"]))
    }

    /// Opens Hex if it is closed, and waits until it answers. True when it had to be opened.
    @discardableResult
    static func wake() async throws -> Bool {
        guard await state() == .notRunning else { return false }
        HexApp.open()
        for _ in 0..<40 {
            await sleep(ms: 500)
            if await state() != .notRunning { return true }
        }
        throw Failure(message: "Hex didn’t open.", isAboutHex: true)
    }

    static func startDictation() async throws {
        let isNew = try await wake()
        for attempt in 0... {
            let reply = try await send(["command": "dictation", "action": "start", "mic": micName])
            // Just after it was opened it still loads its speech model.
            if attempt < (isNew ? 20 : 6), reply["code"] as? String == "not-ready" {
                await sleep(ms: 500)
                continue
            }
            try check(reply)
            // It was recording already. That may be one of ours it was never told to stop, or something else.
            if reply["changed"] as? Bool == false, AudioDevices.pocketMic.map(AudioDevices.isInUse) != true {
                throw Failure(message: "Hex is already listening to another microphone.")
            }
            return
        }
    }

    /// Throws when Hex drops the dictation because it heard nothing. False when it wasn't listening any more.
    static func stopDictation() async throws -> Bool {
        let reply = try await send(["command": "dictation", "action": "stop"])
        try check(reply)
        return reply["changed"] as? Bool != false
    }

    static func cancelDictation() async {
        _ = try? await send(["command": "dictation", "action": "cancel"])
    }

    /// Dictations Hex still writes down or pastes; nil when it doesn't answer.
    static func pendingJobs() async -> Int? {
        ((try? await send(["command": "status"]))?["capture"] as? [String: Any])?["pending_jobs"] as? Int
    }

    private static func check(_ reply: [String: Any]) throws {
        guard reply["status"] as? String == "error" else { return }
        let code = reply["code"] as? String ?? ""
        switch code {
        case "disabled":
            throw Failure(message: "Hex needs Labs › Pick the microphone from the CLI. Turn it on in Open Pocket’s Setup.")
        case "not-found":
            throw Failure(message: "Hex can’t find Pocket Mic. Check that it’s installed in Setup.")
        case "not-ready":
            throw Failure(message: "Hex isn’t set up yet. Open Hex and finish its setup.")
        case "discarded":
            throw Failure(message: "Hex heard only silence.")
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
            throw Failure(message: "Hex isn’t running. Open Hex, then try again.", isAboutHex: true)
        }
        return d
    }

    private static func send(_ command: [String: Any]) async throws -> [String: Any] {
        var body = command
        body["version"] = version
        let (status, reply) = try await post("/control", body: try JSONSerialization.data(withJSONObject: body),
                                             contentType: "application/json", timeout: 12)
        guard status == 200, let reply else {
            let code = reply?["code"] as? String ?? "HTTP \(status)"
            throw Failure(message: "Hex didn’t accept the request (\(code)). Update Hex, then try again.", isAboutHex: true)
        }
        return reply
    }

    /// One request to Hex's local API; answers the HTTP status and the JSON reply, if any.
    static func post(_ path: String, query: [URLQueryItem] = [], body: Data, contentType: String,
                     timeout: TimeInterval) async throws -> (Int, [String: Any]?) {
        let d = try discovery()
        var url = URLComponents(string: "http://127.0.0.1:\(d.port)\(path)")!
        if !query.isEmpty { url.queryItems = query }
        var request = URLRequest(url: url.url!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(d.token)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch { throw Failure(message: "Hex isn’t answering. Open Hex, then try again.", isAboutHex: true) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    // MARK: - Has it typed?

    /// Whether Hex saved a text in its history since then, which it does when it is done with a dictation. What the text is
    /// doesn't leave this function: a history of dictations is Hex's business.
    static func hasText(since: Date) -> Bool {
        guard let history = try? Data(contentsOf: folder.appendingPathComponent("history.json")) else { return false }
        return hasText(in: history, since: since)
    }

    static func hasText(in history: Data, since: Date) -> Bool {
        let root = (try? JSONSerialization.jsonObject(with: history)) as? [String: Any]
        return (root?["entries"] as? [[String: Any]] ?? []).contains { entry in
            guard let time = (entry["timestamp_ms"] as? NSNumber)?.doubleValue, let text = entry["final_text"] as? String else { return false }
            return time >= since.timeIntervalSince1970 * 1000 && !text.isEmpty
        }
    }
}
