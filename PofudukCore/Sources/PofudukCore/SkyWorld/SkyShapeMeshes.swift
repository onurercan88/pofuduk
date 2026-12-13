import Foundation

/// Small hand-made shapes for the Sky World (stars, cones, arches, mouths), as plain mesh data like the cloud.
/// Winding is counter-clockwise seen from outside and every normal points outward (the tests check both).
public enum SkyShapeMeshes {
    private struct Builder {
        var mesh = CloudMesh()

        mutating func triangle(_ a: SkyVec3, _ b: SkyVec3, _ c: SkyVec3) {
            let n = (b - a).cross(c - a).normalized
            let base = UInt32(mesh.positions.count)
            mesh.positions += [a, b, c]
            mesh.normals += [n, n, n]
            mesh.uvs += [0, 0, 1, 0, 0.5, 1]
            mesh.indices += [base, base + 1, base + 2]
        }

        /// A quad with four corners in counter-clockwise order seen from outside, flat shaded.
        mutating func quad(_ a: SkyVec3, _ b: SkyVec3, _ c: SkyVec3, _ d: SkyVec3) {
            triangle(a, b, c)
            triangle(a, c, d)
        }

        /// A quad with its own smooth normals at the four corners.
        mutating func smoothQuad(_ p: [SkyVec3], _ n: [SkyVec3]) {
            let base = UInt32(mesh.positions.count)
            mesh.positions += p
            mesh.normals += n
            mesh.uvs += [0, 0, 1, 0, 1, 1, 0, 1]
            mesh.indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
    }

    /// A puffy five-pointed star: both faces rise to a point in the middle, so light shades it like a crystal.
    /// In the xy plane, thickness along z.
    public static func star(points: Int = 5, outerRadius: Float, innerRadius: Float, thickness: Float) -> CloudMesh {
        var b = Builder()
        let n = max(3, points) * 2
        func rim(_ i: Int) -> SkyVec3 {
            let angle = Float.pi / 2 + Float(i % n) * 2 * .pi / Float(n)
            let r = i % 2 == 0 ? outerRadius : innerRadius
            return SkyVec3(r * cos(angle), r * sin(angle), 0)
        }
        let front = SkyVec3(0, 0, thickness)
        let back = SkyVec3(0, 0, -thickness)
        for i in 0..<n {
            b.triangle(rim(i), rim(i + 1), front)
            b.triangle(rim(i + 1), rim(i), back)
        }
        return b.mesh
    }

    /// A cone standing on y = 0 with its tip at y = height. Smooth sides, flat base.
    public static func cone(radius: Float, height: Float, segments: Int = 16) -> CloudMesh {
        var b = Builder()
        let n = max(3, segments)
        let slope = SkyVec3(height, radius, 0).length
        for i in 0..<n {
            let a0 = Float(i) * 2 * .pi / Float(n), a1 = Float(i + 1) * 2 * .pi / Float(n)
            let p0 = SkyVec3(radius * cos(a0), 0, radius * sin(a0))
            let p1 = SkyVec3(radius * cos(a1), 0, radius * sin(a1))
            let tip = SkyVec3(0, height, 0)
            func side(_ a: Float) -> SkyVec3 { SkyVec3(height * cos(a) / slope, radius / slope, height * sin(a) / slope) }
            let mid = (a0 + a1) / 2
            let base = UInt32(b.mesh.positions.count)
            b.mesh.positions += [p1, p0, tip]
            b.mesh.normals += [side(a1), side(a0), side(mid)]
            b.mesh.uvs += [1, 0, 0, 0, 0.5, 1]
            b.mesh.indices += [base, base + 1, base + 2]
            b.triangle(p0, p1, SkyVec3(0, 0, 0))
        }
        return b.mesh
    }

    /// A rainbow arch in the xy plane: the upper half of a ring, from the left foot (-radius, 0) over the top to the
    /// right foot (radius, 0). `width` is how thick the band is (radially), `depth` its thickness along z.
    public static func arch(radius: Float, width: Float, depth: Float, segments: Int = 24) -> CloudMesh {
        var b = Builder()
        let n = max(4, segments)
        let outer = radius + width / 2, inner = radius - width / 2, h = depth / 2
        for i in 0..<n {
            let a0 = Float.pi * (1 - Float(i) / Float(n)), a1 = Float.pi * (1 - Float(i + 1) / Float(n))
            let d0 = SkyVec3(cos(a0), sin(a0), 0), d1 = SkyVec3(cos(a1), sin(a1), 0)
            let z = SkyVec3(0, 0, 1)
            // Outer face (corners front-left, front-right, back-right, back-left: counter-clockwise from outside).
            b.smoothQuad([d0 * outer + z * h, d1 * outer + z * h, d1 * outer - z * h, d0 * outer - z * h], [d0, d1, d1, d0])
            // Inner face looks towards the middle.
            b.smoothQuad([d0 * inner - z * h, d1 * inner - z * h, d1 * inner + z * h, d0 * inner + z * h],
                         [d0 * -1, d1 * -1, d1 * -1, d0 * -1])
            // Front and back faces (flat).
            b.quad(d0 * inner + z * h, d1 * inner + z * h, d1 * outer + z * h, d0 * outer + z * h)
            b.quad(d0 * outer - z * h, d1 * outer - z * h, d1 * inner - z * h, d0 * inner - z * h)
        }
        return b.mesh
    }

    /// A thin smile/frown ribbon in the xy plane facing +z. `curve` > 0 turns the ends up (a smile), < 0 down.
    public static func crescent(width: Float, thickness: Float, curve: Float, segments: Int = 10) -> CloudMesh {
        var b = Builder()
        let n = max(2, segments)
        func y(_ t: Float) -> Float { curve * width * 0.5 * (2 * t - 1) * (2 * t - 1) - curve * width * 0.25 }
        for i in 0..<n {
            let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
            let x0 = (t0 - 0.5) * width, x1 = (t1 - 0.5) * width
            // Thinner towards the ends so the line looks drawn.
            let k0 = thicknessScale(t0), k1 = thicknessScale(t1)
            let a = SkyVec3(x0, y(t0) - thickness * k0 / 2, 0), bb = SkyVec3(x1, y(t1) - thickness * k1 / 2, 0)
            let c = SkyVec3(x1, y(t1) + thickness * k1 / 2, 0), d = SkyVec3(x0, y(t0) + thickness * k0 / 2, 0)
            b.quad(a, bb, c, d)
        }
        return b.mesh
    }

    /// A faceted stone (an icosahedron, flat shaded): a hailstone that reads as ice.
    public static func gem(radius: Float) -> CloudMesh {
        var b = Builder()
        let t = (1 + Float(5).squareRoot()) / 2
        let corners: [SkyVec3] = [
            SkyVec3(-1, t, 0), SkyVec3(1, t, 0), SkyVec3(-1, -t, 0), SkyVec3(1, -t, 0),
            SkyVec3(0, -1, t), SkyVec3(0, 1, t), SkyVec3(0, -1, -t), SkyVec3(0, 1, -t),
            SkyVec3(t, 0, -1), SkyVec3(t, 0, 1), SkyVec3(-t, 0, -1), SkyVec3(-t, 0, 1)
        ]
        let points = corners.map { $0.normalized * radius }
        let faces: [[Int]] = [
            [0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
            [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
            [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
            [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]
        ]
        for face in faces { b.triangle(points[face[0]], points[face[1]], points[face[2]]) }
        return b.mesh
    }

    /// A thin layer over the part of `mesh` below the height `top`, lifted off along its normals: a coat that follows
    /// the body. Triangles that cross the line are cut on it, so the hem is straight.
    public static func layer(over mesh: CloudMesh, below top: Float, lift: Float) -> CloudMesh {
        var result = CloudMesh()
        var index = 0
        while index + 2 < mesh.indices.count {
            let corners = (0..<3).map { offset -> (position: SkyVec3, normal: SkyVec3) in
                let vertex = Int(mesh.indices[index + offset])
                return (mesh.positions[vertex], mesh.normals[vertex])
            }
            index += 3
            var kept: [(position: SkyVec3, normal: SkyVec3)] = []
            for (n, corner) in corners.enumerated() {
                let next = corners[(n + 1) % 3]
                let inside = corner.position.y <= top
                if inside { kept.append(corner) }
                if inside != (next.position.y <= top) {
                    let t = (top - corner.position.y) / (next.position.y - corner.position.y)
                    kept.append((SkyVec3.lerp(corner.position, next.position, t),
                                 SkyVec3.lerp(corner.normal, next.normal, t).normalized))
                }
            }
            guard kept.count >= 3 else { continue }
            let base = UInt32(result.positions.count)
            for vertex in kept {
                result.positions.append(vertex.position + vertex.normal * lift)
                result.normals.append(vertex.normal)
                result.uvs += [0, 0]
            }
            for corner in 1..<(kept.count - 1) {
                result.indices += [base, base + UInt32(corner), base + UInt32(corner + 1)]
            }
        }
        return result
    }

    private static func thicknessScale(_ t: Float) -> Float { 0.35 + 0.65 * sin(t * .pi) }
}

extension SkyVec3 {
    public func cross(_ o: SkyVec3) -> SkyVec3 {
        SkyVec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    }
}

extension CloudMesh {
    /// True when every triangle's winding agrees with the normals stored for its corners (a flipped triangle would be
    /// invisible or dark in the renderer).
    public var windingMatchesNormals: Bool {
        var index = 0
        while index + 2 < indices.count {
            let a = Int(indices[index]), b = Int(indices[index + 1]), c = Int(indices[index + 2])
            index += 3
            let face = (positions[b] - positions[a]).cross(positions[c] - positions[a])
            guard face.length > 1e-9 else { continue } // a pinched triangle at a pole
            let stored = normals[a] + normals[b] + normals[c]
            if face.dot(stored) <= 0 { return false }
        }
        return true
    }
}

public extension CloudMeshBuilder {
    /// Where the surface is in front of a point (x, y), looking down the -z axis from far in front; nil if the ray
    /// misses. Face parts are placed on it.
    static func frontSurfaceZ(blobs: [CloudBlob], smoothness: Float, x: Float, y: Float) -> Float? {
        var z: Float = 0.9
        let step: Float = 0.02
        while z > -0.5 {
            if distance(blobs, smoothness: smoothness, at: SkyVec3(x, y, z)) <= 0 {
                // Refine between this step and the one before it.
                var outside = z + step, inside = z
                for _ in 0..<10 {
                    let mid = (outside + inside) / 2
                    if distance(blobs, smoothness: smoothness, at: SkyVec3(x, y, mid)) <= 0 { inside = mid } else { outside = mid }
                }
                return (outside + inside) / 2
            }
            z -= step
        }
        return nil
    }
}

public extension PofudukCloudShape {
    /// Where Pofuduk's body surface is in front of a point (x, y): the face parts sit on it.
    static func frontZ(x: Float, y: Float) -> Float? {
        CloudMeshBuilder.frontSurfaceZ(blobs: blobs, smoothness: smoothness, x: x, y: y)
    }

    /// The sulky little storm cloud of Fırtına Vadisi: darker, flatter, with the same soft blending.
    /// Where the storm cloud's surface is in front of (x, y): its face sits on it.
    static func stormFrontZ(x: Float, y: Float) -> Float? {
        CloudMeshBuilder.frontSurfaceZ(blobs: stormCloudBlobs, smoothness: 0.2, x: x, y: y)
    }

    static let stormCloudBlobs: [CloudBlob] = [
        CloudBlob(center: SkyVec3(0, 0, 0), radii: SkyVec3(0.5, 0.30, 0.34)),
        CloudBlob(center: SkyVec3(-0.30, 0.17, 0), radii: SkyVec3(0.24, 0.22, 0.26)),
        CloudBlob(center: SkyVec3(0.02, 0.26, 0), radii: SkyVec3(0.28, 0.24, 0.28)),
        CloudBlob(center: SkyVec3(0.30, 0.15, 0), radii: SkyVec3(0.22, 0.20, 0.24))
    ]
}
