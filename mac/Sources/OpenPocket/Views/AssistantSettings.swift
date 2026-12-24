import AppKit
import SwiftUI

/// Lets Claude, ChatGPT and other assistants read the recordings, and helps to connect each of them.
struct AssistantSettings: View {
    @ObservedObject var access: AssistantAccess
    /// When the person last sent Claude the extension; it counts as connected once Claude asks for something after that.
    @StateObject private var added = Box<Date?>(nil)
    @StateObject private var problem = Box<String?>(nil)
    @StateObject private var isConnecting = Box(false)
    /// The app the person is asked about before it is disconnected.
    @StateObject private var leaving = Box<AssistantAccess.App?>(nil)

    var body: some View {
        RowGroup(title: "Claude and ChatGPT") {
            if let problem = access.problem ?? problem.value { Notice(text: problem).padding(12) }
            Row(title: "Let them read your recordings",
                detail: "Then ask them about anything you recorded, such as “What did we agree on yesterday?”. They can read titles, summaries, notes and transcripts while Open Pocket is open, and never change anything. What they read goes to Anthropic or OpenAI, like everything you type there.",
                showDivider: access.isOn) {
                Switch(isOn: Binding(get: { access.isOn }, set: { access.turn($0) }), label: "Let Claude and ChatGPT read your recordings")
            }
            if access.isOn {
                claude
                chatGPT
                Row(title: "Claude Code, Codex and other apps", detail: "Paste a command in Terminal, or give the address to any app that connects to MCP servers.", showDivider: false) {
                    CopyMenu(access: access) { leaving.value = .other }
                }
            }
        }
        .sheet(isPresented: $isConnecting.value) { ConnectChatGPT(access: access) { isConnecting.value = false } }
        .alert("Disconnect \(leaving.value.map(Self.name) ?? "")?", isPresented: Binding(get: { leaving.value != nil }, set: { if !$0 { leaving.value = nil } }),
               presenting: leaving.value) { app in
            Button("Disconnect", role: .destructive) { access.disconnect(app); added.value = nil }
            Button("Cancel", role: .cancel) {}
        } message: { app in
            Text(app == .other ? "None of them can read your recordings any more, until you give them their new address."
                 : "It can’t read your recordings any more, until you connect it again.")
        }
    }

    private static func name(of app: AssistantAccess.App) -> String { app == .other ? "all other apps" : app.name }

    @ViewBuilder private var claude: some View {
        let use = access.uses[.claude], isWaiting = added.value.map { $0 > use?.seen ?? .distantPast } ?? false
        if !AssistantAccess.App.claude.isInstalled {
            Row(title: "Claude", detail: "The Claude app isn’t on this Mac.") { Button("Get Claude") { AssistantAccess.App.claude.get() }.buttonStyle(SecondaryButtonStyle(compact: true)) }
        } else if isWaiting {
            Row(title: "Claude", detail: "Click Install in Claude. Is nothing there to install? Then show the file and double-click it.") {
                HStack(spacing: 8) {
                    Button("Show file") { access.showClaudeFile() }.buttonStyle(SecondaryButtonStyle(compact: true))
                    Button("Try again", action: add).buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
        } else if let use {
            Row(title: "Claude", detail: Self.status(use)) { Connected(app: .claude, leave: { leaving.value = .claude }) { Button("Add to Claude again", action: add) } }
        } else {
            Row(title: "Claude", detail: "Claude opens and asks whether to install Open Pocket.") {
                Button("Add to Claude", action: add).buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
    }

    @ViewBuilder private var chatGPT: some View {
        let use = access.uses[.chatgpt]
        if !AssistantAccess.App.chatgpt.isInstalled {
            Row(title: "ChatGPT", detail: "The ChatGPT app isn’t on this Mac.") { Button("Get ChatGPT") { AssistantAccess.App.chatgpt.get() }.buttonStyle(SecondaryButtonStyle(compact: true)) }
        } else if let use {
            Row(title: "ChatGPT", detail: Self.status(use)) { Connected(app: .chatgpt, leave: { leaving.value = .chatgpt }) { Button("Show the steps again") { isConnecting.value = true } } }
        } else {
            Row(title: "ChatGPT", detail: "A few steps in ChatGPT’s settings, once. Open Pocket shows them.") {
                Button("Connect…") { isConnecting.value = true }.buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
    }

    private func add() {
        problem.value = nil
        added.value = Date()
        Task { @MainActor in
            do { try await access.addToClaude() } catch {
                added.value = nil
                problem.value = "Claude couldn’t be opened. \(error.localizedDescription)"
            }
        }
    }

    /// `Last read something today at 14:05.`
    static func status(_ use: AssistantAccess.Use) -> String {
        guard let read = use.read else { return "Try it: ask what you talked about this week." }
        let format = DateFormatter()
        (format.dateStyle, format.timeStyle, format.doesRelativeDateFormatting) = (.long, .short, true)
        let time = format.string(from: read)
        return "Last read something \(time.prefix(1).lowercased())\(time.dropFirst())."
    }
}

/// An app that found Open Pocket: try it, connect it once more after it was removed there, or take its access away.
private struct Connected<Again: View>: View {
    let app: AssistantAccess.App
    var leave: () -> Void
    @ViewBuilder var again: Again

    var body: some View {
        HStack(spacing: 8) {
            Text("Connected").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.chipGreenText).padding(.trailing, 4)
            Button("Ask \(app.name)") { app.tryOut() }.buttonStyle(SecondaryButtonStyle(compact: true))
            MoreMenu(label: "More for \(app.name)") {
                again
                Divider()
                Button("Disconnect \(app.name)…", action: leave)
            }
        }
    }
}

/// Commands and the address, for people who set up such connections themselves.
private struct CopyMenu: View {
    let access: AssistantAccess
    var leave: () -> Void
    @StateObject private var isCopied = Box(false)

    var body: some View {
        let address = access.address(for: .other)
        Menu {
            Button("Command for Claude Code") { copy("claude mcp add --transport http --scope user open-pocket \(address)") }
            Button("Command for Codex") { copy("codex mcp add open-pocket --url \(address)") }
            Button("Address for another app") { copy(address) }
            if access.uses[.other] != nil {
                Divider()
                Button("Disconnect all of them…", action: leave)
            }
        } label: { SelectBox(text: isCopied.value ? "Copied" : "Copy…", width: 110) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(isCopied.value ? "Copied" : "Copy a command or the address")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.copySecret(text)
        isCopied.value = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { isCopied.value = false }
    }
}

/// ChatGPT has no link that adds a server, so this leads through its settings and says when it worked.
struct ConnectChatGPT: View {
    @ObservedObject var access: AssistantAccess
    var close: () -> Void
    @StateObject private var opened = Box(Date())
    @StateObject private var isCopied = Box(false)

    private var isConnected: Bool { access.uses[.chatgpt].map { $0.seen > opened.value } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Connect ChatGPT").font(Typeface.serif(28)).foregroundStyle(Palette.ink)
                Text("Tell ChatGPT once where Open Pocket is.").font(.system(size: 14)).foregroundStyle(Palette.muted)
            }
            VStack(spacing: 0) {
                StepRow(number: 1, title: "Open ChatGPT’s settings", detail: "Choose MCP servers there, then Add server.") {
                    Button("Open settings") { AssistantAccess.openChatGPTSettings() }.buttonStyle(SmallPrimaryButtonStyle())
                }
                Rectangle().fill(Palette.divider).frame(height: 1)
                StepRow(number: 2, title: "Name it Open Pocket", detail: "Below the name, choose Streamable HTTP.") {}
                Rectangle().fill(Palette.divider).frame(height: 1)
                StepRow(number: 3, title: "Paste the address as the URL", detail: "It only works on this Mac. Don’t give it to anyone.") {
                    Button(isCopied.value ? "Copied" : "Copy address") {
                        NSPasteboard.general.copySecret(access.address(for: .chatgpt))
                        isCopied.value = true
                    }
                    .buttonStyle(SmallPrimaryButtonStyle())
                }
                Rectangle().fill(Palette.divider).frame(height: 1)
                StepRow(number: 4, title: "Click Save, then Restart", detail: "ChatGPT starts again and finds your recordings.") {}
            }
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.border))
            HStack(spacing: 8) {
                Image(systemName: isConnected ? "checkmark.circle.fill" : "circle.dotted").font(.system(size: 14))
                    .foregroundStyle(isConnected ? Palette.green : Palette.faint).accessibilityHidden(true)
                Text(isConnected ? "Connected. Ask about anything you recorded." : "This changes when ChatGPT has found Open Pocket.")
                    .font(.system(size: 13, weight: isConnected ? .semibold : .regular)).foregroundStyle(isConnected ? Palette.ink : Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(isConnected ? "Done" : "Close", action: close).buttonStyle(SecondaryButtonStyle(compact: true)).keyboardShortcut(.cancelAction)
                if isConnected {
                    Button("Ask ChatGPT") { AssistantAccess.App.chatgpt.tryOut(); close() }.buttonStyle(SmallPrimaryButtonStyle())
                }
            }
        }
        .padding(24).frame(width: 520).background(Palette.background)
    }
}

extension NSPasteboard {
    /// Marked so that apps that keep everything copied leave it out.
    func copySecret(_ text: String) {
        clearContents()
        setString(text, forType: .string)
        setString("", forType: PasteboardType("org.nspasteboard.ConcealedType"))
    }
}
