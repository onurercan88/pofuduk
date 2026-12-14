import Foundation

/// Where Pofuduk stands in the 3D world and how he flies between those places. The square is home; on a chosen
/// island he stands at the front of it, smaller, so the island stays in view behind him.
public enum SkyFlight {
    public struct Stand: Equatable, Sendable {
        public var position: SkyVec3
        public var scale: Float
        /// Straight up out of the ground under him; his shadow lies flat against it.
        public var up: SkyVec3

        public init(position: SkyVec3, scale: Float, up: SkyVec3 = SkyVec3(0, 1, 0)) {
            self.position = position
            self.scale = scale
            self.up = up
        }
    }

    public static let square = Stand(position: SkyVec3(0, 1.0, 0), scale: 1.5)

    /// How far under his middle the shadow lies, at scale 1.
    public static let shadowDrop: Float = 0.5

    /// nil: back home on the square.
    public static func stand(on island: SkyIsland?) -> Stand {
        guard let island else { return square }
        let placement = SkyWorldLayout.placement(of: island)
        let radius = placement.radius
        // The island's top is a dome, so the ground at the front of it is lower than in the middle.
        let x = radius * 0.45, z = radius * 0.62
        let height = radius * SkyWorldLayout.islandDome
        let ground = height * (1 - (x * x + z * z) / (radius * radius)).squareRoot()
        let scale: Float = 0.9
        let feet = SkyVec3(x, ground + 0.01, z)
        return Stand(position: placement.position + feet + SkyVec3(0, shadowDrop * scale, 0), scale: scale,
                     up: SkyVec3(x / (radius * radius), ground / (height * height), z / (radius * radius)).normalized)
    }

    /// Seconds in the air; with Reduce Motion he is simply there.
    public static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0 : 1.4 }

    /// A soft arc from one place to the other, `t` from 0 to 1.
    public static func point(from: Stand, to: Stand, t: Float) -> Stand {
        let e = SkyCameraPlan.ease(t)
        var position = SkyVec3.lerp(from.position, to.position, e)
        let height = 0.35 + from.position.distance(to: to.position) * 0.12
        position.y += sin(e * .pi) * height
        return Stand(position: position, scale: from.scale + (to.scale - from.scale) * e,
                     up: SkyVec3.lerp(from.up, to.up, e).normalized)
    }
}

/// The small weather over each island: rain, snow, sparkles. Positions are worked out from the time, so nothing is
/// created or stored while the world runs.
public enum SkyIslandWeather {
    public enum Kind: Equatable, Sendable {
        case sparkles, rain, snow, stormRain, twinkles
    }

    public struct Particle: Equatable, Sendable {
        /// From the island's centre.
        public var offset: SkyVec3
        /// 0 (not seen) ... 1 (full size).
        public var size: Float
    }

    public static func kind(for island: SkyIsland) -> Kind {
        switch island {
        case .sun: return .sparkles
        case .rainforest: return .rain
        case .snow: return .snow
        case .storm: return .stormRain
        case .rainbow: return .twinkles
        }
    }

    /// How many there are at full effect density.
    public static func count(for kind: Kind) -> Int {
        switch kind {
        case .sparkles: return 8
        case .rain: return 16
        case .snow: return 18
        case .stormRain: return 12
        case .twinkles: return 10
        }
    }

    /// How high above the island's centre falling things start.
    static let ceiling: Float = 1.35
    /// Enough to keep a whole drop or flake behind a sign.
    static let behindSign: Float = 0.06

    public static func particle(_ kind: Kind, index: Int, time: Double, radius: Float) -> Particle {
        let a = fraction(Double(index) * 0.618_034 + 0.13)
        let b = fraction(Double(index) * 0.754_878 + 0.51)
        let angle = Float(a) * 2 * .pi
        let spread = radius * 0.85 * Float(b.squareRoot())
        let x = cos(angle) * spread, z = sin(angle) * spread
        let top = radius * 0.24
        switch kind {
        case .rain, .stormRain, .snow:
            let speed: Double = kind == .snow ? 0.22 : 0.85
            let fallen = Float(fraction(time * speed + a + b))
            let sway: Float = kind == .snow ? 0.09 * Float(sin(time * 1.3 + Double(index))) : 0
            let y = top + ceiling * (1 - fallen)
            // Fades in at the top and out just above the ground.
            let size = min(1, min(fallen, 1 - fallen) * 8)
            // Rain and snow fall past the island's name sign (at z = 0), so they keep behind it, but close behind:
            // further back the trees would hide most of them. The storm's sign hangs above its drops.
            let depth = kind == .stormRain ? z : -behindSign - abs(z) * 0.25
            return Particle(offset: SkyVec3(x + sway, y, depth), size: size)
        case .sparkles, .twinkles:
            let y = top + 0.35 + Float(fraction(Double(index) * 0.381_966)) * 1.1
            let pulse = Float(sin(time * 2.2 + a * 12))
            // The rainbow's sign hangs low, so its stars keep behind it.
            return Particle(offset: SkyVec3(x * 1.1, y, kind == .twinkles ? -abs(z) : z), size: max(0, 0.35 + 0.65 * pulse))
        }
    }

    /// The storm's bolts blink twice now and then (never a fast strobe).
    public static func boltsShow(at time: Double) -> Bool {
        let phase = time.truncatingRemainder(dividingBy: 3.6)
        return !((phase > 2.9 && phase < 3.05) || (phase > 3.3 && phase < 3.45))
    }

    private static func fraction(_ value: Double) -> Double { value - value.rounded(.down) }
}
