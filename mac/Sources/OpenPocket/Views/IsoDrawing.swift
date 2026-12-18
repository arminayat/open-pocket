import SwiftUI

/// Shading by role: faces take tones, never hues, and the accent marks only what state controls.
/// Tops are lightest, left faces next, right faces darkest, in both themes.
struct IsoTones {
    var top, left, right, edge, etch: Color
    var accent, accentTop, accentLeft, accentRight: Color
    var label, labelMuted: Color

    private static func rgb(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF))
    }

    /// `a` mixed toward `b` by `t`.
    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        let (x, y) = (rgb(a), rgb(b))
        return Color(.sRGB, red: (x.0 + (y.0 - x.0) * t) / 255, green: (x.1 + (y.1 - x.1) * t) / 255,
                     blue: (x.2 + (y.2 - x.2) * t) / 255)
    }

    static func forScheme(_ scheme: ColorScheme) -> IsoTones {
        if scheme == .dark {
            // Set by hand so the top stays lightest: faces mixed toward a light ink look lit from below.
            let (top, left, right, accent): (UInt32, UInt32, UInt32, UInt32) = (0x3B3B40, 0x2F2F33, 0x262629, 0xFB923C)
            return IsoTones(top: mix(top, top, 0), left: mix(left, left, 0), right: mix(right, right, 0),
                            edge: mix(0x9A9AA2, 0x9A9AA2, 0), etch: mix(0x5E5E66, 0x5E5E66, 0),
                            accent: mix(accent, accent, 0), accentTop: mix(top, accent, 0.3),
                            accentLeft: mix(left, accent, 0.24), accentRight: mix(right, accent, 0.18),
                            label: mix(0xF5F5F7, 0xF5F5F7, 0), labelMuted: mix(0xA1A1AA, 0xA1A1AA, 0))
        }
        let (surface, ink, accent): (UInt32, UInt32, UInt32) = (0xFFFFFF, 0x1D1D1F, 0xC2410C)
        return IsoTones(top: mix(surface, ink, 0), left: mix(surface, ink, 0.035), right: mix(surface, ink, 0.08),
                        edge: mix(surface, ink, 0.4), etch: mix(surface, ink, 0.17),
                        accent: mix(accent, accent, 0), accentTop: mix(surface, accent, 0.08),
                        accentLeft: mix(surface, accent, 0.16), accentRight: mix(surface, accent, 0.26),
                        label: mix(ink, ink, 0), labelMuted: mix(0x5C5C66, 0x5C5C66, 0))
    }
}

enum IsoRole { case top, left, right, edge, etch, accent, accentTop, accentLeft, accentRight }

/// What a part draws with: the context, the projection and the tones. One stroke width throughout;
/// the projection carries the scale, so nothing scales a stroke.
struct IsoPen {
    var ctx: GraphicsContext
    let k: Iso
    let t: IsoTones

    static let width: CGFloat = 1

    func color(_ role: IsoRole) -> Color {
        switch role {
        case .top: return t.top
        case .left: return t.left
        case .right: return t.right
        case .edge: return t.edge
        case .etch: return t.etch
        case .accent: return t.accent
        case .accentTop: return t.accentTop
        case .accentLeft: return t.accentLeft
        case .accentRight: return t.accentRight
        }
    }

    func fill(_ path: Path, _ role: IsoRole) {
        ctx.fill(path, with: .color(color(role)))
    }

    func stroke(_ path: Path, _ role: IsoRole = .edge, dashed: Bool = false) {
        ctx.stroke(path, with: .color(color(role)),
                   style: StrokeStyle(lineWidth: Self.width, lineCap: .round, lineJoin: .round, dash: dashed ? [3, 3] : []))
    }

    /// A solid in its plain or accent state: left face, right face, edges, then the top.
    func solid(_ f: IsoFaces, accent: Bool = false, dashedTop: Bool = false) {
        fill(f.left, accent ? .accentLeft : .left)
        fill(f.right, accent ? .accentRight : .right)
        stroke(f.edges, accent ? .accent : .edge)
        fill(f.top, accent ? .accentTop : .top)
        stroke(f.top, accent ? .accent : .edge, dashed: dashedTop)
    }

    /// Text laid flat on a top at a world point, in world units.
    func text(_ string: String, onTop p: (Double, Double, Double), size: Double, role: IsoRole = .etch,
              serif: Bool = false, weight: Font.Weight = .semibold) {
        var layer = ctx
        layer.concatenate(k.onPlane(top: p))
        let font: Font = serif && NSFont(name: Typeface.serifName, size: size) != nil
            ? .custom(Typeface.serifName, size: size) : .system(size: size, weight: weight)
        layer.draw(Text(string).font(font).foregroundStyle(color(role)), at: .zero, anchor: .center)
    }

    /// The same pen, drawing only inside `path`.
    func clipped(to path: Path) -> IsoPen {
        var pen = self
        pen.ctx.clip(to: path)
        return pen
    }
}

/// A solid with its box, for framing and paint order, and how it draws.
struct IsoPart {
    var box: IsoBox
    var draw: (IsoPen) -> Void
}

/// A name over a value, joined to its part by a leader that runs straight up to the label row.
struct IsoLabel {
    var anchor: (Double, Double, Double)
    var name: String
    var value: String? = nil
    var accent = false
    /// Sets the text left of its leader, for labels near the right edge.
    var trailing = false
}

struct IsoScene {
    var parts: [IsoPart] = []
    /// Connectors on the ground, painted before the solids so the solids cover their ends.
    var ground: [(IsoPen) -> Void] = []
    var labels: [IsoLabel] = []
    /// Places parts can move to, so the frame never jumps between states.
    var extraBounds: [IsoBox] = []
}

/// Draws a scene fitted to the space it gets. Decorative: the text beside it says the same thing.
struct IsoDrawing: View {
    var scene: IsoScene
    var pad: Double = 16
    @Environment(\.colorScheme) private var scheme

    private var labelRow: Double { scene.labels.isEmpty ? 0 : 44 }

    var body: some View {
        Canvas { ctx, size in
            let area = CGSize(width: size.width, height: max(1, size.height - labelRow))
            var k = IsoKernel.fit(scene.parts.map(\.box) + scene.extraBounds, in: area, pad: pad)
            k.origin.y += labelRow
            let pen = IsoPen(ctx: ctx, k: k, t: IsoTones.forScheme(scheme))
            for draw in scene.ground { draw(pen) }
            for part in IsoKernel.depthSort(scene.parts, boxOf: \.box) { part.draw(pen) }
            for label in scene.labels { Self.draw(label, pen) }
        }
        .accessibilityHidden(true)
    }

    private static func draw(_ label: IsoLabel, _ pen: IsoPen) {
        let a = pen.k.iso(label.anchor.0, label.anchor.1, label.anchor.2)
        let end = CGPoint(x: a.x, y: label.value == nil ? 24 : 38)
        pen.stroke(pen.k.seg(a, end), label.accent ? .accent : .edge)
        let dot = Path(ellipseIn: CGRect(x: a.x - 2.5, y: a.y - 2.5, width: 5, height: 5))
        pen.fill(dot, .top)
        pen.stroke(dot, label.accent ? .accent : .edge)
        let x = a.x + (label.trailing ? -7 : 7)
        let anchor: UnitPoint = label.trailing ? .topTrailing : .topLeading
        pen.ctx.draw(Text(label.name).font(.system(size: 11, weight: .medium))
            .foregroundStyle(label.value == nil ? pen.t.label : pen.t.labelMuted), at: CGPoint(x: x, y: 4), anchor: anchor)
        if let value = label.value {
            pen.ctx.draw(Text(value).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(label.accent ? pen.t.accent : pen.t.label), at: CGPoint(x: x, y: 19), anchor: anchor)
        }
    }
}
