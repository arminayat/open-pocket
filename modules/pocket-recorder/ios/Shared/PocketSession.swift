import Foundation

/// One conversation with the recorder over an open link, for both apps. It knows the commands and their answers, not
/// Bluetooth: whoever holds the link sends what it hands out and passes on what arrives. The same steps and limits as
/// `src/lib/pocket`, which were worked out with real recorders.
///
/// iOS may pause the app between a command and its answer, so waiting counts short steps while awake, never the clock.
@MainActor
final class PocketSession {
  struct Opening: Equatable {
    var battery: Int?
    var firmware: String?
    var recording: Bool?
  }
  enum Start: Equatable { case started(String), alreadyRecording }

  /// Every message, also the ones nobody asked for: a recording started or stopped.
  var onReply: ((PocketReply) -> Void)?
  private(set) var isBusy = false
  var isOpen: Bool { fault == nil }

  private let send: (Data) -> Void
  private let listen: (Bool) async throws -> Void
  private let step: Duration
  private static let stepsPerSecond = 4.0

  private var decoder = ReplyDecoder()
  private var quiet: Task<Void, Never>?
  private var heard: [(number: Int, reply: PocketReply)] = []
  private var number = 0
  private var fault: PocketFault?
  private var bell: CheckedContinuation<Bool, Never>?
  private var onAudio: ((Data) -> Void)?

  /// `listen` turns the audio channel on or off. `step` is shorter in checks.
  init(step: Duration = .milliseconds(250), send: @escaping (Data) -> Void, listen: @escaping (Bool) async throws -> Void) {
    self.step = step
    self.send = send
    self.listen = listen
  }

  // MARK: - What arrives

  func received(control data: Data) {
    decoder.feed(data).forEach(take)
    quiet?.cancel()
    quiet = Task { [weak self, step] in
      try? await Task.sleep(for: step / 5)
      guard !Task.isCancelled, let self, let last = self.decoder.flush() else { return }
      self.take(last)
    }
  }
  func received(audio data: Data) { onAudio?(data) }
  /// The link is gone. A new link gets a new session.
  func closed() { fault = fault ?? .disconnected; ring(true) }

  // MARK: - What it can do, one thing at a time

  func signIn(key: String) async throws {
    try await exclusive {
      guard try await ask("SK&\(key)", "SK", 6) == "OK" else { throw PocketFault.rejected }
    }
  }

  /// What the vendor app asks for on every connection. It also sets the clock that recordings are named by. Older firmware
  /// may leave some of it unanswered; one that says neither its battery nor its version is gone.
  func open(now: Date = Date()) async throws -> Opening {
    try await exclusive {
      let battery = try await optional("BAT", "BAT", 5)
      let firmware = try await optional("FW", "FW", 5)
      guard battery != nil || firmware != nil else { throw PocketFault.silent }
      _ = try await optional("WF", "WF", 5)
      _ = try await optional("T&\(PocketWire.clock(now))", "T", 3)
      _ = try await optional("REC&SECEN", "REC", 3)
      let state = try await optional("STE", "STE", 3)
      return Opening(battery: battery.flatMap(PocketWire.number).flatMap { $0 <= 100 ? $0 : nil }, firmware: firmware, recording: state.map { $0 != "0" })
    }
  }

  func isRecording() async throws -> Bool { try await exclusive { try await recording() } }

  /// The recordings on the device, of all days or only the latest ones, newest first.
  func recordings(latestDays: Int? = nil) async throws -> [RecorderFile] {
    try await exclusive {
      let mark = number
      let count = try await ask("LIST_DIRS", "DIRS_SUM", 20)
      let days = values("DIRS", after: mark)
      guard PocketWire.number(count) == days.count, Set(days).count == days.count, days.allSatisfy(PocketWire.isDay) else { throw PocketFault.listing }
      var found: [RecorderFile] = []
      for day in days.sorted().suffix(latestDays ?? days.count).reversed() {
        found += try await files(on: day).sorted { $0.stamp > $1.stamp }
        try? await Task.sleep(for: step * 0.8)
      }
      return found
    }
  }

  /// The recorder doesn't say whether it deleted something, so only a complete list without the recording counts.
  func delete(_ file: RecorderFile) async throws {
    try await exclusive {
      guard try await !recording() else { throw PocketFault.recording }
      guard try await files(on: file.date).contains(where: { $0.id == file.id }) else { return }
      try await ask("D&\(file.date)&\(file.stamp)", "D", 10)
      if try await files(on: file.date).contains(where: { $0.id == file.id }) { throw PocketFault.kept }
    }
  }

  /// Starts a recording, never a second time: the recorder takes `STA` like a press of its button, so while it records, that
  /// stops it.
  func startRecording() async throws -> Start {
    try await exclusive {
      if try await recording() { return .alreadyRecording }
      let mark = number
      send(PocketWire.command("STA"))
      let answer = try await wait(["STA", "STO"], after: mark, 8)
      if answer.name == "STA" { return .started(answer.value) }
      // It was recording after all and this stopped it. Asked to record, so it starts again.
      return .started(try await ask("STA", "STA", 8))
    }
  }

  func stopRecording() async throws {
    try await exclusive {
      guard try await recording() else { return }
      try await ask("STO", "STO", 8)
    }
  }

  /// Downloads a recording into a new file and returns its size. After a failure the link has to be closed, because nothing
  /// is known to stop a transfer; until then every other operation fails.
  func download(_ file: RecorderFile, to url: URL, progress: @escaping (_ received: Int, _ expected: Int) -> Void = { _, _ in }) async throws -> Int {
    try await exclusive {
      do { return try await transfer(file, to: url, progress: progress) } catch {
        fault = fault ?? .disconnected
        try? FileManager.default.removeItem(at: url)
        throw error
      }
    }
  }

  private func transfer(_ file: RecorderFile, to url: URL, progress: @escaping (Int, Int) -> Void) async throws -> Int {
    guard FileManager.default.createFile(atPath: url.path, contents: nil), let output = try? FileHandle(forWritingTo: url) else { throw PocketFault.storage }
    defer { try? output.close() }
    var received = 0, repeats = BlockRepeatFilter(), waiting = Data(), stored = true
    func store() {
      do { try output.write(contentsOf: waiting) } catch { stored = false }
      waiting.removeAll(keepingCapacity: true)
    }
    onAudio = { data in
      received += data.count
      if repeats.accept(data) { waiting.append(data) }
      if waiting.count >= 65_536 { store() }
    }
    defer { onAudio = nil }
    try await listen(true)
    let mark = number
    let size = try await ask("U&\(file.date)&\(file.stamp)", "U", 10) { (PocketWire.number($0) ?? 0) > 0 }
    let expected = PocketWire.number(size) ?? 0
    var silence = 0.0, sinceEnd = 0.0
    while true {
      let ended = !values("OFF", after: mark).isEmpty
      guard stored else { throw PocketFault.storage }
      guard received <= expected else { throw PocketFault.transfer }
      if ended && received == expected { break }
      if let fault { throw fault }
      if Task.isCancelled { throw PocketFault.cancelled }
      guard silence < 30 * Self.stepsPerSecond else { throw PocketFault.silent }
      guard sinceEnd <= Self.stepsPerSecond else { throw PocketFault.transfer }
      let before = received
      let news = await news()
      if ended, !news { sinceEnd += 1 }
      if received > before { silence = 0; progress(received, expected) } else if !news { silence += 1 }
    }
    store()
    do { try output.synchronize() } catch { throw PocketFault.storage }
    guard stored else { throw PocketFault.storage }
    try? await listen(false)
    return repeats.kept
  }

  // MARK: - Questions and answers

  private func exclusive<T>(_ work: () async throws -> T) async throws -> T {
    if let fault { throw fault }
    guard !isBusy else { throw PocketFault.busy }
    isBusy = true
    heard = []
    defer { isBusy = false }
    return try await work()
  }

  private func recording() async throws -> Bool { try await ask("STE", "STE", 3) != "0" }

  private func files(on day: String) async throws -> [RecorderFile] {
    let mark = number
    let count = try await ask("LIST&\(day)", "LIST", 20)
    let entries = values("F", after: mark)
    let files = entries.compactMap { RecorderFile($0, date: day) }
    guard PocketWire.number(count) == entries.count, files.count == entries.count, Set(files.map(\.id)).count == files.count else { throw PocketFault.listing }
    return files
  }

  @discardableResult
  private func ask(_ command: String, _ answer: String, _ seconds: Double, accept: (String) -> Bool = { _ in true }) async throws -> String {
    if let fault { throw fault }
    let mark = number
    send(PocketWire.command(command))
    return try await wait([answer], after: mark, seconds, accept: accept).value
  }

  private func optional(_ command: String, _ answer: String, _ seconds: Double) async throws -> String? {
    do { return try await ask(command, answer, seconds) } catch PocketFault.silent { return nil }
  }

  /// Only answers that came after `mark` count, so a late one can't answer a new question.
  private func wait(_ names: [String], after mark: Int, _ seconds: Double, accept: (String) -> Bool = { _ in true }) async throws -> PocketReply {
    var left = seconds * Self.stepsPerSecond
    while true {
      if let found = heard.first(where: { $0.number > mark && names.contains($0.reply.name) && accept($0.reply.value) }) { return found.reply }
      if let fault { throw fault }
      if Task.isCancelled { throw PocketFault.cancelled }
      guard left > 0 else { throw PocketFault.silent }
      if await !news() { left -= 1 }
    }
  }

  private func values(_ name: String, after mark: Int) -> [String] {
    heard.filter { $0.number > mark && $0.reply.name == name }.map(\.reply.value)
  }

  private func take(_ reply: PocketReply) {
    number += 1
    if isBusy { heard.append((number, reply)) }
    onReply?(reply)
    ring(true)
  }

  /// Waits for the next message, one step at most. False when nothing came.
  private func news() async -> Bool {
    let alarm = Task { [step] in
      try? await Task.sleep(for: step)
      if !Task.isCancelled { ring(false) }
    }
    defer { alarm.cancel() }
    return await withCheckedContinuation { bell = $0 }
  }
  private func ring(_ news: Bool) {
    bell?.resume(returning: news)
    bell = nil
  }
}

extension PocketFault {
  static func ~= (pattern: PocketFault, error: Error) -> Bool { (error as? PocketFault) == pattern }
}
