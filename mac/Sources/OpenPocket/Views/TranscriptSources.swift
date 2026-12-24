import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// In place of a transcript: what is being done about it, or how to get one. Above a transcript: how the new one comes along.
struct HexBox: View {
    @EnvironmentObject private var app: AppModel
    let model: RecordingsModel
    @ObservedObject var hex: HexQueue
    let recording: LibraryRecording
    @ObservedObject var page: RecordingsPage

    private var state: HexControl.State { app.dictation.hexState }
    /// Words are there already, so without news there is nothing to show.
    private var isAgain: Bool { recording.spoken != nil }

    var body: some View {
        if let job = hex.jobs[recording.id] { box { working(job) } } else if !isAgain { box { ways } }
    }

    private func box(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.field))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.border))
            .padding(.top, 6).padding(.bottom, isAgain ? 10 : 0)
    }

    @ViewBuilder private var ways: some View {
        if recording.audioPath == nil {
            text(model.isAudioDeleted(recording) ? "The audio was deleted before it was transcribed." : "It can be transcribed once the audio is here.")
        } else if recording.transcript != nil {
            text("No words were found in this recording.")
            buttons("Transcribe again", isPrimary: false)
        } else if state == .notInstalled {
            text("Hex is a free app that writes down what was said, on this Mac. Or use an app you have already.")
            HStack(spacing: 8) { Button("Get Hex") { HexApp.get() }.buttonStyle(SmallPrimaryButtonStyle()); otherApp }
        } else {
            text(hex.isExpected(recording) && state != .notRunning ? "Hex gets to this one by itself." : "Hex writes down what was said. Nothing leaves this Mac.")
            buttons("Transcribe with Hex", isPrimary: true)
        }
    }

    @ViewBuilder private func working(_ job: HexQueue.Job) -> some View {
        switch job {
        case .failed(let message):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Palette.warn)
                text(message)
            }
            if isAgain {
                HStack(spacing: 8) {
                    Button("Try again…") { model.transcribe(recording) }.buttonStyle(SmallButtonStyle())
                    Button("OK") { hex.cancel(recording.id) }.buttonStyle(SmallPrimaryButtonStyle())
                }
            } else { buttons("Try again", isPrimary: true) }
        case .waiting, .downloading, .transcribing:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    switch job {
                    case .transcribing(let done): text("Hex is transcribing… \(Int(done * 100))%"); Bar(fraction: done)
                    case .downloading: text("Getting the audio from iCloud…")
                    default: text(state == .ready || state == .needsMicLab ? "Waiting for its turn…" : "Opening Hex…")
                    }
                }
                Button("Cancel") { hex.cancel(recording.id) }.buttonStyle(SmallButtonStyle())
            }
        }
    }

    private func text(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Palette.body).lineSpacing(3).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buttons(_ label: String, isPrimary: Bool) -> some View {
        HStack(spacing: 8) {
            if isPrimary { Button(label) { model.transcribe(recording) }.buttonStyle(SmallPrimaryButtonStyle()) }
            else { Button(label) { model.transcribe(recording) }.buttonStyle(SmallButtonStyle()) }
            otherApp
        }
    }

    private var otherApp: some View {
        Button("Use another app…") { page.sheet = .otherApp(recording.id) }.buttonStyle(SmallButtonStyle())
    }
}

/// Transcripts from an app the person already uses: the audio goes there, and the text comes back.
struct OtherApp: View {
    let store: RecordingsStore
    let page: RecordingsPage
    let id: String
    var close: () -> Void
    @StateObject private var problem = Box<String?>(nil)
    @StateObject private var isDropping = Box(false)
    private let apps = RecordingsStore.audioApps

    private static let maxBytes = 8_000_000, maxLength = 2_000_000
    private static let types: [UTType] = [.plainText, .text] + ["srt", "vtt", "md"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        let recording = store.recording(id)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Use another app").font(Typeface.serif(28)).foregroundStyle(Palette.ink)
                Text("Transcribe it where you like, and bring the text back." + (recording?.spoken == nil ? "" : " It replaces the transcript you have now."))
                    .font(.system(size: 14)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                StepRow(number: 1, title: "Open the audio there", detail: apps.isEmpty ? "Find it in Finder and drag it into the other app." : "Choose the app, or drag the file into it from Finder.") {
                    if let recording { audio(recording).disabled(recording.audioPath == nil) }
                }
                Rectangle().fill(Palette.divider).frame(height: 1)
                StepRow(number: 2, title: "Paste the transcript", detail: "Copy the text in the other app first.") {
                    Button("Paste", action: paste).buttonStyle(SmallPrimaryButtonStyle()).keyboardShortcut("v")
                }
                Rectangle().fill(Palette.divider).frame(height: 1)
                StepRow(title: "Or choose a file", detail: "A text or subtitle file. Times and names in it are kept. You can drop it here too.") {
                    Button("Choose…", action: choose).buttonStyle(SmallButtonStyle())
                }
            }
            .background(RoundedRectangle(cornerRadius: 14).fill(isDropping.value ? Palette.tintBg : Palette.background))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isDropping.value ? Palette.link : Palette.border))
            .onDrop(of: [.fileURL], isTargeted: $isDropping.value) { items in
                _ = items.first?.loadObject(ofClass: URL.self) { url, _ in DispatchQueue.main.async { if let url { read(url) } } }
                return !items.isEmpty
            }
            if let problem = problem.value { Notice(text: problem) }
            HStack { Spacer(); Button("Close", action: close).buttonStyle(SecondaryButtonStyle(compact: true)).keyboardShortcut(.cancelAction) }
        }
        .padding(24).frame(width: 520).background(Palette.background)
    }

    @ViewBuilder private func audio(_ recording: LibraryRecording) -> some View {
        if apps.isEmpty { Button("Show in Finder") { store.showInFinder(recording) }.buttonStyle(SmallButtonStyle()) }
        else {
            Menu {
                ForEach(apps, id: \.self) { app in
                    Button { store.open(recording, with: app) } label: {
                        Label { Text(FileManager.default.displayName(atPath: app.path)) } icon: { Image(nsImage: Self.icon(of: app)) }
                    }
                }
                Divider()
                Button("Show in Finder") { store.showInFinder(recording) }
            } label: {
                HStack(spacing: 5) {
                    Text("Open with")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
                }
            }
            .menuStyle(.button).buttonStyle(SmallButtonStyle()).menuIndicator(.hidden).fixedSize()
        }
    }

    private static func icon(of app: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            problem.value = "There is no text on the clipboard. Copy the transcript in the other app first."
            return
        }
        use(text)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.types
        panel.message = "Choose the transcript"
        if panel.runModal() == .OK, let url = panel.url { read(url) }
    }

    private func read(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= Self.maxBytes else { problem.value = "That file is too large for a transcript."; return }
        var encoding = String.Encoding.utf8
        guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, usedEncoding: &encoding)) else {
            problem.value = "That file could not be read."
            return
        }
        use(text)
    }

    private func use(_ raw: String) {
        let transcript = TranscriptImport.read(raw).correcting(store.records.corrections)
        guard !transcript.text.isEmpty else { problem.value = "There is no text in it."; return }
        guard transcript.text.utf16.count <= Self.maxLength else { problem.value = "That text is too long for a transcript."; return }
        guard let recording = store.recording(id) else { return close() }
        store.setTranscript(transcript, of: recording, source: "other", model: "Text", date: Date(), undo: page.undo)
        close()
    }
}
