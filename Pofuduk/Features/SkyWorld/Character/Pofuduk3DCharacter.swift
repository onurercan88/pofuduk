import RealityKit
import UIKit
import simd
import PofudukCore

/// Pofuduk in 3D, built from independent entities: the soft cloud body (one smooth mesh from the core), eyes with
/// highlights, cheeks, a mouth, and accessory slots. Every part is its own entity, so a hand-made USDZ model can
/// replace the procedural one later without changing anything that drives it (`apply(_:...)` takes the same pose).
@MainActor
final class Pofuduk3DCharacter {
    /// Put this one into the scene.
    let root = Entity()
    private let bodyPivot = Entity()
    private let bodyModel: ModelEntity
    private var faded = false
    private let face = Entity()
    private let eyes: [ModelEntity]
    private let highlights: [ModelEntity]
    private let cheeks: [ModelEntity]
    private let mouthLine: ModelEntity
    private let mouthOpen: ModelEntity
    private let accessoryRoot = Entity()
    private var wings: [Entity] = []
    private let shadow: ModelEntity

    private static let bodyColor = UIColor(red: 0.97, green: 0.97, blue: 1.0, alpha: 1)
    private static let fadedColor = UIColor(red: 0.70, green: 0.70, blue: 0.90, alpha: 1)
    private static let eyeX: Float = 0.17
    private static let eyeY: Float = 0.09
    private static let smileLevels: [Float] = [-0.8, -0.4, 0, 0.4, 0.8]
    private static let mouthMeshes: [MeshResource?] = smileLevels.map {
        SkyWorldEntityFactory.meshResource(SkyShapeMeshes.crescent(width: 0.11, thickness: 0.012, curve: $0))
    }
    private var mouthLevel = -1
    private(set) var outfit: [SkyAccessory] = []

    init() {
        let factory = SkyWorldEntityFactory.self
        bodyModel = factory.part(factory.pofudukBody, factory.material(Self.bodyColor, roughness: 0.95), name: "pofuduk.body")
        bodyPivot.addChild(bodyModel)

        let frontEye = PofudukCloudShape.frontZ(x: Self.eyeX, y: Self.eyeY) ?? 0.36
        let frontCheek = PofudukCloudShape.frontZ(x: 0.30, y: -0.05) ?? 0.32
        let frontMouth = PofudukCloudShape.frontZ(x: 0, y: -0.08) ?? 0.37

        var eyeParts: [ModelEntity] = [], highlightParts: [ModelEntity] = [], cheekParts: [ModelEntity] = []
        for side: Float in [-1, 1] {
            let eye = factory.sphere(SkyWorldPalette.eye, radius: 1, at: SIMD3<Float>(side * Self.eyeX, Self.eyeY, frontEye - 0.004),
                                     stretch: SIMD3<Float>(0.052, 0.072, 0.03))
            let shine = factory.sphere(.white, radius: 0.018, at: SIMD3<Float>(side * Self.eyeX + 0.016, Self.eyeY + 0.026, frontEye + 0.022), glows: true)
            let cheek = factory.sphere(SkyWorldPalette.cheek, radius: 1, at: SIMD3<Float>(side * 0.30, -0.05, frontCheek - 0.004),
                                       stretch: SIMD3<Float>(0.06, 0.036, 0.016))
            face.addChild(eye); face.addChild(shine); face.addChild(cheek)
            eyeParts.append(eye); highlightParts.append(shine); cheekParts.append(cheek)
        }
        eyes = eyeParts; highlights = highlightParts; cheeks = cheekParts

        mouthLine = factory.part(Self.mouthMeshes[3], factory.unlit(SkyWorldPalette.mouth),
                                 position: SIMD3<Float>(0, -0.075, frontMouth + 0.004))
        mouthOpen = factory.sphere(SkyWorldPalette.mouth, radius: 1, at: SIMD3<Float>(0, -0.085, frontMouth - 0.002),
                                   stretch: SIMD3<Float>(0.05, 0.03, 0.02))
        mouthOpen.isEnabled = false
        face.addChild(mouthLine)
        face.addChild(mouthOpen)
        bodyPivot.addChild(face)
        bodyPivot.addChild(accessoryRoot)

        // A soft round shadow under him (a plain dark disc: no transparency needed).
        shadow = factory.sphere(SkyWorldPalette.shadow(on: nil), radius: 0.5,
                                at: SIMD3<Float>(0, -SkyFlight.shadowDrop, 0), stretch: SIMD3<Float>(1, 0.02, 0.8))
        root.addChild(shadow)
        root.addChild(bodyPivot)
        root.name = "pofuduk"
    }

    // MARK: Ground

    /// The shadow takes the colour of the place he is heading for.
    func tintShadow(_ color: UIColor) {
        shadow.model?.materials = [SkyWorldEntityFactory.material(color)]
    }

    /// Lays the shadow against the ground under him; in the air there is no ground, so no shadow.
    func setGround(up: SIMD3<Float>, landed: Bool) {
        shadow.isEnabled = landed
        shadow.orientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: up)
    }

    /// A paler body while a bump cannot touch him again (the flat drawing fades him).
    func setFaded(_ value: Bool) {
        guard value != faded else { return }
        faded = value
        bodyModel.model?.materials = [SkyWorldEntityFactory.material(value ? Self.fadedColor : Self.bodyColor, roughness: 0.95)]
    }

    // MARK: Pose

    /// Puts every part where the pose says. Cheap enough to call every frame.
    func apply(_ pose: PofudukPose, blink: Float, time: Double) {
        bodyPivot.position = pose.offset.simd
        let roll = simd_quatf(angle: pose.roll, axis: SIMD3<Float>(0, 0, 1))
        let yaw = simd_quatf(angle: pose.yaw, axis: SIMD3<Float>(0, 1, 0))
        let pitch = simd_quatf(angle: pose.pitch, axis: SIMD3<Float>(1, 0, 0))
        bodyPivot.orientation = roll * yaw * pitch
        bodyPivot.scale = pose.scale.simd
        shadow.scale = SIMD3<Float>(0.5, 0.01, 0.4) * max(0.4, 1 - pose.offset.y * 0.8)

        let open = max(0.06, min(1, pose.eyeOpen * blink))
        for (index, eye) in eyes.enumerated() {
            eye.scale = SIMD3<Float>(0.052, 0.072 * open, 0.03)
            let side: Float = index == 0 ? -1 : 1
            // The glint sinks with the closing eye and goes before it would stick out above it.
            highlights[index].position = SIMD3<Float>(side * Self.eyeX + 0.016 + pose.lookX * 0.012, Self.eyeY + (0.026 + pose.lookY * 0.012) * open,
                                                      highlights[index].position.z)
            let shine: Float = open > 0.55 ? 0.012 + 0.012 * pose.sparkle : 0
            highlights[index].scale = SIMD3<Float>(repeating: shine)
            let glow: Float = 0.6 + 0.6 * pose.cheekGlow
            cheeks[index].scale = SIMD3<Float>(0.06 * glow, 0.036 * glow, 0.016 * glow)
        }

        if pose.mouthOpen > 0.28 {
            mouthLine.isEnabled = false
            mouthOpen.isEnabled = true
            mouthOpen.scale = SIMD3<Float>(0.045 + 0.012 * max(0, pose.smile), 0.014 + 0.05 * pose.mouthOpen, 0.02)
        } else {
            mouthOpen.isEnabled = false
            mouthLine.isEnabled = true
            let level = Self.smileLevels.indices.min { abs(Self.smileLevels[$0] - pose.smile) < abs(Self.smileLevels[$1] - pose.smile) } ?? 3
            if level != mouthLevel, let mesh = Self.mouthMeshes[level] {
                mouthLine.model?.mesh = mesh
                mouthLevel = level
            }
        }

        if !wings.isEmpty {
            let flap = Float(sin(time * 9)) * 0.35
            wings[0].orientation = simd_quatf(angle: 0.5 + flap, axis: SIMD3<Float>(0, 0, 1))
            wings[1].orientation = simd_quatf(angle: -0.5 - flap, axis: SIMD3<Float>(0, 0, 1))
        }
    }

    // MARK: Accessories

    /// Wears exactly these (the island's outfit over what the player picked is resolved by `SkyOutfit`).
    func setOutfit(_ items: [SkyAccessory]) {
        guard items != outfit else { return }
        outfit = items
        for child in Array(accessoryRoot.children) { child.removeFromParent() }
        wings = []
        for item in items { accessoryRoot.addChild(accessory(item)) }
    }

    private func accessory(_ item: SkyAccessory) -> Entity {
        let f = SkyWorldEntityFactory.self
        let group = Entity()
        group.name = "accessory.\(item.rawValue)"
        let frontEye = PofudukCloudShape.frontZ(x: Self.eyeX, y: Self.eyeY) ?? 0.36
        switch item {
        case .sunglasses:
            let lens = UIColor(red: 0.10, green: 0.10, blue: 0.20, alpha: 1)
            for side: Float in [-1, 1] {
                group.addChild(f.sphere(lens, radius: 1, at: SIMD3<Float>(side * Self.eyeX, Self.eyeY, frontEye + 0.02), stretch: SIMD3<Float>(0.085, 0.065, 0.02)))
            }
            group.addChild(f.box(lens, size: SIMD3<Float>(0.19, 0.014, 0.014), at: SIMD3<Float>(0, Self.eyeY + 0.01, frontEye + 0.02)))
        case .rainCoat:
            let yellow = UIColor(red: 1.0, green: 0.84, blue: 0.25, alpha: 1)
            if let coat = f.coatMesh { group.addChild(f.part(coat, f.material(yellow))) }
            group.addChild(f.sphere(yellow, radius: 1, at: SIMD3<Float>(0, 0.50, -0.04), stretch: SIMD3<Float>(0.31, 0.18, 0.30)))   // the hood
            for y: Float in [-0.23, -0.30] {   // buttons
                guard let z = PofudukCloudShape.frontZ(x: 0, y: y) else { continue }
                group.addChild(f.sphere(SkyWorldPalette.cloudWhite, radius: 0.022, at: SIMD3<Float>(0, y, z + 0.018)))
            }
        case .scarf:
            let red = UIColor(red: 0.93, green: 0.36, blue: 0.40, alpha: 1)
            // Balls lying on the front of his body, so it goes round him instead of sticking out like a plank.
            for step in -14...14 {
                let x = Float(step) * 0.04
                guard let z = PofudukCloudShape.frontZ(x: x, y: -0.2) else { continue }
                group.addChild(f.sphere(red, radius: 0.052, at: SIMD3<Float>(x, -0.2, z)))
            }
            group.addChild(f.sphere(red, radius: 0.07, at: SIMD3<Float>(0.2, -0.2, 0.36)))
            let tail = f.box(red, size: SIMD3<Float>(0.07, 0.22, 0.03), at: SIMD3<Float>(0.24, -0.32, 0.36))
            tail.orientation = simd_quatf(angle: 0.25, axis: SIMD3<Float>(0, 0, 1))
            group.addChild(tail)
        case .beanie:
            let blue = UIColor(red: 0.33, green: 0.55, blue: 0.92, alpha: 1)
            group.addChild(f.sphere(blue, radius: 1, at: SIMD3<Float>(0, 0.63, 0), stretch: SIMD3<Float>(0.22, 0.14, 0.2)))
            group.addChild(f.sphere(SkyWorldPalette.cloudWhite, radius: 0.06, at: SIMD3<Float>(0, 0.78, 0)))
        case .umbrella:
            // The same coral canopy and brown crook as the flat one.
            let coral = UIColor(red: 1.0, green: 0.68, blue: 0.58, alpha: 1)
            let brown = UIColor(red: 0.55, green: 0.38, blue: 0.28, alpha: 1)
            let top = SIMD3<Float>(0.42, 0.72, 0.3)
            group.addChild(f.part(f.meshResource(SkyShapeMeshes.arch(radius: 0.13, width: 0.255, depth: 0.08)),
                                  f.material(coral), position: top))
            for x: Float in [-0.17, 0, 0.17] {   // the scalloped edge
                group.addChild(f.sphere(coral, radius: 0.085, at: top + SIMD3<Float>(x, 0, 0), stretch: SIMD3<Float>(1, 0.45, 0.5)))
            }
            group.addChild(f.sphere(coral, radius: 0.03, at: top + SIMD3<Float>(0, 0.27, 0)))
            group.addChild(f.box(brown, size: SIMD3<Float>(0.03, 0.42, 0.03), at: top - SIMD3<Float>(0, 0.21, 0)))
            let hook = f.part(f.meshResource(SkyShapeMeshes.arch(radius: 0.055, width: 0.03, depth: 0.03)), f.material(brown),
                              position: top + SIMD3<Float>(-0.055, -0.42, 0))
            hook.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 0, 1))
            group.addChild(hook)
        case .stormShield:
            // A ring around him: anything flat behind the body would not be seen from the front.
            let half = f.meshResource(SkyShapeMeshes.arch(radius: 1, width: 0.07, depth: 0.05, segments: 32))
            for turn: Float in [0, .pi] {
                let side = f.part(half, f.unlit(SkyWorldPalette.gold), position: SIMD3<Float>(0, 0.15, 0),
                                  scale: SIMD3<Float>(0.8, 0.63, 1))
                side.orientation = simd_quatf(angle: turn, axis: SIMD3<Float>(0, 0, 1))
                group.addChild(side)
            }
        case .rainbowHat:
            // Seven colours in rings, like the flat one: each smaller cone covers the top of the one below it.
            let hat = Entity()
            hat.position = SIMD3<Float>(0.03, 0.58, 0)
            hat.orientation = simd_quatf(angle: -0.18, axis: SIMD3<Float>(0, 0, 1))
            for (band, color) in SkyWorldPalette.rainbowBands.enumerated() {
                let rise = Float(band) * 0.04
                let width = 0.14 * (1 - rise / 0.32) + 0.004 * Float(band)
                hat.addChild(f.part(f.unitCone, f.material(color), position: SIMD3<Float>(0, rise, 0),
                                    scale: SIMD3<Float>(width, 0.32 - rise, width)))
            }
            group.addChild(hat)
            group.addChild(f.part(SkyWorldEntityFactory.starMesh, f.unlit(SkyWorldPalette.gold), position: SIMD3<Float>(0.07, 0.9, 0.0), scale: SIMD3<Float>(repeating: 0.45)))
        case .wings:
            for side: Float in [-1, 1] {
                let wing = Entity()
                wing.position = SIMD3<Float>(side * 0.46, 0.08, -0.22)
                wing.addChild(f.sphere(SkyWorldPalette.cloudPink, radius: 1, at: SIMD3<Float>(side * 0.17, 0.05, 0), stretch: SIMD3<Float>(0.2, 0.09, 0.03)))
                group.addChild(wing)
                wings.append(wing)
            }
        case .cloudTrail:
            for step in 1...3 {
                // Low and to one side, like the flat one: straight behind him it would be hidden.
                group.addChild(f.sphere(SkyWorldPalette.cloudWhite, radius: 0.16 - Float(step) * 0.03,
                                        at: SIMD3<Float>(-0.66 - Float(step) * 0.14, -0.22 - Float(step) * 0.04, -0.1)))
            }
        }
        return group
    }
}
