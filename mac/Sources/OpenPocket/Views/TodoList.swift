import SwiftUI

/// What a recording left to do. A click adds one to Apple Reminders, where it is ticked off.
struct TodoList: View {
    @ObservedObject var reminders: TodoReminders
    let recording: LibraryRecording
    let todos: [SummaryText.Todo]
    let corrections: [WordCorrection]

    var body: some View {
        // A to-do whose name was corrected since is still the one in Reminders.
        let there = Set((reminders.titles[recording.manifest.id] ?? []).flatMap { [$0, WordCorrections.apply(corrections, to: $0)] })
        let left = todos.filter { !there.contains($0.text) }
        VStack(alignment: .leading, spacing: 6) {
            Text("To-dos").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            ForEach(Array(todos.enumerated()), id: \.offset) { _, todo in row(todo, isThere: there.contains(todo.text)) }
            if !left.isEmpty {
                Button { add(left) } label: {
                    Label(left.count == 1 ? "Add to Reminders" : "Add \(left.count == todos.count ? "all" : "the other \(left.count)") to Reminders", systemImage: "checklist")
                }
                .buttonStyle(SmallButtonStyle()).disabled(reminders.isBusy).padding(.top, 4)
            }
        }
        .task(id: recording.id) { await reminders.refresh(recording) }
        // Reminders may have been added or deleted there meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await reminders.refresh(recording) } }
        .alert("Open Pocket can’t use Reminders", isPresented: Binding(get: { reminders.problem == .notAllowed }, set: { if !$0 { reminders.problem = nil } })) {
            Button("Open System Settings") { SystemSettings.reminders.open() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Turn on Open Pocket under Privacy & Security › Reminders.") }
        .alert("Not added to Reminders", isPresented: Binding(get: { failure != nil }, set: { if !$0 { reminders.problem = nil } })) {
            Button("OK") {}
        } message: { Text(failure ?? "") }
    }

    private var failure: String? { if case .failed(let message)? = reminders.problem { return message } else { return nil } }

    private func add(_ todos: [SummaryText.Todo]) { Task { await reminders.add(todos, of: recording) } }

    @ViewBuilder private func row(_ todo: SummaryText.Todo, isThere: Bool) -> some View {
        if isThere { label(todo, isThere: true).accessibilityElement(children: .combine) } else {
            Button { add([todo]) } label: { label(todo, isThere: false) }.buttonStyle(.plain).disabled(reminders.isBusy).help("Add to Reminders")
        }
    }

    private func label(_ todo: SummaryText.Todo, isThere: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            // No tick: it's in Reminders, but not done.
            Image(systemName: isThere ? "list.bullet.circle" : "plus.circle").font(.system(size: 15))
                .foregroundStyle(isThere ? Palette.muted : Palette.link).accessibilityHidden(true)
            Text(todo.text).font(.system(size: 14)).foregroundStyle(Palette.ink).lineSpacing(3)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            let about = [todo.day, isThere ? "In Reminders" : nil].compactMap { $0 }
            if !about.isEmpty { Text(about.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize() }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3).contentShape(Rectangle())
    }
}
