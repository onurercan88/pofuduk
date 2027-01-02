import XCTest
@testable import PofudukCore

/// Opt-in check of the backup source against the real service: run with POFUDUK_LIVE_TESTS=1. Skipped in normal runs.
/// Three requests (status, the 17-day answer, status), nothing is stored.
final class OpenMeteoLiveTests: XCTestCase {
    private final class CountingClient: HTTPClient, @unchecked Sendable {
        private let base: HTTPClient
        private let lock = NSLock()
        private var log: [(path: String, bytes: Int)] = []
        init(_ base: HTTPClient) { self.base = base }
        var requests: [(path: String, bytes: Int)] { lock.withLock { log } }

        func get(_ url: URL) async throws -> HTTPResponse {
            let response = try await base.get(url)
            lock.withLock { log.append((url.path, response.data.count)) }
            return response
        }
    }

    func testLiveOpenMeteoEnsemble() async throws {
        guard ProcessInfo.processInfo.environment["POFUDUK_LIVE_TESTS"] == "1" else {
            throw XCTSkip("Live network tests are opt-in (POFUDUK_LIVE_TESTS=1).")
        }
        let http = CountingClient(URLSessionHTTPClient(timeout: 60))
        let service = LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http)), elevations: nil)
        let analysis = try await service.analysis(for: MockWeatherData.istanbul)

        print("LIVE: requests \(http.requests.map { "\($0.path) \($0.bytes) B" })")
        print("LIVE: run \(analysis.report.run.identifier), provenance \(String(describing: analysis.report.provenance)), "
              + "members \(analysis.memberNumbers.count), days \(analysis.days.count)")
        for day in analysis.days {
            let high = day.high.map { String(format: "%.1f", $0) } ?? "-"
            let low = day.low.map { String(format: "%.1f", $0) } ?? "-"
            print("LIVE: day \(day.dayNumber) partial=\(day.isPartial) high=\(high) low=\(low) rain=\(day.rainChance.map(String.init) ?? "-")%")
        }
        for day in analysis.report.days {
            let clouds = day.cloudCover.map { String(format: "%.0f", $0.median) } ?? "-"
            print("LIVE: day \(day.dayNumber) clouds=\(clouds)% of \(day.cloudCover?.count ?? 0) members")
        }
        print("LIVE: sections \(analysis.summary.sections.map { $0.kind.rawValue })")

        XCTAssertEqual(analysis.report.provenance, .openMeteo)
        XCTAssertEqual(analysis.memberNumbers.count, 31)
        XCTAssertEqual(http.requests.map(\.path),
                       ["/data/ncep_gefs05/static/meta.json", "/v1/ensemble", "/data/ncep_gefs05/static/meta.json"])
        let full = analysis.days.filter { !$0.isPartial }
        XCTAssertGreaterThanOrEqual(full.count, 14, "the far days must have values too")
        for day in analysis.report.days where !day.isPartial {
            XCTAssertEqual(day.cloudCover?.count, 31, "day \(day.dayNumber)")
        }
        for day in full {
            XCTAssertNotNil(day.high, "day \(day.dayNumber)")
            XCTAssertNotNil(day.low, "day \(day.dayNumber)")
            XCTAssertNotNil(day.rainChance, "day \(day.dayNumber)")
        }
    }

    /// Twelve requests: the six below and the same three for the GEM and the ICON ensemble. They run at the same time,
    /// so the order of the requests is not checked.
    func testLiveSeveralModelsAreComparedWithTheMainOne() async throws {
        guard ProcessInfo.processInfo.environment["POFUDUK_LIVE_TESTS"] == "1" else {
            throw XCTSkip("Live network tests are opt-in (POFUDUK_LIVE_TESTS=1).")
        }
        let http = CountingClient(URLSessionHTTPClient(timeout: 60))
        let service = LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http)), elevations: nil,
            secondModel: CachedEnsembleForecastRepository(provider: OpenMeteoECMWFProvider(http: http)),
            comparisonModels: OpenMeteoComparisonModel.all.map {
                CachedEnsembleForecastRepository(provider: OpenMeteoComparisonProvider(model: $0, http: http))
            })
        let analysis = try await service.analysis(for: MockWeatherData.istanbul)

        print("LIVE: requests \(http.requests.map { "\($0.path) \($0.bytes) B" }.sorted())")
        for (model, comparison) in zip(analysis.report.otherModels, analysis.report.otherComparisons) {
            print("LIVE: \(model.model) run \(model.run.identifier), members \(model.members), days \(comparison.days.map(\.dayNumber))")
            for day in comparison.days {
                let high = day.highDifference.map { String(format: "%+.1f", $0) } ?? "-"
                print("LIVE: \(model.model) day \(day.dayNumber) high diff \(high) rain \(day.mainRainChance.map(String.init) ?? "-")% / \(day.secondRainChance.map(String.init) ?? "-")%")
            }
        }
        let reliability = analysis.summary.section(.reliability)?.text ?? ""
        print("LIVE: reliability \(reliability)")
        print("LIVE: sources \(analysis.summary.section(.sources)?.text ?? "")")

        XCTAssertEqual(analysis.report.otherModels.map(\.model), [.gemEnsemble, .icon])
        XCTAssertEqual(analysis.report.otherModels.map(\.members), [21, 40])
        XCTAssertGreaterThanOrEqual(analysis.report.otherComparisons[0].days.count, 10, "GEM reaches about 15 days")
        XCTAssertGreaterThanOrEqual(analysis.report.otherComparisons[1].days.count, 4, "ICON reaches 7.5 days")
        let paths = http.requests.map(\.path).sorted()
        XCTAssertEqual(paths, [
            "/data/cmc_gem_geps/static/meta.json", "/data/cmc_gem_geps/static/meta.json",
            "/data/dwd_icon_global_eps_native/static/meta.json", "/data/dwd_icon_global_eps_native/static/meta.json",
            "/data/ecmwf_ifs025/static/meta.json", "/data/ecmwf_ifs025/static/meta.json",
            "/data/ncep_gefs05/static/meta.json", "/data/ncep_gefs05/static/meta.json",
            "/v1/ensemble", "/v1/ensemble", "/v1/ensemble", "/v1/ensemble",
        ])
        XCTAssertTrue(reliability.contains("dört modele dayanıyor"), reliability)
    }

    /// Six requests: the three above, then status, the 16-day answer and status of the ECMWF snow source.
    func testLiveSnowFromTheEcmwfEnsemble() async throws {
        guard ProcessInfo.processInfo.environment["POFUDUK_LIVE_TESTS"] == "1" else {
            throw XCTSkip("Live network tests are opt-in (POFUDUK_LIVE_TESTS=1).")
        }
        let http = CountingClient(URLSessionHTTPClient(timeout: 60))
        let service = LongRangeForecastService(
            repository: CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http)), elevations: nil,
            secondModel: CachedEnsembleForecastRepository(provider: OpenMeteoECMWFProvider(http: http)))
        let analysis = try await service.analysis(for: MockWeatherData.istanbul)

        print("LIVE: requests \(http.requests.map { "\($0.path) \($0.bytes) B" })")
        let source = analysis.report.secondModel
        print("LIVE: snow run \(source?.run.identifier ?? "-"), members \(source?.members ?? 0)")
        for day in analysis.days {
            let depth = day.snowDepthCm.map { String(format: "%.0f", $0) } ?? "-"
            print("LIVE: day \(day.dayNumber) snow=\(day.snowChance.map(String.init) ?? "-")% depth=\(depth) cm")
        }
        for day in analysis.report.comparison?.days ?? [] {
            let high = day.highDifference.map { String(format: "%+.1f", $0) } ?? "-"
            print("LIVE: compare day \(day.dayNumber) high GEFS \(day.mainHigh.map { String(format: "%.1f", $0) } ?? "-") "
                  + "ECMWF \(day.secondHigh.map { String(format: "%.1f", $0) } ?? "-") diff \(high) "
                  + "rain \(day.mainRainChance.map(String.init) ?? "-")% / \(day.secondRainChance.map(String.init) ?? "-")%")
        }
        let reliability = analysis.summary.section(.reliability)?.text ?? ""
        print("LIVE: reliability \(reliability)")

        XCTAssertNotNil(analysis.report.comparison, "the two models share whole days")
        XCTAssertGreaterThanOrEqual(analysis.report.comparison?.days.count ?? 0, 10)
        XCTAssertEqual(source?.model, .ecmwfEnsemble)
        XCTAssertEqual(source?.members, 51)
        XCTAssertEqual(http.requests.map(\.path), [
            "/data/ncep_gefs05/static/meta.json", "/v1/ensemble", "/data/ncep_gefs05/static/meta.json",
            "/data/ecmwf_ifs025/static/meta.json", "/v1/ensemble", "/data/ecmwf_ifs025/static/meta.json",
        ])
        let withSnow = analysis.days.filter { $0.snowChance != nil }
        XCTAssertGreaterThanOrEqual(withSnow.count, 13, "the model reaches about 14.5 days")
        XCTAssertTrue(reliability.contains("iki modele dayanıyor"), reliability)
    }
}
