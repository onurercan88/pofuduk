import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// The main source: GEFS without snow (as the backup source gives it).
private final class ReportMainProvider: EnsembleForecastProvider, @unchecked Sendable {
    var descriptor: ForecastModelDescriptor { .gfsEnsemble }
    private let run: Date
    private let rain: Double
    init(run: Date, rain: Double = 0) {
        self.run = run
        self.rain = rain
    }

    func gridPoint(for coordinate: Coordinate) -> Coordinate { GEFS.gridPoint(for: coordinate) }
    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection { RunSelection(run: ForecastRun(referenceTime: run)) }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        var forecast = F.forecast(run: run, days: 6, members: 31) { [rain] variable, _, _ in variable == .precipitation ? rain : 10 }
        forecast.series[.snowFraction] = []
        forecast.series[.snowDepth] = []
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// Another model: `precipitation` mm in every window, `high` as every window's highest and lowest temperature.
private final class OtherModelProvider: EnsembleForecastProvider, @unchecked Sendable {
    let model: ForecastModelID
    var descriptor: ForecastModelDescriptor { DefaultForecastModelRegistry().descriptor(model)! }
    private let run: Date
    private let members: Int
    private let days: Int
    private let precipitation: Double
    private let high: Double
    private let snow: Bool
    var failure: LongRangeError?

    init(_ model: ForecastModelID, run: Date, members: Int, days: Int = 6, precipitation: Double = 0, high: Double = 10,
         snow: Bool = false, failure: LongRangeError? = nil) {
        self.model = model
        self.run = run
        self.members = members
        self.days = days
        self.precipitation = precipitation
        self.high = high
        self.snow = snow
        self.failure = failure
    }

    func gridPoint(for coordinate: Coordinate) -> Coordinate { coordinate }

    func latestRun(horizonHours: Int, now: Date) async throws -> RunSelection {
        if let failure { throw failure }
        return RunSelection(run: ForecastRun(referenceTime: run))
    }

    func forecast(for coordinate: Coordinate, selection: RunSelection, horizonHours: Int,
                  now: Date) async throws -> EnsembleForecast {
        if let failure { throw failure }
        var forecast = F.forecast(run: run, days: days, members: members) { [precipitation, high, snow] variable, _, _ in
            switch variable {
            case .precipitation: return precipitation
            case .snowFraction: return snow ? 1 : nil
            case .snowDepth: return snow ? 0.05 : nil
            case .temperature2mMax, .temperature2mMin: return high
            default: return nil
            }
        }
        forecast.model = model
        forecast.provenance = .openMeteo
        return forecast
    }
}

/// A report with several models next to the main one: each is compared with it and the text says what they found.
final class SeveralModelsTests: XCTestCase {
    private let run = F.utc(2026, 12, 1, 6)
    private let later = F.utc(2026, 12, 1, 9)

    private func service(main: ReportMainProvider, second: OtherModelProvider? = nil,
                         others: [OtherModelProvider]) -> LongRangeForecastService {
        let date = later
        return LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: main), elevations: nil,
            secondModel: second.map { CachedEnsembleForecastRepository(provider: $0) },
            comparisonModels: others.map { CachedEnsembleForecastRepository(provider: $0) }, now: { date })
    }

    private func gem(_ run: Date, high: Double = 10, rain: Double = 0, failure: LongRangeError? = nil) -> OtherModelProvider {
        OtherModelProvider(.gemEnsemble, run: run, members: 21, precipitation: rain, high: high, failure: failure)
    }

    private func icon(_ run: Date, high: Double = 10, rain: Double = 0) -> OtherModelProvider {
        OtherModelProvider(.icon, run: run, members: 40, precipitation: rain, high: high)
    }

    private func ecmwf(_ run: Date, high: Double = 10, rain: Double = 0) -> OtherModelProvider {
        OtherModelProvider(.ecmwfEnsemble, run: run, members: 51, precipitation: rain, high: high, snow: true)
    }

    private func text(_ analysis: LongRangeAnalysis, _ kind: LongRangeSummary.Section.Kind) -> String {
        analysis.summary.section(kind)?.text ?? ""
    }

    func testEveryFurtherModelIsComparedWithTheMainOne() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run), others: [gem(run), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        let report = analysis.report

        XCTAssertEqual(report.otherModels.map(\.model), [.gemEnsemble, .icon])
        XCTAssertEqual(report.otherModels.map(\.members), [21, 40])
        XCTAssertEqual(report.otherComparisons.map(\.second), [.gemEnsemble, .icon])
        XCTAssertTrue(report.otherComparisons.allSatisfy { $0.main == .gfsEnsemble && $0.days.count >= 3 })
        XCTAssertEqual(report.allComparisons.map(\.second), [.ecmwfEnsemble, .gemEnsemble, .icon], "the second model's first")
        XCTAssertTrue(report.otherModels.allSatisfy { !$0.providesSnow && !$0.attribution.isEmpty })
        XCTAssertEqual(report.availableMembers, 31, "the rest of the report is the main model's")
    }

    func testTheTextSaysHowManyModelsItRestsOnAndWhichWereCompared() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run), others: [gem(run), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)

        XCTAssertTrue(reliability.contains("Bu değerlendirme dört modele dayanıyor: sıcaklık, yağış, rüzgâr ve basınç NOAA'nın 31 senaryoluk, kar ise ECMWF'nin 51 senaryoluk topluluk tahminine."), reliability)
        XCTAssertTrue(reliability.contains("Sıcaklık ve yağışı ayrıca ECMWF, Kanada GEM ve Alman ICON ile karşılaştırdım."), reliability)
        XCTAssertFalse(reliability.contains("iki model"), reliability)
    }

    func testModelsThatAgreeAreSaidToAgree() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run, high: 11),
                                         others: [gem(run, high: 11), icon(run, high: 9)])
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)

        XCTAssertTrue(reliability.contains("en yüksek sıcaklıkta tüm modeller NOAA ile uyumlu (ortalama fark en çok 1,0 derece)."), reliability)
        XCTAssertTrue(reliability.contains("Yağışlı ve kuru günlerde modeller genel olarak aynı yönde."), reliability)
        XCTAssertTrue(reliability.contains("Dört model birbirine yakın tahminler veriyor."), reliability)
        XCTAssertFalse(reliability.contains("temkinli"), reliability)
    }

    func testTheModelThatDisagreesIsNamedAndTheTextAsksForCare() async throws {
        // GEM is 5 degrees warmer and sees no rain where the main model has plenty.
        let analysis = try await service(main: ReportMainProvider(run: run, rain: 5), second: ecmwf(run, rain: 5),
                                         others: [gem(run, high: 15, rain: 0), icon(run, rain: 5)])
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)

        XCTAssertTrue(reliability.contains("NOAA'ya göre Kanada GEM belirgin biçimde ayrışıyor (ortalama fark 5,0 derece), diğerleri uyumlu."), reliability)
        XCTAssertFalse(reliability.contains("ECMWF uyumlu") || reliability.contains("ECMWF belirgin"), "only the one that differs is named: \(reliability)")
        XCTAssertTrue(reliability.contains("Yağışta NOAA'dan ayrışanlar: Kanada GEM ("), reliability)
        XCTAssertTrue(reliability.contains("biri yağış beklerken öteki beklemiyor."), reliability)
        XCTAssertFalse(reliability.contains("ECMWF ("), reliability)
        XCTAssertTrue(reliability.contains("Modellerin ayrıştığı günlerde tahmine daha temkinli yaklaşmak iyi olur."), reliability)
        XCTAssertFalse(reliability.contains("birbirine yakın tahminler veriyor"), reliability)
    }

    func testAModelThatFailsOrIsOldIsLeftOutAndTheRestStays() async throws {
        let old = run.addingTimeInterval(-48 * 3600)
        let failing = try await service(main: ReportMainProvider(run: run), others: [gem(run, failure: .network), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(failing.report.otherModels.map(\.model), [.icon])
        let outdated = try await service(main: ReportMainProvider(run: run), others: [gem(old), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(outdated.report.otherModels.map(\.model), [.icon], "a two-day-old run isn't put next to a new report")

        let none = try await service(main: ReportMainProvider(run: run), others: [gem(run, failure: .network)])
            .analysis(for: MockWeatherData.istanbul)
        XCTAssertTrue(none.report.otherModels.isEmpty)
        XCTAssertTrue(none.report.otherComparisons.isEmpty)
        XCTAssertTrue(text(none, .reliability).contains("tek modele"), text(none, .reliability))
    }

    func testAFurtherModelAloneIsComparedLikeASecondOne() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), others: [icon(run, high: 12)])
            .analysis(for: MockWeatherData.istanbul)
        let reliability = text(analysis, .reliability)

        XCTAssertNil(analysis.report.secondModel)
        XCTAssertNil(analysis.report.comparison)
        XCTAssertEqual(analysis.report.otherModels.count, 1)
        XCTAssertTrue(reliability.contains("Bu değerlendirme NOAA'nın 31 senaryoluk topluluk tahminine dayanıyor."), reliability)
        XCTAssertTrue(reliability.contains("Sıcaklık ve yağışı ayrıca Alman ICON ile karşılaştırdım."), reliability)
        XCTAssertTrue(reliability.contains("iki model en yüksek sıcaklıkta uyumlu (ortalama fark 2,0 derece)"), reliability)
        XCTAssertTrue(analysis.agreementNote.contains("İki modelin karşılaştırması aşağıdaki ayrıntılarda"), analysis.agreementNote)
    }

    func testEachModelHasItsOwnCreditAndRunInTheSources() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run), others: [gem(run), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        let sources = text(analysis, .sources)

        XCTAssertTrue(sources.contains(OpenMeteoComparisonModel.gem.attribution), sources)
        XCTAssertTrue(sources.contains(OpenMeteoComparisonModel.icon.attribution), sources)
        XCTAssertTrue(sources.contains("Kanada GEM çalıştırması: \(TurkishFormatting.longDate(run, timeZone: F.istanbulZone)), yerel saatle 09.00."), sources)
        XCTAssertTrue(sources.contains("Alman ICON çalıştırması:"), sources)
        XCTAssertTrue(sources.contains("Source: Deutscher Wetterdienst"), sources)
        XCTAssertTrue(sources.contains("Data Source: Environment and Climate Change Canada"), sources)
    }

    func testEachModelsRunAndAgeAreListedSeparately() async throws {
        // The GEM run is a day older than the others: 27 hours at the time of the report.
        let dayBefore = run.addingTimeInterval(-24 * 3600)
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run),
                                         others: [gem(dayBefore), icon(run)])
            .analysis(for: MockWeatherData.istanbul)
        let runs = analysis.modelRuns

        XCTAssertEqual(runs.map(\.model), [.gfsEnsemble, .ecmwfEnsemble, .gemEnsemble, .icon])
        XCTAssertEqual(runs.map(\.name), ["NOAA GEFS", "ECMWF", "Kanada GEM", "Alman ICON"])
        XCTAssertEqual(runs.map(\.members), [31, 51, 21, 40])
        XCTAssertEqual(runs.map(\.run), [run, run, dayBefore, run])
        XCTAssertEqual(runs.map(\.isOld), [false, false, true, false], "only the model more than 18 hours old")
    }

    func testAReportWithOnlyTheMainModelListsOneRun() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), others: []).analysis(for: MockWeatherData.istanbul)
        XCTAssertEqual(analysis.modelRuns.map(\.model), [.gfsEnsemble])
        XCTAssertEqual(analysis.modelRuns.first?.run, run)
    }

    func testTheComparisonOfTheDetailsCardUsesTheSameLines() async throws {
        let analysis = try await service(main: ReportMainProvider(run: run), second: ecmwf(run), others: [gem(run, high: 14)])
            .analysis(for: MockWeatherData.istanbul)
        let lines = LongRangeWeatherSummaryEngine().comparison(analysis.report)
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(lines.contains { $0.contains("Kanada GEM") && $0.contains("diğerleri uyumlu") }, "\(lines)")
        XCTAssertTrue(text(analysis, .reliability).contains(lines.joined(separator: " ")), "the report says the same")
    }
}
