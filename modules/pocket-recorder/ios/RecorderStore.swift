import Foundation

/// What the app wants done while it isn't open. The app writes it whenever something changes.
struct RecorderSetup: Codable, Equatable {
  var peripheral: UUID
  /// Stays connected and fetches new recordings. Without it the iPhone leaves the recorder alone, except for controls and
  /// Shortcuts, and while a recording runs that it knows of.
  var receives: Bool
  /// A Mac uses the same Pocket, so this iPhone lets go of it after every look.
  var shares: Bool
  /// Asks "Still recording?" after this many hours; 0 never does.
  var reminderHours: Int
  /// Recordings that are here already or aren't wanted.
  var skip: Set<String>
  /// Deleted in the app, so they go on the recorder too.
  var deletions: Set<String>
}

/// A recording that arrived while the app wasn't open. The app takes it over the next time it runs.
struct Arrival: Codable, Equatable {
  let file: RecorderFile
  let bytes: Int
}

/// The module's own files in Application Support: they stay readable while the iPhone is locked, unlike the app's key.
@MainActor
final class RecorderStore {
  private(set) var setup: RecorderSetup?
  private let folder: URL
  private let inbox: URL
  private let files = FileManager.default

  init(folder: URL) {
    self.folder = folder
    inbox = folder.appendingPathComponent("inbox", isDirectory: true)
    setup = (try? Data(contentsOf: folder.appendingPathComponent("setup.json"))).flatMap { try? JSONDecoder().decode(RecorderSetup.self, from: $0) }
  }

  func save(_ setup: RecorderSetup?) throws {
    guard setup != self.setup else { return }
    let url = folder.appendingPathComponent("setup.json")
    if let setup {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try JSONEncoder().encode(setup).write(to: url, options: .atomic)
    } else if files.fileExists(atPath: url.path) {
      try files.removeItem(at: url)
    }
    self.setup = setup
  }

  // MARK: - Recordings that arrived

  private func name(_ file: RecorderFile) -> String { "\(file.date)_\(file.stamp)" }
  func audio(of file: RecorderFile) -> URL { inbox.appendingPathComponent(name(file) + ".mp3") }
  private func note(of file: RecorderFile) -> URL { inbox.appendingPathComponent(name(file) + ".json") }

  /// Where a download goes until it is complete.
  func target(for file: RecorderFile) throws -> URL {
    try files.createDirectory(at: inbox, withIntermediateDirectories: true)
    let url = inbox.appendingPathComponent(name(file) + ".part")
    try? files.removeItem(at: url)
    return url
  }

  /// The audio is put in place before the note about it, so a note always has its audio.
  func keep(_ part: URL, as file: RecorderFile, bytes: Int) throws {
    try? files.removeItem(at: audio(of: file))
    try files.moveItem(at: part, to: audio(of: file))
    try JSONEncoder().encode(Arrival(file: file, bytes: bytes)).write(to: note(of: file), options: .atomic)
  }

  func arrivals() -> [Arrival] {
    let notes = ((try? files.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    return notes.compactMap { try? JSONDecoder().decode(Arrival.self, from: Data(contentsOf: $0)) }
      .filter { (try? files.attributesOfItem(atPath: audio(of: $0.file).path)[.size] as? Int) == $0.bytes }
      .sorted { $0.file.stamp > $1.file.stamp }
  }
  func has(_ file: RecorderFile) -> Bool { files.fileExists(atPath: note(of: file).path) }

  /// The app has its own copy now.
  func adopted(_ id: String) {
    guard let file = RecorderFile(id: id) else { return }
    try? files.removeItem(at: note(of: file))
    try? files.removeItem(at: audio(of: file))
    guard var setup else { return }
    setup.skip.insert(id)
    try? save(setup)
  }

  /// Without a recorder nothing of it stays.
  func clear() {
    try? save(nil)
    try? files.removeItem(at: inbox)
  }
}
