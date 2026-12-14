import XCTest
@testable import PofudukCore

final class SkyWorldFoundationTests: XCTestCase {
    // MARK: Islands

    func testFiveIslandsEachWithItsOwnGameBadgeAndLook() {
        XCTAssertEqual(SkyIsland.allCases.count, 5)
        XCTAssertEqual(Set(SkyIsland.allCases.map(\.name)).count, 5)
        XCTAssertEqual(Set(SkyIsland.allCases.map(\.game)).count, 5)
        XCTAssertEqual(Set(SkyIsland.allCases.map(\.badge)).count, 5)
        XCTAssertEqual(Set(SkyIsland.allCases.map(\.atmosphere)).count, 5)
        for island in SkyIsland.allCases {
            XCTAssertEqual(island.game.island, island)
            XCTAssertFalse(island.themedAccessories.isEmpty)
        }
        XCTAssertEqual(SkyIsland.sun.themedAccessories, [.sunglasses])
        XCTAssertEqual(SkyIsland.snow.themedAccessories, [.scarf, .beanie])
        XCTAssertEqual(SkyIsland.storm.themedAccessories, [.umbrella, .stormShield])
    }

    func testEveryIslandIsOpenFromTheStart() {
        // No lock anywhere: a fresh player owns no stars and can still play every game.
        let progress = SkyWorldProgress()
        XCTAssertEqual(progress.totalStars, 0)
        for game in SkyGame.allCases { XCTAssertFalse(game.title.isEmpty) }
    }

    // MARK: Difficulty

    func testDifficultyModes() {
        XCTAssertEqual(SkyDifficulty.default, .adventure)
        XCTAssertEqual(SkyDifficulty.allCases.map(\.title), ["Rahat Keşif", "Macera", "Usta"])
        XCTAssertFalse(SkyDifficulty.easy.hasTimePressure)
        XCTAssertNil(SkyDifficulty.easy.lives)
        XCTAssertEqual(SkyDifficulty.adventure.lives, 3)
        XCTAssertTrue(SkyDifficulty.easy.explainsMistakes)
        XCTAssertFalse(SkyDifficulty.master.offersHints)
        XCTAssertLessThan(SkyDifficulty.easy.speedFactor, SkyDifficulty.adventure.speedFactor)
        XCTAssertLessThan(SkyDifficulty.adventure.speedFactor, SkyDifficulty.master.speedFactor)
    }

    func testLowQualityDrawsFewerEffectsAndLowPowerModeLowersAutomatic() {
        XCTAssertGreaterThan(SkyGraphicsQuality.high.effectDensity(isLowPowerMode: false),
                             SkyGraphicsQuality.low.effectDensity(isLowPowerMode: false))
        XCTAssertLessThan(SkyGraphicsQuality.automatic.effectDensity(isLowPowerMode: true),
                          SkyGraphicsQuality.automatic.effectDensity(isLowPowerMode: false))
    }

    // MARK: Progress storage

    func testProgressSurvivesSavingAndLoading() {
        let defaults = UserDefaults(suiteName: "skyworld.tests.\(UUID().uuidString)")!
        let store = DefaultsSkyWorldProgressStore(defaults: defaults)
        var progress = SkyWorldProgress()
        progress.totalStars = 12
        progress.difficulty = .master
        progress.isSoundOn = false
        progress.badges = [.sun]
        progress.unlockedAccessories = [.sunglasses]
        progress.equip(.sunglasses)
        progress.lastPlayed = .stormEscape
        store.save(progress)
        XCTAssertEqual(DefaultsSkyWorldProgressStore(defaults: defaults).load(), progress)
        store.erase()
        XCTAssertEqual(store.load(), SkyWorldProgress())
    }

    func testUnreadableOrOlderDataNeverBlocksTheWorld() {
        let defaults = UserDefaults(suiteName: "skyworld.tests.\(UUID().uuidString)")!
        defaults.set(Data("not json".utf8), forKey: DefaultsSkyWorldProgressStore.key)
        XCTAssertEqual(DefaultsSkyWorldProgressStore(defaults: defaults).load(), SkyWorldProgress())
        // An older save with only two fields keeps them, everything else takes its default.
        defaults.set(Data(#"{"totalStars":7,"difficulty":"easy"}"#.utf8), forKey: DefaultsSkyWorldProgressStore.key)
        let loaded = DefaultsSkyWorldProgressStore(defaults: defaults).load()
        XCTAssertEqual(loaded.totalStars, 7)
        XCTAssertEqual(loaded.difficulty, .easy)
        XCTAssertTrue(loaded.isSoundOn)
    }

    func testBestScoreIsPerDifficultyAndOverall() {
        var progress = SkyWorldProgress()
        progress.bestScores[progress.bestKey(.stormEscape, .easy)] = 80
        progress.bestScores[progress.bestKey(.stormEscape, .master)] = 200
        XCTAssertEqual(progress.bestScore(.stormEscape, .easy), 80)
        XCTAssertEqual(progress.bestScore(.stormEscape, .adventure), 0)
        XCTAssertEqual(progress.bestScore(.stormEscape), 200)
    }

    // MARK: Rewards

    private func result(_ game: SkyGame, completed: Bool = true, tier: SkyTier = .bronze, score: Int = 100,
                        difficulty: SkyDifficulty = .adventure, metrics: SkyGameMetrics = SkyGameMetrics()) -> SkyGameResult {
        SkyGameResult(game: game, difficulty: difficulty, score: score, completed: completed, tier: tier, metrics: metrics)
    }

    func testFinishingAGameGivesStarsTheIslandBadgeAndTheFirstFinishBonus() {
        var progress = SkyWorldProgress()
        let first = SkyRewardEngine.apply(result(.stormEscape, tier: .gold, score: 300), to: &progress, day: "2026-12-11")
        XCTAssertEqual(first.starsEarned, 3 + SkyRewardEngine.firstCompletionBonus)
        XCTAssertEqual(first.newBadges, [.stormMaster])
        XCTAssertTrue(first.isNewBest)
        XCTAssertEqual(progress.lastPlayed, .stormEscape)
        let second = SkyRewardEngine.apply(result(.stormEscape, tier: .silver, score: 150), to: &progress, day: "2026-12-11")
        XCTAssertEqual(second.starsEarned, 2, "no bonus the second time")
        XCTAssertTrue(second.newBadges.isEmpty)
        XCTAssertFalse(second.isNewBest)
        XCTAssertEqual(progress.bestScore(.stormEscape, .adventure), 300)
    }

    func testAFailedRoundTakesNothingAway() {
        var progress = SkyWorldProgress()
        SkyRewardEngine.apply(result(.stormEscape, tier: .gold), to: &progress, day: "d")
        let before = progress
        let outcome = SkyRewardEngine.apply(result(.stormEscape, completed: false, tier: .none, score: 10), to: &progress, day: "d")
        XCTAssertEqual(outcome.starsEarned, 0)
        XCTAssertEqual(progress.totalStars, before.totalStars)
        XCTAssertEqual(progress.badges, before.badges)
        XCTAssertEqual(progress.unlockedAccessories, before.unlockedAccessories)
    }

    func testTheSameRoundEarnsTheSameOnEveryDifficulty() {
        var easy = SkyWorldProgress()
        var master = SkyWorldProgress()
        let a = SkyRewardEngine.apply(result(.rainbowRescue, tier: .silver, difficulty: .easy), to: &easy, day: "d")
        let b = SkyRewardEngine.apply(result(.rainbowRescue, tier: .silver, difficulty: .master), to: &master, day: "d")
        XCTAssertEqual(a.starsEarned, b.starsEarned)
    }

    func testAccessoriesAreEarnedNeverBought() {
        var progress = SkyWorldProgress()
        let outcome = SkyRewardEngine.apply(result(.starCatcher, tier: .gold), to: &progress, day: "d")
        XCTAssertEqual(outcome.newAccessories, [.sunglasses])
        XCTAssertTrue(progress.equip(.sunglasses))
        XCTAssertFalse(progress.equip(.wings), "not earned yet")
        for game in SkyGame.allCases { SkyRewardEngine.apply(result(game, tier: .gold), to: &progress, day: "d") }
        XCTAssertTrue(progress.unlockedAccessories.contains(.wings), "all five badges")
        XCTAssertEqual(progress.badges.count, 5)
        for item in SkyAccessory.allCases { XCTAssertFalse(item.howToEarn.isEmpty) }
    }

    func testOnlyOwnedAccessoriesCountAsWorn() {
        var progress = SkyWorldProgress()
        progress.equipped[SkyAccessorySlot.face.rawValue] = SkyAccessory.sunglasses.rawValue
        XCTAssertTrue(progress.equippedAccessories.isEmpty, "a hand-edited save cannot wear what is not earned")
        progress.unlockedAccessories = [.sunglasses]
        XCTAssertEqual(progress.equippedAccessories, [.face: .sunglasses])
    }

    func testIslandOutfitIsWornOverThePlayersChoiceOnlyForItsSlots() {
        let worn = SkyOutfit.resolve(equipped: [.face: .sunglasses, .neck: .scarf, .head: .rainbowHat], island: .storm)
        XCTAssertTrue(worn.contains(.umbrella) && worn.contains(.stormShield))
        XCTAssertTrue(worn.contains(.sunglasses) && worn.contains(.scarf) && worn.contains(.rainbowHat))
        let onSnow = SkyOutfit.resolve(equipped: [.head: .rainbowHat], island: .snow)
        XCTAssertTrue(onSnow.contains(.beanie) && !onSnow.contains(.rainbowHat), "the island's hat wins its slot")
        XCTAssertEqual(SkyOutfit.resolve(equipped: [:], island: nil), [])
    }

    func testLevelsFollowTheStars() {
        XCTAssertEqual(SkyPlayerLevel.level(forStars: 0), 1)
        XCTAssertEqual(SkyPlayerLevel.level(forStars: 9), 1)
        XCTAssertEqual(SkyPlayerLevel.level(forStars: 10), 2)
        XCTAssertEqual(SkyPlayerLevel.level(forStars: 30), 3)
        XCTAssertEqual(SkyPlayerLevel.starsForNextLevel(afterStars: 10), 30)
    }

    // MARK: Daily tasks

    func testDailyTasksAreOptionalHaveNoStreakAndResetEachDay() {
        var progress = SkyWorldProgress()
        let done = SkyRewardEngine.apply(result(.stormEscape, completed: false, tier: .none,
                                                metrics: SkyGameMetrics(secondsSurvived: 31)), to: &progress, day: "2026-12-11")
        XCTAssertEqual(done.completedTasks, [.surviveStorm], "30 s counts even when the round was not won")
        XCTAssertEqual(done.starsEarned, SkyRewardEngine.taskBonus)
        let again = SkyRewardEngine.apply(result(.stormEscape, completed: false, tier: .none,
                                                 metrics: SkyGameMetrics(secondsSurvived: 40)), to: &progress, day: "2026-12-11")
        XCTAssertTrue(again.completedTasks.isEmpty, "once a day")
        let stars = progress.totalStars
        SkyDailyBoard.refresh(&progress, day: "2026-12-12")
        XCTAssertTrue(progress.dailyDone.isEmpty)
        XCTAssertEqual(progress.totalStars, stars, "a new day takes nothing away")
    }

    func testEachDailyTaskHasItsOwnCondition() {
        func met(_ task: SkyDailyTask, _ r: SkyGameResult) -> Bool { task.isMet(by: r) }
        XCTAssertTrue(met(.collectStars, result(.starCatcher, completed: false, tier: .none, metrics: SkyGameMetrics(starsCollected: 5))))
        XCTAssertFalse(met(.collectStars, result(.starCatcher, metrics: SkyGameMetrics(starsCollected: 4))))
        XCTAssertTrue(met(.collectStars, result(.stormEscape, metrics: SkyGameMetrics(starsCollected: 9))),
                      "stars collected in the storm count too")
        XCTAssertTrue(met(.waterCycle, result(.waterCycle)))
        XCTAssertFalse(met(.waterCycle, result(.waterCycle, completed: false, tier: .none)))
        XCTAssertTrue(met(.snowflake, result(.snowflakeWorkshop, completed: false, tier: .none, metrics: SkyGameMetrics(puzzlesSolved: 1))))
        XCTAssertTrue(met(.restoreRainbow, result(.rainbowRescue)))
        XCTAssertEqual(SkyDailyTask.allCases.count, 5)
    }

    func testDayKeyUsesTheCalendarsOwnDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 23, minute: 50))!
        XCTAssertEqual(SkyDailyBoard.dayKey(for: late, calendar: calendar), "2026-12-11")
    }

    // MARK: Text tone

    func testNothingPofudukSaysShamesOrOverclaims() {
        let banned = ["aptal", "salak", "beceriksiz", "yetersiz", "berbat", "rezil", "başarısız", "kaybettin"]
        let overclaims = ["tamamen benzersiz", "hiçbir iki", "asla aynı", "kesinlikle"]
        let spoken = SkyWorldTexts.allSpoken + SkyWorldTexts.stormInfoCards.map(\.title)
        XCTAssertGreaterThan(spoken.count, 40)
        for line in spoken {
            let lower = line.lowercased()
            for word in banned + overclaims { XCTAssertFalse(lower.contains(word), "\"\(line)\" contains \(word)") }
            XCTAssertFalse(line.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    func testInvitationMatchesTheSpecAndIsSplitIntoSentences() {
        XCTAssertEqual(SkyWorldTexts.invitation.joined(separator: " "),
                       "Hey! Sana göstermek istediğim çok güzel bir yer var. Benimle Gökyüzü Dünyası'nı keşfetmek ister misin?")
        XCTAssertEqual(SkyWorldTexts.invitation.flatMap { SentenceSegmenter.split($0) }, SkyWorldTexts.invitation)
        XCTAssertEqual(SkyWorldTexts.acceptButton, "Hadi keşfedelim!")
        XCTAssertEqual(SkyWorldTexts.declineButton, "Şimdi değil")
    }

    func testStormTextsSayTheLightningIsMakeBelieve() {
        XCTAssertTrue(SkyWorldTexts.stormDisclaimer.contains("kurgusal"))
        XCTAssertTrue(SkyWorldTexts.stormDisclaimer.contains("uyarısı değildir"))
        XCTAssertEqual(SkyWorldTexts.stormInfoCards.count, 5)
        XCTAssertEqual(SkyWorldTexts.stormFact(at: -1).id, SkyWorldTexts.stormInfoCards.last?.id)
    }

    func testRoundClockNeverGivesGameTimeOutsidePlaying() {
        var clock = SkyRoundClock()
        XCTAssertEqual(clock.tick(by: 5), 0, "rules card")
        clock.start()
        XCTAssertEqual(clock.countdownLabel, "3")
        XCTAssertEqual(clock.tick(by: 0.85), 0)
        XCTAssertEqual(clock.countdownLabel, "2")
        clock.pause()
        XCTAssertEqual(clock.tick(by: 10), 0, "paused")
        clock.resume()
        XCTAssertEqual(clock.stage, .countdown)
        XCTAssertEqual(clock.tick(by: 2.2), 0.05, accuracy: 1e-9, "only what goes past the countdown is game time")
        XCTAssertEqual(clock.stage, .playing)
        XCTAssertEqual(clock.tick(by: 0.5), 0.5)
        clock.pause()
        XCTAssertEqual(clock.tick(by: 3), 0)
        clock.resume()
        XCTAssertEqual(clock.stage, .playing)
        clock.finish()
        XCTAssertEqual(clock.tick(by: 1), 0)
    }
}
