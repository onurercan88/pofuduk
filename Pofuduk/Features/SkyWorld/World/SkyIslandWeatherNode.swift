import RealityKit
import UIKit
import simd
import PofudukCore

/// The small weather over one island: a fixed set of entities that are only moved while the world runs.
@MainActor
final class SkyIslandWeatherNode {
    let root = Entity()
    private let kind: SkyIslandWeather.Kind
    private let radius: Float
    private var parts: [Entity] = []

    init(island: SkyIsland, radius: Float) {
        kind = SkyIslandWeather.kind(for: island)
        self.radius = radius
        for index in 0..<SkyIslandWeather.count(for: kind) {
            let part = Entity()
            part.addChild(Self.shape(kind, index: index))
            root.addChild(part)
            parts.append(part)
        }
    }

    /// `density` 0 ... 1 leaves some out; `still` holds them where they are (Reduce Motion).
    func update(time: Double, density: Float, still: Bool) {
        let shown = Int((Float(parts.count) * density).rounded())
        for (index, part) in parts.enumerated() {
            part.isEnabled = index < shown
            guard part.isEnabled else { continue }
            let particle = SkyIslandWeather.particle(kind, index: index, time: still ? 1.7 : time, radius: radius)
            part.position = particle.offset.simd
            part.scale = SIMD3<Float>(repeating: max(0.001, particle.size))
        }
    }

    private static func shape(_ kind: SkyIslandWeather.Kind, index: Int) -> ModelEntity {
        let factory = SkyWorldEntityFactory.self
        switch kind {
        case .rain:
            return factory.box(UIColor(red: 0.42, green: 0.68, blue: 0.98, alpha: 1), size: SIMD3<Float>(0.022, 0.13, 0.022), glows: true)
        case .stormRain:
            return factory.box(UIColor(red: 0.55, green: 0.52, blue: 0.86, alpha: 1), size: SIMD3<Float>(0.022, 0.15, 0.022), glows: true)
        case .snow:
            return factory.sphere(.white, radius: 0.042, glows: true)
        case .sparkles:
            return factory.part(factory.starMesh, factory.unlit(SkyWorldPalette.gold), scale: SIMD3<Float>(repeating: 0.3))
        case .twinkles:
            let color = SkyWorldPalette.rainbowBands[index % SkyWorldPalette.rainbowBands.count]
            return factory.part(factory.starMesh, factory.unlit(color), scale: SIMD3<Float>(repeating: 0.34))
        }
    }
}
