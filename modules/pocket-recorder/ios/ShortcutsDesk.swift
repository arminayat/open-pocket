import Foundation

/// A recording the app has, as "Get Recording" sees it.
struct ShelvedRecording: Codable, Equatable {
  let id: String
  /// Its name in the app's `recordings` folder.
  let file: String
  /// Which transcript it has; nil without one.
  let transcript: String?
}

/// Hands recordings to the Shortcuts app and takes transcripts back, also while the app isn't running: the app leaves a list
/// of its recordings here and collects the texts the next time it runs.
@MainActor
final class ShortcutsDesk {
  struct Text: Codable, Equatable {
    let id: String
    let text: String
    /// The transcript this one may replace: what the recording had when the shortcut got it.
    let transcript: String?
    let savedAt: Date
  }
  /// A recording a shortcut got and hasn't saved a text for.
  private struct Given: Codable {
    let id: String
    let transcript: String?
    let at: Date
  }
  static let nothing = PocketFault(kind: .unavailable, message: "Every recording has a transcript already.")
  static let unclear = PocketFault(kind: .unavailable, message: "Open Pocket can’t tell which recording this text belongs to. Put “Get Recording” first in the shortcut, and let it finish before you run it again.")
  static let empty = PocketFault(kind: .unavailable, message: "The transcript is empty.")
  static let tooLong = PocketFault(kind: .unavailable, message: "That text is too long for a transcript.")
  /// A shortcut that got a recording longer ago than this isn't running any more. Transcribing hours of speech takes a while,
  /// but an automation that failed must not get in the way of its next run, in the evening or the morning after.
  static let patience: TimeInterval = 10 * 3600
  private static let longest = 2_000_000

  private let folder: URL
  private let recordings: URL
  private let store: RecorderStore
  private let now: () -> Date
  private let files = FileManager.default
  private var texts: URL { folder.appendingPathComponent("transcripts", isDirectory: true) }
  private var givenFile: URL { folder.appendingPathComponent("given.json") }

  init(folder: URL, recordings: URL, store: RecorderStore, now: @escaping () -> Date = Date.init) {
    self.folder = folder
    self.recordings = recordings
    self.store = store
    self.now = now
  }

  func shelve(_ list: [ShelvedRecording]) throws {
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(list).write(to: folder.appendingPathComponent("library.json"), options: .atomic)
  }

  /// The newest recording, by default the newest one without a transcript. `take` is told which one it was.
  func recording(withoutText: Bool) throws -> URL {
    let waiting = Set(collected().map(\.text.id))
    let shelf = (read([ShelvedRecording].self, from: folder.appendingPathComponent("library.json")) ?? [])
      .map { (id: $0.id, transcript: $0.transcript, url: recordings.appendingPathComponent($0.file)) }
      + store.arrivals().map { (id: $0.file.id, transcript: nil, url: store.audio(of: $0.file)) }
    let found = shelf.filter { !withoutText || ($0.transcript == nil && !waiting.contains($0.id)) }
      .filter { files.fileExists(atPath: $0.url.path) }.max { $0.id < $1.id }
    guard let found else { throw Self.nothing }
    let others = given().filter { $0.id != found.id && now().timeIntervalSince($0.at) < Self.patience }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(others + [Given(id: found.id, transcript: found.transcript, at: now())]).write(to: givenFile, options: .atomic)
    return found.url
  }

  /// Belongs to the recording that was given. With several of them out it could be anyone's, and words on the wrong
  /// recording are worse than running the shortcut again.
  func take(_ text: String) throws {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw Self.empty }
    guard text.utf16.count <= Self.longest else { throw Self.tooLong }
    let given = given()
    guard given.count == 1, let one = given.first else {
      try? files.removeItem(at: givenFile)
      throw Self.unclear
    }
    let earlier = collected().filter { $0.text.id == one.id }
    try files.createDirectory(at: texts, withIntermediateDirectories: true)
    try JSONEncoder().encode(Text(id: one.id, text: text, transcript: one.transcript, savedAt: now()))
      .write(to: texts.appendingPathComponent("\(UUID().uuidString).json"), options: .atomic)
    try? files.removeItem(at: givenFile)
    for text in earlier { adopted(text.name) }
  }

  func collected() -> [(name: String, text: Text)] {
    ((try? files.contentsOfDirectory(at: texts, includingPropertiesForKeys: nil)) ?? []).compactMap { url in
      read(Text.self, from: url).map { (url.lastPathComponent, $0) }
    }
  }
  func adopted(_ name: String) {
    guard name == (name as NSString).lastPathComponent, name.hasSuffix(".json") else { return }
    try? files.removeItem(at: texts.appendingPathComponent(name))
  }

  private func given() -> [Given] { read([Given].self, from: givenFile) ?? [] }
  private func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
    (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }
}
