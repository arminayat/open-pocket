import Foundation

/// A way to the recorder. Behind it is CoreBluetooth, in checks a stand-in.
@MainActor
protocol RecorderLink: AnyObject {
  /// Connects, however long that takes, and returns a conversation. `joined`: the recorder was connected already, so it
  /// knows the key. `after`: iOS waits this many seconds before it looks for the recorder, also while the app is paused. It
  /// connects at once while anything on this iPhone has the recorder.
  func open(_ peripheral: UUID, after seconds: Int) async throws -> (session: PocketSession, joined: Bool)
  func close()
  /// Also true for a connection iOS kept while the app was gone.
  var isConnected: Bool { get }
}

enum RecordingState: Equatable {
  case idle
  /// Without a time when it had started before anyone was listening.
  case recording(since: Date?)
}

enum RecorderCommand: String { case start, stop }

/// What this iPhone does with the recorder while Open Pocket isn't open: it stays connected, fetches new recordings, deletes
/// those deleted in the app, and starts or stops a recording for a control, Siri or Shortcuts. While the app is open, the
/// app holds the link itself (`src/contexts/pocket-context.tsx`); `pause` and `resume` pass it from one to the other.
@MainActor
final class RecorderService {
  struct Receiving: Equatable {
    let file: RecorderFile
    var received = 0
    var expected = 0
  }
  /// What it needs from its surroundings.
  struct Hooks {
    var key: () -> String? = { nil }
    /// Asks iOS for time to finish, and gives it back.
    var stayAwake: (Bool) -> Void = { _ in }
    /// `inReach`: false once the connection was lost while it recorded, so nobody knows how it went on.
    var recording: (RecordingState, _ inReach: Bool) -> Void = { _, _ in }
    var receiving: (Receiving?) -> Void = { _ in }
    var arrived: (Arrival) -> Void = { _ in }
    /// The app's own connection has to end too, or the recorder stays connected.
    var disconnected: () -> Void = {}
    /// The app holds the link, so it carries out the command and calls `answer`. False when it can't.
    var forward: (_ id: Int, RecorderCommand) -> Bool = { _, _ in false }
  }
  private struct Order {
    let id: Int
    let command: RecorderCommand
    /// The app carries it out.
    var isForwarded = false
    let done: CheckedContinuation<Void, Error>
  }

  static let unreachable = PocketFault(kind: .silent, message: "Pocket isn’t in reach. Wake it, keep it close and try again.")
  static let unknown = PocketFault(kind: .disconnected, message: "Open Pocket doesn’t know your Pocket yet. Open the app and connect it first.")
  /// How long a control waits for the recorder, and how long the iPhone stays away from a shared one.
  static let patience = 10.0
  static let awaySeconds = 15 * 60
  /// A connection that ended sooner was no good one.
  static let steadySeconds = 5 * 60

  let store: RecorderStore
  private let link: RecorderLink
  private let hooks: Hooks
  private let second: Duration
  private(set) var state = RecordingState.idle
  private var isInReach = true
  /// A reminder or a Live Activity may still be there from before iOS ended the app, so the first news always counts.
  private var isKnown = false
  /// The app isn't open, so the recorder is this service's to look after.
  private(set) var isInCharge = false

  private var session: PocketSession?
  private var loop: Task<Void, Never>?
  private var download: Task<Int, Error>?
  private var orders: [Order] = []
  private var lastOrder = 0
  /// Something may be new on the recorder, and it may need a moment to put it away.
  private var isDue = true
  private var isSettling = false
  /// iOS woke the app for something on the link it had kept, so the service looks once even if it has nothing to do.
  private var isWoken = false
  /// Connections in a row that failed or soon ended.
  private var trouble = 0
  private var failed: [String: Int] = [:]
  /// Deletions tried since the app was open. A recorder that doesn't carry one out must not keep new recordings waiting.
  private var triedToDelete: Set<String> = []
  /// The key the recorder refused; tried again only with another one.
  private var refusedKey: String?
  /// There is no way to the recorder, such as no permission for Bluetooth. Asking again at once wouldn't change that.
  private var isStuck = false
  private var bell: CheckedContinuation<Void, Never>?

  /// `second` is shorter in checks.
  init(store: RecorderStore, link: RecorderLink, hooks: Hooks, second: Duration = .seconds(1)) {
    self.store = store
    self.link = link
    self.hooks = hooks
    self.second = second
  }

  // MARK: - Passing the recorder on

  /// The app went to the background, or iOS started it there, `woken` by something on the link.
  func resume(woken: Bool = false) {
    (isInCharge, isDue, isWoken) = (true, true, woken)
    (isStuck, triedToDelete) = (false, [])
    // What the app didn't get to is the service's again.
    for index in orders.indices { orders[index].isForwarded = false }
    if canServe { work() } else if store.setup != nil { free() }
    ring()
  }

  /// Nothing to do without the app, so other devices can have the recorder.
  private func free() {
    letGo()
    hooks.disconnected()
    // The app ends its own connection, which takes a moment.
    Task {
      try? await Task.sleep(for: second * 3)
      if loop == nil { hooks.stayAwake(false) }
    }
  }

  /// The app opened. Finishes the question it is asking or the recording it is fetching, and leaves the link open, so the app
  /// can join it. True when there is such a link.
  func pause() async -> Bool {
    isInCharge = false
    if !link.isConnected { link.close() }
    ring()
    // Questions take a second or two. A recorder that went silent must not keep the app waiting.
    let limit = Task {
      try? await Task.sleep(for: second * 4)
      if !Task.isCancelled, download == nil { letGo() }
    }
    await loop?.value
    limit.cancel()
    // It was left in the meantime.
    guard !isInCharge else { return false }
    // Someone pressed a control just before opening the app.
    for order in orders where !order.isForwarded && !forward(order.id) { answer(order.id, with: Self.unreachable) }
    return link.isConnected
  }

  /// Ends its own connection.
  func letGo() {
    session = nil
    link.close()
  }

  /// Stops the download that is running. The recorder can't be told to, so the connection ends.
  func cancelDownload() { download?.cancel() }

  func apply(_ setup: RecorderSetup?) throws {
    let before = store.setup
    if setup == nil { store.clear() } else { try store.save(setup) }
    (refusedKey, isStuck) = (nil, false)
    if setup?.peripheral != before?.peripheral { letGo() }
    if setup != before { isDue = true; ring() }
  }

  /// What the recorder is doing. While the app holds the link, the app says so.
  func note(_ next: RecordingState, inReach: Bool = true) {
    var next = next
    // The time isn't forgotten because someone else noticed it later.
    if case .recording(nil) = next, case .recording = state { next = state }
    guard !isKnown || next != state || inReach != isInReach else { return }
    (state, isInReach, isKnown) = (next, inReach, true)
    hooks.recording(next, inReach)
  }

  // MARK: - Commands from outside the app

  func perform(_ command: RecorderCommand) async throws {
    guard store.setup != nil else { throw Self.unknown }
    lastOrder += 1
    let id = lastOrder
    let limit = Task {
      try? await Task.sleep(for: second * Self.patience)
      if !Task.isCancelled { answer(id, with: Self.unreachable) }
    }
    defer { limit.cancel() }
    try await withCheckedThrowingContinuation { done in
      orders.append(Order(id: id, command: command, done: done))
      if !isInCharge, forward(id) { return }
      (isInCharge, isStuck) = (true, false)
      // A download would keep the recorder busy for minutes.
      download?.cancel()
      if session == nil { link.close() }
      work()
      ring()
    }
  }

  /// Hands a command to the app.
  private func forward(_ id: Int) -> Bool {
    guard let index = orders.firstIndex(where: { $0.id == id }), hooks.forward(id, orders[index].command) else { return false }
    orders[index].isForwarded = true
    return true
  }
  /// Whether the app is still to carry it out: whoever asked may have given up, or the service took it back.
  func isForwarded(_ id: Int) -> Bool { orders.contains { $0.id == id && $0.isForwarded } }
  func appAnswered(_ id: Int, with fault: Error?) { if isForwarded(id) { answer(id, with: fault) } }

  private func answer(_ id: Int, with fault: Error?) {
    guard let index = orders.firstIndex(where: { $0.id == id }) else { return }
    let order = orders.remove(at: index)
    if let fault { order.done.resume(throwing: fault) } else { order.done.resume() }
    ring()
  }

  // MARK: - Work

  private func work() {
    guard loop == nil else { return }
    loop = Task {
      await serve()
      loop = nil
      // Asked again while it was stopping.
      if isInCharge, canServe { work() }
    }
  }

  private var canServe: Bool {
    guard !isStuck, let setup = store.setup, let key = hooks.key(), key != refusedKey else { return false }
    return setup.receives || !orders.isEmpty || state != .idle || isWoken
  }

  private func serve() async {
    defer { hooks.stayAwake(false) }
    var wait = 0
    while isInCharge, canServe, let setup = store.setup, let key = hooks.key() {
      var began: ContinuousClock.Instant?
      do {
        let session = try await connect(setup.peripheral, key: key, after: orders.isEmpty ? wait : 0)
        began = .now
        try await attend(session)
        guard isInCharge else { return }
        disconnect()
        (trouble, wait) = (0, Self.awaySeconds)
      } catch {
        // The app's own connection may be what is in the way. A command only ends a request it doesn't want to wait for.
        if session == nil, orders.isEmpty, isInCharge { hooks.disconnected() }
        disconnect()
        guard isInCharge else { return }
        if let fault = error as? PocketFault, fault == .rejected || fault.kind == .unavailable {
          if fault == .rejected { refusedKey = key } else { isStuck = true }
          orders.forEach { answer($0.id, with: fault) }
          return
        }
        // Out of reach is no trouble: iOS connects again as soon as the recorder is back. A recorder that ends every
        // connection after half a minute is, for both batteries.
        if let began, .now - began >= second * Self.steadySeconds { trouble = 0 }
        if orders.isEmpty { trouble += 1 }
        wait = trouble < 4 ? 0 : 5 * 60
        try? await Task.sleep(for: second)
      }
    }
    if isInCharge { disconnect() }
  }

  private func connect(_ peripheral: UUID, key: String, after seconds: Int) async throws -> PocketSession {
    let end = ContinuousClock.now + second * seconds
    var (session, joined) = try await open(peripheral, after: seconds)
    isDue = false
    /// Nothing needs the recorder before the time is over.
    func canWait() -> Bool { orders.isEmpty && !isDue && !(state != .idle && isInReach) }
    /// iOS didn't wait.
    func isEarly() -> Bool { end - .now > second * seconds / 2 && isInCharge && canWait() && session.isOpen }
    // The app's own connection takes a moment to end, and iOS may keep the link a little longer than its last user. A request
    // made too soon would join it again.
    for pause in [1, 2, 4] where isEarly() {
      letGo()
      await rest(until: .now + second * pause)
      guard isInCharge else { throw PocketFault.disconnected }
      (session, joined) = try await open(peripheral, after: canWait() ? seconds : 0)
    }
    // Another app has the recorder. iOS pauses this one, and only a connection or a request for one brings it back, so the
    // service waits on this connection, where it also hears when a recording ends. The recorder may end it if nobody signs in.
    if isEarly(), !joined {
      joined = (try? await session.signIn(key: key)) != nil
      if joined { _ = try? await session.open() }
    }
    if isEarly() {
      hooks.stayAwake(false)
      await rest(until: end)
      hooks.stayAwake(true)
    }
    // Whoever opened the link has signed in; an answer proves it.
    if joined { _ = try await session.isRecording() } else { try await session.signIn(key: key) }
    try await follow(session)
    if !joined { _ = try await session.open() }
    isDue = true
    return session
  }

  private func open(_ peripheral: UUID, after seconds: Int) async throws -> (session: PocketSession, joined: Bool) {
    hooks.stayAwake(true)
    // It may take hours until the recorder is near. iOS wakes the app then.
    let patience = Task {
      try? await Task.sleep(for: second * Self.patience)
      if !Task.isCancelled { hooks.stayAwake(false) }
    }
    defer {
      patience.cancel()
      // Without a connection or a request for one it would never come back.
      hooks.stayAwake(true)
    }
    let link = try await link.open(peripheral, after: seconds)
    session = link.session
    link.session.onReply = { [weak self] in self?.heard($0) }
    return link
  }

  private func disconnect() {
    guard session != nil else { return }
    letGo()
    hooks.disconnected()
    if state != .idle { note(state, inReach: false) }
  }

  /// Follows commands, looks for new recordings when there may be some, and listens in between. Returns when the recorder is
  /// free for the Mac or the app wants it.
  private func attend(_ session: PocketSession) async throws {
    while isInCharge, let setup = store.setup {
      try await follow(session)
      if isDue, isInCharge {
        if isSettling { try? await Task.sleep(for: second * 2) }
        (isDue, isSettling, isWoken) = (false, false, false)
        try await look(session, setup)
        continue
      }
      guard isInCharge, setup.receives && !setup.shares || state != .idle else { return }
      // It may have ended since the last answer, and nobody would ring for that again.
      guard session.isOpen else { throw PocketFault.disconnected }
      hooks.stayAwake(false)
      await withCheckedContinuation { bell = $0 }
      hooks.stayAwake(true)
    }
  }

  private func follow(_ session: PocketSession) async throws {
    while let order = orders.first(where: { !$0.isForwarded }) {
      do {
        switch order.command {
        case .start:
          if case .started(let name) = try await session.startRecording() { note(.recording(since: PocketWire.start(of: name) ?? Date())) }
          else { note(.recording(since: nil)) }
        case .stop:
          try await session.stopRecording()
          if state != .idle { note(.idle); (isDue, isSettling) = (true, true) }
        }
        answer(order.id, with: nil)
      } catch {
        answer(order.id, with: error)
        throw error
      }
    }
  }

  private func look(_ session: PocketSession, _ setup: RecorderSetup) async throws {
    let recording = try await session.isRecording()
    note(recording ? .recording(since: nil) : .idle)
    guard !recording else { return }
    // The vendor app looks at seven days too. The app looks at all of them when it opens.
    let files = try await session.recordings(latestDays: 7)
    for file in files {
      let isDeleted = setup.deletions.contains(file.id)
      guard isDeleted ? !triedToDelete.contains(file.id) : wants(file, setup) else { continue }
      // After a recording that ended in the meantime, the list is out of date.
      guard isInCharge, orders.isEmpty, state == .idle, !isDue else { isDue = true; return }
      guard isDeleted else { try await fetch(file, session); continue }
      triedToDelete.insert(file.id)
      do { try await session.delete(file) } catch PocketFault.kept { continue }
    }
  }

  /// Under four seconds it was pressed by accident (`src/lib/pocket/clutter.ts`).
  private func wants(_ file: RecorderFile, _ setup: RecorderSetup) -> Bool {
    setup.receives && file.seconds >= 4 && !setup.skip.contains(file.id) && !store.has(file) && failed[file.id, default: 0] < 3
  }

  private func fetch(_ file: RecorderFile, _ session: PocketSession) async throws {
    let part = try store.target(for: file)
    hooks.receiving(Receiving(file: file))
    let task = Task { [hooks] in
      try await session.download(file, to: part) { hooks.receiving(Receiving(file: file, received: $0, expected: $1)) }
    }
    download = task
    defer { download = nil; hooks.receiving(nil) }
    do {
      let bytes = try await task.value
      try store.keep(part, as: file, bytes: bytes)
      hooks.arrived(Arrival(file: file, bytes: bytes))
    } catch {
      if error as? PocketFault != .cancelled { failed[file.id, default: 0] += 1 }
      throw error
    }
  }

  private func heard(_ reply: PocketReply) {
    switch reply.name {
    case "STA": note(.recording(since: PocketWire.start(of: reply.fields[0]) ?? Date()))
    case "STO":
      note(.idle)
      (isDue, isSettling) = (true, true)
      ring()
    default: break
    }
  }

  /// The link was lost.
  func lost() { ring() }

  /// Waits, unless something happens.
  private func rest(until end: ContinuousClock.Instant) async {
    let alarm = Task {
      try? await Task.sleep(until: end)
      if !Task.isCancelled { ring() }
    }
    await withCheckedContinuation { bell = $0 }
    alarm.cancel()
  }

  private func ring() {
    bell?.resume()
    bell = nil
  }
}
