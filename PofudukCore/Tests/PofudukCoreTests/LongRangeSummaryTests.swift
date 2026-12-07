import XCTest
@testable import PofudukCore

private typealias F = LongRangeFixtures
private typealias Values = (ForecastVariable, Int, Int) -> Double?

final class LongRangeSummaryTests: XCTestCase {
    /// Monday 30 November 2026, 05.00 in Istanbul. Step index / 4 = day offset; windows start 03, 09, 15, 21.
    private let now = F.utc(2026, 11, 30, 2)

    private func report(days: Int = 4, members: Int = 31, now: Date? = nil, _ value: Values) -> EnsembleReport {
        EnsembleAnalysisEngine().analyze(F.forecast(days: days, members: members, value: value),
                                         timeZone: F.istanbulZone, now: now ?? self.now)
    }

    private func summary(_ report: EnsembleReport) -> LongRangeSummary {
        LongRangeWeatherSummaryEngine().summarize(report, placeName: "İstanbul")
    }

    private func text(_ summary: LongRangeSummary, _ kind: LongRangeSummary.Section.Kind? = nil) -> String {
        guard let kind else { return summary.sections.flatMap(\.sentences).joined(separator: " ") }
        return summary.section(kind)?.text ?? ""
    }

    /// `high` / `low` per day offset, `rain` mm per 6-hour window.
    private func weather(high: @escaping (Int) -> Double = { _ in 12 }, low: @escaping (Int) -> Double = { _ in 8 },
                         upper: Double = 0, rain: @escaping (_ step: Int, _ member: Int) -> Double? = { _, _ in 0 }) -> Values {
        { variable, step, member in
            switch variable {
            case .precipitation: return rain(step, member)
            case .temperature2mMax, .temperature2m: return high(step / 4)
            case .temperature2mMin: return low(step / 4)
            case .temperature850hPa: return upper
            // Humidity, wind, pressure and snow aren't part of these reports yet.
            default: return nil
            }
        }
    }

    func testRainOnEveryMember() {
        let report = report(weather(rain: { _, _ in 2 }))
        let result = summary(report)
        XCTAssertTrue(text(result, .firstDays).hasPrefix("Bugün en yüksek 12, en düşük 8 derece; yağış bekleniyor (yaklaşık 8 milimetre), gün boyunca sürebilir."),
                      text(result, .firstDays))
        XCTAssertTrue(text(result, .overview).contains("İlk bir haftada günlerin çoğunda yağış sinyali var."))
        XCTAssertTrue(text(result, .overview).contains("En yağışlı gün bugün olabilir: yaklaşık 8 milimetre."))
        XCTAssertTrue(text(result, .advice).contains("Yağış beklenen günlerde şemsiyen yanında olsun."))
        XCTAssertTrue(text(result, .advice).contains("Net bir kuru gün görünmüyor"))
    }

    func testNoRain() {
        let result = summary(report(weather()))
        XCTAssertTrue(text(result, .overview).contains("İlk bir haftada kayda değer bir yağış sinyali yok."))
        XCTAssertTrue(text(result, .firstDays).contains("Yarın en yüksek 12, en düşük 8 derece; yağış beklenmiyor."))
        XCTAssertTrue(text(result, .firstDays).contains("Çarşamba günü"))
        XCTAssertTrue(text(result, .midRange).contains("Bu günlerde kayda değer yağış sinyali yok."))
        XCTAssertFalse(text(result, .advice).contains("şemsiye"))
        XCTAssertTrue(text(result, .advice).contains("İlk günlerde bir mont ve atkı almanı öneririm."))
        XCTAssertEqual(ForecastConfidenceEngine().assess(report(weather())).agreement(.detailed), .high)
    }

    /// Most members only show a trace: not called rain, not called dry.
    func testTraceAmountsAreOnlyDrizzle() {
        let result = summary(report(weather(rain: { _, _ in 0.1 })))
        XCTAssertTrue(text(result, .firstDays).contains("kayda değer yağış beklenmiyor, en fazla hafif bir çisenti olabilir"))
        XCTAssertFalse(text(result).contains("şemsiye"))
    }

    func testRainTimeOfDay() {
        let evening = summary(report(weather(rain: { step, _ in step % 4 == 2 ? 3 : 0 })))
        XCTAssertTrue(text(evening, .firstDays).contains("yağış bekleniyor (yaklaşık 3 milimetre), özellikle akşam saatlerinde."),
                      text(evening, .firstDays))
        // Every member rains, but each in a different window.
        let scattered = summary(report(weather(rain: { step, member in step % 4 == member % 4 ? 3 : 0 })))
        XCTAssertTrue(text(scattered, .firstDays).contains("saati henüz net değil"), text(scattered, .firstDays))
    }

    func testSplitScenariosLowerAgreement() {
        let values: Values = { variable, step, member in
            if variable == .precipitation { return member < 15 ? 1 : 0 }
            return member % 2 == 0 ? 4 : 14
        }
        let report = report(values)
        XCTAssertEqual(ForecastConfidenceEngine().assess(report).agreement(.detailed), .low)
        let result = summary(report)
        XCTAssertTrue(text(result, .firstDays).contains("yağış ihtimali var ama kesin değil"))
        XCTAssertTrue(text(result, .firstDays).contains("O günün sıcaklığı konusunda senaryolar ayrışıyor."))
        XCTAssertTrue(text(result, .reliability).contains("İlk üç gün: senaryolar arasında önemli farklılık var."))
    }

    func testSteadyCoolingAndSharpDrop() {
        let report = report(days: 7, weather(high: { $0 < 3 ? 20 - Double($0) : 12 - Double($0 - 3) }))
        let meaning = MeteorologicalInterpretationEngine().interpret(report)
        XCTAssertEqual(meaning.temperatureTrend, .falling)
        XCTAssertEqual(meaning.sharpChanges.map(\.degrees), [-6])
        let result = summary(report)
        XCTAssertTrue(text(result, .overview).contains("Sıcaklıklar düşme eğiliminde: gündüz en yüksek değer 20 dereceden 10 dereceye doğru iniyor."),
                      text(result, .overview))
        XCTAssertTrue(text(result, .overview).contains("3 Aralık Perşembe günü sıcaklık bir önceki güne göre yaklaşık 6 derece düşüyor."),
                      text(result, .overview))
        XCTAssertTrue(text(result, .midRange).contains("giderek düşüyor"))
    }

    func testRainArrivingLater() {
        let result = summary(report(days: 7, weather(rain: { step, _ in step >= 12 && step < 20 ? 2 : 0 })))
        // The report is read on Monday 30 November: a bare "pazar" would sound like yesterday.
        XCTAssertTrue(text(result, .overview).contains("Yağış sinyalinin güçlü olduğu günler: 3 Aralık Perşembe ve 4 Aralık Cuma."),
                      text(result, .overview))
        XCTAssertTrue(text(result, .overview).contains("dördüncü günden itibaren artıyor"))
        XCTAssertTrue(text(result, .midRange).contains("3 Aralık Perşembe ve 4 Aralık Cuma günleri yağış bekleniyor."), text(result, .midRange))
        XCTAssertTrue(text(result, .advice).contains("Açık hava planı için bugün, yarın, 2 Aralık Çarşamba, 5 Aralık Cumartesi ve 6 Aralık Pazar günleri daha uygun görünüyor."),
                      text(result, .advice))
    }

    /// Rain stays likely on days 4–7 although fewer members show it: no "decreasing" next to "rain expected".
    func testWeakerButStillLikelyRainIsNotCalledDecreasing() {
        let values = weather(rain: { step, member in step < 12 || member < 22 ? 0.5 : 0 })
        XCTAssertEqual(MeteorologicalInterpretationEngine().interpret(report(days: 7, values)).rainTrend, .steady)
        let result = summary(report(days: 7, values))
        XCTAssertFalse(text(result, .overview).contains("azalıyor"), text(result, .overview))
        XCTAssertTrue(text(result, .midRange).contains("yağış bekleniyor. Beklenen miktarlar az."), text(result, .midRange))
    }

    func testDaysAfterAWeekAreOnlyATendency() {
        let result = summary(report(days: 16, weather(rain: { _, _ in 2 })))
        let section = result.section(.longRange)
        XCTAssertEqual(section?.title, "Uzun Vadeli Hava Eğilimi")
        XCTAssertEqual(section?.sentences.first, "Bu bölüm kesin günlük tahmin değil, yalnızca genel eğilim.")
        XCTAssertTrue(section!.text.contains("7 Aralık ile 15 Aralık arasında gündüz sıcaklığı çoğunlukla 12 derece civarında görünüyor."),
                      section!.text)
        XCTAssertTrue(section!.text.contains("Dönemin büyük bölümünde yağış sinyali var."))
        XCTAssertTrue(section!.text.contains("kısmi farklılık"), "never rated as a firm forecast this far ahead")
        for weekday in TurkishFormatting.weekdayNames {
            XCTAssertFalse(section!.text.lowercased().contains(weekday.lowercased() + " günü"), weekday)
        }
    }

    func testMissingRainIsNeverCalledDry() {
        let result = summary(report(days: 7, weather(rain: { _, _ in nil })))
        XCTAssertFalse(result.sections.isEmpty)
        let all = text(result)
        XCTAssertFalse(all.contains("yağış beklenmiyor"), all)
        XCTAssertFalse(all.contains("yağış sinyali yok"), all)
        XCTAssertFalse(all.contains("kuru"), all)
    }

    func testUpperAirTemperatureIsNotPresentedAsSurface() {
        let all = text(summary(report(weather(upper: -17))))
        XCTAssertFalse(all.contains("17"), all)
    }

    func testUnavailableTopicsAreStatedAndModelsAreNotClaimed() {
        let report = report(weather())
        XCTAssertEqual(ForecastConfidenceEngine().assess(report).modelAgreement, .insufficient)
        let all = text(summary(report))
        XCTAssertTrue(all.contains("Bu raporda henüz rüzgâr, nem, basınç ve kar bilgisi yok."))
        XCTAssertTrue(all.contains("mevsim normalleriyle de karşılaştıramıyorum"))
        XCTAssertTrue(all.contains("tek modele"))
        XCTAssertFalse(all.contains("modeller uyumlu"))
        XCTAssertTrue(all.contains("resmî uyarı değildir"))
        XCTAssertTrue(all.contains("NOAA"))
        XCTAssertFalse(all.contains("%"))
        XCTAssertFalse(all.contains("°"))
    }

    func testColdAndWetDoesNotGuessTheType() {
        let all = text(summary(report(weather(high: { _ in 1 }, low: { _ in -3 }, rain: { _, _ in 2 }))))
        XCTAssertTrue(all.contains("en düşük eksi 3 derece"), all)
        XCTAssertTrue(all.contains("yağmur mu kar mı olacağını bu veriyle söyleyemiyorum"))
        XCTAssertTrue(all.contains("kalın bir mont"))
        XCTAssertTrue(all.contains("su geçirmeyen bot"))
        XCTAssertFalse(all.contains("şemsiye"))
        XCTAssertFalse(all.contains("kar yağışı"))
    }

    /// The report is made late on the run's day: the morning is gone, and the data is old.
    func testStaleDataAndPassedHours() {
        let late = F.utc(2026, 11, 30, 19)   // 22.00 in Istanbul
        let report = report(now: late, weather(rain: { step, _ in step == 0 ? 20 : 0 }))
        XCTAssertTrue(report.days[0].isPartial)
        XCTAssertEqual(report.days[0].windowCount, 1)
        XCTAssertTrue(report.days[0].missingMembers.isEmpty)
        let result = summary(report)
        XCTAssertTrue(text(result, .firstDays).hasPrefix("Bugünün kalanında en yüksek 12, en düşük 8 derece; yağış beklenmiyor."),
                      text(result, .firstDays))
        XCTAssertTrue(text(result, .overview).contains("güncel olmayan veriye dayanıyor"))
        XCTAssertTrue(text(result, .reliability).contains("Elimdeki veri eski"))
        XCTAssertEqual(ForecastConfidenceEngine().assess(report).agreement(.detailed), .partial, "one step lower")
    }

    func testTooFewMembers() {
        let report = report(members: 5, weather())
        XCTAssertEqual(ForecastConfidenceEngine().assess(report).agreement(.detailed), .insufficient)
        let result = summary(report)
        XCTAssertEqual(result.section(.overview)?.sentences, ["İstanbul için güvenilir bir değerlendirme yapacak kadar veri yok."])
        XCTAssertNil(result.section(.firstDays))
        XCTAssertNil(result.section(.advice))
        XCTAssertTrue(text(result, .reliability).contains("veri yetersiz"))
    }
}
