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

    static func unlit(_ color: UIColor) -> UnlitMaterial { UnlitMaterial(color: color) }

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
        root.addChild(sphere(ground, radius: radius, stretch: SIMD3<Float>(1, 0.24, 1)))
        let underside = cone(SkyWorldPalette.rock, radius: radius * 0.92, height: radius * 1.15, at: SIMD3<Float>(0, -radius * 0.10, 0))
        underside.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(underside)
        let spike = cone(SkyWorldPalette.rockDark, radius: radius * 0.45, height: radius * 0.8, at: SIMD3<Float>(radius * 0.2, -radius * 0.9, 0.05))
        spike.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(spike)
        root.addChild(decoration(for: island, radius: radius))
        return root
    }

    private static func decoration(for island: SkyIsland, radius r: Float) -> Entity {
        let group = Entity()
        let top = r * 0.24
        switch island {
        case .sun:
            group.addChild(sphere(SkyWorldPalette.sunOrange, radius: 0.42, at: SIMD3<Float>(-r * 0.15, top + 1.5, -r * 0.3), glows: true))
            for (i, spot) in [(-0.55, 0.2), (0.45, 0.45), (0.2, -0.5), (-0.2, 0.62), (0.65, -0.1)].enumerated() {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(box(UIColor(red: 0.45, green: 0.72, blue: 0.35, alpha: 1), size: SIMD3<Float>(0.04, 0.22, 0.04), at: SIMD3<Float>(x, top + 0.1, z)))
                let petals: [UIColor] = [SkyWorldPalette.cheek, SkyWorldPalette.gold, SkyWorldPalette.cloudWhite]
                group.addChild(sphere(petals[i % 3], radius: 0.11, at: SIMD3<Float>(x, top + 0.26, z)))
            }
        case .rainforest:
            for spot in [(-0.5, 0.1), (0.1, -0.5), (0.5, 0.3), (-0.1, 0.55)] {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(box(UIColor(red: 0.55, green: 0.38, blue: 0.28, alpha: 1), size: SIMD3<Float>(0.09, 0.4, 0.09), at: SIMD3<Float>(x, top + 0.2, z)))
                group.addChild(sphere(UIColor(red: 0.30, green: 0.66, blue: 0.40, alpha: 1), radius: 0.32, at: SIMD3<Float>(x, top + 0.58, z)))
                group.addChild(sphere(UIColor(red: 0.40, green: 0.75, blue: 0.46, alpha: 1), radius: 0.22, at: SIMD3<Float>(x + 0.1, top + 0.8, z)))
            }
            // A waterfall over the rim and a small puddle.
            group.addChild(box(UIColor(red: 0.55, green: 0.80, blue: 0.98, alpha: 1), size: SIMD3<Float>(0.32, 1.5, 0.12), at: SIMD3<Float>(r * 0.86, -0.55, 0.1), glows: true))
            group.addChild(sphere(UIColor(red: 0.55, green: 0.80, blue: 0.98, alpha: 1), radius: 0.35, at: SIMD3<Float>(-0.1, top + 0.01, 0.1), stretch: SIMD3<Float>(1.3, 0.05, 1)))
        case .snow:
            for spot in [(-0.5, 0.15), (0.45, -0.3), (0.1, 0.5), (-0.1, -0.5)] {
                let x = Float(spot.0) * r, z = Float(spot.1) * r
                group.addChild(cone(UIColor(red: 0.25, green: 0.52, blue: 0.45, alpha: 1), radius: 0.3, height: 0.55, at: SIMD3<Float>(x, top + 0.08, z)))
                group.addChild(cone(UIColor(red: 0.30, green: 0.58, blue: 0.50, alpha: 1), radius: 0.22, height: 0.45, at: SIMD3<Float>(x, top + 0.42, z)))
                group.addChild(cone(SkyWorldPalette.cloudWhite, radius: 0.1, height: 0.18, at: SIMD3<Float>(x, top + 0.77, z)))
            }
            group.addChild(cone(UIColor(red: 0.62, green: 0.88, blue: 1.0, alpha: 1), radius: 0.2, height: 0.65, at: SIMD3<Float>(r * 0.35, top, r * 0.3)))
        case .storm:
            let dark = UIColor(red: 0.36, green: 0.30, blue: 0.55, alpha: 1)
            group.addChild(cloud(blobs: PofudukCloudShape.stormCloudBlobs, color: dark, scale: 2.2).withPosition(SIMD3<Float>(0, top + 1.5, -r * 0.2)))
            for step in 0..<3 {
                let y = top + 0.9 - Float(step) * 0.28
                let bolt = box(SkyWorldPalette.gold, size: SIMD3<Float>(0.08, 0.3, 0.05), at: SIMD3<Float>(0.35 + (step % 2 == 0 ? 0.08 : -0.08), y, 0.1), glows: true)
                bolt.orientation = simd_quatf(angle: step % 2 == 0 ? 0.4 : -0.4, axis: SIMD3<Float>(0, 0, 1))
                bolt.name = "bolt"
                group.addChild(bolt)
            }
        case .rainbow:
            for (index, color) in SkyWorldPalette.rainbowBands.enumerated() {
                let band = part(meshResource(SkyShapeMeshes.arch(radius: 1.25 - Float(index) * 0.12, width: 0.12, depth: 0.18, segments: 20)),
                                unlit(color), position: SIMD3<Float>(0, top, -r * 0.35))
                group.addChild(band)
            }
            for (index, spot) in [(-0.6, 0.3), (0.55, 0.4), (0.0, 0.7)].enumerated() {
                let colors = [SkyWorldPalette.rainbowBands[4], SkyWorldPalette.rainbowBands[0], SkyWorldPalette.rainbowBands[3]]
                group.addChild(cone(colors[index], radius: 0.14, height: 0.4, at: SIMD3<Float>(Float(spot.0) * r, top, Float(spot.1) * r)))
            }
        }
        return group
    }

    /// A rainbow bridge between two points: five colour bands on a flat arc.
    static func bridge(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Entity {
        let root = Entity()
        let middle = (start + end) / 2
        let along = end - start
        let length = (along.x * along.x + along.y * along.y + along.z * along.z).squareRoot()
        root.position = middle
        if length > 0.01 {
            root.orientation = simd_quatf(from: SIMD3<Float>(1, 0, 0), to: along / length)
        }
        let holder = Entity()
        holder.scale = SIMD3<Float>(1, 0.32, 1)
        for index in 0..<5 {
            let color = SkyWorldPalette.rainbowBands[(index * 3 / 2) % SkyWorldPalette.rainbowBands.count]
            let band = part(meshResource(SkyShapeMeshes.arch(radius: length / 2 - Float(index) * 0.07, width: 0.07, depth: 0.5, segments: 18)),
                            unlit(color))
            holder.addChild(band)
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
