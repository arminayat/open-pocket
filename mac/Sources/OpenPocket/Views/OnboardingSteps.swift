import AppKit
import SwiftUI

/// What each setup step says, and the controls it needs.
struct OnboardingStepContent: View {
    @EnvironmentObject private var model: AppModel
    let step: SetupStep

    /// Open Pocket's public TestFlight beta. The same link installs the iPhone and the Mac build.
    static let betaLink = "https://testflight.apple.com/join/qkq1GB2v"

    static func shortTitle(_ step: SetupStep) -> String {
        switch step {
        case .welcome: return "Welcome"
        case .account: return "Account"
        case .connect: return "Connect"
        case .mic: return "Pocket Mic"
        case .accessibility: return "Accessibility"
        case .app: return "Dictation app"
        case .done: return "Done"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(eyebrow).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(Palette.muted)
            Text(title).font(Typeface.serif(38)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            details
        }
        .font(.system(size: 14)).foregroundStyle(Palette.body).lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var eyebrow: String {
        if let i = SetupStep.tasks.firstIndex(of: step) { return "STEP \(i + 1) OF \(SetupStep.tasks.count)" }
        return step == .welcome ? "WELCOME" : model.setupComplete ? "ALL SET" : "ALMOST THERE"
    }

    private var title: String {
        switch step {
        case .welcome: return "Your Pocket, as your Mac's microphone"
        case .account: return "Sign in to Pocket"
        case .connect: return "Connect your Pocket"
        case .mic: return "Install Pocket Mic"
        case .accessibility: return model.settings.app.viaHex ? "Accessibility is optional with Hex" : "Let Open Pocket press your hotkey"
        case .app: return "Choose your dictation app"
        case .done: return model.setupComplete ? "You're set" : "Almost there"
        }
    }

    @ViewBuilder
    private var details: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .account: KeySetup()
        case .connect: ConnectStep()
        case .mic:
            PocketMicSetup()
            if let e = model.installError { Text(e).foregroundStyle(Palette.warn) }
        case .accessibility: AccessibilityStep()
        case .app: DictationAppSettings()
        case .done: DoneStep()
        }
    }
}

/// A green tick or an orange warning with one line of text.
struct StatusLine: View {
    var ok: Bool
    var text: String
    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(ok ? Palette.chipGreenText : Palette.warn)
    }
}

private struct WelcomeStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Press the Pocket's side button, talk, press it again: your dictation app types what you said. Setup takes a few minutes, all on this Mac.")
            VStack(alignment: .leading, spacing: 10) {
                item("person.crop.circle", "Sign in to find your Pocket's key")
                item("dot.radiowaves.left.and.right", "Connect over Bluetooth")
                item("mic", "Install Pocket Mic, a virtual microphone")
                item("text.cursor", "Pick OpenWhispr, Wispr Flow, Superwhisper, Hex or another app")
                item("keyboard", "Let Open Pocket press your app's hotkey (Hex doesn't need it)")
            }
        }
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(Palette.ink).frame(width: 22)
            Text(text).foregroundStyle(Palette.ink)
        }
    }
}

private struct ConnectStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch model.ble.status {
            case .connected:
                StatusLine(ok: true, text: "Connected to \(details).")
                Text("Your Pocket talks to one device at a time. To use it with Open Pocket on iPhone, choose Release Pocket for iPhone in the menu-bar icon's menu. Locking this Mac releases it too.")
            case .noKey:
                Text("Sign in first so Open Pocket knows your Pocket's key.")
                Button("Back to sign-in") { model.setupStep = .account }.buttonStyle(SecondaryButtonStyle())
            case .keyRejected:
                StatusLine(ok: false, text: "Your Pocket didn't accept this key: it's paired with a different one.")
                Text("Sign in with the account it was paired with, paste its key, or reset the Pocket and pair it.")
                Button("Fix the key") { model.setupStep = .account }.buttonStyle(SecondaryButtonStyle())
            case .bluetoothOff:
                Text("Turn on Bluetooth so Open Pocket can find your Pocket.")
                Button("Open Bluetooth settings") { open("x-apple.systempreferences:com.apple.BluetoothSettings") }
                    .buttonStyle(SecondaryButtonStyle())
            case .unauthorized:
                Text("Open Pocket needs Bluetooth permission. Turn it on under Privacy & Security › Bluetooth.")
                Button("Open Privacy & Security") { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") }
                    .buttonStyle(SecondaryButtonStyle())
            case .released:
                Text("You released the Pocket for your iPhone.")
                Button("Connect again") { model.ble.resume() }.buttonStyle(PrimaryButtonStyle())
            case .notAnswering:
                StatusLine(ok: false, text: "Your Pocket isn't answering.")
                Text("Quit the official Pocket app on this Mac and your phone, then give it a moment. Open Pocket keeps trying.")
            default:
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("Looking for your Pocket…").foregroundStyle(Palette.ink)
                }
                Text("Keep it close and awake: press its side button once if it's asleep. It connects to one device at a time, so disconnect it in Open Pocket on iPhone or the Pocket app first.")
            }
        }
    }

    private var details: String {
        let name = (model.ble.name ?? "Pocket").replacingOccurrences(of: #"_[0-9a-fA-F]{6,}$"#, with: "", options: .regularExpression)
        return [name, model.ble.battery.map { "\($0)% battery" }, model.ble.firmware.map { "firmware \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func open(_ link: String) {
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }
}

private struct AccessibilityStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.settings.app.viaHex {
                StatusLine(ok: true, text: "Hex doesn't need this: Open Pocket asks Hex directly.")
                Text("Allow it only if you want gestures to press keys, like next slide, play or pause, or mute in Zoom. You can skip this and allow it later.")
            } else {
                Text("When you press the Pocket's button, Open Pocket presses your dictation app's hotkey for you. macOS only allows that with Accessibility permission.")
            }
            if model.accessibility {
                StatusLine(ok: true, text: "Allowed.")
            } else {
                if model.settings.app.viaHex {
                    Button("Allow for gestures") { Hotkey.openAccessibilitySettings() }.buttonStyle(SecondaryButtonStyle())
                } else {
                    Button("Open System Settings") { Hotkey.openAccessibilitySettings() }.buttonStyle(PrimaryButtonStyle())
                }
                Text("Turn on Open Pocket in the list that opens. On macOS 27 the list is Device Control and Data Access, and the app is listed as OpenPocket.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted)
                if !model.settings.app.viaHex {
                    Text("Already on and this step doesn't tick? Select it, click −, then click Open System Settings again and turn it back on.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
            }
        }
    }
}

private struct DoneStep: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Press the Pocket's side button, talk, and press it again. What you said appears wherever your cursor is.")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(SetupStep.tasks, id: \.self) { task in
                    HStack(spacing: 10) {
                        let done = model.isDone(task)
                        Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(done ? Palette.chipGreenText : Palette.warn)
                        Text(OnboardingStepContent.shortTitle(task)).foregroundStyle(Palette.ink)
                        if !done {
                            Button("Finish") { model.setupStep = task }
                                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link)
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 14) {
                QRCode(text: OnboardingStepContent.betaLink, size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Optional: Open Pocket on iPhone").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Scan to join the beta. With iCloud sync on, its recordings, transcripts and notes show up here too.")
                        .font(.system(size: 13))
                }
            }
        }
    }
}

/// Dictation app, and its hotkey and hotkey style, or Hex's readiness.
struct DictationAppSettings: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.settings.app.viaHex {
                Text("Open Pocket asks Hex to dictate from Pocket Mic for each press, through Hex's local API on this Mac. Hex's own shortcut and microphone stay as they are.")
                DictationAppMenu()
                HexSetup()
            } else {
                Text("Open Pocket starts and stops it with its hotkey. Use the same hotkey as in the app.")
                HStack(spacing: 10) { DictationAppMenu(); ShortcutRecorder(shortcut: shortcut) }
                Segmented(selection: style, options: HotkeyStyle.allCases.map { ($0, $0.label) })
                Text(model.settings.switchInput
                     ? "Keep the app's microphone on System default. Open Pocket switches the Mac's input to Pocket Mic while you talk, then back to \(InputSwitch.returnName(choice: model.settings.returnInputUID))."
                     : "Set the app's microphone to Pocket Mic. Switching is off in Settings › Microphone.")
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
