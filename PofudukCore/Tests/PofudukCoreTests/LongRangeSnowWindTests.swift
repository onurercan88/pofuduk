import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures

/// Daily snow, wind, humidity and pressure of the ensemble.
final class ExtraVariableAnalysisTests: XCTestCase {
    /// Before the first window ends, so today is a whole day. Instants fall at 09, 15, 21 and 03 local time.
    private let now = F.utc(2026, 11, 30, 2)

    private func report(days: Int = 4, _ value: @escaping (ForecastVariable, Int, Int) -> Double?) -> EnsembleReport {
        EnsembleAnalysisEngine().analyze(F.forecast(days: days, members: 31, value: value), timeZone: F.istanbulZone, now: now)
    }

    /// Cold, with `rain` mm per window and the extras given by `extra`.
    private func extras(rain: Double = 0, _ extra: @escaping (ForecastVariable, Int, Int) -> Double?)
        -> (ForecastVariable, Int, Int) -> Double? {
        { variable, index, member in
            switch variable {
            case .precipitation: return rain
            case .temperature2mMax, .temperature2m: return 1
            case .temperature2mMin: return -3
            case .temperature850hPa: return -8
            default: return extra(variable, index, member)
            }
        }
    }

    func testSnowIsCountedPerMemberFromRainTimesTheSnowShare() throws {
        // 2 mm per window; ten members have snow in every window, the others none.
        let day = try XCTUnwrap(report(extras(rain: 2) { variable, _, member in
            switch variable {
            case .snowFraction: return member < 10 ? 1 : 0
            case .snowDepth: return 0.05
            default: return nil
            }
        }).days.first)
        let snow = try XCTUnwrap(day.snow)

        XCTAssertEqual(snow.snowyMembers, 10)
        XCTAssertEqual(snow.validMembers, 31)
        XCTAssertEqual(snow.probability, 32)
        XCTAssertEqual(snow.fall.maximum, 8, accuracy: 1e-9)
        XCTAssertEqual(snow.fall.minimum, 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(snow.depth).median, 0.05, accuracy: 1e-9)
    }

    func testTheThresholdIsWaterNotJustTheSnowShare() throws {
        func probability(share: Double) throws -> Int {
            let day = try XCTUnwrap(report(extras(rain: 0.3) { variable, _, _ in variable == .snowFraction ? share : nil }).days.first)
            return try XCTUnwrap(day.snow).probability
        }
        XCTAssertEqual(try probability(share: 0.1), 0, "1.2 mm of rain, a tenth of it snow: 0.12 mm of water")
        XCTAssertEqual(try probability(share: 0.2), 100, "0.24 mm of water")
    }

    func testAMemberWithAGapIsNotCounted() throws {
        let day = try XCTUnwrap(report(extras(rain: 2) { variable, index, member in
            if variable == .snowFraction { return member == 4 && index == 1 ? nil : 1 }
            return nil
        }).days.first)
        XCTAssertEqual(try XCTUnwrap(day.snow).validMembers, 30)
        XCTAssertNil(day.snow?.depth, "no depth given, none made up")
    }

    /// Files from before the new variables, or snow depth over the sea: nobody's data is "incomplete".
    func testMissingExtrasAreNoMembersGap() {
        let result = report { variable, _, _ in variable.isOptional ? nil : (variable == .precipitation ? 0 : 10) }
        XCTAssertTrue(result.incompleteMembers.isEmpty)
        XCTAssertTrue(result.missingMembers.isEmpty)
        XCTAssertEqual(result.availableMembers, 31)
        XCTAssertTrue(result.days.allSatisfy { $0.missingMembers.isEmpty })
        XCTAssertTrue(result.days.allSatisfy { $0.snow == nil && $0.windSpeed == nil && $0.humidity == nil && $0.pressure == nil })
        let caveats = ForecastConfidenceEngine().assess(result).caveats
        XCTAssertFalse(caveats.contains { if case .incompleteMembers = $0 { return true } else { return false } })
    }

    func testWindSpeedIsTheHighestOfTheDayAndComesFromTheMeanDirection() throws {
        // Eastward 3, 6, 3, 3 m/s in turn, northward -4: towards the south-east, so it comes from the north-west.
        let day = try XCTUnwrap(report(extras { variable, index, _ in
            switch variable {
            case .windU10m: return [3, 6, 3, 3][index % 4]
            case .windV10m: return -4
            default: return nil
            }
        }).days.dropFirst().first)
        let speed = try XCTUnwrap(day.windSpeed)
        XCTAssertEqual(speed.median, (36.0 + 16).squareRoot(), accuracy: 1e-9, "the highest of the four: 6 east, 4 south")
        let from = try XCTUnwrap(day.windFromDegrees)
        XCTAssertEqual(CompassPoint(degrees: from), .northWest)
        // Day 2 has the steps 3...6 (u = 3, 3, 6, 3 (indices 3 4 5 6 mod 4 = 3 0 1 2)): mean u = 3.75, v = -4.
        XCTAssertEqual(from, atan2(-3.75, 4) * 180 / .pi + 360, accuracy: 0.01)
    }

    func testAnAlmostCalmDayHasNoDirection() throws {
        let day = try XCTUnwrap(report(extras { variable, _, _ in
            variable == .windU10m || variable == .windV10m ? 0.2 : nil
        }).days.first)
        XCTAssertNotNil(day.windSpeed)
        XCTAssertNil(day.windFromDegrees)
    }

    func testHumidityAndPressureAreDailyMeans() throws {
        let days = report(extras { variable, index, _ in
            switch variable {
            case .relativeHumidity2m: return 50
            case .seaLevelPressure: return 1000 + Double(index)
            default: return nil
            }
        }).days
        XCTAssertEqual(days[0].humidity?.median, 50)
        XCTAssertEqual(try XCTUnwrap(days[0].pressure).median, 1001, accuracy: 1e-9, "steps 0, 1, 2")
        XCTAssertEqual(try XCTUnwrap(days[1].pressure).median, 1004.5, accuracy: 1e-9, "steps 3 to 6")
    }

    func testCompassPoints() {
        let expected: [(Double, CompassPoint)] = [
            (0, .north), (22.4, .north), (22.5, .northEast), (90, .east), (135, .southEast), (180, .south),
            (225, .southWest), (270, .west), (315, .northWest), (359, .north), (-90, .west), (720, .north)]
        for (degrees, point) in expected { XCTAssertEqual(CompassPoint(degrees: degrees), point, "\(degrees)") }
    }
}

/// The Turkish text, section by section.
final class ExtraVariableSummaryTests: XCTestCase {
    private let now = F.utc(2026, 11, 30, 2)   // Monday 30 November 2026, 05.00 in Istanbul

    private func report(days: Int = 4, _ value: @escaping (ForecastVariable, Int, Int) -> Double?) -> EnsembleReport {
        EnsembleAnalysisEngine().analyze(F.forecast(days: days, members: 31, value: value), timeZone: F.istanbulZone, now: now)
    }

    private func summary(_ report: EnsembleReport) -> LongRangeSummary {
        LongRangeWeatherSummaryEngine().summarize(report, placeName: "Erzurum")
    }

    private func text(_ summary: LongRangeSummary, _ kind: LongRangeSummary.Section.Kind? = nil) -> String {
        guard let kind else { return summary.sections.flatMap(\.sentences).joined(separator: " ") }
        return summary.section(kind)?.text ?? ""
    }

    /// 1 degree by day, -3 by night, `rain` mm per window; extras from `extra`.
    private func weather(rain: Double = 0, high: Double = 1, low: Double = -3,
                         _ extra: @escaping (ForecastVariable, Int, Int) -> Double? = { _, _, _ in nil })
        -> (ForecastVariable, Int, Int) -> Double? {
        { variable, index, member in
            switch variable {
            case .precipitation: return rain
            case .temperature2mMax, .temperature2m: return high
            case .temperature2mMin: return low
            case .temperature850hPa: return -8
            default: return extra(variable, index, member)
            }
        }
    }

    func testSnowDaysAreNamedAndTheColdRainGuessIsGone() {
        let result = summary(report(weather(rain: 3) { variable, _, _ in
            switch variable {
            case .snowFraction: return 1
            case .snowDepth: return 0.08
            default: return nil
            }
        }))
        let all = text(result)
        XCTAssertTrue(text(result, .overview).contains("Kar yağışı beklenen günler: bugün, yarın, 2 Aralık Çarşamba ve 3 Aralık Perşembe."), text(result, .overview))
        XCTAssertTrue(text(result, .firstDays).contains("kar yağışı bekleniyor, gün boyunca sürebilir."), text(result, .firstDays))
        XCTAssertFalse(text(result, .firstDays).contains("milimetre"), "water would read as an amount of snow")
        XCTAssertTrue(text(result, .firstDays).contains("O günün sonunda model yerde yaklaşık 8 santimetre kar gösteriyor."))
        XCTAssertFalse(all.contains("yağmur mu kar mı"), "the model told, so nothing is left to guess")
        XCTAssertTrue(text(result, .advice).contains("Kar beklenen günlerde su geçirmeyen bot, eldiven ve bere iyi olur; yollar kayganlaşabilir."))
        XCTAssertFalse(text(result, .advice).contains("şemsiye"))
        XCTAssertTrue(text(result, .reliability).contains("Kar ve rüzgâr değerleri yaklaşık 56 kilometrelik bir ızgaraya dayanıyor"))
        XCTAssertFalse(all.contains("%") || all.contains("°"))
    }

    /// Half of the water falls as snow: rain with snow in it, not a snowfall.
    func testMixedPrecipitationKeepsItsAmountAndSaysPartIsSnow() {
        let result = summary(report(weather(rain: 3, high: 3, low: 0) { variable, _, _ in variable == .snowFraction ? 0.5 : nil }))
        let days = text(result, .firstDays)
        XCTAssertTrue(days.contains("yağış bekleniyor (yaklaşık 12 milimetre)"), days)
        XCTAssertTrue(days.contains("Yağışın bir kısmı kar olarak görünüyor."), days)
        XCTAssertFalse(days.contains("kar yağışı bekleniyor"), days)
    }

    func testLightSnowOnADayThatIsDryByTheRainRule() {
        // 0.15 mm per window: 0.6 mm in a day, below the 1 mm of "rain", but all of it snow.
        let result = summary(report(weather(rain: 0.15) { variable, _, _ in variable == .snowFraction ? 1 : nil }))
        XCTAssertTrue(text(result, .firstDays).contains("hafif kar yağışı bekleniyor"), text(result, .firstDays))
        XCTAssertFalse(text(result, .firstDays).contains("yağış beklenmiyor"))
    }

    func testRainThatIsNotSnowIsStillRain() {
        let result = summary(report(weather(rain: 3, high: 12, low: 8) { variable, _, _ in
            variable == .snowFraction ? 0 : nil
        }))
        let all = text(result)
        XCTAssertFalse(all.contains("kar yağışı"), all)
        XCTAssertFalse(all.contains("kar olarak"), all)
        XCTAssertTrue(text(result, .advice).contains("Yağış beklenen günlerde şemsiyen yanında olsun."))
        XCTAssertFalse(text(result, .reliability).contains("Bu raporda henüz kar"))
    }

    func testWithoutSnowDataNothingIsClaimedAboutSnow() {
        let result = summary(report(weather(rain: 3)))
        XCTAssertTrue(text(result, .overview).contains("yağmur mu kar mı olacağını bu veriyle söyleyemiyorum"))
        XCTAssertTrue(text(result, .reliability).contains("Bu raporda henüz rüzgâr, nem, basınç ve kar bilgisi yok."))
        XCTAssertFalse(text(result, .reliability).contains("ızgaraya dayanıyor; dağlık"), "no snow or wind values to caveat")
        XCTAssertNil(result.section(.wind))
        XCTAssertNil(result.section(.atmosphere))
    }

    func testStrongWindIsToldWithItsDirectionAndTheMissingGusts() {
        // 14 m/s from the west is about 50 km/h.
        let result = summary(report(weather(low: 4) { variable, _, _ in
            switch variable {
            case .windU10m: return 14
            case .windV10m: return 0
            default: return nil
            }
        }))
        let wind = text(result, .wind)
        XCTAssertTrue(wind.contains("Rüzgâr bugün kuvvetli: saatte yaklaşık 50 kilometre hıza çıkabilir."), wind)
        XCTAssertTrue(wind.contains("Rüzgârın kuvvetli olduğu günler: bugün, yarın, 2 Aralık Çarşamba ve 3 Aralık Perşembe."), wind)
        XCTAssertTrue(wind.contains("Rüzgâr ağırlıklı olarak batıdan esiyor."), wind)
        XCTAssertTrue(wind.contains("Rüzgâr hamlesi bilgisi yok"), wind)
        XCTAssertTrue(text(result, .advice).contains("Rüzgârlı günlerde hissedilen sıcaklık daha düşük olabilir."), text(result, .advice))
        XCTAssertFalse(text(result, .advice).contains("Rüzgâr verisi olmadığı için"))
        XCTAssertTrue(text(result, .reliability).contains("Bu raporda henüz nem, basınç ve kar bilgisi yok."), text(result, .reliability))
    }

    func testVeryStrongWindIsCalledVeryStrong() {
        // 20 m/s is 72 km/h.
        let result = summary(report(weather { variable, _, _ in variable == .windU10m ? 20 : (variable == .windV10m ? 0 : nil) }))
        XCTAssertTrue(text(result, .wind).contains("Rüzgâr bugün çok kuvvetli: saatte yaklaşık 70 kilometre hıza çıkabilir."), text(result, .wind))
    }

    func testLightWindIsCalledLight() {
        let result = summary(report(weather { variable, _, _ in
            switch variable {
            case .windU10m: return 2
            case .windV10m: return 1
            default: return nil
            }
        }))
        let wind = text(result, .wind)
        XCTAssertTrue(wind.hasPrefix("Rüzgâr hafif görünüyor; en kuvvetli "), wind)
        XCTAssertFalse(wind.contains("Rüzgârın kuvvetli olduğu günler"))
    }

    func testAFallingPressureIsToldWithoutPredictingRain() {
        let result = summary(report(weather { variable, index, _ in
            variable == .seaLevelPressure ? 1020 - 3 * Double(index) / 4 : nil
        }))
        let atmosphere = text(result, .atmosphere)
        XCTAssertTrue(atmosphere.contains("hektopaskal düşüyor."), atmosphere)
        XCTAssertTrue(atmosphere.contains("Bu değişim tek başına yağış ya da rüzgâr anlamına gelmez."), atmosphere)
        XCTAssertFalse(atmosphere.contains("yağmur gelecek"))
    }

    func testASteadyPressureSaysNothing() {
        let result = summary(report(weather { variable, _, _ in variable == .seaLevelPressure ? 1015 : nil }))
        XCTAssertNil(result.section(.atmosphere))
        XCTAssertFalse(text(result, .reliability).contains("Bu raporda henüz basınç"))
    }

    func testHumidAndDryAir() {
        let humid = summary(report(weather { variable, _, _ in variable == .relativeHumidity2m ? 90 : nil }))
        XCTAssertTrue(text(humid, .atmosphere).contains("İlk günlerde hava nemli, bağıl nem yüzde 90 civarında."), text(humid, .atmosphere))
        let dry = summary(report(weather { variable, _, _ in variable == .relativeHumidity2m ? 30 : nil }))
        XCTAssertTrue(text(dry, .atmosphere).contains("İlk günlerde hava kuru, bağıl nem yüzde 30 civarında."), text(dry, .atmosphere))
        let ordinary = summary(report(weather { variable, _, _ in variable == .relativeHumidity2m ? 60 : nil }))
        XCTAssertNil(ordinary.section(.atmosphere))
    }

    func testEverythingPresentLeavesNothingToAdmit() {
        let result = summary(report(weather { variable, _, _ in
            switch variable {
            case .windU10m, .windV10m: return 3
            case .relativeHumidity2m: return 60
            case .seaLevelPressure: return 1015
            case .snowFraction, .snowDepth: return 0
            default: return nil
            }
        }))
        XCTAssertFalse(text(result, .reliability).contains("Bu raporda henüz"), text(result, .reliability))
        XCTAssertTrue(text(result, .reliability).contains("mevsim normalleriyle de karşılaştıramıyorum"))
    }
}
