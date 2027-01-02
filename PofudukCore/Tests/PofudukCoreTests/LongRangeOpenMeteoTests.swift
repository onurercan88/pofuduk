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

    /// An answer in the real format. `values(variable, member, hourIndex)`; nil = null. The cloud cover is only in it
    /// when asked for.
    private func answer(members: Int = 31, hours: Int = 24, start: Date = F.utc(2026, 12, 1), offset: Int = 0,
                        units: [String: String] = [:], skipHour: Int? = nil, clouds: Bool = false,
                        _ values: (String, Int, Int) -> Double?) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var times = (0..<hours).map { formatter.string(from: start.addingTimeInterval(Double($0) * 3600)) }
        if let skipHour { times.remove(at: skipHour) }
        var hourly: [String: Any] = ["time": times]
        var declared: [String: Any] = ["time": "iso8601"]
        for (name, unit) in OpenMeteoEnsemble.units + (clouds ? OpenMeteoEnsemble.extraUnits : []) {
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
            XCTAssertEqual(forecast.series[variable]?[0].values.count, variable == .cloudCover ? 0 : 4,
                           "control and three members, and an answer from before the clouds: \(variable)")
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

    // MARK: - Cloud cover, an extra

    func testCloudCoverIsTheMeanOfTheSixHours() throws {
        let forecast = try read(answer(clouds: true) { name, member, hour in
            guard name == "cloud_cover" else { return calm(name, member, hour) }
            if member == 1 { return 101 }
            if member == 2 { return -0.5 }
            if member == 3 && hour == 9 { return nil }
            return Double(hour)
        })
        let clouds = try XCTUnwrap(forecast.series[.cloudCover])
        XCTAssertEqual(clouds.count, 4)
        XCTAssertEqual(clouds[0].windowStart, F.utc(2026, 12, 1))
        XCTAssertEqual(clouds[0].validTime, F.utc(2026, 12, 1, 6))
        XCTAssertEqual(try XCTUnwrap(clouds[0].values[0]), 3.5, accuracy: 1e-9, "the hours 01 to 06")
        XCTAssertEqual(try XCTUnwrap(clouds[1].values[0]), 9.5, accuracy: 1e-9)
        XCTAssertEqual(clouds[0].values[1], 100)
        XCTAssertEqual(clouds[0].values[2], 0)
        XCTAssertNotNil(clouds[0].values[3])
        XCTAssertNil(clouds[1].values[3], "an hour is missing")
    }

    /// Without clouds, in another unit or with holes: the same report as ever, whole and of the same length.
    func testAnAnswerWithoutUsableCloudsIsReadAsBefore() throws {
        func read(_ data: Data) throws -> EnsembleForecast {
            try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384, lastHour: 462, now: morning)
        }
        func answer(units: [String: String] = [:], clouds: Bool = true, _ cover: @escaping (Int, Int) -> Double?) -> Data {
            self.answer(hours: 19 * 24, start: F.utc(2026, 12, 30), units: units, clouds: clouds) { name, member, hour in
                name == "cloud_cover" ? cover(member, hour) : calm(name, member, hour)
            }
        }
        func report(_ forecast: EnsembleForecast) -> EnsembleReport {
            EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning)
        }
        let without = try read(answer(clouds: false) { _, _ in nil })
        XCTAssertEqual(without.horizonHours, 462)
        XCTAssertTrue(report(without).days.allSatisfy { $0.cloudCover == nil })
        XCTAssertEqual(try read(answer(units: ["cloud_cover": "okta"]) { _, _ in 4 }), without, "another unit is no reason to refuse the rest")
        XCTAssertEqual(try read(answer { _, _ in nil }), without)

        // Nothing after 400 h, and one member with a hole before it.
        let end = position(400), hole = position(100)
        let holes = try read(answer { member, hour in hour > end || (member == 5 && hour == hole) ? nil : 80 })
        XCTAssertEqual(holes.horizonHours, 462)
        XCTAssertEqual(holes.series[.cloudCover]?.count, holes.series[.precipitation]?.count)
        for (variable, steps) in without.series where variable != .cloudCover { XCTAssertEqual(holes.series[variable], steps, "\(variable)") }
        var made = report(holes)
        XCTAssertEqual(made.days.first { $0.dayNumber == 2 }?.cloudCover?.median, 80)
        XCTAssertTrue(made.days.contains { $0.cloudCover?.count == 30 })
        XCTAssertNil(made.days.last?.cloudCover)
        XCTAssertTrue(made.incompleteMembers.isEmpty && made.missingMembers.isEmpty)
        for index in made.days.indices { made.days[index].cloudCover = nil }
        XCTAssertEqual(made, report(without))
    }

    /// At the join the cloud cover of another run stays at the same hours as its temperature.
    func testTheCloudCoverOfTheJoinIsThatOfTheDeliveredHours() throws {
        let foreign = Set(Array(385...389) + Array(391...395)).map(position)
        let data = answer(hours: 19 * 24, start: F.utc(2026, 12, 30), clouds: true) { name, member, hour in
            name == "cloud_cover" ? (foreign.contains(hour) ? 100 : 10) : calm(name, member, hour)
        }
        let forecast = try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384,
                                                      lastHour: 462, now: morning)
        let day = try XCTUnwrap(EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning).days.last)
        XCTAssertEqual(day.dayNumber, 16)
        XCTAssertEqual(try XCTUnwrap(day.cloudCover).maximum, 10, accuracy: 1e-9)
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
        for name in ["temperature_2m", "precipitation", "wind_speed_10m", "wind_direction_10m", "relative_humidity_2m", "pressure_msl",
                     "cloud_cover"] {
            XCTAssertTrue(url.contains(name), name)
        }
        XCTAssertFalse(url.contains("snow"))
        XCTAssertEqual(OpenMeteoEnsemble.url(for: F.istanbul, forecastDays: 99).absoluteString.contains("forecast_days=35"), true)

        let noon = ForecastRun(referenceTime: F.utc(2026, 12, 1, 12))
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: noon, horizonHours: 384, now: F.utc(2026, 12, 1, 19)), 17)
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: noon, horizonHours: 24, now: F.utc(2026, 12, 1, 19)), 2)
        // The last window of a run of 00:00 ends at 00:00: that hour belongs to one more day.
        let midnight = ForecastRun(referenceTime: F.utc(2026, 12, 1))
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: midnight, horizonHours: 384, now: F.utc(2026, 12, 1, 8)), 17)
        XCTAssertEqual(OpenMeteoEnsemble.forecastDays(run: midnight, horizonHours: 180, now: F.utc(2026, 12, 1, 8)), 8)
    }

    // MARK: - The provider

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
    }

    /// - Parameter hours: how far the data reach after the run (the end itself excluded): 387 in the real file of a run
    ///   that ends at 384 h.
    private func metaFile(run seconds: Int, dataEndAfter hours: Int = 387) -> Data {
        Data(String(decoding: OpenMeteoFixtures.meta, as: UTF8.self)
            .replacingOccurrences(of: "1796104800", with: String(seconds))
            .replacingOccurrences(of: "1797498000", with: String(seconds + hours * 3600)).utf8)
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

    // MARK: - The run of 00:00 beyond 384 hours

    /// The morning of 2026-12-30: the status file names the 00:00 run of the 29th again, with its data up to 35 days.
    private let yesterday = ForecastRun(referenceTime: F.utc(2026, 12, 29))
    private let morning = F.utc(2026, 12, 30, 6)

    /// Requests of that morning. The answer starts today at 00:00 UTC and has as many days as were asked for.
    private func morningServer(status: @escaping @Sendable (Int) -> Data,
                               _ values: @escaping @Sendable (String, Int, Int) -> Double?) -> RoutedHTTPClient {
        let calls = Counter()
        return RoutedHTTPClient { [self] url in
            if url.path.hasSuffix("meta.json") { return HTTPResponse(data: status(calls.next()), statusCode: 200) }
            let days = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "forecast_days" }?.value.flatMap(Int.init) ?? 0
            return HTTPResponse(data: answer(hours: days * 24, start: F.utc(2026, 12, 30), values), statusCode: 200)
        }
    }

    /// Hour of yesterday's run → position in an answer that starts today.
    private func position(_ hour: Int) -> Int { hour - 24 }

    func testOnlyAMidnightRunWithLaterDataGoesOn() {
        func last(_ run: Date, _ hours: Int?) -> Int? {
            OpenMeteoEnsemble.lastHour(run: ForecastRun(referenceTime: run),
                                       dataEnd: hours.map { run.addingTimeInterval(Double($0) * 3600) })
        }
        let midnight = F.utc(2026, 12, 29)
        XCTAssertEqual(last(midnight, 843), 462, "three days of age and one more window, not all 35 days")
        XCTAssertNil(last(midnight, 387), "the first delivery ends at 384 hours: what follows is an older run's")
        XCTAssertEqual(last(midnight, 391), 390)
        XCTAssertEqual(last(midnight, 396), 390, "the end itself is not covered")
        XCTAssertNil(last(midnight, nil))
        for hour in [6, 12, 18] {
            XCTAssertNil(last(F.utc(2026, 12, 29, hour), 387))
            XCTAssertNil(last(F.utc(2026, 12, 29, hour), 843), "these runs end at 384 hours, whatever the file says")
        }
    }

    func testYesterdaysMidnightRunGivesTheSixteenthDayInTheMorning() async throws {
        let status = metaFile(run: 1_798_502_400, dataEndAfter: 843)
        let http = morningServer(status: { _ in status }, calm)
        let provider = OpenMeteoEnsembleProvider(http: http)
        let selection = try await provider.latestRun(horizonHours: 384, now: morning)
        XCTAssertEqual(selection.run, yesterday)
        XCTAssertEqual(selection.lastHour, 462)
        let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: morning)
        XCTAssertTrue(http.requests[1].absoluteString.contains("forecast_days=19"), http.requests[1].absoluteString)
        XCTAssertEqual(forecast.horizonHours, 462)
        XCTAssertEqual(forecast.selection, selection)

        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning)
        let last = try XCTUnwrap(report.days.last)
        XCTAssertEqual(last.dayNumber, 16, "never a 17th day, although the data go on")
        XCTAssertEqual(last.date, F.utc(2027, 1, 13, 21), "14 January in Istanbul")
        XCTAssertFalse(last.isPartial)
        XCTAssertEqual(last.windowCount, 4)
        XCTAssertEqual(last.maximumTemperature?.count, 31)
        XCTAssertEqual(last.precipitation?.validMembers, 31)
        let row = try XCTUnwrap(DayOutlookEngine().daysAfterTomorrow(in: nil, goingOnWith: report, now: morning))
        XCTAssertEqual(row.title, "1 – 14 Ocak")
        // The answer starts today: yesterday's windows aren't in it, and nobody misses them.
        XCTAssertEqual(forecast.series[.precipitation]?[0].values.count, 0)
        XCTAssertEqual(report.incompleteMembers, [])
        XCTAssertEqual(report.missingMembers, [])

        // A shorter question stays short.
        let short = try await provider.latestRun(horizonHours: 240, now: morning)
        XCTAssertNil(short.lastHour)
    }

    /// Whatever the place and however old the run (three days at most): day 16 is whole and the last one.
    func testTheSixteenthDayIsWholeInEveryTimeZone() throws {
        let data = answer(hours: 19 * 24, start: F.utc(2026, 12, 30), calm)
        let forecast = try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384,
                                                      lastHour: 462, now: morning)
        for name in ["Pacific/Honolulu", "America/Los_Angeles", "America/New_York", "Europe/Istanbul", "Asia/Kolkata",
                     "Asia/Tokyo", "Pacific/Auckland"] {
            let zone = try XCTUnwrap(TimeZone(identifier: name))
            for age in [28, 33, 41, 52, 63, 72] {
                let now = yesterday.referenceTime.addingTimeInterval(Double(age) * 3600)
                let days = EnsembleAnalysisEngine().analyze(forecast, timeZone: zone, now: now).days
                XCTAssertEqual(days.last?.dayNumber, 16, "\(name), \(age) h")
                XCTAssertEqual(days.last?.isPartial, false, "\(name), \(age) h")
            }
        }
    }

    func testTheOtherRunsKeepTheirLimit() async throws {
        // The run of 06:00: the answer goes on (with an older run's hours), the report doesn't.
        let status = metaFile(run: 1_798_502_400 + 6 * 3600)
        let http = morningServer(status: { _ in status }, calm)
        let provider = OpenMeteoEnsembleProvider(http: http)
        let selection = try await provider.latestRun(horizonHours: 384, now: morning)
        XCTAssertNil(selection.lastHour)
        let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: morning)
        XCTAssertTrue(http.requests[1].absoluteString.contains("forecast_days=16"), http.requests[1].absoluteString)
        XCTAssertEqual(forecast.horizonHours, 384)
        XCTAssertEqual(forecast.series[.precipitation]?.count, 64)
        // It ends on 14 January at 06:00 UTC: one window of the 16th day in Istanbul, none of it in New York.
        let here = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning)
        XCTAssertEqual(here.days.last?.dayNumber, 16)
        XCTAssertEqual(here.days.last?.isPartial, true)
        XCTAssertEqual(DayOutlookEngine().daysAfterTomorrow(in: nil, goingOnWith: here, now: morning)?.title, "1 – 13 Ocak")
        // In the east the day began earlier, but it isn't over there either.
        let tokyo = EnsembleAnalysisEngine().analyze(forecast, timeZone: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo")), now: morning)
        XCTAssertEqual(tokyo.days.last?.isPartial, true)
        let newYork = EnsembleAnalysisEngine().analyze(forecast, timeZone: try XCTUnwrap(TimeZone(identifier: "America/New_York")), now: morning)
        XCTAssertEqual(newYork.days.last?.dayNumber, 15)
    }

    /// At 387 and 393 h another run's temperatures stay, and the hours around them are interpolated with those.
    func testTheJoinOfTheDeliveriesMakesNoExtremes() throws {
        let foreign = Set(Array(385...389) + Array(391...395)).map(position)
        func reading(_ special: [Int: Double] = [:]) throws -> EnsembleForecast {
            let data = answer(hours: 19 * 24, start: F.utc(2026, 12, 30)) { name, member, hour in
                if name == "precipitation" { return 0.5 }
                guard name == "temperature_2m" else { return calm(name, member, hour) }
                return special[hour] ?? (foreign.contains(hour) ? (member % 2 == 0 ? 25 : -10) : 10)
            }
            return try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384,
                                                  lastHour: 462, now: morning)
        }
        func lastDay(_ forecast: EnsembleForecast) throws -> EnsembleDay {
            try XCTUnwrap(EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning).days.last)
        }
        let day = try lastDay(try reading())
        XCTAssertEqual(day.dayNumber, 16)
        XCTAssertEqual(day.maximumTemperature?.p90, 10)
        XCTAssertEqual(day.minimumTemperature?.p10, 10)
        XCTAssertEqual(day.precipitation?.amount.median, 12, "the rain of all 24 hours")
        // What the second delivery brought itself counts: 390 and 396 h, and from there every hour.
        XCTAssertEqual(try lastDay(try reading([position(390): 3])).minimumTemperature?.median, 3)
        XCTAssertEqual(try lastDay(try reading([position(396): 14])).maximumTemperature?.median, 14)
        XCTAssertEqual(try lastDay(try reading([position(399): 15])).maximumTemperature?.median, 15)
        // 384 h is the end of the first delivery: part of its own window only.
        let warm = try reading([position(384): 20])
        XCTAssertEqual(try lastDay(warm).maximumTemperature?.median, 10)
        XCTAssertEqual(warm.series[.temperature2mMax]?[63].values[0], 20)
    }

    /// Wind, humidity, pressure and temperature of 384 h are another run's than those after it, and in Istanbul that
    /// hour is 03:00 of the 16th day.
    func testTheInstantsAtTheJoinDoNotCountForTheSixteenthDay() throws {
        let data = answer(hours: 19 * 24, start: F.utc(2026, 12, 30)) { name, member, hour in
            guard hour == position(384) else { return calm(name, member, hour) }
            switch name {
            case "temperature_2m": return 20
            case "wind_speed_10m": return 90
            case "relative_humidity_2m": return 100
            case "pressure_msl": return 980
            default: return calm(name, member, hour)
            }
        }
        func read(lastHour: Int?) throws -> EnsembleForecast {
            try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384,
                                           lastHour: lastHour, now: morning)
        }
        let instants: [ForecastVariable] = [.temperature2m, .relativeHumidity2m, .windU10m, .windV10m, .seaLevelPressure]
        let join = yesterday.referenceTime.addingTimeInterval(384 * 3600)
        let forecast = try read(lastHour: 462)
        for variable in instants {
            XCTAssertEqual(forecast.series[variable]?.count, 76, "77 windows, one instant less: \(variable)")
            XCTAssertEqual(forecast.series[variable]?.contains { $0.validTime == join }, false, "\(variable)")
        }
        let day = try XCTUnwrap(EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning).days.last)
        XCTAssertEqual(day.dayNumber, 16)
        XCTAssertFalse(day.isPartial)
        XCTAssertEqual(try XCTUnwrap(day.windSpeed).maximum, 5, accuracy: 1e-9, "18 km/h")
        XCTAssertEqual(day.windSpeed?.count, 31)
        XCTAssertEqual(day.humidity?.median, 50)
        XCTAssertEqual(day.pressure?.median, 1015)
        // The windows that end there are the first delivery's as a whole.
        XCTAssertEqual(forecast.series[.temperature2mMax]?[63].validTime, join)
        XCTAssertEqual(forecast.series[.temperature2mMax]?[63].values[0], 20)
        XCTAssertEqual(forecast.series[.precipitation]?[63].values.count, 31)
        // Without the later hours there is no join: the last instant stays.
        let first = try read(lastHour: nil)
        for variable in instants { XCTAssertEqual(first.series[variable]?.last?.validTime, join, "\(variable)") }
        XCTAssertEqual(first.series[.seaLevelPressure]?.last?.values[0], 980)
    }

    func testBeyondTheHorizonNothingIsListedAsMissing() throws {
        // The answer has no numbers after 400 h, and one member less in the window before that.
        let data = answer(hours: 19 * 24, start: F.utc(2026, 12, 30)) { name, member, hour in
            hour > position(400) || (member == 5 && hour > position(396)) ? nil : calm(name, member, hour)
        }
        func read(_ data: Data) throws -> EnsembleForecast {
            try OpenMeteoEnsemble.forecast(from: data, run: yesterday, requested: F.istanbul, horizonHours: 384, lastHour: 462, now: morning)
        }
        let forecast = try read(data)
        XCTAssertEqual(forecast.horizonHours, 396)
        XCTAssertEqual(forecast.series[.precipitation]?.count, 66)
        XCTAssertEqual(forecast.series[.temperature2m]?.last?.values.count, 31)
        let days = EnsembleAnalysisEngine().analyze(forecast, timeZone: F.istanbulZone, now: morning).days
        XCTAssertEqual(days.last?.isPartial, true, "half of the 16th day is no 16th day")
        // No later hours at all: as before.
        let none = try read(answer(hours: position(384) + 1, start: F.utc(2026, 12, 30), calm))
        XCTAssertEqual(none.horizonHours, 384)
        XCTAssertEqual(none.series[.precipitation]?.count, 64)
    }

    /// The same run comes twice: a copy from its first delivery must not stand in for the second one.
    func testACopyOfTheFirstDeliveryIsReplacedByTheSecond() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lr-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = metaFile(run: 1_798_502_400), second = metaFile(run: 1_798_502_400, dataEndAfter: 843)
        let http = morningServer(status: { _ in first }, calm)
        func ask(_ now: Date) async throws -> EnsembleForecast {
            try await CachedEnsembleForecastRepository(provider: OpenMeteoEnsembleProvider(http: http), directory: directory)
                .ensembleForecast(for: F.istanbul, horizonHours: 384, now: now)
        }
        func downloads() -> Int { http.requests.filter { $0.path.hasSuffix("ensemble") }.count }
        func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path) }

        let early = try await ask(F.utc(2026, 12, 29, 10))
        XCTAssertEqual(early.horizonHours, 384)
        XCTAssertEqual(try files().map { $0.hasSuffix("_2026122900.json") }, [true], "the name of the copies so far")
        let answered = http.route
        http.route = { url in
            url.path.hasSuffix("meta.json") ? HTTPResponse(data: second, statusCode: 200) : try answered(url)
        }
        let late = try await ask(morning)
        XCTAssertEqual(late.horizonHours, 462)
        XCTAssertEqual(downloads(), 2)
        XCTAssertEqual(try files().count, 1, "the first copy is gone")
        _ = try await ask(morning)
        XCTAssertEqual(downloads(), 2, "read from the copy")
        http.route = { _ in throw WeatherError.network }
        let offline = try await ask(morning)
        XCTAssertTrue(offline.isCachedFallback)
        XCTAssertEqual(offline.horizonHours, 462)
    }

    func testARunThatGrowsBetweenTheRequestsIsNotTrusted() async throws {
        let first = metaFile(run: 1_798_502_400), second = metaFile(run: 1_798_502_400, dataEndAfter: 843)
        let provider = OpenMeteoEnsembleProvider(http: morningServer(status: { $0 == 1 ? first : second }, calm))
        let selection = try await provider.latestRun(horizonHours: 384, now: morning)
        do {
            _ = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: morning)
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
        let last = try XCTUnwrap(report.days.first { $0.dayNumber == 16 })
        XCTAssertFalse(last.isPartial)
        XCTAssertNotNil(last.maximumTemperature, "the 16th day is whole")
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
