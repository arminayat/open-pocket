import AppKit
import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var model: AppModel

    private var done: [Bool] {
        [model.key != nil, model.ble.status == .connected, model.micInstalled, model.accessibilityDone, model.dictationAppDone]
    }
    private var current: Int { done.firstIndex(of: false) ?? done.count }

    var body: some View {
        Page(maxWidth: 860) {
            PageHeader(title: "Set up your Pocket",
                       subtitle: "Once per Mac; your dictation app keeps its own setup. No iPhone needed.")

            VStack(alignment: .leading, spacing: 0) {
                step(0, "Get your Pocket's key",
                     detail: model.key.map { "In this Mac's Keychain (\(Keystore.masked($0)))." } ?? "Sign in to Pocket, pair a reset Pocket, or paste a key.") {
                    KeySetup()
                }
                step(1, "Find and connect", detail: connectDetail) {
                    Text(connectDetail)
                    if model.ble.status == .keyRejected { KeySetup() }
                }
                step(2, "Install Pocket Mic",
                     detail: "The virtual microphone your dictation app listens to. Installed\(PocketMicDriver.installedVersion.map { ", version \($0)" } ?? "").") {
                    PocketMicSetup()
                    if let e = model.installError { Text(e).foregroundStyle(Palette.warn) }
                }
                step(3, "Allow Accessibility", detail: model.accessibility || !model.settings.app.viaHex
                     ? "Allowed. Open Pocket can press your dictation app's hotkey."
                     : "Not needed for Hex: Open Pocket asks Hex directly.") {
                    Text("Open Pocket presses your dictation app's hotkey for you, which macOS only allows with Accessibility. Turn on OpenPocket in the list that opens (called Device Control and Data Access on macOS 27).")
                    Button("Open System Settings") { Hotkey.openAccessibilitySettings() }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("Already on and this step doesn't tick? Select OpenPocket, click −, then click Open System Settings again and turn it back on.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                step(4, "Choose your dictation app",
                     detail: model.settings.app.viaHex ? "Hex, through its local API." : "OpenWhispr, Wispr Flow, Superwhisper, Hex or another app with a hotkey.") {
                    DictationAppSettings()
                }
            }

            Card(padding: 18) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("OPTIONAL").font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(Palette.muted)
                        Text("Recordings from your iPhone").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("Turn on iCloud sync in Open Pocket on your iPhone to see its recordings, transcripts and notes here too.")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if model.recordings.available {
                        Button("Open Recordings") { model.pane = .recordings }.buttonStyle(SecondaryButtonStyle(compact: true))
                    } else {
                        Text("TestFlight build only").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.faint)
                    }
                }
            }
        }
    }

    private var connectDetail: String {
        switch model.ble.status {
        case .connected:
            return "\(model.ble.name ?? "Pocket") accepted the key\(model.ble.battery.map { " · \($0)%" } ?? "")\(model.ble.firmware.map { " · firmware \($0)" } ?? "")."
        case .keyRejected: return "The Pocket rejected this key: it's paired with a different one. Sign in with the account it was paired with, paste its key, or reset the Pocket and pair it."
        case .noKey: return "Waiting for the key."
        default: return "\(model.ble.status.label). Keep the Pocket nearby and awake. It connects to one device at a time, so close the official Pocket app and disconnect it in Open Pocket on your iPhone (⋯ › Disconnect)."
        }
    }

    @ViewBuilder
    private func step<Content: View>(_ i: Int, _ title: String, detail: String?, @ViewBuilder content: () -> Content) -> some View {
        let isDone = done[i]
        let isCurrent = i == current
        let isLast = i == done.count - 1
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                ZStack {
                    if isDone {
                        Circle().fill(Palette.green)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                    } else if isCurrent {
                        Circle().fill(Palette.ink)
                        Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.background)
                    } else {
                        Circle().strokeBorder(Palette.faint, lineWidth: 1.5)
                        Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.muted)
                    }
                }
                .frame(width: 28, height: 28)
                if !isLast {
                    Rectangle().fill(isDone ? Palette.green : Palette.border).frame(width: 2).frame(minHeight: 16, maxHeight: .infinity)
                }
            }
            Group {
                if isCurrent {
                    Card(padding: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title).font(Typeface.serif(24)).foregroundStyle(Palette.ink)
                            content().font(.system(size: 14)).foregroundStyle(Palette.body).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, isLast ? 0 : 22)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                        if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(isDone ? Palette.muted : Palette.body) }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, isLast ? 0 : 18)
                    .opacity(isDone ? 1 : 0.5)
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(i + 1), \(title), \(isDone ? "done" : isCurrent ? "current" : "upcoming")")
    }
}

/// Dictation app, hotkey and hotkey style. Used in Setup and Settings.
struct DictationAppSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.settings.app.viaHex {
                DictationAppMenu()
                HexSetup()
            } else {
                HStack(spacing: 10) { DictationAppMenu(); ShortcutRecorder(shortcut: shortcut) }
                Segmented(selection: style, options: HotkeyStyle.allCases.map { ($0, $0.label) })
                Text("Set the app's microphone to System default. Open Pocket swaps in Pocket Mic while you talk.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
        }
        .onAppear { if model.settings.app.viaHex { model.refreshHex() } }
        .onChange(of: model.settings.appID) { _, _ in if model.settings.app.viaHex { model.refreshHex() } }
    }

    private var shortcut: Binding<Shortcut?> {
        Binding(get: { model.settings.shortcut }, set: { model.settings.shortcut = $0 })
    }
    private var style: Binding<HotkeyStyle> {
        Binding(get: { model.settings.style }, set: { model.settings.style = $0 })
    }
}

/// Hex is asked to dictate from Pocket Mic through its local API; its own microphone setting stays.
struct HexSetup: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch model.dictation.hexState {
            case .notRunning:
                Text("Open Hex. Open Pocket talks to it on this Mac only; nothing is sent anywhere.")
                Button("Check again") { model.refreshHex() }.buttonStyle(SecondaryButtonStyle(compact: true))
            case .needsMicLab:
                Text("Hex records each Pocket dictation from Pocket Mic without changing your Hex microphone. That needs Hex's Labs › Pick the microphone from the CLI.")
                Button("Turn it on in Hex") { model.enableHexMicLab() }.buttonStyle(PrimaryButtonStyle())
            case .ready:
                Label("Hex is ready. Press the Pocket's button to dictate; Hex pastes the text as usual.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.chipGreenText)
            }
            if let e = model.hexError { Text(e).foregroundStyle(Palette.warn) }
        }
        .font(.system(size: 13))
    }

}
