import Foundation

/// What grows out of one place on a crystal's arm: a pair of twigs (one to each side) or a small six-sided plate.
public enum SnowBranch: Int, CaseIterable, Sendable {
    case none, short, long, plate

    public var name: String {
        switch self {
        case .none: return "dal yok"
        case .short: return "kısa dal"
        case .long: return "uzun dal"
        case .plate: return "plaka"
        }
    }
}

/// One arm, from the centre outwards. All six arms of a crystal are this same arm: that is its sixfold symmetry.
public struct SnowArm: Equatable, Hashable, Sendable {
    /// Inner place first; two or three places.
    public var branches: [SnowBranch]

    public init(_ branches: [SnowBranch]) { self.branches = branches }

    /// The places' names, inner first.
    public static func placeNames(_ count: Int) -> [String] {
        count <= 2 ? ["içte", "dışta"] : ["içte", "ortada", "dışta"]
    }

    /// The arm in words, so it can be told without seeing it.
    public var summary: String {
        zip(Self.placeNames(branches.count), branches).map { "\($0) \($1.name)" }.joined(separator: ", ")
    }

    /// In how many places the two arms differ.
    public func differences(from other: SnowArm) -> Int {
        zip(branches, other.branches).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
    }
}

/// A point of the flat crystal: the centre is (0, 0), up is +y and an arm is one unit long.
public struct SnowPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    /// Turned counter-clockwise about the centre.
    public func turned(by degrees: Double) -> SnowPoint {
        let a = degrees * .pi / 180
        return SnowPoint(x * cos(a) - y * sin(a), x * sin(a) + y * cos(a))
    }
}

public typealias SnowPolygon = [SnowPoint]

/// The drawn shape of a crystal, shared by the game's pictures and the tests.
public enum SnowGeometry {
    public static let armCount = 6
    /// The centre plate's corners point along the arms.
    public static let coreRadius = 0.16
    static let shaftHalfWidth = 0.045
    static let pieceOverlap = 0.008
    static let twigHalfWidth = 0.025
    static let plateRadius = 0.095
    /// A ring turns by this much at a time; four turns bring it back to looking the same (the arms repeat every 60°).
    public static let turnDegrees = 15.0
    public static let turnsPerArm = 4

    public static var core: SnowPolygon { hexagon(at: SnowPoint(0, 0), radius: coreRadius) }

    /// Where the places are along an arm.
    public static func places(_ count: Int) -> [Double] {
        count <= 2 ? [0.44, 0.74] : [0.36, 0.58, 0.80]
    }

    /// Where the arm is cut into rings, from the centre to the tip (one ring for each place).
    public static func ringEdges(_ count: Int) -> [Double] {
        count <= 2 ? [0.12, 0.60, 1.0] : [0.12, 0.47, 0.69, 1.0]
    }

    /// One ring's piece of an arm pointing up: its length of shaft, what grows there, and the tip on the last ring.
    public static func armPart(_ arm: SnowArm, ring: Int) -> [SnowPolygon] {
        let edges = ringEdges(arm.branches.count)
        guard ring >= 0, ring < arm.branches.count else { return [] }
        // Each piece starts a little inside the one before it: edges that only touch leave a hairline when drawn.
        let start = edges[ring] - (ring > 0 ? pieceOverlap : 0)
        var shapes = [strip(from: SnowPoint(0, start), to: SnowPoint(0, edges[ring + 1]), halfWidth: shaftHalfWidth)]
        shapes += growth(arm.branches[ring], place: ring, of: arm.branches.count)
        if ring == arm.branches.count - 1 { shapes.append(hexagon(at: SnowPoint(0, 1), radius: 0.07)) }
        return shapes
    }

    /// What grows at one place of an arm pointing up (nothing for `.none`), without the arm itself.
    public static func growth(_ branch: SnowBranch, place: Int, of count: Int) -> [SnowPolygon] {
        let spots = places(count)
        guard spots.indices.contains(place) else { return [] }
        let base = SnowPoint(0, spots[place])
        switch branch {
        case .none:
            return []
        case .short, .long:
            let length = branch == .short ? 0.14 : 0.27
            // Side branches leave the arm at 60°, as on real star-shaped crystals.
            return [-60.0, 60.0].map { side in
                let offset = SnowPoint(0, length).turned(by: side)
                return strip(from: base, to: SnowPoint(base.x + offset.x, base.y + offset.y), halfWidth: twigHalfWidth)
            }
        case .plate:
            return [hexagon(at: base, radius: plateRadius)]
        }
    }

    /// A whole arm pointing up.
    public static func arm(_ arm: SnowArm) -> [SnowPolygon] {
        arm.branches.indices.flatMap { armPart(arm, ring: $0) }
    }

    /// The angle of one of the six arms (0 points up, then every 60° counter-clockwise).
    public static func armAngle(_ index: Int) -> Double { Double(index) * 60 }

    /// The crystal: the centre plate and six arms. `turns` rotates the rings (in steps of `turnDegrees`); the arm at
    /// `missing` is left out.
    public static func crystal(_ arm: SnowArm, turns: [Int] = [], missing: Int? = nil) -> [SnowPolygon] {
        var shapes = [core]
        for index in 0..<armCount where index != missing {
            for ring in arm.branches.indices {
                let turn = ring < turns.count ? Double(turns[ring]) * turnDegrees : 0
                let angle = armAngle(index) + turn
                shapes += armPart(arm, ring: ring).map { polygon in polygon.map { $0.turned(by: angle) } }
            }
        }
        return shapes
    }

    /// The turned crystal ring by ring, the centre plate with the innermost: drawn in this order, every ring keeps
    /// its own outline where a long twig reaches into the next one.
    public static func ringPieces(_ arm: SnowArm, turns: [Int]) -> [[SnowPolygon]] {
        arm.branches.indices.map { ring in
            let turn = ring < turns.count ? Double(turns[ring]) * turnDegrees : 0
            let around = (0..<armCount).flatMap { index in
                armPart(arm, ring: ring).map { polygon in polygon.map { $0.turned(by: armAngle(index) + turn) } }
            }
            return ring == 0 ? [core] + around : around
        }
    }

    static func strip(from a: SnowPoint, to b: SnowPoint, halfWidth: Double) -> SnowPolygon {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max((dx * dx + dy * dy).squareRoot(), 1e-9)
        let px = -dy / length * halfWidth, py = dx / length * halfWidth
        return [SnowPoint(a.x + px, a.y + py), SnowPoint(b.x + px, b.y + py),
                SnowPoint(b.x - px, b.y - py), SnowPoint(a.x - px, a.y - py)]
    }

    /// Corners straight up and then every 60°.
    static func hexagon(at centre: SnowPoint, radius: Double) -> SnowPolygon {
        (0..<6).map { index in
            let corner = SnowPoint(0, radius).turned(by: Double(index) * 60)
            return SnowPoint(centre.x + corner.x, centre.y + corner.y)
        }
    }
}

/// How the finished crystal is being looked at: turned left or right (yaw) and tipped up or down (pitch), in degrees.
/// It is a thin plate, so it is seen from the front half of the room only.
public struct SnowPose: Equatable, Sendable {
    public static let maxYaw = 70.0
    public static let maxPitch = 60.0
    /// The plate's thickness, in arm lengths.
    public static let thickness = 0.12

    public private(set) var yaw: Double
    public private(set) var pitch: Double

    public init(yaw: Double = -18, pitch: Double = 14) {
        self.yaw = max(-Self.maxYaw, min(Self.maxYaw, yaw))
        self.pitch = max(-Self.maxPitch, min(Self.maxPitch, pitch))
    }

    public func turned(yawBy dy: Double, pitchBy dp: Double) -> SnowPose { SnowPose(yaw: yaw + dy, pitch: pitch + dp) }

    /// Where a point of the crystal lands on the flat screen (+y still up); `depth` is towards (+) or away from the
    /// viewer. `front` picks the face of the plate.
    public func project(_ point: SnowPoint, front: Bool) -> (point: SnowPoint, depth: Double) {
        let z = (front ? 0.5 : -0.5) * Self.thickness
        let a = yaw * .pi / 180, b = pitch * .pi / 180
        let x = point.x * cos(a) + z * sin(a)
        let z1 = -point.x * sin(a) + z * cos(a)
        let y = point.y * cos(b) - z1 * sin(b)
        let depth = point.y * sin(b) + z1 * cos(b)
        return (SnowPoint(x, y), depth)
    }
}
