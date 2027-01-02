import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

final class GRIB2DecoderTests: XCTestCase {
    func testDecodesRealGEFSSubset() throws {
        let fields = try GRIB2Decoder.decode(F.member1Hour12)
        XCTAssertEqual(fields.count, 3)
        let rain = fields[2]
        XCTAssertEqual(rain.referenceTime, F.utc(2026, 11, 30))
        XCTAssertEqual(rain.forecastHour, 6)
        XCTAssertEqual(rain.windowEnd, F.utc(2026, 11, 30, 12))
        XCTAssertEqual(rain.statistic, 1)
        XCTAssertEqual(rain.perturbationNumber, 1)
        XCTAssertEqual(rain.ensembleSize, 30)
        XCTAssertEqual(rain.grid.columns, 3)
        XCTAssertEqual(rain.grid.coordinate(column: 0, row: 0), Coordinate(latitude: 40.5, longitude: 28.5))
        // Expected values were decoded independently (Python) from the same bytes.
        XCTAssertEqual(fields[0].values[4]!, 266.6084, accuracy: 0.001)
        XCTAssertEqual(fields[1].values[0]!, 280.7957, accuracy: 0.001)
        XCTAssertEqual(rain.values[4]!, 0.3, accuracy: 0.001)
    }

    func testNormalisesToCelsiusAndMillimetresAtTheNearestGridPoint() throws {
        let run = ForecastRun(referenceTime: F.utc(2026, 11, 30, 6))
        let fields = try GRIB2Decoder.decode(F.controlHour24)
        let points = [Coordinate(latitude: 41, longitude: 29), Coordinate(latitude: 40.5, longitude: 28.5)]
        let result = try GEFSNormalizer.values(from: fields, run: run, member: 0, hour: 24, at: points)
        XCTAssertEqual(result[0][.temperature850hPa]!, -6.2017, accuracy: 0.001)
        XCTAssertEqual(result[0][.temperature2m]!, 6.9238, accuracy: 0.001)
        XCTAssertEqual(result[0][.temperature2mMax]!, 7.0953, accuracy: 0.001)
        XCTAssertEqual(result[0][.temperature2mMin]!, 6.8601, accuracy: 0.001)
        XCTAssertEqual(result[0][.precipitation]!, 0.67, accuracy: 0.001)
        XCTAssertEqual(result[1][.precipitation]!, 0.98, accuracy: 0.001)
        // A point the file doesn't contain is an error, never the nearest one.
        for outside in [Coordinate(latitude: 39, longitude: 29), Coordinate(latitude: 41.2, longitude: 29)] {
            XCTAssertThrowsError(try GEFSNormalizer.values(from: fields, run: run, member: 0, hour: 24, at: [outside]))
        }
    }

    func testBitmapMarksMissingPoints() throws {
        let data = F.message(.temperature2m, run: F.utc(2026, 11, 30), member: 3, hour: 6, values: [280, nil, 275.5])
        let field = try XCTUnwrap(GRIB2Decoder.decode(data).first)
        XCTAssertEqual(field.values[0]!, 280, accuracy: 0.001)
        XCTAssertNil(field.values[1])
        XCTAssertEqual(field.values[2]!, 275.5, accuracy: 0.001)
    }

    func testRejectsWhatItCannotRead() {
        XCTAssertThrowsError(try GRIB2Decoder.decode(Data("<html>Over Rate Limit</html>".utf8))) {
            XCTAssertEqual($0 as? GRIB2Error, .notGRIB)
        }
        XCTAssertThrowsError(try GRIB2Decoder.decode(F.member1Hour12.prefix(150))) {
            XCTAssertEqual($0 as? GRIB2Error, .truncated)
        }
        // Switch section 5 of the first message to complex packing: refused, not guessed.
        var bytes = [UInt8](F.message(.temperature2m, run: F.utc(2026, 11, 30), member: 1, hour: 6, values: [280]))
        let section5 = bytes.indices.dropLast(5).first { bytes[$0..<$0 + 5].elementsEqual([0, 0, 0, 21, 5]) }!
        bytes[section5 + 10] = 3
        XCTAssertThrowsError(try GRIB2Decoder.decode(Data(bytes))) {
            XCTAssertEqual($0 as? GRIB2Error, .unsupported("data packing 5.3"))
        }
    }

    /// 850 hPa and skin temperature must never pose as the 2 m temperature.
    func testLevelsAreNotInterchangeable() throws {
        let run = ForecastRun(referenceTime: F.utc(2026, 11, 30))
        let data = F.message(.temperature850, run: run.referenceTime, member: 1, hour: 6, values: [268])
            + F.message(.skinTemperature, run: run.referenceTime, member: 1, hour: 6, values: [290])
        let values = try GEFSNormalizer.values(from: GRIB2Decoder.decode(data), run: run, member: 1, hour: 6,
                                               at: [Coordinate(latitude: 41, longitude: 29)])[0]
        XCTAssertNil(values[.temperature2m])
        XCTAssertEqual(values[.temperature850hPa]!, -5.15, accuracy: 0.001)
        XCTAssertEqual(values.count, 1)
    }

    func testRejectsWrongUnitRunMemberAndWindow() throws {
        let run = ForecastRun(referenceTime: F.utc(2026, 11, 30))
        let point = Coordinate(latitude: 41, longitude: 29)
        func normalise(_ data: Data, member: Int = 1, hour: Int = 12, run: ForecastRun) throws {
            _ = try GEFSNormalizer.values(from: GRIB2Decoder.decode(data), run: run, member: member, hour: hour, at: [point])
        }
        let celsius = F.message(.temperature2m, run: run.referenceTime, member: 1, hour: 12, values: [12])
        XCTAssertThrowsError(try normalise(celsius, run: run))
        let rain = F.message(.precipitation, run: run.referenceTime, member: 1, hour: 12, values: [1])
        XCTAssertNoThrow(try normalise(rain, run: run))
        XCTAssertThrowsError(try normalise(rain, member: 2, run: run))
        XCTAssertThrowsError(try normalise(rain, hour: 18, run: run))
        XCTAssertThrowsError(try normalise(rain, run: ForecastRun(referenceTime: F.utc(2026, 11, 29, 18))))
    }
}

final class GFSEnsembleProviderTests: XCTestCase {
    private let now = F.utc(2026, 11, 30, 13)

    private static func listing(_ url: URL, horizon: Int, files keep: Int? = nil) -> HTTPResponse {
        let parts = url.path.split(separator: "/")
        let day = parts.first { $0.hasPrefix("gefs.") }!.dropFirst(5)
        let hour = Int(parts[parts.firstIndex { $0.hasPrefix("gefs.") }! + 1])!
        let run = ForecastRun(referenceTime: F.utc(Int(day.prefix(4))!, Int(day.dropFirst(4).prefix(2))!,
                                                   Int(day.suffix(2))!, hour))
        var names = GEFS.members.flatMap { member in
            GEFS.forecastHours(horizonHours: horizon).map { GEFS.fileName(run: run, member: member, hour: $0) + ".idx" }
        }
        if let keep { names = Array(names.prefix(keep)) }
        return HTTPResponse(data: Data(names.map { "<a href=\"\($0)\">\($0)</a>" }.joined(separator: "\n").utf8), statusCode: 200)
    }

    func testIncompleteAndUnpublishedRunsAreSkipped() async throws {
        let http = RoutedHTTPClient { url in
            if url.path.contains("20261130/12") { return HTTPResponse(data: Data(), statusCode: 403) }
            return Self.listing(url, horizon: 24, files: url.path.contains("20261130/06") ? 50 : nil)
        }
        let selection = try await GFSEnsembleRunResolver(http: http).resolve(horizonHours: 24, now: now)
        XCTAssertEqual(selection.run.identifier, "2026113000")
        XCTAssertEqual(selection.newerIncomplete.map(\.run.identifier), ["2026113012", "2026113006"])
        XCTAssertEqual(selection.newerIncomplete.map(\.availableFiles), [0, 50])
        XCTAssertEqual(selection.newerIncomplete[1].expectedFiles, 31 * 4)
    }

    func testNoCompleteRunAndRateLimitAreErrors() async {
        let empty = RoutedHTTPClient { _ in HTTPResponse(data: Data(), statusCode: 403) }
        do {
            _ = try await GFSEnsembleRunResolver(http: empty, maxCandidates: 3).resolve(horizonHours: 24, now: now)
            XCTFail("expected an error")
        } catch LongRangeError.noCompleteRun(let checked) {
            XCTAssertEqual(checked.count, 3)
        } catch { XCTFail("\(error)") }

        let limited = RoutedHTTPClient { _ in HTTPResponse(data: Data("Over Rate Limit".utf8), statusCode: 200) }
        do {
            _ = try await GFSEnsembleRunResolver(http: limited).resolve(horizonHours: 24, now: now)
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LongRangeError, .rateLimited) }
    }

    /// Serves the 00Z run; the member in `missing` has no files.
    private static func server(missing: Int? = nil, horizon: Int = 24) -> RoutedHTTPClient {
        let run = F.utc(2026, 11, 30)
        return RoutedHTTPClient { url in
            let text = url.absoluteString
            if !text.contains("filter_gefs") {
                return url.path.contains("20261130/00") ? listing(url, horizon: horizon)
                    : HTTPResponse(data: Data(), statusCode: 403)
            }
            if text.contains("var_HGT") { return F.terrain(run: run, heights: [100, 200, 300]) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            let file = items.first { $0.name == "file" }!.value!
            let member = file.hasPrefix("gec") ? 0 : Int(file.dropFirst(3).prefix(2))!
            let hour = Int(file.suffix(3))!
            if member == missing { return HTTPResponse(data: Data(), statusCode: 404) }
            return HTTPResponse(data: F.response(run: run, member: member, hour: hour, precipitation: Double(member)),
                                statusCode: 200)
        }
    }

    func testDownloadsEveryMemberAndReportsMissingOnes() async throws {
        let http = Self.server(missing: 7)
        let provider = GFSEnsembleProvider(http: http, requestsPerMinute: 0)
        let selection = try await provider.latestRun(horizonHours: 24, now: now)
        let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 24, now: now)

        XCTAssertEqual(forecast.gridPoint, Coordinate(latitude: 41, longitude: 29))
        XCTAssertEqual(forecast.failedRequests, 4)
        let rain = try XCTUnwrap(forecast.series[.precipitation])
        XCTAssertEqual(rain.count, 4)
        XCTAssertEqual(rain[0].values.count, 30)
        XCTAssertEqual(rain[0].values[30], 30)
        XCTAssertNil(rain[0].values[7], "a missing member is absent, not zero")
        XCTAssertEqual(forecast.series[.temperature2m]?.first?.values[0] ?? 0, 10, accuracy: 0.001)

        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)
        XCTAssertEqual(report.missingMembers, [7])
        XCTAssertEqual(report.availableMembers, 30)
    }

    func testSubsetURLRequestsOnlyTheNeededLevels() {
        let url = GEFS.subsetURL(run: ForecastRun(referenceTime: F.utc(2026, 11, 30, 6)), member: 5, hour: 24,
                                 region: .around(GEFS.gridPoint(for: F.istanbul))).absoluteString
        XCTAssertTrue(url.contains("dir=%2Fgefs.20261130%2F06%2Fatmos%2Fpgrb2ap5"))
        XCTAssertTrue(url.contains("file=gep05.t06z.pgrb2a.0p50.f024"))
        XCTAssertTrue(url.contains("toplat=41.5&leftlon=28.5&rightlon=29.5&bottomlat=40.5"))
        XCTAssertEqual(GEFS.forecastHours(horizonHours: 999).last, 384)
    }

    func testRepositoryReusesTheRunAndFallsBackToTheLastCopy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let http = Self.server()
        let repository = CachedEnsembleForecastRepository(
            provider: GFSEnsembleProvider(http: http, requestsPerMinute: 0), directory: directory)

        let first = try await repository.ensembleForecast(for: F.istanbul, horizonHours: 24, now: now)
        let downloads = http.requests.filter { $0.absoluteString.contains("filter_gefs") }.count
        XCTAssertEqual(downloads, 31 * 4 + 1, "every member and step, plus the surface height")
        // A nearby point in the same grid cell reuses the data: only the run check goes out.
        let nearby = Coordinate(latitude: 41.1, longitude: 29.1)
        let second = try await repository.ensembleForecast(for: nearby, horizonHours: 24, now: now)
        XCTAssertEqual(http.requests.filter { $0.absoluteString.contains("filter_gefs") }.count, downloads)
        XCTAssertEqual(second.requested, nearby)
        XCTAssertFalse(second.isCachedFallback)

        // After a restart with no network the stored copy is returned, flagged.
        let offline = CachedEnsembleForecastRepository(
            provider: GFSEnsembleProvider(http: RoutedHTTPClient { _ in throw WeatherError.network }, requestsPerMinute: 0),
            directory: directory)
        let stale = try await offline.ensembleForecast(for: F.istanbul, horizonHours: 24, now: now)
        XCTAssertTrue(stale.isCachedFallback)
        XCTAssertEqual(stale.series, first.series)
    }

    /// Copies made before the cloud cover was asked for: never read again, and gone with the next download.
    func testCopiesWithoutTheCloudCoverAreNotReused() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() }
        func ask(_ provider: EnsembleForecastProvider, _ place: Coordinate = F.istanbul) async throws -> EnsembleForecast {
            try await CachedEnsembleForecastRepository(provider: provider, directory: directory)
                .ensembleForecast(for: place, horizonHours: 24, now: now)
        }
        _ = try await ask(DemoEnsembleProvider())
        let name = try XCTUnwrap(try files().first)
        XCTAssertTrue(name.hasPrefix("gfsEnsemble_t2m-tmax-tmin-t850-apcp-rh-wind-msl-snow-cloud_41.00_29.00_24_"), name)
        // The same copy under the name of before, for this place and for another one.
        func old(_ position: String) -> String {
            name.replacingOccurrences(of: "-cloud_", with: "_").replacingOccurrences(of: "41.00_29.00", with: position)
        }
        try FileManager.default.moveItem(at: directory.appendingPathComponent(name), to: directory.appendingPathComponent(old("41.00_29.00")))
        try FileManager.default.copyItem(at: directory.appendingPathComponent(old("41.00_29.00")),
                                         to: directory.appendingPathComponent(old("40.00_33.00")))
        try Data("{}".utf8).write(to: directory.appendingPathComponent("elevations.json"))
        do {
            _ = try await ask(GFSEnsembleProvider(http: RoutedHTTPClient { _ in throw WeatherError.network }, requestsPerMinute: 0))
            XCTFail("an old copy was read")
        } catch { XCTAssertEqual(error as? LongRangeError, .network) }

        _ = try await ask(DemoEnsembleProvider(), Coordinate(latitude: 36.9, longitude: 30.7))
        _ = try await ask(DemoEnsembleProvider())
        let left = try files()
        XCTAssertEqual(left.count, 3, "two places and the heights: \(left)")
        XCTAssertTrue(left.contains(name))
        XCTAssertTrue(left.contains("elevations.json"))
    }
}
