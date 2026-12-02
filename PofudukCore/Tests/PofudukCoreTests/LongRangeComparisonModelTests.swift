import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// The models that only take part in the comparison (GEM of Canada, ICON of the Deutscher Wetterdienst) through
/// Open-Meteo: their answers read into six-hour windows of precipitation and temperature extremes, and the provider.
final class OpenMeteoComparisonModelTests: XCTestCase {
    private let run = ForecastRun(referenceTime: F.utc(2026, 12, 2))
    private let now = F.utc(2026, 12, 2, 14)
    private let models: [OpenMeteoComparisonModel] = [.gem, .icon]

    private func read(_ model: OpenMeteoComparisonModel, _ data: Data, horizonHours: Int = 24) throws -> EnsembleForecast {
        try model.forecast(from: data, run: run, requested: F.istanbul, horizonHours: horizonHours, now: now)
    }

    /// An answer in the real format (checked against answers of 2026-12-02). `values(variable, member, hourIndex)`;
    /// nil = null.
    private func answer(_ model: OpenMeteoComparisonModel, hours: Int = 24, start: Date = F.utc(2026, 12, 2),
                        offset: Int = 0, units: [String: String] = [:], skipHour: Int? = nil,
                        _ values: (String, Int, Int) -> Double?) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var times = (0..<hours).map { formatter.string(from: start.addingTimeInterval(Double($0) * 3600)) }
        if let skipHour { times.remove(at: skipHour) }
        var hourly: [String: Any] = ["time": times]
        var declared: [String: Any] = ["time": "iso8601"]
        for (name, unit) in OpenMeteoComparisonModel.units {
            declared[name] = units[name] ?? unit
            for member in 0..<model.memberCount {
                let key = member == 0 ? name : String(format: "\(name)_member%02d", member)
                hourly[key] = (0..<times.count).map { values(name, member, $0).map { $0 as Any } ?? NSNull() }
                declared[key] = units[name] ?? unit
            }
        }
        let root: [String: Any] = ["latitude": 41.0, "longitude": 29.0, "utc_offset_seconds": offset, "timezone": "GMT",
                                   "elevation": 36.0, "hourly_units": declared, "hourly": hourly]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    /// Mild and showery: 8 °C, 1 mm of precipitation an hour.
    private func showery(_ name: String, _ member: Int, _ hour: Int) -> Double? {
        switch name {
        case "temperature_2m": return 8
        case "precipitation": return 1
        default: return nil
        }
    }

    // MARK: - What each model is

    func testGemIsTheCanadianEnsembleOfTwentyOneMembersAtAQuarterDegree() {
        let gem = OpenMeteoComparisonModel.gem
        XCTAssertEqual(gem.id, .gemEnsemble)
        XCTAssertEqual(gem.modelName, "cmc_gem_geps")
        XCTAssertEqual(gem.memberCount, 21)
        XCTAssertEqual(gem.members.last, 20)
        XCTAssertEqual(gem.gridSpacing, 0.25)
        XCTAssertEqual(gem.maxHorizonHours, 384)
        XCTAssertEqual(gem.descriptor.id, .gemEnsemble)
        XCTAssertTrue(gem.attribution.contains("Data Source: Environment and Climate Change Canada"))
        XCTAssertTrue(gem.attribution.contains("onaylamaz"), "no endorsement")
        XCTAssertEqual(gem.gridPoint(for: F.istanbul), Coordinate(latitude: 41.0, longitude: 29.0),
                       "the answer of 2026-12-02 for 41.01 N 28.98 E named the point 41.0 N 29.0 E")
    }

    func testIconIsTheGlobalEnsembleOnItsOwnGridWithAStatusFile() {
        let icon = OpenMeteoComparisonModel.icon
        XCTAssertEqual(icon.id, .icon)
        // The seamless and the regridded names have no status file: the run could not be checked.
        XCTAssertEqual(icon.modelName, "dwd_icon_global_eps_native")
        XCTAssertEqual(icon.memberCount, 40)
        XCTAssertEqual(icon.members.last, 39)
        XCTAssertEqual(icon.maxHorizonHours, 180, "7.5 days")
        XCTAssertEqual(icon.descriptor.id, .icon)
        XCTAssertTrue(icon.attribution.contains("Source: Deutscher Wetterdienst"))
        XCTAssertTrue(icon.attribution.contains("Based on data from Deutscher Wetterdienst"), "the values are processed")
        XCTAssertTrue(icon.attribution.contains("onaylamaz"), "no endorsement")
    }

    // MARK: - Reading the answer

    func testTheAnswerIsReadIntoSixHourWindowsOfRainAndTemperatureExtremes() throws {
        for model in models {
            // The temperature rises one degree an hour; 1 mm of rain an hour.
            let forecast = try read(model, answer(model) { name, _, hour in name == "temperature_2m" ? Double(hour) : 1 })

            XCTAssertEqual(forecast.model, model.id, model.modelName)
            XCTAssertEqual(forecast.provenance, .openMeteo)
            XCTAssertEqual(forecast.expectedMembers, model.memberCount)
            XCTAssertEqual(forecast.gridSpacingDegrees, model.gridSpacing)
            XCTAssertEqual(forecast.horizonHours, 24)
            XCTAssertEqual(forecast.modelElevation, 36)
            for variable in [ForecastVariable.precipitation, .temperature2mMax, .temperature2mMin] {
                XCTAssertEqual(forecast.series[variable]?.count, 4, "\(variable)")
                XCTAssertEqual(forecast.series[variable]?[0].values.count, model.memberCount, "\(variable)")
            }
            let rain = try XCTUnwrap(forecast.series[.precipitation]?[1])
            XCTAssertEqual(try XCTUnwrap(rain.values[3]), 6, accuracy: 1e-9)
            XCTAssertEqual(rain.windowStart, F.utc(2026, 12, 2, 6))
            XCTAssertEqual(rain.validTime, F.utc(2026, 12, 2, 12))
            // The extremes of a window take seven hours, to include its start (like the main model's): the window
            // ending at 12.00 has the hours 06 to 12.
            let high = try XCTUnwrap(forecast.series[.temperature2mMax]?[1])
            XCTAssertEqual(try XCTUnwrap(high.values[3]), 12, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(forecast.series[.temperature2mMin]?[1].values[3]), 6, accuracy: 1e-9)
            XCTAssertEqual(high.windowStart, F.utc(2026, 12, 2, 6))
            // Nothing else is delivered, and nothing else is made up (no snow, wind, pressure, humidity).
            let delivered: [ForecastVariable] = [.precipitation, .temperature2mMax, .temperature2mMin]
            for variable in ForecastVariable.allCases where !delivered.contains(variable) {
                XCTAssertEqual(forecast.series[variable]?.count, 0, "\(variable)")
            }
        }
    }

    func testTinyNegativeSumsFromInterpolationAreDryButARealNegativeIsRefused() throws {
        for model in models {
            // Interpolating 3-hourly totals may leave a hair below zero (as in the ECMWF answers).
            let hair = try read(model, answer(model) { name, member, hour in
                name == "precipitation" ? (1...6 ~= hour ? -0.1 : 0) : self.showery(name, member, hour)
            })
            XCTAssertEqual(hair.series[.precipitation]?[0].values[0], 0, "-0.6 mm is noise, not rain")
            XCTAssertThrowsError(try read(model, answer(model) { name, member, hour in
                name == "precipitation" ? -5 : self.showery(name, member, hour)
            }))
        }
    }

    /// A missing hour makes a missing window for that member, never a zero or a shorter window.
    func testAGapMakesAMissingWindowForThatMemberOnly() throws {
        for model in models {
            let forecast = try read(model, answer(model) { name, member, hour in
                name == "precipitation" && member == 7 && hour == 3 ? nil : self.showery(name, member, hour)
            })
            XCTAssertNil(forecast.series[.precipitation]?[0].values[7])
            XCTAssertEqual(forecast.series[.precipitation]?[0].values.count, model.memberCount - 1)
            XCTAssertEqual(forecast.series[.precipitation]?[1].values.count, model.memberCount, "the next window is whole")
            // The temperature of that member is its own: a gap in the rain doesn't take it away.
            XCTAssertEqual(forecast.series[.temperature2mMax]?[0].values[7], 8)
        }
    }

    func testHoursTheModelDoesNotReachAreNoDataAndAreNotZero() throws {
        for model in models {
            // The answer ends after 16 hours.
            let forecast = try read(model, answer(model, hours: 16, showery))
            XCTAssertEqual(forecast.series[.precipitation]?[1].values.count, model.memberCount)
            XCTAssertEqual(forecast.series[.precipitation]?[2].values.count, 0, "the window ending at 18.00 is not in the answer")
        }
    }

    // MARK: - Refusals

    func testAnAnswerInOtherUnitsOrTimesIsRefused() {
        for model in models {
            XCTAssertThrowsError(try read(model, answer(model, units: ["precipitation": "inch"], showery)))
            XCTAssertThrowsError(try read(model, answer(model, units: ["temperature_2m": "°F"], showery)))
            XCTAssertThrowsError(try read(model, answer(model, offset: 10_800, showery)), "local times are not read as UTC")
            XCTAssertThrowsError(try read(model, answer(model, skipHour: 5, showery)), "hours must follow each other")
            XCTAssertThrowsError(try read(model, Data("<html>too many requests</html>".utf8)))
            XCTAssertThrowsError(try read(model, Data(#"{"error":true,"reason":"Cannot initialize"}"#.utf8)))
        }
    }

    func testImplausibleTemperaturesAreRefused() {
        for model in models {
            XCTAssertThrowsError(try read(model, answer(model) { name, member, hour in
                name == "temperature_2m" ? 300 : self.showery(name, member, hour)
            }), "kelvin read as degrees")
        }
    }

    func testAnAnswerWithoutTheHoursOfThisRunIsRefused() {
        let earlier = ForecastRun(referenceTime: F.utc(2026, 11, 20))
        for model in models {
            XCTAssertThrowsError(try model.forecast(from: answer(model, showery), run: earlier, requested: F.istanbul,
                                                    horizonHours: 24, now: now))
        }
    }

    // MARK: - Request

    func testTheRequestAsksForTheModelsMembersTemperatureAndPrecipitationOnly() {
        for model in models {
            let url = model.url(for: F.istanbul, forecastDays: 16).absoluteString
            XCTAssertTrue(url.hasPrefix("https://ensemble-api.open-meteo.com/v1/ensemble?"), url)
            XCTAssertTrue(url.contains("latitude=41.01&longitude=28.98"), url)
            XCTAssertTrue(url.contains("models=\(model.modelName)"), url)
            XCTAssertTrue(url.contains("temperature_2m") && url.contains("precipitation"))
            XCTAssertFalse(url.contains("snow") || url.contains("wind") || url.contains("pressure"), "two variables keep it one request")
            XCTAssertTrue(url.contains("forecast_days=\(model.maxForecastDays)"), "never longer than the model: \(url)")
            XCTAssertTrue(model.url(for: F.istanbul, forecastDays: 0).absoluteString.contains("forecast_days=1"))
        }
        XCTAssertEqual(OpenMeteoComparisonModel.gem.maxForecastDays, 16)
        XCTAssertEqual(OpenMeteoComparisonModel.icon.maxForecastDays, 8, "7.5 days")
    }

    // MARK: - The provider

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
    }

    /// The status file of the run of 2 December 00.00 UTC (1796169600) or another run.
    private func metaFile(run seconds: Int) -> Data {
        Data(String(decoding: OpenMeteoFixtures.meta, as: UTF8.self)
            .replacingOccurrences(of: "1796104800", with: String(seconds)).utf8)
    }

    /// Serves the status file and the model's whole answer from 2 December; `statusFile` may change between the two
    /// status requests.
    private func server(_ model: OpenMeteoComparisonModel, days: Int,
                        statusFile: @escaping @Sendable (Int) -> HTTPResponse) -> RoutedHTTPClient {
        let metaCalls = Counter()
        let data = answer(model, hours: days * 24, start: F.utc(2026, 12, 2), showery)
        return RoutedHTTPClient { url in
            url.path.hasSuffix("meta.json") ? statusFile(metaCalls.next()) : HTTPResponse(data: data, statusCode: 200)
        }
    }

    func testTheRunComesFromTheModelsOwnStatusFile() async throws {
        let meta = metaFile(run: 1_796_169_600)
        for model in models {
            let http = server(model, days: 8) { _ in HTTPResponse(data: meta, statusCode: 200) }
            let selection = try await OpenMeteoComparisonProvider(model: model, http: http)
                .latestRun(horizonHours: 384, now: now)
            XCTAssertEqual(selection.run.identifier, "2026120200")
            XCTAssertEqual(http.requests.last?.path, "/data/\(model.modelName)/static/meta.json")
        }
    }

    func testTheForecastIsFetchedForTheRunAndCheckedAgainstTheStatusFile() async throws {
        let meta = metaFile(run: 1_796_169_600)
        // GEM: 16 days, the last window (hour 384) is not in the answer. ICON: 8 days, 180 hours = 30 windows.
        for (model, steps, days, full) in [(OpenMeteoComparisonModel.gem, 64, 16, 62), (.icon, 30, 8, 29)] {
            let http = server(model, days: days) { _ in HTTPResponse(data: meta, statusCode: 200) }
            let provider = OpenMeteoComparisonProvider(model: model, http: http)
            let selection = try await provider.latestRun(horizonHours: 384, now: now)
            let forecast = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: now)

            XCTAssertEqual(forecast.model, model.id)
            XCTAssertEqual(forecast.horizonHours, steps * 6, model.modelName)
            XCTAssertEqual(forecast.series[.precipitation]?.count, steps, model.modelName)
            XCTAssertEqual(forecast.series[.precipitation]?.first?.validTime, F.utc(2026, 12, 2, 6))
            XCTAssertEqual(forecast.series[.precipitation]?[full].values.count, model.memberCount, model.modelName)
            XCTAssertEqual(http.requests.map { $0.path },
                           ["/data/\(model.modelName)/static/meta.json", "/v1/ensemble", "/data/\(model.modelName)/static/meta.json"])
            XCTAssertTrue(http.requests[1].absoluteString.contains("forecast_days=\(days)"), http.requests[1].absoluteString)
        }
    }

    func testARunThatChangesBetweenTheRequestsIsNotTrusted() async throws {
        let first = metaFile(run: 1_796_169_600), newer = metaFile(run: 1_796_212_800)
        for model in models {
            let http = server(model, days: 8) { call in HTTPResponse(data: call == 1 ? first : newer, statusCode: 200) }
            let provider = OpenMeteoComparisonProvider(model: model, http: http)
            let selection = try await provider.latestRun(horizonHours: 384, now: now)
            do {
                _ = try await provider.forecast(for: F.istanbul, selection: selection, horizonHours: 384, now: now)
                XCTFail("expected an error: \(model.modelName)")
            } catch {
                XCTAssertEqual(error as? LongRangeError, .network)
            }
        }
    }

    func testRefusalsOfTheServiceAreTold() async {
        func fetch(_ response: HTTPResponse) async -> LongRangeError? {
            do {
                _ = try await OpenMeteoComparisonProvider(model: .icon, http: RoutedHTTPClient { _ in response })
                    .latestRun(horizonHours: 384, now: now)
                return nil
            } catch { return error as? LongRangeError }
        }
        let limited = await fetch(HTTPResponse(data: Data(), statusCode: 429))
        XCTAssertEqual(limited, .rateLimited)
        let down = await fetch(HTTPResponse(data: Data(), statusCode: 500))
        XCTAssertEqual(down, .network)
    }

    // MARK: - In the analysis

    func testTheEngineReadsTheirHighsLowsAndRain() throws {
        for model in models {
            // 48 hours of answer: the last window of the day needs the hours up to midnight.
            let report = EnsembleAnalysisEngine().analyze(try read(model, answer(model, hours: 48, showery)),
                                                          timeZone: F.istanbulZone, now: now)
            let day = try XCTUnwrap(report.days.first)
            XCTAssertEqual(try XCTUnwrap(day.maximumTemperature).median, 8, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(day.minimumTemperature).median, 8, accuracy: 1e-9)
            XCTAssertEqual(day.precipitation?.significantProbability, 100)
            XCTAssertNil(day.snow, "they bring no snow information")
        }
    }
}
