import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Gesture presets: one click adds a set of actions for media, slides or calls.
struct GesturePresetCards: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Presets")
            HStack(alignment: .top, spacing: 12) {
                ForEach(GesturePreset.all) { card($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("Adding a preset replaces your actions for the same gestures in the same apps. Edit or turn off any of them below.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.horizontal, 4)
        }
    }

    private func card(_ preset: GesturePreset) -> some View {
        let added = model.rules.contains(preset)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: preset.symbol).font(.system(size: 15)).foregroundStyle(added ? Palette.orangeText : Palette.ink)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(added ? Palette.listeningBg : Palette.illustrationBg))
                Text(preset.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            Text(preset.detail).font(.system(size: 13)).foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: -6) {
                ForEach(Array(Set(preset.rules.compactMap(\.app?.bundleID))).sorted(), id: \.self) { AppIcon(bundleID: $0, size: 22) }
            }
            Spacer(minLength: 0)
            if added {
                HStack {
                    Label("Added", systemImage: "checkmark").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.chipGreenText)
                    Spacer()
                    Button("Remove") { model.rules.remove(preset) }
                        .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.link)
                }
            } else {
                Button("Add") { model.rules.add(preset) }.buttonStyle(SecondaryButtonStyle(compact: true))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.background))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(added ? Palette.listeningBorder : Palette.border))
    }
}

/// An installed app's icon, or a plain app glyph when it isn't installed.
struct AppIcon: View {
    let bundleID: String?
    var size: CGFloat = 18

    private static var cache: [String: CGImage] = [:]

    var body: some View {
        Group {
            if let image = bundleID.flatMap(Self.bitmap) {
                Image(decorative: image, scale: 2).resizable()
            } else {
                Image(systemName: bundleID == nil ? "square.grid.2x2" : "app").resizable().scaledToFit()
                    .foregroundStyle(Palette.muted).padding(size * 0.12)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The icon drawn once into a plain 64 px sRGB bitmap. System icons can carry extended-range
    /// colour, which makes offscreen renders of the whole page come out dim.
    static func bitmap(_ bundleID: String) -> CGImage? {
        if let cached = cache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: 64, height: 64))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { return nil }
        cache[bundleID] = image
        return image
    }

    /// For menus, which take an NSImage.
    static func menuImage(_ bundleID: String) -> NSImage? {
        bitmap(bundleID).map { NSImage(cgImage: $0, size: NSSize(width: 16, height: 16)) }
    }
}

/// Picks the app a gesture action is for: any app, one that's running, or one from Applications.
struct GestureAppMenu: View {
    @Binding var app: GestureApp?

    var body: some View {
        Menu {
            Button("Any app") { app = nil }
            Divider()
            ForEach(Self.running(), id: \.bundleID) { candidate in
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
            SelectBox(text: app?.name ?? "Any app", width: 230)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("App, \(app?.name ?? "any app")")
    }

    /// Apps with a Dock icon that are open now, not counting Open Pocket.
    private static func running() -> [GestureApp] {
        let own = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> GestureApp? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != own else { return nil }
            return GestureApp(bundleID: id, name: app.localizedName ?? id)
        }
        return Array(Set(apps)).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func choose() -> GestureApp? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return GestureApp(bundleID: id, name: name)
    }
}
