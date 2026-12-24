import SwiftUI

/// The library: recordings by day on the left, the selected one on the right.
struct RecordingsView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View { RecordingsScreen(model: model.recordings, store: model.recordings.store, page: model.recordings.page) }
}

private struct RecordingsScreen: View {
    let model: RecordingsModel
    @ObservedObject var store: RecordingsStore
    @ObservedObject var page: RecordingsPage
    @Environment(\.undoManager) private var undo

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                RecordingList(model: model, store: store, search: model.search, hex: model.hex, page: page)
                    .frame(width: min(340, max(280, space.size.width * 0.36)))
                Rectangle().fill(Palette.border).frame(width: 1)
                Group {
                    if let recording = store.selected {
                        RecordingDetailView(model: model, recording: recording, page: page)
                    } else { LibraryMessage(store: store) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.background)
        .onAppear { page.undo = undo; store.connect() }
        .onChange(of: undo) { _, undo in page.undo = undo }
        .onDisappear { page.commit() }
        .sheet(item: $page.sheet) { sheet in
            switch sheet {
            case .fixWord: WordFixer(store: store) { page.sheet = nil } fix: { page.fix($0) }
            case .otherApp(let id): OtherApp(store: store, page: page, id: id) { page.sheet = nil }
            }
        }
        .modifier(DeleteQuestion(model: model, page: page))
        .modifier(ReplaceQuestion(model: model, page: page))
        .alert("Something went wrong", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") { store.problem = nil }
        } message: { Text(store.problem ?? "") }
    }
}

/// Asks before anything is deleted, and says where it will be gone.
private struct DeleteQuestion: ViewModifier {
    let model: RecordingsModel
    @ObservedObject var page: RecordingsPage

    func body(content: Content) -> some View {
        let items = page.deleting, single = items.count == 1 ? items.first : nil
        let keepsText = single.map { $0.hasText && $0.audioPath != nil } ?? false
        content.alert(single.map { "Delete “\($0.title)”?" } ?? "Delete \(items.count) recordings?",
                      isPresented: Binding(get: { !page.deleting.isEmpty }, set: { if !$0 { page.deleting = [] } })) {
            Button(keepsText ? "Delete everything" : "Delete", role: .destructive) { model.store.delete(items, keepText: false) }
            if keepsText { Button("Delete audio, keep text") { model.store.delete(items, keepText: true) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text(model.deletionNotice(items)) }
    }
}

/// Asks before Hex writes a transcript that is there already once more.
private struct ReplaceQuestion: ViewModifier {
    let model: RecordingsModel
    @ObservedObject var page: RecordingsPage

    func body(content: Content) -> some View {
        content.alert("Transcribe again with Hex?", isPresented: Binding(get: { page.replacing != nil }, set: { if !$0 { page.replacing = nil } }),
                      presenting: page.replacing) { recording in
            Button("Transcribe again") { model.transcribeNow(recording) }
            Button("Cancel", role: .cancel) {}
        } message: { recording in
            Text("The new transcript replaces this one, including what you corrected in it."
                 + (recording.transcript.map { $0.transcript.speakerCount > 0 } ?? false ? " Hex doesn’t tell speakers apart, so it won’t show who said what." : ""))
        }
    }
}

/// What to do when there is nothing to show yet.
private struct LibraryMessage: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var store: RecordingsStore

    var body: some View {
        VStack(spacing: 14) {
            if let copy {
                Image(systemName: copy.icon).font(.system(size: 34, weight: .light)).foregroundStyle(Palette.faint)
                Text(copy.title).font(Typeface.serif(28)).foregroundStyle(Palette.ink)
                Text(copy.text).font(.system(size: 14)).foregroundStyle(Palette.muted).lineSpacing(3)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380)
                if store.status == .signedOut || store.status == .unavailable {
                    Button("Open System Settings") { SystemSettings.iCloud.open() }
                    .buttonStyle(SecondaryButtonStyle(compact: true)).padding(.top, 4)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var copy: (icon: String, title: String, text: String)? {
        switch store.status {
        case .signedOut:
            return ("person.crop.circle.badge.exclamationmark", "Sign in to iCloud",
                    "Open Pocket keeps your recordings in iCloud Drive. Sign in with the same Apple Account as your iPhone and turn iCloud Drive on.")
        case .unavailable:
            return ("icloud.slash", "iCloud Drive isn’t available",
                    "In System Settings, open your Apple Account, then iCloud, and turn iCloud Drive on. If it’s on already, check that Open Pocket may use it.")
        case .idle, .looking: return ("icloud", "Looking for recordings…", "Checking iCloud Drive › Open Pocket.")
        case .ready where !store.snapshot.recordings.isEmpty: return ("waveform", "Choose a recording", "Click one in the list to hear and read it.")
        case .ready:
            return ("waveform", "No recordings yet", (app.buttonDictates
                        ? "Click Record to start. While your Pocket is connected to this Mac, its own button dictates."
                        : "Press the button on your Pocket or click Record. The recording appears here.")
                    + (store.isShared ? "\n\nRecordings on your iPhone show up too, once iCloud is on in Open Pocket’s settings there." : ""))
        }
    }
}

/// A scroll view, or a plain clipped stack in offscreen snapshot renders, which can't draw scroll views.
struct Scrolling<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot {
            VStack(spacing: 0) { content }.frame(maxHeight: .infinity, alignment: .top).clipped()
        } else {
            ScrollView { content }.scrollContentBackground(.hidden)
        }
    }
}

/// A small button that is only a symbol, with a name for the pointer and for VoiceOver.
struct IconButton: View {
    var icon: String
    var label: String
    var size: CGFloat = 14
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).foregroundStyle(Palette.body)
                .frame(width: size + 16, height: size + 16).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}
