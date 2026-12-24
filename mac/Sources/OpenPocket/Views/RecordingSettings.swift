import SwiftUI

/// What happens to recordings by itself: getting them, transcribing them, and where they go.
struct RecordingSettings: View {
    @EnvironmentObject private var app: AppModel
    let model: RecordingsModel
    @ObservedObject var store: RecordingsStore
    @ObservedObject var export: NotesExport

    var body: some View {
        RowGroup(title: "Recordings") {
            Row(title: "Get new recordings", detail: "They come by themselves while your Pocket is near, and never while you dictate.") {
                Switch(isOn: Binding(get: { RecordingsModel.fetches(app.settings, store) == true }, set: { app.settings.autoDownload = $0 }),
                       label: "Get new recordings")
            }
            HexSetting()
            Row(title: "Still recording?", detail: "Asks when a recording has been running for long, so a forgotten one doesn’t fill your Pocket.") {
                AskAfterMenu(hours: Binding(get: { app.settings.askAfterHours }, set: { app.settings.askAfterHours = $0 }))
            }
            CorrectedWords(store: store)
            Rectangle().fill(Palette.divider).frame(height: 1)
            Row(title: "Library", detail: library, showDivider: false) {
                Button("Show in Finder") { store.showLibraryInFinder() }.buttonStyle(SecondaryButtonStyle(compact: true)).disabled(store.folder == nil)
            }
        }
        ExportSettings(export: export, reminders: model.reminders)
    }

    private var library: String {
        switch store.status {
        case .signedOut, .unavailable: return "iCloud Drive isn’t available. Recordings wait on your Pocket until it is."
        default:
            let place = store.isShared ? "In iCloud Drive › Open Pocket, shared with your iPhone and your other Macs" : "On this Mac"
            return "\(place) · \(count(store.snapshot.recordings.count, "recording", "recordings"))"
        }
    }
}

/// Transcripts from Hex for every recording. The same switch is above the recordings.
private struct HexSetting: View {
    @EnvironmentObject private var app: AppModel
    var body: some View {
        Row(title: "Transcribe with Hex", detail: "Every recording gets a transcript, free and on this Mac. Hex is a separate app.") {
            switch app.dictation.hexState {
            case .notInstalled: Button("Get Hex") { HexApp.get() }.buttonStyle(SecondaryButtonStyle(compact: true))
            case .notRunning where app.settings.transcribeWithHex: Button("Open Hex") { HexApp.open() }.buttonStyle(SecondaryButtonStyle(compact: true))
            default: Switch(isOn: Binding(get: { app.settings.transcribeWithHex }, set: { app.settings.transcribeWithHex = $0 }), label: "Transcribe with Hex")
            }
        }
    }
}

private struct AskAfterMenu: View {
    @Binding var hours: Int
    private static let choices = [1, 2, 3, 4, 8, 0]
    private static func name(_ hours: Int) -> String { hours == 0 ? "Never" : "After \(count(hours, "hour", "hours"))" }

    var body: some View {
        Menu {
            ForEach(Self.choices, id: \.self) { choice in Button(Self.name(choice)) { hours = choice } }
        } label: { SelectBox(text: Self.name(hours), width: 150) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Still recording? \(Self.name(hours))")
    }
}

/// Recordings as notes in a folder, and where to-dos go.
private struct ExportSettings: View {
    @ObservedObject var export: NotesExport
    @ObservedObject var reminders: TodoReminders
    @StateObject private var isStopping = Box(false)

    var body: some View {
        RowGroup(title: "Export") {
            if export.isOn {
                Row(title: export.place, detail: status) {
                    HStack(spacing: 8) {
                        Button("Change…") { export.chooseFolder() }.buttonStyle(SecondaryButtonStyle(compact: true))
                        Button("Stop exporting") { isStopping.value = true }.buttonStyle(SecondaryButtonStyle(compact: true, destructive: true))
                    }
                }
                Row(title: "Include the audio", detail: "Copies each MP3 next to its note.") {
                    Switch(isOn: Binding(get: { export.records.audio }, set: { export.setAudio($0) }), label: "Include the audio")
                }
            } else {
                Row(title: "Obsidian or any folder", detail: "Every recording as a note: the summary, to-dos, your notes and the transcript in one Markdown file. New recordings appear by themselves.") {
                    Button("Choose a folder…") { export.chooseFolder() }.buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
            if let problem = export.problem { Notice(text: problem).padding([.horizontal, .bottom], 12).padding(.top, export.isOn ? 12 : 0) }
            Row(title: "To-dos in Apple Reminders", detail: "Click a to-do in a summary to add it. New ones go to this list.", showDivider: false) { ListMenu(reminders: reminders) }
        }
        .alert("Stop exporting to “\(export.records.name)”?", isPresented: $isStopping.value) {
            Button("Stop exporting", role: .destructive) { export.stop() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The notes that are already there stay.") }
    }

    private var status: String {
        let notes = count(export.records.exported.count, "note", "notes")
        if let progress = export.progress { return "Writing \(min(progress.done + 1, progress.total)) of \(progress.total)…" }
        if export.waiting > 0 { return "\(notes) · \(export.waiting) waiting for iCloud" }
        return export.records.exported.isEmpty ? "New recordings with text appear here." : "\(notes) · Up to date. Notes you edit, move or delete stay the way you left them."
    }
}

private struct ListMenu: View {
    @ObservedObject var reminders: TodoReminders
    @StateObject private var chosen = Box(TodoReminders.list)

    var body: some View {
        Group {
            if reminders.lists.isEmpty {
                // Its lists can only be read once the person allows it.
                Button("Choose a list…") { Task { await reminders.loadLists() } }.buttonStyle(SecondaryButtonStyle(compact: true))
            } else {
                Menu {
                    Button("Default list") { choose(nil) }
                    Divider()
                    ForEach(reminders.lists, id: \.id) { list in Button(list.title) { choose(list.id) } }
                } label: { SelectBox(text: reminders.lists.first { $0.id == chosen.value }?.title ?? "Default list", width: 170) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
        .task { if ReminderStore.access == .granted { await reminders.loadLists() } }
    }

    private func choose(_ id: String?) {
        TodoReminders.list = id
        chosen.value = id
    }
}
