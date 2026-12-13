import XCTest
@testable import PofudukCore

/// The crystal's drawn shape and the way the finished one is turned in the hand.
final class SnowflakeGeometryTests: XCTestCase {
    private func points(_ shapes: [SnowPolygon]) -> [SnowPoint] { shapes.flatMap { $0 } }

    /// Every point of one set lies on a point of the other (order of the polygons does not matter).
    private func assertSamePoints(_ a: [SnowPoint], _ b: [SnowPoint], _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, message, line: line)
        for p in a {
            XCTAssertTrue(b.contains { hypot($0.x - p.x, $0.y - p.y) < 1e-6 }, "\(message) \(p)", line: line)
        }
    }

    func testACrystalLooksTheSameTurnedBySixtyDegrees() {
        for arm in [SnowArm([.short, .long]), SnowArm([.plate, .none, .short]), SnowArm([.long, .plate, .long])] {
            let shape = points(SnowGeometry.crystal(arm))
            assertSamePoints(shape.map { $0.turned(by: 60) }, shape, arm.summary)
        }
    }

    func testAnArmIsTheSameOnBothSides() {
        let shape = points(SnowGeometry.arm(SnowArm([.long, .plate, .short])))
        assertSamePoints(shape.map { SnowPoint(-$0.x, $0.y) }, shape)
    }

    func testEveryBranchChangesTheDrawing() {
        let plain = points(SnowGeometry.arm(SnowArm([.none, .none, .none])))
        for ring in 0..<3 {
            var seen: [[SnowPoint]] = [plain]
            for branch in [SnowBranch.short, .long, .plate] {
                var arm = SnowArm([.none, .none, .none])
                arm.branches[ring] = branch
                let shape = points(SnowGeometry.arm(arm))
                XCTAssertFalse(seen.contains(shape), "ring \(ring), \(branch) looks like another one")
                seen.append(shape)
            }
        }
    }

    func testTurnedRingsOnlyLineUpAfterAWholeSixthOfACircle() {
        let arm = SnowArm([.short, .long, .plate])
        let straight = points(SnowGeometry.crystal(arm))
        assertSamePoints(points(SnowGeometry.crystal(arm, turns: [SnowGeometry.turnsPerArm, 0, 0])), straight)
        for turns in 1..<SnowGeometry.turnsPerArm {
            let turned = points(SnowGeometry.crystal(arm, turns: [0, turns, 0]))
            XCTAssertFalse(turned.allSatisfy { p in straight.contains { hypot($0.x - p.x, $0.y - p.y) < 1e-6 } }, "\(turns)")
        }
    }

    func testTheRingsDrawnOneByOneAreTheSameCrystal() {
        let arm = SnowArm([.short, .long, .plate])
        let turns = [1, 0, 3]
        let pieces = SnowGeometry.ringPieces(arm, turns: turns)
        XCTAssertEqual(pieces.count, 3, "one group to a ring")
        assertSamePoints(points(pieces.flatMap { $0 }), points(SnowGeometry.crystal(arm, turns: turns)))
    }

    func testAMissingArmLeavesFive() {
        let arm = SnowArm([.short, .short])
        let one = SnowGeometry.arm(arm).count
        XCTAssertEqual(SnowGeometry.crystal(arm).count, 1 + 6 * one)
        XCTAssertEqual(SnowGeometry.crystal(arm, missing: 2).count, 1 + 5 * one)
    }

    func testAnArmStaysInsideItsUnit() {
        for p in points(SnowGeometry.arm(SnowArm([.long, .long, .plate]))) {
            XCTAssertTrue((-0.4...0.4).contains(p.x) && (0.0...1.1).contains(p.y), "\(p)")
        }
    }

    func testTheArmsPiecesOverlapSoNoHairlineShows() {
        let arm = SnowArm([.short, .long, .plate])
        for ring in 1..<3 {
            let inner = SnowGeometry.armPart(arm, ring: ring - 1)[0].map(\.y).max()!
            let outer = SnowGeometry.armPart(arm, ring: ring)[0].map(\.y).min()!
            XCTAssertLessThan(outer, inner - 0.004, "ring \(ring)")
        }
    }

    func testTheArmIsSaidInWords() {
        XCTAssertEqual(SnowArm([.short, .plate]).summary, "içte kısa dal, dışta plaka")
        XCTAssertEqual(SnowArm([.none, .long, .short]).summary, "içte dal yok, ortada uzun dal, dışta kısa dal")
        XCTAssertEqual(SnowArm([.short, .long]).differences(from: SnowArm([.short, .plate])), 1)
    }

    func testThePlateIsTurnedOnlySoFarThatItsFrontStillShows() {
        var pose = SnowPose(yaw: 0, pitch: 0)
        let front = pose.project(SnowPoint(0.5, 0.25), front: true)
        let back = pose.project(SnowPoint(0.5, 0.25), front: false)
        XCTAssertEqual(front.point.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(front.point.y, 0.25, accuracy: 1e-9)
        XCTAssertGreaterThan(front.depth, back.depth)
        pose = pose.turned(yawBy: 500, pitchBy: -500)
        XCTAssertEqual(pose.yaw, SnowPose.maxYaw)
        XCTAssertEqual(pose.pitch, -SnowPose.maxPitch)
        for yaw in stride(from: -70.0, through: 70, by: 35) {
            for pitch in stride(from: -60.0, through: 60, by: 30) {
                let p = SnowPose(yaw: yaw, pitch: pitch)
                XCTAssertGreaterThan(p.project(SnowPoint(0, 0), front: true).depth,
                                     p.project(SnowPoint(0, 0), front: false).depth, "\(yaw) \(pitch)")
            }
        }
    }
}
