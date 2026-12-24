import Foundation

/// A service with a stand-in recorder, and what it told its surroundings.
@MainActor
final class Bench {
  let pocket = FakePocket()
  let link: FakeLink
  private(set) var service: RecorderService!
  private(set) var arrived: [String] = []
  private(set) var disconnections = 0
  private(set) var isAwake = false
  /// Nil while no app runs that could take a command.
  var forwarded: [Int: RecorderCommand]?
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-handover-checks-\(UUID().uuidString)")

  init(second: Duration = .milliseconds(40)) {
    link = FakeLink(pocket)
    pocket.needsKey = true
    var hooks = RecorderService.Hooks()
    hooks.key = { "0123456789abcdef" }
    hooks.stayAwake = { [weak self] in self?.isAwake = $0 }
    hooks.arrived = { [weak self] in self?.arrived.append($0.file.id) }
    hooks.disconnected = { [weak self] in
      self?.disconnections += 1
      self?.link.appHolds = false
      self?.pocket.isSignedIn = false
    }
    hooks.forward = { [weak self] id, command in
      guard self?.forwarded != nil else { return false }
      self?.forwarded?[id] = command
      return true
    }
    service = RecorderService(store: RecorderStore(folder: folder), link: link, hooks: hooks, second: second)
  }

  func add(_ stamp: String, seconds: Int = 60) -> RecorderFile {
    let file = RecorderFile(date: "\(stamp.prefix(4))-\(stamp.dropFirst(4).prefix(2))-\(stamp.dropFirst(6).prefix(2))", stamp: stamp, seconds: seconds)
    pocket.files.append(file)
    pocket.audio[file.id] = Data(repeating: 3, count: 9000)
    return file
  }
  func setUp(receives: Bool = true, shares: Bool = false, deletions: Set<String> = []) throws {
    try service.apply(RecorderSetup(peripheral: UUID(), receives: receives, shares: shares, reminderHours: 2, skip: [], deletions: deletions))
  }
  func close() { service.letGo(); try? FileManager.default.removeItem(at: folder) }
}

/// What the reviewers of the first version found: commands and recordings lost between the app and the service, and a
/// service that never stops asking or never asks again.
@MainActor
enum HandoverChecks {
  static let check = RecorderChecks.check
  static let until = ServiceChecks.until

  static func run() async throws {
    async let commands: Void = commandsWhileOpening()
    async let quiet: Void = nothingToDo()
    async let trouble: Void = badLinks()
    async let deletions: Void = stubbornDeletion()
    async let lists: Void = outdatedList()
    async let taken: Void = takenRecorder()
    _ = try await (commands, quiet, trouble, deletions, lists, taken)
  }

  /// A control was pressed, then the app opened.
  static func commandsWhileOpening() async throws {
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp()
    bench.link.isNear = false
    let start = Task { try await bench.service.perform(.start) }
    await until("a control looks for the recorder") { bench.link.opened.count == 1 }
    bench.forwarded = [:]
    check(await bench.service.pause() == false, "opening the app ends that")
    check(bench.forwarded == [1: .start] && bench.service.isForwarded(1), "and passes the command on")
    bench.service.appAnswered(1, with: nil)
    try await start.value

    // The app is left again before it got to it.
    let stop = Task { try await bench.service.perform(.start) }
    await until("the app has the next one") { bench.forwarded?[2] == .start }
    bench.link.isNear = true
    bench.service.resume()
    check(!bench.service.isForwarded(2), "left again, it is no longer the app's")
    bench.service.appAnswered(2, with: PocketFault.busy)
    try await stop.value
    check(bench.pocket.recording != nil && bench.pocket.commands.filter { $0 == "STA" }.count == 1, "the service carries it out, once")

    // No JavaScript yet.
    bench.link.leave(bench.service)
    bench.forwarded = nil
    let lost = Task { () -> String? in do { try await bench.service.perform(.stop); return nil } catch { return error.localizedDescription } }
    await until("another one waits") { bench.link.opened.count > 2 }
    _ = await bench.service.pause()
    check(await lost.value == RecorderService.unreachable.message, "an app that can't take it leaves nobody waiting")
  }

  /// "Get new recordings" is off.
  static func nothingToDo() async throws {
    let bench = Bench()
    defer { bench.close() }
    let gone = bench.add("20261223110000"), kept = bench.add("20261223120000")
    try bench.setUp(receives: false, deletions: [gone.id])
    bench.link.appHolds = true
    bench.pocket.isSignedIn = true
    bench.service.resume()
    check(bench.link.opened.isEmpty && bench.disconnections == 1, "with downloads off, leaving the app frees the recorder")
    try await bench.service.perform(.start)
    try await Task.sleep(for: .milliseconds(150))
    check(bench.pocket.recording != nil && bench.link.isConnected, "a control still works, and it stays while that recording runs")
    try await bench.service.perform(.stop)
    await until("then lets go") { bench.disconnections == 2 && !bench.link.isConnected && !bench.isAwake }
    check(bench.arrived.isEmpty && !bench.pocket.files.contains(gone) && bench.pocket.files.contains(kept), "with nothing fetched, but deletions made")
    let opened = bench.link.opened.count
    bench.pocket.recording = "20261223130500"
    bench.service.resume(woken: true)
    await until("woken by iOS, it finds out what happened") { bench.service.state == .recording(since: nil) }
    bench.pocket.recording = nil
    bench.pocket.say("STO")
    await until("and lets go again") { bench.disconnections == 3 && bench.link.opened.count == opened + 1 }
  }

  static func badLinks() async throws {
    // The recorder ends every connection soon after the look.
    let bench = Bench(second: .milliseconds(4))
    defer { bench.close() }
    try bench.setUp()
    bench.service.resume()
    for number in 1...3 {
      await until("looks \(number)") { !bench.isAwake && bench.link.opened.count == number && bench.link.isConnected }
      check(bench.link.opened.last == 0, "and connects again at once")
      bench.link.leave(bench.service)
      bench.link.isNear = true
    }
    await until("looks once more") { !bench.isAwake && bench.link.opened.count == 4 && bench.link.isConnected }
    bench.link.leave(bench.service)
    await until("a recorder that keeps ending the connection is left alone for a while") { bench.link.opened.last == 300 }
    bench.link.arrive()
    await until("then it works") { bench.link.isConnected && !bench.isAwake }
    // Five minutes, at four milliseconds a second.
    try await Task.sleep(for: .milliseconds(1300))
    bench.link.leave(bench.service)
    bench.link.isNear = true
    await until("after a steady connection it connects at once again") { bench.link.opened.count == 6 }
    check(bench.link.opened.last == 0, "without a pause")

    // No permission for Bluetooth.
    let blocked = Bench()
    defer { blocked.close() }
    try blocked.setUp()
    blocked.link.fault = .unavailable
    blocked.service.resume()
    try await Task.sleep(for: .milliseconds(150))
    check(blocked.link.opened.count == 1 && !blocked.isAwake, "where there is no way to the recorder, it asks once")
    var answer: String?
    do { try await blocked.service.perform(.start) } catch { answer = error.localizedDescription }
    check(answer == PocketFault.unavailable.message && blocked.link.opened.count == 2, "a control hears why")
    blocked.link.fault = nil
    blocked.service.resume()
    await until("and the next time it may work") { blocked.link.isConnected }

    // The link ends in the moment after the last list.
    let sudden = Bench()
    defer { sudden.close() }
    sudden.link.step = .milliseconds(100)
    let file = sudden.add("20261223120000")
    try sudden.service.apply(RecorderSetup(peripheral: UUID(), receives: true, shares: false, reminderHours: 0, skip: [file.id], deletions: []))
    sudden.pocket.listed = { [weak sudden] _ in
      Task {
        try? await Task.sleep(for: .milliseconds(40))
        guard let sudden else { return }
        sudden.pocket.listed = nil
        sudden.link.leave(sudden.service)
        sudden.link.isNear = true
      }
    }
    sudden.service.resume()
    await until("a link that ends just after a list is noticed") { sudden.link.opened.count == 2 && sudden.link.isConnected }
  }

  /// Shared with a Mac, while another app on this iPhone has the recorder.
  static func takenRecorder() async throws {
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    bench.link.isTaken = true
    bench.service.resume()
    await until("looks, then lets go") { bench.link.opened == [0, RecorderService.awaySeconds] && !bench.link.isConnected && !bench.isAwake }
    try await Task.sleep(for: .milliseconds(200))
    check(bench.link.opened.count == 2, "and doesn't ask again and again")
    try await bench.service.perform(.start)
    check(bench.link.opened == [0, RecorderService.awaySeconds, 0] && bench.pocket.recording != nil, "a control doesn't wait for that")
    // A quarter of an hour, at a millisecond a second.
    let later = Bench(second: .milliseconds(1))
    defer { later.close() }
    try later.setUp(shares: true)
    later.link.isTaken = true
    later.service.resume()
    await until("looks again when the time is over") { later.link.opened.starts(with: [0, RecorderService.awaySeconds, 0, RecorderService.awaySeconds]) }
    check(later.pocket.commands.filter { $0 == "LIST_DIRS" }.count == 2, "once")
  }

  /// Deleting was never tried on a real recorder.
  static func stubbornDeletion() async throws {
    let bench = Bench()
    defer { bench.close() }
    let old = bench.add("20261222100000"), gone = bench.add("20261223110000")
    bench.pocket.silent = ["D"]
    try bench.setUp(deletions: [gone.id])
    bench.service.resume()
    await until("a deletion the recorder ignores doesn't keep recordings waiting") { bench.arrived == [old.id] }
    check(bench.pocket.commands.filter { $0.hasPrefix("D&") }.count == 1, "and is tried once")
    await until("listens again") { !bench.isAwake }
    bench.pocket.silent = []
    bench.service.resume()
    await until("until the app was open again") { !bench.pocket.files.contains(gone) }
  }

  /// A recording that ends while the service reads the list may be listed as it was before.
  static func outdatedList() async throws {
    let bench = Bench()
    defer { bench.close() }
    let file = bench.add("20261223130500", seconds: 5)
    bench.pocket.listed = { [weak bench] _ in
      guard let bench else { return }
      bench.pocket.listed = nil
      bench.pocket.files = [RecorderFile(date: file.date, stamp: file.stamp, seconds: 1800)]
      bench.pocket.say("STA&20261223130500")
      bench.pocket.say("STO")
    }
    try bench.setUp()
    bench.service.resume()
    await until("a recording that ended during the list arrives") { bench.arrived == [file.id] }
    let commands = bench.pocket.commands
    check(commands[..<commands.firstIndex { $0.hasPrefix("U&") }!].filter { $0 == "LIST_DIRS" }.count == 2, "after another look")
    check(bench.service.store.arrivals().first?.file.seconds == 1800, "with its whole length")
  }
}
