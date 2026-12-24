import AppKit

/// The menu-bar icon's right-click menu, rebuilt each time it opens so it shows the current state.
enum StatusMenu {
    static func make(model: AppModel, show: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let recorder = model.recordings.status
        menu.addItem(label(model.statusLine))
        if model.batteryLow, let level = model.ble.battery {
            menu.addItem(label("Battery low: \(level)%. Charge your Pocket soon.", symbol: "battery.25"))
        }
        menu.addItem(.separator())

        switch recorder.action {
        case .record: menu.addItem(item("Start recording", symbol: "record.circle") { model.ble.startRecording() })
        case .stop: menu.addItem(item("Stop recording", symbol: "stop.circle") { model.ble.stopRecording() })
        case .setUp: menu.addItem(item("Set up your Pocket…") { model.openSetup(); show() })
        case .turnOnBluetooth: menu.addItem(item("Open Bluetooth settings…") { SystemSettings.bluetooth.open() })
        case .allowBluetooth: menu.addItem(item("Allow Bluetooth…") { SystemSettings.bluetoothAccess.open() })
        case .connect, nil: break // Further down, where the Pocket is released too.
        }

        if recorder.offer != nil {
            let downloads = model.recordings.downloads
            menu.addItem(item("Get \(count(downloads.waiting.count, "recording", "recordings"))", symbol: "arrow.down.circle") { downloads.fetchNow() })
        }

        switch model.dictation.kept?.state {
        case .waiting, .failed: menu.addItem(item("Copy what wasn’t typed", symbol: "exclamationmark.bubble") { model.dictation.copyKept() })
        case .writing: menu.addItem(label("Hex is writing down what wasn’t typed…"))
        case .copied, nil: break
        }
        if let text = lastDictation(model) {
            menu.addItem(item("Copy last dictation", symbol: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            })
        }
        if let recordings = recordingsItem(model, show: show) { menu.addItem(recordings) }

        menu.addItem(.separator())
        menu.addItem(item("Gestures", on: model.gestures.isActive) { model.gestures.setEnabled(!model.gestures.isActive) })
        if model.usesDictation {
            menu.addItem(item("Pause dictation", on: model.settings.paused) { model.settings.paused.toggle() })
            menu.addItem(targetItem(model))
        }
        if model.ble.released {
            menu.addItem(item("Connect to Pocket", symbol: "dot.radiowaves.left.and.right") { model.ble.resume() })
        } else if model.key != nil {
            menu.addItem(item("Release Pocket for iPhone", symbol: "iphone") { model.ble.release() })
        }

        menu.addItem(.separator())
        menu.addItem(item("Show Open Pocket", action: show))
        menu.addItem(item("Settings…", key: ",") {
            model.pane = .settings
            show()
        })
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Open Pocket", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        return menu
    }

    /// The newest dictation's text, when OpenWhispr or Hex kept it.
    private static func lastDictation(_ model: AppModel) -> String? {
        let source = model.settings.app.history
        guard source != .none else { return nil }
        return History.recent(limit: 1, source: source).first?.text
    }

    /// Where the text goes, to change on the way.
    private static func targetItem(_ model: AppModel) -> NSMenuItem {
        let chosen = model.settings.dictatesInto
        let parent = NSMenuItem(title: "Types into \(chosen?.name ?? "the app in front")", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.addItem(item("The app in front", on: chosen == nil) { model.settings.dictatesInto = nil })
        submenu.addItem(.separator())
        let running = MacApp.running
        // The chosen one may be closed; a press opens it.
        let closed = [chosen].compactMap { $0 }.filter { app in !running.contains { $0.bundleID == app.bundleID } }
        for app in closed + running {
            let choice = item(app.name, on: app.bundleID == chosen?.bundleID) { model.settings.dictatesInto = app }
            choice.image = AppIcon.menuImage(app.bundleID)
            submenu.addItem(choice)
        }
        parent.submenu = submenu
        return parent
    }

    private static func recordingsItem(_ model: AppModel, show: @escaping () -> Void) -> NSMenuItem? {
        let open = {
            model.pane = .recordings
            show()
        }
        let recent = Array(model.recordings.store.listed.prefix(5))
        guard !recent.isEmpty else { return item("Open Recordings…", symbol: "waveform", action: open) }
        let parent = NSMenuItem(title: "Recent recordings", action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
        let submenu = NSMenu()
        for recording in recent {
            let when = recording.day.formatted(.dateTime.month(.abbreviated).day())
            submenu.addItem(item("\(recording.title) · \(when) · \(recording.duration)") {
                model.recordings.show(recording)
                open()
            })
        }
        submenu.addItem(.separator())
        submenu.addItem(item("All recordings…", action: open))
        parent.submenu = submenu
        return parent
    }

    private static func label(_ title: String, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    private static func item(_ title: String, on: Bool? = nil, symbol: String? = nil, key: String = "",
                             action: @escaping () -> Void) -> NSMenuItem {
        let handler = MenuHandler(action)
        let item = NSMenuItem(title: title, action: #selector(MenuHandler.fire), keyEquivalent: key)
        item.target = handler
        item.representedObject = handler   // the target is weak; this keeps the handler alive
        if let on { item.state = on ? .on : .off }
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }
}

private final class MenuHandler: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}
