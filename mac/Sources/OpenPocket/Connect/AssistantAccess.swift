import CryptoKit
import Foundation

/// Whether Claude, ChatGPT and other assistants may read the library, and which of them do. Off until the person turns it
/// on. Main thread.
final class AssistantAccess: ObservableObject, @unchecked Sendable {
    /// Each app gets an address of its own, so Open Pocket can tell which one reads, and each can be disconnected by itself.
    enum App: String, CaseIterable { case claude, chatgpt, other }

    struct Use: Codable, Equatable {
        /// The last time it was there at all.
        var seen: Date
        /// The last time it read something.
        var read: Date?
    }

    private struct Records: Codable {
        var isOn = false
        /// Below the ports macOS hands out by itself, and kept: the address is written down in the other apps.
        var port = AssistantAccess.newPort()
        var tokens = Dictionary(uniqueKeysWithValues: App.allCases.map { ($0.rawValue, AssistantAccess.newToken()) })
        var uses: [String: Use] = [:]
    }

    @Published private(set) var isOn = false
    @Published private(set) var uses: [App: Use] = [:]
    @Published private(set) var problem: String?

    private var records: Records
    private let file: URL?
    private let store: RecordingsStore
    private var server: LocalServer?

    /// `file` is nil where nothing may be saved, as in `--snapshot` renders.
    init(store: RecordingsStore, file: URL?) {
        (self.store, self.file) = (store, file)
        records = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Records.self, from: $0) } ?? Records()
        show()
    }

    func start() { if records.isOn { open() } }

    func turn(_ on: Bool) {
        guard on != records.isOn else { return }
        records.isOn = on
        problem = nil
        if on { open() } else {
            server?.stop()
            server = nil
        }
        save(isTakingAway: !on)
    }

    /// Whoever has it can read the recordings, on this Mac only.
    func address(for app: App) -> String { "http://127.0.0.1:\(records.port)/\(app.rawValue)/\(records.tokens[app.rawValue] ?? "")" }

    /// The app's address stops working at once. To read again, it needs the new one.
    func disconnect(_ app: App) {
        records.tokens[app.rawValue] = Self.newToken()
        records.uses[app.rawValue] = nil
        save(isTakingAway: true)
    }

    // MARK: Answering

    private func open() {
        guard file != nil else { return }
        let port = records.port
        server = LocalServer(port: port, answer: { [weak self] request in
            let (response, app, tool) = await Self.answer(request, port: port, token: { await self?.token(of: $0) }, library: { [weak self] in
                guard let self else { throw LibraryTools.Failure(text: "Open Pocket is closing.") }
                return try await self.library()
            })
            if let app { DispatchQueue.main.async { self?.used(app, tool != nil) } }
            return response
        }, changed: { [weak self] state in
            switch state {
            case .busy where self?.uses.isEmpty == true: self?.move()
            case .busy: self?.problem = "Another app on this Mac uses port \(port), which Claude and ChatGPT need to reach Open Pocket. Quit it, or restart your Mac."
            case .failed(let reason): self?.problem = "Claude and ChatGPT can’t reach Open Pocket. \(reason)"
            default: self?.problem = nil
            }
        })
        server?.start()
    }

    /// No app has been here, so the address can still change.
    private func move() {
        server?.stop()
        records.port = Self.newPort()
        save()
        open()
    }

    @MainActor private func token(of app: App) -> String? { records.tokens[app.rawValue] }

    /// Only with the whole address, and never for a page in a browser, which always says where it comes from.
    static func answer(_ request: LocalRequest, port: UInt16, token: (App) async -> String?,
                       library: () async throws -> LibraryTools) async -> (response: LocalResponse, app: App?, tool: String?) {
        func refuse(_ status: Int, _ headers: [String: String] = [:]) -> (LocalResponse, App?, String?) { (LocalResponse(status: status, headers: headers), nil, nil) }
        guard request.headers["origin"] == nil, ["127.0.0.1:\(port)", "localhost:\(port)"].contains(request.headers["host"] ?? "") else { return refuse(403) }
        let path = request.path.split(separator: "/").map(String.init)
        guard path.count >= 2, let app = App(rawValue: path[0]), let token = await token(app), !token.isEmpty else { return refuse(404) }
        if path.count == 3, path[1] == "proof", request.method == "GET", (16...64).contains(path[2].utf8.count) {
            return (LocalResponse(status: 200, body: Data(#"{"proof":"\#(proof(path[2], token))"}"#.utf8)), nil, nil)
        }
        guard path.count == 2, isEqual(path[1], token) else { return refuse(404) }
        guard request.method == "POST" else { return refuse(405, ["Allow": "POST"]) }
        let reply = await AssistantProtocol.reply(to: request.body, headers: request.headers, library: library)
        return (LocalResponse(status: reply.status, body: reply.body), reply.status < 400 ? app : nil, reply.tool)
    }

    /// Shows whoever asks with a number of their own that this is Open Pocket. While it is closed another app could take its
    /// port, and would be told the address; the extension for Claude asks for this first.
    static func proof(_ number: String, _ token: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data("open-pocket \(number)".utf8), using: SymmetricKey(data: Data(token.utf8)))
            .map { String(format: "%02x", $0) }.joined()
    }

    @MainActor private func library() throws -> LibraryTools {
        if store.status == .ready || !store.listed.isEmpty { return LibraryTools(recordings: store.listed) }
        switch store.status {
        case .signedOut, .unavailable: throw LibraryTools.Failure(text: "iCloud Drive isn’t available on this Mac, so Open Pocket can’t read its recordings. The person can turn it on in System Settings.")
        default: throw LibraryTools.Failure(text: "Open Pocket is still reading the library. Ask again in a moment.")
        }
    }

    private func used(_ app: App, _ isReading: Bool) {
        let now = Date()
        records.uses[app.rawValue] = Use(seen: now, read: isReading ? now : records.uses[app.rawValue]?.read)
        save()
    }

    // MARK: Keeping

    private func show() {
        if isOn != records.isOn { isOn = records.isOn }
        let next = Dictionary(uniqueKeysWithValues: App.allCases.compactMap { app in records.uses[app.rawValue].map { (app, $0) } })
        if uses != next { uses = next }
    }

    /// For this user only, because the addresses are in it.
    private func save(isTakingAway: Bool = false) {
        show()
        guard let file, let data = try? JSONEncoder().encode(records) else { return }
        let new = file.appendingPathExtension("new")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: new)
        guard !FileManager.default.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) || rename(new.path, file.path) != 0 else { return }
        // What an app may no longer do has to last, even when this Mac can't write it down: without the file, none may read.
        if isTakingAway, unlink(file.path) == 0 || errno == ENOENT { return }
        problem = "This Mac couldn’t save the setting. Free some storage and try again."
    }

    private static func newPort() -> UInt16 { .random(in: 41_000...48_999) }

    /// 160 bits, in letters and digits that can’t be mistaken for each other.
    private static func newToken() -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<32).map { _ in letters[Int.random(in: 0..<letters.count)] })
    }

    /// Takes the same time wherever the first difference is.
    private static func isEqual(_ a: String, _ b: String) -> Bool {
        let a = Array(a.utf8), b = Array(b.utf8)
        return a.count == b.count && zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(isOn: Bool, uses: [App: Use] = [:], problem: String? = nil) {
        (self.isOn, self.uses, self.problem) = (isOn, uses, problem)
    }
}
