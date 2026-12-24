import SwiftUI

/// Setup's Account step: the ways to get the key the Pocket accepts. A key from sign-in or pairing
/// is saved only once the Pocket accepts it (`AppModel.candidate`).
struct KeySetup: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var otherWays = Box(false)
    @StateObject private var keyText = Box("")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your Pocket only answers apps that know its key. Sign in with your Pocket account and Open Pocket works the key out, so the official Pocket app keeps working too.")
            if let c = model.candidate {
                waiting(c)
            } else {
                if let key = model.key {
                    StatusLine(ok: true, text: model.accountLabel.map { "Your Pocket accepted the key for \($0)." }
                               ?? "Key saved in this Mac’s Keychain (\(Keystore.masked(key))).")
                }
                signInButton
            }
            if let e = model.keyError { StatusLine(ok: false, text: e) }
            if model.candidate == nil {
                DisclosureGroup(isExpanded: $otherWays.value) { alternatives } label: {
                    Text("Other ways to add the key").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                }
            }
            Text("Signing in asks Pocket’s account service for your account ID once, to work out the key. Open Pocket doesn’t read your recordings there or keep your sign-in.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
        }
    }

    @ViewBuilder
    private var signInButton: some View {
        let title = model.signingIn ? "Waiting for the browser…" : model.key == nil ? "Sign in to Pocket" : "Sign in with another account"
        if model.key == nil {
            Button(title) { model.signIn() }.buttonStyle(PrimaryButtonStyle()).disabled(model.signingIn)
        } else {
            Button(title) { model.signIn() }.buttonStyle(SecondaryButtonStyle()).disabled(model.signingIn)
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
        case .account(let label): return "Signed in as \(label). Trying your account’s key on the Pocket…"
        case .pairing: return "Pairing the Pocket with a new key…"
        case .iCloud: return "Trying the key from iCloud Keychain…"
        case .typed: return "Trying the new key on your Pocket…"
        }
    }

    private var alternatives: some View {
        VStack(alignment: .leading, spacing: 14) {
            option("Pair a reset Pocket",
                   "No account needed. Reset the Pocket first: triple-click the side button (the light blinks red), then hold it until the red blinking stops and the light pulses blue. Afterwards the official Pocket app can’t connect until it’s paired there again.") {
                Button("Pair my Pocket") { model.pairResetPocket() }
                    .buttonStyle(SecondaryButtonStyle(compact: true)).disabled(model.signingIn)
            }
            option("Already have a key?",
                   "From Open Pocket on iPhone (Settings › Open Pocket for Mac › Copy key) or another Mac."
                   + (Distribution.appStore ? " With iCloud Keychain on, a key set up on your iPhone or another Mac shows up here by itself." : "")) {
                VStack(alignment: .leading, spacing: 8) {
                    Button("Paste key") { model.pasteKey() }.buttonStyle(SecondaryButtonStyle(compact: true))
                    HStack(spacing: 8) {
                        SecureField("Or type it", text: $keyText.value)
                            .textFieldStyle(.plain).font(.system(size: 14))
                            .padding(.horizontal, 10).frame(width: 220, height: 34)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.controlBorder))
                            .onSubmit(saveTyped)
                        Button("Save key", action: saveTyped)
                            .buttonStyle(SecondaryButtonStyle(compact: true)).disabled(keyText.value.isEmpty)
                    }
                }
            }
        }
        .font(.system(size: 13)).foregroundStyle(Palette.body)
        .padding(.top, 10)
    }

    private func option<Action: View>(_ title: String, _ detail: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(detail)
            action()
        }
    }

    private func saveTyped() {
        guard !keyText.value.isEmpty else { return }
        model.importKey(keyText.value)
        keyText.value = ""
    }
}
