import Foundation
import Network

/// One-shot `http://127.0.0.1:<port>/callback` listener for the browser's OAuth redirect.
/// Pocket only registers HTTPS or loopback redirects, so the Mac signs in like a native app (RFC 8252).
/// All state is touched on `queue` only.
final class LoopbackCallback: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "OpenPocket.oauth-callback")
    private var continuation: CheckedContinuation<[String: String], Error>?
    private var finished = false
    /// A redirect that arrived before `wait` was called.
    private var early: Result<[String: String], Error>?
    private var started = false

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        params.acceptLocalOnly = true
        listener = try NWListener(using: params)
    }

    /// Starts listening and returns the redirect URI with the port the system chose.
    func start() async throws -> String {
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<String, Error>) in
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, !self.started else { return }
                switch state {
                case .ready:
                    self.started = true
                    ready.resume(returning: "http://127.0.0.1:\(self.listener.port?.rawValue ?? 0)/callback")
                case .failed(let error):
                    self.started = true
                    ready.resume(throwing: error)
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        }
    }

    /// Waits for the redirect's query parameters.
    func wait(timeout: TimeInterval) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String: String], Error>) in
            queue.async {
                if let early = self.early { self.finished = true; c.resume(with: early); return }
                self.continuation = c
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    self.finish(.failure(PocketAccount.Failure("Pocket sign-in timed out. Try again.")))
                }
            }
        }
    }

    func stop() {
        queue.async { self.finish(.failure(CancellationError())) }
        listener.cancel()
    }

    private func finish(_ result: Result<[String: String], Error>) {
        guard !finished else { return }
        guard let c = continuation else { if early == nil { early = result }; return }
        finished = true
        continuation = nil
        c.resume(with: result)
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let line = request.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
            let parts = line.split(separator: " ")
            let target = parts.count >= 2 && parts[0] == "GET" ? String(parts[1]) : ""
            let components = URLComponents(string: target)
            let isCallback = components?.path == "/callback"
            var params: [String: String] = [:]
            for item in components?.queryItems ?? [] { params[item.name] = item.value ?? "" }

            let body = isCallback
                ? "<!doctype html><meta charset=utf-8><title>Open Pocket</title><body style=\"font:16px -apple-system;padding:48px\"><h2>You can close this tab.</h2><p>Open Pocket is finishing sign-in.</p>"
                : "Not found"
            let response = "HTTP/1.1 \(isCallback ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n\(body)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
            if isCallback { self.finish(.success(params)) }
        }
    }
}
