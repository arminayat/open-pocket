import SwiftUI

/// What was said, line by line. A click plays from there, the pencil beside a line corrects it, and a click on a speaker
/// names them. The lines are children of the page's lazy stack, so hours of talk scroll smoothly.
struct TranscriptSection: View {
    let model: RecordingsModel
    let recording: LibraryRecording
    let transcript: RecordingArchive.Artifact
    @ObservedObject var page: RecordingsPage

    private var store: RecordingsStore { model.store }

    static func id(_ line: Int) -> String { "line-\(line)" }

    var body: some View {
        let text = transcript.transcript, lines = page.lines(of: text), hasTimes = lines.contains { $0.start != nil }
        // Hours take more room than minutes.
        let timeWidth: CGFloat? = hasTimes ? (lines.last?.start ?? 0) >= 3600 ? 50 : 34 : nil
        let unnamed = text.firstUnnamed
        PartHeader(title: "Transcript") {
            Button("Fix a word everywhere…") { page.sheet = .fixWord }.buttonStyle(SmallButtonStyle()).help("Corrects a word or name in every recording")
            CopyButton(label: "Copy transcript") { text.readable(times: true) }
        }
        .padding(.bottom, 6)
        HexBox(model: model, hex: model.hex, recording: recording, page: page)
        ForEach(lines.indices, id: \.self) { index in
            VStack(alignment: .leading, spacing: 2) {
                if let speaker = lines[index].speaker, index == 0 || lines[index - 1].speaker != speaker {
                    SpeakerName(speaker: speaker, line: lines[index], index: index, text: text, asks: unnamed.contains(index), store: store, page: page, canHear: canHear)
                        .padding(.top, index == 0 ? 4 : 14)
                }
                if page.line?.index == index, page.line?.recording == recording.id {
                    LineEditor(text: text, page: page)
                } else {
                    LineRow(line: lines[index], timeWidth: timeWidth, isCurrent: page.current == index, canHear: canHear && lines[index].start != nil,
                            hear: { page.hear(index, lines[index]) }, edit: { page.edit(index, lines[index]) })
                }
            }
            .id(Self.id(index))
        }
        if let model = transcript.model {
            Text("Transcribed by \(Self.source(transcript.provider, model))").font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.top, 14)
        }
    }

    private var canHear: Bool { recording.audioPath != nil }

    static func source(_ provider: String?, _ model: String) -> String {
        switch provider {
        case "hex": return "Hex"
        case "other": return "another app"
        case let provider?: return provider.isEmpty ? model : (names[provider] ?? provider)
        case nil: return model
        }
    }

    private static let names = ["openai": "OpenAI", "deepgram": "Deepgram", "assemblyai": "AssemblyAI", "elevenlabs": "ElevenLabs", "groq": "Groq"]
}

/// One line. The time beside it turns into a play symbol under the pointer.
private struct LineRow: View {
    var line: TranscriptLine
    /// Nil when no line of the transcript has a time.
    var timeWidth: CGFloat?
    var isCurrent: Bool
    var canHear: Bool
    var hear: () -> Void
    var edit: () -> Void
    @StateObject private var isHovered = Box(false)

    var body: some View {
        // A click plays at once instead of waiting whether a second one follows; the second one edits.
        Button { if canHear, NSApp.currentEvent?.clickCount != 2 { hear() } else { edit() } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let timeWidth {
                    ZStack(alignment: .leading) {
                        Text(line.start.map { RecordingNote.clock($0) } ?? "").opacity(isHovered.value && canHear ? 0 : 1)
                        if isHovered.value, canHear { Image(systemName: "play.fill").font(.system(size: 10)) }
                    }
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(isCurrent ? Palette.orangeText : Palette.muted)
                    .frame(width: timeWidth, alignment: .leading)
                }
                Text(line.text).font(.system(size: 15)).lineSpacing(5).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            // The right side is left to the pencil.
            .padding(.leading, 10).padding(.trailing, 40).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(isCurrent ? Palette.listeningBg : isHovered.value ? Palette.field : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : []).accessibilityHint(canHear ? "Plays from here" : "Edits the line")
        .accessibilityAction(named: "Edit line", edit)
        .overlay(alignment: .topTrailing) {
            if isHovered.value { IconButton(icon: "pencil", label: "Edit this line", size: 13, action: edit).padding(.trailing, 6).accessibilityHidden(true) }
        }
        .padding(.horizontal, -10)
        .onHover { isHovered.value = $0 }
        .contextMenu {
            if canHear { Button("Play from here", action: hear) }
            Button("Edit line", action: edit)
            Button("Copy line") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(line.text, forType: .string)
            }
        }
    }
}

/// A line being corrected, in its place: Return saves, Esc leaves it as it was.
private struct LineEditor: View {
    let text: TranscriptText
    @ObservedObject var page: RecordingsPage

    private var voice: String {
        guard let edit = page.line else { return "" }
        if edit.newName != nil { return "Someone else" }
        switch edit.voice {
        case .speaker(let speaker): return text.name(of: speaker)
        case .nobody: return "Nobody"
        case .named(let name): return name
        case .same: return edit.before.speaker.map(text.name(of:)) ?? "Nobody"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Editable(text: Binding(get: { page.line?.text ?? "" }, set: { page.line?.text = $0 }), placeholder: "Remove this line")
                .font(.system(size: 15)).lineSpacing(5).background(CursorHere()).onSubmit { page.commit() }
            HStack(spacing: 8) {
                Text("Said by").font(.system(size: 12)).foregroundStyle(Palette.muted)
                Menu {
                    ForEach(0..<text.speakerCount, id: \.self) { speaker in Button(text.name(of: speaker)) { choose(.speaker(speaker)) } }
                    Button("Someone else…") { page.line?.newName = "" }
                    if page.line?.before.speaker != nil { Divider(); Button("Nobody") { choose(.nobody) } }
                } label: {
                    HStack(spacing: 5) {
                        Text(voice)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
                    }
                }
                .menuStyle(.button).buttonStyle(SmallButtonStyle()).menuIndicator(.hidden).fixedSize()
                if page.line?.newName != nil {
                    Editable(text: Binding(get: { page.line?.newName ?? "" }, set: { page.line?.newName = String($0.prefix(TranscriptText.maxSpeakerName)) }),
                             placeholder: "Name")
                        .font(.system(size: 13)).background(CursorHere()).padding(.horizontal, 9).frame(width: 150, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Palette.background))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.controlBorder))
                        .onSubmit { page.commit() }
                }
                Spacer(minLength: 0)
                Button("Cancel") { page.cancel() }.buttonStyle(SmallButtonStyle())
                Button("Save") { page.commit() }.buttonStyle(SmallPrimaryButtonStyle())
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.field))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.link))
        .padding(.horizontal, -12)
        .onExitCommand { page.cancel() }
    }

    private func choose(_ voice: TranscriptText.Voice) {
        page.line?.newName = nil
        page.line?.voice = voice
    }
}

// MARK: - Speakers

/// Who speaks from here on. A click asks who it is.
private struct SpeakerName: View {
    let speaker: Int
    let line: TranscriptLine
    let index: Int
    let text: TranscriptText
    /// The first time a speaker without a name speaks; later the pointer brings the question back.
    let asks: Bool
    let store: RecordingsStore
    @ObservedObject var page: RecordingsPage
    let canHear: Bool
    @StateObject private var isHovered = Box(false)

    var body: some View {
        let isNamed = text.speakers.indices.contains(speaker) && !text.speakers[speaker].isEmpty
        Button { page.naming = index } label: {
            HStack(spacing: 6) {
                Text(text.name(of: speaker)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.speaker(speaker))
                if asks || isHovered.value { Text(isNamed ? "Change" : "Who is this?").font(.system(size: 12)).foregroundStyle(Palette.muted) }
            }
            .padding(.vertical, 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { isHovered.value = $0 }.help(isNamed ? "Change the name" : "Give this speaker a name")
        .popover(isPresented: Binding(get: { page.naming == index }, set: { if !$0, page.naming == index { page.naming = nil } }), arrowEdge: .bottom) {
            SpeakerNamer(speaker: speaker, line: line, text: text, known: store.speakerNames,
                         listen: canHear ? line.start.map { start in { store.player.play(from: start) } } : nil) { page.name(speaker, $0) }
                .onExitCommand { page.naming = nil }
        }
    }
}

/// Gives a speaker a name, once for the whole transcript.
struct SpeakerNamer: View {
    let speaker: Int
    let line: TranscriptLine
    let text: TranscriptText
    /// Names from all transcripts, the most used first.
    let known: [String]
    var listen: (() -> Void)?
    var save: (String) -> Void
    @StateObject private var name: Box<String>
    @FocusState private var isFocused: Bool

    init(speaker: Int, line: TranscriptLine, text: TranscriptText, known: [String], listen: (() -> Void)?, save: @escaping (String) -> Void) {
        (self.speaker, self.line, self.text, self.known, self.listen, self.save) = (speaker, line, text, known, listen, save)
        _name = StateObject(wrappedValue: Box(text.speakers.indices.contains(speaker) ? text.speakers[speaker] : ""))
    }

    private var current: String { text.speakers.indices.contains(speaker) ? text.speakers[speaker] : "" }
    private var typed: String { name.value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var others: [String] { text.speakers.enumerated().filter { $0.offset != speaker && !$0.element.isEmpty }.map(\.element) }
    private var choices: [String] {
        var names: [String] = []
        for name in others + known where name != current && !names.contains(name) { names.append(name) }
        return Array(names.prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Who is this?").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            HStack(alignment: .top, spacing: 10) {
                Text("“\(line.text)”").font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                if let listen { Button(action: listen) { Label("Listen", systemImage: "play.fill") }.buttonStyle(SmallButtonStyle()) }
            }
            HStack(spacing: 8) {
                Editable(text: $name.value, placeholder: "Name").font(.system(size: 14)).background(CursorHere())
                    .focused($isFocused).onSubmit { if typed != current { save(typed) } }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.background))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isFocused ? Palette.link : Palette.controlBorder))
                Button("Save") { save(typed) }.buttonStyle(SmallPrimaryButtonStyle()).disabled(typed == current)
            }
            if !choices.isEmpty {
                Flow(spacing: 6) {
                    ForEach(choices, id: \.self) { choice in Button(choice) { save(choice) }.buttonStyle(SmallButtonStyle()) }
                }
            }
            Text(others.contains(typed) ? "\(typed) is already in this transcript. The two become one person."
                 : "The name appears in the whole transcript, and in the summary the next time it is written.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(width: 340)
    }
}
