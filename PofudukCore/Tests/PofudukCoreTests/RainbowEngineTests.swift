import XCTest
@testable import PofudukCore

/// The rules of Rainbow Island: four puzzles, four quarters of a rainbow.
final class RainbowEngineTests: XCTestCase {
    private func engine(_ difficulty: SkyDifficulty, easyControls: Bool = false, seed: UInt64 = 7) -> RainbowEngine {
        RainbowEngine(tuning: .make(difficulty, easyControls: easyControls), seed: seed)
    }

    /// Answers the puzzle on screen correctly.
    private func solve(_ e: inout RainbowEngine) {
        if e.phase == .looking { e.ready() }
        while e.phase == .puzzle, let next = e.nextSlot { XCTAssertTrue(e.pick(e.target[next])) }
        if e.stage == .clues { XCTAssertTrue(e.check()) }
        XCTAssertEqual(e.phase, .explanation)
    }

    private func play(_ e: inout RainbowEngine, to stage: RainbowStage) {
        while e.stage != stage {
            solve(&e)
            e.next()
        }
    }

    /// A crystal of the tray that does not belong in the next place.
    private func wrong(_ e: RainbowEngine) -> RainbowColor {
        e.choices.first { $0 != e.target[e.nextSlot!] && !e.isPlaced($0) && !e.tried.contains($0) }!
    }

    func testAFlawlessRescueRepairsFourQuartersAndIsRewarded() {
        for difficulty in SkyDifficulty.allCases {
            var e = engine(difficulty)
            for stage in RainbowStage.allCases {
                XCTAssertEqual(e.stage, stage)
                solve(&e)
                e.next()
            }
            XCTAssertEqual(e.outcome, .completed)
            XCTAssertEqual(e.solved, 4)
            XCTAssertEqual(e.score, 4 * RainbowEngine.firstTryPoints + RainbowEngine.flawlessBonus)
            let result = e.result(difficulty: difficulty)!
            XCTAssertEqual(result.tier, .gold)
            XCTAssertEqual(result.game, .rainbowRescue)
            XCTAssertEqual(result.metrics.puzzlesSolved, 4)
            XCTAssertTrue(SkyDailyTask.restoreRainbow.isMet(by: result))
        }
    }

    func testTheFirstPuzzleFillsFromTheOutsideInAndAWrongCrystalCostsOnce() {
        var e = engine(.adventure)
        XCTAssertEqual(e.target, RainbowColor.allCases)
        XCTAssertEqual(e.given.count, 2)
        XCTAssertEqual(Set(e.choices), Set(e.target.indices.filter { !e.given.contains($0) }.map { e.target[$0] }))
        let next = e.nextSlot!
        XCTAssertEqual(next, e.slots.indices.first { !e.given.contains($0) })
        let other = wrong(e)
        XCTAssertFalse(e.pick(other))
        XCTAssertFalse(e.pick(other), "tried already")
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.mistakes, 1)
        XCTAssertEqual(e.hint, SkyWorldTexts.rainbowNeighbourHint(e.target[next]))
        XCTAssertTrue(e.pick(e.target[next]))
        XCTAssertTrue(e.tried.isEmpty)
        XCTAssertNil(e.hint)
        solve(&e)
        XCTAssertEqual(e.score, RainbowEngine.laterTryPoints)
    }

    func testTheStripNeverOffersAColourItAlreadyShows() {
        let expected: [SkyDifficulty: (strip: Int, gaps: Int, choices: Int)] = [.easy: (3, 1, 3), .adventure: (4, 2, 4), .master: (5, 3, 5)]
        for difficulty in SkyDifficulty.allCases {
            for seed in 0..<80 {
                var e = engine(difficulty, seed: UInt64(seed))
                play(&e, to: .missing)
                let shape = expected[difficulty]!
                XCTAssertEqual(e.target.count, shape.strip)
                XCTAssertEqual(e.slots.filter { $0 == nil }.count, shape.gaps)
                XCTAssertEqual(e.choices.count, shape.choices)
                XCTAssertEqual(Set(e.choices).count, shape.choices)
                XCTAssertTrue(Set(e.choices).isDisjoint(with: e.slots.compactMap { $0 }), "seed \(seed)")
                let answers = zip(e.target, e.slots).compactMap { $1 == nil ? $0 : nil }
                XCTAssertTrue(Set(answers).isSubset(of: e.choices))
                // A piece of a rainbow: neighbours, in one direction or the other.
                let steps = zip(e.target, e.target.dropFirst()).map { $1.rawValue - $0.rawValue }
                XCTAssertEqual(Set(steps), [difficulty == .master ? -1 : 1], "seed \(seed)")
            }
        }
    }

    func testOnlyTheMasterStripRunsBackwardsLikeTheSecondRainbow() {
        XCTAssertFalse(RainbowTuning.make(.easy, easyControls: false).secondBow)
        XCTAssertFalse(RainbowTuning.make(.adventure, easyControls: false).secondBow)
        XCTAssertTrue(RainbowTuning.make(.master, easyControls: false).secondBow)
        var e = engine(.easy)
        play(&e, to: .missing)
        XCTAssertNil(e.slots[1], "a single gap sits between two colours")
    }

    func testTheTrayIsNeverAlreadyInTheOrderThatSolvesIt() {
        for difficulty in SkyDifficulty.allCases {
            for seed in 0..<120 {
                var e = engine(difficulty, seed: UInt64(seed))
                for stage in [RainbowStage.order, .missing, .clues] {
                    play(&e, to: stage)
                    let answers = zip(e.target, e.slots).compactMap { $1 == nil ? $0 : nil }
                    if answers.count > 1 { XCTAssertFalse(e.choices.starts(with: answers), "\(difficulty) \(stage) seed \(seed)") }
                }
            }
        }
    }

    func testARememberedRowIsShownAgainAfterAWrongCrystal() {
        var e = engine(.adventure)
        play(&e, to: .memory)
        XCTAssertEqual(e.phase, .looking)
        XCTAssertEqual(e.lookLeft, 5)
        XCTAssertEqual(e.target.count, 4)
        XCTAssertEqual(Set(e.target).count, 4)
        XCTAssertEqual(e.choices.count, 6)
        XCTAssertTrue(Set(e.target).isSubset(of: e.choices))
        XCTAssertFalse(e.pick(e.target[0]), "not while the row is showing")
        e.tick(by: 6)
        XCTAssertEqual(e.phase, .puzzle)
        XCTAssertTrue(e.pick(e.target[0]))
        XCTAssertFalse(e.pick(e.target[0]), "it stands there already")
        XCTAssertFalse(e.pick(wrong(e)))
        XCTAssertEqual(e.phase, .looking)
        XCTAssertEqual(e.slots, [nil, nil, nil, nil], "answering starts again")
        XCTAssertEqual(e.hint, SkyWorldTexts.rainbowMemoryHint)
        e.ready()
        XCTAssertNil(e.hint)
        solve(&e)
    }

    func testTheRowFromCluesCanBeTakenBackAndAWrongOneCostsOnce() {
        var e = engine(.adventure)
        play(&e, to: .clues)
        XCTAssertEqual(e.target.count, 4)
        XCTAssertEqual(Set(e.choices), Set(e.target))
        XCTAssertFalse(e.check(), "not full yet")
        for color in e.target.reversed() { XCTAssertTrue(e.pick(color), "any crystal may be tried on any platform") }
        XCTAssertEqual(e.mistakes, 0, "judged only when checked")
        XCTAssertFalse(e.check())
        XCTAssertFalse(e.check(), "the same row again")
        XCTAssertEqual(e.mistakes, 1)
        XCTAssertEqual(e.lives, 2)
        XCTAssertNotNil(e.broken)
        XCTAssertFalse(e.broken!.holds(in: e.slots.compactMap { $0 }))
        for index in e.slots.indices { XCTAssertTrue(e.takeBack(index)) }
        XCTAssertNil(e.broken)
        XCTAssertFalse(e.takeBack(0), "empty already")
        for color in e.target { e.pick(color) }
        XCTAssertTrue(e.check())
        XCTAssertEqual(e.phase, .explanation)
    }

    func testTheEasyModeHasNoLivesAndTheOthersEndWhenTheyRunOut() {
        var easy = engine(.easy)
        for _ in 0..<2 { easy.pick(wrong(easy)) }
        XCTAssertNil(easy.lives)
        XCTAssertNil(easy.outcome)

        var e = engine(.adventure)
        for _ in 0..<3 { e.pick(wrong(e)) }
        XCTAssertEqual(e.outcome, .outOfLives)
        XCTAssertEqual(e.phase, .finished)
        let result = e.result(difficulty: .adventure)!
        XCTAssertFalse(result.completed)
        XCTAssertEqual(result.tier, .none)
        XCTAssertFalse(SkyDailyTask.restoreRainbow.isMet(by: result))
    }

    func testTheMasterClockCostsALifeAndNothingRunsOutWithEasyControls() {
        var e = engine(.master)
        XCTAssertEqual(e.timeLeft, 60)
        e.tick(by: 61)
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hint, SkyWorldTexts.rainbowTimeUp)
        XCTAssertEqual(e.timeLeft, 60)

        var calm = engine(.master, easyControls: true)
        XCTAssertNil(calm.timeLeft)
        play(&calm, to: .memory)
        XCTAssertNil(calm.lookLeft)
        calm.tick(by: 600)
        XCTAssertEqual(calm.phase, .looking)
        XCTAssertNil(RainbowTuning.make(.adventure, easyControls: false, timed: false).lookSeconds)
    }

    func testHintsSayLessTheHarderTheMode() {
        var easy = engine(.easy)
        let next = easy.nextSlot!
        easy.pick(wrong(easy))
        XCTAssertEqual(easy.hint, SkyWorldTexts.rainbowNameHint(easy.target[next]))
        var master = engine(.master)
        master.pick(wrong(master))
        XCTAssertEqual(master.hint, SkyWorldTexts.rainbowThinkAgain)
        XCTAssertEqual(SkyWorldTexts.rainbowNeighbourHint(.red), "En dışta kırmızı vardır.")
        XCTAssertEqual(SkyWorldTexts.rainbowNeighbourHint(.yellow), "Turuncudan sonra sarı gelir.")
        XCTAssertEqual(SkyWorldTexts.rainbowNameHint(.yellow), "Sıradaki renk: sarı, yıldız şekli.")
    }

    func testEveryLineCanBeSaid() {
        let lines = SkyWorldTexts.allSpoken
        for stage in RainbowStage.allCases {
            XCTAssertTrue(lines.contains(SkyWorldTexts.rainbowPrompt(stage)))
            XCTAssertTrue(lines.contains(SkyWorldTexts.rainbowFactLine(stage)))
        }
        XCTAssertEqual(SkyWorldTexts.rainbowFact(at: -1), SkyWorldTexts.rainbowInfoCards.last)
        XCTAssertTrue(SkyWorldTexts.rainbowStory.contains(RainbowColor.allCases.map(\.name).joined(separator: ", ")))
    }
}
