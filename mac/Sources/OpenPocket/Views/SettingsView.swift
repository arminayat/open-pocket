import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    @StateObject private var showMicHelp = Box(false)

    private var keyDetail: String {
        if let e = model.keyError { return e }
        if model.candidate != nil { return "Trying the new key on your Pocket…" }
        guard let key = model.key else { return "No key yet. Sign in to find it." }
        return [Keystore.masked(key), model.accountLabel].compactMap { $0 }.joined(separator: " · ") + " · in this Mac's Keychain"
    }

    private var keyMenuLabel: String {
        if model.signingIn { return "Waiting for browser…" }
        if model.candidate != nil { return "Trying key…" }
        return model.key == nil ? "Add key" : "Change key"
    }

    var body: some View {
        Page(maxWidth: 820) {
            PageHeader(title: "Settings")

            RowGroup(title: "Recorder") {
                HStack(alignment: .top, spacing: 14) {
                    PocketDeviceView(finish: Finish(deviceName: model.ble.name), connected: model.ble.status == .connected)
                        .frame(width: 56)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Chip(text: model.ble.status.label, tone: model.ble.status == .connected ? .green : .grey)
                            Spacer()
                            if model.ble.released {
                                Button("Connect") { model.ble.resume() }.buttonStyle(SecondaryButtonStyle(compact: true))
                            } else {
                                Button("Release for iPhone") { model.ble.release() }
                                    .buttonStyle(SecondaryButtonStyle(compact: true)).disabled(model.key == nil)
                                Button("Reconnect") { model.ble.reconnect(with: model.key) }
                                    .buttonStyle(SecondaryButtonStyle(compact: true))
                            }
                        }
                        Text(model.ble.name ?? "Pocket").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text([model.ble.battery.map { "\($0)%" }, model.ble.firmware.map { "firmware \($0)" }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13)).foregroundStyle(model.batteryLow ? Palette.warn : Palette.muted)
                    }
                }
                .padding(14)
                Rectangle().fill(Palette.divider).frame(height: 1)
                Row(title: "Key", detail: keyDetail) {
                    Menu {
                        Button("Sign in to Pocket") { model.signIn() }
                        Button("Paste key") { model.pasteKey() }
                        Button("Pair a reset Pocket or type a key…") { model.openSetup(); model.setupStep = .account }
                    } label: {
                        SelectBox(text: keyMenuLabel, width: 170)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .disabled(model.signingIn || model.candidate != nil)
                }
                Row(title: "Release when this Mac locks", detail: "Lets Open Pocket on iPhone connect while you're away. Reconnects when you unlock.") {
                    Switch(isOn: Binding(get: { model.settings.releaseOnLock }, set: { model.settings.releaseOnLock = $0 }),
                           label: "Release when this Mac locks")
                }
                Row(title: "Low battery warning", detail: "A notification when the Pocket reaches 20% and 10%.", showDivider: false) {
                    Switch(isOn: Binding(get: { model.settings.batteryWarnings }, set: { model.settings.batteryWarnings = $0 }),
                           label: "Low battery warning")
                }
            }

            MicrophoneSettings()

            RowGroup(title: "Dictation") {
                Row(title: "Dictation app", detail: "Transcribes your voice. Open Pocket only hands it the audio.") {
                    DictationAppMenu()
                }
                if model.settings.app.viaHex {
                    Row(title: "Hex", detail: "Open Pocket asks Hex to dictate from Pocket Mic for each press. Your Hex microphone and shortcut stay as they are.") {
                        HexSetup().frame(maxWidth: 300, alignment: .trailing)
                    }
                } else {
                    Row(title: "Its hotkey", detail: "Same as in \(model.settings.app.name). Click, then press the shortcut or tap either Option key.") {
                        ShortcutRecorder(shortcut: Binding(get: { model.settings.shortcut }, set: { model.settings.shortcut = $0 }))
                    }
                    Row(title: "Hotkey style", detail: "Your Pocket presses stay the same either way.") {
                        Segmented(selection: Binding(get: { model.settings.style }, set: { model.settings.style = $0 }),
                                  options: HotkeyStyle.allCases.map { ($0, $0.label) })
                    }
                }
                Row(title: "Reduce boominess", detail: "Cuts low rumble when the Pocket is close to your mouth.") {
                    Switch(isOn: Binding(get: { model.settings.reduceBoom }, set: { model.settings.reduceBoom = $0 }), label: "Reduce boominess")
                }
                Row(title: "Pause dictation", detail: "Side-button presses just record on the Pocket.", showDivider: false) {
                    Switch(isOn: Binding(get: { model.settings.paused }, set: { model.settings.paused = $0 }), label: "Pause dictation")
                }
            }

            RowGroup(title: "Gestures") {
                Row(title: "Sound when a gesture runs", detail: "A quiet tick, or a low tone when an action fails.") {
                    Switch(isOn: Binding(get: { model.settings.gestureSound }, set: { model.settings.gestureSound = $0 }),
                           label: "Sound when a gesture runs")
                }
                Row(title: "Show what ran", detail: "A short label at the top of the screen.") {
                    Switch(isOn: Binding(get: { model.settings.gestureBanner }, set: { model.settings.gestureBanner = $0 }),
                           label: "Show what ran")
                }
                Row(title: "Actions and presets", detail: "Media, slides and meeting controls, or your own, per app.", showDivider: false) {
                    Button("Open") { model.pane = .gestureActions }.buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }

            RowGroup(title: "Recordings") {
                Row(title: "From your iPhone", detail: model.recordings.available
                    ? "Read only, from iCloud Drive › Open Pocket. Turn on iCloud sync in Open Pocket on your iPhone."
                    : "This download can't open Open Pocket's iCloud folder; the TestFlight build can.", showDivider: false) {
                    if model.recordings.available {
                        Button("Open") { model.pane = .recordings }.buttonStyle(SecondaryButtonStyle(compact: true))
                    } else {
                        Text("TestFlight only").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.faint)
                    }
                }
            }

            RowGroup(title: "General") {
                Row(title: "Open at login", detail: model.settings.loginError ?? "Starts in the menu bar with the window closed.") {
                    Switch(isOn: Binding(get: { model.settings.openAtLogin }, set: { model.settings.setOpenAtLogin($0) }), label: "Open at login")
                }
                Row(title: "Show in the Dock", detail: "The menu-bar icon always opens this window.") {
                    Switch(isOn: Binding(get: { model.settings.showInDock }, set: { model.settings.showInDock = $0 }), label: "Show in the Dock")
                }
                Row(title: "Pocket Mic", detail: model.micInstalled
                    ? "Virtual microphone · ready" + (PocketMicDriver.installedVersion.map { " · \($0)" } ?? "")
                    : "Virtual microphone · not detected") {
                    if Distribution.appStore {
                        Button("Setup help") { showMicHelp.value = true }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                            .sheet(isPresented: $showMicHelp.value) {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Pocket Mic").font(Typeface.serif(26))
                                    PocketMicSetup()
                                    HStack {
                                        Spacer()
                                        Button("Done") { showMicHelp.value = false }.keyboardShortcut(.defaultAction)
                                    }
                                }
                                .padding(24).frame(width: 560)
                            }
                    } else {
                        Button(model.micInstalled ? "Reinstall" : "Install") { model.installMic() }
                            .buttonStyle(SecondaryButtonStyle(compact: true)).disabled(model.installing)
                    }
                }
                Row(title: "Accessibility", detail: model.accessibility ? "Allowed. Needed to press the dictation app's hotkey." : "Needed to press the dictation app's hotkey.", showDivider: false) {
                    if model.accessibility {
                        Text("Allowed").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.chipGreenText)
                    } else {
                        Button("Open System Settings") { Hotkey.openAccessibilitySettings() }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                }
            }

            Button("Run setup again") { model.openSetup() }
                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link).padding(.horizontal, 4)

            Text("Open Pocket for Mac 0.1.0 · unofficial, not affiliated with the maker of Pocket")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
        }
    }
}
