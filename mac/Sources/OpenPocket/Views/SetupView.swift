import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var keyText = Box("")

    /// Open Pocket's public TestFlight beta. The same link installs the iPhone and the Mac build.
    static let betaLink = "https://testflight.apple.com/join/qkq1GB2v"

    private var done: [Bool] {
        [model.key != nil || model.iPhoneReady, model.key != nil, model.ble.status == .connected,
         model.micInstalled, model.accessibility, model.settings.shortcut != nil]
    }
    private var current: Int { done.firstIndex(of: false) ?? done.count }

    var body: some View {
        Page(maxWidth: 860) {
            PageHeader(title: "Set up your Pocket",
                       subtitle: "Start on your iPhone, then finish here. Once per Mac; your dictation app keeps its own setup.")

            VStack(alignment: .leading, spacing: 0) {
                step(0, "Set up Open Pocket on iPhone",
                     detail: model.iPhoneReady ? "Done." : "Not needed: this Mac already has your Pocket's key.") {
                    HStack(alignment: .top, spacing: 20) {
                        QRCode(text: Self.betaLink)
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Open Pocket on iPhone signs in to your Pocket account and finds the key your Pocket accepts. Scan this with your iPhone's camera to join the beta in TestFlight, then follow Set up your recorder in the app's Settings.")
                            Button("My iPhone is connected") { model.iPhoneReady = true }
                                .buttonStyle(PrimaryButtonStyle())
                            Text("Already have the key from pocket key export on another Mac? Continue too.")
                                .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        }
                    }
                }
                step(1, "Paste your Pocket's key",
                     detail: model.key.map { "In this Mac's Keychain (\(Keystore.masked($0)))." } ?? "From Open Pocket on iPhone.") {
                    Text("On your iPhone, open Settings › Open Pocket for Mac in Open Pocket and tap Copy key. With the same Apple Account on both, it's on this Mac's clipboard too.")
                    HStack(spacing: 10) {
                        Button("Paste key") { model.pasteKey() }
                            .buttonStyle(PrimaryButtonStyle())
                        SecureField("Or type it", text: $keyText.value)
                            .textFieldStyle(.plain).font(.system(size: 14))
                            .padding(.horizontal, 10).frame(width: 220, height: 36)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.controlBorder))
                            .onSubmit(saveTyped)
                        Button("Save key", action: saveTyped)
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(keyText.value.isEmpty)
                    }
                    if let e = model.keyError { Text(e).foregroundStyle(Palette.warn) }
                }
                step(2, "Find and connect", detail: connectDetail) {
                    Text(connectDetail)
                    if model.ble.status == .keyRejected {
                        Button("Paste key") { model.pasteKey() }
                            .buttonStyle(SecondaryButtonStyle())
                        if let e = model.keyError { Text(e).foregroundStyle(Palette.warn) }
                    }
                }
                step(3, "Install Pocket Mic",
                     detail: "The virtual microphone your dictation app listens to. Installed\(PocketMicDriver.installedVersion.map { ", version \($0)" } ?? "").") {
                    Text(Distribution.appStore
                         ? "The virtual microphone your dictation app listens to. This version can't install it for you: it shows Pocket Mic and the folder it goes in, you drag it across, then restart your Mac."
                         : "The virtual microphone your dictation app listens to. Installing asks for your password, and sound drops out for a second.")
                    Button(model.installing ? "Installing…" : Distribution.appStore ? "Show Pocket Mic in Finder" : "Install Pocket Mic") { model.installMic() }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.installing)
                    if let e = model.installError { Text(e).foregroundStyle(Palette.warn) }
                }
                step(4, "Allow Accessibility", detail: "Allowed. Open Pocket can press your dictation app's hotkey.") {
                    Text("Open Pocket presses your dictation app's hotkey for you, which macOS only allows with Accessibility. Turn on Open Pocket in the list that opens.")
                    Button("Open System Settings") { Hotkey.openAccessibilitySettings() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                step(5, "Choose your dictation app",
                     detail: "OpenWhispr, Wispr Flow, Superwhisper or another app with a hotkey.") {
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
        case .keyRejected: return "The Pocket rejected this key: it's paired with a different one. Copy the key again in Open Pocket on your iPhone, then paste it here."
        case .noKey: return "Waiting for the key."
        default: return "\(model.ble.status.label). Keep the Pocket nearby and awake. It connects to one device at a time: in Open Pocket on your iPhone, tap ⋯ › Disconnect on the recorder card."
        }
    }

    private func saveTyped() {
        guard !keyText.value.isEmpty else { return }
        model.importKey(keyText.value)
        keyText.value = ""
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
            HStack(spacing: 10) { DictationAppMenu(); ShortcutRecorder(shortcut: shortcut) }
            Segmented(selection: style, options: HotkeyStyle.allCases.map { ($0, $0.label) })
            Text("Set the app's microphone to System default. Open Pocket swaps in Pocket Mic while you talk.")
                .font(.system(size: 13)).foregroundStyle(Palette.muted)
        }
    }

    private var shortcut: Binding<Shortcut?> {
        Binding(get: { model.settings.shortcut }, set: { model.settings.shortcut = $0 })
    }
    private var style: Binding<HotkeyStyle> {
        Binding(get: { model.settings.style }, set: { model.settings.style = $0 })
    }
}
