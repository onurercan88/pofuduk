import Foundation

/// A rounded lump of the cloud: an ellipsoid with its own centre and radii.
public struct CloudBlob: Equatable, Sendable {
    public var center: SkyVec3
    public var radii: SkyVec3

    public init(center: SkyVec3, radii: SkyVec3) {
        self.center = center
        self.radii = radii
    }

    /// Approximate signed distance to the ellipsoid (negative inside).
    func distance(to p: SkyVec3) -> Float {
        let q = p - center
        let k0 = SkyVec3(q.x / radii.x, q.y / radii.y, q.z / radii.z).length
        let k1 = SkyVec3(q.x / (radii.x * radii.x), q.y / (radii.y * radii.y), q.z / (radii.z * radii.z)).length
        guard k1 > 1e-6 else { return -min(radii.x, min(radii.y, radii.z)) }
        return k0 * (k0 - 1) / k1
    }
}

/// Mesh data in plain arrays, ready to hand to RealityKit's `MeshDescriptor` (positions, normals, UVs, triangles).
public struct CloudMesh: Equatable, Sendable {
    public var positions: [SkyVec3] = []
    public var normals: [SkyVec3] = []
    /// u, v pairs (two floats per vertex).
    public var uvs: [Float] = []
    public var indices: [UInt32] = []

    public init() {}

    public var vertexCount: Int { positions.count }
    public var triangleCount: Int { indices.count / 3 }
}

/// Builds one soft, closed cloud surface from a few overlapping blobs: the blobs are blended with a smooth
/// minimum (so the lumps flow into each other instead of meeting at hard edges), and a sphere-shaped grid of points
/// is pushed out along rays from the centre to that surface. Normals come from the surface's own gradient, so the
/// lighting is smooth everywhere. Pure maths: the same result on Windows (tests) and on the phone.
public enum CloudMeshBuilder {
    /// Polynomial smooth minimum: like `min(a, b)` but rounded where the two are close (within `k`).
    static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    public static func distance(_ blobs: [CloudBlob], smoothness: Float, at p: SkyVec3) -> Float {
        guard var d = blobs.first?.distance(to: p) else { return 1 }
        for blob in blobs.dropFirst() { d = smoothMin(d, blob.distance(to: p), smoothness) }
        return d
    }

    public static func build(blobs: [CloudBlob], smoothness: Float, center: SkyVec3 = .zero,
                             rings: Int = 24, segments: Int = 48) -> CloudMesh {
        var mesh = CloudMesh()
        guard !blobs.isEmpty else { return mesh }
        let rings = max(4, rings)
        let segments = max(6, segments)
        // The farthest any blob reaches from the centre bounds the search.
        let reach = blobs.map { ($0.center - center).length + max($0.radii.x, max($0.radii.y, $0.radii.z)) }.max() ?? 1
        let step = reach / 64
        let eps: Float = 0.004

        for ring in 0...rings {
            let v = Float(ring) / Float(rings)
            let polar = v * .pi
            for segment in 0...segments {
                let u = Float(segment) / Float(segments)
                let azimuth = u * 2 * .pi
                let direction = SkyVec3(sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth))
                let radius = surfaceRadius(blobs, smoothness, center, direction, reach: reach, step: step)
                let point = center + direction * radius
                mesh.positions.append(point)
                mesh.normals.append(normal(blobs, smoothness, at: point, eps: eps))
                mesh.uvs.append(u)
                mesh.uvs.append(v)
            }
        }
        let row = UInt32(segments + 1)
        for ring in 0..<rings {
            for segment in 0..<segments {
                let a = UInt32(ring) * row + UInt32(segment)
                let b = a + row
                // Counter-clockwise seen from outside.
                mesh.indices += [a, a + 1, b]
                mesh.indices += [a + 1, b + 1, b]
            }
        }
        return mesh
    }

    /// First crossing of the surface along the ray from the centre (marching, then bisection).
    private static func surfaceRadius(_ blobs: [CloudBlob], _ smoothness: Float, _ center: SkyVec3,
                                      _ direction: SkyVec3, reach: Float, step: Float) -> Float {
        var inside: Float = 0
        var outside = reach
        var r = step
        while r <= reach {
            if distance(blobs, smoothness: smoothness, at: center + direction * r) > 0 {
                outside = r
                break
            }
            inside = r
            r += step
        }
        for _ in 0..<18 {
            let mid = (inside + outside) * 0.5
            if distance(blobs, smoothness: smoothness, at: center + direction * mid) > 0 { outside = mid } else { inside = mid }
        }
        return (inside + outside) * 0.5
    }

    private static func normal(_ blobs: [CloudBlob], _ smoothness: Float, at p: SkyVec3, eps: Float) -> SkyVec3 {
        func d(_ x: Float, _ y: Float, _ z: Float) -> Float { distance(blobs, smoothness: smoothness, at: SkyVec3(x, y, z)) }
        let gradient = SkyVec3(d(p.x + eps, p.y, p.z) - d(p.x - eps, p.y, p.z),
                               d(p.x, p.y + eps, p.z) - d(p.x, p.y - eps, p.z),
                               d(p.x, p.y, p.z + eps) - d(p.x, p.y, p.z - eps))
        return gradient.normalized
    }
}

/// Pofuduk's cloud body, matching the 2D figure: one wide, round body, three puffs on top and two soft shoulders.
/// Units are metres; the body is about 1.1 m wide, which the scene scales to taste.
public enum PofudukCloudShape {
    /// A round middle with five puffs standing clearly out of it, so it reads as a cloud and not as an egg. The puffs
    /// stay joined to the middle all the way from the centre, so one mesh covers them.
    public static let blobs: [CloudBlob] = [
        CloudBlob(center: SkyVec3(0, -0.02, 0), radii: SkyVec3(0.46, 0.33, 0.37)),
        CloudBlob(center: SkyVec3(-0.30, 0.24, 0.0), radii: SkyVec3(0.23, 0.22, 0.24)),
        CloudBlob(center: SkyVec3(0.01, 0.37, 0.0), radii: SkyVec3(0.28, 0.27, 0.27)),
        CloudBlob(center: SkyVec3(0.31, 0.23, 0.0), radii: SkyVec3(0.21, 0.20, 0.22)),
        CloudBlob(center: SkyVec3(-0.46, -0.05, 0.02), radii: SkyVec3(0.20, 0.19, 0.21)),
        CloudBlob(center: SkyVec3(0.46, -0.05, 0.02), radii: SkyVec3(0.20, 0.19, 0.21))
    ]
    public static let smoothness: Float = 0.10

    /// The body mesh (about 1 200 vertices); build it once and share it.
    public static func bodyMesh(rings: Int = 24, segments: Int = 48) -> CloudMesh {
        CloudMeshBuilder.build(blobs: blobs, smoothness: smoothness, center: SkyVec3(0, 0.05, 0), rings: rings, segments: segments)
    }

    /// A smaller, simpler version for background clouds (fewer triangles, same soft look).
    public static func backgroundCloudBlobs(seed: Int) -> [CloudBlob] {
        var random = QuizRandom(seed: UInt64(truncatingIfNeeded: seed &* 7919 &+ 13))
        func r(_ low: Float, _ high: Float) -> Float { Float.random(in: low...high, using: &random) }
        let count = 3 + Int.random(in: 0...2, using: &random)
        return (0..<count).map { i in
            let x = (Float(i) - Float(count - 1) / 2) * 0.34
            return CloudBlob(center: SkyVec3(x, r(-0.04, 0.10) + (i % 2 == 0 ? 0 : 0.06), r(-0.06, 0.06)),
                             radii: SkyVec3(r(0.26, 0.36), r(0.20, 0.28), r(0.22, 0.30)))
        }
    }
}
