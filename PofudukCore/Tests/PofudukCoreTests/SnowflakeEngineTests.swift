import XCTest
@testable import PofudukCore

/// The workshop's rules: the four puzzles in each mode.
final class SnowflakeEngineTests: XCTestCase {
    private let seeds = UInt64(1)...60

    private func engine(_ difficulty: SkyDifficulty = .adventure, easyControls: Bool = false, seed: UInt64 = 7) -> SnowflakeEngine {
        SnowflakeEngine(tuning: .make(difficulty, easyControls: easyControls), seed: seed)
    }

    private func right(_ e: SnowflakeEngine) -> Int { e.options.firstIndex(of: e.arm)! }
    private func wrong(_ e: SnowflakeEngine) -> Int { e.options.indices.first { e.options[$0] != e.arm && !e.ruledOut.contains($0) }! }

    /// Finishes the puzzle on screen without a miss.
    private func solve(_ e: inout SnowflakeEngine) {
        switch e.puzzle {
        case .missingArm, .memory:
            e.ready()
            e.pick(right(e))
        case .rings:
            for ring in e.turns.indices {
                while e.phase == .puzzle, e.turns[ring] != 0 { e.turnRing(ring) }
            }
        case .symmetry:
            for place in e.draft.indices {
                while e.draft[place] != e.arm.branches[place] { e.cycle(place) }
            }
            e.check()
        }
    }

    /// Plays up to the given puzzle.
    private func play(_ e: inout SnowflakeEngine, to puzzle: SnowPuzzle) {
        while e.puzzle != puzzle {
            solve(&e)
            e.next()
        }
    }

    func testTheModeSetsTheRules() {
        let easy = SnowflakeTuning.make(.easy, easyControls: false)
        XCTAssertNil(easy.lives)
        XCTAssertNil(easy.timeLimit)
        XCTAssertNil(easy.lookSeconds)
        XCTAssertEqual(easy.latePlaces, 2)
        let adventure = SnowflakeTuning.make(.adventure, easyControls: false)
        XCTAssertEqual(adventure.lives, 3)
        XCTAssertNil(adventure.timeLimit)
        XCTAssertEqual(adventure.lookSeconds, 5)
        XCTAssertEqual(SnowPuzzle.allCases.map { adventure.places(for: $0) }, [2, 2, 3, 3], "it grows harder")
        let master = SnowflakeTuning.make(.master, easyControls: false)
        XCTAssertEqual(master.optionCount, 4)
        XCTAssertEqual(master.timeLimit, 60)
        XCTAssertTrue(master.linksRings)
        XCTAssertFalse(master.hints)
        for gentle in [SnowflakeTuning.make(.master, easyControls: true),
                       SnowflakeTuning.make(.master, easyControls: false, timed: false)] {
            XCTAssertNil(gentle.timeLimit)
            XCTAssertNil(gentle.lookSeconds)
        }
        for difficulty in SkyDifficulty.allCases {
            let tuning = SnowflakeTuning.make(difficulty, easyControls: false)
            XCTAssertLessThanOrEqual(tuning.optionCount, tuning.kinds.count, "every varied place can differ in every arm")
        }
    }

    func testTheChoicesCannotBeGuessedByCountingTheMostCommonPart() {
        for difficulty in SkyDifficulty.allCases {
            for seed in seeds {
                var e = engine(difficulty, seed: seed)
                for puzzle in [SnowPuzzle.missingArm, .memory] {
                    play(&e, to: puzzle)
                    XCTAssertEqual(e.options.count, e.tuning.optionCount)
                    XCTAssertEqual(e.options.filter { $0 == e.arm }.count, 1)
                    XCTAssertEqual(Set(e.options).count, e.options.count, "\(e.options)")
                    XCTAssertTrue(e.arm.branches.contains { $0 != .none })
                    for place in e.arm.branches.indices {
                        let values = Set(e.options.map { $0.branches[place] })
                        XCTAssertTrue(values.count == 1 || values.count == e.options.count, "\(difficulty) \(e.options)")
                    }
                }
            }
        }
    }

    func testAWrongArmIsRuledOutAndCostsALife() {
        var e = engine()
        let index = wrong(e)
        XCTAssertFalse(e.pick(index))
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.ruledOut, [index])
        XCTAssertEqual(e.hint, SkyWorldTexts.snowArmHint)
        XCTAssertFalse(e.pick(index), "it cannot be chosen twice")
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.drainEvents(), [.miss(livesLeft: 2)])
        XCTAssertTrue(e.pick(right(e)))
        XCTAssertEqual(e.score, SnowflakeEngine.laterTryPoints)
        XCTAssertEqual(e.phase, .explanation)
    }

    func testTheRingsStartOutOfLineAndTheFewestTurnsBringThemHome() {
        for difficulty in SkyDifficulty.allCases {
            for seed in seeds {
                var e = engine(difficulty, seed: seed)
                play(&e, to: .rings)
                XCTAssertEqual(e.turns.count, e.arm.branches.count)
                XCTAssertFalse(e.turns.contains(0))
                XCTAssertGreaterThan(Set(e.turns).count, 1, "turned alike it would look like a whole crystal")
                XCTAssertFalse(e.arm.branches.contains(.none))
                let fewest = e.fewestTurns(e.turns)
                var taps = 0
                _ = e.drainEvents()
                for ring in e.turns.indices {
                    while e.phase == .puzzle, e.turns[ring] != 0 {
                        e.turnRing(ring)
                        taps += 1
                    }
                }
                XCTAssertEqual(e.phase, .explanation, "\(difficulty) \(seed)")
                XCTAssertEqual(taps, fewest, "\(difficulty) \(seed)")
                XCTAssertEqual(e.lives, difficulty.lives, "turning never costs a life")
            }
        }
    }

    func testALinkedRingTakesTheNextOneWithIt() {
        var e = engine(.master)
        play(&e, to: .rings)
        let before = e.turns
        e.turnRing(0)
        XCTAssertEqual(e.turns[0], (before[0] + 1) % 4)
        XCTAssertEqual(e.turns[1], (before[1] + 1) % 4)
        XCTAssertEqual(e.turns[2], before[2])
    }

    func testARingCanBeTurnedBack() {
        var e = engine(.master)
        play(&e, to: .rings)
        let before = e.turns
        e.turnRing(0)
        e.turnRing(0, by: -1)
        XCTAssertEqual(e.turns, before)
        XCTAssertFalse(e.turnRing(0, by: 2), "one step at a time")
    }

    func testTheBrokenCrystalIsToldInWords() {
        for difficulty in SkyDifficulty.allCases {
            var e = engine(difficulty)
            play(&e, to: .symmetry)
            let words = e.brokenSummary
            for (place, name) in SnowArm.placeNames(e.arm.branches.count).enumerated() {
                XCTAssertTrue(words.contains("\(name) \(e.arm.branches[place].name)"), "\(difficulty): \(words)")
            }
            XCTAssertTrue(words.contains("kırık"))
        }
    }

    func testTurningFarTooOftenStillSolvesButIsNotAFirstTry() {
        var e = engine()
        play(&e, to: .rings)
        let firstTries = e.firstTries, score = e.score
        for _ in 0..<SnowGeometry.turnsPerArm { e.turnRing(0) }
        solve(&e)
        XCTAssertEqual(e.firstTries, firstTries)
        XCTAssertEqual(e.score, score + SnowflakeEngine.laterTryPoints)
    }

    func testTheBrokenCrystalStillHoldsEveryPart() {
        for difficulty in SkyDifficulty.allCases {
            for seed in seeds {
                var e = engine(difficulty, seed: seed)
                play(&e, to: .symmetry)
                let places = e.arm.branches.count
                XCTAssertEqual(e.survives.count, SnowGeometry.armCount)
                for place in 0..<places {
                    let arms = e.survives.filter { $0[place] }.count
                    XCTAssertEqual(arms, max(1, e.tuning.clueArms), "\(difficulty) place \(place)")
                }
                let whole = e.survives.filter { !$0.contains(false) }.count
                XCTAssertEqual(whole, e.tuning.clueArms == 0 ? 1 : 0, "\(difficulty)")
                XCTAssertEqual(e.draft.count, places)
                XCTAssertFalse(e.isDraftFilled)
            }
        }
    }

    func testCheckingNeedsEveryPlaceAndAWrongOneIsAMiss() {
        var e = engine()
        play(&e, to: .symmetry)
        _ = e.drainEvents()
        XCTAssertFalse(e.check(), "nothing is chosen yet")
        XCTAssertEqual(e.lives, 3)
        for place in e.draft.indices {
            repeat { e.cycle(place) } while e.draft[place] == e.arm.branches[place]
        }
        XCTAssertTrue(e.isDraftFilled)
        XCTAssertFalse(e.check())
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.hint, SkyWorldTexts.snowSymmetryHint("içte"))
        XCTAssertTrue(e.checked)
        XCTAssertFalse(e.check(), "the same answer again, as with a double tap")
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.mistakes, 1)
        e.cycle(0)
        XCTAssertFalse(e.checked)
        solve(&e)
        XCTAssertEqual(e.phase, .explanation)
    }

    func testTheCrystalToRememberIsShownThenHiddenAndShownAgainAfterAMiss() {
        var e = engine()
        play(&e, to: .memory)
        XCTAssertEqual(e.phase, .looking)
        XCTAssertFalse(e.pick(0), "not while it is on screen")
        e.tick(by: 4.9)
        XCTAssertEqual(e.phase, .looking)
        e.tick(by: 0.2)
        XCTAssertEqual(e.phase, .puzzle)
        e.pick(wrong(e))
        XCTAssertEqual(e.phase, .looking)
        e.ready()
        XCTAssertTrue(e.pick(right(e)))
    }

    func testLookingAgainTakesItsHintAway() {
        var e = engine()
        play(&e, to: .memory)
        e.ready()
        e.pick(wrong(e))
        XCTAssertEqual(e.hint, SkyWorldTexts.snowMemoryHint)
        e.ready()
        XCTAssertNil(e.hint, "the crystal is hidden again, so there is nothing left to look at")
    }

    func testWithoutATimerTheCrystalWaitsForThePlayer() {
        var e = engine(.easy)
        play(&e, to: .memory)
        e.tick(by: 1000)
        XCTAssertEqual(e.phase, .looking)
        e.ready()
        XCTAssertEqual(e.phase, .puzzle)
    }

    func testTheTimeRunsOnlyWhileAnswering() {
        var e = engine(.master)
        e.tick(by: 30)
        XCTAssertEqual(e.timeLeft, 30)
        e.tick(by: 31)
        XCTAssertEqual(e.lives, 2)
        XCTAssertEqual(e.timeLeft, 60)
        XCTAssertEqual(e.hint, SkyWorldTexts.snowTimeUp)
        solve(&e)
        XCTAssertNil(e.timeLeft)
        e.tick(by: 100)
        XCTAssertEqual(e.lives, 2, "the explanation waits")
        e.next()
        play(&e, to: .memory)
        XCTAssertNil(e.timeLeft, "looking is not answering")
        e.ready()
        XCTAssertEqual(e.timeLeft, 60)
    }

    func testAWholeRoundWithoutAMissEarnsTheBadge() {
        for difficulty in SkyDifficulty.allCases {
            var e = engine(difficulty)
            for _ in SnowPuzzle.allCases {
                solve(&e)
                XCTAssertNil(e.result(difficulty: difficulty))
                e.next()
            }
            XCTAssertEqual(e.outcome, .completed)
            let result = e.result(difficulty: difficulty)!
            XCTAssertEqual(result.game, .snowflakeWorkshop)
            XCTAssertTrue(result.completed)
            XCTAssertEqual(result.tier, .gold)
            XCTAssertEqual(result.score, 4 * SnowflakeEngine.firstTryPoints + SnowflakeEngine.flawlessBonus)
            XCTAssertEqual(result.metrics.puzzlesSolved, 4)
            var progress = SkyWorldProgress()
            let reward = SkyRewardEngine.apply(result, to: &progress, day: "2026-12-13")
            XCTAssertEqual(reward.newBadges, [.snowCrystal])
            XCTAssertTrue(reward.newAccessories.contains(.scarf))
            XCTAssertEqual(reward.completedTasks, [.snowflake])
        }
    }

    func testLosingEveryLifeEndsTheRoundButKeepsTheFinishedCrystals() {
        var e = engine()
        play(&e, to: .symmetry)
        for place in e.draft.indices {
            repeat { e.cycle(place) } while e.draft[place] == e.arm.branches[place]
        }
        for _ in 0..<3 {
            e.check()
            // Another wrong choice at the first place, so the next check counts.
            repeat { e.cycle(0) } while e.draft[0] == e.arm.branches[0]
        }
        XCTAssertEqual(e.outcome, .outOfLives)
        XCTAssertEqual(e.phase, .finished)
        XCTAssertFalse(e.check())
        let result = e.result(difficulty: .adventure)!
        XCTAssertFalse(result.completed)
        XCTAssertEqual(result.tier, .none)
        XCTAssertEqual(result.metrics.puzzlesSolved, 2)
        XCTAssertTrue(SkyDailyTask.snowflake.isMet(by: result))
    }

    func testAnEasyRoundCannotBeLost() {
        var e = engine(.easy)
        play(&e, to: .symmetry)
        for place in e.draft.indices {
            repeat { e.cycle(place) } while e.draft[place] == e.arm.branches[place]
        }
        for _ in 0..<20 { e.check() }
        XCTAssertNil(e.outcome)
        XCTAssertNil(e.lives)
    }

    func testEveryLineCanBeSaid() {
        let lines = SkyWorldTexts.allSpoken
        for puzzle in SnowPuzzle.allCases {
            XCTAssertTrue(lines.contains(SkyWorldTexts.snowPrompt(puzzle)))
            XCTAssertTrue(lines.contains(SkyWorldTexts.snowFactLine(puzzle)))
        }
        XCTAssertFalse(lines.contains { $0.contains("benzersiz") }, "no flat claim that no two are alike")
        XCTAssertEqual(SkyWorldTexts.snowFact(at: -1), SkyWorldTexts.snowInfoCards.last)
    }
}
