import SwiftUI

/// Settings › Microphone: whether Open Pocket switches the Mac's input to Pocket Mic while you
/// dictate, where it goes afterwards, and what the input is right now.
struct MicrophoneSettings: View {
    @EnvironmentObject private var model: AppModel

    private var settings: SettingsStore { model.settings }
    /// Pocket Mic is the input between dictations, which switching never leaves behind.
    private var leftOnPocketMic: Bool { settings.switchInput && model.inputIsPocketMic && model.dictation.phase == .idle }

    var body: some View {
        RowGroup(title: "Microphone") {
            if settings.app.viaHex {
                Row(title: "Switch to Pocket Mic while dictating",
                    detail: "Not needed with Hex: Hex records each Pocket dictation from Pocket Mic, and the Mac's input stays as it is.") {
                    Text("Hex does it").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.chipGreenText)
                }
            } else {
                Row(title: "Switch to Pocket Mic while dictating",
                    detail: settings.switchInput
                        ? "Keep your dictation app's microphone on System default. The Pocket's button switches the Mac's input to Pocket Mic, and finishing switches it back."
                        : "Off: choose Pocket Mic as the microphone in your dictation app.") {
                    Switch(isOn: Binding(get: { settings.switchInput }, set: { settings.switchInput = $0 }),
                           label: "Switch to Pocket Mic while dictating")
                }
                if settings.switchInput {
                    Row(title: "Then switch back to",
                        detail: "When the chosen mic isn't connected: the one you used before, then the built-in mic.") {
                        returnMenu
                    }
                }
            }
            Row(title: "Mac input now", detail: leftOnPocketMic
                ? "Still on Pocket Mic, so other apps hear silence."
                : "Changes in System Settings › Sound show up here.", showDivider: false) {
                if leftOnPocketMic {
                    Button("Switch back") {
                        InputSwitch.release(choice: settings.returnInputUID)
                        model.refreshChecks()
                    }
                    .buttonStyle(SecondaryButtonStyle(compact: true))
                } else {
                    Text(model.inputName ?? "No input")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.inputIsPocketMic ? Palette.orangeText : Palette.ink)
                }
            }
        }
    }

    private var returnMenu: some View {
        let inputs: [(uid: String, name: String)] = AudioDevices.inputs().compactMap { id in
            AudioDevices.uid(id).map { ($0, AudioDevices.name(id) ?? $0) }
        }
        let chosen = settings.returnInputUID
        let label = chosen.map { uid in inputs.first { $0.uid == uid }?.name ?? "A mic that isn't connected" }
            ?? "The mic you used before"
        return Menu {
            Button("The mic you used before") { settings.returnInputUID = nil }
            Divider()
            ForEach(inputs, id: \.uid) { input in
                Button(input.name) { settings.returnInputUID = input.uid }
            }
        } label: {
            SelectBox(text: label, width: 240)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Switch back to, \(label)")
    }
}
