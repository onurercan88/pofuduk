import Foundation

/// The storm valley's field on screen, in points (origin top-left): far things small and high, near ones big and low.
/// The flat drawing and the 3D stage both use these numbers, so they show everything in the same place.
public struct StormFieldProjection: Equatable, Sendable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public var horizon: Double { height * 0.30 }
    public var playerY: Double { height * 0.66 }
    public var halfWidth: Double { width * 0.44 }
    public var centerX: Double { width / 2 }
    /// Pofuduk's side on screen, matched to the hit area (see `StormEscapeTuning.playerHalfWidth`).
    public var playerSide: Double { halfWidth * 0.55 }

    public func scale(depth: Double) -> Double { 1 - 0.66 * min(1, max(0, depth)) }

    public func point(x: Double, depth: Double) -> (x: Double, y: Double) {
        let t = pow(min(1, max(0, depth)), 0.85)
        return (centerX + x * halfWidth * scale(depth: depth), playerY - (playerY - horizon) * t)
    }

    /// A length of `units` field units at that depth, in points.
    public func length(_ units: Double, depth: Double) -> Double { units * halfWidth * scale(depth: depth) }

    /// A finger's horizontal position as a playing position, -1 ... 1.
    public func lane(forScreenX x: Double) -> Double {
        guard halfWidth > 0 else { return 0 }
        return max(-1, min(1, (x - centerX) / halfWidth))
    }
}

/// One thing in the valley as the 3D stage draws it.
public struct StormDrawn: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable { case hail, stormCloud, lightning, star, sun, shield, energy }
    /// Hazards and pickups are numbered separately; their kinds never overlap.
    public struct Key: Hashable, Sendable {
        public let kind: Kind
        public let id: Int
    }

    public let key: Key
    public let x: Double
    /// 1 far away ... 0 on Pofuduk's line. It is 0 the whole time the thing can touch him, so whatever hits him is
    /// seen exactly where the rules have it.
    public let depth: Double
    public let halfWidth: Double
    public let phase: StormHazardView.Phase
    /// 0 ... 1 through the warning (lightning).
    public let warningProgress: Double
    /// 1, then down to 0 just after it can no longer touch him.
    public let fade: Double

    public var id: Key { key }
    public var kind: Kind { key.kind }
}

public extension StormEscapeEngine {
    /// Everything on the field right now, for the 3D stage.
    var drawnObjects: [StormDrawn] {
        var things: [StormDrawn] = []
        let approach = tuning.approachTime
        let shrinkTime = 0.25
        for hazard in visibleHazards {
            guard let planned = plan.hazards.first(where: { $0.id == hazard.id }) else { continue }
            let kind: StormDrawn.Kind
            var depth = 0.0
            var fade = max(0, 1 - max(0, elapsed - planned.contactEnd) / shrinkTime)
            switch hazard.kind {
            case .lightning:
                kind = .lightning
                if hazard.phase == .passed { fade = 0 }
            case .hail, .stormCloud:
                kind = hazard.kind == .hail ? .hail : .stormCloud
                let contact = planned.contactDuration / 2 / approach
                depth = max(0, (hazard.depth - contact) / (1 - contact))
            }
            guard fade > 0 else { continue }
            things.append(StormDrawn(key: StormDrawn.Key(kind: kind, id: hazard.id), x: hazard.x, depth: depth,
                                     halfWidth: hazard.halfWidth, phase: hazard.phase,
                                     warningProgress: hazard.warningProgress, fade: fade))
        }
        for pickup in visiblePickups {
            // Pickups can be taken from 0.2 s before their arrival until 0.2 s after it.
            let contact = 0.2 / approach
            let fade = max(0, 1 - max(0, elapsed - (pickup.arrival + 0.2)) / shrinkTime)
            guard fade > 0 else { continue }
            let kind: StormDrawn.Kind
            switch pickup.kind {
            case .star: kind = .star
            case .sun: kind = .sun
            case .shield: kind = .shield
            case .energy: kind = .energy
            }
            things.append(StormDrawn(key: StormDrawn.Key(kind: kind, id: pickup.id), x: pickup.x,
                                     depth: max(0, (depth(of: pickup) - contact) / (1 - contact)),
                                     halfWidth: pickup.radius * 1.1, phase: .approaching, warningProgress: 0, fade: fade))
        }
        return things
    }
}

/// Places the 3D stage's things so that they appear exactly where the flat drawing has them: a camera at the origin
/// looking down -z, and each point of the screen carried out to a depth.
public struct StormSceneMapping: Equatable, Sendable {
    public static let verticalFieldOfView = 40.0
    /// The 3D Pofuduk is 0.66 m to each side; the rules give him 0.27 field units to each side.
    public static let metresPerLaneUnit = 0.66 / 0.27
    /// Hazards and pickups are drawn this much nearer (and smaller to match), so they show in front of him.
    public static let forwardBias = 0.7

    public let field: StormFieldProjection
    /// The camera's focal length, in points.
    public let focalLength: Double

    public init(field: StormFieldProjection, focalLength: Double) {
        self.field = field
        self.focalLength = focalLength
    }

    public static func focalLength(verticalFieldOfView: Double, height: Double) -> Double {
        height / 2 / tan(verticalFieldOfView * .pi / 360)
    }

    /// How far ahead of the camera Pofuduk's line is, in metres.
    public var playerViewDepth: Double { Self.metresPerLaneUnit * focalLength / max(1, field.halfWidth) }

    public func viewDepth(depth: Double) -> Double { playerViewDepth / field.scale(depth: depth) }

    /// The scene position seen at (`screenX`, `screenY`) from `viewDepth` metres, moved `towardCamera` metres nearer
    /// without moving on screen. Sizes there have to be multiplied by `shrink`.
    public func place(screenX: Double, screenY: Double, viewDepth: Double,
                      towardCamera: Double = 0) -> (position: SkyVec3, shrink: Float) {
        let x = (screenX - field.centerX) * viewDepth / focalLength
        let y = (field.height / 2 - screenY) * viewDepth / focalLength
        let near = max(1, viewDepth - towardCamera)
        let shrink = near / viewDepth
        return (SkyVec3(Float(x * shrink), Float(y * shrink), Float(-near)), Float(shrink))
    }

    /// The size in metres that looks `points` long at `viewDepth`.
    public func metres(points: Double, viewDepth: Double) -> Float { Float(points * viewDepth / focalLength) }
}

/// How the 3D stage dresses the valley.
public enum StormLook {
    /// How many of a kind the stage keeps ready (more than are ever on screen together).
    public static func capacity(_ kind: StormDrawn.Kind) -> Int {
        switch kind {
        case .hail, .stormCloud, .lightning: return 8
        case .star, .sun, .shield, .energy: return 4
        }
    }

    /// Nothing is drawn smaller than this (half its width, in points), as in the flat drawing.
    public static func minimumHalfPoints(_ kind: StormDrawn.Kind) -> Double {
        switch kind {
        case .hail: return 10
        case .stormCloud: return 14
        case .lightning: return 16
        case .star, .sun, .shield, .energy: return 13
        }
    }

    /// His movement in 3D. None of these carries him away from the spot the rules give him.
    public static func pose(mood: CharacterMood, dazed: Bool) -> PofudukAnimation {
        if dazed || mood == .surprised { return .surprised }
        if mood == .happy || mood == .celebrating { return .happy }
        return .floating
    }

    /// The bolt's corners from the top of the sky (t = 0) to the spot (t = 1): x in half widths off the spot.
    public static func boltPoints(steps: Int = 7) -> [(x: Double, t: Double)] {
        (0...max(1, steps)).map { step in
            let t = Double(step) / Double(max(1, steps))
            let x = step == 0 || step == max(1, steps) ? 0 : (step % 2 == 0 ? 0.35 : -0.35)
            return (x, t)
        }
    }

    /// Where wind arrow `index` is, as parts of the field (0 ... 1 across and down). It may start just off screen.
    public static func windStreak(_ index: Int, time: TimeInterval, direction: Double, still: Bool) -> (x: Double, y: Double) {
        let travel = still ? 0.5 : (time * 0.6 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
        let progress = direction > 0 ? travel : 1 - travel
        return (progress * 1.2 - 0.1, 0.12 + 0.09 * Double(index))
    }
    public static let windStreakCount = 9
}

public extension StormEscapePlan {
    /// The moment the showcase is shown at.
    static let showcaseTime: TimeInterval = 10

    /// One of everything, to be stopped at `showcaseTime` and looked at (the CI pictures of the 3D valley).
    static func showcase(tuning: StormEscapeTuning) -> StormEscapePlan {
        func hazard(_ id: Int, _ kind: StormHazardKind, x: Double, arrival: TimeInterval, half: Double) -> StormHazard {
            StormHazard(id: id, kind: kind, arrival: arrival, x: x, halfWidth: half,
                        contactDuration: kind == .lightning ? tuning.strikeDuration : 0.22, drift: 0,
                        warning: kind == .lightning ? tuning.lightningWarning : 0)
        }
        func pickup(_ id: Int, _ kind: StormPickupKind, x: Double, arrival: TimeInterval) -> StormPickup {
            StormPickup(id: id, kind: kind, arrival: arrival, x: x, radius: 0.09)
        }
        let now = showcaseTime
        return StormEscapePlan(
            tuning: tuning,
            hazards: [
                hazard(0, .hail, x: -0.55, arrival: now + 0.8, half: 0.09),
                hazard(1, .stormCloud, x: 0.5, arrival: now + 1.2, half: 0.2),
                hazard(2, .lightning, x: -0.4, arrival: now + 0.6, half: 0.12),
                hazard(3, .lightning, x: 0.75, arrival: now - 0.1, half: 0.12)
            ],
            winds: [StormWind(id: 0, start: now - 1, end: now + 2, push: max(0.5, tuning.windPush))],
            pickups: [
                // These two are collected on the way, so the shield and the protection are both on.
                pickup(0, .shield, x: 0, arrival: now - 2),
                pickup(1, .energy, x: 0, arrival: now - 1),
                pickup(2, .star, x: -0.3, arrival: now + 0.7),
                pickup(3, .sun, x: 0.3, arrival: now + 0.9),
                pickup(4, .shield, x: -0.75, arrival: now + 1.2),
                pickup(5, .energy, x: 0.8, arrival: now + 1.4)
            ],
            waves: [])
    }
}
