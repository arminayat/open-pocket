import SwiftUI

/// The recorder, a search field, and the recordings by day.
struct RecordingList: View {
    enum Focus { case search, list }

    let model: RecordingsModel
    @ObservedObject var store: RecordingsStore
    @ObservedObject var search: RecordingSearch
    @ObservedObject var hex: HexQueue
    @ObservedObject var page: RecordingsPage
    @FocusState private var focus: Focus?

    private var found: [(result: RecordingSearch.Result, recording: LibraryRecording)]? {
        search.results.map { results in results.compactMap { result in store.recording(result.id).map { (result, $0) } } }
    }
    /// What the arrow keys go through, in the order it is shown.
    private var ids: [String] { found?.map(\.recording.id) ?? (store.listed + (page.isClutterOpen ? store.clutter : [])).map(\.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recordings").font(Typeface.serif(40)).foregroundStyle(Palette.ink).padding(.horizontal, 4)
            if !store.snapshot.recordings.isEmpty {
                SearchField(query: $search.query, focus: $focus) { open(ids.first { $0 == store.selection } ?? ids.first) }
            }
            ScrollViewReader { scroll in
                Scrolling {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if let found { results(found) } else { library }
                    }
                    .padding(.bottom, 24)
                }
                .onChange(of: store.selection) { _, id in if let id { withAnimation(.easeOut(duration: 0.15)) { scroll.scrollTo(id) } } }
                .onChange(of: page.listTarget, initial: true) { reveal(scroll) }
            }
            .focusable().focusEffectDisabled().focused($focus, equals: .list)
            .onMoveCommand { direction in
                if direction == .up || direction == .down { open(page.neighbor(direction == .up ? -1 : 1, in: ids)) }
            }
            .onExitCommand { search.query = "" }
            .onDeleteCommand { page.deleting = store.selected.map { [$0] } ?? [] }
            .onKeyPress(.space) { store.player.toggle(); return .handled }
        }
        .padding(.horizontal, 14).padding(.top, 36)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar)
        // The arrow keys and the space bar work at once.
        .defaultFocus($focus, .list)
        .background { Button("Search") { focus = .search }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
        .onChange(of: search.query) { search.look(in: store.snapshot.recordings) }
        .onChange(of: search.results == nil) { _, isOver in if isOver { page.listTarget = store.selection } }
        .onChange(of: store.snapshot) { if search.results != nil { search.look(in: store.snapshot.recordings) } }
    }

    private func open(_ id: String?) {
        guard let id else { return }
        focus = .list
        // What was said opens where it was said.
        let result = found?.first { $0.recording.id == id }?.result
        page.open(id, line: result?.place == .transcript ? result?.excerpt?.line : nil)
    }

    /// Shows a recording that was opened from elsewhere. A day that was never in view isn't laid out yet, so it comes first.
    private func reveal(_ scroll: ScrollViewProxy) {
        guard let id = page.listTarget, let recording = store.recording(id) else { return }
        page.listTarget = nil
        if store.clutter.contains(where: { $0.id == id }) { page.isClutterOpen = true }
        scroll.scrollTo(recording.day, anchor: .center)
        DispatchQueue.main.async { scroll.scrollTo(id, anchor: .center) }
    }

    // MARK: By day

    @ViewBuilder private var library: some View {
        RecorderCard(model: model, downloads: model.downloads, hex: hex, store: store)
        ForEach(LibrarySnapshot.days(of: store.listed), id: \.date) { day in
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: Self.name(of: day.date))
                VStack(spacing: 2) { ForEach(day.recordings) { row($0) } }
            }
        }
        if !store.clutter.isEmpty { clutter }
        if store.snapshot.pending > 0 {
            Text("Getting \(count(store.snapshot.pending, "file", "files")) from iCloud…")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
        }
        if store.snapshot.unreadable > 0 {
            Text("\(count(store.snapshot.unreadable, "file", "files")) in the library can’t be read.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
        }
    }

    /// Accidental presses and dictations, out of the way but not hidden.
    private var clutter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { page.isClutterOpen.toggle() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "tray").font(.system(size: 14)).foregroundStyle(Palette.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Short and empty").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("\(count(store.clutter.count, "recording", "recordings")) kept out of the way").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(page.isClutterOpen ? 90 : 0))
                }
                .padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(page.isClutterOpen ? "Open" : "Closed")
            if page.isClutterOpen {
                Text("Under 4 seconds, without a word, or made while Pocket was your Mac’s microphone. They are not transcribed automatically.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                VStack(spacing: 2) { ForEach(store.clutter) { row($0, showsDay: true) } }
                Button("Delete all \(store.clutter.count)…") { page.deleting = store.clutter }
                    .buttonStyle(SecondaryButtonStyle(compact: true, destructive: true)).padding(.horizontal, 12).padding(.top, 4)
            }
        }
    }

    // MARK: Search

    @ViewBuilder private func results(_ found: [(result: RecordingSearch.Result, recording: LibraryRecording)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(found.isEmpty ? "Nothing found for “\(search.query.trimmingCharacters(in: .whitespaces))”." : count(found.count, "recording", "recordings"))
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            VStack(spacing: 2) { ForEach(found, id: \.result.id) { row($0.recording, found: $0.result, showsDay: true) } }
            let silent = store.listed.filter { $0.transcript == nil }.count
            if silent > 0 {
                Text("\(count(silent, "recording has", "recordings have")) no transcript yet, so what was said in \(silent == 1 ? "it" : "them") can’t be found.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4).padding(.top, 8)
            }
        }
    }

    private func row(_ recording: LibraryRecording, found: RecordingSearch.Result? = nil, showsDay: Bool = false) -> some View {
        RecordingRow(recording: recording, found: found, showsDay: showsDay, isSelected: store.selection == recording.id, job: hex.jobs[recording.id]) { open(recording.id) }
        .id(recording.id)
        .contextMenu { RecordingActions(model: model, store: store, page: page, recording: recording) }
    }

    static func name(of day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        let isThisYear = Calendar.current.isDate(day, equalTo: Date(), toGranularity: .year)
        return day.formatted(isThisYear ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.weekday(.abbreviated).day().month(.wide).year())
    }
}

private struct SearchField: View {
    @Binding var query: String
    var focus: FocusState<RecordingList.Focus?>.Binding
    /// Opens the first one found.
    var enter: () -> Void
    @Environment(\.isSnapshot) private var isSnapshot
    private static let hint = "Titles, words and names"

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted).accessibilityHidden(true)
            if isSnapshot { Editable(text: $query, placeholder: Self.hint).font(.system(size: 13)) } else {
                TextField(Self.hint, text: $query).textFieldStyle(.plain).font(.system(size: 13))
                    .accessibilityLabel("Search recordings")
                    .focused(focus, equals: .search)
                    .onExitCommand { query = ""; focus.wrappedValue = .list }
                    .onSubmit(enter)
            }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(Palette.faint) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9).fill(Palette.background))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(focus.wrappedValue == .search ? Palette.link : Palette.controlBorder))
    }
}

/// One recording: its title or first words, when, how long, and for a search what was found.
struct RecordingRow: View {
    let recording: LibraryRecording
    var found: RecordingSearch.Result?
    /// Where no day is above it.
    var showsDay = false
    var isSelected: Bool
    var job: HexQueue.Job?
    var open: () -> Void

    private static let places: [LibrarySearch.Place: String] = [.speakers: "Speakers", .summary: "Summary", .notes: "Notes", .transcript: "Transcript"]

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                Text(recording.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    .lineLimit(recording.givenTitle == nil ? 1 : 2).multilineTextAlignment(.leading)
                Text(details).font(.system(size: 12)).foregroundStyle(Palette.muted).monospacedDigit().lineLimit(1)
                if let found, let place = Self.places[found.place], let excerpt = found.excerpt {
                    (Text("\(place): \(excerpt.before)") + Text(excerpt.match).fontWeight(.semibold).foregroundColor(Palette.ink) + Text(excerpt.after))
                        .font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(3).multilineTextAlignment(.leading).padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Palette.selected : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var details: String {
        var parts: [String] = []
        if showsDay { parts.append(recording.day.formatted(.dateTime.day().month(.abbreviated).year())) }
        if recording.title != recording.manifest.time { parts.append(recording.manifest.time) }
        parts.append(recording.duration)
        switch job {
        case .waiting?: parts.append("Waiting for Hex")
        case .downloading?: parts.append("Getting the audio…")
        case .transcribing(let done)?: parts.append("Transcribing \(Int(done * 100))%")
        case .failed?: parts.append(recording.transcript == nil ? "Not transcribed" : "Not transcribed again")
        case nil: if recording.audioPath == nil, recording.hasText { parts.append("Text only") }
        }
        return parts.joined(separator: " · ")
    }
}

/// What can be done with a recording, in its “…” menu and with a right click.
struct RecordingActions: View {
    let model: RecordingsModel
    let store: RecordingsStore
    let page: RecordingsPage
    let recording: LibraryRecording

    var body: some View {
        if let transcript = recording.transcript, recording.spoken != nil {
            Button("Copy transcript") { copy(transcript.transcript.readable(times: true)) }
        }
        if recording.hasText { Button("Copy everything") { copy(recording.shareText) } }
        if recording.spoken != nil { Button("Fix a word everywhere…") { page.sheet = .fixWord } }
        if recording.hasText { ForEach(model.assistants.chats, id: \.self) { app in Button("Ask \(app.name) about it") { app.ask(about: recording) } } }
        if recording.audioPath != nil {
            Divider()
            Button("Show audio in Finder") { store.showInFinder(recording) }
            Button(recording.transcript == nil ? "Transcribe with Hex" : "Transcribe again with Hex\(recording.spoken == nil ? "" : "…")") { model.transcribe(recording) }
            Button("Use another app…") { page.sheet = .otherApp(recording.id) }
        }
        Divider()
        Button("Delete…", role: .destructive) { page.deleting = [recording] }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
