import XCTest
@testable import PofudukCore

final class SkyShapeMeshTests: XCTestCase {
    private func assertSound(_ mesh: CloudMesh, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(mesh.triangleCount, 0, name, file: file, line: line)
        XCTAssertEqual(mesh.normals.count, mesh.positions.count, name, file: file, line: line)
        XCTAssertEqual(mesh.uvs.count, mesh.positions.count * 2, name, file: file, line: line)
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.positions.count }, name, file: file, line: line)
        XCTAssertTrue(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, name, file: file, line: line)
        XCTAssertTrue(mesh.normals.allSatisfy { abs($0.length - 1) < 0.01 }, "\(name): unit normals", file: file, line: line)
        XCTAssertTrue(mesh.windingMatchesNormals, "\(name): winding agrees with the normals", file: file, line: line)
    }

    func testEveryShapeIsSoundAndFacesOutward() {
        assertSound(SkyShapeMeshes.star(outerRadius: 0.2, innerRadius: 0.09, thickness: 0.06), "star")
        assertSound(SkyShapeMeshes.cone(radius: 0.5, height: 1), "cone")
        assertSound(SkyShapeMeshes.arch(radius: 2, width: 0.2, depth: 0.15), "arch")
        assertSound(SkyShapeMeshes.crescent(width: 0.1, thickness: 0.012, curve: 0.6), "smile")
        assertSound(SkyShapeMeshes.crescent(width: 0.1, thickness: 0.012, curve: -0.6), "frown")
        assertSound(PofudukCloudShape.bodyMesh(rings: 12, segments: 24), "cloud body")
        assertSound(SkyShapeMeshes.gem(radius: 1), "gem")
    }

    func testACoatLiesJustOutsideTheLowerBodyWithAStraightHem() {
        let body = PofudukCloudShape.bodyMesh()
        let coat = SkyShapeMeshes.layer(over: body, below: -0.17, lift: 0.015)
        assertSound(coat, "coat")
        XCTAssertTrue(coat.positions.allSatisfy { $0.y <= -0.17 + 0.015 + 1e-5 }, "nothing above the hem")
        XCTAssertTrue(coat.positions.contains { $0.y > -0.18 }, "it reaches the hem")
        // Outside the true surface almost everywhere; where a flat triangle cuts a tight curve, only a hair inside.
        let heights = coat.positions.map {
            CloudMeshBuilder.distance(PofudukCloudShape.blobs, smoothness: PofudukCloudShape.smoothness, at: $0)
        }
        XCTAssertGreaterThan(heights.min() ?? -1, -0.004, "it does not sink into him")
        XCTAssertGreaterThan(heights.filter { $0 > 0.008 }.count, heights.count * 9 / 10, "it lies over him")
    }

    func testStarHasFivePointsAndPuffsOutOnBothSides() {
        let star = SkyShapeMeshes.star(outerRadius: 0.2, innerRadius: 0.09, thickness: 0.06)
        XCTAssertEqual(star.triangleCount, 20, "10 rim edges x front and back")
        XCTAssertEqual(star.positions.map(\.z).max() ?? 0, 0.06, accuracy: 1e-6)
        XCTAssertEqual(star.positions.map(\.z).min() ?? 0, -0.06, accuracy: 1e-6)
        XCTAssertEqual(star.positions.map(\.y).max() ?? 0, 0.2, accuracy: 1e-6, "one point straight up")
        XCTAssertGreaterThan(SkyShapeMeshes.star(points: 6, outerRadius: 1, innerRadius: 0.5, thickness: 0.1).triangleCount, 20)
    }

    func testConeStandsOnTheGroundWithItsTipUp() {
        let cone = SkyShapeMeshes.cone(radius: 0.5, height: 1)
        XCTAssertEqual(cone.positions.map(\.y).min() ?? 1, 0, accuracy: 1e-6)
        XCTAssertEqual(cone.positions.map(\.y).max() ?? 0, 1, accuracy: 1e-6)
        XCTAssertEqual(cone.positions.map(\.x).max() ?? 0, 0.5, accuracy: 1e-5)
    }

    func testArchSpansTheRainbowFootToFoot() {
        let arch = SkyShapeMeshes.arch(radius: 2, width: 0.2, depth: 0.15)
        XCTAssertEqual(arch.positions.map(\.x).min() ?? 0, -2.1, accuracy: 1e-4)
        XCTAssertEqual(arch.positions.map(\.x).max() ?? 0, 2.1, accuracy: 1e-4)
        XCTAssertEqual(arch.positions.map(\.y).max() ?? 0, 2.1, accuracy: 1e-4)
        XCTAssertGreaterThanOrEqual(arch.positions.map(\.y).min() ?? -1, -1e-4, "an upper half only")
    }

    func testSmileTurnsUpAndFrownTurnsDown() {
        let smile = SkyShapeMeshes.crescent(width: 0.1, thickness: 0.01, curve: 0.8)
        let frown = SkyShapeMeshes.crescent(width: 0.1, thickness: 0.01, curve: -0.8)
        func edgeAboveMiddle(_ m: CloudMesh) -> Float {
            let ends = m.positions.filter { abs($0.x) > 0.045 }.map(\.y).reduce(0, +) / Float(max(1, m.positions.filter { abs($0.x) > 0.045 }.count))
            let middle = m.positions.filter { abs($0.x) < 0.01 }.map(\.y).reduce(0, +) / Float(max(1, m.positions.filter { abs($0.x) < 0.01 }.count))
            return ends - middle
        }
        XCTAssertGreaterThan(edgeAboveMiddle(smile), 0.01)
        XCTAssertLessThan(edgeAboveMiddle(frown), -0.01)
    }

    func testFaceFindsTheBodySurfaceInFront() {
        let eye = PofudukCloudShape.frontZ(x: 0.17, y: 0.08)
        let mouth = PofudukCloudShape.frontZ(x: 0, y: -0.07)
        XCTAssertNotNil(eye)
        XCTAssertNotNil(mouth)
        XCTAssertGreaterThan(eye ?? 0, 0.25)
        XCTAssertLessThan(eye ?? 9, 0.6)
        let d = CloudMeshBuilder.distance(PofudukCloudShape.blobs, smoothness: PofudukCloudShape.smoothness,
                                          at: SkyVec3(0.17, 0.08, eye ?? 0))
        XCTAssertEqual(d, 0, accuracy: 0.005)
        XCTAssertNil(PofudukCloudShape.frontZ(x: 3, y: 3), "a ray that misses the body")
        // The 3D scarf is a row of balls on the surface at this height, from one side of him to the other.
        for step in -14...14 {
            XCTAssertNotNil(PofudukCloudShape.frontZ(x: Float(step) * 0.04, y: -0.2), "scarf ball \(step)")
        }
    }
}
