import Foundation
import Network

/// One HTTP request, as much of it as has arrived.
struct LocalRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    enum Parsed { case unfinished, request(LocalRequest), refused(Int) }

    static let maxHead = 16 * 1024, maxBody = 1024 * 1024

    static func parse(_ data: Data) -> Parsed {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > maxHead ? .refused(431) : .unfinished }
        guard data.distance(from: data.startIndex, to: end.lowerBound) <= maxHead else { return .refused(431) }
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return .refused(400) }
        let lines = head.components(separatedBy: "\r\n"), first = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { return .refused(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon > line.startIndex else { return .refused(400) }
            let name = line[..<colon].lowercased(), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard headers[name] == nil || headers[name] == value || !["content-length", "host", "origin"].contains(name) else { return .refused(400) }
            headers[name] = value
        }
        guard headers["transfer-encoding"] == nil else { return .refused(411) }
        guard let length = Int(headers["content-length"] ?? "0"), length >= 0 else { return .refused(400) }
        guard length <= maxBody else { return .refused(413) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .unfinished }
        return .request(LocalRequest(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(body.prefix(length))))
    }
}

struct LocalResponse {
    var status: Int
    var body: Data?
    var headers: [String: String] = [:]

    private static let names = [200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed",
                                408: "Request Timeout", 411: "Length Required", 413: "Content Too Large", 431: "Request Header Fields Too Large", 503: "Service Unavailable"]

    var data: Data {
        var lines = ["HTTP/1.1 \(status) \(Self.names[status] ?? "Error")", "Content-Length: \(body?.count ?? 0)", "Connection: close", "Cache-Control: no-store"]
        if body != nil { lines.append("Content-Type: application/json") }
        lines += headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (body ?? Data())
    }
}

/// A small web server that only this Mac can reach. Everything is touched on `queue` only.
final class LocalServer: @unchecked Sendable {
    enum State: Equatable { case off, on, busy, failed(String) }

    private let port: UInt16
    private let answer: (LocalRequest) async -> LocalResponse
    private let changed: (State) -> Void
    private let queue = DispatchQueue(label: "OpenPocket.assistants")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var answering = Set<ObjectIdentifier>()
    private var isStopped = false

    private static let maxConnections = 32
    private static let patience: TimeInterval = 30

    /// `changed` is called on the main thread.
    init(port: UInt16, answer: @escaping (LocalRequest) async -> LocalResponse, changed: @escaping (State) -> Void) {
        (self.port, self.answer, self.changed) = (port, answer, changed)
    }

    func start() { queue.async { self.listen() } }

    func stop() {
        queue.async {
            self.isStopped = true
            self.listener?.cancel()
            self.listener = nil
            for connection in self.connections.values { connection.cancel() }
        }
    }

    private func listen() {
        guard !isStopped else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.acceptLocalOnly = true
        // Connections that were just closed don’t keep the port from being used again.
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return retry(.failed("This Mac didn’t allow it.")) }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.listener === listener else { return }
            switch state {
            case .ready: self.report(.on)
            case .waiting(let error), .failed(let error):
                listener.cancel()
                self.listener = nil
                self.retry(error == .posix(.EADDRINUSE) ? .busy : .failed(error.localizedDescription))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener.start(queue: queue)
    }

    private func retry(_ state: State) {
        report(state)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in self?.listen() }
    }

    private func report(_ state: State) {
        let isStopped = isStopped
        DispatchQueue.main.async { if !isStopped { self.changed(state) } }
    }

    // MARK: One request per connection

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maxConnections, !isStopped else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, Data())
        queue.asyncAfter(deadline: .now() + Self.patience) { [weak self, weak connection] in
            // Whatever hasn’t asked for anything by now never will.
            if let self, let connection, self.connections[id] === connection, !self.answering.contains(id) { connection.cancel() }
        }
    }

    private func receive(on connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            let all = earlier + (data ?? Data())
            switch LocalRequest.parse(all) {
            case .refused(let status): self.send(LocalResponse(status: status), on: connection)
            case .unfinished:
                if isComplete || error != nil { connection.cancel() } else { self.receive(on: connection, all) }
            case .request(let request):
                let id = ObjectIdentifier(connection)
                self.answering.insert(id)
                Task.detached(priority: .userInitiated) {
                    let response = await self.answer(request)
                    self.queue.async {
                        self.answering.remove(id)
                        self.send(response, on: connection)
                    }
                }
            }
        }
    }

    private func send(_ response: LocalResponse, on connection: NWConnection) {
        connection.send(content: response.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }
}
