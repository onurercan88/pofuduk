import XCTest
@testable import PofudukCore

final class StormSceneModelTests: XCTestCase {
    private let screens: [(Double, Double)] = [(375, 667), (390, 844), (430, 932)]

    /// What the 3D camera sees of a placed point, worked out by the independent camera maths of the world.
    private func onScreen(_ point: SkyVec3, _ width: Double, _ height: Double) -> (x: Double, y: Double)? {
        let shot = SkyCameraShot(position: SkyVec3(0, 0, 0), target: SkyVec3(0, 0, -1),
                                 fieldOfView: Float(StormSceneMapping.verticalFieldOfView))
        guard let seen = shot.project(point, aspect: Float(width / height)) else { return nil }
        return ((Double(seen.x) + 1) / 2 * width, (1 - Double(seen.y)) / 2 * height)
    }

    func testThingsInTheSceneAppearExactlyWhereTheFlatDrawingHasThem() {
        for (width, height) in screens {
            let field = StormFieldProjection(width: width, height: height)
            let focal = StormSceneMapping.focalLength(verticalFieldOfView: StormSceneMapping.verticalFieldOfView, height: height)
            let mapping = StormSceneMapping(field: field, focalLength: focal)
            for x in [-1.0, -0.4, 0, 0.55, 1.0] {
                for depth in [0.0, 0.25, 0.6, 1.0] {
                    for bias in [0.0, StormSceneMapping.forwardBias] {
                        let wanted = field.point(x: x, depth: depth)
                        let placed = mapping.place(screenX: wanted.x, screenY: wanted.y,
                                                   viewDepth: mapping.viewDepth(depth: depth), towardCamera: bias)
                        guard let seen = onScreen(placed.position, width, height) else { return XCTFail("behind the camera") }
                        XCTAssertEqual(seen.x, wanted.x, accuracy: 0.5, "\(width) x \(x) depth \(depth)")
                        XCTAssertEqual(seen.y, wanted.y, accuracy: 0.5, "\(width) x \(x) depth \(depth)")
                    }
                }
            }
        }
    }

    /// Straight lanes: a field position keeps the same place across at every depth, and a length the same size.
    func testLanesStayStraightAndSizesStayTheSame() {
        let field = StormFieldProjection(width: 390, height: 844)
        let focal = StormSceneMapping.focalLength(verticalFieldOfView: 40, height: 844)
        let mapping = StormSceneMapping(field: field, focalLength: focal)
        for depth in [0.0, 0.5, 1.0] {
            let at = field.point(x: 0.5, depth: depth)
            let viewDepth = mapping.viewDepth(depth: depth)
            let placed = mapping.place(screenX: at.x, screenY: at.y, viewDepth: viewDepth)
            XCTAssertEqual(Double(placed.position.x), 0.5 * StormSceneMapping.metresPerLaneUnit, accuracy: 1e-4)
            let size = mapping.metres(points: field.length(0.2, depth: depth), viewDepth: viewDepth)
            XCTAssertEqual(Double(size), 0.2 * StormSceneMapping.metresPerLaneUnit, accuracy: 1e-4)
        }
    }

    func testThe3DPofudukIsAsWideAsTheRulesSay() {
        let halfWidth = PofudukCloudShape.bodyMesh().positions.map { abs($0.x) }.max() ?? 0
        XCTAssertEqual(Double(halfWidth) / StormSceneMapping.metresPerLaneUnit, 0.27, accuracy: 0.01)
    }

    func testTheStormCloudMeshIsAsWideAsTheSceneScalesItBy() {
        let mesh = CloudMeshBuilder.build(blobs: PofudukCloudShape.stormCloudBlobs,
                                          smoothness: PofudukCloudShape.stormCloudSmoothness, rings: 14, segments: 28)
        XCTAssertEqual(mesh.positions.map { abs($0.x) }.max() ?? 0, 0.54, accuracy: 0.02)
        XCTAssertNotNil(PofudukCloudShape.stormFrontZ(x: 0.14, y: 0.02))
        XCTAssertNotNil(PofudukCloudShape.stormFrontZ(x: 0, y: -0.1))
    }

    func testWhateverCanTouchHimIsDrawnOnHisLineWhereTheRulesHaveIt() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 1...6 {
                var engine = StormEscapeEngine(tuning: .make(difficulty), seed: UInt64(seed))
                while engine.outcome == nil {
                    engine.advance(by: 1.0 / 30)
                    let drawn = engine.drawnObjects
                    for hazard in engine.plan.hazards where hazard.isTouching(at: engine.elapsed) {
                        let kinds: [StormDrawn.Kind] = [.hail, .stormCloud, .lightning]
                        guard let thing = drawn.first(where: { $0.key.id == hazard.id && kinds.contains($0.kind) }) else {
                            return XCTFail("\(difficulty) \(seed): a hazard that can touch him is not drawn")
                        }
                        XCTAssertEqual(thing.depth, 0, accuracy: 1e-9)
                        XCTAssertEqual(thing.x, hazard.xPosition(at: engine.elapsed), accuracy: 1e-9)
                        XCTAssertEqual(thing.fade, 1)
                    }
                }
            }
        }
    }

    func testThereIsAlwaysRoomForEverythingOnScreen() {
        for difficulty in SkyDifficulty.allCases {
            for easy in [false, true] {
                for seed in 1...20 {
                    var engine = StormEscapeEngine(tuning: .make(difficulty, easyControls: easy), seed: UInt64(seed))
                    while engine.outcome == nil {
                        engine.advance(by: 0.1)
                        let drawn = engine.drawnObjects
                        for kind in StormDrawn.Kind.allCases {
                            XCTAssertLessThanOrEqual(drawn.filter { $0.kind == kind }.count, StormLook.capacity(kind),
                                                     "\(difficulty) \(seed) \(kind)")
                        }
                        XCTAssertEqual(Set(drawn.map(\.key)).count, drawn.count, "keys are unique")
                    }
                }
            }
        }
    }

    func testTheShowcaseHasOneOfEverythingAndNothingHitsHim() {
        for difficulty in SkyDifficulty.allCases {
            var engine = StormEscapeEngine(plan: .showcase(tuning: .make(difficulty)))
            engine.advance(by: StormEscapePlan.showcaseTime)
            let drawn = engine.drawnObjects
            XCTAssertEqual(Set(drawn.map(\.kind)), Set(StormDrawn.Kind.allCases), "\(difficulty)")
            XCTAssertTrue(drawn.contains { $0.kind == .lightning && $0.phase == .warning }, "\(difficulty)")
            XCTAssertTrue(drawn.contains { $0.kind == .lightning && $0.phase == .active }, "\(difficulty)")
            XCTAssertEqual(engine.hits, 0, "\(difficulty)")
            XCTAssertTrue(engine.hasShield, "\(difficulty)")
            XCTAssertTrue(engine.isProtected, "\(difficulty)")
            XCTAssertNotEqual(engine.activeWind, 0, "\(difficulty)")
        }
    }

    func testPosesKeepHimOnHisSpot() {
        XCTAssertEqual(StormLook.pose(mood: .idle, dazed: false), .floating)
        XCTAssertEqual(StormLook.pose(mood: .celebrating, dazed: false), .happy)
        XCTAssertEqual(StormLook.pose(mood: .happy, dazed: true), .surprised)
        for mood in CharacterMood.allCases {
            XCTAssertTrue([.floating, .happy, .surprised].contains(StormLook.pose(mood: mood, dazed: false)))
        }
    }

    func testTheBoltEndsOnItsSpotAndTheWindRunsItsWay() {
        let bolt = StormLook.boltPoints()
        XCTAssertEqual(bolt.first?.t, 0)
        XCTAssertEqual(bolt.last?.t, 1)
        XCTAssertEqual(bolt.last?.x, 0)
        let early = StormLook.windStreak(0, time: 0.1, direction: 1, still: false)
        let later = StormLook.windStreak(0, time: 0.3, direction: 1, still: false)
        XCTAssertGreaterThan(later.x, early.x)
        XCTAssertLessThan(StormLook.windStreak(0, time: 0.3, direction: -1, still: false).x,
                          StormLook.windStreak(0, time: 0.1, direction: -1, still: false).x)
        XCTAssertEqual(StormLook.windStreak(2, time: 0.1, direction: 1, still: true).x,
                       StormLook.windStreak(2, time: 7, direction: 1, still: true).x)
    }
}
