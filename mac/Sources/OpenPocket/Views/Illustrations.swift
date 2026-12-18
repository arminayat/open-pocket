import SwiftUI

/// Isometric scenes for setup and Dictate, built with the kernel in Isometric.swift. The accent marks
/// only what state controls: a lit LED, a working link, an installed Pocket Mic, keys Open Pocket may press.
enum Illustration {
    // MARK: - Parts

    /// The Pocket lying flat: 86 × 54 mm, drawn 5 thick so its edge reads. LED and wordmark on top,
    /// the side button and the call/normal switch on the edge facing the viewer.
    static func pocket(x: Double, y: Double, led: Bool) -> [IsoPart] {
        let body = IsoBox(x: x, y: y, z: 0, w: 86, d: 54, h: 5, r: 8)
        let button = IsoBox(x: x + 12, y: y + 54, z: 1.4, w: 10, d: 1.4, h: 2.2)
        let toggle = IsoBox(x: x + 27, y: y + 54, z: 1.7, w: 5, d: 1, h: 1.6)
        let top = body.h
        return [
            IsoPart(box: body) { pen in
                pen.solid(pen.k.slab(body))
                pen.stroke(pen.k.outline(x + 4, y + 4, 78, 46, 5, top), .etch)
                pen.fill(pen.k.quad(x + 9, y + 39, 4, 4, top), led ? .accent : .etch)
                pen.text("Pocket", onTop: (x + 55, y + 26, top), size: 15, role: .etch, serif: true)
            },
            IsoPart(box: button) { pen in pen.solid(pen.k.slab(button)) },
            IsoPart(box: toggle) { pen in pen.solid(pen.k.slab(toggle)) },
        ]
    }

    /// A laptop with its lid up. The display faces +y; `lines` of text, the last one being typed.
    static func laptop(x: Double, y: Double, lines: Int = 4, typing: Bool = false) -> [IsoPart] {
        let base = IsoBox(x: x, y: y, z: 0, w: 150, d: 100, h: 6, r: 6)
        let lid = IsoBox(x: x + 3, y: y + 2, z: 6, w: 144, d: 4, h: 92)
        return [
            IsoPart(box: base) { pen in
                pen.solid(pen.k.slab(base))
                var keys = Path()
                for row in 0..<4 {
                    for col in 0..<12 {
                        keys.addPath(pen.k.quad(x + 14 + Double(col) * 10.4, y + 16 + Double(row) * 9.6, 8.6, 7.8, base.h))
                    }
                }
                pen.stroke(keys, .etch)
                pen.stroke(pen.k.quad(x + 50, y + 62, 50, 30, base.h), .etch)
            },
            IsoPart(box: lid) { pen in
                pen.solid(pen.k.slab(lid))
                let fy = lid.y + lid.d
                let display = pen.k.face([(x + 11, fy, 92), (x + 139, fy, 92), (x + 139, fy, 14), (x + 11, fy, 14)])
                pen.fill(display, .top)
                pen.stroke(display, .etch)
                let widths = [96.0, 110, 74, 102, 60, 88]
                for i in 0..<max(0, min(lines, 6)) {
                    let z = 80 - Double(i) * 10.5
                    let end = x + 22 + widths[i]
                    let active = typing && i == lines - 1
                    pen.stroke(pen.k.seg(pen.k.iso(x + 22, fy, z), pen.k.iso(end, fy, z)), active ? .accent : .etch)
                    if active {
                        pen.stroke(pen.k.seg(pen.k.iso(end + 4, fy, z + 4), pen.k.iso(end + 4, fy, z - 4)), .accent)
                    }
                }
            },
        ]
    }

    /// A flat key: a round bow with a hole and a toothed blade.
    static func key(x: Double, y: Double, lit: Bool) -> [IsoPart] {
        let bow = IsoBox(x: x, y: y, z: 0, w: 26, d: 26, h: 3.5)
        let bladeOutline: [(Double, Double)] = [
            (x + 24, y + 10), (x + 76, y + 10), (x + 76, y + 16), (x + 71, y + 16), (x + 71, y + 22), (x + 66, y + 22),
            (x + 66, y + 16), (x + 61, y + 16), (x + 61, y + 20), (x + 56, y + 20), (x + 56, y + 16), (x + 24, y + 16),
        ]
        let blade = IsoBox(x: x + 24, y: y + 10, z: 0, w: 52, d: 12, h: 3.5)
        return [
            IsoPart(box: bow) { pen in
                pen.solid(pen.k.cylinder(x: x + 13, y: y + 13, z: 0, radius: 13, h: bow.h), accent: lit)
                pen.stroke(pen.k.ring(.z, (x + 8, y + 13, bow.h), 3.5), lit ? .accent : .edge)
            },
            IsoPart(box: blade) { pen in pen.solid(pen.k.extrude(bladeOutline, z: 0, h: blade.h), accent: lit) },
        ]
    }

    /// A keyboard. `glyphs` go on keys Open Pocket presses: modifiers along the front row, the
    /// last one further right. Lit keys sit pressed in the accent.
    static func keyboard(glyphs: [String], lit: Bool) -> IsoScene {
        let deck = IsoBox(x: 0, y: 0, z: 0, w: 170, d: 66, h: 7, r: 5)
        let (size, gap) = (11.6, 2.6)
        func slot(_ col: Int, _ row: Int) -> (Double, Double) { (7 + Double(col) * (size + gap), 7.5 + Double(row) * (size + gap)) }
        var marked: [String: String] = [:]
        let mods = glyphs.count > 1 ? glyphs.dropLast() : []
        for (i, glyph) in mods.enumerated() { marked["\(1 + i),3"] = glyph }
        if let last = glyphs.last { marked[glyphs.count > 1 ? "9,2" : "2,3"] = last }

        var scene = IsoScene()
        scene.parts.append(IsoPart(box: deck) { pen in pen.solid(pen.k.slab(deck)) })
        for row in 0..<4 {
            for col in 0..<11 {
                let (kx, ky) = slot(col, row)
                let glyph = marked["\(col),\(row)"]
                let pressed = glyph != nil && lit
                let cap = IsoBox(x: kx, y: ky, z: deck.h, w: size, d: size, h: pressed ? 1.2 : 3.2, r: 1.6)
                scene.parts.append(IsoPart(box: cap) { pen in
                    pen.solid(pen.k.slab(cap), accent: pressed, dashedTop: glyph != nil && !lit)
                    if let glyph {
                        pen.text(glyph, onTop: (kx + size / 2, ky + size / 2, cap.z + cap.h),
                                 size: glyph.count > 1 ? 4.6 : 7.5, role: pressed ? .accent : .edge)
                    }
                })
            }
        }
        // Frame the keys at their full height whether pressed or not.
        scene.extraBounds = [IsoBox(x: 0, y: 0, z: 0, w: deck.w, d: deck.d, h: deck.h + 3.2)]
        return scene
    }

    /// The keys a shortcut is made of, as printed on a keyboard: "⌘⇧." becomes ⌘, ⇧ and ".".
    static func glyphs(_ shortcut: Shortcut?) -> [String] {
        guard let display = shortcut?.display else { return ["⌘", "⇧", "."] }
        if display.hasSuffix("Option") { return ["⌥"] }
        var mods: [String] = []
        var rest = ""
        for ch in display {
            if rest.isEmpty, "⌃⌥⇧⌘".contains(ch) { mods.append(String(ch)) } else { rest.append(ch) }
        }
        return mods + (rest.isEmpty ? [] : [rest == "Space" ? "␣" : rest])
    }

    /// A ground connector along world axes with square turns, dashed until it works.
    static func link(_ points: [(Double, Double)], live: Bool) -> (IsoPen) -> Void {
        { pen in
            pen.stroke(pen.k.pathOf(points.map { pen.k.iso($0.0, $0.1, 0) }, close: false), live ? .accent : .edge, dashed: !live)
        }
    }

    // MARK: - Scenes

    /// The Pocket in front of a Mac, joined by a Bluetooth link.
    static func pocketAndMac(linked: Bool, led: Bool, typing: Bool = false, labels: [IsoLabel] = []) -> IsoScene {
        var scene = IsoScene()
        scene.parts = pocket(x: 0, y: 118, led: led) + laptop(x: 112, y: 0, lines: typing ? 4 : 3, typing: typing)
        scene.ground = [link([(86, 145), (186, 145), (186, 100)], live: linked)]
        scene.labels = labels
        return scene
    }

    static func welcome() -> IsoScene {
        pocketAndMac(linked: false, led: false)
    }

    /// Signing in finds the key the Pocket accepts.
    static func account(saved: Bool) -> IsoScene {
        var scene = IsoScene()
        scene.parts = pocket(x: 70, y: 0, led: false) + key(x: 0, y: 70, lit: saved)
        scene.ground = [link([(76, 86), (113, 86), (113, 54)], live: saved)]
        scene.labels = [IsoLabel(anchor: (13, 83, 3.5), name: "Pocket key", value: saved ? "In this Mac's Keychain" : "Not saved yet", accent: saved)]
        return scene
    }

    static func connect(connected: Bool, value: String) -> IsoScene {
        pocketAndMac(linked: connected, led: connected,
                     labels: [IsoLabel(anchor: (11, 159, 5), name: "Pocket", value: value, accent: connected)])
    }

    /// Pocket Mic seats into the Mac's audio plug-ins like a module into a bay.
    static func pocketMic(installed: Bool) -> IsoScene {
        let bay = IsoBox(x: 0, y: 0, z: 0, w: 124, d: 86, h: 26)
        let seated = IsoBox(x: 30, y: 22, z: 4, w: 64, d: 42, h: 15)
        let hovering = seated.moved(dz: 46)
        var scene = IsoScene()
        scene.parts.append(IsoPart(box: bay) { pen in
            let box = pen.k.openBox(bay, wall: 4, floor: 4)
            pen.solid(box.outer)
            var vents = Path()
            for n in 0..<13 {
                let vx = 52 + Double(n) * 5
                vents.addPath(pen.k.seg(pen.k.iso(vx, bay.d, 7), pen.k.iso(vx, bay.d, 18)))
            }
            pen.stroke(vents, .etch)
            pen.fill(pen.k.face([(12, bay.d, 16), (17, bay.d, 16), (17, bay.d, 11), (12, bay.d, 11)]), installed ? .accent : .etch)
            let inner = pen.clipped(to: box.rim)
            inner.fill(box.innerRight, .right)
            inner.fill(box.innerLeft, .left)
            inner.fill(box.floor, .left)
            inner.stroke(box.innerEdges)
            inner.stroke(pen.k.quad(seated.x, seated.y, seated.w, seated.d, seated.z), .etch, dashed: true)
            if installed { module(inner, seated, lit: true) }
            pen.stroke(box.rim)
        })
        if !installed {
            scene.parts.append(IsoPart(box: hovering) { pen in
                for (gx, gy) in [(hovering.x, hovering.y + hovering.d), (hovering.x + hovering.w, hovering.y + hovering.d),
                                 (hovering.x + hovering.w, hovering.y)] {
                    pen.stroke(pen.k.seg(pen.k.iso(gx, gy, hovering.z), pen.k.iso(gx, gy, bay.h + 2)), .etch, dashed: true)
                }
                module(pen, hovering, lit: false)
            })
        }
        scene.extraBounds = [hovering]
        let at = installed ? seated : hovering
        scene.labels = [IsoLabel(anchor: (at.x + 14, at.y + 12, at.z + at.h), name: "Pocket Mic",
                                 value: installed ? "Installed" : "Not installed yet", accent: installed)]
        return scene
    }

    /// The Pocket Mic module: a grille and a light on top. Lit when it carries audio; the top is
    /// dashed while it isn't installed.
    private static func module(_ pen: IsoPen, _ m: IsoBox, lit: Bool, missing: Bool? = nil) {
        pen.solid(pen.k.slab(m), accent: lit, dashedTop: missing ?? !lit)
        let top = m.z + m.h
        let rows = max(2, Int((m.d - 10) / 7))
        let first = m.y + (m.d - Double(rows - 1) * 7) / 2
        var grille = Path()
        for row in 0..<rows {
            let gy = first + Double(row) * 7
            grille.addPath(pen.k.seg(pen.k.iso(m.x + m.w * 0.36, gy, top), pen.k.iso(m.x + m.w - 8, gy, top)))
        }
        pen.stroke(grille, lit ? .accent : .etch)
        pen.fill(pen.k.quad(m.x + 7, first - 3, 5.5, 5.5, top), lit ? .accent : .etch)
    }

    static func hotkey(_ shortcut: Shortcut?, allowed: Bool) -> IsoScene {
        keyboard(glyphs: glyphs(shortcut), lit: allowed)
    }

    /// Your dictation app types into the Mac when Open Pocket presses its hotkey.
    static func dictationApp(appName: String, detail: String, ready: Bool) -> IsoScene {
        var scene = IsoScene()
        scene.parts = laptop(x: 0, y: 0, lines: 4, typing: true)
        scene.labels = [IsoLabel(anchor: (97, 6, 70), name: appName, value: detail, accent: ready)]
        return scene
    }

    static func ready() -> IsoScene {
        pocketAndMac(linked: true, led: true, typing: true)
    }

    /// Dictate: Pocket → Pocket Mic → your Mac. Each leg lights once it carries audio.
    static func signalPath(connected: Bool, micReady: Bool, listening: Bool) -> IsoScene {
        let cy = 147.0
        let mic = IsoBox(x: 112, y: cy - 16, z: 0, w: 50, d: 32, h: 10, r: 3)
        var scene = IsoScene()
        scene.parts = pocket(x: 0, y: 120, led: connected) + laptop(x: 176, y: 40, lines: listening ? 4 : 3, typing: listening)
        scene.parts.append(IsoPart(box: mic) { pen in module(pen, mic, lit: listening, missing: !micReady) })
        scene.ground = [
            link([(86, cy), (mic.x, cy)], live: connected),
            link([(mic.x + mic.w, cy), (251, cy), (251, 140)], live: listening),
        ]
        scene.labels = [IsoLabel(anchor: (mic.x + 25, mic.y + 16, mic.h), name: "Pocket Mic",
                                 value: listening ? "Your dictation app hears the Pocket" : micReady ? "Ready" : "Not installed",
                                 accent: listening)]
        return scene
    }
}

/// An illustration on its tinted panel.
struct IllustrationPanel: View {
    var scene: IsoScene
    var height: CGFloat = 330

    var body: some View {
        IsoDrawing(scene: scene, pad: 22)
            .padding(18)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 20).fill(Palette.illustrationBg))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.border))
    }
}
