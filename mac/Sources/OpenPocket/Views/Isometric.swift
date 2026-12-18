import SwiftUI

/// Geometry for isometric line drawings, as SwiftUI paths. A port of the kernel in the
/// isometric-technical-drawing skill (github.com/Smintfy/skills); function names are kept.
///
/// World axes: x runs to the lower right on screen, y to the lower left, z straight up. The viewer
/// looks down from the corner with the largest x and y, so a box shows its top, its "left" face
/// (at its largest y, facing +y) and its "right" face (at its largest x, facing +x).
struct IsoBox {
    var x: Double, y: Double, z: Double
    var w: Double, d: Double, h: Double
    /// Corner radius on the ground plane.
    var r: Double = 0

    func moved(dx: Double = 0, dy: Double = 0, dz: Double = 0) -> IsoBox {
        IsoBox(x: x + dx, y: y + dy, z: z + dz, w: w, d: d, h: h, r: r)
    }
}

/// The faces a viewer sees, in the order they paint. `edges` is stroke only; `top` is filled and stroked.
struct IsoFaces {
    var left: Path
    var right: Path
    var edges: Path
    var top: Path
}

enum IsoPlane { case x, y, z }

enum IsoKernel {
    static let cos30 = cos(Double.pi / 6)

    /// The outline of a rounded rectangle on the ground plane. It starts at the point furthest left
    /// on screen and runs through the front corner, so `points[0...split]` is the half that faces the
    /// viewer and `points[mid]` is the front corner itself.
    static func rrect(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ r: Double = 0, n: Int = 6)
        -> (points: [(Double, Double)], mid: Int, split: Int) {
        let arcs: [(Double, Double, Double, Double)] = [
            (x + r, y + d - r, 135, 90),
            (x + w - r, y + d - r, 90, 0),
            (x + w - r, y + r, 0, -45),
            (x + w - r, y + r, -45, -90),
            (x + r, y + r, -90, -180),
            (x + r, y + d - r, -180, -225),
        ]
        var points: [(Double, Double)] = []
        var mid = 0
        var split = 0
        for (arc, (cx, cy, from, to)) in arcs.enumerated() {
            var steps = r > 0 ? max(2, Int((Double(n) * abs(to - from) / 90).rounded())) : 1
            // The front corner needs a point of its own, where the left and right faces meet.
            if arc == 1 && steps % 2 == 1 { steps += 1 }
            // The third and fourth arcs share a centre, so the fourth skips the point they share.
            for step in (arc == 3 ? 1 : 0)...steps {
                let angle = (from + (to - from) * Double(step) / Double(steps)) * .pi / 180
                points.append((cx + r * cos(angle), cy + r * sin(angle)))
                if arc == 1 && step == steps / 2 { mid = points.count - 1 }
            }
            if arc == 2 { split = points.count - 1 }
        }
        return (points, mid, split)
    }

    private static func corners(_ b: IsoBox) -> [(Double, Double, Double)] {
        [0, b.w].flatMap { dx in [0, b.d].flatMap { dy in [0, b.h].map { dz in (b.x + dx, b.y + dy, b.z + dz) } } }
    }

    /// The projection that fits `boxes` inside `size` with `pad` around them, centred, so strokes
    /// stay at their true width with no scaled group. Pass every box at every place it can reach.
    static func fit(_ boxes: [IsoBox], in size: CGSize, pad: Double = 0) -> Iso {
        let unit = Iso()
        let points = boxes.flatMap { corners($0).map { unit.iso($0.0, $0.1, $0.2) } }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX > minX, maxY > minY else { return unit }
        let scale = max(0.01, min((size.width - 2 * pad) / (maxX - minX), (size.height - 2 * pad) / (maxY - minY)))
        let origin = CGPoint(x: (size.width - (maxX - minX) * scale) / 2 - minX * scale,
                             y: (size.height - (maxY - minY) * scale) / 2 - minY * scale)
        return Iso(scale: scale, origin: origin)
    }

    /// Orders items so each paints after everything behind it. An item is behind another when the
    /// two are apart along some axis and it sits on the low side, away from the viewer. Items whose
    /// boxes overlap fall back to the sum of their centres.
    static func depthSort<T>(_ items: [T], boxOf: (T) -> IsoBox) -> [T] {
        let boxes = items.map(boxOf)
        func behind(_ a: IsoBox, _ b: IsoBox) -> Bool { a.x + a.w <= b.x || a.y + a.d <= b.y || a.z + a.h <= b.z }
        func centre(_ b: IsoBox) -> Double { b.x + b.w / 2 + b.y + b.d / 2 + b.z + b.h / 2 }
        var pending = Array(items.indices)
        var order: [T] = []
        while !pending.isEmpty {
            let free = pending.filter { i in
                pending.allSatisfy { j in j == i || !(behind(boxes[j], boxes[i]) && !behind(boxes[i], boxes[j])) }
            }
            let pool = free.isEmpty ? pending : free
            let next = pool.min { centre(boxes[$0]) < centre(boxes[$1]) }!
            order.append(items[next])
            pending.removeAll { $0 == next }
        }
        return order
    }
}

/// A projection with its scale and origin baked in (the skill's `createIso`).
struct Iso {
    var scale: Double = 1
    var origin: CGPoint = .zero

    /// One world point on screen.
    func iso(_ x: Double, _ y: Double, _ z: Double = 0) -> CGPoint {
        CGPoint(x: origin.x + (x - y) * IsoKernel.cos30 * scale, y: origin.y + ((x + y) / 2 - z) * scale)
    }

    func pathOf(_ points: [CGPoint], close: Bool = true) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for p in points.dropFirst() { path.addLine(to: p) }
        if close { path.closeSubpath() }
        return path
    }

    /// A line between two screen points.
    func seg(_ a: CGPoint, _ b: CGPoint) -> Path {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        return path
    }

    /// A polygon through world points. Give a face on a side its fixed x or y in every corner.
    func face(_ corners: [(Double, Double, Double)]) -> Path {
        pathOf(corners.map { iso($0.0, $0.1, $0.2) })
    }

    /// A flat rectangle at height z.
    func quad(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ z: Double) -> Path {
        face([(x, y, z), (x + w, y, z), (x + w, y + d, z), (x, y + d, z)])
    }

    /// The outline of a rounded rectangle at height z.
    func outline(_ x: Double, _ y: Double, _ w: Double, _ d: Double, _ r: Double, _ z: Double) -> Path {
        pathOf(IsoKernel.rrect(x, y, w, d, r).points.map { iso($0.0, $0.1, z) })
    }

    /// A solid box, rounded or not. `frontEdge: false` leaves out the upright line at the front
    /// corner, for shapes with no corner there.
    func slab(_ b: IsoBox, frontEdge: Bool = true) -> IsoFaces {
        let (points, mid, split) = IsoKernel.rrect(b.x, b.y, b.w, b.d, b.r)
        let front = Array(points[0...split])
        let low = front.map { iso($0.0, $0.1, b.z) }
        let high = front.map { iso($0.0, $0.1, b.z + b.h) }
        var edges = pathOf(low, close: false)
        for i in frontEdge ? [0, mid, split] : [0, split] { edges.addPath(seg(low[i], high[i])) }
        return IsoFaces(
            left: pathOf(Array(low[0...mid]) + high[0...mid].reversed()),
            right: pathOf(Array(low[mid...]) + high[mid...].reversed()),
            edges: edges,
            top: pathOf(points.map { iso($0.0, $0.1, b.z + b.h) }))
    }

    /// An upright cylinder centred on (x, y): a disk, a post, a capsule.
    func cylinder(x: Double, y: Double, z: Double, radius: Double, h: Double) -> IsoFaces {
        slab(IsoBox(x: x - radius, y: y - radius, z: z, w: 2 * radius, d: 2 * radius, h: h, r: radius), frontEdge: false)
    }

    /// A box open at the top: an enclosure, a tray, a bay. Paint `outer`, then the inside clipped to
    /// `rim` (innerRight, innerLeft, floor, innerEdges, then the contents), then `rim` as a stroke.
    struct OpenBox {
        var outer: IsoFaces
        var rim: Path
        /// The far wall that faces +x. Shade it like a right face.
        var innerRight: Path
        /// The far wall that faces +y. Shade it like a left face.
        var innerLeft: Path
        var floor: Path
        var innerEdges: Path
        /// The inside, for placing contents.
        var inside: IsoBox
    }

    func openBox(_ b: IsoBox, wall: Double, floor: Double) -> OpenBox {
        let (ix, iy, iw, id) = (b.x + wall, b.y + wall, b.w - 2 * wall, b.d - 2 * wall)
        let (low, high) = (b.z + floor, b.z + b.h)
        let corner = iso(ix, iy, low)
        var edges = seg(corner, iso(ix, iy + id, low))
        edges.addPath(seg(corner, iso(ix + iw, iy, low)))
        edges.addPath(seg(corner, iso(ix, iy, high)))
        return OpenBox(
            outer: slab(IsoBox(x: b.x, y: b.y, z: b.z, w: b.w, d: b.d, h: b.h)),
            rim: outline(ix, iy, iw, id, 0, high),
            innerRight: face([(ix, iy, high), (ix, iy + id, high), (ix, iy + id, low), (ix, iy, low)]),
            innerLeft: face([(ix, iy, high), (ix + iw, iy, high), (ix + iw, iy, low), (ix, iy, low)]),
            floor: quad(ix, iy, iw, id, low),
            innerEdges: edges,
            inside: IsoBox(x: ix, y: iy, z: low, w: iw, d: id, h: high - low))
    }

    /// Any outline on the ground plane, raised from z by h: a key, a bracket. Only the walls that
    /// face the viewer are drawn. `left` holds those that face along y, `right` those that face along x.
    func extrude(_ points: [(Double, Double)], z: Double, h: Double) -> IsoFaces {
        let count = points.count
        var area = 0.0
        for i in 0..<count {
            let a = points[i], b = points[(i + 1) % count]
            area += a.0 * b.1 - b.0 * a.1
        }
        let sign: Double = area > 0 ? 1 : area < 0 ? -1 : 0
        struct Wall { var a: (Double, Double), b: (Double, Double), nx: Double, ny: Double, seen: Bool }
        let walls: [Wall] = (0..<count).map { i in
            let a = points[i], b = points[(i + 1) % count]
            let nx = (b.1 - a.1) * sign, ny = (a.0 - b.0) * sign
            return Wall(a: a, b: b, nx: nx, ny: ny, seen: nx + ny > 1e-6)
        }
        var left = Path(), right = Path(), edges = Path()
        for (i, wall) in walls.enumerated() {
            let (ax, ay) = wall.a
            if wall.seen {
                let (bx, by) = wall.b
                let side = pathOf([iso(ax, ay, z), iso(bx, by, z), iso(bx, by, z + h), iso(ax, ay, z + h)])
                if abs(wall.nx) > abs(wall.ny) { right.addPath(side) } else { left.addPath(side) }
                edges.addPath(seg(iso(ax, ay, z), iso(bx, by, z)))
            }
            // A corner gets an upright edge where a wall comes into view, or where two walls in view
            // meet at more than a slight bend.
            let prev = walls[(i - 1 + count) % count]
            let turn = abs(atan2(prev.nx * wall.ny - prev.ny * wall.nx, prev.nx * wall.nx + prev.ny * wall.ny))
            if wall.seen != prev.seen || (wall.seen && turn > 0.5) {
                edges.addPath(seg(iso(ax, ay, z), iso(ax, ay, z + h)))
            }
        }
        return IsoFaces(left: left, right: right, edges: edges, top: pathOf(points.map { iso($0.0, $0.1, z + h) }))
    }

    /// A circle of radius r around a world point, lying in a plane: `.x` for a face that looks along
    /// x, `.y` for a face that looks along y, `.z` for a flat circle.
    func ring(_ plane: IsoPlane, _ c: (Double, Double, Double), _ r: Double, n: Int = 32) -> Path {
        pathOf((0..<n).map { k in
            let angle = Double(k) / Double(n) * 2 * .pi
            let (u, v) = (r * cos(angle), r * sin(angle))
            switch plane {
            case .x: return iso(c.0, c.1 + u, c.2 + v)
            case .y: return iso(c.0 + u, c.1, c.2 + v)
            case .z: return iso(c.0 + u, c.1 + v, c.2)
            }
        })
    }

    /// The transform that lays a 2D drawing, such as text, flat on a top at a world point. Its units
    /// become world units and it reads along +x.
    func onPlane(top p: (Double, Double, Double)) -> CGAffineTransform {
        let o = iso(p.0, p.1, p.2)
        let along = iso(p.0 + 1, p.1, p.2), down = iso(p.0, p.1 + 1, p.2)
        return CGAffineTransform(a: along.x - o.x, b: along.y - o.y, c: down.x - o.x, d: down.y - o.y, tx: o.x, ty: o.y)
    }

    /// The transform for the face toward +y (the "left" face): reads along +x, upright.
    func onPlane(left p: (Double, Double, Double)) -> CGAffineTransform {
        let o = iso(p.0, p.1, p.2)
        let along = iso(p.0 + 1, p.1, p.2), down = iso(p.0, p.1, p.2 - 1)
        return CGAffineTransform(a: along.x - o.x, b: along.y - o.y, c: down.x - o.x, d: down.y - o.y, tx: o.x, ty: o.y)
    }
}
