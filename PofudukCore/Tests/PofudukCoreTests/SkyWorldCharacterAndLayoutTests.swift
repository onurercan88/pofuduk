import XCTest
@testable import PofudukCore

final class SkyWorldCharacterAndLayoutTests: XCTestCase {
    // MARK: Cloud body

    private let mesh = PofudukCloudShape.bodyMesh()

    func testBodyIsOneClosedGridOfFiniteVertices() {
        XCTAssertEqual(mesh.vertexCount, 25 * 49)
        XCTAssertEqual(mesh.normals.count, mesh.vertexCount)
        XCTAssertEqual(mesh.uvs.count, mesh.vertexCount * 2)
        XCTAssertEqual(mesh.triangleCount, 24 * 48 * 2)
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertexCount })
        XCTAssertTrue(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        XCTAssertLessThan(mesh.vertexCount, 2_000, "light enough for a phone")
    }

    func testEveryVertexLiesOnTheBlendedSurface() {
        for p in mesh.positions {
            let d = CloudMeshBuilder.distance(PofudukCloudShape.blobs, smoothness: PofudukCloudShape.smoothness, at: p)
            XCTAssertEqual(d, 0, accuracy: 0.005)
        }
    }

    func testBodyHasAWideCloudSilhouette() {
        let xs = mesh.positions.map(\.x), ys = mesh.positions.map(\.y), zs = mesh.positions.map(\.z)
        let width = xs.max()! - xs.min()!, height = ys.max()! - ys.min()!, depth = zs.max()! - zs.min()!
        XCTAssertGreaterThan(width, 1.0)
        XCTAssertLessThan(width, 1.5)
        XCTAssertGreaterThan(width, height, "wider than tall, like the 2D cloud")
        XCTAssertGreaterThan(depth, 0.6, "a body, not a flat sheet")
    }

    func testNormalsAreUnitLengthPointOutwardAndChangeGently() {
        for (i, n) in mesh.normals.enumerated() {
            XCTAssertEqual(n.length, 1, accuracy: 0.01)
            XCTAssertGreaterThan(n.dot((mesh.positions[i] - SkyVec3(0, 0.05, 0)).normalized), 0, "points away from the centre")
        }
        // Soft transitions: neighbouring vertices never differ by a hard edge (no 'separate hard spheres').
        let row = 49
        var worst: Float = 1
        for ring in 0..<24 {
            for segment in 0..<48 {
                let a = ring * row + segment
                worst = min(worst, mesh.normals[a].dot(mesh.normals[a + 1]), mesh.normals[a].dot(mesh.normals[a + row]))
            }
        }
        XCTAssertGreaterThan(worst, 0.5, "neighbouring normals differ by less than 60 degrees")
    }

    func testMeshIsRepeatableAndBackgroundCloudsDiffer() {
        XCTAssertEqual(PofudukCloudShape.bodyMesh(rings: 8, segments: 16), PofudukCloudShape.bodyMesh(rings: 8, segments: 16))
        XCTAssertNotEqual(PofudukCloudShape.backgroundCloudBlobs(seed: 1), PofudukCloudShape.backgroundCloudBlobs(seed: 2))
        let small = CloudMeshBuilder.build(blobs: PofudukCloudShape.backgroundCloudBlobs(seed: 3), smoothness: 0.2, rings: 10, segments: 20)
        XCTAssertEqual(small.vertexCount, 11 * 21)
        XCTAssertTrue(CloudMeshBuilder.build(blobs: [], smoothness: 0.2).positions.isEmpty)
    }

    // MARK: Animations

    func testThereAreThirteenAnimationsAndEachLoopsSeamlessly() {
        XCTAssertEqual(PofudukAnimation.allCases.count, 13)
        for animation in PofudukAnimation.allCases {
            XCTAssertFalse(animation.title.isEmpty)
            for step in 0..<20 {
                let t = Double(step) * 0.173
                let a = PofudukPoseSampler.pose(animation, at: t)
                let b = PofudukPoseSampler.pose(animation, at: t + animation.period)
                XCTAssertTrue(a.allFinite, "\(animation)")
                XCTAssertEqual(a.offset.y, b.offset.y, accuracy: 0.0001, "\(animation) loops")
                XCTAssertEqual(a.roll, b.roll, accuracy: 0.0001)
                XCTAssertEqual(a.mouthOpen, b.mouthOpen, accuracy: 0.0001)
                XCTAssertTrue((0...1).contains(a.eyeOpen) && (0...1).contains(a.mouthOpen))
                XCTAssertTrue((-1...1).contains(a.smile))
            }
        }
    }

    private func range(_ animation: PofudukAnimation, _ value: (PofudukPose) -> Float) -> ClosedRange<Float> {
        let values = (0..<200).map { value(PofudukPoseSampler.pose(animation, at: Double($0) / 200 * animation.period)) }
        return values.min()!...values.max()!
    }

    func testJumpLeavesTheGroundAndComesBack() {
        let y = range(.jumping) { $0.offset.y }
        XCTAssertGreaterThan(y.upperBound, 0.4)
        XCTAssertGreaterThanOrEqual(y.lowerBound, -0.001)
        XCTAssertEqual(PofudukPoseSampler.pose(.jumping, at: 0).offset.y, 0, accuracy: 0.001)
    }

    func testMoodsShowOnTheFace() {
        XCTAssertLessThan(range(.sad) { $0.smile }.upperBound, 0, "sad never smiles")
        XCTAssertGreaterThan(range(.happy) { $0.smile }.lowerBound, 0.9)
        XCTAssertGreaterThan(range(.surprised) { $0.mouthOpen }.upperBound, 0.7)
        XCTAssertGreaterThan(range(.victory) { $0.offset.y }.upperBound, 0.2)
        XCTAssertLessThan(PofudukPoseSampler.pose(.sad, at: 1).offset.y, PofudukPoseSampler.pose(.idle, at: 1).offset.y)
        XCTAssertLessThan(range(.flying) { $0.pitch }.upperBound, -0.1, "leans forward when flying")
        XCTAssertGreaterThan(PofudukPoseSampler.pose(.thinking, at: 1).lookY, 0.4, "looks up and away")
        XCTAssertGreaterThan(range(.dancing) { $0.roll }.upperBound, 0.15)
        XCTAssertGreaterThan(range(.floating) { $0.offset.y }.upperBound, 0.05)
        XCTAssertGreaterThan(range(.walking) { $0.offset.y }.upperBound, 0.03)
        XCTAssertGreaterThan(range(.excited) { $0.mouthOpen }.lowerBound, 0.5)
    }

    func testMouthFollowsSpeechEnergyWhileTalking() {
        let quiet = PofudukPoseSampler.pose(.talking, at: 0.3, speechEnergy: 0.05).mouthOpen
        let loud = PofudukPoseSampler.pose(.talking, at: 0.3, speechEnergy: 1).mouthOpen
        XCTAssertGreaterThan(loud, quiet + 0.5)
        XCTAssertGreaterThan(PofudukPoseSampler.pose(.talking, at: 0.4).mouthOpen, 0.2, "moves even without word cues")
    }

    func testReducedIntensityCalmsTheMovementButNotTheFace() {
        let full = PofudukPoseSampler.pose(.jumping, at: 0.45)
        let calm = PofudukPoseSampler.pose(.jumping, at: 0.45, intensity: 0.2)
        XCTAssertLessThan(calm.offset.y, full.offset.y * 0.3)
        XCTAssertEqual(calm.smile, full.smile)
        let none = PofudukPoseSampler.pose(.dancing, at: 0.4, intensity: 0)
        XCTAssertEqual(none.offset, .zero)
        XCTAssertEqual(none.scale, SkyVec3(1, 1, 1))
    }

    func testBlinkClosesBrieflyAndOften() {
        let values = (0..<720).map { PofudukPoseSampler.blink(at: Double($0) * 0.005) }
        XCTAssertEqual(values.max(), 1)
        XCTAssertLessThan(values.min()!, 0.2)
        let closed = values.filter { $0 < 0.9 }.count
        XCTAssertLessThan(closed, 100, "a blink is short")
        XCTAssertEqual(PofudukPoseSampler.blink(at: 0), 1)
    }

    // MARK: World layout and camera

    func testFiveIslandsAreSpreadOutAtDifferentHeightsWithRoomForTheSquare() {
        let all = SkyWorldLayout.placements
        XCTAssertEqual(Set(all.map(\.island)), Set(SkyIsland.allCases))
        XCTAssertGreaterThanOrEqual(Set(all.map { Int($0.position.y * 2) }).count, 4, "different heights")
        for a in all {
            XCTAssertGreaterThan(SkyVec3(a.position.x, 0, a.position.z).length, SkyWorldLayout.squareRadius + a.radius + 0.3,
                                 "\(a.island) clear of the square")
            for b in all where a.island != b.island {
                XCTAssertGreaterThan(a.position.distance(to: b.position), a.radius + b.radius + 0.5, "\(a.island) vs \(b.island)")
            }
        }
        XCTAssertEqual(Set(all.map(\.bobPhase)).count, 5, "they do not bob in step")
    }

    func testEachIslandHasABridgeFromTheSquare() {
        let bridges = SkyWorldLayout.bridges
        XCTAssertEqual(Set(bridges.map(\.island)), Set(SkyIsland.allCases))
        for bridge in bridges {
            XCTAssertLessThan(SkyVec3(bridge.start.x, 0, bridge.start.z).length, SkyWorldLayout.squareRadius + 0.01)
            XCTAssertEqual(bridge.end.y, SkyWorldLayout.placement(of: bridge.island).position.y, accuracy: 0.001)
            XCTAssertGreaterThan(bridge.start.distance(to: bridge.end), 0.5)
        }
    }

    func testCameraLooksAtEachIslandFromADistinctPlace() {
        var positions: Set<SkyVec3> = []
        for island in SkyIsland.allCases {
            let shot = SkyCameraPlan.shot(focusing: island)
            positions.insert(shot.position)
            let placement = SkyWorldLayout.placement(of: island)
            XCTAssertLessThan(shot.target.distance(to: placement.position), 1.5)
            XCTAssertGreaterThan(shot.position.distance(to: shot.target), 6)
            XCTAssertLessThan(shot.position.distance(to: shot.target), 12)
        }
        XCTAssertEqual(positions.count, 5)
    }

    func testBridgeDecksStayLevelAndArchUpwards() {
        for bridge in SkyWorldLayout.bridges {
            let axes = bridge.axes
            XCTAssertEqual(axes.side.y, 0, accuracy: 1e-5, "\(bridge.island): the deck does not roll")
            XCTAssertGreaterThan(axes.up.y, 0.5, "\(bridge.island): the arch bows upwards")
            XCTAssertEqual(axes.along.length, 1, accuracy: 1e-4)
            XCTAssertEqual(axes.up.length, 1, accuracy: 1e-4)
            XCTAssertEqual(axes.along.dot(axes.up), 0, accuracy: 1e-4)
            XCTAssertEqual(axes.along.cross(axes.up).distance(to: axes.side), 0, accuracy: 1e-4, "a rotation, not a mirror")
        }
    }

    func testAFocusedIslandSitsBetweenTheTopBarAndTheCard() {
        for island in SkyIsland.allCases {
            let placement = SkyWorldLayout.placement(of: island)
            let shot = SkyCameraPlan.shot(focusing: island)
            let ground = shot.project(placement.position, aspect: 0.46)!
            XCTAssertGreaterThan(ground.y, 0.1, "\(island) is in the upper half")
            // The tallest thing on an island (1.66 m), on the chosen island (drawn 1.1 times bigger) as it bobs.
            let above = shot.project(placement.position + SkyVec3(0, 1.66 * 1.1 + 0.09, 0), aspect: 0.46)!
            XCTAssertLessThan(above.y, 0.64, "\(island): its sun, cloud or arch stays clear of the top bar")
        }
    }

    func testCameraBlendStartsAndEndsExactlyAndNeverOvershoots() {
        let a = SkyCameraPlan.overview
        let b = SkyCameraPlan.shot(focusing: .storm)
        XCTAssertEqual(SkyCameraPlan.blend(a, b, 0), a)
        XCTAssertEqual(SkyCameraPlan.blend(a, b, 1), b)
        XCTAssertEqual(SkyCameraPlan.blend(a, b, 5), b, "clamped")
        var last = a.position.distance(to: a.position)
        for step in 1...20 {
            let distance = a.position.distance(to: SkyCameraPlan.blend(a, b, Float(step) / 20).position)
            XCTAssertGreaterThanOrEqual(distance, last)
            last = distance
        }
        XCTAssertEqual(SkyCameraPlan.duration(reduceMotion: true), 0, "Reduce Motion cuts instead of flying")
        XCTAssertGreaterThan(SkyCameraPlan.duration(reduceMotion: false), 0.5)
    }

    func testOverviewShowsEveryIslandOnATallPhoneScreen() {
        for aspect: Float in [0.46, 0.56, 0.75] {
            for placement in SkyWorldLayout.placements {
                let p = SkyCameraPlan.overview.project(placement.position, aspect: aspect)!
                let reach = placement.radius * p.size
                XCTAssertLessThan(abs(p.x) + reach / aspect, 0.95, "\(placement.island) fits sideways at \(aspect)")
                XCTAssertGreaterThan(p.y - reach, -0.55, "\(placement.island) is above the island list")
                XCTAssertLessThan(p.y + reach, 0.85, "\(placement.island) is below the top bar")
                XCTAssertGreaterThan(reach, 0.09, "\(placement.island) is big enough to tap")
            }
        }
        let pofuduk = SkyCameraPlan.overview.project(SkyVec3(0, 0.9, 0), aspect: 0.46)!
        XCTAssertGreaterThan(pofuduk.size * 0.5 * 1.8, 0.1, "Pofuduk, a little bigger in the square, stays the centre of it")
    }

    func testFocusedIslandSitsInTheUpperHalfAboveTheCard() {
        for placement in SkyWorldLayout.placements {
            let shot = SkyCameraPlan.shot(focusing: placement.island)
            let p = shot.project(placement.position, aspect: 0.46)!
            XCTAssertGreaterThan(p.y, 0.1, "\(placement.island) above the card")
            XCTAssertLessThan(p.y + placement.radius * p.size, 0.85)
            XCTAssertLessThan(abs(p.x) + placement.radius * p.size / 0.46, 0.95)
            XCTAssertGreaterThan(placement.radius * p.size, 0.25, "close enough to feel like arriving")
        }
        XCTAssertNil(SkyCameraPlan.overview.project(SkyVec3(0, 3, 40), aspect: 0.46), "behind the camera")
    }
}
