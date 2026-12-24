import AppKit
import Foundation

/// The to-dos of recordings in Apple Reminders: which are there, whoever added them, and adding more. Main thread.
final class TodoReminders: ObservableObject {
    /// Titles in Reminders by recording ID.
    @Published private(set) var titles: [String: [String]] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var lists: [ReminderStore.List] = []
    @Published var problem: Problem?

    enum Problem: Equatable { case notAllowed, failed(String) }

    /// The list for new reminders; nil for the one Reminders uses.
    static var list: String? {
        get { UserDefaults.standard.string(forKey: "remindersList") }
        set { UserDefaults.standard.set(newValue, forKey: "remindersList") }
    }

    private let store = ReminderStore()

    /// Nothing is asked for here: without access there is simply nothing to know.
    @MainActor
    func refresh(_ recording: LibraryRecording) async {
        guard ReminderStore.access == .granted else { return }
        let id = recording.manifest.id, found = await store.titles(link: RecordingNote.link(id))
        if titles[id] != found { titles[id] = found }
    }

    @MainActor
    func add(_ todos: [SummaryText.Todo], of recording: LibraryRecording) async {
        guard !isBusy, !todos.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        guard await isAllowed() else { return }
        let day = recording.manifest.startedAt.formatted(.dateTime.day().month(.wide).year())
        do {
            try store.add(todos.map { .init(title: $0.text, due: $0.due) },
                          note: recording.givenTitle.map { "From “\($0)”, \(day)" } ?? "From a recording, \(day)",
                          link: RecordingNote.link(recording.manifest.id), list: Self.list)
        } catch { problem = .failed(error.localizedDescription) }
        await refresh(recording)
    }

    @MainActor
    func loadLists() async {
        if await isAllowed() { lists = store.lists() }
    }

    /// The system asks once. After a no, only System Settings can change it.
    @MainActor
    private func isAllowed() async -> Bool {
        switch ReminderStore.access {
        case .granted: return true
        case .undecided: return await store.ask()
        case .denied:
            problem = .notAllowed
            return false
        }
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(_ titles: [String: [String]]) { self.titles = titles }
}
