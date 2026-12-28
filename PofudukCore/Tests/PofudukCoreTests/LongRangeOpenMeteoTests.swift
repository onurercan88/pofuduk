import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// Open-Meteo's ensemble API as the backup source: its answer read into our six-hour windows.
final class OpenMeteoEnsembleTests: XCTestCase {
    private let run = ForecastRun(referenceTime: F.utc(2026, 12, 1))
    private let now = F.utc(2026, 12, 1, 2)

    private func read(_ data: Data, run: ForecastRun? = nil, horizonHours: Int = 24) throws -> EnsembleForecast {
        try OpenMeteoEnsemble.forecast(from: data, run: run ?? self.run, requested: F.istanbul,
                                       horizonHours: horizonHours, now: now)
    }

    /// An answer in the real format. `values(variable, member, hourIndex)`; nil = null.
    private func answer(members: Int = 31, hours: Int = 24, start: Date = F.utc(2026, 12, 1), offset: Int = 0,
                        units: [String: String] = [:], skipHour: Int? = nil,
                        _ values: (String, Int, Int) -> Double?) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var times = (0..<hours).map { formatter.string(from: start.addingTimeInterval(Double($0) * 3600)) }
        if let skipHour { times.remove(at: skipHour) }
        var hourly: [String: Any] = ["time": times]
        var declared: [String: Any] = ["time": "iso8601"]
        for (name, unit) in OpenMeteoEnsemble.units {
            declared[name] = units[name] ?? unit
            for member in 0..<members {
                let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
                hourly[key] = (0..<times.count).map { values(name, member, $0).map { $0 as Any } ?? NSNull() }
                declared[key] = units[name] ?? unit
            }
        }
        let root: [String: Any] = ["latitude": 41.0, "longitude": 29.0, "utc_offset_seconds": offset, "timezone": "GMT",
                                   "elevation": 36.0, "hourly_units": declared, "hourly": hourly]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    /// Plain weather: 10 degrees, 50 % humidity, 1015 hPa, a light breeze, no rain.
    private func calm(_ name: String, _ member: Int, _ hour: Int) -> Double? {
        switch name {
        case "temperature_2m": return 10
        case "precipitation": return 0
        case "wind_speed_10m": return 18
        case "wind_direction_10m": return 270
        case "relative_humidity_2m": return 50
        case "pressure_msl": return 1015
        default: return nil
        }
    }

    // MARK: - A real answer

    func testARealAnswerIsReadIntoSixHourWindows() throws {
        let forecast = try read(OpenMeteoFixtures.realExcerpt)

        XCTAssertEqual(forecast.provenance, .openMeteo)
        XCTAssertEqual(forecast.model, .gfsEnsemble)
        XCTAssertEqual(forecast.gridPoint, Coordinate(latitude: 41, longitude: 29))
        XCTAssertEqual(forecast.modelElevation, 36)
        XCTAssertEqual(forecast.expectedMembers, 31)
        XCTAssertEqual(forecast.horizonHours, 24)
        for variable in ForecastVariable.allCases where !OpenMeteoEnsemble.unavailable.contains(variable) {
            XCTAssertEqual(forecast.series[variable]?.count, 4, "\(variable)")
            XCTAssertEqual(forecast.series[variable]?[0].values.count, 4, "control and three members: \(variable)")
        }
        // The window of the fourth step ends on 2 December 00.00, which the answer doesn't reach.
        XCTAssertEqual(forecast.series[.precipitation]?[3].values.count, 0)
        XCTAssertEqual(forecast.series[.temperature2m]?[3].values.count, 0)
        // What this source doesn't give stays empty.
        for variable in OpenMeteoEnsemble.unavailable { XCTAssertEqual(forecast.series[variable]?.count, 0, "\(variable)") }

        // Expected values come straight from the answer's own arrays.
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: OpenMeteoFixtures.realExcerpt) as? [String: Any])
        let hourly = try XCTUnwrap(root["hourly"] as? [String: Any])
        func array(_ key: String) throws -> [Double] {
            try XCTUnwrap((hourly[key] as? [Any])?.compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) })
        }
        let rain = try array("precipitation_member02")
        XCTAssertEqual(try XCTUnwrap(forecast.series[.precipitation]?[1].values[2]), rain[7...12].reduce(0, +), accuracy: 1e-9,
                       "the hours 07 to 12 make the window ending at 12.00")
        let temperature = try array("temperature_2m")
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMax]?[1].values[0]), temperature[6...12].max()!, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMin]?[1].values[0]), temperature[6...12].min()!, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2m]?[2].values[0]), temperature[18], accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.seaLevelPressure]?[0].values[3]), try array("pressure_msl_member03")[6], accuracy: 1e-9)
        // Wind: 32 km/h from 36 degrees at 18.00 is 8.9 m/s towards the south-west.
        let speed = try array("wind_speed_10m")[18] / 3.6, direction = try array("wind_direction_10m")[18] * .pi / 180
        XCTAssertEqual(try XCTUnwrap(forecast.series[.windU10m]?[2].values[0]), -speed * sin(direction), accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.windV10m]?[2].values[0]), -speed * cos(direction), accuracy: 1e-9)
    }

    // MARK: - Conversions

    func testWindComesFromADirectionAndBlowsTheOtherWay() throws {
        // 36 km/h is 10 m/s.
        func components(direction: Double) throws -> (u: Double, v: Double) {
            let forecast = try read(answer { name, member, hour in
                switch name {
                case "wind_speed_10m": return 36
                case "wind_direction_10m": return direction
                default: return calm(name, member, hour)
                }
            })
            return (try XCTUnwrap(forecast.series[.windU10m]?[0].values[0]), try XCTUnwrap(forecast.series[.windV10m]?[0].values[0]))
        }
        let north = try components(direction: 0)
        XCTAssertEqual(north.u, 0, accuracy: 1e-9)
        XCTAssertEqual(north.v, -10, accuracy: 1e-9, "from the north: towards the south")
        let east = try components(direction: 90)
        XCTAssertEqual(east.u, -10, accuracy: 1e-9)
        XCTAssertEqual(east.v, 0, accuracy: 1e-9)
        let southWest = try components(direction: 225)
        XCTAssertEqual(southWest.u, 10 / 2.0.squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(southWest.v, 10 / 2.0.squareRoot(), accuracy: 1e-9)
    }

    func testRainIsSummedAndTemperaturesTakeTheWindowExtremes() throws {
        let forecast = try read(answer { name, _, hour in
            switch name {
            case "precipitation": return 0.5
            case "temperature_2m": return Double(hour)
            default: return calm(name, 0, hour)
            }
        })
        XCTAssertEqual(try XCTUnwrap(forecast.series[.precipitation]?[0].values[4]), 3, accuracy: 1e-9)
        XCTAssertEqual(forecast.series[.precipitation]?[0].windowStart, F.utc(2026, 12, 1))
        XCTAssertEqual(forecast.series[.precipitation]?[0].validTime, F.utc(2026, 12, 1, 6))
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMax]?[0].values[0]), 6)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMin]?[0].values[0]), 0)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2m]?[1].values[0]), 12)
        XCTAssertNil(forecast.series[.temperature2m]?[1].windowStart)
    }

    func testHumidityIsCappedAtOneHundred() throws {
        let forecast = try read(answer { name, _, hour in name == "relative_humidity_2m" ? 100.4 : calm(name, 0, hour) })
        XCTAssertEqual(forecast.series[.relativeHumidity2m]?[0].values[0], 100)
    }

    /// A missing hour makes a missing value for that member, never a zero or a shorter window.
    func testAGapMakesAMissingValueForThatMemberOnly() throws {
        let forecast = try read(answer { name, member, hour in
            name == "precipitation" && member == 7 && hour == 3 ? nil : calm(name, member, hour)
        })
        let rain = try XCTUnwrap(forecast.series[.precipitation]?[0])
        XCTAssertNil(rain.values[7])
        XCTAssertEqual(rain.values.count, 30)
        XCTAssertEqual(forecast.series[.precipitation]?[1].values.count, 31, "the next window is whole")
    }

    // MARK: - Refusals

    func testAnAnswerInOtherUnitsOrTimesIsRefused() {
        XCTAssertThrowsError(try read(answer(units: ["wind_speed_10m": "m/s"], calm)))
        XCTAssertThrowsError(try read(answer(units: ["precipitation": "inch"], calm)))
        XCTAssertThrowsError(try read(answer(offset: 10_800, calm)), "local times are not read as UTC")
        XCTAssertThrowsError(try read(answer(skipHour: 5, calm)), "hours must follow each other")
        XCTAssertThrowsError(try read(Data("<html>too many requests</html>".utf8)))
        XCTAssertThrowsError(try read(Data(#"{"error":true,"reason":"Cannot initialize"}"#.utf8)))
    }

    func testImplausibleValuesAreRefused() {
        // Pascal instead of hectopascal.
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "pressure_msl" ? 101_300 : calm(name, member, hour) }))
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "temperature_2m" ? 300 : calm(name, member, hour) }))
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "precipitation" ? -5 : calm(name, member, hour) }))
    }

    func testAnAnswerWithoutTheHoursOfThisRunIsRefused() {
        let earlier = ForecastRun(referenceTime: F.utc(2026, 11, 20))
        XCTAssertThrowsError(try read(answer(calm), run: earlier))
    }

    /// Real answers of 2026-12-02 had windows of -0.03 mm: the interpolation dips below zero next to a peak. That is
    /// no wrong unit, and it used to make the whole report unreadable.
    func testATinyNegativeSumFromInterpolationIsDryNotRefused() throws {
        let forecast = try read(answer { name, member, hour in
            name == "precipitation" ? (hour == 4 ? -0.03 : 0) : calm(name, member, hour)
        })
        XCTAssertEqual(forecast.series[.precipitation]?[0].values[0], 0)
        XCTAssertEqual(forecast.series[.precipitation]?[0].values.count, 31)
        // Six hours of -0.1 mm, as the other model's answer has them, are -0.6 mm: still noise.
        let stretch = try read(answer { name, member, hour in
            name == "precipitation" ? (1...6 ~= hour ? -0.1 : 0) : calm(name, member, hour)
        })
        XCTAssertEqual(stretch.series[.precipitation]?[0].values[0], 0)
    }

    // MARK: - Request

    func testTheRequestAsksForTheNeededVariablesAndLeavesSnowOut() throws {
        let url = OpenMeteoEnsemble.url(for: F.istanbul, forecastDays: 17).absoluteString
        XCTAssertTrue(url.hasPrefix("https://ensemble-api.open-meteo.com/v1/ensemble?"), url)
        XCTAssertTrue(url.contains("latitude=41.01&longitude=28.98"), "two decimals of a degree: about a kilometre")
        XCTAssertTrue(url.contains("models=ncep_gefs05"))
        XCTAssertTrue(url.contains("forecast_days=17"))
        for name in ["temperature_2m", "precipitation", "wind_speed_10m", "wind_direction_10m", "relative_humidity_2m", "pressure_msl"] {
            XCTAssertTrue(url.contains(name), name)
        }
        XCTAssertFalse(url.contains("snow"))
        XCTAssertEqual(OpenMeteoEnsemble.url(for: F.istanbul, forecastDays: 99).absoluteString.contains("forecast_days=35"), true)

        let noon = ForecastRun(referenceTime: F.utc(2026, 12, 1, 12))
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: noon, horizonHours: 384, now: F.utc(2026, 12, 1, 19)), 17)
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: noon, horizonHours: 24, now: F.utc(2026, 12, 1, 19)), 2)
    }

    // MARK: - The provider

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
    }

    private func metaFile(run seconds: Int) -> Data {
        Data(String(decoding: OpenMeteoFixtures.meta, as: UTF8.self)
            .replacingOccurrences(of: "1796104800", with: String(seconds)).utf8)
    }

    /// Serves the status file and a 17-day answer; `statusFile` may change between the two status requests.
    private func server(statusFile: @escaping @Sendable (Int) -> HTTPResponse) -> RoutedHTTPClient {
        let metaCalls = Counter()
        let data = answer(hours: 17 * 24, calm)
        return RoutedHTTPClient { url in
            url.path.hasSuffix("meta.json") ? statusFile(metaCalls.next()) : HTTPResponse(data: data, statusCode: 200)
        }
    }

    func testTheRunComesFromTheModelsStatusFile() async throws {
        let http = server { _ in HTTPResponse(data: OpenMeteoFixtures.meta, statusCode: 200) }
        let selection = try await OpenMeteoEnsembleProvider(http: http).latestRun(horizonHours: 384, now: now)
        XCTAssertEqual(selection.run.identifier, "2026120106")
        XCTAssertTrue(http.requests.last?.absoluteString.hasSuffix("/data/ncep_gefs05/static/meta.json") == true)
    }

    func testAnUnreadableOrOddStatusFileIsRefused() async {
        func latest(_ response: HTTPResponse) async -> LongRangeError? {
            do {
                _ = try await OpenMeteoEnsembleProvider(http: RoutedHTTPClient { _ in response }).latestRun(horizonHours: 384, now: now)
                return nil
            } catch { return error as? LongRangeError }
        }
        let html = await latest(HTTPResponse(data: Data("<html></html>".utf8), statusCode: 200))
        XCTAssertEqual(html, .invalidData("unreadable status file"))
        // A run that doesn't start on a six-hour mark is not one of ours.
        let odd = await latest(HTTPResponse(data: metaFile(run: 1_796_104_801), statusCode: 200))
        XCTAssertEqual(odd, .invalidData("unreadable status file"))
        let limited = await latest(HTTPResponse(data: Data(), statusCode: 429))
        XCTAssertEqual(limited, .rateLimited)
        let down = await latest(HTTPResponse(data: Data(), statusCode: 500))
        XCTAssertEqual(down, .network)
    }

    func testTheForecastIsFetchedForTheRunAndCheckedAgainstTheStatusFile() async throws {
        let http = server { _ in HTTPResponse(data: OpenMeteoFixtures.meta, statusCode: 200) }
        let provider = OpenMeteoEnsembleProvider(http: http)
        let selection = try await provider.latestRun(horizonHours: 384, now: F.utc(2026, 12, 1, 19))
        let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: F.utc(2026, 12, 1, 19))

        XCTAssertEqual(forecast.provenance, .openMeteo)
        XCTAssertEqual(forecast.run.identifier, "2026120106")
        XCTAssertEqual(forecast.series[.precipitation]?.count, 64)
        XCTAssertEqual(forecast.series[.precipitation]?.first?.validTime, F.utc(2026, 12, 1, 12), "six hours after the run")
        let paths = http.requests.map { $0.path }
        XCTAssertEqual(paths, ["/data/ncep_gefs05/static/meta.json", "/v1/ensemble", "/data/ncep_gefs05/static/meta.json"],
                       "status (which run), answer, status again (still the same run?)")
        XCTAssertTrue(http.requests[1].absoluteString.contains("forecast_days=17"))
    }

    func testARunThatChangesBetweenTheRequestsIsNotTrusted() async throws {
        // The first status request says 06.00, the later one 12.00: the answer may belong to the newer run.
        let newer = metaFile(run: 1_796_126_400)
        let http = server { call in
            HTTPResponse(data: call == 1 ? OpenMeteoFixtures.meta : newer, statusCode: 200)
        }
        let provider = OpenMeteoEnsembleProvider(http: http)
        let selection = try await provider.latestRun(horizonHours: 384, now: F.utc(2026, 12, 1, 19))
        do {
            _ = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: F.utc(2026, 12, 1, 19))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .network)
        }
    }

    // MARK: - In the report

    /// Sixteen days of plain weather for the whole ensemble.
    private func sixteenDays() throws -> EnsembleForecast {
        try read(answer(hours: 17 * 24) { name, member, hour in
            name == "precipitation" ? (hour % 24 < 6 ? 0.5 : 0) : calm(name, member, hour)
        }, horizonHours: 384)
    }

    func testTheAnalysisTakesTheBackupDataWithoutInventingGaps() throws {
        let forecast = try sixteenDays()
        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: now)

        XCTAssertEqual(report.provenance, .openMeteo)
        XCTAssertEqual(report.attribution, OpenMeteoEnsemble.attribution)
        XCTAssertTrue(report.incompleteMembers.isEmpty)
        XCTAssertTrue(report.missingMembers.isEmpty)
        XCTAssertGreaterThanOrEqual(report.days.count, 15)
        XCTAssertTrue(report.days.allSatisfy { $0.missingMembers.isEmpty })
        let day = try XCTUnwrap(report.days.dropFirst().first)
        XCTAssertEqual(try XCTUnwrap(day.windSpeed).median, 5, accuracy: 1e-9, "18 km/h")
        XCTAssertEqual(try XCTUnwrap(day.windFromDegrees), 270, accuracy: 0.01)
        XCTAssertNotNil(day.humidity)
        XCTAssertNotNil(day.pressure)
        XCTAssertNil(day.snow, "no snow from this source")
        XCTAssertNil(day.temperature850, "no air mass from this source")
    }

    /// The app's own sources with a place abroad: the published files answer 404 for its cell.
    func testAPlaceAbroadIsReportedFromTheBackupAndKeptForOffline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = try PublishedForecast.encoder.encode(PublishedManifest(
            schema: PublishedForecast.schema, model: .gfsEnsemble, run: "2026113018", publishedAt: F.utc(2026, 12, 1, 5),
            horizonHours: 384, region: .turkey, cells: 600,
            failedRequests: 0, attribution: "NOAA"))
        let data = answer(hours: 17 * 24, calm)
        let http = RoutedHTTPClient { url in
            if url.path.hasSuffix("manifest.json") { return HTTPResponse(data: manifest, statusCode: 200) }
            if url.path.hasSuffix("meta.json") { return HTTPResponse(data: OpenMeteoFixtures.meta, statusCode: 200) }
            return url.path.hasSuffix("ensemble") ? HTTPResponse(data: data, statusCode: 200) : HTTPResponse(data: Data(), statusCode: 404)
        }
        let abroad = try XCTUnwrap(WorldCities.search("Londra", in: .europe).first).place
        let now = F.utc(2026, 12, 1, 19)
        func service() -> LongRangeForecastService {
            LongRangeForecastService(
                repository: CachedEnsembleForecastRepository(provider: PublishedEnsembleProvider(http: http), directory: directory),
                elevations: CachedElevationProvider(base: OpenMeteoElevationProvider(http: http), directory: directory),
                backup: CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http),
                                                         directory: directory.appendingPathComponent("open-meteo")),
                now: { now })
        }

        let analysis = try await service().analysis(for: abroad)
        XCTAssertGreaterThanOrEqual(analysis.days.count, 15)
        XCTAssertEqual(analysis.report.run.identifier, "2026120106")
        let sources = try XCTUnwrap(analysis.summary.section(.sources)).text
        XCTAssertTrue(sources.contains(OpenMeteoEnsemble.attribution), sources)
        XCTAssertFalse(sources.contains("NOAA bu uygulamayı onaylamaz"), "nothing of the published files is in it: \(sources)")
        XCTAssertFalse(http.requests.contains { $0.path.contains("elevation") }, "its temperatures are already corrected")
        XCTAssertTrue(http.requests.contains { $0.absoluteString.contains("latitude=51.51&longitude=-0.13") })

        // Opened again: the copy on the phone, only the runs are checked.
        let downloads = { http.requests.filter { $0.path.hasSuffix("ensemble") }.count }
        XCTAssertEqual(downloads(), 1)
        _ = try await service().analysis(for: abroad)
        XCTAssertEqual(downloads(), 1)
        // And without a connection.
        http.route = { _ in throw WeatherError.network }
        let offline = try await service().analysis(for: abroad)
        XCTAssertTrue(offline.report.isCachedFallback)
        XCTAssertEqual(offline.days, analysis.days)
    }

    func testTheReportSaysWhereTheNumbersCameFromAndWhatIsMissing() throws {
        let report = EnsembleAnalysisEngine().analyze(try sixteenDays(), timeZone: F.istanbulZone, now: now)
        let summary = LongRangeWeatherSummaryEngine().summarize(report, placeName: "İstanbul")
        let reliability = try XCTUnwrap(summary.section(.reliability)).text
        let sources = try XCTUnwrap(summary.section(.sources)).text

        XCTAssertFalse(reliability.contains("yedek"), "Open-Meteo is the source in use, not a stand-in: \(reliability)")
        XCTAssertTrue(reliability.contains("Bu raporda henüz kar bilgisi yok."), reliability)
        XCTAssertTrue(sources.contains("Open-Meteo.com (CC BY 4.0)"), sources)
        XCTAssertTrue(sources.contains("Open-Meteo'nun yükseklik düzeltmesiyle"), sources)
        XCTAssertFalse(sources.contains("Yükseklik düzeltmesi yapılamadı"), "it was made, by the source")
        XCTAssertFalse(summary.sections.flatMap(\.sentences).contains { $0.contains("hava kütlesi") }, "no 850 hPa data")
        XCTAssertNotNil(summary.section(.wind))
    }
}
