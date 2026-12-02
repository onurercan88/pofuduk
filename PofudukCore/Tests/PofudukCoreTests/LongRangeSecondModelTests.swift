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
private final class SecondProvider: EnsembleForecastProvider, @unchecked Sendable {
    var descriptor: ForecastModelDescriptor { .ecmwfEnsemble }
    private let run: Date
    private let days: Int
    private let precipitation: Double
    private let share: Double
    private let high: Double
    var failure: LongRangeError?
    private(set) var runChecks = 0
    private(set) var downloads = 0

    /// - Parameter high: the highest and lowest temperature of every window (the main model has 10 °C).
    init(run: Date, days: Int = 6, precipitation: Double = 2, share: Double = 1, high: Double = 10,
         failure: LongRangeError? = nil) {
        self.run = run
        self.days = days
        self.precipitation = precipitation
        self.share = share
        self.high = high
        self.failure = failure
    }

    func gridPoint(for coordinate: Coordinate) -> Coordinate { OpenMeteoECMWF.gridPoint(for: coordinate) }

    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        runChecks += 1
        if let failure { throw failure }
        return RunSelection(run: ForecastRun(referenceTime: run))
    }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        downloads += 1
        if let failure { throw failure }
        var forecast = F.forecast(run: run, days: days, members: 51) { [precipitation, share, high] variable, _, _ in
            switch variable {
            case .precipitation: return precipitation
            case .snowFraction: return share
            case .snowDepth: return 0.05
            case .temperature2mMax, .temperature2mMin: return high
            default: return nil
            }
        }
        forecast.model = .ecmwfEnsemble
        forecast.gridSpacingDegrees = OpenMeteoECMWF.gridSpacing
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// The report takes the snow of another model over for the days where the model has it, and says so.
final class SecondModelTests: XCTestCase {
    private let newer = F.utc(2026, 12, 1, 6)
    private let later = F.utc(2026, 12, 1, 9)

    private func service(main: MainProvider, second: SecondProvider?) -> LongRangeForecastService {
        let date = later
        return LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: main), elevations: nil,
            secondModel: second.map { CachedEnsembleForecastRepository(provider: $0) }, now: { date })
    }

    private func text(_ analysis: LongRangeAnalysis, _ kind: LongRangeSummary.Section.Kind) -> String {
        analysis.summary.section(kind)?.text ?? ""
    }

    func testTheSnowOfTheOtherModelFillsTheDaysAndTheReportSaysWhereItCameFrom() async throws {
        let analysis = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer))
            .analysis(for: MockWeatherData.istanbul)

        let source = try XCTUnwrap(analysis.report.secondModel)
        XCTAssertEqual(source.model, .ecmwfEnsemble)
        XCTAssertEqual(source.members, 51)
        XCTAssertEqual(source.run.referenceTime, newer)
        XCTAssertEqual(source.attribution, OpenMeteoECMWF.attribution)
        XCTAssertTrue(source.providesSnow)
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
        XCTAssertTrue(sources.contains(OpenMeteoECMWF.attribution), sources)
        XCTAssertTrue(sources.contains("İkinci modelin çalıştırması: \(TurkishFormatting.longDate(newer, timeZone: F.istanbulZone)), yerel saatle 09.00."),
                      sources)
    }

    func testTheReportComparesTheTwoModelsAndSaysWhatItFound() async throws {
        // Same weather but 5 degrees warmer in the second model, and no rain where the main model has plenty.
        let analysis = try await service(main: MainProvider(run: newer, rain: 5),
                                         second: SecondProvider(run: newer, precipitation: 0, high: 15))
            .analysis(for: MockWeatherData.istanbul)

        let comparison = try XCTUnwrap(analysis.report.comparison)
        XCTAssertEqual(comparison.main, .gfsEnsemble)
        XCTAssertEqual(comparison.second, .ecmwfEnsemble)
        XCTAssertGreaterThanOrEqual(comparison.days.count, 3)
        for day in comparison.days {
            XCTAssertEqual(try XCTUnwrap(day.highDifference), 5, accuracy: 1e-9)
            XCTAssertEqual(day.mainRainChance, 100)
            XCTAssertEqual(day.secondRainChance, 0)
        }
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("ikisini sıcaklık ve yağışta karşılaştırdım"), reliability)
        XCTAssertTrue(reliability.contains("iki model en yüksek sıcaklıkta belirgin biçimde ayrışıyor (ortalama fark 5,0 derece)"), reliability)
        XCTAssertTrue(reliability.contains("için iki model yağış konusunda ayrışıyor: biri yağış bekliyor, diğeri beklemiyor."), reliability)
        XCTAssertFalse(reliability.contains("karşılaştırmadım"), reliability)
    }

    func testTwoModelsThatAgreeSaySo() async throws {
        let analysis = try await service(main: MainProvider(run: newer, rain: 5),
                                         second: SecondProvider(run: newer, precipitation: 5, high: 11))
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("iki model en yüksek sıcaklıkta uyumlu (ortalama fark 1,0 derece)"), reliability)
        XCTAssertTrue(reliability.contains("Yağışlı ve kuru günlerde iki model genel olarak aynı yönde."), reliability)
        XCTAssertFalse(reliability.contains("ayrışıyor"), reliability)
    }

    func testTheNoteUnderTheScenarioAgreementSaysWhereTheModelsAreCompared() async throws {
        let compared = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer))
            .analysis(for: MockWeatherData.istanbul)
        XCTAssertNotNil(compared.report.comparison)
        XCTAssertTrue(compared.agreementNote.contains("İki modelin karşılaştırması aşağıdaki ayrıntılarda"), compared.agreementNote)
        XCTAssertFalse(compared.agreementNote.contains("henüz karşılaştırılmıyor"), compared.agreementNote)

        let alone = try await service(main: MainProvider(run: newer), second: nil).analysis(for: MockWeatherData.istanbul)
        XCTAssertNil(alone.report.comparison)
        XCTAssertEqual(alone.agreementNote, "Tek bir modelin senaryoları karşılaştırılıyor; farklı modeller henüz karşılaştırılmıyor.")
    }

    func testThePeriodsNameTheDaysThatWereReallyCompared() async throws {
        // The first day is only partly ahead of the model, so "the first three days" would claim a day not compared.
        let analysis = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer, high: 11))
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("2–3. gün: iki model en yüksek sıcaklıkta"), reliability)
        XCTAssertTrue(reliability.contains("4–6. gün: iki model en yüksek sıcaklıkta"), reliability)
        XCTAssertFalse(reliability.contains("İlk üç gün: iki model"), reliability)
    }

    func testAPeriodWithAllItsDaysKeepsItsUsualName() async throws {
        // A run at local midnight: the first day is whole, so the first three days were compared.
        let midnight = F.utc(2026, 11, 30, 21)
        let date = F.utc(2026, 11, 30, 23)
        let analysis = try await LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: MainProvider(run: midnight)), elevations: nil,
            secondModel: CachedEnsembleForecastRepository(provider: SecondProvider(run: midnight, high: 11)), now: { date })
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("İlk üç gün: iki model en yüksek sıcaklıkta"), reliability)
        XCTAssertTrue(reliability.contains("4–6. gün: iki model en yüksek sıcaklıkta"), reliability)
    }

    func testTooFewCommonDaysAreNoComparison() async throws {
        // Three days of the second model leave two whole days in common with the report: not enough to compare.
        let analysis = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer, days: 3))
            .analysis(for: MockWeatherData.istanbul)
        XCTAssertNil(analysis.report.comparison)
        XCTAssertTrue(try XCTUnwrap(analysis.report.secondModel).providesSnow, "its snow is still used")
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("ikisini birbiriyle karşılaştıramadım"), reliability)
        XCTAssertFalse(reliability.contains("iki model en yüksek sıcaklıkta"), reliability)
    }

    func testSnowOnlyReachesAsFarAsTheOtherModelsDaysMatch() async throws {
        let analysis = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer, days: 3))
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
        let none = try await service(main: MainProvider(run: newer), second: nil).analysis(for: MockWeatherData.istanbul)
        let failing = try await service(main: MainProvider(run: newer), second: SecondProvider(run: newer, failure: .network))
            .analysis(for: MockWeatherData.istanbul)
        // 39 hours old: older than a day and a half, so it isn't put next to a report that is three hours old.
        let old = try await service(main: MainProvider(run: newer), second: SecondProvider(run: F.utc(2026, 11, 29, 18)))
            .analysis(for: MockWeatherData.istanbul)

        for (name, analysis) in [("no source", none), ("failing", failing), ("old", old)] {
            XCTAssertNil(analysis.report.secondModel, name)
            XCTAssertTrue(analysis.days.allSatisfy { $0.snowChance == nil }, name)
            XCTAssertTrue(text(analysis, .reliability).contains("Bu raporda henüz kar bilgisi yok."), name)
            XCTAssertFalse(text(analysis, .reliability).contains("iki modele"), name)
            XCTAssertFalse(text(analysis, .sources).contains("ECMWF"), name)
        }
    }

    /// The main model's own snow stays; the second model is then only compared with it.
    func testAReportWithSnowOfItsOwnKeepsItAndOnlyComparesTheSecondModel() async throws {
        let second = SecondProvider(run: newer)
        let analysis = try await service(main: MainProvider(run: newer, withSnow: true), second: second)
            .analysis(for: MockWeatherData.istanbul)

        let source = try XCTUnwrap(analysis.report.secondModel)
        XCTAssertFalse(source.providesSnow)
        XCTAssertNotNil(analysis.report.comparison)
        let day = try XCTUnwrap(analysis.days.first { !$0.isPartial })
        XCTAssertNotEqual(day.snowDepthCm, 5, "the main model's depth, not the second model's 5 cm")
        let reliability = text(analysis, .reliability)
        XCTAssertTrue(reliability.contains("Bu değerlendirme NOAA'nın 31 senaryoluk topluluk tahminine dayanıyor; ECMWF'nin 51 senaryoluk tahminiyle sıcaklık ve yağışta karşılaştırdım."),
                      reliability)
        XCTAssertFalse(reliability.contains("Kar bilgisi yalnızca"), reliability)
        XCTAssertFalse(reliability.contains("Kar değerleri yaklaşık 28"), "the snow is not the second model's")
        XCTAssertTrue(text(analysis, .sources).contains(OpenMeteoECMWF.attribution), "the comparison still credits it")
    }

    /// Snow is a share of the precipitation of the model it comes from. Against the main model's 20 mm a day, the
    /// other model's 4 mm of snow would look like a little snow in much rain; it is all of that model's precipitation.
    func testSnowIsComparedWithThePrecipitationOfItsOwnModel() async throws {
        let analysis = try await service(main: MainProvider(run: newer, rain: 5), second: SecondProvider(run: newer, precipitation: 1))
            .analysis(for: MockWeatherData.istanbul)

        let meaning = MeteorologicalInterpretationEngine().interpret(analysis.report)
        let day = try XCTUnwrap(meaning.periods.flatMap(\.days).first { !$0.isPartial })
        XCTAssertEqual(day.rain, .likely)
        XCTAssertEqual(day.snow, .likely)
        XCTAssertTrue(day.snowMostly)
        XCTAssertTrue(text(analysis, .firstDays).contains("kar yağışı bekleniyor"), text(analysis, .firstDays))
    }

    func testTheSnowSourceKeepsACopyAndDeleteMyDataRemovesIt() async throws {
        let second = SecondProvider(run: newer)
        let service = service(main: MainProvider(run: newer), second: second)
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(second.downloads, 1, "the second opening uses the copy")

        await service.removeAll()
        _ = try await service.analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(second.downloads, 2)
    }
}
