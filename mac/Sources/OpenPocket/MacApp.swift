import AppKit

/// An app on this Mac, by bundle ID; the name is for display.
struct MacApp: Codable, Hashable {
    var bundleID: String
    var name: String

    static var frontmost: MacApp? { NSWorkspace.shared.frontmostApplication.map(MacApp.init) }

    /// Apps with a Dock icon that are open now, not counting Open Pocket.
    static var running: [MacApp] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }.map(MacApp.init)
        return Set(apps).filter { !$0.isOpenPocket }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static let openPocket = MacApp(bundleID: Bundle.main.bundleIdentifier ?? "com.nestorcodecrafters.openpocket", name: "Open Pocket")

    var isOpenPocket: Bool { bundleID == Self.openPocket.bundleID }
    var isInFront: Bool { Self.frontmost?.bundleID == bundleID }

    /// Brings it to the front and opens it if it is closed. False when it isn't there in time.
    @MainActor
    func bringToFront() async -> Bool {
        if isInFront { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        for _ in 0..<60 {
            await sleep(ms: 50)
            guard isInFront else { continue }
            // Its window takes keys a moment later.
            await sleep(ms: 150)
            return true
        }
        return false
    }
}

extension MacApp {
    /// A program that isn't a bundle has no ID, so its process tells it from the others while it runs.
    init(_ app: NSRunningApplication) {
        let id = app.bundleIdentifier ?? "process \(app.processIdentifier)"
        self.init(bundleID: id, name: app.localizedName ?? id)
    }
}
