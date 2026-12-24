import AppKit
import SwiftUI

/// One recording: its summary and to-dos, the person's notes, and the transcript, with the player always in reach.
struct RecordingDetailView: View {
    let model: RecordingsModel
    let recording: LibraryRecording
    @ObservedObject var page: RecordingsPage
    @Environment(\.isSnapshot) private var isSnapshot

    private var store: RecordingsStore { model.store }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                ScrollViewReader { scroll in
                    Scrolling {
                        Group {
                            // Hours of talk are laid out as they come into view, which makes the scroll bar guess.
                            if isLong { LazyVStack(alignment: .leading, spacing: 0) { parts } }
                            else { VStack(alignment: .leading, spacing: 0) { parts } }
                        }
                        .padding(.horizontal, space.size.width < 560 ? 24 : 40).padding(.top, 44).padding(.bottom, 40)
                        .frame(maxWidth: 820, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onAppear { reveal(scroll) }
                    .onChange(of: page.target) { reveal(scroll) }
                    .onChange(of: page.current) { if !page.isCurrentChosen { follow(scroll) } }
                    .onChange(of: page.isFollowing) { follow(scroll) }
                }
                .background { if !isSnapshot { ScrollWatcher { page.isFollowing = false } } }
            }
            // Another recording starts at the top.
            .id(recording.id)
            if let offer = page.offer { FixOffer(store: store, page: page, offer: offer) }
            if recording.audioPath != nil {
                Rectangle().fill(Palette.border).frame(height: 1)
                PlayerBar(player: store.player, page: page, bytes: recording.manifest.bytes)
            }
        }
        .background(Palette.background)
    }

    private var isLong: Bool { recording.transcript.map { page.lines(of: $0.transcript).count > 80 } ?? false }

    @ViewBuilder private var parts: some View {
        header.padding(.bottom, 24)
        SummarySection(model: model, recording: recording).padding(.bottom, 28)
        NotesSection(recording: recording, page: page).padding(.bottom, 28)
        if let transcript = recording.transcript, recording.spoken != nil {
            TranscriptSection(model: model, recording: recording, transcript: transcript, page: page)
        } else {
            PartHeader(title: "Transcript") {}
            HexBox(model: model, hex: model.hex, recording: recording, page: page)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                // Without a title it is the time: the first words are on this page anyway.
                Text(recording.givenTitle ?? recording.manifest.time).font(Typeface.serif(34)).foregroundStyle(Palette.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(recording.when(withTime: recording.givenTitle != nil)).font(.system(size: 14)).foregroundStyle(Palette.muted)
                if recording.audioPath == nil {
                    Label(isAudioDeleted ? "The audio was deleted. The text is kept." : "The audio isn’t in iCloud yet. Your iPhone may still be uploading it.",
                          systemImage: isAudioDeleted ? "doc.text" : "icloud")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted).padding(.top, 6)
                }
            }
            Spacer(minLength: 8)
            Menu { RecordingActions(model: model, store: store, page: page, recording: recording) } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.body)
                    .frame(width: 32, height: 32).background(Circle().fill(Palette.segment)).contentShape(Circle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("More").padding(.top, 4)
        }
    }

    private var isAudioDeleted: Bool { store.records.deletions[recording.manifest.id]?.keepText == true }

    /// Keeps the line being heard in view, except while the person works on one.
    private func follow(_ scroll: ScrollViewProxy) {
        guard page.isFollowing, page.target == nil, page.line == nil, page.naming == nil, let line = page.current, store.player.isPlaying else { return }
        withAnimation(.easeInOut(duration: 0.3)) { scroll.scrollTo(TranscriptSection.id(line), anchor: .center) }
    }

    private func reveal(_ scroll: ScrollViewProxy) {
        guard let line = page.target else { return }
        // The lines have to be laid out before one can be scrolled to.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            scroll.scrollTo(TranscriptSection.id(line), anchor: .center)
            page.target = nil
        }
    }
}

/// The title of a part, with what can be done with it.
struct PartHeader<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .frame(minHeight: 30)
    }
}

/// The title, summary and to-dos an AI wrote from the transcript. The iPhone writes them; here they are read.
private struct SummarySection: View {
    let model: RecordingsModel
    let recording: LibraryRecording
    /// For people, instead of a model's technical name.
    private static let writers = ["chatgpt": "ChatGPT", "openai": "OpenAI", "anthropic": "Claude", "openrouter": "OpenRouter"]

    var body: some View {
        if let summary = recording.summary {
            let parts = SummaryText.split(summary.text)
            VStack(alignment: .leading, spacing: 10) {
                PartHeader(title: "Summary") { CopyButton(label: "Copy summary") { summary.text } }
                if !parts.body.isEmpty { MarkdownText(text: parts.body) }
                if !parts.todos.isEmpty { TodoList(reminders: model.reminders, recording: recording, todos: parts.todos, corrections: model.store.records.corrections)
                        .padding(.top, 6) }
                if let writer = Self.writers[summary.provider ?? ""] {
                    Text("Written by \(writer)").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
        } else if recording.spoken != nil {
            VStack(alignment: .leading, spacing: 6) {
                PartHeader(title: "Summary") {}
                Text("None yet. Open this recording in Open Pocket on your iPhone and tap Summarize.")
                    .font(.system(size: 14)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The person's own notes. Clicking away saves them.
private struct NotesSection: View {
    let recording: LibraryRecording
    @ObservedObject var page: RecordingsPage

    private var draft: Binding<String>? {
        guard page.note?.recording == recording.id else { return nil }
        return Binding(get: { page.note?.text ?? "" }, set: { page.note?.text = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PartHeader(title: "Notes") {
                if draft != nil {
                    Button("Done") { page.commit() }.buttonStyle(SmallPrimaryButtonStyle()).keyboardShortcut(.return, modifiers: .command)
                } else if recording.written != nil { IconButton(icon: "square.and.pencil", label: "Edit notes") { page.editNote() } }
            }
            if let draft {
                TextEditor(text: draft).font(.system(size: 14)).lineSpacing(4).scrollContentBackground(.hidden).background(CursorHere())
                    .padding(8).frame(minHeight: 140, maxHeight: 420).fixedSize(horizontal: false, vertical: true)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.field))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.link))
                    .onExitCommand { page.cancel() }
                Text("Markdown works: # heading, - list, **bold**. Esc leaves the notes as they were.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
            } else if let written = recording.written {
                MarkdownText(text: written)
            } else {
                Button { page.editNote() } label: { Label("Add a note", systemImage: "plus") }.buttonStyle(SmallButtonStyle())
            }
        }
    }
}

/// Copies a text, and says so.
struct CopyButton: View {
    var label: String
    var text: () -> String
    @StateObject private var isCopied = Box(false)

    var body: some View {
        IconButton(icon: isCopied.value ? "checkmark" : "doc.on.doc", label: isCopied.value ? "Copied" : label, size: 13) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(), forType: .string)
            isCopied.value = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isCopied.value = false }
        }
    }
}

/// After one place was corrected by hand: the same word may be wrong elsewhere too.
private struct FixOffer: View {
    let store: RecordingsStore
    @ObservedObject var page: RecordingsPage
    let offer: RecordingsPage.Correction

    var body: some View {
        let uses = store.uses(of: offer.wrong, offer.right)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Change “\(offer.wrong)” to “\(offer.right)” everywhere?").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(uses.times > 0 ? "\(count(uses.times, "more place", "more places")) in \(count(uses.recordings, "recording", "recordings")), and every new transcript."
                     : "Every new transcript then gets it right.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Button("Only here") { page.offer = nil }.buttonStyle(SmallButtonStyle())
            Button("Everywhere") { page.fix(offer) }.buttonStyle(SmallPrimaryButtonStyle())
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Palette.tintBg)
        .overlay(alignment: .top) { Rectangle().fill(Palette.tintBorder).frame(height: 1) }
    }
}

/// Notices when the person scrolls, so the transcript stops moving along by itself.
private struct ScrollWatcher: NSViewRepresentable {
    var scrolled: () -> Void

    final class Watcher: NSView {
        var scrolled: () -> Void = {}
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                if let self, event.window === self.window, self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.scrolled() }
                return event
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.scrolled = scrolled }
}
