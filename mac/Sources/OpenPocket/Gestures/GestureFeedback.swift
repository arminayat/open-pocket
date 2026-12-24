import AppKit
import SwiftUI

/// A quiet sound and a short label at the top of the screen when a gesture runs or fails, so you
/// know it worked without looking at Open Pocket. Unsure and unmatched gestures stay silent:
/// grip shifts produce plenty of those.
final class GestureFeedback {
    private var panel: NSPanel?
    private var shown = 0

    func show(_ event: GestureEvent, sound: Bool, banner: Bool) {
        let ran: Bool
        switch event.outcome {
        case .ran: ran = true
        case .failed: ran = false
        default: return
        }
        if sound { Self.play(ran ? "Tink" : "Basso") }
        guard banner else { return }
        let title = ran ? event.outcome.text : "Didn’t run: \(event.outcome.text)"
        let detail = [event.kind.label, event.app].compactMap { $0 }.joined(separator: " in ")
        present(GestureBanner(glyph: event.kind.glyph, title: title, detail: detail, ran: ran))
    }

    /// One of the Mac's own sounds, quietly.
    static func play(_ name: String) {
        guard let tone = NSSound(named: name)?.copy() as? NSSound else { return }
        tone.volume = 0.5
        tone.play()
    }

    private func present(_ banner: GestureBanner) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let host = NSHostingView(rootView: banner)
        let size = host.fittingSize
        let panel = self.panel ?? makePanel()
        panel.contentView = host
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 6, width: size.width, height: size.height),
                       display: true)
        shown += 1
        let generation = shown
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self, weak panel] in
            guard let self, let panel, generation == self.shown else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) {
                if generation == self.shown { panel.orderOut(nil) }
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.panel = panel
        return panel
    }
}

struct GestureBanner: View {
    let glyph: String
    let title: String
    let detail: String
    let ran: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(glyph).font(Typeface.serif(17)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(ran ? Palette.orange : Palette.warn))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted).lineLimit(1)
            }
        }
        .padding(.leading, 7).padding(.trailing, 18).padding(.vertical, 7)
        .background(Capsule().fill(Palette.background))
        .overlay(Capsule().strokeBorder(Palette.border))
        .shadow(color: .black.opacity(0.16), radius: 10, y: 3)
        .padding(14)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
