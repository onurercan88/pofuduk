import Foundation

/// The home screen Pofuduk's face (the app's `FaceView` and sunglasses, drawn in a 200×200 space, y downwards) laid
/// onto the 3D body. Sizes and places are the flat ones, so the two faces are the same; the meshes follow the body's
/// surface, so the face turns with him. A change to the flat face has to be made here as well.
public enum PofudukFaceShapes {
    public typealias Point = SIMD2<Float>

    /// Design points per metre (the eyes are at x = ±0.17).
    public static let unitsPerMetre: Float = 147
    /// Height of the eyes (design y = 116) on the body.
    public static let eyeLine: Float = 0.11

    public static let eyeCentres: [Point] = [Point(75, 116), Point(125, 116)]
    public static let mouthCentre = Point(100, 145)
    public static let browCentre = Point(100, 91)
    public static let glassesCentre = Point(100, 111)

    public enum Mouth: Hashable, Sendable {
        case smile, frown, flat, oh, bigSmile
        /// Open while talking, 0 (barely) ... `talkOpenness.count - 1` (wide).
        case talking(Int)
    }

    static let talkOpenness: [Float] = [0.25, 0.45, 0.65, 0.85]

    // MARK: Which face a pose wears

    public static func mouth(for pose: PofudukPose) -> Mouth {
        if pose.smile >= 0.75, pose.mouthOpen >= 0.3 { return .bigSmile }
        if pose.mouthOpen > 0.28 {
            if pose.smile < 0.2 { return .oh }
            let level = Int((pose.mouthOpen - 0.15) / 0.2)
            return .talking(min(max(level, 0), talkOpenness.count - 1))
        }
        if pose.smile < -0.3 { return .frown }
        return pose.smile < 0.2 ? .flat : .smile
    }

    /// Laughing ∩ eyes, as on the home screen.
    public static func hasHappyEyes(_ pose: PofudukPose) -> Bool { pose.smile >= 0.9 && pose.mouthOpen >= 0.3 }
    public static func hasWideEyes(_ pose: PofudukPose) -> Bool { pose.smile < 0.05 && pose.mouthOpen > 0.5 }
    public static func hasWorriedBrows(_ pose: PofudukPose) -> Bool { pose.smile <= -0.5 }

    /// The body's surface under a design point, lifted towards the camera.
    public static func surface(_ point: Point, lift: Float = 0) -> SkyVec3 {
        let x = (point.x - 100) / unitsPerMetre
        let y = eyeLine + (116 - point.y) / unitsPerMetre
        return SkyVec3(x, y, (PofudukCloudShape.frontZ(x: x, y: y) ?? 0.2) + lift)
    }

    // MARK: Pieces (positions are relative to `surface(anchor)`)

    /// An open eye, the 22×30 capsule. `open` squashes it for a blink; `size` 1.18 is the wide eye. Anchor: its centre.
    public static func eye(_ centre: Point, open: Float = 1, size: Float = 1) -> CloudMesh {
        let capsule = roundedRect(centre, width: 22 * size, height: 30 * size, radius: 11 * size)
        let squashed = capsule.map { Point($0.x, centre.y + ($0.y - centre.y) * open) }
        return fill(squashed, anchor: centre, lift: 0.008)
    }

    /// The two white glints of one eye. Anchor: the eye's centre. Flat and in front of the whole eye: they move with
    /// the look and the blink (`glintShift`), and following the curved body they would slip behind it.
    public static func glints(_ eye: Point) -> CloudMesh {
        var mesh = fill(ellipse(eye + Point(-4, -7), 4.5, 4.5, steps: 12), anchor: eye, lift: 0)
        merge(fill(ellipse(eye + Point(4, 6), 2, 2, steps: 10), anchor: eye, lift: 0), into: &mesh)
        var front = surface(eye).z
        for dx in -2...2 {
            for dy in -3...3 { front = max(front, surface(eye + Point(Float(dx) * 6, Float(dy) * 5)).z) }
        }
        let depth = front + 0.012 - surface(eye).z
        for index in mesh.positions.indices { mesh.positions[index].z = depth }
        return mesh
    }

    /// Where the glints go from the eye's centre for a look (-1 ... 1) with the eye this far open.
    public static func glintShift(lookX: Float, lookY: Float, open: Float) -> SkyVec3 {
        SkyVec3(lookX * 4 / unitsPerMetre, lookY * 5 * open / unitsPerMetre, 0)
    }

    /// The laughing eye. Anchor: the eye's centre.
    public static func happyEye(_ centre: Point) -> CloudMesh {
        let arc = curve(centre + Point(-12, 5.5), centre + Point(0, -16.5), centre + Point(12, 5.5))
        return stroke(arc, width: 4.5, anchor: centre, lift: 0.008)
    }

    /// Worried brows. Anchor: `browCentre`.
    public static func brows() -> CloudMesh {
        var mesh = stroke([Point(62, 94), Point(84, 88)], width: 4, anchor: browCentre, lift: 0.008)
        merge(stroke([Point(138, 94), Point(116, 88)], width: 4, anchor: browCentre, lift: 0.008), into: &mesh)
        return mesh
    }

    /// Both cheeks as one mesh. Anchor: `mouthCentre`.
    public static func cheeks(rx: Float, ry: Float, lift: Float) -> CloudMesh {
        var mesh = fill(ellipse(Point(54, 138), rx, ry), anchor: mouthCentre, lift: lift)
        merge(fill(ellipse(Point(146, 138), rx, ry), anchor: mouthCentre, lift: lift), into: &mesh)
        return mesh
    }

    /// Anchor: `mouthCentre`.
    public static func lips(_ mouth: Mouth) -> CloudMesh {
        let c = mouthCentre
        let lift: Float = 0.008
        switch mouth {
        case .smile:
            return stroke(curve(c + Point(-13, -5), c + Point(0, 15), c + Point(13, -5)), width: 4, anchor: c, lift: lift)
        case .frown:
            return stroke(curve(c + Point(-11, 4), c + Point(0, -12), c + Point(11, 4)), width: 4, anchor: c, lift: lift)
        case .flat:
            return fill(roundedRect(c, width: 20, height: 4, radius: 2), anchor: c, lift: lift)
        case .oh:
            return fill(ellipse(c, 5.5, 6.5), anchor: c, lift: lift)
        case .bigSmile:
            // The D shape: this curve, closed by the straight top edge.
            return fill(curve(c + Point(15, -8), c + Point(0, 22.4), c + Point(-15, -8)), anchor: c, lift: lift)
        case .talking(let level):
            return fill(ellipse(c, 12, (3 + 17 * openness(level)) / 2), anchor: c, lift: lift)
        }
    }

    /// The tongue of the two open mouths, cut to the mouth's outline. Anchor: `mouthCentre`.
    public static func tongue(_ mouth: Mouth) -> CloudMesh? {
        let c = mouthCentre
        let outline: [Point]
        switch mouth {
        case .bigSmile:
            outline = ellipse(c + Point(0, 5), 7, 3).map { p -> Point in
                let k = (p.x - c.x) / 15
                return Point(p.x, min(p.y, c.y + 7.2 - 15.2 * k * k))
            }
        case .talking(let level):
            let open = openness(level)
            let half = (3 + 17 * open) / 2
            outline = ellipse(c + Point(0, 5 * open), 6, max(2, 6 * open) / 2).map { p -> Point in
                let k = (p.x - c.x) / 12
                let edge = half * max(0, 1 - k * k).squareRoot()
                return Point(p.x, min(max(p.y, c.y - edge), c.y + edge))
            }
        default:
            return nil
        }
        return fill(outline, anchor: c, lift: 0.01)
    }

    /// The flat sunglasses: lenses, bridge, glints. Anchor of all three: `glassesCentre`.
    public static func sunglasses() -> (lenses: CloudMesh, bridge: CloudMesh, glints: CloudMesh) {
        var lenses = CloudMesh(), glints = CloudMesh()
        let angle: Float = -20 * .pi / 180
        for x: Float in [75, 125] {
            let lens = Point(x, 117)
            merge(fill(roundedRect(lens, width: 38, height: 28, radius: 12), anchor: glassesCentre, lift: 0.016),
                  into: &lenses)
            let centre = lens + Point(-6, -6)
            let tilted = roundedRect(centre, width: 14, height: 4, radius: 2).map { p -> Point in
                let d = p - centre
                return Point(centre.x + d.x * cos(angle) - d.y * sin(angle),
                             centre.y + d.x * sin(angle) + d.y * cos(angle))
            }
            merge(fill(tilted, anchor: glassesCentre, lift: 0.02), into: &glints)
        }
        let bridge = fill(roundedRect(glassesCentre, width: 16, height: 4, radius: 2), anchor: glassesCentre, lift: 0.017)
        return (lenses, bridge, glints)
    }

    // MARK: Outlines

    private static func openness(_ level: Int) -> Float { talkOpenness[min(max(level, 0), talkOpenness.count - 1)] }

    private static func ellipse(_ centre: Point, _ rx: Float, _ ry: Float, steps: Int = 24) -> [Point] {
        (0..<steps).map { i -> Point in
            let a = Float(i) / Float(steps) * 2 * .pi
            return Point(centre.x + rx * cos(a), centre.y + ry * sin(a))
        }
    }

    private static func roundedRect(_ centre: Point, width: Float, height: Float, radius: Float) -> [Point] {
        let r = min(radius, min(width, height) / 2)
        let dx = width / 2 - r, dy = height / 2 - r
        let corners: [Point] = [Point(dx, dy), Point(-dx, dy), Point(-dx, -dy), Point(dx, -dy)]
        var points: [Point] = []
        for (quarter, corner) in corners.enumerated() {
            for step in 0...6 {
                let a = (Float(quarter) + Float(step) / 6) * .pi / 2
                let middle = centre + corner
                points.append(Point(middle.x + r * cos(a), middle.y + r * sin(a)))
            }
        }
        return points
    }

    /// A quadratic curve, as SwiftUI's `addQuadCurve`.
    private static func curve(_ a: Point, _ control: Point, _ b: Point) -> [Point] {
        (0...16).map { i -> Point in
            let t = Float(i) / 16, u = 1 - t
            let first = a * (u * u)
            let second = control * (2 * u * t)
            let third = b * (t * t)
            return first + second + third
        }
    }

    /// Cuts long straight edges up, so a flat piece never sinks into the round body.
    private static func densified(_ points: [Point], closed: Bool) -> [Point] {
        guard points.count > 1 else { return points }
        var result: [Point] = []
        let edges = closed ? points.count : points.count - 1
        for i in 0..<edges {
            let a = points[i]
            let d = points[(i + 1) % points.count] - a
            let length = (d.x * d.x + d.y * d.y).squareRoot()
            let pieces = max(1, Int((length / 4).rounded(.up)))
            for step in 0..<pieces { result.append(a + d * (Float(step) / Float(pieces))) }
        }
        if !closed { result.append(points[points.count - 1]) }
        return result
    }

    // MARK: Meshes

    /// A filled convex (or star-shaped) outline: rings from its middle outwards.
    private static func fill(_ outline: [Point], anchor: Point, lift: Float) -> CloudMesh {
        var mesh = CloudMesh()
        let rim = densified(outline, closed: true)
        let count = rim.count
        guard count >= 3 else { return mesh }
        var middle = Point(0, 0)
        for p in rim { middle += p }
        middle /= Float(count)
        let origin = surface(anchor)
        let rings = 4
        add(middle, to: &mesh, origin: origin, lift: lift)
        for ring in 1...rings {
            let k = Float(ring) / Float(rings)
            for p in rim { add(middle + (p - middle) * k, to: &mesh, origin: origin, lift: lift) }
        }
        for i in 0..<count {
            let j = (i + 1) % count
            triangle(&mesh, 0, 1 + i, 1 + j)
            for ring in 1..<rings {
                let inner = 1 + (ring - 1) * count, outer = 1 + ring * count
                triangle(&mesh, inner + i, outer + i, outer + j)
                triangle(&mesh, inner + i, outer + j, inner + j)
            }
        }
        return mesh
    }

    /// A line with round ends, like SwiftUI's `.round` line cap.
    private static func stroke(_ line: [Point], width: Float, anchor: Point, lift: Float) -> CloudMesh {
        var mesh = CloudMesh()
        let path = densified(line, closed: false)
        guard path.count > 1 else { return mesh }
        let origin = surface(anchor)
        for i in 0..<path.count {
            let along = path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)]
            let length = max(0.0001, (along.x * along.x + along.y * along.y).squareRoot())
            let side = Point(-along.y, along.x) * (width / 2 / length)
            add(path[i] - side, to: &mesh, origin: origin, lift: lift)
            add(path[i], to: &mesh, origin: origin, lift: lift)
            add(path[i] + side, to: &mesh, origin: origin, lift: lift)
        }
        for i in 0..<(path.count - 1) {
            for column in 0..<2 {
                let a = i * 3 + column, b = a + 3
                triangle(&mesh, a, b, b + 1)
                triangle(&mesh, a, b + 1, a + 1)
            }
        }
        for end in [path[0], path[path.count - 1]] {
            merge(fill(ellipse(end, width / 2, width / 2, steps: 10), anchor: anchor, lift: lift), into: &mesh)
        }
        return mesh
    }

    private static func add(_ point: Point, to mesh: inout CloudMesh, origin: SkyVec3, lift: Float) {
        mesh.positions.append(surface(point, lift: lift) - origin)
        mesh.normals.append(SkyVec3(0, 0, 1))
        mesh.uvs.append(0)
        mesh.uvs.append(0)
    }

    /// Every triangle faces the camera (+z), whichever way its corners were given.
    private static func triangle(_ mesh: inout CloudMesh, _ a: Int, _ b: Int, _ c: Int) {
        let p = mesh.positions[a], q = mesh.positions[b], r = mesh.positions[c]
        let turn = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        mesh.indices.append(UInt32(a))
        mesh.indices.append(UInt32(turn >= 0 ? b : c))
        mesh.indices.append(UInt32(turn >= 0 ? c : b))
    }

    private static func merge(_ other: CloudMesh, into mesh: inout CloudMesh) {
        let base = UInt32(mesh.positions.count)
        mesh.positions += other.positions
        mesh.normals += other.normals
        mesh.uvs += other.uvs
        mesh.indices += other.indices.map { $0 + base }
    }
}
