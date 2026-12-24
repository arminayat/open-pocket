import AppKit
import Combine
import Foundation

/// The recordings part of the app: the library, what brings recordings into it, and what this Mac does with them by itself.
/// Main thread.
final class RecordingsModel {
    let store: RecordingsStore
    let downloads: PocketDownloads
    let hex: HexQueue
    let export: NotesExport
    let reminders = TodoReminders()
    let assistants: AssistantAccess
    let thoughts: Thoughts
    /// What the Recordings page shows and is in the middle of.
    let page: RecordingsPage
    let search = RecordingSearch()

    private let ble: PocketBLE
    private let settings: SettingsStore
    private let dictation: DictationController
    private let gestures: GestureController
    private let stillRecording: StillRecording
    private let earlier = EarlierTranscripts()
    private var bag = Set<AnyCancellable>()
    /// The recording a link leads to, until the library is read.
    private var linked: String?
    /// Nil until the key was looked for.
    private var hasKey: Bool?
    private static let gestureKey = "gestureRecordings", thought = "thought"

    init(source: RecordingsStore.Source, ble: PocketBLE, settings: SettingsStore, dictation: DictationController, gestures: GestureController) {
        let store = RecordingsStore(source: source)
        (self.store, self.ble, self.settings, self.dictation, self.gestures) = (store, ble, settings, dictation, gestures)
        page = RecordingsPage(store: store)
        export = NotesExport(file: store.supportFile("export.json"))
        export.recordings = { store.snapshot.recordings.filter { !Clutter.contains($0, dictations: store.records.dictations) } }
        export.isSummarizedElsewhere = { store.records.other(\.summarizes) != nil }
        export.folder = { store.folder }
        assistants = AssistantAccess(store: store, file: store.supportFile("assistants.json"))
        stillRecording = StillRecording(ble: ble, settings: settings, gestures: gestures)

        var work = HexQueue.Hooks()
        work.recordings = { store.snapshot.recordings }
        work.dictations = { store.records.dictations }
        work.isOn = { settings.transcribeWithHex }
        work.isCovered = { store.records.other(\.transcribes) != nil }
        work.isReachable = { dictation.hexState == .ready || dictation.hexState == .needsMicLab }
        work.isHeld = { dictation.phase != .idle }
        work.isResting = { ProcessInfo.processInfo.isLowPowerModeEnabled }
        work.audio = { try await store.audioCopy(of: $0.id) }
        work.transcribe = { @MainActor audio, progress in
            try await HexTranscriber.transcribe(audio, correcting: store.records.corrections, isHeld: { dictation.phase != .idle }, progress: progress)
        }
        work.save = { [page] in store.setTranscript($1, of: $0, source: "hex", model: $2, date: $3, undo: page.undo) }
        let hex = HexQueue(hooks: work)
        self.hex = hex

        var ideas = Thoughts.Hooks()
        ideas.record = { ble.startRecording() }
        ideas.find = { id in store.snapshot.recordings.first { $0.manifest.id == id } }
        ideas.transcribe = { Self.transcribe($0, hex, dictation) }
        ideas.failure = { if case .failed(let why)? = hex.jobs[$0.id] { return why } else { return nil } }
        ideas.remind = { [reminders] in settings.remindsOfThoughts ? await reminders.add(thought: $0, of: $1) : false }
        ideas.tick = { GestureFeedback.play("Tink") }
        ideas.tell = { title, body in Notifications.shared.ask { Notifications.shared.show(Self.thought, title: title, body: body) } }
        ideas.forget = { Notifications.shared.cancel(Self.thought) }
        let thoughts = Thoughts(hooks: ideas)
        self.thoughts = thoughts

        var pocket = PocketDownloads.Hooks()
        pocket.session = { ble.session }
        pocket.isFree = {
            // With gestures on, the next press of the button is for them, also while they are paused.
            ble.status == .connected && dictation.phase == .idle && !(gestures.isActive && ble.mode == .call)
                && !ble.recorder.recording && !ble.recorder.isStarting
        }
        pocket.isOn = { Self.fetches(settings, store) }
        pocket.library = {
            let known = Set(store.snapshot.recordings.map(\.manifest.id)).union(Self.gestureRecordings)
            return .init(known: store.isSettled ? known : nil, deletions: store.records.deletions, dictations: store.records.dictations,
                         wanted: Set(thoughts.waiting), isShared: store.records.other(\.fetches) != nil)
        }
        pocket.download = { file, url, progress in try await ble.download(file, to: url, progress: progress) }
        pocket.listed = { store.addDictations(Self.dictations(in: $0)) }
        pocket.save = { @MainActor audio, manifest in
            hex.fetched(manifest.id)
            try await store.add(audio, manifest)
        }
        downloads = PocketDownloads(hooks: pocket)
        _ = Self.markedSince
        dictation.onTyped = { name in if let day = PocketDownloads.day(of: name) { store.addDictations(["\(day)/\(name)"]) } }
        dictation.onThought = { thoughts.begin() }
    }

    /// `open` shows the Recordings page.
    func start(open: @escaping () -> Void) {
        store.onChange = { [weak self] in self?.libraryChanged() }
        store.connect()
        stillRecording.start(open: open)
        Notifications.shared.onOpen[Self.thought] = { [weak self] in
            if let id = self?.thoughts.latest { self?.open(link: RecordingNote.link(id)) }
            open()
        }
        hex.$jobs.receive(on: RunLoop.main).sink { [weak self] _ in self?.thoughts.changed() }.store(in: &bag)
        assistants.start()
        ble.$status.removeDuplicates().receive(on: RunLoop.main).filter { $0 == .connected }
            .sink { [weak self] _ in self?.downloads.connected() }.store(in: &bag)
        let settled = [settings.$transcribeWithHex.map { _ in }.eraseToAnyPublisher(), settings.$autoDownload.map { _ in }.eraseToAnyPublisher(),
                       dictation.$hexState.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
                       dictation.$phase.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
                       NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).map { _ in }.eraseToAnyPublisher()]
        // Published values change right after they are announced.
        Publishers.MergeMany(settled).receive(on: RunLoop.main).sink { [weak self] in self?.settingsChanged() }.store(in: &bag)
    }

    private func libraryChanged() {
        earlier.move(into: store.snapshot.recordings) { [store] recording, entry in
            store.setTranscript(TranscriptText(lines: TranscriptText.split(entry.text)), of: recording, source: "hex", model: entry.model,
                                date: recording.firstVersion(isAsked: false), undo: nil)
        }
        downloads.changed()
        hex.changed()
        thoughts.changed()
        export.changed()
        followLink()
    }

    private func settingsChanged() {
        describe()
        downloads.changed()
        hex.changed()
    }

    func keyChanged(hasKey: Bool) {
        self.hasKey = hasKey
        describe()
    }

    /// Tells the person's other devices what this Mac takes care of.
    private func describe() {
        if let hasKey { store.describe(transcribes: settings.transcribeWithHex, fetches: hasKey && settings.autoDownload != false, usesPocket: hasKey) }
    }

    // MARK: The recorder

    /// Whether new recordings come by themselves. Until the person decides, they do for someone who has a library already;
    /// a first Pocket may hold hours of recordings, so it's asked for.
    static func fetches(_ settings: SettingsStore, _ store: RecordingsStore) -> Bool? {
        settings.autoDownload ?? (store.snapshot.recordings.isEmpty ? nil : true)
    }

    var status: RecorderStatus {
        let isIdle = dictation.phase == .idle
        let holder = ble.isOverdue ? store.records.other(\.fetches) : nil
        return RecorderStatus(.init(link: ble.status, holder: holder, recorder: ble.recorder, battery: ble.battery, dictatesInto: isIdle ? nil : settings.app.called,
                                    isGesturing: gestures.isListening, receiving: downloads.receiving, waiting: downloads.waiting.count,
                                    isAskingICloud: downloads.isAskingICloud, fetches: Self.fetches(settings, store), problem: downloads.problem))
    }

    /// Every message from the Pocket, after dictation and gestures have seen it.
    func handle(_ event: String) {
        thoughts.handle(event, ble.recorder)
        if event.hasPrefix("MCU&STA&") {
            let stamp = String(event.dropFirst("MCU&STA&".count))
            downloads.started(stamp)
            guard let day = PocketDownloads.day(of: stamp) else { return }
            if gestures.isListening {
                store.addDictations(["\(day)/\(stamp)"])
                Self.gestureRecordings.insert("\(day)/\(stamp)")
            }
        } else if event.hasPrefix("MCU&STO") {
            downloads.stopped()
        } else if event == "DISCONNECTED" {
            downloads.disconnected()
        }
    }

    // MARK: Recordings

    /// Opens a recording from outside its list, such as from the menu bar.
    func show(_ recording: LibraryRecording) {
        search.query = ""
        search.look(in: store.snapshot.recordings)
        page.open(recording.id)
        page.listTarget = recording.id
    }

    /// From a note or a reminder. The library may have to be read first.
    func open(link: String) {
        linked = RecordingNote.id(in: link)
        followLink()
    }

    private func followLink() {
        guard let id = linked else { return }
        if let recording = store.snapshot.recordings.first(where: { $0.manifest.id == id }) { show(recording) }
        else if store.isSettled { store.problem = "This link leads to a recording that isn’t in your library. It may have been deleted." }
        else { return }
        linked = nil
    }

    /// On the person's click. Words that are there already are only replaced once they said so.
    func transcribe(_ recording: LibraryRecording) {
        page.open(recording.id)
        if store.recording(recording.id)?.spoken != nil { page.replacing = recording } else { transcribeNow(recording) }
    }

    func transcribeNow(_ recording: LibraryRecording) { Self.transcribe(recording, hex, dictation) }

    /// Hex is opened if it has to be.
    private static func transcribe(_ recording: LibraryRecording, _ hex: HexQueue, _ dictation: DictationController) {
        if dictation.hexState == .notRunning { HexApp.open() }
        hex.transcribe(recording)
    }

    /// Before the app quits: what is being edited is saved first.
    func finish() {
        page.commit()
        store.finishSaving()
    }

    func isAudioDeleted(_ recording: LibraryRecording) -> Bool { store.records.deletions[recording.manifest.id]?.keepText == true }

    /// Where recordings will be gone from, and where not.
    func deletionNotice(_ items: [LibraryRecording]) -> String {
        let them = items.count == 1 ? "it" : "them", isNear = ble.status == .connected
        let places = ["this Mac"] + (store.isShared ? ["iCloud", "your other devices"] : []) + (isNear ? ["your Pocket"] : [])
        let list = places.count > 1 ? "\(places.dropLast().joined(separator: ", ")) and \(places[places.count - 1])" : places[0]
        return ["This deletes \(them) from \(list).",
                // The recorder deletes its copy once it's connected again.
                hasKey == true && !isNear ? "Your Pocket deletes \(them) the next time it connects." : nil,
                // An app from before 24 December 2026 doesn't know what was deleted elsewhere.
                store.isShared && store.records.others.isEmpty ? "If your iPhone has an older Open Pocket, update it first, or it may bring \(them) back." : nil,
                export.isOn && items.contains(where: \.hasText) ? "Notes in “\(export.records.name)” stay." : nil,
                "You can’t undo this."].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Dictations and gestures

    /// Made while this Mac listened for gestures, hours of contact microphone. They stay on the Pocket.
    private static var gestureRecordings: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: gestureKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue.sorted().suffix(200)), forKey: gestureKey) }
    }

    /// When this Mac began to keep a list of the recordings that were dictations. Since then each is added once it was typed.
    private static let markedSince: Date = {
        let key = "dictationsMarkedSince"
        if let date = UserDefaults.standard.object(forKey: key) as? Date { return date }
        UserDefaults.standard.set(Date(), forKey: key)
        return Date()
    }()

    /// Recordings that began together with a dictation from before that.
    private static func dictations(in files: [RecorderFile]) -> [String] {
        let starts = SettingsStore.earlierDictations.filter { $0 < markedSince }
        return files.filter { file in
            guard let begin = PocketWire.start(of: file.stamp) else { return false }
            return starts.contains { abs($0.timeIntervalSince(begin)) < 5 }
        }.map(\.id)
    }
}
