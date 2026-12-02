import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// Snow from the ECMWF ensemble through Open-Meteo: its answer read into six-hour windows, and the provider.
final class OpenMeteoECMWFTests: XCTestCase {
    private let run = ForecastRun(referenceTime: F.utc(2026, 12, 2))
    private let now = F.utc(2026, 12, 2, 8)

    private func read(_ data: Data, horizonHours: Int = 24) throws -> EnsembleForecast {
        try OpenMeteoECMWF.forecast(from: data, run: run, requested: F.istanbul, horizonHours: horizonHours, now: now)
    }

    /// An answer in the real format. `values(variable, member, hourIndex)`; nil = null.
    private func answer(members: Int = 51, hours: Int = 24, start: Date = F.utc(2026, 12, 2), offset: Int = 0,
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
        for (name, unit) in OpenMeteoECMWF.units {
            declared[name] = units[name] ?? unit
            for member in 0..<members {
                let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
                hourly[key] = (0..<times.count).map { values(name, member, $0).map { $0 as Any } ?? NSNull() }
                declared[key] = units[name] ?? unit
            }
        }
        let root: [String: Any] = ["latitude": 40.0, "longitude": 41.25, "utc_offset_seconds": offset, "timezone": "GMT",
                                   "elevation": 1924.0, "hourly_units": declared, "hourly": hourly]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    /// Cold and wet: -2 °C, 1 mm of precipitation an hour, all of it snow (0.7 cm of snow are 1 mm of water), 10 cm
    /// on the ground.
    private func snowy(_ name: String, _ member: Int, _ hour: Int) -> Double? {
        switch name {
        case "temperature_2m": return -2
        case "precipitation": return 1
        case "snowfall": return 0.7
        case "snow_depth": return 0.1
        default: return nil
        }
    }

    // MARK: - Reading the answer

    func testTheAnswerIsReadIntoSixHourWindowsWithTheShareThatIsSnow() throws {
        // 1 mm an hour, half of it snow: 0.35 cm of snow an hour are 0.5 mm of water. Snow depth grows 1 cm an hour.
        let forecast = try read(answer { name, _, hour in
            switch name {
            case "temperature_2m": return Double(hour)
            case "precipitation": return 1
            case "snowfall": return 0.35
            case "snow_depth": return Double(hour) / 100
            default: return nil
            }
        })

        XCTAssertEqual(forecast.model, .ecmwfEnsemble)
        XCTAssertEqual(forecast.provenance, .openMeteo)
        XCTAssertEqual(forecast.expectedMembers, 51)
        XCTAssertEqual(forecast.gridSpacingDegrees, 0.25)
        XCTAssertEqual(forecast.horizonHours, 24)
        XCTAssertEqual(forecast.modelElevation, 1924)
        for variable in [ForecastVariable.precipitation, .snowFraction, .snowDepth] {
            XCTAssertEqual(forecast.series[variable]?.count, 4, "\(variable)")
            XCTAssertEqual(forecast.series[variable]?[0].values.count, 51, "\(variable)")
        }
        let rain = try XCTUnwrap(forecast.series[.precipitation]?[1])
        XCTAssertEqual(try XCTUnwrap(rain.values[3]), 6, accuracy: 1e-9)
        XCTAssertEqual(rain.windowStart, F.utc(2026, 12, 2, 6))
        XCTAssertEqual(rain.validTime, F.utc(2026, 12, 2, 12))
        XCTAssertEqual(try XCTUnwrap(forecast.series[.snowFraction]?[1].values[3]), 0.5, accuracy: 1e-9)
        let depth = try XCTUnwrap(forecast.series[.snowDepth]?[1])
        XCTAssertEqual(try XCTUnwrap(depth.values[3]), 0.12, accuracy: 1e-9, "the depth at 12.00, an instant")
        XCTAssertNil(depth.windowStart)
        // The extremes of a window take seven hours, to include its start (like the main model's): the window
        // ending at 12.00 has the hours 06 to 12.
        let temperatureWindow = try XCTUnwrap(forecast.series[.temperature2mMax]?[1])
        XCTAssertEqual(try XCTUnwrap(temperatureWindow.values[3]), 12, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMin]?[1].values[3]), 6, accuracy: 1e-9)
        XCTAssertEqual(temperatureWindow.windowStart, F.utc(2026, 12, 2, 6))
        // Nothing else is delivered, and nothing else is made up.
        let delivered: [ForecastVariable] = [.precipitation, .snowFraction, .snowDepth, .temperature2mMax, .temperature2mMin]
        for variable in ForecastVariable.allCases where !delivered.contains(variable) {
            XCTAssertEqual(forecast.series[variable]?.count, 0, "\(variable)")
        }
    }

    func testTheShareIsNeverMoreThanAllOfItAndADryWindowHasNone() throws {
        // More snow than precipitation (the model's rounding): all of it. Then a dry window with a hair of noise.
        let forecast = try read(answer { name, _, hour in
            switch name {
            case "precipitation": return hour <= 6 ? 1 : (hour == 8 ? -0.03 : 0)
            case "snowfall": return hour <= 6 ? 2 : (hour == 8 ? -0.02 : 0)
            case "snow_depth": return 0.1
            default: return nil
            }
        })
        XCTAssertEqual(forecast.series[.snowFraction]?[0].values[0], 1)
        XCTAssertEqual(forecast.series[.precipitation]?[1].values[0], 0, "-0.03 mm is interpolation noise, not rain")
        XCTAssertEqual(forecast.series[.snowFraction]?[1].values[0], 0)

        // Six hours of -0.1 mm, as the real answer of 2026-12-02 has them (member 19, 13 December): -0.6 mm.
        let stretch = try read(answer { name, member, hour in
            switch name {
            case "precipitation": return 1...6 ~= hour ? -0.1 : 0
            case "snowfall": return 0
            default: return snowy(name, member, hour)
            }
        })
        XCTAssertEqual(stretch.series[.precipitation]?[0].values[0], 0)
        XCTAssertEqual(stretch.series[.snowFraction]?[0].values[0], 0)
    }

    func testTinyNegativeDepthIsZeroButARealNegativeIsRefused() throws {
        let tiny = try read(answer { name, member, hour in name == "snow_depth" ? -0.004 : snowy(name, member, hour) })
        XCTAssertEqual(tiny.series[.snowDepth]?[0].values[0], 0)
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "snow_depth" ? -0.5 : snowy(name, member, hour) }))
    }

    /// A missing hour makes a missing window for that member, never a zero or a shorter window.
    func testAGapMakesAMissingWindowForThatMemberOnly() throws {
        let forecast = try read(answer { name, member, hour in
            name == "precipitation" && member == 7 && hour == 3 ? nil : snowy(name, member, hour)
        })
        for variable in [ForecastVariable.precipitation, .snowFraction, .snowDepth] {
            XCTAssertNil(forecast.series[variable]?[0].values[7], "\(variable)")
            XCTAssertEqual(forecast.series[variable]?[0].values.count, 50, "\(variable)")
            XCTAssertEqual(forecast.series[variable]?[1].values.count, 51, "the next window is whole: \(variable)")
        }
        // The temperature of that member is its own: a gap in the rain doesn't take it away.
        XCTAssertEqual(forecast.series[.temperature2mMax]?[0].values[7], -2)
    }

    func testHoursTheModelDoesNotReachAreNoDataAndAreNotZero() throws {
        // The answer ends after 16 hours (the real one ends after about 14.5 days).
        let forecast = try read(answer(hours: 16, snowy))
        XCTAssertEqual(forecast.series[.precipitation]?[1].values.count, 51)
        XCTAssertEqual(forecast.series[.precipitation]?[2].values.count, 0, "the window ending at 18.00 is not in the answer")
        XCTAssertEqual(forecast.series[.snowDepth]?[2].values.count, 0)
    }

    // MARK: - Refusals

    func testAnAnswerInOtherUnitsOrTimesIsRefused() {
        XCTAssertThrowsError(try read(answer(units: ["snowfall": "mm"], snowy)), "snow in water would be 1.4 times too little")
        XCTAssertThrowsError(try read(answer(units: ["snow_depth": "cm"], snowy)))
        XCTAssertThrowsError(try read(answer(units: ["precipitation": "inch"], snowy)))
        XCTAssertThrowsError(try read(answer(units: ["temperature_2m": "°F"], snowy)))
        XCTAssertThrowsError(try read(answer(offset: 10_800, snowy)), "local times are not read as UTC")
        XCTAssertThrowsError(try read(answer(skipHour: 5, snowy)), "hours must follow each other")
        XCTAssertThrowsError(try read(Data("<html>too many requests</html>".utf8)))
        XCTAssertThrowsError(try read(Data(#"{"error":true,"reason":"Cannot initialize"}"#.utf8)))
    }

    func testImplausibleValuesAreRefused() {
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "precipitation" ? -5 : snowy(name, member, hour) }))
        XCTAssertThrowsError(try read(answer { name, member, hour in name == "snow_depth" ? 20 : snowy(name, member, hour) }),
                             "20 m of snow is a wrong unit")
    }

    func testAnAnswerWithoutTheHoursOfThisRunIsRefused() {
        let earlier = ForecastRun(referenceTime: F.utc(2026, 11, 20))
        XCTAssertThrowsError(try OpenMeteoECMWF.forecast(from: answer(snowy), run: earlier, requested: F.istanbul,
                                                        horizonHours: 24, now: now))
    }

    // MARK: - Request

    func testTheRequestAsksForTheIfsMembersPrecipitationSnowfallAndDepth() {
        let url = OpenMeteoECMWF.url(for: F.istanbul, forecastDays: 16).absoluteString
        XCTAssertTrue(url.hasPrefix("https://ensemble-api.open-meteo.com/v1/ensemble?"), url)
        XCTAssertTrue(url.contains("latitude=41.01&longitude=28.98"), url)
        XCTAssertTrue(url.contains("models=ecmwf_ifs025"))
        XCTAssertTrue(url.contains("forecast_days=16"))
        for name in ["precipitation", "snowfall", "snow_depth"] { XCTAssertTrue(url.contains(name), name) }
        XCTAssertTrue(url.contains("temperature_2m"), "for the comparison with the main model")
        XCTAssertFalse(url.contains("wind") || url.contains("pressure"), "four variables keep it one request, not several")
        XCTAssertTrue(OpenMeteoECMWF.url(for: F.istanbul, forecastDays: 99).absoluteString.contains("forecast_days=16"))
        XCTAssertTrue(OpenMeteoECMWF.url(for: F.istanbul, forecastDays: 0).absoluteString.contains("forecast_days=1"))
    }

    func testPlacesShareTheCellsOfTheQuarterDegreeGrid() {
        // The answer of 2026-12-02 for 39.90 N 41.27 E named the point 40.00 N 41.25 E.
        XCTAssertEqual(OpenMeteoECMWF.gridPoint(for: Coordinate(latitude: 39.90, longitude: 41.27)),
                       Coordinate(latitude: 40.0, longitude: 41.25))
        XCTAssertEqual(OpenMeteoECMWFProvider(http: RoutedHTTPClient { _ in HTTPResponse(data: Data(), statusCode: 200) })
            .gridPoint(for: F.istanbul), Coordinate(latitude: 41.0, longitude: 29.0))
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

    /// Serves the status file and a 16-day answer from 1 December; `statusFile` may change between the two status requests.
    private func server(statusFile: @escaping @Sendable (Int) -> HTTPResponse) -> RoutedHTTPClient {
        let metaCalls = Counter()
        let data = answer(hours: 16 * 24, start: F.utc(2026, 12, 1), snowy)
        return RoutedHTTPClient { url in
            url.path.hasSuffix("meta.json") ? statusFile(metaCalls.next()) : HTTPResponse(data: data, statusCode: 200)
        }
    }

    func testTheRunComesFromTheIfsStatusFile() async throws {
        let http = server { _ in HTTPResponse(data: OpenMeteoFixtures.meta, statusCode: 200) }
        let selection = try await OpenMeteoECMWFProvider(http: http).latestRun(horizonHours: 384, now: now)
        XCTAssertEqual(selection.run.identifier, "2026120106")
        XCTAssertTrue(http.requests.last?.absoluteString.hasSuffix("/data/ecmwf_ifs025/static/meta.json") == true)
    }

    func testTheForecastIsFetchedForTheRunAndCheckedAgainstTheStatusFile() async throws {
        let http = server { _ in HTTPResponse(data: OpenMeteoFixtures.meta, statusCode: 200) }
        let provider = OpenMeteoECMWFProvider(http: http)
        let at = F.utc(2026, 12, 1, 19)
        let selection = try await provider.latestRun(horizonHours: 384, now: at)
        let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: at)

        XCTAssertEqual(forecast.model, .ecmwfEnsemble)
        XCTAssertEqual(forecast.horizonHours, 360, "the model reaches 15 days, not 16")
        XCTAssertEqual(forecast.series[.precipitation]?.count, 60)
        XCTAssertEqual(forecast.series[.precipitation]?.first?.validTime, F.utc(2026, 12, 1, 12))
        XCTAssertEqual(http.requests.map { $0.path },
                       ["/data/ecmwf_ifs025/static/meta.json", "/v1/ensemble", "/data/ecmwf_ifs025/static/meta.json"])
        XCTAssertTrue(http.requests[1].absoluteString.contains("forecast_days=16"))
    }

    func testARunThatChangesBetweenTheRequestsIsNotTrusted() async throws {
        let newer = metaFile(run: 1_796_126_400)
        let http = server { call in HTTPResponse(data: call == 1 ? OpenMeteoFixtures.meta : newer, statusCode: 200) }
        let provider = OpenMeteoECMWFProvider(http: http)
        let at = F.utc(2026, 12, 1, 19)
        let selection = try await provider.latestRun(horizonHours: 384, now: at)
        do {
            _ = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: at)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LongRangeError, .network)
        }
    }

    func testRefusalsOfTheServiceAreTold() async {
        func fetch(_ response: HTTPResponse) async -> LongRangeError? {
            do {
                _ = try await OpenMeteoECMWFProvider(http: RoutedHTTPClient { _ in response }).latestRun(horizonHours: 384, now: now)
                return nil
            } catch { return error as? LongRangeError }
        }
        let limited = await fetch(HTTPResponse(data: Data(), statusCode: 429))
        XCTAssertEqual(limited, .rateLimited)
        let down = await fetch(HTTPResponse(data: Data(), statusCode: 500))
        XCTAssertEqual(down, .network)
    }

    // MARK: - In the analysis

    func testTheEngineCountsSnowyMembersFromTheirOwnPrecipitation() throws {
        // 48 hours of answer: the last window of the day needs the hours up to midnight.
        let cold = EnsembleAnalysisEngine().analyze(try read(answer(hours: 48, snowy)), timeZone: F.istanbulZone, now: now)
        let day = try XCTUnwrap(cold.days.first)
        let snow = try XCTUnwrap(day.snow)
        XCTAssertEqual(snow.probability, 100)
        XCTAssertEqual(snow.validMembers, 51)
        XCTAssertEqual(try XCTUnwrap(snow.depth).median, 0.1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(snow.precipitationMedian), snow.fall.median, accuracy: 1e-9, "all of it is snow")
        XCTAssertEqual(try XCTUnwrap(day.maximumTemperature).median, -2, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(day.minimumTemperature).median, -2, accuracy: 1e-9)

        // The same precipitation as rain: no snow, and the report still has the day.
        let mild = EnsembleAnalysisEngine().analyze(
            try read(answer(hours: 48) { name, member, hour in name == "snowfall" ? 0 : snowy(name, member, hour) }),
            timeZone: F.istanbulZone, now: now)
        XCTAssertEqual(try XCTUnwrap(mild.days.first?.snow).probability, 0)
        XCTAssertEqual(try XCTUnwrap(mild.days.first?.precipitation).wetProbability, 100)
    }
}
