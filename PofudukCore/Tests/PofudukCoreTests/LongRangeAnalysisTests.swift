import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

final class EnsembleAnalysisTests: XCTestCase {
    /// Before the first window ends, so today is a whole day.
    private let now = F.utc(2026, 11, 30, 2)

    private func report(days: Int = 4, members: Int = 31, now: Date? = nil, zone: TimeZone = F.istanbulZone,
                        settings: EnsembleAnalysisSettings = .init(),
                        _ value: (ForecastVariable, Int, Int) -> Double?) -> EnsembleReport {
        EnsembleAnalysisEngine(settings: settings).analyze(
            F.forecast(days: days, members: members, value: value), timeZone: zone, now: now ?? self.now)
    }

    /// 10 °C everywhere, `rain` mm per 6-hour window.
    private func mild(rain: @escaping (Int) -> Double = { _ in 0 }) -> (ForecastVariable, Int, Int) -> Double? {
        { variable, _, member in variable == .precipitation ? rain(member) : 10 }
    }

    func testStatisticsAndPercentiles() throws {
        let statistics = try XCTUnwrap(EnsembleStatistics((0...30).map(Double.init)))
        XCTAssertEqual(statistics.count, 31)
        XCTAssertEqual(statistics.mean, 15)
        XCTAssertEqual(statistics.median, 15)
        XCTAssertEqual(statistics.standardDeviation, 80.0.squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(statistics.p10!, 3, accuracy: 1e-9)
        XCTAssertEqual(statistics.p25!, 7.5, accuracy: 1e-9)
        XCTAssertEqual(statistics.p75!, 22.5, accuracy: 1e-9)
        XCTAssertEqual(statistics.p90!, 27, accuracy: 1e-9)
        XCTAssertNil(EnsembleStatistics((1...15).map(Double.init))?.p90, "too few members for percentiles")
        XCTAssertNil(EnsembleStatistics((1...9).map(Double.init)), "too few members at all")
        XCTAssertNil(EnsembleStatistics([]))
    }

    func testAllMembersWet() {
        let rain = report(mild(rain: { _ in 2 })).days[0].precipitation
        XCTAssertEqual(rain?.wetProbability, 100)
        XCTAssertEqual(rain?.amount.median, 8)
    }

    func testNoMemberWet() {
        let day = report(mild()).days[0]
        XCTAssertEqual(day.precipitation?.wetProbability, 0)
        XCTAssertFalse(day.scenariosDiverge)
    }

    /// 3 of 31 members with heavy rain: the mean is high, the chance is not.
    func testProbabilityIsCountedPerMemberNotFromTheMean() {
        let rain = report(mild(rain: { $0 < 3 ? 10 : 0 })).days[0].precipitation
        XCTAssertEqual(rain?.wetProbability, 10)
        XCTAssertGreaterThan(rain?.amount.mean ?? 0, 3)
        XCTAssertEqual(rain?.amount.median, 0)
    }

    /// The day's total counts, and the threshold is configurable.
    func testThresholdAppliesToTheDailyTotal() {
        XCTAssertEqual(report(mild(rain: { _ in 0.04 })).days[0].precipitation?.wetProbability, 100)
        XCTAssertEqual(report(mild(rain: { _ in 0.025 })).days[0].precipitation?.wetProbability, 100)
        XCTAssertEqual(report(mild(rain: { _ in 0.02 })).days[0].precipitation?.wetProbability, 0)
        XCTAssertEqual(report(mild(rain: { _ in 0.04 })).days[0].windows[0].precipitation?.wetProbability, 0)
        var strict = EnsembleAnalysisSettings()
        strict.wetThresholdMm = 1
        XCTAssertEqual(report(settings: strict, mild(rain: { _ in 0.2 })).days[0].precipitation?.wetProbability, 0)
    }

    func testDivergentScenariosAreFlagged() {
        let day = report { variable, _, member in
            variable == .precipitation ? 0 : Double(member % 2 == 0 ? 4 : 14)
        }.days[0]
        XCTAssertGreaterThan(day.maximumTemperature!.standardDeviation, 4)
        XCTAssertTrue(day.scenariosDiverge)
        XCTAssertTrue(report(mild(rain: { $0 < 15 ? 1 : 0 })).days[0].scenariosDiverge)
    }

    func testSteadyCooling() {
        let days = report { variable, index, _ in variable == .precipitation ? 0 : 20 - Double(index / 4) * 3 }.days
        XCTAssertEqual(days.compactMap { $0.maximumTemperature?.median }, [20, 17, 14, 11])
    }

    func testDailyExtremesUseTheWindowExtremes() {
        let day = report { variable, index, _ in
            switch variable {
            case .temperature2mMax: return [5, 12, 9, 7][index % 4]
            case .temperature2mMin: return [1, 6, 4, 3][index % 4]
            case .temperature850hPa: return -5
            case .precipitation: return 0
            case .temperature2m: return 8
            default: return nil
            }
        }.days[0]
        XCTAssertEqual(day.maximumTemperature?.median, 12)
        XCTAssertEqual(day.minimumTemperature?.median, 1)
        // 850 hPa stays its own figure.
        XCTAssertEqual(day.temperature850?.median, -5)
    }

    /// In Istanbul the windows of a day are 03–09, 09–15, 15–21 and 21–03: half, all, half and nothing of 06 to 18.
    func testCloudCoverIsTheMeanOfTheDaytime() throws {
        func clouds(zone: TimeZone = F.istanbulZone, now: Date? = nil, _ value: @escaping (Int, Int) -> Double?) -> [EnsembleDay] {
            report(now: now, zone: zone) { variable, index, member in
                variable == .cloudCover ? value(index, member) : variable == .precipitation ? 0 : 10
            }.days
        }
        func windows(_ index: Int, _ member: Int) -> Double? { [100, 40, 0, 90][index % 4] }
        XCTAssertEqual(try XCTUnwrap(clouds(windows)[1].cloudCover).median, 45, accuracy: 1e-9, "(3 x 100 + 6 x 40 + 3 x 0) / 12")
        // In New York they are 01–07, 07–13, 13–19 and 19–01: one hour, six and five.
        let newYork = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        XCTAssertEqual(try XCTUnwrap(clouds(zone: newYork, windows)[2].cloudCover).median, (40 * 1 + 0 * 6 + 90 * 5) / 12, accuracy: 1e-9)

        // A member without one of these windows is left out; without the night it stays.
        let gaps = clouds { index, member in (member == 3 && index == 5) || (member == 4 && index == 7) ? nil : Double(member) }
        XCTAssertEqual(gaps[1].cloudCover?.count, 30)
        XCTAssertEqual(gaps[1].cloudCover?.maximum, 30)
        XCTAssertEqual(gaps[0].cloudCover?.count, 31)
        XCTAssertEqual(gaps[1].missingMembers, [], "clouds are no member's gap")

        // The morning is over: what is left is not the sky of the day. The last day ends with the run.
        let late = clouds(now: F.utc(2026, 11, 30, 7), windows)
        XCTAssertNil(late[0].cloudCover)
        XCTAssertNotNil(late[1].cloudCover)
        XCTAssertTrue(clouds { _, _ in nil }.allSatisfy { $0.cloudCover == nil })
    }

    func testMissingPrecipitationAndMembersAreStated() {
        let result = report { variable, index, member in
            if variable == .precipitation && index / 4 == 1 { return nil }
            if member == 4 && index == 0 { return nil }
            return variable == .precipitation ? 0 : 10
        }
        XCTAssertNil(result.days[1].precipitation)
        XCTAssertNotNil(result.days[1].maximumTemperature)
        XCTAssertEqual(result.days[0].precipitation?.validMembers, 30)
        XCTAssertEqual(result.days[0].missingMembers, [4])
        XCTAssertEqual(result.missingMembers, [])
        XCTAssertEqual(result.incompleteMembers.count, 31)
        let text = EnsembleReportFormatter().text(result, placeName: "İstanbul").joined(separator: "\n")
        XCTAssertTrue(text.contains("yağış verisi yetersiz"))
    }

    func testOnlyWhatIsStillToComeCountsAsAGap() {
        // At 14:00 UTC the windows that ended at 06:00 and 12:00 are over, the one until 18:00 is running.
        func result(_ gap: @escaping (Int, Int) -> Bool) -> EnsembleReport {
            report(now: F.utc(2026, 11, 30, 14)) { variable, index, member in
                gap(index, member) ? nil : (variable == .precipitation ? 0 : 10)
            }
        }
        let over = result { index, _ in index < 2 }
        XCTAssertEqual(over.incompleteMembers, [])
        XCTAssertEqual(over.missingMembers, [])
        XCTAssertEqual(ForecastConfidenceEngine().assess(over).caveats, [])
        // A real gap is told next to them: in the running window, at the very end, or in everything still to come.
        XCTAssertEqual(result { index, member in index < 2 || (index == 2 && member == 4) }.incompleteMembers, [4])
        XCTAssertEqual(result { index, member in index < 2 || (index == 15 && member == 7) }.incompleteMembers, [7])
        XCTAssertEqual(result { index, member in index >= 2 && member == 9 }.incompleteMembers, [9])
        XCTAssertEqual(result { index, member in index < 2 || member == 3 }.missingMembers, [3])
        XCTAssertEqual(ForecastConfidenceEngine().assess(result { index, member in index < 2 || (index == 5 && member < 2) }).caveats,
                       [.incompleteMembers(2)])
    }

    func testMissingLongRangeRainIsNotCalledDry() {
        let result = report(days: 16) { variable, index, _ in
            variable == .precipitation ? (index / 4 >= 7 ? nil : 0) : 10
        }
        let text = EnsembleReportFormatter().text(result, placeName: "İstanbul").joined(separator: "\n")
        XCTAssertTrue(text.contains("Yağış sinyali: yağış verisi yetersiz."))
        XCTAssertFalse(text.contains("yağış göstermiyor"))
    }

    func testTooFewMembersGivesNoFigures() {
        let result = report(members: 6, mild(rain: { _ in 3 }))
        XCTAssertNil(result.days[0].precipitation)
        XCTAssertNil(result.days[0].maximumTemperature)
        XCTAssertTrue(EnsembleReportFormatter().text(result, placeName: "İstanbul").contains { $0.hasSuffix("yetersiz veri") })
    }

    func testPeriodsAndForecastRange() throws {
        let result = report(days: 16, mild())
        XCTAssertEqual(result.days(in: .detailed).map(\.dayNumber), [1, 2, 3])
        XCTAssertEqual(result.days(in: .midRange).map(\.dayNumber), [4, 5, 6, 7])
        XCTAssertEqual(result.days(in: .longRange).count, 9)
        XCTAssertEqual(try result.day(containing: F.utc(2026, 12, 2, 12)).dayNumber, 3)
        XCTAssertThrowsError(try result.day(containing: F.utc(2026, 12, 20))) {
            XCTAssertEqual($0 as? LongRangeError, .outOfForecastRange)
        }
        XCTAssertThrowsError(try result.day(containing: F.utc(2026, 11, 29)))
    }

    /// Days are cut in the selected place's time zone, and unfinished days are marked.
    func testTimeZoneDecidesTheDays() {
        let istanbul = report(mild())
        XCTAssertEqual(istanbul.days[0].date, F.utc(2026, 11, 29, 21))
        XCTAssertEqual(istanbul.days[0].windowCount, 4)
        let newYork = report(now: F.utc(2026, 11, 30, 8), zone: TimeZone(identifier: "America/New_York")!, mild())
        // The run's first window starts at 19.00 on 29 November there, which is already past.
        XCTAssertEqual(newYork.days[0].date, F.utc(2026, 11, 30, 5))
        XCTAssertEqual(newYork.days.last?.windowCount, 3)
        XCTAssertEqual(newYork.days.last?.isPartial, true)
    }

    /// Denver's midnight is a window's start in summer and an hour after it in winter, so the day the clocks go forward
    /// there has three windows and the day they go back has five.
    func testADayOfTheClockChangeIsWholeWithTheWindowsItHas() throws {
        let denver = try XCTUnwrap(TimeZone(identifier: "America/Denver"))
        func days(run: Date, now: Date, days: Int = 16) -> [EnsembleDay] {
            EnsembleAnalysisEngine().analyze(F.forecast(run: run, days: days, value: mild()), timeZone: denver, now: now).days
        }
        // 14 March 2027, 07:00 to 06:00 UTC: windows from 12:00, 18:00 and 00:00.
        let spring = days(run: F.utc(2027, 3, 10), now: F.utc(2027, 3, 10, 8))
        XCTAssertEqual(spring.map(\.windowCount), [4, 4, 4, 4, 3] + [Int](repeating: 4, count: 10) + [3])
        XCTAssertEqual(spring.map(\.isPartial), [Bool](repeating: false, count: 15) + [true])
        XCTAssertEqual(spring[4].date, F.utc(2027, 3, 14, 7))
        // Only what is left of that day is still partial.
        let thatDay = days(run: F.utc(2027, 3, 14), now: F.utc(2027, 3, 14, 19), days: 3)[0]
        XCTAssertEqual(thatDay.windowCount, 2)
        XCTAssertTrue(thatDay.isPartial)
        // 1 November 2026, 06:00 to 07:00 UTC: windows from 06:00 to 06:00.
        let autumn = days(run: F.utc(2026, 10, 31), now: F.utc(2026, 10, 31, 7), days: 4)
        XCTAssertEqual(autumn[1].windowCount, 5)
        XCTAssertFalse(autumn[1].isPartial)
        let cut = days(run: F.utc(2026, 10, 31, 6), now: F.utc(2026, 10, 31, 7), days: 2)
        XCTAssertEqual(cut[1].windowCount, 4)
        XCTAssertTrue(cut[1].isPartial, "four of its five windows are not the whole day")
    }

    func testOldRunIsMarkedStale() {
        XCTAssertFalse(report(mild()).isStale)
        let late = report(now: F.utc(2026, 12, 1, 8), mild())
        XCTAssertTrue(late.isStale)
        XCTAssertEqual(late.days.first?.dayNumber, 1)
        XCTAssertEqual(late.days.count, 3, "past days are dropped")
        XCTAssertTrue(EnsembleReportFormatter().text(late, placeName: "İstanbul").contains { $0.contains("Veri eski") })
    }

    func testReportTextIsHonest() {
        var forecast = F.forecast(days: 16, value: mild(rain: { _ in 1 }))
        forecast.selection.newerIncomplete = [
            RunCompleteness(run: ForecastRun(referenceTime: F.utc(2026, 11, 30, 6)), availableFiles: 12, expectedFiles: 1984)
        ]
        let result = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)
        let lines = EnsembleReportFormatter().text(result, placeName: "İstanbul")
        let text = lines.joined(separator: "\n")
        XCTAssertTrue(text.contains("06Z çalıştırması henüz tamamlanmadı (12/1984 dosya)"))
        XCTAssertTrue(text.contains("mahalle hassasiyeti değildir"))
        XCTAssertTrue(text.contains("Uzun Vadeli Hava Eğilimi"))
        XCTAssertTrue(text.contains("resmî meteorolojik uyarı değildir"))
        XCTAssertTrue(text.contains("NOAA/NCEP GEFS"))
        // Days 8–16 are summarised, not listed one by one: 3 + 4 day lines only.
        XCTAssertEqual(lines.filter { $0.contains("yağış olasılığı %100") }.count, 7)
    }

    func testReportRoundTripsAsJSON() throws {
        let result = report(mild(rain: { Double($0) / 10 }))
        let decoded = try JSONDecoder().decode(EnsembleReport.self, from: JSONEncoder().encode(result))
        XCTAssertEqual(decoded.days.count, result.days.count)
        XCTAssertEqual(decoded.days[0].precipitation?.wetProbability, result.days[0].precipitation?.wetProbability)
    }
}

final class ForecastSourceTests: XCTestCase {
    func testOnlyImplementedAndLicensedModelsAreUsable() {
        let registry = DefaultForecastModelRegistry()
        XCTAssertEqual(registry.usableModels().map(\.id), [.gfsEnsemble])
        XCTAssertEqual(registry.models.count, ForecastModelID.allCases.count)
        // Sources that aren't implemented claim no variables.
        for model in registry.models where model.status != .available {
            XCTAssertTrue(model.variables.isEmpty, model.name)
        }
    }

    func testUnverifiedPermissionIsRefused() throws {
        let validator = DefaultDataLicenseValidator()
        let registry = DefaultForecastModelRegistry()
        XCTAssertFalse(validator.mayUse(try XCTUnwrap(registry.descriptor(.wetterzentrale))))
        XCTAssertFalse(validator.mayUse(try XCTUnwrap(registry.descriptor(.gemEnsemble))))
        XCTAssertTrue(validator.mayUse(try XCTUnwrap(registry.descriptor(.ecmwfEnsemble))))
    }
}
