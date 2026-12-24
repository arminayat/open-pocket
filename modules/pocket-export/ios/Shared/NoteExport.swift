import Foundation

/// Access to the folder the person chose, kept across restarts, for as long as one export takes.
/// Use from one queue at a time, never the main one: iCloud may have to be waited for.
final class NoteExport {
  struct Problem: LocalizedError {
    let errorDescription: String?
    static let folder = Problem(errorDescription: "The folder can’t be opened any more. Choose it again in Settings › Export.")
  }

  private let chosen: URL
  private let scoped: Bool
  private var index: NoteFolder.Index
  let notes: NoteFolder
  /// Newer access to the same folder, when the system asks to replace the old one.
  let renewed: Data?

  var name: String { chosen.lastPathComponent }
  var path: String { chosen.standardizedFileURL.path }

  #if os(macOS)
  private static let creation: URL.BookmarkCreationOptions = .withSecurityScope
  private static let resolution: URL.BookmarkResolutionOptions = .withSecurityScope
  #else
  private static let creation: URL.BookmarkCreationOptions = []
  private static let resolution: URL.BookmarkResolutionOptions = []
  #endif

  /// What to keep so the folder can be opened after a restart.
  static func bookmark(for url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try url.bookmarkData(options: creation, includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  init(bookmark: Data) throws {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, options: Self.resolution, relativeTo: nil, bookmarkDataIsStale: &stale) else { throw Problem.folder }
    chosen = url
    scoped = url.startAccessingSecurityScopedResource()
    notes = NoteFolder(url)
    do { index = try notes.index() } catch {
      if scoped { url.stopAccessingSecurityScopedResource() }
      throw Problem.folder
    }
    renewed = stale ? try? Self.bookmark(for: url) : nil
  }

  deinit { if scoped { chosen.stopAccessingSecurityScopedResource() } }

  func write(_ note: RecordingNote, known: Bool, audio: URL?) throws -> NoteFolder.Outcome {
    let result = try notes.export(note, index: index, known: known, audio: audio)
    if let file = result.file { index.notes[note.id] = file }
    return result.outcome
  }
}
