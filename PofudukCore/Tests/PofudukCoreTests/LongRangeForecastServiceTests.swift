import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

private final class FixtureProvider: EnsembleForecastProvider, @unchecked Sendable {
    var descriptor: ForecastModelDescriptor { .gfsEnsemble }
    var modelElevation: Double?
    private(set) var downloads = 0

    func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        RunSelection(run: ForecastRun(referenceTime: F.utc(2026, 11, 30)))
    }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        downloads += 1
        var forecast = F.forecast(days: 4, members: 31) { variable, _, _ in variable == .precipitation ? 0 : 10 }
        forecast.modelElevation = modelElevation
        return forecast
    }
}

private struct FixedElevation: ElevationProvider {
    var metres: Double?

    func elevation(at coordinate: Coordinate) async throws -> PlaceElevation {
        guard let metres else { throw LongRangeError.network }
        return PlaceElevation(metres: metres, attribution: "test")
    }
}

final class LongRangeForecastServiceTests: XCTestCase {
    private let now = F.utc(2026, 11, 30, 2)

    private func service(_ provider: FixtureProvider, metres: Double?, directory: URL? = nil) -> LongRangeForecastService {
        let now = self.now
        return LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: provider, directory: directory),
            elevations: CachedElevationProvider(base: FixedElevation(metres: metres), directory: directory),
            now: { now })
    }

    func testDemoIsCompleteAndNeverCreditsARealSource() async throws {
        let now = self.now
        let analysis = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)

        XCTAssertTrue(analysis.isDemo)
        XCTAssertEqual(analysis.placeName, MockWeatherData.istanbul.displayName)
        XCTAssertEqual(analysis.days.map(\.dayNumber).last, 16)
        XCTAssertEqual(analysis.memberNumbers, Array(0..<31))
        XCTAssertEqual(analysis.summary.section(.sources)?.sentences, [LongRangeForecastService.demoNotice])
        XCTAssertFalse(analysis.summary.sections.flatMap(\.sentences).contains { $0.contains("NOAA") })
        for kind in [LongRangeSummary.Section.Kind.overview, .firstDays, .midRange, .longRange, .advice, .reliability] {
            XCTAssertNotNil(analysis.summary.section(kind), kind.rawValue)
        }
        XCTAssertFalse(analysis.report.isStale)
    }

    func testPartialDaysHaveNoTemperatures() async throws {
        let now = self.now
        let analysis = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)
        let partial = analysis.days.filter(\.isPartial)

        XCTAssertFalse(partial.isEmpty)
        for day in partial {
            XCTAssertNil(day.high)
            XCTAssertNil(day.highRange)
            XCTAssertTrue(day.memberHighs.isEmpty)
        }
        let full = try XCTUnwrap(analysis.days.first { !$0.isPartial })
        let range = try XCTUnwrap(full.highRange)
        XCTAssertTrue(range.contains(try XCTUnwrap(full.high)))
    }

    func testChartDaysCarryWindInKilometresPerHourAndPressure() throws {
        // 10 m/s of wind from the west on every step, and a member i that is i hPa above 1000.
        let forecast = F.forecast(days: 4, members: 31) { variable, _, member in
            switch variable {
            case .windU10m: return 10
            case .windV10m: return 0
            case .seaLevelPressure: return 1000 + Double(member)
            case .precipitation: return 0
            default: return 10
            }
        }
        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)
        let day = try XCTUnwrap(report.days.map(LongRangeChartDay.init).first { !$0.isPartial })

        XCTAssertEqual(try XCTUnwrap(day.wind), 36, accuracy: 1e-9, "10 m/s")
        XCTAssertEqual(try XCTUnwrap(day.windRange).lowerBound, 36, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(day.pressure), 1015, accuracy: 1e-9)
        let range = try XCTUnwrap(day.pressureRange)
        XCTAssertEqual(range.lowerBound, 1003, accuracy: 1e-9, "P10 of 1000...1030")
        XCTAssertEqual(range.upperBound, 1027, accuracy: 1e-9, "P90")
    }

    func testChartDaysCarryTheDailyMeanHumidityAndPartialDaysHaveNone() throws {
        // A member i has 50 + i per cent relative humidity all the time. The run starts at 09.00 local time, so
        // the first day has only three windows.
        let run = F.utc(2026, 12, 1, 6)
        let forecast = F.forecast(run: run, days: 4, members: 31) { variable, _, member in
            switch variable {
            case .relativeHumidity2m: return 50 + Double(member)
            case .precipitation: return 0
            default: return 10
            }
        }
        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: F.utc(2026, 12, 1, 9))
        let days = report.days.map(LongRangeChartDay.init)

        let partial = try XCTUnwrap(days.first { $0.isPartial })
        XCTAssertNil(partial.humidity, "the damp rest of the night is not the day's mean")
        XCTAssertNil(partial.humidityRange)
        let day = try XCTUnwrap(days.first { !$0.isPartial })
        XCTAssertEqual(try XCTUnwrap(day.humidity), 65, accuracy: 1e-9)
        let range = try XCTUnwrap(day.humidityRange)
        XCTAssertEqual(range.lowerBound, 53, accuracy: 1e-9, "P10 of 50...80")
        XCTAssertEqual(range.upperBound, 77, accuracy: 1e-9, "P90")
    }

    func testPartialDaysHaveNoWindButKeepPressure() async throws {
        let now = self.now
        let analysis = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)
        let partial = try XCTUnwrap(analysis.days.first { $0.isPartial })
        XCTAssertNil(partial.wind)
        XCTAssertNil(partial.windRange)
        XCTAssertNotNil(partial.pressure)
        XCTAssertNil(partial.humidity)

        let full = analysis.days.filter { !$0.isPartial }
        XCTAssertTrue(full.allSatisfy { $0.wind != nil && $0.pressure != nil && $0.humidity != nil })
        for day in full {
            if let wind = day.wind, let range = day.windRange { XCTAssertTrue(range.contains(wind), "day \(day.dayNumber)") }
            if let value = day.pressure, let range = day.pressureRange { XCTAssertTrue(range.contains(value), "day \(day.dayNumber)") }
            if let value = day.humidity, let range = day.humidityRange { XCTAssertTrue(range.contains(value), "day \(day.dayNumber)") }
        }
        let first = try XCTUnwrap(full.first?.pressure), last = try XCTUnwrap(full.last?.pressure)
        XCTAssertLessThan(last, first, "the sample pressure falls over the sixteen days")
    }

    func testTheSnowySampleHasSnowChancesAndDepthAndThePlainSampleHasNone() async throws {
        let now = self.now
        let snowy = try await LongRangeForecastService.demo(now: { now }, snowy: true).analysis(for: MockWeatherData.istanbul)
        let plain = try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)

        XCTAssertTrue(snowy.isDemo)
        XCTAssertTrue(snowy.days.contains { ($0.snowChance ?? 0) >= 30 }, "a snowy spell in the first week")
        XCTAssertTrue(snowy.days.contains { ($0.snowDepthCm ?? 0) >= 5 }, "snow lies on the ground later")
        for day in snowy.days {
            if let depth = day.snowDepthCm, let range = day.snowDepthRange { XCTAssertTrue(range.contains(depth), "day \(day.dayNumber)") }
        }
        XCTAssertTrue(snowy.summary.sections.flatMap(\.sentences).contains { $0.contains("kar") })
        XCTAssertEqual(snowy.summary.section(.sources)?.sentences, [LongRangeForecastService.demoNotice])

        XCTAssertTrue(plain.days.allSatisfy { ($0.snowChance ?? 0) == 0 && ($0.snowDepthCm ?? 0) == 0 },
                      "the plain sample has no snow, so no snow chart is drawn")
    }

    func testHeightCorrectionIsAppliedWhenAvailable() async throws {
        let provider = FixtureProvider()
        provider.modelElevation = 1000
        let analysis = try await service(provider, metres: 0).analysis(for: MockWeatherData.istanbul)

        XCTAssertEqual(try XCTUnwrap(analysis.report.elevationCorrection).temperatureOffset, 6.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(analysis.days.first { !$0.isPartial }?.high), 16.5, accuracy: 0.001)
        XCTAssertFalse(analysis.isDemo)
    }

    func testReportStillComesWithoutAHeight() async throws {
        let provider = FixtureProvider()
        provider.modelElevation = 1000
        let analysis = try await service(provider, metres: nil).analysis(for: MockWeatherData.istanbul)

        XCTAssertNil(analysis.report.elevationCorrection)
        XCTAssertNotNil(analysis.summary.section(.overview))
    }

    func testRemoveAllDeletesStoredDataAndDownloadsAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = FixtureProvider()
        let service = service(provider, metres: 10, directory: directory)

        _ = try await service.analysis(for: MockWeatherData.istanbul)
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(provider.downloads, 1)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)

        await service.removeAll()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(provider.downloads, 2)
    }

    /// No connection at all: whatever is stored on the device is the only data there is.
    private struct OfflineProvider: EnsembleForecastProvider {
        var descriptor: ForecastModelDescriptor { .gfsEnsemble }
        func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }
        func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection { throw LongRangeError.network }
        func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                      now: Date) async throws -> EnsembleForecast { throw LongRangeError.network }
    }

    private func service(_ provider: some EnsembleForecastProvider, directory: URL? = nil, hoursAfterRun: Double) -> LongRangeForecastService {
        let later = F.utc(2026, 11, 30).addingTimeInterval(hoursAfterRun * 3600)
        return LongRangeForecastService(repository: CachedEnsembleForecastRepository(provider: provider, directory: directory),
                                        elevations: nil, now: { later })
    }

    /// A warning from 18 hours, no report from three days: by then its first days are over.
    func testDataOlderThanThreeDaysIsNotShown() async throws {
        let limit = LongRangeForecastService.maximumRunAge / 3600
        XCTAssertEqual(limit, 72)

        let almost = try await service(FixtureProvider(), hoursAfterRun: limit - 1).analysis(for: MockWeatherData.istanbul)
        XCTAssertTrue(almost.report.isStale, "told to be old long before the limit")
        do {
            _ = try await service(FixtureProvider(), hoursAfterRun: limit + 1).analysis(for: MockWeatherData.istanbul)
            XCTFail("data past the limit must not be shown")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .tooOld)
        }
    }

    /// Offline, the stored copy is shown while it is fresh enough and refused after the limit.
    func testAStoredCopyIsRefusedAfterTheLimitToo() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await service(FixtureProvider(), directory: directory, hoursAfterRun: 2).analysis(for: MockWeatherData.istanbul)

        let offline = try await service(OfflineProvider(), directory: directory, hoursAfterRun: 40).analysis(for: MockWeatherData.istanbul)
        XCTAssertTrue(offline.report.isCachedFallback)
        do {
            _ = try await service(OfflineProvider(), directory: directory, hoursAfterRun: 73).analysis(for: MockWeatherData.istanbul)
            XCTFail("a stored copy past the limit must not be shown")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .tooOld)
        }
    }

    // MARK: - The backup source

    /// A source of one run at a time that can be made to fail; counts what was asked of it.
    private final class RunProvider: EnsembleForecastProvider, @unchecked Sendable {
        var descriptor: ForecastModelDescriptor { .gfsEnsemble }
        let run: Date
        let provenance: ForecastProvenance?
        var failure: LongRangeError?
        private(set) var runChecks = 0
        private(set) var downloads = 0

        init(run: Date, provenance: ForecastProvenance? = nil, failure: LongRangeError? = nil) {
            self.run = run
            self.provenance = provenance
            self.failure = failure
        }

        func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

        func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
            runChecks += 1
            if let failure { throw failure }
            return RunSelection(run: ForecastRun(referenceTime: run))
        }

        func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                      now: Date) async throws -> EnsembleForecast {
            downloads += 1
            if let failure { throw failure }
            var forecast = F.forecast(run: run, days: 4, members: 31) { variable, _, _ in variable == .precipitation ? 0 : 10 }
            forecast.provenance = provenance
            return forecast
        }
    }

    private final class CountedElevation: ElevationProvider, @unchecked Sendable {
        private(set) var requests = 0
        func elevation(at coordinate: Coordinate) async throws -> PlaceElevation {
            requests += 1
            return PlaceElevation(metres: 100, attribution: "test")
        }
    }

    private let published = F.utc(2026, 12, 1)       // 00.00
    private let newer = F.utc(2026, 12, 1, 6)        // 06.00, a run later on the same day
    private let later = F.utc(2026, 12, 1, 9)
    private let abroad = Place(name: "Londra", coordinate: Coordinate(latitude: 51.51, longitude: -0.13),
                               timeZoneIdentifier: "Europe/London", source: .manual)

    private func service(primary: RunProvider, backup: RunProvider?, elevation: CountedElevation? = nil,
                         at date: Date) -> LongRangeForecastService {
        LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: primary),
            elevations: elevation.map { CachedElevationProvider(base: $0, directory: nil) },
            backup: backup.map { CachedEnsembleForecastRepository(provider: $0) },
            now: { date })
    }

    func testTheBackupTakesOverWhenThePublishedDataCannotBeHadAtAll() async throws {
        let primary = RunProvider(run: published, failure: .network)
        let backup = RunProvider(run: newer, provenance: .openMeteo)
        let elevation = CountedElevation()
        let analysis = try await service(primary: primary, backup: backup, elevation: elevation, at: later)
            .analysis(for: MockWeatherData.istanbul)

        XCTAssertEqual(analysis.report.provenance, .openMeteo)
        XCTAssertEqual(analysis.report.run.referenceTime, newer)
        XCTAssertEqual(elevation.requests, 0, "its temperatures are already moved to the place's height")
        XCTAssertTrue(analysis.summary.sections.flatMap(\.sentences).contains { $0.contains("Open-Meteo") })
    }

    func testTheBackupIsLeftAloneWhilePublishedDataIsFresh() async throws {
        let primary = RunProvider(run: newer)
        let backup = RunProvider(run: newer, provenance: .openMeteo)
        let elevation = CountedElevation()
        let analysis = try await service(primary: primary, backup: backup, elevation: elevation, at: later)
            .analysis(for: MockWeatherData.istanbul)

        XCTAssertNil(analysis.report.provenance)
        XCTAssertEqual(backup.runChecks, 0)
        XCTAssertEqual(elevation.requests, 1)
        XCTAssertFalse(analysis.summary.sections.flatMap(\.sentences).contains { $0.contains("Open-Meteo") })
    }

    func testOldPublishedDataGivesWayToANewerBackupRunOnly() async throws {
        // The published run is 33 hours old at this time: older than the 18 hours after which a report warns.
        let at = F.utc(2026, 12, 1, 9)
        let old = F.utc(2026, 11, 30)
        let replaced = try await service(primary: RunProvider(run: old), backup: RunProvider(run: newer, provenance: .openMeteo),
                                         at: at).analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(replaced.report.provenance, .openMeteo)

        // A backup that is no newer changes nothing, and neither does one that can't be reached.
        let same = try await service(primary: RunProvider(run: old), backup: RunProvider(run: old, provenance: .openMeteo),
                                     at: at).analysis(for: MockWeatherData.istanbul)
        XCTAssertNil(same.report.provenance)
        let unreachable = try await service(primary: RunProvider(run: old),
                                            backup: RunProvider(run: newer, provenance: .openMeteo, failure: .network),
                                            at: at).analysis(for: MockWeatherData.istanbul)
        XCTAssertNil(unreachable.report.provenance)
    }

    func testAStoredCopyOfThePublishedDataGivesWayToANewerBackupRun() async throws {
        let primary = RunProvider(run: published)
        let backup = RunProvider(run: newer, provenance: .openMeteo)
        let service = service(primary: primary, backup: backup, at: later)
        let first = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertNil(first.report.provenance, "the published data is nine hours old: fresh enough")

        primary.failure = .network
        let second = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(second.report.provenance, .openMeteo, "only a stored copy is left, and the backup has a newer run")
        XCTAssertFalse(second.report.isCachedFallback)
    }

    func testWhenNothingWorksTheErrorIsThePublishedSources() async {
        do {
            _ = try await service(primary: RunProvider(run: published, failure: .rateLimited),
                                  backup: RunProvider(run: newer, provenance: .openMeteo, failure: .network),
                                  at: later).analysis(for: MockWeatherData.istanbul)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .rateLimited)
        }
        do {
            _ = try await service(primary: RunProvider(run: published, failure: .network), backup: nil, at: later)
                .analysis(for: MockWeatherData.istanbul)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .network)
        }
    }

    /// Until 2026-12-28 the backup was not asked for such a place, so the card on the home screen led to a refusal for
    /// every place abroad, while Android had the report.
    func testThePlaceOutsideTheCoverageComesFromTheBackupBecauseThatOneIsGlobal() async throws {
        let backup = RunProvider(run: newer, provenance: .openMeteo)
        let elevation = CountedElevation()
        let analysis = try await service(primary: RunProvider(run: published, failure: .outOfCoverage), backup: backup,
                                         elevation: elevation, at: later).analysis(for: abroad)

        XCTAssertEqual(analysis.placeName, abroad.displayName)
        XCTAssertEqual(analysis.report.provenance, .openMeteo)
        XCTAssertEqual(analysis.report.attribution, OpenMeteoEnsemble.attribution)
        XCTAssertEqual(analysis.report.timeZone, abroad.timeZone)
        XCTAssertEqual(elevation.requests, 0)
        XCTAssertFalse(analysis.outlookDays.isEmpty, "questions about snow and sun use these days")
    }

    func testTheSourcesNameWhoWarnsAtThePlace() async throws {
        func lastSource(_ place: Place) async throws -> String? {
            let analysis = try await service(primary: RunProvider(run: published), backup: nil, at: later).analysis(for: place)
            XCTAssertFalse(LongRangeNarration(analysis).parts.flatMap(\.sentences).contains { $0.contains("MGM") })
            return analysis.summary.section(.sources)?.sentences.last
        }
        let home = try await lastSource(MockWeatherData.istanbul)
        XCTAssertEqual(home, "Bu bir model tahminidir, resmî uyarı değildir. Resmî uyarılar için MGM'yi takip et.")
        let away = try await lastSource(abroad)
        XCTAssertEqual(away, "Bu bir model tahminidir, resmî uyarı değildir. Resmî uyarılar için bu ülkenin meteoroloji kurumunu takip et.")
    }

    /// The refusal is for the case that no source covers the place; a backup that fails says why itself.
    func testThePlaceOutsideTheCoverageIsRefusedOnlyWithoutABackup() async {
        func reason(_ backup: RunProvider?) async -> LongRangeError? {
            do {
                _ = try await service(primary: RunProvider(run: published, failure: .outOfCoverage), backup: backup, at: later)
                    .analysis(for: abroad)
                return nil
            } catch { return error as? LongRangeError }
        }
        let alone = await reason(nil)
        XCTAssertEqual(alone, .outOfCoverage)
        let limited = await reason(RunProvider(run: newer, provenance: .openMeteo, failure: .rateLimited))
        XCTAssertEqual(limited, .rateLimited, "trying again later helps, so it must not be told that there is no data")
        let old = await reason(RunProvider(run: published.addingTimeInterval(-73 * 3600), provenance: .openMeteo))
        XCTAssertEqual(old, .tooOld)
    }

    func testEveryErrorAndAgreementHasATurkishText() {
        let errors: [LongRangeError] = [.noCompleteRun([]), .rateLimited, .network, .invalidData("x"),
                                        .outOfForecastRange, .outOfCoverage, .tooOld]
        XCTAssertEqual(Set(errors.map(\.turkishMessage)).count, errors.count)
        let agreements: [ForecastAgreement] = [.high, .partial, .low, .insufficient]
        XCTAssertEqual(Set(agreements.map(\.turkishName)).count, agreements.count)
        XCTAssertEqual(LongRangeAnalysis.memberName(0), "P00 (kontrol)")
        XCTAssertEqual(LongRangeAnalysis.memberName(7), "P07")
    }
}
