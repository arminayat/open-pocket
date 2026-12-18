import AppKit
import Combine
import Foundation

/// The setup wizard's steps, in order.
enum SetupStep: Int, CaseIterable {
    // The app comes before Accessibility: Hex needs no Accessibility, so that step depends on the choice.
    case welcome, account, connect, mic, app, accessibility, done

    /// The steps with something to do, shown in the wizard's progress bar.
    static let tasks: [SetupStep] = [.account, .connect, .mic, .app, .accessibility]
}

/// Everything the views and the menu-bar icon read.
final class AppModel: ObservableObject {
    let settings = SettingsStore()
    let ble = PocketBLE()
    let dictation: DictationController
    let rules = GestureRuleStore()
    let gestures: GestureController
    /// Not forwarded into this model's changes: playback ticks shouldn't redraw every screen.
    let recordings = RecordingsStore(source: RecordingsStore.launchSource)
    private let handoff: PocketHandoff
    private let batteryWarnings: BatteryWarnings
    private let feedback = GestureFeedback()

    @Published private(set) var key: String?
    /// Why the last typed or pasted key wasn't saved.
    @Published private(set) var keyError: String?
    /// A key from sign-in or pairing that the Pocket hasn't accepted yet. It's saved only once it has.
    @Published private(set) var candidate: Candidate?
    @Published private(set) var signingIn = false
    /// The account whose key the Pocket accepted after sign-in, for this session only; never saved.
    @Published private(set) var accountLabel: String?
    @Published private(set) var accessibility = Hotkey.isTrusted()
    @Published private(set) var micInstalled = PocketMicDriver.isLoaded
    /// The Mac's default input right now, refreshed every 2 seconds.
    @Published private(set) var inputName: String?
    @Published private(set) var inputIsPocketMic = false
    @Published var installError: String?
    @Published var installing = false
    @Published var pane: Pane = .dictate
    @Published var setupStep: SetupStep = .welcome
    @Published var hexError: String?

    var openMainWindow: (() -> Void)?

    /// Fills in sample state for `--snapshot` renders.
    func applyPreview(key: String?, accessibility: Bool, micInstalled: Bool, inputName: String? = "MacBook Pro Microphone",
                      accountLabel: String? = nil) {
        self.key = key
        self.accessibility = accessibility
        self.micInstalled = micInstalled
        self.inputName = inputName
        self.accountLabel = accountLabel
    }

    struct Candidate {
        enum Source { case account(String), pairing, iCloud }
        let key: String
        let source: Source
        let previous: String?
    }

    /// An iCloud Keychain key this Pocket already refused, so it isn't tried again and again.
    private var refusedSynced: String?
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?

    init() {
        dictation = DictationController(settings: settings, ble: ble)
        gestures = GestureController(ble: ble, rules: rules)
        handoff = PocketHandoff(ble: ble, settings: settings)
        batteryWarnings = BatteryWarnings(settings: settings)
        pane = settings.setupDismissed ? .dictate : .setup
        dictation.gesturesActive = { [unowned self] in self.gestures.isActive }
        ble.onEvent = { [unowned self] e in
            self.dictation.handle(event: e)
            self.gestures.handle(event: e)
        }
        ble.onAudio = { [unowned self] d in
            self.dictation.handle(audio: d)
            self.gestures.handle(audio: d)
        }
        gestures.onEvent = { [unowned self] e in
            self.feedback.show(e, sound: self.settings.gestureSound, banner: self.settings.gestureBanner)
        }
        for publisher in [settings.objectWillChange.eraseToAnyPublisher(),
                          ble.objectWillChange.eraseToAnyPublisher(),
                          dictation.objectWillChange.eraseToAnyPublisher(),
                          gestures.objectWillChange.eraseToAnyPublisher(),
                          rules.objectWillChange.eraseToAnyPublisher(),
                          gestures.calibration.objectWillChange.eraseToAnyPublisher()] {
            publisher.receive(on: RunLoop.main).sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        }
        ble.$status.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] in self?.statusChanged($0) }.store(in: &bag)
    }

    func start() {
        // Reading the key can show a Keychain prompt; don't freeze the window while it waits.
        DispatchQueue.global(qos: .userInitiated).async {
            var loaded = Keystore.load()
            // Set up on another Mac or the iPhone: the key arrives through iCloud Keychain.
            if loaded == nil, let synced = SyncedKey.load(), Keystore.save(synced) { loaded = Keystore.load() }
            DispatchQueue.main.async {
                self.key = loaded
                self.ble.start(key: loaded)
                // Someone set up before the wizard existed never needs to see it. Hex counts as chosen
                // even when it isn't running yet.
                let configured = loaded != nil && self.micInstalled && self.accessibilityDone
                    && (self.settings.app.viaHex || self.settings.shortcut != nil)
                if configured && self.pane == .setup && self.setupStep == .welcome { self.closeSetup() }
            }
        }
        handoff.start()
        ble.$battery.removeDuplicates().sink { [weak self] in self?.batteryWarnings.update(level: $0) }.store(in: &bag)
        ble.$status.filter { $0 == .connected }.sink { [weak self] _ in self?.batteryWarnings.connected() }.store(in: &bag)
        refreshChecks()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refreshChecks() }
    }

    func refreshChecks() {
        let a = Hotkey.isTrusted()
        let m = PocketMicDriver.isLoaded
        let input = AudioDevices.defaultInput
        let name = input.flatMap { AudioDevices.name($0) }
        let onMic = input.map(AudioDevices.isPocketMic) ?? false
        if a != accessibility { accessibility = a }
        if m != micInstalled { micInstalled = m }
        if name != inputName { inputName = name }
        if onMic != inputIsPocketMic { inputIsPocketMic = onMic }
        if settings.app.viaHex { refreshHex() }
    }

    func refreshHex() {
        Task { @MainActor in
            let s = await HexControl.state()
            if s != dictation.hexState { dictation.hexState = s }
        }
    }

    /// Turns on Hex's Labs › Pick the microphone from the CLI, on the person's click.
    func enableHexMicLab() {
        Task { @MainActor in
            do { try await HexControl.enableMicLab(); hexError = nil }
            catch { hexError = error.localizedDescription }
            refreshHex()
        }
    }

    // MARK: - Setup

    /// Hex needs no hotkey, so Open Pocket presses no keys for it; Accessibility is then optional,
    /// for gesture actions that press keys.
    var accessibilityDone: Bool { accessibility || settings.app.viaHex }
    var dictationAppDone: Bool { settings.app.viaHex ? dictation.hexState == .ready : settings.shortcut != nil }

    var setupComplete: Bool {
        key != nil && micInstalled && accessibilityDone && dictationAppDone
    }

    func isDone(_ step: SetupStep) -> Bool {
        switch step {
        case .welcome: return true
        case .account: return key != nil
        case .connect: return ble.status == .connected
        case .mic: return micInstalled
        case .accessibility: return accessibilityDone
        case .app: return dictationAppDone
        case .done: return setupComplete
        }
    }

    var setupStepsLeft: Int { SetupStep.tasks.filter { !isDone($0) }.count }

    /// Opens the wizard at the first step still to do.
    func openSetup() {
        setupStep = SetupStep.tasks.first { !isDone($0) } ?? .done
        pane = .setup
    }

    /// Leaves the wizard; it won't open by itself again.
    func closeSetup() {
        settings.setupDismissed = true
        pane = .dictate
    }

    // MARK: - Key and sign-in

    /// Saves a typed or pasted key and connects with it. Failures land in `keyError`.
    @discardableResult
    func importKey(_ text: String, invalid: String = "That doesn't look like a Pocket key.") -> Bool {
        let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Keystore.isValid(candidate) else {
            keyError = invalid
            return false
        }
        guard Keystore.save(candidate) else {
            keyError = "Couldn't save the key in this Mac's Keychain. Try again."
            return false
        }
        keyError = nil
        self.candidate = nil
        accountLabel = nil
        key = Keystore.load()
        ble.reconnect(with: key)
        return true
    }

    /// Signs in to Pocket in the browser and tries the account's key, which the official app pairs with.
    func signIn() {
        guard !signingIn else { return }
        signingIn = true
        keyError = nil
        Task { @MainActor in
            defer { signingIn = false }
            do {
                let account = try await PocketAccount.signIn()
                tryKey(account.key, .account(account.accountLabel))
            } catch is CancellationError {
            } catch {
                keyError = error.localizedDescription
            }
        }
    }

    /// Pairs a Pocket that was just hardware-reset: it keeps the first key it's sent.
    func pairResetPocket() { tryKey(Keystore.random(), .pairing) }

    func cancelCandidate() {
        guard let c = candidate else { return }
        candidate = nil
        ble.reconnect(with: c.previous)
    }

    private func tryKey(_ newKey: String, _ source: Candidate.Source) {
        keyError = nil
        candidate = Candidate(key: newKey, source: source, previous: candidate?.previous ?? key)
        ble.reconnect(with: newKey)
    }

    private func statusChanged(_ status: PocketBLE.Status) {
        switch status {
        case .connected:
            if let c = candidate {
                candidate = nil
                guard Keystore.save(c.key) else {
                    keyError = "Your Pocket accepted the key, but this Mac's Keychain didn't save it. Try again."
                    return
                }
                key = Keystore.load()
                if case .account(let label) = c.source { accountLabel = label } else { accountLabel = nil }
            }
            // Share the key that works with the iPhone and other Macs.
            if let k = key {
                DispatchQueue.global(qos: .utility).async { if SyncedKey.load() != k { SyncedKey.save(k) } }
            }
        case .keyRejected:
            if let c = candidate {
                candidate = nil
                ble.reconnect(with: c.previous)
                switch c.source {
                case .pairing:
                    keyError = "This Pocket already has a key, so it can't be paired. Reset it first: triple-click the side button, then hold it until the red blinking stops."
                case .account:
                    keyError = "Your Pocket didn't accept your account's key: it was paired with a different one. Paste that key, or reset the Pocket and pair it."
                case .iCloud:
                    refusedSynced = c.key
                }
            } else if let k = key {
                // Another device may have paired the Pocket again; try the key it shared.
                DispatchQueue.global(qos: .utility).async {
                    guard let synced = SyncedKey.load(), synced != k, synced != self.refusedSynced else { return }
                    DispatchQueue.main.async { if self.candidate == nil { self.tryKey(synced, .iCloud) } }
                }
            }
        default: break
        }
    }

    /// Saves the key on the clipboard, where Universal Clipboard puts what Open Pocket on iPhone
    /// copied, then clears the clipboard so the key doesn't stay there.
    func pasteKey() {
        let pasteboard = NSPasteboard.general
        let copyAgain = "Tap Copy key in Open Pocket on your iPhone, then try again."
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            keyError = "The clipboard is empty. \(copyAgain)"
            return
        }
        if importKey(text, invalid: "The clipboard doesn't hold a Pocket key. \(copyAgain)") {
            pasteboard.clearContents()
        }
    }

    func installMic() {
        installing = true
        installError = nil
        DispatchQueue.main.async {
            self.installError = PocketMicDriver.install()
            self.installing = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refreshChecks() }
        }
    }

    // MARK: - Status

    /// At or under the level that sends the first battery warning.
    var batteryLow: Bool { ble.battery.map { $0 <= BatteryWarnings.lowLevel } ?? false }

    enum IconState { case connected, listening, disconnected, attention }

    var iconState: IconState {
        if dictation.phase != .idle { return .listening }
        if !setupComplete || ble.status == .keyRejected || ble.status == .notAnswering { return .attention }
        if ble.mode == .call && !gestures.isActive { return .attention }
        return ble.status == .connected ? .connected : .disconnected
    }

    var statusLine: String {
        guard ble.status == .connected else { return ble.status.label }
        var parts = [ble.name ?? "Pocket"]
        if let b = ble.battery { parts.append("\(b)%") }
        parts.append(ble.mode == .call ? "Call mode" : "Normal")
        return parts.joined(separator: " · ")
    }
}
