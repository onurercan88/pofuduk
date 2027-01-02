import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// Humidity, 10 m wind, sea level pressure and snow: read from the same GEFS files as temperature and rain.
final class ExtraVariableDecodingTests: XCTestCase {
    private let run = ForecastRun(referenceTime: F.utc(2026, 11, 30))
    private let point = Coordinate(latitude: 41, longitude: 29)

    private func values(_ data: Data, member: Int = 1, hour: Int = 12) throws -> [ForecastVariable: Double] {
        try GEFSNormalizer.values(from: GRIB2Decoder.decode(data), run: run, member: member, hour: hour, at: [point])[0]
    }

    func testHumidityWindPressureAndSnowAreNormalisedToTheirUnits() throws {
        let result = try values(F.response(run: run.referenceTime, member: 1, hour: 12, extras: true))

        XCTAssertEqual(result[.relativeHumidity2m]!, 80, accuracy: 0.001)
        XCTAssertEqual(result[.windU10m]!, 3, accuracy: 0.001)
        XCTAssertEqual(result[.windV10m]!, -4, accuracy: 0.001)
        XCTAssertEqual(result[.seaLevelPressure]!, 1013, accuracy: 0.001, "101300 Pa")
        XCTAssertEqual(result[.snowFraction]!, 0.25, accuracy: 0.001)
        XCTAssertEqual(result[.snowDepth]!, 0.05, accuracy: 0.001)
        XCTAssertEqual(result[.precipitation]!, 0, accuracy: 0.001)
        // The five from before and the six new ones; the 850 hPa wind and humidity and the surface pressure
        // that came along were left out.
        XCTAssertEqual(result.count, 11)
    }

    func testOtherLevelsAndKindsNeverPoseAsTheNewVariables() throws {
        let t = run.referenceTime
        let strangers = F.message(.humidity850, run: t, member: 1, hour: 12, values: [60])
            + F.message(.windU850, run: t, member: 1, hour: 12, values: [20])
            + F.message(.surfacePressure, run: t, member: 1, hour: 12, values: [99_000])
        XCTAssertTrue(try values(strangers).isEmpty)

        // The snow share must be a window average; the same parameter as an accumulation is not read.
        var accumulated = F.Quantity.snowShare
        accumulated.statistic = 1
        XCTAssertTrue(try values(F.message(accumulated, run: t, member: 1, hour: 12, values: [0.5])).isEmpty)
    }

    func testWrongUnitsAreRefusedAndHumidityIsCapped() throws {
        let t = run.referenceTime
        let wrong: [(F.Quantity, Double)] = [(.seaLevelPressure, 1013),   // hPa instead of Pa
                                             (.humidity2m, 130), (.windU10m, 400), (.snowShare, 2), (.snowDepth, 40)]
        for (quantity, raw) in wrong {
            XCTAssertThrowsError(try values(F.message(quantity, run: t, member: 1, hour: 12, values: [raw])), "\(quantity)")
        }
        let slightly = try values(F.message(.humidity2m, run: t, member: 1, hour: 12, values: [100.4]))
        XCTAssertEqual(slightly[.relativeHumidity2m], 100, "the model may overshoot a little")
    }

    func testSnowShareFollowsTheSameWindowRulesAsRain() {
        let share = F.message(.snowShare, run: run.referenceTime, member: 1, hour: 12, values: [0.5])
        XCTAssertNoThrow(try values(share))
        XCTAssertThrowsError(try values(share, hour: 18))
        XCTAssertThrowsError(try values(share, member: 2))
    }

    func testRequestAsksForTheNewFieldsWithoutAddingRequests() {
        let url = GEFS.subsetURL(run: run, member: 5, hour: 24, region: .around(GEFS.gridPoint(for: F.istanbul))).absoluteString
        for item in ["var_TMP=on", "var_APCP=on", "var_RH=on", "var_UGRD=on", "var_VGRD=on", "var_PRMSL=on",
                     "var_CSNOW=on", "var_SNOD=on", "lev_2_m_above_ground=on", "lev_10_m_above_ground=on",
                     "lev_mean_sea_level=on", "lev_surface=on"] {
            XCTAssertTrue(url.contains(item), item)
        }
        XCTAssertEqual(url.components(separatedBy: "file=").count, 2, "still one file per request")
    }

    func testDownloadsKeepTheNewVariablesForEveryMemberAndStep() async throws {
        let runDate = run.referenceTime
        let http = RoutedHTTPClient { url in
            if url.absoluteString.contains("var_HGT") { return F.terrain(run: runDate, heights: [100, 200, 300]) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            let file = items.first { $0.name == "file" }!.value!
            let member = file.hasPrefix("gec") ? 0 : Int(file.dropFirst(3).prefix(2))!
            let hour = Int(file.suffix(3))!
            return HTTPResponse(data: F.response(run: runDate, member: member, hour: hour, extras: true), statusCode: 200)
        }
        let forecast = try await GFSEnsembleProvider(http: http, requestsPerMinute: 0)
            .forecast(for: F.istanbul, selection: RunSelection(run: run), horizonHours: 24, now: F.utc(2026, 11, 30, 13))

        XCTAssertEqual(http.requests.count, 31 * 4 + 1, "every member and step plus the height: no extra requests")
        for variable in ForecastVariable.allCases where variable != .cloudCover {
            let steps = try XCTUnwrap(forecast.series[variable])
            XCTAssertEqual(steps.count, 4, "\(variable)")
            XCTAssertEqual(steps[0].values.count, 31, "\(variable)")
        }
        XCTAssertEqual(forecast.series[.seaLevelPressure]![0].values[5]!, 1013, accuracy: 0.001)
        XCTAssertEqual(forecast.series[.snowFraction]![0].windowStart, runDate, "a window starts six hours earlier")
        XCTAssertNil(forecast.series[.snowDepth]![0].windowStart)
        XCTAssertTrue(forecast.series[.cloudCover]!.allSatisfy { $0.values.isEmpty }, "not in these files")
        XCTAssertFalse(ForecastModelDescriptor.gfsEnsemble.variables.contains(.cloudCover))
        XCTAssertNil(PublishedForecast.cell(from: forecast).values["cloudCover"])
    }
}

final class ExtraVariablePublishTests: XCTestCase {
    private let retrieved = F.utc(2026, 11, 30, 13)

    private func forecast() -> EnsembleForecast {
        F.forecast(days: 4, members: 31) { variable, step, member in
            switch variable {
            case .seaLevelPressure: return 1013.25 + Double(step) * 0.1
            case .relativeHumidity2m: return 55.5
            case .windU10m: return -3.25
            case .windV10m: return 2
            case .snowFraction: return member < 10 ? 0.6 : 0
            case .snowDepth: return 0.04
            default: return 10
            }
        }
    }

    func testRoundTripKeepsTheNewVariablesWithTheirOwnPrecision() throws {
        let cell = PublishedForecast.cell(from: forecast())
        XCTAssertEqual(cell.values["seaLevelPressure"]?[0][0], 10_133, "tenths of hPa")
        XCTAssertEqual(cell.values["windU10m"]?[0][0], -325, "hundredths of m/s")

        let back = try PublishedForecast.forecast(from: cell, retrievedAt: retrieved)
        XCTAssertEqual(back.series[.seaLevelPressure]![0].values[0]!, 1013.3, accuracy: 0.001)
        XCTAssertEqual(back.series[.seaLevelPressure]![3].values[0]!, 1013.6, accuracy: 0.001)
        XCTAssertEqual(back.series[.windU10m]![0].values[0]!, -3.25, accuracy: 0.001)
        XCTAssertEqual(back.series[.relativeHumidity2m]![0].values[0]!, 55.5, accuracy: 0.001)
        XCTAssertEqual(back.series[.snowFraction]![0].values[3]!, 0.6, accuracy: 0.001)
        XCTAssertEqual(back.series[.snowFraction]![0].values[20]!, 0, accuracy: 0.001)
        XCTAssertEqual(back.series[.snowFraction]![0].windowStart, F.utc(2026, 11, 30))
        XCTAssertNil(back.series[.snowDepth]![0].windowStart)
    }

    /// Files published before these variables existed must keep working; the values are missing, not zero.
    func testAFileFromBeforeTheNewVariablesIsStillRead() throws {
        var cell = PublishedForecast.cell(from: forecast())
        for variable in ForecastVariable.allCases where variable.isOptional { cell.values[variable.rawValue] = nil }

        let back = try PublishedForecast.forecast(from: cell, retrievedAt: retrieved)
        XCTAssertEqual(back.series[.windU10m]!.count, 16)
        XCTAssertTrue(back.series[.windU10m]!.allSatisfy { $0.values.isEmpty })
        XCTAssertTrue(back.series[.snowFraction]!.allSatisfy { $0.values.isEmpty })
        XCTAssertFalse(back.series[.temperature2m]![0].values.isEmpty)

        cell.values["precipitation"] = nil
        XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: retrieved), "required variables may not be missing")
    }

    func testVariablesTheModelDidNotDeliverAreLeftOut() {
        let bare = F.forecast(days: 4, members: 31) { variable, _, _ in variable.isOptional ? nil : 10 }
        XCTAssertEqual(Set(PublishedForecast.cell(from: bare).values.keys),
                       Set(ForecastVariable.allCases.filter { !$0.isOptional }.map(\.rawValue)))
    }

    func testImplausibleNewValuesAreRefused() throws {
        let good = PublishedForecast.cell(from: forecast())
        for (name, stored) in [("seaLevelPressure", 5_000), ("relativeHumidity2m", 10_100), ("windU10m", 20_000),
                               ("snowFraction", 150), ("snowDepth", 2_000)] {
            var cell = good
            cell.values[name]![0][0] = stored
            XCTAssertThrowsError(try PublishedForecast.forecast(from: cell, retrievedAt: retrieved), name)
        }
        XCTAssertNoThrow(try PublishedForecast.forecast(from: good, retrievedAt: retrieved))
    }

    func testPlausibleRangesCoverEveryVariable() {
        for variable in ForecastVariable.allCases {
            XCTAssertLessThan(variable.plausibleRange.lowerBound, variable.plausibleRange.upperBound, "\(variable)")
        }
        XCTAssertEqual(ForecastVariable.allCases.filter(\.isWindowed).count, 5)
    }
}
