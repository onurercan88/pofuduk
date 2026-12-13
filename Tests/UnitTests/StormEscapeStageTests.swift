import XCTest
import PofudukCore
@testable import Pofuduk

@MainActor
final class StormEscapeStageTests: XCTestCase {
    private let screen = CGSize(width: 390, height: 844)
    private var focalLength: Double {
        StormSceneMapping.focalLength(verticalFieldOfView: StormSceneMapping.verticalFieldOfView, height: 844)
    }

    private func draw(_ stage: StormEscapeStage, _ engine: StormEscapeEngine) {
        stage.update(engine: engine, mood: .idle, field: screen, focalLength: focalLength, time: 1, reducesMotion: false)
    }

    private func assertShows(_ stage: StormEscapeStage, _ engine: StormEscapeEngine, file: StaticString = #filePath,
                             line: UInt = #line) {
        for kind in StormDrawn.Kind.allCases {
            XCTAssertEqual(stage.shownCount(kind), engine.drawnObjects.filter { $0.kind == kind }.count, "\(kind)",
                           file: file, line: line)
        }
    }

    func testTheStageShowsExactlyWhatTheRulesHave() {
        let stage = StormEscapeStage()
        var engine = StormEscapeEngine(plan: .showcase(tuning: .make(.adventure)))
        engine.advance(by: StormEscapePlan.showcaseTime)
        draw(stage, engine)
        XCTAssertEqual(stage.shownCount(.hail), 1)
        XCTAssertEqual(stage.shownCount(.lightning), 2)
        assertShows(stage, engine)

        // Later everything has flown past and its place is free again.
        engine.advance(by: 5)
        draw(stage, engine)
        assertShows(stage, engine)
        XCTAssertEqual(stage.shownCount(.hail), 0)

        // A round played through never runs out of places.
        var round = StormEscapeEngine(tuning: .make(.master), seed: 3)
        while round.outcome == nil {
            round.advance(by: 0.2)
            draw(stage, round)
            assertShows(stage, round)
        }
    }
}
