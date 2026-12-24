import EventKit
import Foundation

/// To-dos in Apple Reminders. Each reminder links back to its recording, which also tells which are already there.
final class ReminderStore {
  struct List { let id: String; let title: String; let isDefault: Bool }
  struct Item { let title: String; /** `YYYY-MM-DD` */ let due: String? }
  enum Access: String { case granted, denied, undecided }

  struct Problem: LocalizedError {
    let errorDescription: String?
    static let noList = Problem(errorDescription: "Reminders has no list for new reminders. Add one in Reminders first.")
  }

  private let store = EKEventStore()

  static var access: Access {
    let status = EKEventStore.authorizationStatus(for: .reminder)
    if status == .notDetermined { return .undecided }
    // 3 is full access; before iOS 17 it was called “authorized”.
    return status.rawValue == 3 ? .granted : .denied
  }

  /// Shows the system's question the first time; afterwards answers at once.
  func ask() async -> Bool {
    if #available(iOS 17.0, macOS 14.0, *) { return (try? await store.requestFullAccessToReminders()) ?? false }
    #if os(iOS)
    return (try? await store.requestAccess(to: .reminder)) ?? false
    #else
    return false
    #endif
  }

  func lists() -> [List] {
    let standard = store.defaultCalendarForNewReminders()?.calendarIdentifier
    return store.calendars(for: .reminder).filter(\.allowsContentModifications)
      .map { List(id: $0.calendarIdentifier, title: $0.title, isDefault: $0.calendarIdentifier == standard) }
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }

  /// Titles of the reminders made from a recording, finished ones included.
  func titles(link: String) async -> [String] {
    await withCheckedContinuation { done in
      store.fetchReminders(matching: store.predicateForReminders(in: nil)) { reminders in
        done.resume(returning: (reminders ?? []).filter { $0.url?.absoluteString == link || $0.notes?.contains(link) == true }.map { $0.title ?? "" })
      }
    }
  }

  /// `list` nil: the one Reminders uses for new reminders.
  func add(_ items: [Item], note: String, link: String, list: String?) throws {
    guard let calendar = list.flatMap(store.calendar(withIdentifier:)) ?? store.defaultCalendarForNewReminders() else { throw Problem.noList }
    do {
      for item in items {
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = calendar
        reminder.title = item.title
        // Reminders doesn't show a URL set by another app, so the link is in the text too.
        reminder.notes = "\(note)\n\(link)"
        reminder.url = URL(string: link)
        reminder.dueDateComponents = item.due.flatMap(SummaryText.components)
        try store.save(reminder, commit: false)
      }
      try store.commit()
    } catch {
      store.reset()
      throw error
    }
  }
}
