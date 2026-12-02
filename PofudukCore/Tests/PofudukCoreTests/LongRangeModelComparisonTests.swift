import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// The comparison of two models' reports: which days, which differences, when they clash on rain.
final class ModelComparisonEngineTests: XCTestCase {
    private let run = F.utc(2026, 12, 1, 6)
    private let now = F.utc(2026, 12, 1, 9)

    /// A model's report: every window has `high` as its highest and `high - 2` as its lowest temperature, and
    /// `rain(member)` mm of precipitation.
    private func report(_ model: ForecastModelID, members: Int, days: Int = 6, high: Double = 10,
                        rain: @escaping (Int) -> Double = { _ in 0 }) -> EnsembleReport {
        var forecast = F.forecast(run: run, days: days, members: members) { variable, _, member in
            switch variable {
            case .temperature2mMax: return high
            case .temperature2mMin: return high - 2
            case .precipitation: return rain(member)
            default: return nil
            }
        }
        forecast.model = model
        return EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)
    }

    private var main: EnsembleReport { report(.gfsEnsemble, members: 31, high: 10) }

    func testWholeCommonDaysAreComparedWithBothModelsMedians() throws {
        let comparison = try XCTUnwrap(ModelComparisonEngine().compare(main: main, second: report(.ecmwfEnsemble, members: 51, high: 13)))

        XCTAssertEqual(comparison.main, .gfsEnsemble)
        XCTAssertEqual(comparison.second, .ecmwfEnsemble)
        XCTAssertGreaterThanOrEqual(comparison.days.count, 3)
        XCTAssertEqual(comparison.days.map(\.dayNumber), comparison.days.map(\.dayNumber).sorted())
        for day in comparison.days {
            XCTAssertEqual(day.mainHigh, 10)
            XCTAssertEqual(day.secondHigh, 13)
            XCTAssertEqual(day.mainLow, 8)
            XCTAssertEqual(day.secondLow, 11)
            XCTAssertEqual(try XCTUnwrap(day.highDifference), 3, accuracy: 1e-9, "second minus main")
            XCTAssertEqual(try XCTUnwrap(day.lowDifference), 3, accuracy: 1e-9)
        }
        // Today is only partly ahead of the report, so it isn't compared.
        XCTAssertFalse(comparison.days.contains { $0.dayNumber == 1 })
    }

    func testAModelThatIsColderGivesANegativeDifference() throws {
        let comparison = try XCTUnwrap(ModelComparisonEngine().compare(main: main, second: report(.ecmwfEnsemble, members: 51, high: 7)))
        XCTAssertEqual(try XCTUnwrap(comparison.days.first?.highDifference), -3, accuracy: 1e-9)
    }

    func testOnlyDaysBothModelsHaveWholeAreCompared() throws {
        let long = report(.gfsEnsemble, members: 31, days: 6)
        let short = report(.ecmwfEnsemble, members: 51, days: 4)
        let comparison = try XCTUnwrap(ModelComparisonEngine().compare(main: long, second: short))
        let longest = try XCTUnwrap(comparison.days.map(\.dayNumber).max())
        XCTAssertLessThan(longest, try XCTUnwrap(long.days.last?.dayNumber))
        // Every compared day has the same number of windows in both reports.
        for day in comparison.days {
            let a = try XCTUnwrap(long.days.first { $0.dayNumber == day.dayNumber })
            let b = try XCTUnwrap(short.days.first { $0.date == day.date })
            XCTAssertEqual(a.windowCount, b.windowCount)
            XCTAssertFalse(a.isPartial || b.isPartial)
        }
    }

    func testTooFewDaysOrTheSameModelAreNoComparison() {
        XCTAssertNil(ModelComparisonEngine().compare(main: main, second: report(.ecmwfEnsemble, members: 51, days: 3)),
                     "two whole days in common")
        XCTAssertNil(ModelComparisonEngine().compare(main: main, second: report(.gfsEnsemble, members: 31)))
        var settings = ModelComparisonSettings()
        settings.minimumDays = 1
        XCTAssertNotNil(ModelComparisonEngine(settings: settings).compare(main: main, second: report(.ecmwfEnsemble, members: 51, days: 3)))
    }

    func testAgreementFollowsTheMeanDifferenceOfTheHighs() {
        let engine = ModelComparisonEngine()
        XCTAssertEqual(engine.agreement(meanDifference: 0), .agree)
        XCTAssertEqual(engine.agreement(meanDifference: 2), .agree, "up to two degrees")
        XCTAssertEqual(engine.agreement(meanDifference: 2.1), .differ)
        XCTAssertEqual(engine.agreement(meanDifference: 4), .differ, "up to four degrees")
        XCTAssertEqual(engine.agreement(meanDifference: 4.1), .disagree)
    }

    // MARK: - Rain

    private func rainDay(_ main: Int?, _ second: Int?) -> ModelComparisonDay {
        ModelComparisonDay(dayNumber: 3, date: F.utc(2026, 12, 3), mainHigh: nil, secondHigh: nil, mainLow: nil, secondLow: nil,
                           mainRainChance: main, secondRainChance: second)
    }

    func testRainClashesWhenOneModelSeesItLikelyAndTheOtherUnlikely() {
        let engine = ModelComparisonEngine()
        XCTAssertTrue(engine.rainClash(rainDay(100, 0)))
        XCTAssertTrue(engine.rainClash(rainDay(0, 100)), "either way round")
        XCTAssertTrue(engine.rainClash(rainDay(60, 29)), "likely from 60 %, unlikely below 30 %")
        XCTAssertFalse(engine.rainClash(rainDay(60, 30)), "30 % is a possibility, not none")
        XCTAssertFalse(engine.rainClash(rainDay(59, 0)), "59 % is not likely yet")
        XCTAssertFalse(engine.rainClash(rainDay(100, 100)))
        XCTAssertFalse(engine.rainClash(rainDay(0, 0)))
        XCTAssertFalse(engine.rainClash(rainDay(nil, 0)), "no chance from one model: no clash")
        XCTAssertFalse(engine.rainClash(rainDay(100, nil)))
    }

    func testRainChancesComeFromTheMembersWithAtLeastOneMillimetre() throws {
        // 31 members, the first 10 with 5 mm in every window: 10 of 31 are 32 %. Ten of 51 are 20 %.
        let first = report(.gfsEnsemble, members: 31) { $0 < 10 ? 5 : 0 }
        let second = report(.ecmwfEnsemble, members: 51) { $0 < 10 ? 5 : 0 }
        let day = try XCTUnwrap(ModelComparisonEngine().compare(main: first, second: second)?.days.first)
        XCTAssertEqual(day.mainRainChance, 32)
        XCTAssertEqual(day.secondRainChance, 20)
        XCTAssertFalse(ModelComparisonEngine().rainClash(day), "32 % against 20 %: neither is likely")
    }

    func testADayWithOnlyARainOpinionOfBothModelsStillCounts() throws {
        // No temperatures at all from the second model: the days stay for the rain.
        var forecast = F.forecast(run: run, days: 6, members: 51) { variable, _, _ in variable == .precipitation ? 5 : nil }
        forecast.model = .ecmwfEnsemble
        let second = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)
        let comparison = try XCTUnwrap(ModelComparisonEngine().compare(main: main, second: second))
        XCTAssertTrue(comparison.days.allSatisfy { $0.highDifference == nil && $0.secondRainChance == 100 })
    }
}
