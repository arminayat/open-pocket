import AppKit
import SwiftUI

/// The TestFlight app can copy instructions and open Terminal. Only the user or
/// their chosen local agent can run the installer outside the sandbox.
struct PocketMicSetup: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var feedback = Box<String?>(nil)
    @StateObject private var error = Box<String?>(nil)
    @StateObject private var showsCommand = Box(false)
    @StateObject private var showsAgent = Box(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.micInstalled {
                StatusLine(ok: true, text: "Pocket Mic is ready.")
            } else {
                Text("Pocket Mic is a virtual microphone. It hands what you say to your dictation app.")
                if PocketMicDriver.aliasInstalled {
                    Text("There’s a Finder alias where the driver should be. The installer will replace it with a real copy.")
                        .foregroundStyle(Palette.warn)
                }
                if Distribution.appStore {
                    if let command = PocketMicDriver.installerCommand {
                        VStack(alignment: .leading, spacing: 8) {
                            instruction(1, "Click the button. The command is copied and Terminal opens.")
                            instruction(2, "Press ⌘V, then Return.")
                            instruction(3, "Enter your Mac password when macOS asks. Sound stops for a few seconds.")
                        }
                        Button("Copy command & open Terminal") { openTerminal(command) }.buttonStyle(PrimaryButtonStyle())
                        status
                        more("See the command", $showsCommand.value) {
                            Text(command).textSelection(.enabled).font(.system(size: 12, design: .monospaced))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        agentOption(command: command)
                    } else {
                        Text("This copy is missing the installer. Reinstall Open Pocket from TestFlight.")
                            .foregroundStyle(Palette.warn)
                    }
                } else {
                    Text("Enter your Mac password when macOS asks. Sound stops for a few seconds.")
                    Button(model.installing ? "Installing…" : "Install Pocket Mic") { model.installMic() }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.installing)
                    status
                    agentOption(command: nil)
                }
            }
        }
        .font(.system(size: 14)).foregroundStyle(Palette.body)
    }

    private func instruction(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink)
                .frame(width: 22, height: 22).background(Circle().fill(Palette.segment))
            Text(text).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// What few people need, closed until they open it.
    private func more<Content: View>(_ title: String, _ isOpen: Binding<Bool>, @ViewBuilder _ content: @escaping () -> Content) -> some View {
        DisclosureGroup(isExpanded: isOpen) {
            content().frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        } label: { Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink) }
            .font(.system(size: 13))
    }

    private func agentOption(command: String?) -> some View {
        more("Or let an AI agent do it", $showsAgent.value) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Copy a prompt and paste it into an agent that can work on this Mac. Enter your password only in the macOS dialog.")
                Button("Copy the prompt") {
                    if copy(PocketMicDriver.agentPrompt(command: command)) {
                        feedback.value = "Prompt copied. Paste it into your agent on this Mac."
                    }
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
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
        feedback.value = "Command copied. In Terminal, press ⌘V, then Return."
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
