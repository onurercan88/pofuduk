import Foundation

/// Where one island floats, and how big it is.
public struct SkyIslandPlacement: Equatable, Sendable {
    public let island: SkyIsland
    /// Centre of the island's top surface.
    public let position: SkyVec3
    public let radius: Float
    /// Starts the island's gentle bobbing at a different moment from its neighbours.
    public let bobPhase: Float
}

/// A rainbow bridge from the square to an island.
public struct SkyBridge: Equatable, Sendable {
    public let island: SkyIsland
    public let start: SkyVec3
    public let end: SkyVec3

    /// The bridge's own axes: along the deck, up (the arch bows this way) and across the deck, which stays level.
    public var axes: (along: SkyVec3, up: SkyVec3, side: SkyVec3) {
        let along = (end - start).normalized
        let side = along.cross(SkyVec3(0, 1, 0)).normalized
        return (along, side.cross(along), side)
    }
}

/// The Sky Square: Pofuduk's platform in the middle, five islands around it at different heights and distances
/// (the camera looks from +z towards -z, so the island at the back is the farthest and the highest).
public enum SkyWorldLayout {
    public static let squareRadius: Float = 1.0
    public static let squarePosition = SkyVec3(0, 0, 0)
    /// An island's top is a ball of its radius, squashed to this much of its height.
    public static let islandDome: Float = 0.24

    /// Laid out for a tall phone screen: the islands climb upwards and away instead of spreading sideways.
    public static let placements: [SkyIslandPlacement] = [
        SkyIslandPlacement(island: .sun, position: SkyVec3(-2.35, 0.1, -1.4), radius: 1.2, bobPhase: 0.0),
        SkyIslandPlacement(island: .rainforest, position: SkyVec3(2.4, -1.0, -2.0), radius: 1.2, bobPhase: 1.3),
        SkyIslandPlacement(island: .snow, position: SkyVec3(-1.9, 3.3, -4.8), radius: 1.2, bobPhase: 2.4),
        SkyIslandPlacement(island: .storm, position: SkyVec3(1.9, 3.9, -6.0), radius: 1.2, bobPhase: 3.5),
        SkyIslandPlacement(island: .rainbow, position: SkyVec3(0.0, 6.35, -8.6), radius: 1.4, bobPhase: 4.6)
    ]

    public static func placement(of island: SkyIsland) -> SkyIslandPlacement {
        // The table holds every island (checked by tests), so the fallback is never used.
        placements.first { $0.island == island } ?? placements[0]
    }

    /// One rainbow bridge per island, from the rim of the square to the rim of the island.
    public static var bridges: [SkyBridge] {
        placements.map { placement in
            let direction = SkyVec3(placement.position.x, 0, placement.position.z).normalized
            let startRim = squarePosition + direction * (squareRadius * 0.9)
            let toSquare = SkyVec3(-direction.x, 0, -direction.z)
            var end = placement.position + toSquare * (placement.radius * 0.9)
            end.y = placement.position.y
            return SkyBridge(island: placement.island, start: startRim, end: end)
        }
    }
}

/// Where the camera is and what it looks at.
public struct SkyCameraShot: Equatable, Sendable {
    public var position: SkyVec3
    public var target: SkyVec3
    /// Vertical field of view in degrees.
    public var fieldOfView: Float

    public init(position: SkyVec3, target: SkyVec3, fieldOfView: Float = 50) {
        self.position = position
        self.target = target
        self.fieldOfView = fieldOfView
    }
}

extension SkyCameraShot {
    /// Where a point lands on the screen: x and y from -1 to 1 (y up), `size` is how much of the screen's half
    /// height one metre covers there. nil when the point is behind the camera. `aspect` = width / height.
    public func project(_ point: SkyVec3, aspect: Float) -> (x: Float, y: Float, size: Float)? {
        let forward = (target - position).normalized
        let right = forward.cross(SkyVec3(0, 1, 0)).normalized
        let up = right.cross(forward)
        let rel = point - position
        let depth = rel.dot(forward)
        guard depth > 0.01 else { return nil }
        let t = tan(fieldOfView * .pi / 360)
        return (rel.dot(right) / (depth * t * aspect), rel.dot(up) / (depth * t), 1 / (depth * t))
    }
}

/// Camera positions for the square and the islands, and the blend between two of them.
public enum SkyCameraPlan {
    /// All five islands in view on a tall phone screen, Pofuduk in the lower middle.
    public static let overview = SkyCameraShot(position: SkyVec3(0, 3.8, 12.5), target: SkyVec3(0, 0.9, -3), fieldOfView: 62)

    /// Where the camera starts when the world opens: high above the clouds, then it comes down to Pofuduk.
    public static let arrival = SkyCameraShot(position: SkyVec3(0, 13, 19), target: SkyVec3(0, 2, 0), fieldOfView: 56)

    /// Close to Pofuduk (the invitation, the welcome, the characters screen).
    public static let character = SkyCameraShot(position: SkyVec3(0, 1.6, 5.2), target: SkyVec3(0, 0.7, 0), fieldOfView: 50)

    /// Looking at an island from the front, a little above, with the island in the upper half of the screen (the
    /// island card covers the lower part). From the square's side the near islands hid behind Pofuduk and the square.
    public static func shot(focusing island: SkyIsland) -> SkyCameraShot {
        let placement = SkyWorldLayout.placement(of: island)
        let target = placement.position + SkyVec3(0, -0.9, 0)   // room above for what stands on the island
        let position = target + SkyVec3(0, 2.0, 10.6)   // far enough that the tallest one fits
        return SkyCameraShot(position: position, target: target, fieldOfView: 46)
    }

    /// Smooth start and stop (smoothstep), `t` clamped to 0 ... 1.
    public static func ease(_ t: Float) -> Float {
        let x = min(max(t, 0), 1)
        return x * x * (3 - 2 * x)
    }

    public static func blend(_ a: SkyCameraShot, _ b: SkyCameraShot, _ t: Float) -> SkyCameraShot {
        let e = ease(t)
        return SkyCameraShot(position: SkyVec3.lerp(a.position, b.position, e), target: SkyVec3.lerp(a.target, b.target, e),
                             fieldOfView: a.fieldOfView + (b.fieldOfView - a.fieldOfView) * e)
    }

    /// Seconds for a camera move. With Reduce Motion (or the player's own switch) the camera cuts at once.
    public static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0 : 1.4 }
}
