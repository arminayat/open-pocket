import Foundation

/// A text saved by a shortcut has to reach the recording the shortcut got, or none.
@MainActor
enum DeskChecks {
  static let check = RecorderChecks.check

  static func fault(_ work: () throws -> Void) -> PocketFault? {
    do { try work(); return nil } catch { return error as? PocketFault }
  }

  static func run() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("openpocket-desk-checks-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let recordings = folder.appendingPathComponent("recordings")
    try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)
    let store = RecorderStore(folder: folder.appendingPathComponent("recorder"))
    var clock = Date(timeIntervalSince1970: 1_798_000_000)
    let desk = ShortcutsDesk(folder: folder.appendingPathComponent("desk"), recordings: recordings, store: store) { clock }
    func add(_ name: String) throws { try Data(name.utf8).write(to: recordings.appendingPathComponent(name)) }
    func shelf(_ list: [(String, String?)]) throws {
      try desk.shelve(list.map { ShelvedRecording(id: "2026-12-2\($0.0)/x", file: "\($0.0).mp3", transcript: $0.1) })
    }
    check(fault { _ = try desk.recording(withoutText: true) } == ShortcutsDesk.nothing, "nothing to give before the app has run")
    for name in ["1.mp3", "2.mp3", "3.mp3"] { try add(name) }

    // One run: the newest without a transcript, and its text.
    try shelf([("1", nil), ("2", nil), ("3", "v1"), ("4", nil)])
    check(try desk.recording(withoutText: false).lastPathComponent == "3.mp3", "the newest whose audio is here")
    // That run failed. The automation's next one, twelve hours later, may start a moment sooner than the last.
    clock += 12 * 3600 - 2
    check(try desk.recording(withoutText: true).lastPathComponent == "2.mp3", "the newest without a transcript")
    check(fault { try desk.take(" \n") } == ShortcutsDesk.empty, "no words")
    check(fault { try desk.take(String(repeating: "a", count: 2_000_001)) } == ShortcutsDesk.tooLong, "too many, which the app couldn't read again")
    clock += 60
    try desk.take(" Hello. ")
    let saved = desk.collected()
    check(saved.map(\.text) == [.init(id: "2026-12-22/x", text: "Hello.", transcript: nil, savedAt: clock)], "goes to the recording of this run, not of one that was given up: \(saved)")
    check(fault { try desk.take("Again.") } == ShortcutsDesk.unclear, "and only once")
    check(try desk.recording(withoutText: true).lastPathComponent == "1.mp3", "one whose text waits for the app isn't offered again")

    // A second run gets another recording before the first one is through, which can take hours.
    clock += 5 * 3600
    _ = try desk.recording(withoutText: false)
    clock += 60
    check(fault { try desk.take("Whose?") } == ShortcutsDesk.unclear && desk.collected().count == 1, "no guess when two are out")
    _ = try desk.recording(withoutText: true)
    try desk.take("One.")
    check(Set(desk.collected().map(\.text.id)) == ["2026-12-21/x", "2026-12-22/x"], "the next run works again")

    // The same recording once more, before the app collected the first text.
    _ = try desk.recording(withoutText: false)
    _ = try desk.recording(withoutText: false)
    try desk.take("First.")
    _ = try desk.recording(withoutText: false)
    try desk.take("Second.")
    let third = desk.collected().filter { $0.text.id == "2026-12-23/x" }
    check(third.map(\.text.text) == ["Second."] && third[0].text.transcript == "v1", "the last text counts, and knows what it replaces")
    desk.adopted("../desk/library.json")
    check(try desk.recording(withoutText: false).lastPathComponent == "3.mp3", "nothing else can be removed")
    for (name, _) in desk.collected() { desk.adopted(name) }
    check(desk.collected().isEmpty, "collected ones are gone")
  }
}
