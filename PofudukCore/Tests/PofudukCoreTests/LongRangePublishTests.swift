import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

private final class Attempts: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    func next(_ key: String) -> Int {
        lock.withLock {
            counts[key, default: 0] += 1
            return counts[key]!
        }
    }
}

final class LongRangeRegionTests: XCTestCase {
    private let run = F.utc(2026, 11, 30)
    /// One row of three points.
    private let region = GEFSRegion(south: 41, north: 41, west: 29, east: 30)

    private func server(failFirstAttemptOf failing: String? = nil) -> RoutedHTTPClient {
        let attempts = Attempts()
        let run = run
        return RoutedHTTPClient { url in
            if url.absoluteString.contains("var_HGT") { return F.terrain(run: run, heights: [700, 120.4, 224]) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            let file = items.first { $0.name == "file" }!.value!
            let member = file.hasPrefix("gec") ? 0 : Int(file.dropFirst(3).prefix(2))!
            let hour = Int(file.suffix(3))!
            if file.hasPrefix(failing ?? "-"), attempts.next(file) == 1 {
                return HTTPResponse(data: Data(), statusCode: 500)
            }
            return HTTPResponse(data: F.response(run: run, member: member, hour: hour,
                                                 precipitation: member < 16 ? 1 : 0, points: 3), statusCode: 200)
        }
    }

    private func download(_ http: RoutedHTTPClient) async throws -> [EnsembleForecast] {
        try await GFSEnsembleProvider(http: http, requestsPerMinute: 0).forecasts(
            for: region, selection: RunSelection(run: ForecastRun(referenceTime: run)), horizonHours: 24, now: run)
    }

    func testRegionCostsTheSameRequestsAsOnePoint() async throws {
        let http = server()
        let forecasts = try await download(http)
        XCTAssertEqual(http.requests.count, 31 * 4 + 1)
        XCTAssertEqual(forecasts.map(\.gridPoint.longitude), [29, 29.5, 30])
        XCTAssertEqual(forecasts[0].series[.temperature2m]![0].values[0]!, 10, accuracy: 0.001)
        XCTAssertEqual(forecasts[2].series[.temperature2m]![0].values[0]!, 12, accuracy: 0.001)
    }

    func testFailedFilesAreRetriedOnce() async throws {
        let http = server(failFirstAttemptOf: "gep03")
        let forecasts = try await download(http)
        XCTAssertEqual(http.requests.count, 31 * 4 + 4 + 1)
        XCTAssertEqual(forecasts[0].failedRequests, 0)
        XCTAssertNotNil(forecasts[0].series[.precipitation]![3].values[3])
    }

    func testTurkeyRegionCoversEveryProvince() {
        let points = GEFSRegion.turkey.points
        XCTAssertEqual(points.count, 15 * 40)
        let cells = Set(points)
        for province in TurkishProvinces.all {
            XCTAssertTrue(cells.contains(GEFS.gridPoint(for: province.coordinate)), province.name)
        }
    }

    // MARK: - Publishing

    private let base = URL(string: "https://data.example.test/forecast-data/")!

    /// Serves a published folder the way raw file hosting would.
    private func host(_ directory: URL, manifestRun: String? = nil) -> RoutedHTTPClient {
        RoutedHTTPClient { url in
            let path = url.path.replacingOccurrences(of: "/forecast-data/", with: "")
            guard var data = try? Data(contentsOf: directory.appendingPathComponent(path)) else {
                return HTTPResponse(data: Data("404".utf8), statusCode: 404)
            }
            if let manifestRun, path == PublishedForecast.manifestPath {
                data = Data(String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(of: "2026113000", with: manifestRun).utf8)
            }
            return HTTPResponse(data: data, statusCode: 200)
        }
    }

    private func publish() async throws -> (URL, [EnsembleForecast]) {
        let forecasts = try await download(server())
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pub-\(UUID().uuidString)")
        try PublishedForecast.write(forecasts, region: region, publishedAt: run.addingTimeInterval(6 * 3600), to: directory)
        return (directory, forecasts)
    }

    func testAppReadsOneCellWithTwoRequests() async throws {
        let (directory, forecasts) = try await publish()
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = host(directory)
        let provider = PublishedEnsembleProvider(http: http, baseURL: base)
        let repository = CachedEnsembleForecastRepository(provider: provider)
        let place = Coordinate(latitude: 41.1, longitude: 29.4)
        let now = run.addingTimeInterval(8 * 3600)
        let forecast = try await repository.ensembleForecast(for: place, horizonHours: 24, now: now)

        XCTAssertEqual(http.requests.map(\.lastPathComponent), ["manifest.json", "41.0_29.5.json"])
        XCTAssertEqual(forecast.requested, place)
        XCTAssertEqual(forecast.series, forecasts[1].series)
        let engine = EnsembleAnalysisEngine()
        let report = engine.analyze(forecast, timeZone: F.istanbulZone, now: now)
        XCTAssertEqual(report.days[0].precipitation?.wetProbability, 52)
        XCTAssertEqual(report.days, engine.analyze(forecasts[1], timeZone: F.istanbulZone, now: now).days)
        let manifest = try await provider.manifest()
        XCTAssertTrue(manifest.attribution.contains("NOAA"))
        XCTAssertEqual(manifest.cells, 3)

        // A shorter horizon is cut from the published data.
        let short = try await provider.forecast(for: place, selection: forecast.selection, horizonHours: 12, now: now)
        XCTAssertEqual(short.series[.precipitation]?.count, 2)
    }

    func testOutsideThePublishedAreaAndHalfUpdatedData() async throws {
        let (directory, _) = try await publish()
        defer { try? FileManager.default.removeItem(at: directory) }
        let selection = RunSelection(run: ForecastRun(referenceTime: run))
        let provider = PublishedEnsembleProvider(http: host(directory), baseURL: base)
        do {
            _ = try await provider.forecast(for: Coordinate(latitude: 52, longitude: 13), selection: selection,
                                            horizonHours: 24, now: run)
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LongRangeError, .outOfCoverage) }

        // The manifest already names the next run but the cell is still the old one.
        let mixed = CachedEnsembleForecastRepository(
            provider: PublishedEnsembleProvider(http: host(directory, manifestRun: "2026113006"), baseURL: base))
        do {
            _ = try await mixed.ensembleForecast(for: F.istanbul, horizonHours: 24, now: run)
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LongRangeError, .network) }
    }

    func testPublisherNeverReplacesNewerDataOrPublishesAGappyRun() async throws {
        let (directory, _) = try await publish()
        defer { try? FileManager.default.removeItem(at: directory) }
        let current = try await PublishedEnsembleProvider(http: host(directory), baseURL: base).manifest()
        func selection(_ id: String) -> RunSelection { RunSelection(run: ForecastRun(identifier: id)!) }
        XCTAssertTrue(PublishedForecast.isNewer(selection("2026113000"), horizonHours: 24, than: nil))
        XCTAssertFalse(PublishedForecast.isNewer(selection("2026113000"), horizonHours: 24, than: current))
        XCTAssertFalse(PublishedForecast.isNewer(selection("2026112918"), horizonHours: 24, than: current))
        XCTAssertTrue(PublishedForecast.isNewer(selection("2026113006"), horizonHours: 24, than: current))
        XCTAssertTrue(PublishedForecast.isNewer(selection("2026113000"), horizonHours: 384, than: current))
        XCTAssertTrue(PublishedForecast.isPublishable(failedRequests: 19, horizonHours: 384))
        XCTAssertFalse(PublishedForecast.isPublishable(failedRequests: 20, horizonHours: 384))
    }

    func testBrokenCellsAreRejected() async throws {
        let forecast = try await download(server())[0]
        let good = PublishedForecast.cell(from: forecast)
        XCTAssertNoThrow(try PublishedForecast.forecast(from: good, retrievedAt: run))
        var cell = good
        cell.schema = 2
        XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: run))
        cell = good
        cell.values["temperature2m"]?.removeLast()
        XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: run))
        cell = good
        cell.values["temperature2m"]?[0][0] = 28_315   // kelvin slipped through
        XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: run))
        cell = good
        cell.values["precipitation"]?[0][0] = nil
        let restored = try PublishedForecast.forecast(from: cell, retrievedAt: run)
        XCTAssertNil(restored.series[.precipitation]![0].values[0], "missing stays missing")
        XCTAssertNil(ForecastRun(identifier: "2026133000"))
        XCTAssertNil(ForecastRun(identifier: "latest0000"))
        XCTAssertEqual(ForecastRun(identifier: "2026113006")?.referenceTime, F.utc(2026, 11, 30, 6))
    }
}
