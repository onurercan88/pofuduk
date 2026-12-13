import Foundation

/// Where Pofuduk stands in the 3D world and how he flies between those places. The square is home; on a chosen
/// island he stands at the front of it, smaller, so the island stays in view behind him.
public enum SkyFlight {
    public struct Stand: Equatable, Sendable {
        public var position: SkyVec3
        public var scale: Float

        public init(position: SkyVec3, scale: Float) {
            self.position = position
            self.scale = scale
        }
    }

    public static let square = Stand(position: SkyVec3(0, 1.0, 0), scale: 1.5)

    /// nil: back home on the square.
    public static func stand(on island: SkyIsland?) -> Stand {
        guard let island else { return square }
        let placement = SkyWorldLayout.placement(of: island)
        let offset = SkyVec3(placement.radius * 0.45, placement.radius * 0.24 + 0.46, placement.radius * 0.62)
        return Stand(position: placement.position + offset, scale: 0.9)
    }

    /// Seconds in the air; with Reduce Motion he is simply there.
    public static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0 : 1.4 }

    /// A soft arc from one place to the other, `t` from 0 to 1.
    public static func point(from: Stand, to: Stand, t: Float) -> Stand {
        let e = SkyCameraPlan.ease(t)
        var position = SkyVec3.lerp(from.position, to.position, e)
        let height = 0.35 + from.position.distance(to: to.position) * 0.12
        position.y += sin(e * .pi) * height
        return Stand(position: position, scale: from.scale + (to.scale - from.scale) * e)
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
            return Particle(offset: SkyVec3(x + sway, y, z), size: size)
        case .sparkles, .twinkles:
            let y = top + 0.35 + Float(fraction(Double(index) * 0.381_966)) * 1.1
            let pulse = Float(sin(time * 2.2 + a * 12))
            return Particle(offset: SkyVec3(x * 1.1, y, z), size: max(0, 0.35 + 0.65 * pulse))
        }
    }

    /// The storm's bolts blink twice now and then (never a fast strobe).
    public static func boltsShow(at time: Double) -> Bool {
        let phase = time.truncatingRemainder(dividingBy: 3.6)
        return !((phase > 2.9 && phase < 3.05) || (phase > 3.3 && phase < 3.45))
    }

    private static func fraction(_ value: Double) -> Double { value - value.rounded(.down) }
}
