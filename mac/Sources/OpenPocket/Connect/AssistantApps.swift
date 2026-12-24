import AppKit

/// The two apps a person can connect from here.
extension AssistantAccess.App {
    var name: String { self == .claude ? "Claude" : "ChatGPT" }

    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    func get() { NSWorkspace.shared.open(URL(string: self == .claude ? "https://claude.com/download" : "https://chatgpt.com/download")!) }

    /// A new chat about a recording. The question is left to the person.
    func ask(about recording: LibraryRecording) {
        ask("Read my recording “\(recording.title)” of \(recording.day.formatted(date: .long, time: .omitted)) in Open Pocket (\(recording.manifest.id)). ")
    }

    /// Shows what it can do, right after connecting.
    func tryOut() { ask("What did I talk about this week? Look in Open Pocket.") }

    /// A new chat with these words. The person sends them.
    private func ask(_ text: String) {
        guard let words = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let chat = URL(string: self == .claude ? "claude://claude.ai/new?q=\(words)" : "codex://new?prompt=\(words)") else { return }
        NSWorkspace.shared.open(chat)
    }

    fileprivate var bundleID: String { self == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex" }
}

extension AssistantAccess {
    /// The apps that read recordings already, for “Ask Claude”.
    var chats: [App] { isOn ? [.claude, .chatgpt].filter { uses[$0] != nil && $0.isInstalled } : [] }

    /// Claude shows what Open Pocket is and asks whether to install it.
    func addToClaude() async throws {
        let file = try ClaudeExtension.write(address: address(for: .claude))
        guard let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: App.claude.bundleID) else { throw CocoaError(.fileNoSuchFile) }
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration())
    }

    /// For when Claude didn’t show anything: opened from Finder, it does the same.
    func showClaudeFile() {
        guard let file = try? ClaudeExtension.write(address: address(for: .claude)) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    static func openChatGPTSettings() { NSWorkspace.shared.open(URL(string: "codex://settings")!) }
}
