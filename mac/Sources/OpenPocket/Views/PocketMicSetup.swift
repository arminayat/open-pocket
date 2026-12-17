import AppKit
import SwiftUI

/// The TestFlight app can copy instructions and open Terminal. Only the user or
/// their chosen local agent can run the installer outside the sandbox.
struct PocketMicSetup: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var feedback = Box<String?>(nil)
    @StateObject private var error = Box<String?>(nil)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.micInstalled {
                Label("Pocket Mic is ready for input and output.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.chipGreenText)
                if let command = PocketMicDriver.installerCommand {
                    Text("To check the installation again, paste this prompt into an agent on your Mac.")
                    copyPromptButton(command)
                    status
                }
            } else {
                Text("Pocket Mic sends your voice to your dictation app. Installation needs Mac administrator approval and briefly interrupts audio.")
                if PocketMicDriver.aliasInstalled {
                    Text("There’s a Finder alias where the driver should be. The installer will replace it with a real copy.")
                        .foregroundStyle(Palette.warn)
                }
                if Distribution.appStore {
                    if let command = PocketMicDriver.installerCommand {
                        agentOption(command: command)
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Or use Terminal").fontWeight(.semibold).foregroundStyle(Palette.ink)
                            Text("Paste with ⌘V, press Return, then approve the macOS prompt.")
                            Button("Copy command & open Terminal") { openTerminal(command) }
                                .buttonStyle(SecondaryButtonStyle())
                            DisclosureGroup("View command") {
                                Text(command).textSelection(.enabled).font(.system(size: 12, design: .monospaced))
                                    .fixedSize(horizontal: false, vertical: true)
                            }.font(.system(size: 13)).foregroundStyle(Palette.muted)
                        }
                    } else {
                        Text("This copy is missing the installer. Reinstall Open Pocket from TestFlight.")
                            .foregroundStyle(Palette.warn)
                    }
                } else {
                    Button(model.installing ? "Installing…" : "Install Pocket Mic") { model.installMic() }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.installing)
                    agentOption(command: nil)
                }
                status
                Text("Open Pocket checks automatically. This step turns green when your Mac detects Pocket Mic.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted)
            }
        }
        .font(.system(size: 14)).foregroundStyle(Palette.body)
    }

    private func agentOption(command: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Use an AI agent").fontWeight(.semibold).foregroundStyle(Palette.ink)
            Text("Paste the prompt into an agent that can work on this Mac. Enter your password only in the macOS dialog.")
            copyPromptButton(command)
        }
    }

    private func copyPromptButton(_ command: String?) -> some View {
        Button("Copy agent prompt") {
            if copy(PocketMicDriver.agentPrompt(command: command)) {
                feedback.value = "Prompt copied. Paste it into your agent on this Mac."
            }
        }
        .buttonStyle(PrimaryButtonStyle())
    }

    @ViewBuilder private var status: some View {
        if let message = error.value {
            Text(message).foregroundStyle(Palette.warn)
        } else if let message = feedback.value {
            Text(message).foregroundStyle(Palette.chipGreenText)
        }
    }

    private func copy(_ text: String) -> Bool {
        error.value = nil
        feedback.value = nil
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text, forType: .string) else {
            error.value = "Couldn’t copy to the clipboard. Try again."
            return false
        }
        return true
    }

    private func openTerminal(_ command: String) {
        guard copy(command) else { return }
        feedback.value = "Command copied. Paste it into Terminal and press Return."
        let unavailable = "Command copied. Open Terminal from Spotlight and paste with ⌘V."
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            error.value = unavailable
            return
        }
        NSWorkspace.shared.openApplication(at: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, failure in
            if failure != nil { DispatchQueue.main.async { error.value = unavailable } }
        }
    }
}
