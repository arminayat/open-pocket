import Foundation

/// Which dictation app is there after an update or a restart, and what keeps dictation from working.
@MainActor
enum SetupChecks {
    static func run() {
        let defaults = UserDefaults.standard
        func forget() { defaults.removePersistentDomain(forName: ProcessInfo.processInfo.processName) }
        forget()
        defer { forget() }

        var settings = SettingsStore()
        check(!settings.app.isChosen && settings.shortcut == nil && settings.app.called == "your dictation app", "a new Mac has none")
        settings.choose(app: .find("wisprflow"))
        settings = SettingsStore()
        check(settings.app.name == "Wispr Flow" && settings.shortcut == nil && settings.style == .hold, "without a hotkey after a restart either")
        settings.shortcut = Shortcut(keyCode: 49, modifiers: 0, display: "Space")
        settings.choose(app: .find("wisprflow"))
        check(SettingsStore().shortcut?.keyCode == 49, "choosing it once more changes nothing")
        settings.choose(app: .find("openwhispr"))
        check(SettingsStore().shortcut == .openWhispr && settings.style == .toggle, "another app has another hotkey")
        settings.choose(app: .hex)
        check(SettingsStore().app.viaHex && SettingsStore().shortcut == nil)
        check(DictationApp.find("an app that is gone") == .none && !DictationApp.all.contains(.none))

        // OpenWhispr used to be chosen from the start, and nothing was saved about it.
        forget()
        defaults.set([[Date().timeIntervalSince1970, Date().timeIntervalSince1970]], forKey: "dictations")
        check(SettingsStore().app.id == "openwhispr" && SettingsStore().shortcut == .openWhispr, "whoever dictated with it goes on")
        defaults.set("superwhisper", forKey: "dictationApp")
        check(SettingsStore().app.id == "superwhisper" && SettingsStore().shortcut == .openWhispr, "with the hotkey that was used")
        forget()
        defaults.set(try? JSONEncoder().encode(Shortcut(keyCode: 49, modifiers: 0, display: "Space")), forKey: "shortcut")
        check(SettingsStore().app.id == "openwhispr" && SettingsStore().shortcut?.keyCode == 49, "or set only its hotkey")

        forget()
        settings = SettingsStore()
        let dictation = DictationController(settings: settings, hooks: .init())
        dictation.hooks.isTrusted = { false }
        check(dictation.blocker()?.what == "No dictation app is chosen yet")
        settings.choose(app: .find("superwhisper"))
        check(dictation.blocker()?.what == "Open Pocket can’t press your hotkey yet")
        dictation.hooks.isTrusted = { true }
        check(dictation.blocker()?.what == "No hotkey is set for Superwhisper yet")
        settings.shortcut = .openWhispr
        check(dictation.blocker() == nil)
        settings.choose(app: .hex)
        dictation.hooks.isTrusted = { false }
        check(dictation.blocker() == nil, "a closed Hex is opened, and it needs no permission")
        dictation.hexState = .needsMicLab
        check(dictation.blocker()?.what == "Hex doesn’t let Open Pocket choose its microphone yet")
    }
}
