import Foundation

@main
struct RecorderChecks {
  static var cases = 0
  static func check(_ condition: Bool, _ name: String) {
    guard condition else { fatalError("Failed: \(name)") }
    cases += 1
    if CommandLine.arguments.contains("-v") { FileHandle.standardError.write(Data("  \(name)\n".utf8)) }
  }

  @MainActor
  static func connected(_ pocket: FakePocket) -> PocketSession {
    let session = PocketSession(step: .milliseconds(5), send: { pocket.receive($0) }, listen: { _ in })
    pocket.session = session
    return session
  }

  @MainActor
  static func fault(_ work: () async throws -> Void) async -> PocketFault.Kind? {
    do { try await work(); return nil } catch { return (error as? PocketFault)?.kind }
  }

  static func main() async throws {
    messages()
    try await conversations()
    try await transfers()
    try await ServiceChecks.run()
    try await HandoverChecks.run()
    try DeskChecks.run()
    print("\(cases) recorder checks passed.")
  }

  static func messages() {
    var decoder = ReplyDecoder()
    check(decoder.feed(Data("MCU&BAT&".utf8)).isEmpty && decoder.flush() == nil, "a message without its value waits")
    check(decoder.feed(Data("87MCU&FW&1.8".utf8)) == [PocketReply("MCU&BAT&87")!], "joined messages come apart")
    check(decoder.flush() == PocketReply("MCU&FW&1.8"), "the last one counts after a moment of quiet")
    check(decoder.feed(Data("MCU&F&2026-12-23&2026".utf8)).isEmpty && decoder.flush() == nil, "missing fields wait")
    check(decoder.feed(Data("1223130500&12\0".utf8)).isEmpty && decoder.flush()?.fields.last == "12", "and are completed, without padding")
    check(decoder.feed(Data("noise MCU&STO".utf8)).isEmpty && decoder.flush() == PocketReply("MCU&STO"), "noise in front is dropped")
    check(PocketReply("MCU&sta&1") == nil && PocketReply("APP&STA") == nil, "only the recorder's messages")
    check(RecorderFile("2026-12-23&20261223130500&12", date: "2026-12-23")?.id == "2026-12-23/20261223130500", "an entry")
    check(RecorderFile("2026-12-23&../../x&12", date: "2026-12-23") == nil && RecorderFile("2026-12-23&..&12", date: "2026-12-23") == nil, "a name can't leave its folder")
    check(RecorderFile("2026-12-22&1&12", date: "2026-12-23") == nil && RecorderFile("2026-12-23&1&x", date: "2026-12-23") == nil, "wrong day, no length")
    check(PocketWire.clock(Date(timeIntervalSince1970: 1_798_031_100)) == "20261223130500", "the clock is UTC: \(PocketWire.clock(Date(timeIntervalSince1970: 1_798_031_100)))")
    check(PocketWire.isKey("0123456789abcdef") && !PocketWire.isKey("0123456789abcde&") && !PocketWire.isKey("short"), "keys")
    var repeats = BlockRepeatFilter()
    let packet = Data(repeating: 7, count: 2048)
    check(repeats.accept(packet) && repeats.accept(packet) && !repeats.accept(packet) && repeats.accept(packet), "only a copy that follows a full block goes")
    check(repeats.kept == 6144, "and isn't counted")
  }

  @MainActor
  static func conversations() async throws {
    let pocket = FakePocket()
    let old = RecorderFile(date: "2026-12-20", stamp: "20261220080000", seconds: 60)
    let first = RecorderFile(date: "2026-12-23", stamp: "20261223080000", seconds: 600)
    let second = RecorderFile(date: "2026-12-23", stamp: "20261223120000", seconds: 30)
    pocket.files = [old, first, second]
    var session = connected(pocket)
    var events: [String] = []
    session.onReply = { events.append($0.name) }

    try await session.signIn(key: "0123456789abcdef")
    pocket.silent = ["WF"]
    let opening = try await session.open(now: Date(timeIntervalSince1970: 0))
    check(opening == .init(battery: 87, firmware: "1.8.9", recording: false), "opens although one question stays unanswered")
    check(pocket.commands == ["SK&0123456789abcdef", "BAT", "FW", "WF", "T&19700101000000", "REC&SECEN", "STE"], "asks what the vendor app asks: \(pocket.commands)")

    check(try await session.recordings() == [second, first, old], "lists everything, newest first")
    pocket.commands = []
    check(try await session.recordings(latestDays: 1) == [second, first] && pocket.commands == ["LIST_DIRS", "LIST&2026-12-23"], "or only the latest days")
    pocket.ragged = true
    check(try await session.recordings() == [second, first, old], "also from split messages")
    pocket.ragged = false
    pocket.wrongCount = true
    check(await fault { _ = try await session.recordings() } == .listing, "an incomplete list is no list")
    pocket.wrongCount = false

    try await session.delete(old)
    check(pocket.files == [first, second], "deletes")
    pocket.commands = []
    try await session.delete(old)
    check(!pocket.commands.contains { $0.hasPrefix("D&") }, "a missing one is already deleted")
    pocket.keeps = true
    check(await fault { try await session.delete(first) } == .kept, "notices when the recorder kept it")
    pocket.keeps = false

    let one = Task { [session] in try await session.delete(second) }
    await Task.yield()
    check(await fault { _ = try await session.isRecording() } == .busy, "one thing at a time")
    try await one.value

    events = []
    check(try await session.startRecording() == .started("20261223130500") && events.last == "STA", "starts and hears about it")
    pocket.commands = []
    check(try await session.startRecording() == .alreadyRecording && pocket.commands == ["STE"], "never starts twice")
    check(await fault { try await session.delete(first) } == .recording, "doesn't delete while recording")
    pocket.lies = true
    check(try await session.startRecording() == .started("20261223130500") && pocket.recording != nil, "a start that stopped a recording is repeated")
    pocket.lies = false
    try await session.stopRecording()
    check(pocket.recording == nil, "stops")
    pocket.commands = []
    try await session.stopRecording()
    check(pocket.commands == ["STE"], "nothing to stop")

    events = []
    pocket.say("STA&20261223140000")
    try await Task.sleep(for: .milliseconds(80))
    check(events == ["STA"], "hears a press of the button")

    session = connected(pocket)
    check(await fault { try await session.signIn(key: "fedcba9876543210") } == .rejected, "a wrong key")
    pocket.silent = ["SK"]
    session = connected(pocket)
    check(await fault { try await session.signIn(key: "0123456789abcdef") } == .silent, "no answer to the key")
    pocket.silent = ["BAT", "FW", "WF"]
    check(await fault { _ = try await session.open() } == .silent, "gone right after the key")
    pocket.silent = ["LIST_DIRS"]
    let listing = Task { try await session.recordings() }
    try await Task.sleep(for: .milliseconds(20))
    session.closed()
    check(await fault { _ = try await listing.value } == .disconnected, "a lost link ends what is running")
    check(await fault { _ = try await session.isRecording() } == .disconnected, "and stays closed")
    session = connected(pocket)
    let cancelled = Task { try await session.recordings() }
    try await Task.sleep(for: .milliseconds(20))
    cancelled.cancel()
    check(await fault { _ = try await cancelled.value } == .cancelled, "can be cancelled")
  }

  @MainActor
  static func transfers() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-recorder-checks-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = RecorderFile(date: "2026-12-23", stamp: "20261223080000", seconds: 60)
    let sound = Data((0..<240_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ ($0 >> 8)) })
    let url = folder.appendingPathComponent("one.part")

    let pocket = FakePocket()
    pocket.audio = [file.id: sound]
    var session = connected(pocket)
    var last = (0, 0)
    check(try await session.download(file, to: url) { last = ($0, $1) } == sound.count, "downloads")
    check(try Data(contentsOf: url) == sound, "every byte")
    check(last.0 <= last.1 && last.1 == sound.count, "reports progress")
    pocket.doubles = true
    check(try await session.download(file, to: url) == sound.count, "drops the copies of firmware 1.8.9")
    check(try Data(contentsOf: url) == sound, "and keeps the rest")
    pocket.doubles = false

    pocket.cutAt = 100
    check(await fault { _ = try await session.download(file, to: url) } == .transfer, "an early end is no recording")
    check(!FileManager.default.fileExists(atPath: url.path), "and leaves no file")
    check(await fault { _ = try await session.isRecording() } == .disconnected, "the link isn't used again")
    session = connected(pocket)
    pocket.hangs = true
    check(await fault { _ = try await session.download(file, to: url) } == .silent, "gives up when the audio stops")
    session = connected(pocket)
    let running = Task { try await session.download(file, to: url) }
    try await Task.sleep(for: .milliseconds(150))
    running.cancel()
    check(await fault { _ = try await running.value } == .cancelled && !FileManager.default.fileExists(atPath: url.path), "can be cancelled")
    session = connected(pocket)
    check(await fault { _ = try await session.download(file, to: folder.appendingPathComponent("missing/one.part")) } == .storage, "no place to save")
    session = connected(pocket)
    pocket.audio = [:]
    check(await fault { _ = try await session.download(file, to: url) } == .silent, "no size, no download")
  }
}
