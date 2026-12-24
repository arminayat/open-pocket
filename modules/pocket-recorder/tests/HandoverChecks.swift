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
  /// How long the app needs to end its own connection.
  var goodbye = Duration.zero
  /// iOS pauses an app that isn't awake, its timers too. Only a connection or a request for one brings it back.
  private(set) var wasStranded = false
  /// Nil while no app runs that could take a command.
  var forwarded: [Int: RecorderCommand]?
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-handover-checks-\(UUID().uuidString)")

  init(second: Duration = .milliseconds(40)) {
    link = FakeLink(pocket)
    link.second = second
    pocket.needsKey = true
    var hooks = RecorderService.Hooks()
    hooks.key = { "0123456789abcdef" }
    hooks.stayAwake = { [weak self] in self?.isAwake = $0 }
    hooks.arrived = { [weak self] in self?.arrived.append($0.file.id) }
    hooks.disconnected = { [weak self] in
      guard let self else { return }
      disconnections += 1
      if goodbye == .zero { return link.appHangsUp() }
      Task { [link, goodbye] in
        try? await Task.sleep(for: goodbye)
        link.appHangsUp()
      }
    }
    hooks.forward = { [weak self] id, command in
      guard self?.forwarded != nil else { return false }
      self?.forwarded?[id] = command
      return true
    }
    service = RecorderService(store: RecorderStore(folder: folder), link: link, hooks: hooks, second: second)
    Task { [weak self] in
      var moments = 0
      while let self {
        let isLost = service.isInCharge && !isAwake && !link.isConnected && !link.isWaiting
        moments = isLost ? moments + 1 : 0
        if moments == 3 { wasStranded = true }
        try? await Task.sleep(for: .milliseconds(2))
      }
    }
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
    async let goodbye: Void = slowGoodbye()
    async let taken: Void = takenRecorder()
    async let occupied: Void = occupiedRecorder()
    async let hasty: Void = hastyPhone()
    async let left: Void = leftOverLink()
    async let press: Void = pressWhileLeaving()
    _ = try await (commands, quiet, trouble, deletions, lists, goodbye, taken, occupied, hasty, left, press)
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
    bench.link.isNear = true
    await until("a recorder that keeps ending the connection is left alone for a while") { bench.link.opened.last == 300 && bench.link.isWaiting }
    // Five minutes, at four milliseconds a second.
    await until("then it works") { bench.link.isConnected && !bench.isAwake }
    check(bench.link.opened.count == 5, "at the first attempt")
    try await Task.sleep(for: .milliseconds(1300))
    bench.link.leave(bench.service)
    bench.link.isNear = true
    await until("after a steady connection it connects at once again") { bench.link.opened.count == 6 }
    check(bench.link.opened.last == 0, "without a pause")
    check(!bench.wasStranded, "and iOS could always bring the app back")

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

  /// Shared with a Mac. The app was connected when it was left, and its own connection ends a moment after the service's.
  static func slowGoodbye() async throws {
    let away = RecorderService.awaySeconds
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    bench.link.appHolds = true
    bench.pocket.isSignedIn = true
    bench.goodbye = .milliseconds(100)
    bench.service.resume()
    await until("looks, and asks again until iOS waits") { bench.link.opened.last == away && bench.link.isWaiting && !bench.isAwake }
    check((3...5).contains(bench.link.opened.count) && bench.link.opened.first == 0 && bench.disconnections == 1, "within a few seconds")
    bench.goodbye = .zero
    bench.link.breakOff()
    await until("after a connection that breaks off it looks at once") { bench.link.opened.suffix(3) == [away, 0, away] && bench.link.isWaiting && !bench.isAwake }
    check(!bench.wasStranded, "and iOS could always bring the app back")
    // A quarter of an hour, at two milliseconds a second.
    let later = Bench(second: .milliseconds(2))
    defer { later.close() }
    try later.setUp(shares: true)
    later.link.appHolds = true
    later.pocket.isSignedIn = true
    later.goodbye = .milliseconds(3)
    later.service.resume()
    await until("iOS waits") { later.link.isWaiting && !later.isAwake }
    let file = later.add("20261223120000"), asked = later.link.opened.count
    await until("the next look fetches what is new") { later.arrived == [file.id] && later.link.isWaiting && !later.isAwake }
    check(later.link.opened.count == asked + 1 && !later.wasStranded, "and asks for the one after")
  }

  /// Shared with a Mac, while another app on this iPhone has the recorder: iOS connects at once, whatever the delay.
  static func takenRecorder() async throws {
    let away = RecorderService.awaySeconds
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    bench.link.isTaken = true
    bench.service.resume()
    await until("looks, asks four times, then waits on the connection it gets") { bench.link.opened == [0, away, away, away, away] && bench.link.isConnected && !bench.isAwake }
    let asked = bench.pocket.commands.count
    try await Task.sleep(for: .milliseconds(300))
    check(bench.link.opened.count == 5 && bench.pocket.commands.count == asked, "without asking again and again")
    let file = bench.add("20261223120000")
    bench.pocket.say("STO")
    await until("on it a recording that ended arrives") { bench.arrived == [file.id] && bench.link.opened.count == 9 && bench.link.isConnected && !bench.isAwake }
    try await bench.service.perform(.start)
    check(bench.link.opened.count == 9 && bench.pocket.recording != nil, "and a control works")
    try await bench.service.perform(.stop)
    await until("afterwards it asks and waits again") { bench.link.opened.count == 13 && bench.link.isConnected && !bench.isAwake }
    check(await bench.service.pause() && bench.link.isConnected, "the app can join")
    check(!bench.wasStranded, "and iOS could always bring the app back")
    // Something happens while it still asks iOS to wait.
    bench.service.resume()
    await until("asks again, and pauses in between") { bench.link.opened.count == 17 && !bench.link.isConnected }
    try await bench.service.perform(.start)
    check(bench.link.opened.count == 18 && bench.link.opened.last == 0 && bench.pocket.recording != nil, "a control doesn't wait for that")
    let sooner = bench.add("20261223130000")
    try await bench.service.perform(.stop)
    await until("its recording arrives, and it asks once more") { bench.arrived.last == sooner.id && bench.link.opened.count == 21 && !bench.link.isConnected }
    check(await bench.service.pause() == false && bench.link.opened.count == 21, "the app doesn't wait for that either, and connects itself")
    try await Task.sleep(for: .milliseconds(300))
    check(bench.link.opened.count == 21 && !bench.link.isConnected && !bench.isAwake, "without the service in its way")
    // It takes two seconds until a connection can be used, so all of this takes longer than iOS is patient with one request.
    let slow = Bench()
    defer { slow.close() }
    try slow.setUp(shares: true)
    (slow.link.isTaken, slow.link.lookup) = (true, .milliseconds(80))
    slow.service.resume()
    await until("a slow connection changes nothing") { slow.link.opened.count == 5 && slow.link.isConnected && !slow.isAwake }
    check(!slow.wasStranded, "and iOS could always bring the app back")
    _ = await slow.service.pause()
    slow.service.resume()
    await until("is about to wait on its connection") { slow.link.opened.count == 10 && slow.link.isConnected }
    check(await slow.service.pause() && slow.link.isConnected, "an app opened at that moment can join")
    // A quarter of an hour, at a millisecond a second.
    let later = Bench(second: .milliseconds(1))
    defer { later.close() }
    try later.setUp(shares: true)
    later.link.isTaken = true
    later.service.resume()
    await until("looks again when the time is over") { later.link.opened == [0] + Array(repeating: away, count: 8) }
    check(later.pocket.commands.filter { $0 == "LIST_DIRS" }.count == 2, "once")
  }

  /// Another app on this iPhone has the recorder and keeps it so busy that it doesn't answer.
  static func occupiedRecorder() async throws {
    // Also when it was recording the last time anyone knew.
    for state in [RecordingState.idle, .recording(since: nil)] {
      let bench = Bench(second: .milliseconds(4))
      defer { bench.close() }
      try bench.setUp()
      bench.link.isTaken = true
      bench.pocket.silent = ["STE"]
      bench.service.note(state)
      bench.service.resume()
      await until("is asked four times, then left alone on an open connection") { bench.link.opened == [0, 0, 0, 0, 300, 300, 300, 300] && bench.link.isConnected && !bench.isAwake }
      bench.pocket.silent = []
      // Five minutes, at four milliseconds a second.
      await until("and asked again later") { bench.pocket.commands.contains("LIST_DIRS") && !bench.isAwake }
      check(bench.link.opened.count == 8 && bench.link.isConnected && !bench.wasStranded, "on the same one")
      check(bench.service.state == .idle, "then it's clear that nothing records")
    }

    // The service can't get to the recorder over the app's connection.
    let broken = Bench()
    defer { broken.close() }
    try broken.setUp()
    broken.link.appHolds = true
    broken.link.fault = .disconnected
    broken.service.resume()
    await until("a connection nobody can use ends") { !broken.link.appHolds }
    broken.link.fault = nil
    await until("and a new one works") { broken.link.isConnected && !broken.isAwake }
  }

  /// Shared with a Mac, on an iPhone that connects at once although nobody has the recorder.
  static func hastyPhone() async throws {
    let away = RecorderService.awaySeconds
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    bench.link.isHasty = true
    bench.service.resume()
    await until("asks four times, then stays connected") { bench.link.opened == [0, away, away, away, away] && bench.link.isConnected && !bench.isAwake }
    check(bench.pocket.isSignedIn && bench.pocket.commands.suffix(6).contains("FW"), "and signed in, as on every new connection")
    let file = bench.add("20261223120000")
    bench.pocket.say("STO")
    await until("a recording that ended arrives") { bench.arrived == [file.id] }
    check(bench.pocket.commands.filter { $0.hasPrefix("SK&") }.count == 2 && !bench.wasStranded, "without signing in twice on one connection")
    // The recorder ends the connection while the service signs in on it.
    let sudden = Bench()
    defer { sudden.close() }
    try sudden.setUp(shares: true)
    (sudden.link.isHasty, sudden.link.step) = (true, .milliseconds(100))
    sudden.service.resume()
    await until("looks") { sudden.link.opened.count == 2 }
    sudden.pocket.silent = ["SK"]
    await until("signs in") { sudden.pocket.commands.filter { $0.hasPrefix("SK&") }.count == 2 }
    sudden.pocket.silent = []
    sudden.link.leave(sudden.service)
    sudden.link.isNear = true
    await until("a connection lost then is made again") { sudden.pocket.commands.filter { $0 == "LIST_DIRS" }.count == 2 }
    check(!sudden.wasStranded, "and iOS could always bring the app back")
  }

  /// Shared with a Mac. iOS keeps the link a little longer than its last user, and a request made in that time joins it.
  static func leftOverLink() async throws {
    let away = RecorderService.awaySeconds
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    // A second and a half.
    bench.link.linger = .milliseconds(60)
    bench.service.resume()
    await until("asks again until that link is gone, then iOS waits") { bench.link.opened == [0, away, away, away] && bench.link.isWaiting && !bench.isAwake }
    check(!bench.link.isConnected && !bench.wasStranded, "so the Mac can have the recorder")
  }

  /// Shared with a Mac. A recording starts just after the app was left; its own connection, which is ending, still hears that.
  static func pressWhileLeaving() async throws {
    let away = RecorderService.awaySeconds
    let bench = Bench()
    defer { bench.close() }
    try bench.setUp(shares: true)
    bench.link.appHolds = true
    bench.pocket.isSignedIn = true
    bench.goodbye = .milliseconds(100)
    bench.service.resume()
    await until("hangs up") { bench.link.opened == [0, away, away] && !bench.link.isConnected }
    bench.pocket.recording = "20261223130500"
    bench.service.note(.recording(since: nil))
    await until("stays until it ends") { bench.link.opened == [0, away, away, 0] && bench.link.isConnected && !bench.isAwake }
    let file = bench.add("20261223130500")
    bench.pocket.recording = nil
    bench.pocket.say("STO")
    await until("fetches it, and iOS waits") { bench.arrived == [file.id] && bench.link.isWaiting && !bench.isAwake }
    check(bench.service.state == .idle && !bench.wasStranded, "with nothing left on the screen")
    // The app, which still runs, has something else for the service.
    let asked = bench.link.opened.count
    bench.link.isTaken = true
    bench.link.breakOff()
    await until("looks, and hangs up again") { bench.link.opened.count == asked + 3 && !bench.link.isConnected }
    var setup = bench.service.store.setup!
    setup.deletions = [file.id]
    try bench.service.apply(setup)
    await until("a deletion doesn't wait") { !bench.pocket.files.contains(file) }
    check(bench.link.opened[asked...].prefix(4) == [0, away, away, 0] && !bench.wasStranded, "for the next look")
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
