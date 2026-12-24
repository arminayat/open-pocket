import AppKit
import Foundation
import ServiceManagement

struct DictationApp: Identifiable, Hashable {
    let id: String
    let name: String
    let shortcut: Shortcut?
    let style: HotkeyStyle

    /// Driven through its local API (`HexControl`): no hotkey, no input switch.
    static let hex = DictationApp(id: "hex", name: "Hex", shortcut: nil, style: .toggle)
    /// Until the person chooses one.
    static let none = DictationApp(id: "none", name: "Choose an app", shortcut: nil, style: .toggle)
    static let all: [DictationApp] = [
        hex,
        DictationApp(id: "openwhispr", name: "OpenWhispr", shortcut: .openWhispr, style: .toggle),
        DictationApp(id: "wisprflow", name: "Wispr Flow", shortcut: nil, style: .hold),
        DictationApp(id: "superwhisper", name: "Superwhisper", shortcut: nil, style: .toggle),
        DictationApp(id: "other", name: "Other app", shortcut: nil, style: .toggle),
    ]

    var viaHex: Bool { self == .hex }
    var isChosen: Bool { self != .none }
    /// Its name in a sentence.
    var called: String { [Self.none.id, "other"].contains(id) ? "your dictation app" : name }

    static func find(_ id: String) -> DictationApp { all.first { $0.id == id } ?? none }

    static func == (a: DictationApp, b: DictationApp) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

final class SettingsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var appID: String { didSet { defaults.set(appID, forKey: "dictationApp") } }
    @Published var shortcut: Shortcut? { didSet { saveShortcut() } }
    @Published var style: HotkeyStyle { didSet { defaults.set(style.rawValue, forKey: "hotkeyStyle") } }
    @Published var reduceBoom: Bool { didSet { defaults.set(reduceBoom, forKey: "reduceBoom") } }
    /// The app that gets the text wherever the person is; nil for the one in front.
    @Published var dictatesInto: MacApp? { didSet { defaults.set(dictatesInto.flatMap { try? JSONEncoder().encode($0) }, forKey: "dictatesInto") } }
    /// A press of the Pocket's button right after a dictation sends it.
    @Published var pressAgainSends: Bool { didSet { defaults.set(pressAgainSends, forKey: "pressAgainSends") } }
    /// Two quick presses record a thought instead of dictating.
    @Published var savesThoughts: Bool { didSet { defaults.set(savesThoughts, forKey: "savesThoughts") } }
    /// Thoughts become reminders too.
    @Published var remindsOfThoughts: Bool { didSet { defaults.set(remindsOfThoughts, forKey: "remindsOfThoughts") } }
    /// The person doesn't want Hex to be asked directly.
    @Published var hexHintDismissed: Bool { didSet { defaults.set(hexHintDismissed, forKey: "hexHintDismissed") } }
    /// Hex could take dictations when it last answered. Until it is open again that counts.
    @Published var hexWasReady: Bool { didSet { defaults.set(hexWasReady, forKey: "hexWasReady") } }
    @Published var paused: Bool { didSet { defaults.set(paused, forKey: "paused") } }
    /// No dictation at all: the Pocket's button always records, and setup is done once the Pocket is connected.
    @Published var recordingsOnly: Bool { didSet { defaults.set(recordingsOnly, forKey: "recordingsOnly") } }
    @Published var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock"); applyDockPolicy() } }
    @Published private(set) var openAtLogin: Bool = SMAppService.mainApp.status == .enabled
    /// Switch the Mac's input to Pocket Mic while dictating, then back.
    @Published var switchInput: Bool { didSet { defaults.set(switchInput, forKey: "switchInput") } }
    /// The input to go back to after dictating; nil means whichever was in use before.
    @Published var returnInputUID: String? { didSet { defaults.set(returnInputUID, forKey: "returnInputUID") } }
    @Published var gestureSound: Bool { didSet { defaults.set(gestureSound, forKey: "gestureSound") } }
    @Published var gestureBanner: Bool { didSet { defaults.set(gestureBanner, forKey: "gestureBanner") } }
    /// Let go of the Pocket while this Mac is locked or asleep, so the iPhone can connect.
    @Published var releaseOnLock: Bool { didSet { defaults.set(releaseOnLock, forKey: "releaseOnLock") } }
    @Published var batteryWarnings: Bool { didSet { defaults.set(batteryWarnings, forKey: "batteryWarnings") } }
    /// Hours a recording may run before Open Pocket asks about it; 0 is never.
    @Published var askAfterHours: Int { didSet { defaults.set(askAfterHours, forKey: "askAfterHours") } }
    /// Fetch new recordings from the Pocket; nil while the person hasn't decided.
    @Published var autoDownload: Bool? { didSet { defaults.set(autoDownload, forKey: "autoDownload") } }
    /// Every recording gets a transcript from Hex.
    @Published var transcribeWithHex: Bool { didSet { defaults.set(transcribeWithHex, forKey: "transcribeWithHex") } }
    /// The setup wizard was finished or closed; it no longer opens by itself.
    @Published var setupDismissed: Bool { didSet { defaults.set(setupDismissed, forKey: "setupDismissed") } }
    @Published var loginError: String?

    var app: DictationApp { DictationApp.find(appID) }

    /// When the dictations began that builds up to 24 December 2026 noted. Which recordings were dictations is known by name since then.
    static var earlierDictations: [Date] {
        (UserDefaults.standard.array(forKey: "dictations") as? [[Double]] ?? []).compactMap { $0.first.map(Date.init(timeIntervalSince1970:)) }
    }

    init() {
        let d = UserDefaults.standard
        // OpenWhispr and its hotkey used to be there from the start. Whoever dictated or set a hotkey that way keeps them.
        let savedShortcut = d.data(forKey: "shortcut"), usedDefaults = savedShortcut != nil || !Self.earlierDictations.isEmpty
        appID = d.string(forKey: "dictationApp") ?? (usedDefaults ? "openwhispr" : DictationApp.none.id)
        style = HotkeyStyle(rawValue: d.string(forKey: "hotkeyStyle") ?? "") ?? .toggle
        reduceBoom = d.object(forKey: "reduceBoom") as? Bool ?? true
        dictatesInto = d.data(forKey: "dictatesInto").flatMap { try? JSONDecoder().decode(MacApp.self, from: $0) }
        pressAgainSends = d.bool(forKey: "pressAgainSends")
        savesThoughts = d.bool(forKey: "savesThoughts")
        remindsOfThoughts = d.bool(forKey: "remindsOfThoughts")
        hexHintDismissed = d.bool(forKey: "hexHintDismissed")
        hexWasReady = d.bool(forKey: "hexWasReady")
        paused = d.bool(forKey: "paused")
        recordingsOnly = d.bool(forKey: "recordingsOnly")
        showInDock = d.object(forKey: "showInDock") as? Bool ?? true
        switchInput = d.object(forKey: "switchInput") as? Bool ?? true
        returnInputUID = d.string(forKey: "returnInputUID")
        gestureSound = d.object(forKey: "gestureSound") as? Bool ?? true
        gestureBanner = d.object(forKey: "gestureBanner") as? Bool ?? true
        releaseOnLock = d.object(forKey: "releaseOnLock") as? Bool ?? true
        batteryWarnings = d.object(forKey: "batteryWarnings") as? Bool ?? true
        askAfterHours = d.object(forKey: "askAfterHours") as? Int ?? 2
        autoDownload = d.object(forKey: "autoDownload") as? Bool
        transcribeWithHex = d.bool(forKey: "transcribeWithHex")
        setupDismissed = d.bool(forKey: "setupDismissed")
        if let savedShortcut { shortcut = try? JSONDecoder().decode(Shortcut.self, from: savedShortcut) }
        else { shortcut = usedDefaults ? .openWhispr : nil }
    }

    /// Another app has another hotkey, so the one that was set doesn't stay.
    func choose(app: DictationApp) {
        guard app.id != appID else { return }
        appID = app.id
        shortcut = app.shortcut
        style = app.style
    }

    /// "None" is saved too, as nothing: otherwise the next start would bring OpenWhispr's back.
    private func saveShortcut() {
        defaults.set(shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "shortcut")
    }

    func applyDockPolicy() {
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}
