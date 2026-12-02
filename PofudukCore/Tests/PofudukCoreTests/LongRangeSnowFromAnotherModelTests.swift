import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// The main source of a report: GEFS without snow (as the backup source gives it) or with it (as the published files do).
private final class MainProvider: EnsembleForecastProvider, @unchecked Sendable {
    var descriptor: ForecastModelDescriptor { .gfsEnsemble }
    private let run: Date
    private let rain: Double
    private let withSnow: Bool

    init(run: Date, rain: Double = 0, withSnow: Bool = false) {
        self.run = run
        self.rain = rain
        self.withSnow = withSnow
    }

    func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }

    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        RunSelection(run: ForecastRun(referenceTime: run))
    }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        var forecast = F.forecast(run: run, days: 6, members: 31) { [rain] variable, _, _ in variable == .precipitation ? rain : 10 }
        if !withSnow {
            forecast.series[.snowFraction] = []
            forecast.series[.snowDepth] = []
            forecast.provenance = .openMeteo
        }
        return forecast
    }
}

/// The snow source: `precipitation` mm in every six-hour window, `share` of it snow, 5 cm on the ground.
private final class SnowProvider: EnsembleForecastProvider, @unchecked Sendable {
    var descriptor: ForecastModelDescriptor { .ecmwfEnsemble }
    private let run: Date
    private let days: Int
    private let precipitation: Double
    private let share: Double
    var failure: LongRangeError?
    private(set) var runChecks = 0
    private(set) var downloads = 0

    init(run: Date, days: Int = 6, precipitation: Double = 2, share: Double = 1, failure: LongRangeError? = nil) {
        self.run = run
        self.days = days
        self.precipitation = precipitation
        self.share = share
        self.failure = failure
    }

    func gridPoint(for coordinate: Coordinate) -> Coordinate { OpenMeteoSnow.gridPoint(for: coordinate) }

    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        runChecks += 1
        if let failure { throw failure }
        return RunSelection(run: ForecastRun(referenceTime: run))
    }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        downloads += 1
        if let failure { throw failure }
        var forecast = F.forecast(run: run, days: days, members: 51) { [precipitation, share] variable, _, _ in
            switch variable {
            case .precipitation: return precipitation
            case .snowFraction: return share
            case .snowDepth: return 0.05
            default: return nil
            }
        }
        forecast.model = .ecmwfEnsemble
        forecast.gridSpacingDegrees = OpenMeteoSnow.gridSpacing
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// The report takes the snow of another model over for the days where the model has it, and says so.
final class SnowFromAnotherModelTests: XCTestCase {
    private let newer = F.utc(2026, 12, 1, 6)
    private let later = F.utc(2026, 12, 1, 9)

    private func service(main: MainProvider, snow: SnowProvider?) -> LongRangeForecastService {
        let date = later
        return LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: main), elevations: nil,
            snowSource: snow.map { CachedEnsembleForecastRepository(provider: $0) }, now: { date })
    }

    private func text(_ analysis: LongRangeAnalysis, _ kind: LongRangeSummary.Section.Kind) -> String {
        analysis.summary.section(kind)?.text ?? ""
    }

    func testTheSnowOfTheOtherModelFillsTheDaysAndTheReportSaysWhereItCameFrom() async throws {
        let analysis = try await service(main: MainProvider(run: newer), snow: SnowProvider(run: newer))
            .analysis(for: MockWeatherData.istanbul)

        let source = try XCTUnwrap(analysis.report.snowSource)
        XCTAssertEqual(source.model, .ecmwfEnsemble)
        XCTAssertEqual(source.members, 51)
        XCTAssertEqual(source.run.referenceTime, newer)
        XCTAssertEqual(source.attribution, OpenMeteoSnow.attribution)
        XCTAssertEqual(analysis.report.availableMembers, 31, "the rest of the report is the main model's")
        let day = try XCTUnwrap(analysis.days.first { !$0.isPartial })
        XCTAssertEqual(day.snowChance, 100)
        XCTAssertEqual(try XCTUnwrap(day.snowDepthCm), 5, accuracy: 1e-9)

        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("Bu değerlendirme iki modele dayanıyor"), reliability)
        XCTAssertTrue(reliability.contains("NOAA'nın 31 senaryoluk, kar ise ECMWF'nin 51 senaryoluk"), reliability)
        XCTAssertTrue(reliability.contains("Kar değerleri yaklaşık 28 kilometrelik, rüzgâr değerleri yaklaşık 56 kilometrelik bir ızgaraya dayanıyor"),
                      reliability)
        XCTAssertFalse(reliability.contains("Bu raporda henüz kar bilgisi yok"), reliability)
        let sources = text(analysis, .sources)
        XCTAssertTrue(sources.contains(OpenMeteoSnow.attribution), sources)
        XCTAssertTrue(sources.contains("Kar için model çalıştırması: \(TurkishFormatting.longDate(newer, timeZone: F.istanbulZone)), yerel saatle 09.00."),
                      sources)
    }

    func testSnowOnlyReachesAsFarAsTheOtherModelsDaysMatch() async throws {
        let analysis = try await service(main: MainProvider(run: newer), snow: SnowProvider(run: newer, days: 3))
            .analysis(for: MockWeatherData.istanbul)

        let withSnow = analysis.days.filter { $0.snowChance != nil }.map(\.dayNumber)
        let last = try XCTUnwrap(withSnow.max())
        XCTAssertGreaterThanOrEqual(last, 2)
        XCTAssertLessThan(last, try XCTUnwrap(analysis.days.last?.dayNumber))
        XCTAssertEqual(withSnow, Array(1...last), "no gaps: a day the model covers only in part has none")
        XCTAssertTrue(text(analysis, .reliability).contains("Kar bilgisi yalnızca \(last). güne kadar var."),
                      text(analysis, .reliability))
    }

    func testWithoutASourceOrWithAFailingOrOldOneTheReportSaysItHasNoSnow() async throws {
        let none = try await service(main: MainProvider(run: newer), snow: nil).analysis(for: MockWeatherData.istanbul)
        let failing = try await service(main: MainProvider(run: newer), snow: SnowProvider(run: newer, failure: .network))
            .analysis(for: MockWeatherData.istanbul)
        // 39 hours old: older than a day and a half, so it isn't put next to a report that is three hours old.
        let old = try await service(main: MainProvider(run: newer), snow: SnowProvider(run: F.utc(2026, 11, 29, 18)))
            .analysis(for: MockWeatherData.istanbul)

        for (name, analysis) in [("no source", none), ("failing", failing), ("old", old)] {
            XCTAssertNil(analysis.report.snowSource, name)
            XCTAssertTrue(analysis.days.allSatisfy { $0.snowChance == nil }, name)
            XCTAssertTrue(text(analysis, .reliability).contains("Bu raporda henüz kar bilgisi yok."), name)
            XCTAssertFalse(text(analysis, .reliability).contains("iki modele"), name)
            XCTAssertFalse(text(analysis, .sources).contains("ECMWF"), name)
        }
    }

    func testAReportWithSnowOfItsOwnIsLeftAlone() async throws {
        let snow = SnowProvider(run: newer)
        let analysis = try await service(main: MainProvider(run: newer, withSnow: true), snow: snow)
            .analysis(for: MockWeatherData.istanbul)

        XCTAssertNil(analysis.report.snowSource)
        XCTAssertEqual(snow.runChecks, 0, "not even asked")
        XCTAssertFalse(text(analysis, .sources).contains("ECMWF"))
    }

    /// Snow is a share of the precipitation of the model it comes from. Against the main model's 20 mm a day, the
    /// other model's 4 mm of snow would look like a little snow in much rain; it is all of that model's precipitation.
    func testSnowIsComparedWithThePrecipitationOfItsOwnModel() async throws {
        let analysis = try await service(main: MainProvider(run: newer, rain: 5), snow: SnowProvider(run: newer, precipitation: 1))
            .analysis(for: MockWeatherData.istanbul)

        let meaning = MeteorologicalInterpretationEngine().interpret(analysis.report)
        let day = try XCTUnwrap(meaning.periods.flatMap(\.days).first { !$0.isPartial })
        XCTAssertEqual(day.rain, .likely)
        XCTAssertEqual(day.snow, .likely)
        XCTAssertTrue(day.snowMostly)
        XCTAssertTrue(text(analysis, .firstDays).contains("kar yağışı bekleniyor"), text(analysis, .firstDays))
    }

    func testTheSnowSourceKeepsACopyAndDeleteMyDataRemovesIt() async throws {
        let snow = SnowProvider(run: newer)
        let service = service(main: MainProvider(run: newer), snow: snow)
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(snow.downloads, 1, "the second opening uses the copy")

        await service.removeAll()
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(snow.downloads, 2)
    }
}
