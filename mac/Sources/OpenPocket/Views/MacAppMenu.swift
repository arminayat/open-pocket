import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Picks an app: one that's running, one from Applications, or `none`, which is what no app means here.
struct MacAppMenu: View {
    @Binding var app: MacApp?
    var none = "Any app"

    var body: some View {
        Menu {
            Button(none) { app = nil }
            Divider()
            ForEach(MacApp.running, id: \.bundleID) { candidate in
                Button { app = candidate } label: {
                    if let icon = AppIcon.menuImage(candidate.bundleID) {
                        Label { Text(candidate.name) } icon: { Image(nsImage: icon) }
                    } else {
                        Text(candidate.name)
                    }
                }
            }
            Divider()
            Button("Other app…") { if let chosen = Self.choose() { app = chosen } }
        } label: {
            SelectBox(text: app?.name ?? none, width: 230)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("App, \(app?.name ?? none)")
    }

    static func choose() -> MacApp? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return MacApp(bundleID: id, name: name)
    }
}
