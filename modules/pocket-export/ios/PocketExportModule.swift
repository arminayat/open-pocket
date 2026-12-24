import ExpoModulesCore
import Foundation

public final class PocketExportModule: Module {
  private let queue = DispatchQueue(label: "OpenPocket.export", qos: .utility)
  private let reminders = ReminderStore()
  private let picker = FolderPicker()
  /// The folder of the export that is running. Only used on `queue`.
  private var export: NoteExport?

  struct TodoRecord: Record {
    @Field var text = ""
    @Field var due: String?
  }

  public func definition() -> ModuleDefinition {
    Name("PocketExport")

    AsyncFunction("pickFolder") { (promise: Promise) in
      guard let controller = self.appContext?.utilities?.currentViewController() else {
        promise.reject("export", "The folder list could not be shown. Try again.")
        return
      }
      self.picker.present(over: controller) { url in
        guard let url else { promise.resolve(nil); return }
        self.perform(promise) {
          let bookmark = try NoteExport.bookmark(for: url)
          return Self.describe(try NoteExport(bookmark: bookmark), bookmark: bookmark)
        }
      }
    }.runOnQueue(.main)
    AsyncFunction("open") { (bookmark: String, promise: Promise) in
      self.perform(promise) {
        guard let data = Data(base64Encoded: bookmark) else { throw NoteExport.Problem.folder }
        let export = try NoteExport(bookmark: data)
        self.export = export
        return Self.describe(export, bookmark: export.renewed ?? data)
      }
    }
    AsyncFunction("write") { (note: String, known: Bool, audio: URL?, promise: Promise) in
      self.perform(promise) {
        guard let export = self.export else { throw NoteExport.Problem.folder }
        return try export.write(JSONDecoder().decode(RecordingNote.self, from: Data(note.utf8)), known: known, audio: audio).rawValue
      }
    }
    AsyncFunction("close") { (promise: Promise) in
      self.perform(promise) { self.export = nil; return NSNull() }
    }

    Function("remindersAccess") { ReminderStore.access.rawValue }
    AsyncFunction("askReminders") { () async -> Bool in await self.reminders.ask() }
    AsyncFunction("reminderLists") { (promise: Promise) in
      self.perform(promise) { self.reminders.lists().map { ["id": $0.id, "title": $0.title, "isDefault": $0.isDefault] } }
    }
    AsyncFunction("reminderTitles") { (link: String) async -> [String] in await self.reminders.titles(link: link) }
    AsyncFunction("addReminders") { (todos: [TodoRecord], note: String, link: String, list: String?, promise: Promise) in
      self.perform(promise) {
        try self.reminders.add(todos.map { .init(title: $0.text, due: $0.due) }, note: note, link: link, list: list)
        return NSNull()
      }
    }
  }

  private static func describe(_ export: NoteExport, bookmark: Data) -> [String: Any] {
    ["bookmark": bookmark.base64EncodedString(), "name": export.name, "path": export.path, "vault": export.notes.isVault]
  }

  private func perform(_ promise: Promise, work: @escaping () throws -> Any) {
    queue.async {
      do { promise.resolve(try work()) } catch {
        // The system's own words name the problem without the file's path; domain and code are for the Debug log.
        let system = error as NSError
        promise.reject("export", error is LocalizedError ? error.localizedDescription : "The note could not be written (\(system.domain) \(system.code)).")
      }
    }
  }
}
