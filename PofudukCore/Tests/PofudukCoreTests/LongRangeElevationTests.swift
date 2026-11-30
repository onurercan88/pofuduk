import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

final class LongRangeElevationTests: XCTestCase {
    private let run = F.utc(2026, 11, 30)
    private let now = F.utc(2026, 11, 30, 2)
    private let antalya = PlaceElevation(metres: 55, attribution: OpenMeteoElevationProvider.attribution)

    func testRealSurfaceHeightFileIsDecoded() throws {
        let points = [30, 30.5, 31].map { Coordinate(latitude: 37, longitude: $0) }
        let heights = try GEFSNormalizer.surfaceHeights(from: GRIB2Decoder.decode(F.surfaceHeightSample),
                                                        run: ForecastRun(referenceTime: F.utc(2026, 11, 30, 12)), at: points)
        XCTAssertEqual(heights.compactMap { $0?.rounded() }, [1498, 725, 224])
        XCTAssertThrowsError(try GEFSNormalizer.surfaceHeights(from: GRIB2Decoder.decode(F.surfaceHeightSample),
                                                               run: ForecastRun(referenceTime: run), at: points), "another run's file")
        let url = GEFS.terrainURL(run: ForecastRun(referenceTime: run), region: .turkey).absoluteString
        XCTAssertTrue(url.contains("file=gec00.t00z.pgrb2a.0p50.f000&var_HGT=on&lev_surface=on&subregion="), url)
        XCTAssertFalse(url.contains("var_TMP"))
    }

    private func server(terrain: HTTPResponse) -> RoutedHTTPClient {
        let run = run
        return RoutedHTTPClient { url in
            if url.absoluteString.contains("var_HGT") { return terrain }
            let file = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "file" }!.value!
            let member = file.hasPrefix("gec") ? 0 : Int(file.dropFirst(3).prefix(2))!
            return HTTPResponse(data: F.response(run: run, member: member, hour: Int(file.suffix(3))!, points: 3),
                                statusCode: 200)
        }
    }

    private func download(_ http: RoutedHTTPClient) async throws -> [EnsembleForecast] {
        try await GFSEnsembleProvider(http: http, requestsPerMinute: 0).forecasts(
            for: GEFSRegion(south: 41, north: 41, west: 29, east: 30),
            selection: RunSelection(run: ForecastRun(referenceTime: run)), horizonHours: 24, now: run)
    }

    func testEachCellGetsItsHeightAndPublishingKeepsIt() async throws {
        let forecasts = try await download(server(terrain: F.terrain(run: run, heights: [700, 120.4, 224])))
        XCTAssertEqual(forecasts.map { $0.modelElevation?.rounded() }, [700, 120, 224])

        var cell = PublishedForecast.cell(from: forecasts[1])
        XCTAssertEqual(cell.modelElevation, 120)
        XCTAssertEqual(try PublishedForecast.forecast(from: cell, retrievedAt: run).modelElevation, 120)
        cell.modelElevation = nil   // data published before heights were added
        XCTAssertNil(try PublishedForecast.forecast(from: cell, retrievedAt: run).modelElevation)
        cell.modelElevation = 50_000
        XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: run))
    }

    func testMissingHeightFileDoesNotFailTheRun() async throws {
        let http = server(terrain: HTTPResponse(data: Data(), statusCode: 404))
        let forecasts = try await download(http)
        XCTAssertNil(forecasts[0].modelElevation)
        XCTAssertEqual(forecasts[0].failedRequests, 0)
        XCTAssertEqual(http.requests.filter { $0.absoluteString.contains("var_HGT") }.count, 2, "retried once")
    }

    private func forecast(modelElevation: Double?) -> EnsembleForecast {
        var forecast = F.forecast { variable, _, _ in
            switch variable {
            case .precipitation: return 2
            case .temperature850hPa: return -4
            default: return 12
            }
        }
        forecast.modelElevation = modelElevation
        return forecast
    }

    func testOnlySurfaceTemperaturesMove() throws {
        let correction = try XCTUnwrap(ElevationCorrection(modelElevation: 725, place: antalya))
        XCTAssertEqual(correction.temperatureOffset, 4.355, accuracy: 1e-9)
        let original = forecast(modelElevation: 725)
        let moved = correction.applied(to: original)
        for variable in [ForecastVariable.temperature2m, .temperature2mMax, .temperature2mMin] {
            XCTAssertEqual(moved.series[variable]![0].values[5]!, 16.355, accuracy: 1e-9)
        }
        XCTAssertEqual(moved.series[.temperature850hPa], original.series[.temperature850hPa])
        XCTAssertEqual(moved.series[.precipitation], original.series[.precipitation])

        XCTAssertNil(ElevationCorrection(modelElevation: nil, place: antalya))
        XCTAssertNil(ElevationCorrection(modelElevation: 725, place: nil))
        XCTAssertNil(ElevationCorrection(modelElevation: .nan, place: antalya))
    }

    private func report(modelElevation: Double?, place: PlaceElevation?) -> EnsembleReport {
        EnsembleAnalysisEngine().analyze(forecast(modelElevation: modelElevation), timeZone: F.istanbulZone,
                                         now: now, placeElevation: place)
    }

    private func sources(_ report: EnsembleReport) -> String {
        LongRangeWeatherSummaryEngine().summarize(report, placeName: "Antalya").section(.sources)!.text
    }

    func testReportAndSummaryUseTheCorrectedHeight() {
        let corrected = report(modelElevation: 725, place: antalya)
        XCTAssertEqual(corrected.days[0].maximumTemperature!.median, 16.355, accuracy: 1e-9)
        XCTAssertEqual(corrected.days[0].maximumTemperature!.standardDeviation, 0, accuracy: 1e-9)
        XCTAssertEqual(corrected.days[0].temperature850?.median, -4)
        let text = sources(corrected)
        XCTAssertTrue(text.contains("gerçeğinden yaklaşık 670 metre fazla; sıcaklıkları yaklaşık 4 derece yukarı düzelttim."), text)
        XCTAssertTrue(text.contains("Copernicus DEM, Open-Meteo.com"))
        let technical = EnsembleReportFormatter().text(corrected, placeName: "Antalya").joined(separator: "\n")
        XCTAssertTrue(technical.contains("model 725 m, konum 55 m; 2 m sıcaklıklara +4,4 °C"), technical)

        let higher = report(modelElevation: 459, place: PlaceElevation(metres: 714, attribution: "x"))
        XCTAssertTrue(sources(higher).contains("metre az; sıcaklıkları yaklaşık 2 derece aşağı düzelttim."), sources(higher))

        let flat = report(modelElevation: 56, place: PlaceElevation(metres: 36, attribution: "x"))
        XCTAssertFalse(sources(flat).contains("düzelttim"))
    }

    func testWithoutBothHeightsTheReportSaysSo() {
        for report in [report(modelElevation: nil, place: antalya), report(modelElevation: 725, place: nil)] {
            XCTAssertNil(report.elevationCorrection)
            XCTAssertEqual(report.days[0].maximumTemperature?.median, 12)
            XCTAssertTrue(sources(report).contains("Yükseklik düzeltmesi yapılamadı."))
            XCTAssertFalse(sources(report).contains("Copernicus"))
        }
    }

    func testElevationLookupRoundsCoordinatesAndIsCached() async throws {
        let http = RoutedHTTPClient { _ in HTTPResponse(data: Data(#"{"elevation":[55.0]}"#.utf8), statusCode: 200) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("el-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = CachedElevationProvider(base: OpenMeteoElevationProvider(http: http), directory: directory)
        let place = Coordinate(latitude: 36.887654, longitude: 30.703012)

        let first = try await provider.elevation(at: place)
        _ = try await provider.elevation(at: place)
        XCTAssertEqual(first, antalya)
        XCTAssertEqual(http.requests.map(\.absoluteString),
                       ["https://api.open-meteo.com/v1/elevation?latitude=36.89&longitude=30.70"])

        // After a restart it is read from disk.
        let offline = CachedElevationProvider(
            base: OpenMeteoElevationProvider(http: RoutedHTTPClient { _ in throw WeatherError.network }),
            directory: directory)
        let stored = try await offline.elevation(at: place)
        XCTAssertEqual(stored, antalya)

        for body in [#"{"error":true}"#, #"{"elevation":[]}"#, #"{"elevation":[99999]}"#] {
            let broken = OpenMeteoElevationProvider(http: RoutedHTTPClient { _ in
                HTTPResponse(data: Data(body.utf8), statusCode: 200)
            })
            do {
                _ = try await broken.elevation(at: place)
                XCTFail(body)
            } catch {}
        }
    }
}
