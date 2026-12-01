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

    func testEveryErrorAndAgreementHasATurkishText() {
        let errors: [LongRangeError] = [.noCompleteRun([]), .rateLimited, .network, .invalidData("x"),
                                        .outOfForecastRange, .outOfCoverage]
        XCTAssertEqual(Set(errors.map(\.turkishMessage)).count, errors.count)
        let agreements: [ForecastAgreement] = [.high, .partial, .low, .insufficient]
        XCTAssertEqual(Set(agreements.map(\.turkishName)).count, agreements.count)
        XCTAssertEqual(LongRangeAnalysis.memberName(0), "P00 (kontrol)")
        XCTAssertEqual(LongRangeAnalysis.memberName(7), "P07")
    }
}
