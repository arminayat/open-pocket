import SwiftUI

/// Setup's first step: three ways to get the key the Pocket accepts. Also shown when the Pocket
/// rejects the saved key.
struct KeySetup: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var keyText = Box("")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let c = model.candidate {
                waiting(c)
            } else {
                option("Sign in to Pocket",
                       "Uses your Pocket account's key, so the official Pocket app keeps working. Opens your browser.") {
                    Button(model.signingIn ? "Waiting for the browser…" : "Sign in to Pocket") { model.signIn() }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.signingIn)
                }
                Divider()
                option("Pair a reset Pocket",
                       "No account needed. Reset the Pocket first: triple-click the side button (the light blinks red), then hold it until the red blinking stops and the light pulses blue. Afterwards the official Pocket app can't connect until it's paired there again.") {
                    Button("Pair my Pocket") { model.pairResetPocket() }
                        .buttonStyle(SecondaryButtonStyle()).disabled(model.signingIn)
                }
                Divider()
                option("Already have a key?",
                       "From Open Pocket on iPhone (Settings › Open Pocket for Mac › Copy key) or another Mac. With iCloud Keychain on, a key set up on your iPhone or another Mac shows up here by itself.") {
                    HStack(spacing: 10) {
                        Button("Paste key") { model.pasteKey() }
                            .buttonStyle(SecondaryButtonStyle())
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
                }
            }
            if let e = model.keyError { Text(e).foregroundStyle(Palette.warn) }
        }
    }

    private func waiting(_ c: AppModel.Candidate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(waitingTitle(c)).fontWeight(.semibold).foregroundStyle(Palette.ink)
            }
            Text("\(model.ble.status.label). Keep the Pocket nearby and awake, and close the official Pocket app.")
            Button("Cancel") { model.cancelCandidate() }.buttonStyle(SecondaryButtonStyle(compact: true))
        }
    }

    private func waitingTitle(_ c: AppModel.Candidate) -> String {
        switch c.source {
        case .account(let label): return "Signed in as \(label). Trying your account's key on the Pocket…"
        case .pairing: return "Pairing the Pocket with a new key…"
        case .iCloud: return "Trying the key from iCloud Keychain…"
        }
    }

    private func option<Action: View>(_ title: String, _ detail: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).fontWeight(.semibold).foregroundStyle(Palette.ink)
            Text(detail).font(.system(size: 13)).foregroundStyle(Palette.muted)
            action()
        }
    }

    private func saveTyped() {
        guard !keyText.value.isEmpty else { return }
        model.importKey(keyText.value)
        keyText.value = ""
    }
}
