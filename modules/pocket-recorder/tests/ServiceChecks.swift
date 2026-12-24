import Foundation

/// Stands in for CoreBluetooth. The app's own connection, when it has one, is on the same link to the recorder.
@MainActor
final class FakeLink: RecorderLink {
  let pocket: FakePocket
  /// The app holds a connection of its own.
  var appHolds = false
  /// Another app on this iPhone does.
  var isTaken = false
  /// iOS connects at once although nobody has the recorder.
  var isHasty = false
  /// How long iOS keeps the link after its last user.
  var linger = Duration.zero
  /// How long a connection takes until it can be used.
  var lookup = Duration.zero
  var isNear = true
  /// Why there is no way to the recorder at all.
  var fault: PocketFault?
  /// How long a session's steps are.
  var step = Duration.milliseconds(5)
  /// The one iOS counts in when it should wait. Without it a request waits for `arrive`.
  var second: Duration?
  var opened: [Int] = []
  var closed = 0
  var isConnected: Bool { session?.isOpen == true || isLookingUp }
  /// iOS has a request for a connection.
  var isWaiting: Bool { waiting != nil }
  private var session: PocketSession?
  private var waiting: CheckedContinuation<Void, Error>?
  private var alarm: Task<Void, Never>?
  private var lastUse: ContinuousClock.Instant?
  private var isLookingUp = false

  init(_ pocket: FakePocket) { self.pocket = pocket }

  func open(_ peripheral: UUID, after seconds: Int) async throws -> (session: PocketSession, joined: Bool) {
    opened.append(seconds)
    if let fault { throw fault }
    if let session, session.isOpen { return (session, true) }
    // While anything on the iPhone is connected, iOS connects at once, whatever the delay.
    let isLeftOver = lastUse.map { .now - $0 < linger } ?? false
    let joined = appHolds || isTaken || isLeftOver
    if !joined, !isNear || seconds > 0 && !isHasty {
      if isNear, let second {
        alarm = Task {
          try? await Task.sleep(for: second * seconds)
          if !Task.isCancelled { arrive() }
        }
      }
      try await withCheckedThrowingContinuation { waiting = $0 }
    }
    if lookup > .zero {
      let before = closed
      isLookingUp = true
      try await Task.sleep(for: lookup)
      isLookingUp = false
      guard closed == before else { throw PocketFault.disconnected }
    }
    if isTaken || isLeftOver { pocket.isSignedIn = true }
    let new = PocketSession(step: step, send: { [pocket] in pocket.receive($0) }, listen: { _ in })
    session = new
    pocket.session = new
    return (new, joined)
  }
  func close() {
    closed += 1
    alarm?.cancel()
    waiting?.resume(throwing: PocketFault.disconnected)
    waiting = nil
    if isConnected { lastUse = .now }
    session?.closed()
    (session, pocket.session) = (nil, nil)
    if !appHolds { pocket.isSignedIn = false }
  }
  /// The app ends its own connection.
  func appHangsUp() { appHolds = false; if !isConnected, !isTaken { pocket.isSignedIn = false } }
  /// The recorder comes into reach.
  func arrive() { isNear = true; waiting?.resume(); waiting = nil }
  /// A connection breaks off while iOS is making it.
  func breakOff() { alarm?.cancel(); waiting?.resume(throwing: PocketFault.disconnected); waiting = nil }
  /// It goes out of reach.
  func leave(_ service: RecorderService) { isNear = false; pocket.isSignedIn = false; session?.closed(); (session, pocket.session) = (nil, nil); service.lost() }
}

@MainActor
enum ServiceChecks {
  static var key: String? = "0123456789abcdef"
  static var states: [RecordingState] = []
  static var inReach = true
  static var arrived: [String] = []
  static var steps: [Int] = []
  static var disconnections = 0
  static var isAwake = false
  static var forwarded: [Int: RecorderCommand]? = nil

  static func until(_ name: String, _ condition: () -> Bool) async {
    for _ in 0..<600 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    RecorderChecks.check(condition(), name)
  }

  static func run() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-service-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let check = RecorderChecks.check
    let id = UUID()
    let long = RecorderFile(date: "2026-12-22", stamp: "20261222100000", seconds: 60)
    let new = RecorderFile(date: "2026-12-23", stamp: "20261223120000", seconds: 30)
    let old = RecorderFile(date: "2026-12-20", stamp: "20261220080000", seconds: 60)
    let press = RecorderFile(date: "2026-12-23", stamp: "20261223120100", seconds: 2)
    let gone = RecorderFile(date: "2026-12-23", stamp: "20261223110000", seconds: 40)
    let sound = Data((0..<60_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
    let pocket = FakePocket()
    pocket.needsKey = true
    pocket.files = [old, long, gone, new, press]
    pocket.audio = [long.id: sound, new.id: sound, old.id: sound]
    let link = FakeLink(pocket)
    let store = RecorderStore(folder: folder)
    var hooks = RecorderService.Hooks()
    hooks.key = { key }
    hooks.stayAwake = { isAwake = $0 }
    hooks.recording = { state, near in states.append(state); inReach = near }
    hooks.receiving = { if let step = $0 { steps.append(step.received) } }
    hooks.arrived = { arrived.append($0.file.id) }
    hooks.disconnected = { disconnections += 1; link.appHolds = false }
    hooks.forward = { id, command in
      guard forwarded != nil else { return false }
      forwarded?[id] = command
      return true
    }
    let service = RecorderService(store: store, link: link, hooks: hooks, second: .milliseconds(40))
    func fault(_ work: () async throws -> Void) async -> String? {
      do { try await work(); return nil } catch { return error.localizedDescription }
    }

    // Nothing set up.
    service.resume()
    try await Task.sleep(for: .milliseconds(20))
    check(link.opened.isEmpty, "without a recorder it leaves Bluetooth alone")
    check(await fault { try await service.perform(.start) } == RecorderService.unknown.message, "and says so")

    // The app goes to the background while it is connected.
    var setup = RecorderSetup(peripheral: id, receives: true, shares: false, reminderHours: 2, skip: [old.id], deletions: [gone.id])
    pocket.isSignedIn = true
    link.appHolds = true
    try service.apply(setup)
    link.closed = 0
    service.resume()
    await until("fetches what is new, newest first") { arrived == [new.id, long.id] }
    check(!pocket.commands.contains { $0.hasPrefix("SK&") }, "joins the app's link without another key")
    check(!pocket.files.contains(gone) && pocket.files.contains(old), "deletes what was deleted in the app")
    check(!pocket.commands.contains { $0.contains(press.stamp) }, "leaves an accidental press alone")
    check(store.arrivals().map(\.file) == [new, long] && store.arrivals().allSatisfy { $0.bytes == sound.count }, "keeps them for the app")
    check(try Data(contentsOf: store.audio(of: new)) == sound, "complete")
    await until("and lets iOS pause the app") { !isAwake }
    check(states == [.idle] && link.closed == 0, "nothing recorded, still connected")

    // A press of the button.
    pocket.commands = []
    pocket.recording = "20261223130500"
    pocket.say("STA&20261223130500")
    await until("hears a recording start") { states.last == .recording(since: PocketWire.start(of: "20261223130500")) }
    let fresh = RecorderFile(date: "2026-12-23", stamp: "20261223130500", seconds: 20)
    pocket.files.append(fresh)
    pocket.audio[fresh.id] = sound
    pocket.recording = nil
    pocket.say("STO")
    await until("and fetches it when it stops") { arrived.last == fresh.id && states.last == .idle }
    check(arrived.count == 3 && !pocket.commands.contains { $0.contains(new.stamp) && $0.hasPrefix("U&") }, "only the new one")

    // The app opens: it can join the link, and the service ends its own connection.
    check(await service.pause(), "leaves the link open for the app")
    link.appHolds = true
    service.letGo()
    check(pocket.isSignedIn && disconnections == 0, "and the recorder stays connected")
    store.adopted(new.id)
    check(!store.has(new) && store.setup?.skip.contains(new.id) == true && store.arrivals().count == 2, "a recording the app took over is done")
    forwarded = [:]
    let asked = Task { try await service.perform(.start) }
    await until("while the app is open it carries out commands") { forwarded == [1: .start] }
    check(service.isForwarded(1), "the app may")
    service.appAnswered(1, with: nil)
    try await asked.value
    let ignored = Task { await fault { try await service.perform(.stop) } }
    check(await ignored.value == RecorderService.unreachable.message, "an app that doesn't answer has ten seconds")
    check(forwarded?[2] == .stop && !service.isForwarded(2), "and is too late afterwards")
    forwarded = nil

    // Out of reach, back again.
    service.resume()
    await until("connected again") { !isAwake && link.opened.count == 2 }
    link.appHolds = false
    link.leave(service)
    await until("waits for the recorder") { link.opened.count == 3 }
    check(await fault { try await service.perform(.start) } == RecorderService.unreachable.message, "a control doesn't wait forever")
    pocket.commands = []
    link.arrive()
    await until("signs in on a new link") { pocket.commands.first == "SK&0123456789abcdef" && pocket.commands.contains("LIST_DIRS") }

    // Commands.
    states = []
    try await service.perform(.start)
    check(pocket.recording != nil && states.count == 1, "starts a recording")
    try await service.perform(.start)
    check(pocket.recording != nil && states.count == 1, "a second start leaves it running")
    try await service.perform(.stop)
    check(pocket.recording == nil && states.last == .idle, "stops it")

    // Out of reach while it records.
    try await service.perform(.start)
    link.leave(service)
    await until("says that nobody knows how it went on") { !inReach && states.last != .idle }
    pocket.recording = nil
    link.arrive()
    await until("and finds out when it is back") { inReach && states.last == .idle }

    // A command during a long download.
    let huge = RecorderFile(date: "2026-12-23", stamp: "20261223140000", seconds: 3000)
    pocket.files.append(huge)
    pocket.audio[huge.id] = sound
    pocket.hangs = true
    pocket.cutAt = 40
    service.resume()
    await until("downloads") { pocket.commands.last == "U&\(huge.date)&\(huge.stamp)" }
    let start = Task { try await service.perform(.start) }
    try await start.value
    check(pocket.recording != nil, "a start doesn't wait for a download")
    pocket.hangs = false
    pocket.cutAt = nil
    try await service.perform(.stop)
    await until("which is fetched afterwards") { arrived.last == huge.id }

    // Shared with a Mac.
    setup.shares = true
    setup.skip = Set(pocket.files.map(\.id))
    disconnections = 0
    try service.apply(setup)
    await until("lets go of a shared recorder and looks again later") { disconnections == 1 && link.opened.last == RecorderService.awaySeconds }
    let opened = link.opened.count
    let quick = Task { try await service.perform(.start) }
    try await quick.value
    check(link.opened.count == opened + 1 && link.opened.last == 0 && pocket.recording != nil, "a control doesn't wait for that")
    try await Task.sleep(for: .milliseconds(200))
    check(disconnections == 1, "stays while it records")
    try await service.perform(.stop)
    await until("and lets go afterwards") { disconnections == 2 && link.opened.last == RecorderService.awaySeconds }
    check(await service.pause() == false, "nothing to join")

    // Problems.
    setup.shares = false
    try service.apply(setup)
    key = "fedcba9876543210"
    let before = link.opened.count
    service.resume()
    await until("a wrong key") { link.opened.count == before + 1 && !isAwake }
    try await Task.sleep(for: .milliseconds(150))
    check(link.opened.count == before + 1, "is tried once")
    key = "0123456789abcdef"
    pocket.silent = ["SK"]
    try service.apply(setup)
    service.resume()
    await until("a silent recorder is asked again, then left alone for a while") { link.opened.last == 300 }
    pocket.silent = []
    try await service.perform(.stop)
    check(pocket.isSignedIn, "a control doesn't wait for that")
    try service.apply(nil)
    await until("forgetting the recorder ends the connection") { !pocket.isSignedIn }
    check(store.arrivals().isEmpty && store.setup == nil, "and leaves nothing behind")
    check(RecorderStore(folder: folder).setup == nil, "also after a restart")
  }
}
