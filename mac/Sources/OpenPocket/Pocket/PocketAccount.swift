import AppKit
import CryptoKit
import Foundation

/// Signs in to Pocket in the browser and derives the key Pocket's own app pairs recorders with:
/// the account ID's first 16 characters (the vendor web bind-key algorithm, as on iPhone,
/// `src/lib/account`). Only `get_account_info` is called; tokens are never stored.
enum PocketAccount {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    struct Result { let key: String; let accountLabel: String }

    static let mcpURL = "https://public.heypocketai.com/mcp"
    private static let discoveryURL = URL(string: "https://public.heypocketai.com/.well-known/oauth-authorization-server")!
    private static let trustedHosts: Set<String> = ["production.heypocketai.com", "public.heypocketai.com"]
    private static let protocolVersion = "2025-03-26"

    static func signIn() async throws -> Result {
        let metadata = try object(await request(discoveryURL))
        guard (metadata["code_challenge_methods_supported"] as? [String])?.contains("S256") == true,
              (metadata["token_endpoint_auth_methods_supported"] as? [String])?.contains("none") == true else {
            throw Failure("Pocket doesn’t offer app sign-in right now. Paste your key instead.")
        }
        let authorize = try trusted(metadata["authorization_endpoint"])
        let token = try trusted(metadata["token_endpoint"])
        let register = try trusted(metadata["registration_endpoint"])

        let callback = try LoopbackCallback()
        defer { callback.stop() }
        let redirect = try await callback.start()

        let registered = try object(await request(register, json: [
            "client_name": "OpenPocket", "application_type": "native", "redirect_uris": [redirect],
            "grant_types": ["authorization_code"], "response_types": ["code"],
            "token_endpoint_auth_method": "none", "scope": "mcp:read",
        ]))
        guard let clientID = registered["client_id"] as? String, !clientID.isEmpty, clientID.count <= 512,
              registered["client_secret"] == nil else {
            throw Failure("Pocket didn’t accept Open Pocket’s sign-in. Paste your key instead.")
        }

        let verifier = randomString()
        let state = randomString()
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var url = URLComponents(url: authorize, resolvingAgainstBaseURL: false)!
        url.queryItems = (url.queryItems ?? []) + [
            .init(name: "response_type", value: "code"), .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: "mcp:read"),
            .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "resource", value: mcpURL),
        ]
        guard let authURL = url.url else { throw Failure("Couldn’t prepare Pocket sign-in. Try again.") }
        _ = await MainActor.run { NSWorkspace.shared.open(authURL) }

        let params = try await callback.wait(timeout: 5 * 60)
        if params["error"] != nil { throw Failure("Pocket sign-in was cancelled.") }
        guard params["state"] == state, let code = params["code"], !code.isEmpty, code.count <= 4096 else {
            throw Failure("Pocket sign-in couldn’t be verified. Start again.")
        }
        let tokens = try object(await request(token, form: [
            "grant_type": "authorization_code", "client_id": clientID, "code": code,
            "redirect_uri": redirect, "code_verifier": verifier, "resource": mcpURL,
        ]))
        guard let access = tokens["access_token"] as? String, !access.isEmpty,
              (tokens["token_type"] as? String)?.lowercased() ?? "bearer" == "bearer" else {
            throw Failure("Pocket didn’t return a valid sign-in. Try again.")
        }
        return try await readAccount(token: access)
    }

    /// The first 16 characters of the account ID, padded with zeros.
    static func deriveKey(userID: String) throws -> String {
        guard !userID.isEmpty, userID.count <= 128,
              userID.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else {
            throw Failure("Pocket returned an account ID Open Pocket can’t use. Paste your key instead.")
        }
        let key = String(userID.prefix(16)).padding(toLength: 16, withPad: "0", startingAt: 0)
        guard Keystore.isValid(key) else { throw Failure("Pocket returned an account ID Open Pocket can’t use. Paste your key instead.") }
        return key
    }

    // MARK: - Account info over MCP

    private static func readAccount(token: String) async throws -> Result {
        var session: String?
        var version = protocolVersion
        func rpc(_ id: Int?, _ method: String, _ params: [String: Any] = [:]) async throws -> Any? {
            var body: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
            if let id { body["id"] = id }
            var headers = ["Authorization": "Bearer \(token)", "Accept": "application/json, text/event-stream",
                           "MCP-Protocol-Version": version]
            if let session { headers["Mcp-Session-Id"] = session }
            let (data, response) = try await send(URL(string: mcpURL)!, body: try JSONSerialization.data(withJSONObject: body),
                                                  contentType: "application/json", headers: headers)
            if let s = response.value(forHTTPHeaderField: "Mcp-Session-Id"), !s.isEmpty { session = s }
            guard let id else { return nil }
            return try rpcResult(data, contentType: response.value(forHTTPHeaderField: "Content-Type") ?? "", id: id)
        }
        let initialized = try await rpc(1, "initialize", ["protocolVersion": protocolVersion, "capabilities": [String: Any](),
                                                          "clientInfo": ["name": "OpenPocket", "version": "0.1.0"]])
        if let v = (initialized as? [String: Any])?["protocolVersion"] as? String, v.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            version = v
        }
        _ = try await rpc(nil, "notifications/initialized")
        let tool = try await rpc(2, "tools/call", ["name": "get_account_info", "arguments": [String: Any]()])
        return try accountInfo(tool)
    }

    /// Accepts a JSON reply or a server-sent event stream; returns the result for `id`.
    static func rpcResult(_ data: Data, contentType: String, id: Int) throws -> Any {
        let text = String(decoding: data, as: UTF8.self)
        var messages: [Data] = []
        if contentType.contains("text/event-stream") {
            for block in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n") {
                let payload = block.split(separator: "\n").filter { $0.hasPrefix("data:") }
                    .map { $0.dropFirst(5).drop(while: { $0 == " " }) }.joined(separator: "\n")
                if !payload.isEmpty { messages.append(Data(payload.utf8)) }
            }
        } else {
            messages.append(data)
        }
        for m in messages {
            guard let message = (try? JSONSerialization.jsonObject(with: m)) as? [String: Any],
                  message["id"] as? Int == id else { continue }
            if message["error"] != nil { throw Failure("Pocket couldn’t read your account. Try signing in again.") }
            if let result = message["result"] { return result }
        }
        throw Failure("Pocket didn’t finish reading your account. Try again.")
    }

    static func accountInfo(_ result: Any?) throws -> Result {
        guard let tool = result as? [String: Any], tool["isError"] as? Bool != true else {
            throw Failure("Pocket couldn’t read your account. Try signing in again.")
        }
        var candidates: [Any] = []
        if let s = tool["structuredContent"] { candidates.append(s) }
        for block in tool["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "text" {
            if let text = block["text"] as? String, let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8)) {
                candidates.append(parsed)
            }
        }
        for candidate in candidates {
            guard let envelope = candidate as? [String: Any], envelope["success"] as? Bool != false else { continue }
            let data = envelope["data"] as? [String: Any] ?? envelope
            guard let userID = data["userId"] as? String else { continue }
            let email = (data["email"] as? String).flatMap { $0.count <= 254 ? $0 : nil }
            return Result(key: try deriveKey(userID: userID), accountLabel: email ?? "Pocket account")
        }
        throw Failure("Pocket didn’t return your account ID. Paste your key instead.")
    }

    // MARK: - HTTP

    private static func trusted(_ value: Any?) throws -> URL {
        guard let s = value as? String, let url = URL(string: s), url.scheme == "https", url.user == nil,
              url.password == nil, url.port == nil, url.fragment == nil, let host = url.host, trustedHosts.contains(host) else {
            throw Failure("Pocket returned an unexpected sign-in address. Paste your key instead.")
        }
        return url
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure("Pocket returned an unreadable reply. Try again.")
        }
        return o
    }

    private static func request(_ url: URL, json: [String: Any]) async throws -> Data {
        try await send(url, body: JSONSerialization.data(withJSONObject: json), contentType: "application/json").0
    }

    private static func request(_ url: URL, form: [String: String]) async throws -> Data {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        func encode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: safe) ?? "" }
        let body = form.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&")
        return try await send(url, body: Data(body.utf8), contentType: "application/x-www-form-urlencoded").0
    }

    private static func request(_ url: URL) async throws -> Data { try await send(url, body: nil, contentType: nil).0 }

    private static func send(_ url: URL, body: Data?, contentType: String?, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if let body { r.httpMethod = "POST"; r.httpBody = body }
        if let contentType { r.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: r) }
        catch { throw Failure("Couldn’t reach Pocket. Check your internet connection and try again.") }
        guard let http = response as? HTTPURLResponse else { throw Failure("Pocket returned an unreadable reply. Try again.") }
        guard (200..<300).contains(http.statusCode) else {
            throw Failure(http.statusCode == 401 ? "Pocket rejected the sign-in. Try again."
                                                 : "Pocket couldn’t complete the request (HTTP \(http.statusCode)). Try again.")
        }
        guard data.count <= 256_000 else { throw Failure("Pocket returned an unexpectedly large reply.") }
        return (data, http)
    }

    /// No cookies, no cache, no redirects.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func randomString() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
