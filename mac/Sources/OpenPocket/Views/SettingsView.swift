import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    @StateObject private var showMicHelp = Box(false)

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
                            Button("Paste new key") { model.pasteKey() }
                                .buttonStyle(SecondaryButtonStyle(compact: true))
                                .help("Copy the key in Open Pocket on your iPhone (Settings › Open Pocket for Mac), then click here.")
                            Button("Reconnect") { model.ble.reconnect(with: model.key) }
                                .buttonStyle(SecondaryButtonStyle(compact: true))
                        }
                        Text(model.ble.name ?? "Pocket").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text([model.ble.battery.map { "\($0)%" }, model.ble.firmware.map { "firmware \($0)" },
                              model.key.map { "key \(Keystore.masked($0))" }].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        if let e = model.keyError {
                            Text(e).font(.system(size: 13)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(14)
            }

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
                    Row(title: "Its microphone", detail: "Set to System default. Open Pocket swaps in Pocket Mic while you talk.") {
                        Text("System default").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.chipGreenText)
                    }
                }
                Row(title: "Reduce boominess", detail: "Cuts low rumble when the Pocket is close to your mouth.") {
                    Switch(isOn: Binding(get: { model.settings.reduceBoom }, set: { model.settings.reduceBoom = $0 }), label: "Reduce boominess")
                }
                Row(title: "Pause dictation", detail: "Side-button presses just record on the Pocket.", showDivider: false) {
                    Switch(isOn: Binding(get: { model.settings.paused }, set: { model.settings.paused = $0 }), label: "Pause dictation")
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

            Text("Open Pocket for Mac 0.1.0 · unofficial, not affiliated with the maker of Pocket")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
        }
    }
}
