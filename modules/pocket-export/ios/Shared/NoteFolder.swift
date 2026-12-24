import Foundation

/// Writes notes into a folder the person chose. The files themselves say which recording they are about and whether
/// somebody changed them, so notes the person edited, moved or deleted are always left as they are.
struct NoteFolder {
  enum Outcome: String {
    case written, unchanged
    /// The person changed the note.
    case edited
    /// The person moved or deleted the note.
    case gone
    /// iCloud hasn't downloaded a note that may be this one.
    case waiting
  }

  struct Index {
    /// File names by recording.
    var notes: [String: String] = [:]
    /// Files iCloud still has to download.
    var pending: [String] = []
  }

  /// The folder notes go to: a folder of their own in an Obsidian vault, otherwise the chosen one.
  let folder: URL
  let isVault: Bool

  init(_ chosen: URL) {
    isVault = FileManager.default.fileExists(atPath: chosen.appendingPathComponent(".obsidian").path)
    folder = isVault ? chosen.appendingPathComponent("Open Pocket", isDirectory: true) : chosen
  }

  /// The notes that are already there. Only files named like ours are opened.
  func index() throws -> Index {
    var found = Index()
    guard FileManager.default.fileExists(atPath: folder.path) else {
      // The chosen folder itself must exist; only the one inside a vault may still have to be made.
      if !isVault { throw CocoaError(.fileNoSuchFile) }
      return found
    }
    let keys: [URLResourceKey] = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
    for var url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) {
      var name = url.lastPathComponent
      // Older iCloud placeholders: `.2026-12-23 14.05.md.icloud`.
      let placeholder = name.hasPrefix(".") && name.hasSuffix(".icloud")
      if placeholder {
        name = String(name.dropFirst().dropLast(7))
        url = folder.appendingPathComponent(name)
      }
      guard name.hasSuffix(".md"), Self.isNamed(name) else { continue }
      let values = try? url.resourceValues(forKeys: Set(keys))
      if placeholder || (values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus == .notDownloaded) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        found.pending.append(name)
      } else if let text = try? read(url), let note = RecordingNote.read(text), found.notes[note.id] == nil {
        found.notes[note.id] = name
      }
    }
    return found
  }

  /// Writes or updates one note. `known`: this device exported it before, so a missing file was moved or deleted on purpose.
  func export(_ note: RecordingNote, index: Index, known: Bool, audio: URL? = nil) throws -> (outcome: Outcome, file: String?) {
    guard let current = index.notes[note.id] else {
      if index.pending.contains(where: { $0.hasPrefix(note.prefix()) }) { return (.waiting, nil) }
      if known { return (.gone, nil) }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let name = free(note.fileName())
      try write(note.text(audio: try audio.map { try copy($0, for: note) }), to: folder.appendingPathComponent(name))
      return (.written, name)
    }
    let url = folder.appendingPathComponent(current)
    let before = try read(url)
    guard let existing = RecordingNote.read(before) else { return (.edited, current) }
    guard existing.untouched else { return (.edited, current) }
    // Something with an older date may have joined it, such as an automatic transcript, which carries the recording's time.
    guard note.updated > existing.updated || (known && note.updated == existing.updated) else { return (.unchanged, current) }
    // A new title renames the note. Its time stays as it was written, even in another time zone.
    let wanted = current.prefix(16) + note.fileName().dropFirst(16)
    let name = current == wanted || Self.base(current) == wanted ? current : free(String(wanted))
    // Another device may add the audio to its notes; an update keeps it.
    let text = note.text(audio: try audio.map { try copy($0, for: note) } ?? existing.audio)
    if name == current, text == before { return (.unchanged, current) }
    let target = folder.appendingPathComponent(name)
    if name != current { try move(url, to: target) }
    try write(text, to: target)
    return (.written, name)
  }

  // MARK: Files

  /// The audio beside the notes, copied once.
  private func copy(_ audio: URL, for note: RecordingNote) throws -> String {
    let name = note.audioName()
    let target = folder.appendingPathComponent(RecordingNote.audioFolder, isDirectory: true).appendingPathComponent(name)
    guard !FileManager.default.fileExists(atPath: target.path) else { return name }
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try coordinated { coordinator, error, body in
      coordinator.coordinate(writingItemAt: target, options: .forReplacing, error: error) { url in body { try FileManager.default.copyItem(at: audio, to: url) } }
    }
    return name
  }

  private func read(_ url: URL) throws -> String {
    var text = ""
    try coordinated { coordinator, error, body in
      coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: error) { url in
        body { text = try String(contentsOf: url, encoding: .utf8) }
      }
    }
    return text
  }

  private func write(_ text: String, to url: URL) throws {
    try coordinated { coordinator, error, body in
      coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: error) { url in
        body { try Data(text.utf8).write(to: url, options: .atomic) }
      }
    }
  }

  private func move(_ url: URL, to target: URL) throws {
    try coordinated { coordinator, error, body in
      coordinator.coordinate(writingItemAt: url, options: .forMoving, writingItemAt: target, options: .forReplacing, error: error) { from, to in
        body {
          try FileManager.default.moveItem(at: from, to: to)
          coordinator.item(at: from, didMoveTo: to)
        }
      }
    }
  }

  /// iCloud Drive and Obsidian take part in file coordination; an error inside it must not get lost.
  private func coordinated(_ work: (NSFileCoordinator, NSErrorPointer, @escaping (() throws -> Void) -> Void) -> Void) throws {
    var refused: NSError?
    var failure: Error?
    work(NSFileCoordinator(), &refused) { body in
      do { try body() } catch { failure = error }
    }
    if let problem = refused ?? failure { throw problem }
  }

  // MARK: Names

  /// `Name.md`, or `Name 2.md` beside another recording with the same time and title.
  private func free(_ name: String) -> String {
    let base = name.dropLast(3)
    return ([name] + (2...99).map { "\(base) \($0).md" })
      .first { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) } ?? name
  }

  private static func base(_ name: String) -> String {
    name.replacingOccurrences(of: " [2-9][0-9]?\\.md$", with: ".md", options: .regularExpression)
  }

  private static func isNamed(_ name: String) -> Bool {
    name.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}\\.[0-9]{2}", options: .regularExpression) != nil
  }
}
