import RealityKit
import UIKit
import simd
import PofudukCore

/// The shapes of the 3D storm valley, each built at half-width 1 and then cloned and scaled. They are told apart by
/// shape first and colour second. Every shape faces +z (the camera).
@MainActor
enum StormEntityFactory {
    private typealias Make = SkyWorldEntityFactory

    private static let archMesh = Make.meshResource(SkyShapeMeshes.arch(radius: 1, width: 0.11, depth: 0.04))
    private static let frownMesh = Make.meshResource(SkyShapeMeshes.crescent(width: 0.18, thickness: 0.03, curve: -0.8))
    private static let sparkleMesh = Make.meshResource(SkyShapeMeshes.star(points: 4, outerRadius: 1, innerRadius: 0.28,
                                                                           thickness: 0.2))
    /// The umbrella pickup: a half disc for the canopy and a small one, upside down, for the handle's hook.
    private static let canopyMesh = Make.meshResource(SkyShapeMeshes.arch(radius: 0.5, width: 0.98, depth: 0.2))
    private static let hookMesh = Make.meshResource(SkyShapeMeshes.arch(radius: 0.2, width: 0.12, depth: 0.1))

    private static let navy = SkyWorldPalette.ui(0.10, 0.14, 0.40)
    private static let ice = SkyWorldPalette.ui(0.72, 0.89, 1.0)
    private static let cloudPurple = SkyWorldPalette.ui(0.34, 0.28, 0.54)
    private static let cloudEdge = SkyWorldPalette.ui(0.86, 0.82, 1.0)
    private static let deepPurple = SkyWorldPalette.ui(0.35, 0.12, 0.45)
    private static let boltYellow = SkyWorldPalette.ui(1.0, 0.90, 0.30)
    // Quieter than the things that can be touched: the warning patch, its dashed line and the wind.
    private static let warningGround = SkyWorldPalette.ui(0.67, 0.59, 0.44)
    private static let beamTint = SkyWorldPalette.ui(0.80, 0.75, 0.92)
    private static let windTint = SkyWorldPalette.ui(0.74, 0.71, 0.86)
    static let shieldPink = SkyWorldPalette.ui(1.0, 0.55, 0.75)
    static let protectionMint = SkyWorldPalette.ui(0.55, 0.95, 0.85)

    /// The bolt has this many pieces in each of its three layers.
    static let boltSteps = 7
    static let beamDots = 24

    static func template(_ kind: StormDrawn.Kind) -> Entity {
        switch kind {
        case .hail: return hail()
        case .stormCloud: return stormCloud()
        case .lightning: return lightning()
        case .star: return star()
        case .sun: return sun()
        case .shield: return umbrella()
        case .energy: return energy()
        }
    }

    // MARK: Hazards

    private static func hail() -> Entity {
        let root = Entity()
        // A round ball of ice, as the flat drawing has it (a cut stone would look like something to collect).
        let stone = Make.part(Make.unitSphere, Make.material(ice, roughness: 0.25), scale: SIMD3<Float>(repeating: 0.92), name: "tumble")
        root.addChild(stone)
        // Two bright glints, so it reads as ice and not only by its colour.
        for spot in [SIMD3<Float>(-0.28, 0.32, 0.95), SIMD3<Float>(0.30, -0.30, 0.95)] {
            let sliver = Make.box(.white, size: SIMD3<Float>(0.40, 0.09, 0.04), at: spot, glows: true)
            sliver.orientation = turn(0.8)
            root.addChild(sliver)
        }
        root.addChild(circle(navy, dashes: nil))
        return root
    }

    /// The sulky cloud, with its face when `face` is set (the one gathering over a lightning spot has none).
    private static func cloudBody(face: Bool) -> Entity {
        let scale: Float = 1 / 0.54   // the mesh is 0.54 to each side
        let body = Entity()
        body.addChild(Make.part(Make.stormCloudMesh, Make.material(cloudPurple, roughness: 1),
                                scale: SIMD3<Float>(repeating: scale)))
        guard face else { return body }
        for side: Float in [-1, 1] {
            let x = side * 0.14
            let z = PofudukCloudShape.stormFrontZ(x: x, y: 0.02) ?? 0.32
            body.addChild(Make.sphere(.white, radius: 1, at: SIMD3<Float>(x, 0.02, z + 0.004) * scale,
                                      stretch: SIMD3<Float>(0.05, 0.07, 0.02) * scale, glows: true))
            body.addChild(Make.sphere(navy, radius: 0.028 * scale, at: SIMD3<Float>(x, 0.005, z + 0.028) * scale))
        }
        let mouthZ = PofudukCloudShape.stormFrontZ(x: 0, y: -0.1) ?? 0.32
        body.addChild(Make.part(frownMesh, Make.unlit(.white), position: SIMD3<Float>(0, -0.1, mouthZ + 0.012) * scale,
                                scale: SIMD3<Float>(repeating: scale)))
        // The mesh sits high on its origin; this centres it on the hazard.
        body.position = SIMD3<Float>(0, -0.1 * scale, 0)
        return body
    }

    private static func stormCloud() -> Entity {
        let root = Entity()
        root.addChild(cloudBody(face: true))
        // A light dashed edge, so the dark cloud stands out from the dark valley.
        let edge = circle(cloudEdge, dashes: 18)
        edge.scale = SIMD3<Float>(1.14, 0.86, 1)
        root.addChild(edge)
        return root
    }

    /// Three sets of parts, shown one at a time and placed every frame: the gathering cloud, the warning on the ground
    /// (dashed ring, growing patch, "!", dashed line from above) and the zigzag bolt.
    private static func lightning() -> Entity {
        let root = Entity()

        let cloud = cloudBody(face: false)
        cloud.name = "cloud"
        root.addChild(cloud)

        let ring = circle(.white, dashes: 14)
        ring.name = "ring"
        root.addChild(ring)
        let disc = Make.sphere(warningGround, radius: 1, stretch: SIMD3<Float>(1, 1, 0.02), glows: true)
        disc.name = "disc"
        root.addChild(disc)

        let mark = Entity()
        mark.name = "mark"
        mark.addChild(Make.box(deepPurple, size: SIMD3<Float>(0.34, 1.1, 0.1), at: SIMD3<Float>(0, 0.3, 0), glows: true))
        mark.addChild(Make.sphere(deepPurple, radius: 0.21, at: SIMD3<Float>(0, -0.6, 0), glows: true))
        root.addChild(mark)

        let beam = Entity()
        beam.name = "beam"
        for _ in 0..<beamDots { beam.addChild(Make.box(beamTint, size: SIMD3<Float>(1, 1, 0.1), glows: true)) }
        root.addChild(beam)

        let bolt = Entity()
        bolt.name = "bolt"
        // Layer by layer: wide dark, gold, thin white.
        for color in [deepPurple, boltYellow, UIColor.white] {
            for _ in 0..<boltSteps { bolt.addChild(Make.box(color, size: SIMD3<Float>(1, 1, 0.02), glows: true)) }
        }
        root.addChild(bolt)
        return root
    }

    // MARK: Pickups

    private static func star() -> Entity {
        let root = Entity()
        let scale: Float = 1 / 0.30   // the shared star is 0.30 from centre to tip
        let gold = Make.part(Make.starMesh, Make.unlit(SkyWorldPalette.gold), scale: SIMD3<Float>(repeating: scale))
        root.addChild(gold)
        root.addChild(Make.part(Make.starMesh, Make.unlit(navy), position: SIMD3<Float>(0, 0, -0.16),
                                scale: SIMD3<Float>(scale * 1.22, scale * 1.22, scale * 0.2)))
        return root
    }

    private static func sun() -> Entity {
        let root = Entity()
        root.addChild(Make.sphere(SkyWorldPalette.sunOrange, radius: 0.5, glows: true))
        root.addChild(Make.sphere(navy, radius: 0.6, at: SIMD3<Float>(0, 0, -0.2), stretch: SIMD3<Float>(1, 1, 0.1), glows: true))
        for index in 0..<8 {
            let angle = Float(index) * .pi / 4
            let ray = Make.box(SkyWorldPalette.gold, size: SIMD3<Float>(0.34, 0.15, 0.1),
                               at: SIMD3<Float>(cos(angle) * 0.8, sin(angle) * 0.8, 0), glows: true)
            ray.orientation = turn(angle)
            root.addChild(ray)
        }
        return root
    }

    private static func umbrella() -> Entity {
        let root = Entity()
        root.addChild(Make.part(canopyMesh, Make.unlit(shieldPink), position: SIMD3<Float>(0, 0.05, 0)))
        // A dark rim like the other pickups have.
        root.addChild(Make.part(canopyMesh, Make.unlit(navy), position: SIMD3<Float>(0, 0, -0.2),
                                scale: SIMD3<Float>(1.16, 1.16, 0.2)))
        for x: Float in [-0.66, 0, 0.66] {   // the scalloped edge
            root.addChild(Make.sphere(shieldPink, radius: 0.33, at: SIMD3<Float>(x, 0.07, 0),
                                      stretch: SIMD3<Float>(1, 0.4, 0.25), glows: true))
        }
        root.addChild(Make.box(shieldPink, size: SIMD3<Float>(0.13, 0.8, 0.1), at: SIMD3<Float>(0, -0.32, 0), glows: true))
        let hook = Make.part(hookMesh, Make.unlit(shieldPink), position: SIMD3<Float>(-0.2, -0.72, 0))
        hook.orientation = turn(.pi)
        root.addChild(hook)
        return root
    }

    private static func energy() -> Entity {
        let root = Entity()
        let sparkles: [(SIMD3<Float>, Float)] = [
            (SIMD3<Float>(-0.2, -0.12, 0), 0.78), (SIMD3<Float>(0.56, 0.45, 0), 0.42), (SIMD3<Float>(0.5, -0.56, 0), 0.32)
        ]
        for (spot, size) in sparkles {
            root.addChild(Make.part(sparkleMesh, Make.unlit(protectionMint), position: spot,
                                    scale: SIMD3<Float>(repeating: size)))
            root.addChild(Make.part(sparkleMesh, Make.unlit(navy), position: spot - SIMD3<Float>(0, 0, 0.12),
                                    scale: SIMD3<Float>(size * 1.25, size * 1.25, size * 0.2)))
        }
        return root
    }

    // MARK: Around Pofuduk

    /// A circle of radius 1 facing the camera: whole, or broken into `dashes`.
    static func circle(_ color: UIColor, dashes: Int?) -> Entity {
        let root = Entity()
        if let dashes {
            let length = 2 * Float.pi / Float(dashes) * 0.62
            for index in 0..<dashes {
                let angle = Float(index) * 2 * .pi / Float(dashes)
                let dash = Make.box(color, size: SIMD3<Float>(length, 0.09, 0.04),
                                    at: SIMD3<Float>(cos(angle), sin(angle), 0), glows: true)
                dash.orientation = turn(angle + .pi / 2)
                root.addChild(dash)
            }
        } else {
            for half in 0..<2 {
                let arch = Make.part(archMesh, Make.unlit(color))
                arch.orientation = turn(Float(half) * .pi)
                root.addChild(arch)
            }
        }
        return root
    }

    /// The small star that circles his head after a bump.
    static func dizzyStar() -> Entity {
        Make.part(Make.starMesh, Make.unlit(SkyWorldPalette.gold), scale: SIMD3<Float>(repeating: 0.4))
    }

    /// A wind arrow of length 1, pointing along +x from its origin.
    static func windArrow() -> Entity {
        let root = Entity()
        root.addChild(Make.box(windTint, size: SIMD3<Float>(1, 0.07, 0.02), at: SIMD3<Float>(0.5, 0, 0), glows: true))
        for side: Float in [-1, 1] {
            let angle = side * 0.6
            let head = Make.box(windTint, size: SIMD3<Float>(0.24, 0.07, 0.02),
                                at: SIMD3<Float>(1 - cos(angle) * 0.11, -sin(angle) * 0.11, 0), glows: true)
            head.orientation = turn(angle)
            root.addChild(head)
        }
        return root
    }

    /// A turn in the plane facing the camera.
    static func turn(_ angle: Float) -> simd_quatf { simd_quatf(angle: angle, axis: SIMD3<Float>(0, 0, 1)) }
}
