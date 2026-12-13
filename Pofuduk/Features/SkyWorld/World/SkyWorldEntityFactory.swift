import Combine
import RealityKit
import UIKit
import simd
import PofudukCore

extension SkyVec3 {
    var simd: SIMD3<Float> { SIMD3<Float>(x, y, z) }
}

/// Builds the pieces of the 3D world from simple shapes and the soft meshes of the core. Meshes are made once and
/// shared; every entity only differs in its material, position and scale.
@MainActor
enum SkyWorldEntityFactory {
    // MARK: Shared meshes

    static let unitSphere = MeshResource.generateSphere(radius: 1)
    static let unitBox = MeshResource.generateBox(size: 1)
    static let unitCone = meshResource(SkyShapeMeshes.cone(radius: 1, height: 1, segments: 18))
    static let starMesh = meshResource(SkyShapeMeshes.star(outerRadius: 0.30, innerRadius: 0.14, thickness: 0.09))
    static let pofudukBody = meshResource(PofudukCloudShape.bodyMesh())
    /// The raincoat: a thin layer over the lower body, up to just under the mouth.
    static let coatMesh = meshResource(SkyShapeMeshes.layer(over: PofudukCloudShape.bodyMesh(), below: -0.17, lift: 0.015))
    static let stormCloudMesh = meshResource(CloudMeshBuilder.build(blobs: PofudukCloudShape.stormCloudBlobs, smoothness: 0.2,
                                                                      rings: 14, segments: 28))

    /// Hand-made mesh data → a RealityKit mesh (nil only if RealityKit refuses it).
    static func meshResource(_ cloud: CloudMesh) -> MeshResource? {
        guard !cloud.positions.isEmpty else { return nil }
        var descriptor = MeshDescriptor(name: "sky")
        descriptor.positions = MeshBuffers.Positions(cloud.positions.map(\.simd))
        descriptor.normals = MeshBuffers.Normals(cloud.normals.map(\.simd))
        var uvs: [SIMD2<Float>] = []
        uvs.reserveCapacity(cloud.positions.count)
        var index = 0
        while index + 1 < cloud.uvs.count {
            uvs.append(SIMD2<Float>(cloud.uvs[index], cloud.uvs[index + 1]))
            index += 2
        }
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(cloud.indices)
        return try? MeshResource.generate(from: [descriptor])
    }

    // MARK: Materials and parts

    static func material(_ color: UIColor, roughness: Float = 0.85) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: .float(roughness), isMetallic: false)
    }

    /// Exactly the colour asked for: tone mapping (only switchable from iOS 18) turns white snow grey.
    static func unlit(_ color: UIColor) -> UnlitMaterial {
        if #available(iOS 18.0, *) { return UnlitMaterial(color: color, applyPostProcessToneMap: false) }
        return UnlitMaterial(color: color)
    }

    static func part(_ mesh: MeshResource?, _ material: any Material, position: SIMD3<Float> = .zero,
                     scale: SIMD3<Float> = SIMD3<Float>(repeating: 1), name: String = "") -> ModelEntity {
        let entity = ModelEntity(mesh: mesh ?? unitSphere, materials: [material])
        entity.position = position
        entity.scale = scale
        if !name.isEmpty { entity.name = name }
        return entity
    }

    static func sphere(_ color: UIColor, radius: Float, at position: SIMD3<Float> = .zero,
                       stretch: SIMD3<Float> = SIMD3<Float>(repeating: 1), glows: Bool = false) -> ModelEntity {
        part(unitSphere, glows ? unlit(color) : material(color), position: position, scale: stretch * radius)
    }

    static func box(_ color: UIColor, size: SIMD3<Float>, at position: SIMD3<Float> = .zero, glows: Bool = false) -> ModelEntity {
        part(unitBox, glows ? unlit(color) : material(color), position: position, scale: size)
    }

    static func cone(_ color: UIColor, radius: Float, height: Float, at position: SIMD3<Float> = .zero) -> ModelEntity {
        part(unitCone, material(color), position: position, scale: SIMD3<Float>(radius, height, radius))
    }

    /// A soft cloud from blobs, in one colour.
    static func cloud(blobs: [CloudBlob], color: UIColor, scale: Float = 1, rings: Int = 10, segments: Int = 20) -> ModelEntity {
        let mesh = meshResource(CloudMeshBuilder.build(blobs: blobs, smoothness: 0.2, rings: rings, segments: segments))
        return part(mesh, material(color, roughness: 0.95), scale: SIMD3<Float>(repeating: scale))
    }

    // MARK: Islands

    static func island(_ island: SkyIsland, radius: Float) -> Entity {
        let root = Entity()
        root.name = "island.\(island.rawValue)"
        let ground = SkyWorldPalette.ground(island)
        // Puffy top and a rocky underside, so it reads as something floating.
        root.addChild(sphere(ground, radius: radius, stretch: SIMD3<Float>(1, SkyWorldLayout.islandDome, 1)))
        let underside = cone(SkyWorldPalette.rock, radius: radius * 0.92, height: radius * 1.15, at: SIMD3<Float>(0, -radius * 0.10, 0))
        underside.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(underside)
        // Its flat base stays hidden inside the first rock; only the tip pokes out below.
        let spike = cone(SkyWorldPalette.rockDark, radius: radius * 0.36, height: radius * 1.1, at: SIMD3<Float>(radius * 0.2, -radius * 0.45, 0.05))
        spike.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(spike)
        root.addChild(decoration(for: island, radius: radius))
        root.addChild(nameSign(island))
        return root
    }

    /// The island's name on a small sign over it, so it is known before it is tapped; tapping it chooses the island.
    private static func nameSign(_ island: SkyIsland) -> Entity {
        let sign = Entity()
        let letters = MeshResource.generateText(island.name, extrusionDepth: 0.004, font: .systemFont(ofSize: 0.3, weight: .bold))
        let bounds = letters.bounds
        let text = part(letters, unlit(SkyWorldPalette.eye),
                        position: SIMD3<Float>(-bounds.center.x, -bounds.center.y, 0.012))
        let plate = part(MeshResource.generatePlane(width: bounds.extents.x + 0.24, height: bounds.extents.y + 0.16,
                                                    cornerRadius: 0.14), unlit(SkyWorldPalette.cloudWhite))
        sign.addChild(plate)
        sign.addChild(text)
        sign.position = SIMD3<Float>(0, signHeight(island), 0)
        sign.components.set(CollisionComponent(shapes: [.generateBox(size: SIMD3<Float>(bounds.extents.x + 0.24,
                                                                                        bounds.extents.y + 0.16, 0.1))]))
        return sign
    }

    /// Just above what stands on each island (the bridges cross in front of anything under it). The rainbow island's
    /// arch already reaches the top bar, so its sign sits inside the arch.
    private static func signHeight(_ island: SkyIsland) -> Float {
        switch island {
        case .sun: return 1.99
        case .rainforest: return 1.54
        case .snow: return 1.29
        case .storm: return 1.94
        case .rainbow: return 0.9
        }
    }

    private static func decoration(for island: SkyIsland, radius r: Float) -> Entity {
        let group = Entity()
        let top = r * SkyWorldLayout.islandDome
        switch island {
        case .sun:
            let sunPlace = SIMD3<Float>(-r * 0.6, top + 0.75, -r * 0.45)
            group.addChild(sphere(SkyWorldPalette.sunOrange, radius: 0.38, at: sunPlace, glows: true))
            for ray in 0..<8 {
                let angle = Float(ray) * .pi / 4
                let beam = box(SkyWorldPalette.gold, size: SIMD3<Float>(0.055, 0.17, 0.03),
                               at: sunPlace + SIMD3<Float>(cos(angle), sin(angle), 0) * 0.56, glows: true)
                beam.orientation = simd_quatf(angle: angle - .pi / 2, axis: SIMD3<Float>(0, 0, 1))
                group.addChild(beam)
            }
            // The front right of every island stays clear: that is where Pofuduk lands.
            for (i, spot) in [(-0.55, 0.2), (-0.38, 0.45), (0.2, -0.5), (-0.2, 0.62), (0.65, -0.1)].enumerated() {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(box(UIColor(red: 0.45, green: 0.72, blue: 0.35, alpha: 1), size: SIMD3<Float>(0.04, 0.22, 0.04), at: SIMD3<Float>(x, top + 0.03, z)))
                let petals: [UIColor] = [SkyWorldPalette.cheek, SkyWorldPalette.gold, SkyWorldPalette.cloudWhite]
                group.addChild(sphere(petals[i % 3], radius: 0.11, at: SIMD3<Float>(x, top + 0.19, z)))
            }
        case .rainforest:
            for spot in [(-0.65, 0.0), (0.0, -0.55), (0.62, -0.25), (-0.4, 0.4)] {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(box(UIColor(red: 0.55, green: 0.38, blue: 0.28, alpha: 1), size: SIMD3<Float>(0.09, 0.4, 0.09), at: SIMD3<Float>(x, top + 0.13, z)))
                group.addChild(sphere(UIColor(red: 0.30, green: 0.66, blue: 0.40, alpha: 1), radius: 0.32, at: SIMD3<Float>(x, top + 0.51, z)))
                group.addChild(sphere(UIColor(red: 0.40, green: 0.75, blue: 0.46, alpha: 1), radius: 0.22, at: SIMD3<Float>(x + 0.1, top + 0.73, z)))
            }
            // A waterfall over the rim (a short stream that breaks into drops) and a small puddle.
            let water = UIColor(red: 0.55, green: 0.80, blue: 0.98, alpha: 1)
            group.addChild(sphere(water, radius: 0.15, at: SIMD3<Float>(r * 0.95, 0.02, 0.2), stretch: SIMD3<Float>(1, 0.6, 1), glows: true))
            group.addChild(box(water, size: SIMD3<Float>(0.18, 0.6, 0.08), at: SIMD3<Float>(r * 0.99, -0.28, 0.2), glows: true))
            for (drop, size) in [(Float(-0.7), Float(0.08)), (-0.88, 0.065), (-1.03, 0.05)] {
                group.addChild(sphere(water, radius: size, at: SIMD3<Float>(r * 0.99, drop, 0.2), glows: true))
            }
            group.addChild(sphere(water, radius: 0.35, at: SIMD3<Float>(-0.1, top + 0.01, 0.1), stretch: SIMD3<Float>(1.3, 0.05, 1)))
        case .snow:
            for spot in [(-0.5, 0.15), (0.45, -0.3), (-0.35, 0.5), (-0.1, -0.5)] {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(cone(UIColor(red: 0.25, green: 0.52, blue: 0.45, alpha: 1), radius: 0.3, height: 0.55, at: SIMD3<Float>(x, top - 0.11, z)))
                group.addChild(cone(UIColor(red: 0.30, green: 0.58, blue: 0.50, alpha: 1), radius: 0.22, height: 0.45, at: SIMD3<Float>(x, top + 0.23, z)))
                group.addChild(cone(SkyWorldPalette.cloudWhite, radius: 0.09, height: 0.19, at: SIMD3<Float>(x, top + 0.51, z)))   // hugs the tip
            }
            group.addChild(cone(UIColor(red: 0.62, green: 0.88, blue: 1.0, alpha: 1), radius: 0.2, height: 0.65, at: SIMD3<Float>(r * 0.35, top - 0.08, r * 0.3)))
        case .storm:
            let dark = UIColor(red: 0.36, green: 0.30, blue: 0.55, alpha: 1)
            // Low over the island, so it belongs to it and stays in view in the close-up.
            group.addChild(cloud(blobs: PofudukCloudShape.stormCloudBlobs, color: dark, scale: 1.25).withPosition(SIMD3<Float>(0, top + 0.75, -r * 0.2)))
            for step in 0..<3 {
                let y = top + 0.42 - Float(step) * 0.17
                let bolt = box(SkyWorldPalette.gold, size: SIMD3<Float>(0.07, 0.2, 0.05), at: SIMD3<Float>(-0.35, y, 0.25), glows: true)   // he lands on the right
                bolt.orientation = simd_quatf(angle: step % 2 == 0 ? 0.4 : -0.4, axis: SIMD3<Float>(0, 0, 1))
                bolt.name = "bolt"
                group.addChild(bolt)
            }
        case .rainbow:
            for (index, color) in SkyWorldPalette.rainbowBands.enumerated() {
                let band = part(meshResource(SkyShapeMeshes.arch(radius: 1.15 - Float(index) * 0.11, width: 0.11, depth: 0.18, segments: 20)),
                                unlit(color), position: SIMD3<Float>(0, 0.12, -r * 0.35))   // feet inside the dome
                group.addChild(band)
            }
            for (index, spot) in [(-0.6, 0.3), (0.75, -0.1), (0.0, 0.7)].enumerated() {
                let colors = [SkyWorldPalette.rainbowBands[4], SkyWorldPalette.rainbowBands[0], SkyWorldPalette.rainbowBands[3]]
                group.addChild(cone(colors[index], radius: 0.14, height: 0.4, at: SIMD3<Float>(Float(spot.0) * r, top - 0.14, Float(spot.1) * r)))
            }
        }
        return group
    }

    /// A rainbow bridge: five colour stripes side by side on a flat arch.
    static func bridge(_ bridge: SkyBridge) -> Entity {
        let root = Entity()
        let start = bridge.start.simd, end = bridge.end.simd
        root.position = (start + end) / 2
        let axes = bridge.axes
        root.orientation = simd_quatf(simd_float3x3(columns: (axes.along.simd, axes.up.simd, axes.side.simd)))
        let holder = Entity()
        holder.scale = SIMD3<Float>(1, 0.32, 1)
        let stripe = meshResource(SkyShapeMeshes.arch(radius: bridge.start.distance(to: bridge.end) / 2,
                                                      width: 0.06, depth: 0.07, segments: 18))
        for index in 0..<5 {
            let color = SkyWorldPalette.rainbowBands[(index * 3 / 2) % SkyWorldPalette.rainbowBands.count]
            holder.addChild(part(stripe, unlit(color), position: SIMD3<Float>(0, 0, Float(index - 2) * 0.07)))
        }
        root.addChild(holder)
        return root
    }
}

extension Entity {
    /// Chaining helper for building scenes.
    @discardableResult
    func withPosition(_ position: SIMD3<Float>) -> Self {
        self.position = position
        return self
    }
}
