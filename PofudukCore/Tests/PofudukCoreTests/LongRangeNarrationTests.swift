import XCTest
@testable import PofudukCore

final class LongRangeNarrationTests: XCTestCase {
    private let now = LongRangeFixtures.utc(2026, 11, 30, 2)

    private func demoAnalysis() async throws -> LongRangeAnalysis {
        let now = self.now
        return try await LongRangeForecastService.demo(now: { now }).analysis(for: MockWeatherData.istanbul)
    }

    func testPartsFollowTheSpokenOrderAndLeaveTheSourcesOut() async throws {
        let narration = LongRangeNarration(try await demoAnalysis())

        // The sample has wind but no notable pressure change or humidity, so there is no atmosphere part.
        XCTAssertEqual(narration.parts.map(\.kind), [.overview, .firstDays, .midRange, .longRange, .wind, .reliability, .advice])
        XCTAssertFalse(narration.parts.contains { $0.kind == .sources })
        // Every part opens with its own title, then says the report's sentences unchanged.
        let analysis = try await demoAnalysis()
        for part in narration.parts {
            XCTAssertEqual(part.sentences.first(where: { $0 != LongRangeForecastService.demoNotice }), part.title, "\(part.kind)")
            XCTAssertTrue(part.title.hasSuffix("."), part.title)
            let section = try XCTUnwrap(analysis.summary.section(part.kind))
            XCTAssertEqual(Array(part.sentences.suffix(section.sentences.count)), section.sentences, "\(part.kind)")
        }
    }

    func testSampleDataIsSaidFirstAndOnlyForSampleData() async throws {
        var analysis = try await demoAnalysis()
        let sample = LongRangeNarration(analysis)
        XCTAssertEqual(sample.parts.first?.sentences.first, LongRangeForecastService.demoNotice)
        XCTAssertEqual(sample.parts.dropFirst().flatMap(\.sentences).filter { $0 == LongRangeForecastService.demoNotice }.count, 0)

        analysis.isDemo = false
        let real = LongRangeNarration(analysis)
        XCTAssertEqual(real.parts.first?.sentences.first, "Genel hava görünümü.")
        XCTAssertFalse(real.parts.flatMap(\.sentences).contains(LongRangeForecastService.demoNotice))
    }

    /// Wind is told from the report, and the report admits that it has no gusts.
    func testWindIsToldFromTheReportAndAdmitsItHasNoGusts() async throws {
        let analysis = try await demoAnalysis()
        let narration = LongRangeNarration(analysis)
        let wind = try XCTUnwrap(narration.parts.first { $0.kind == .wind })

        XCTAssertEqual(wind.sentences.first, "Rüzgâr.")
        XCTAssertEqual(Array(wind.sentences.dropFirst()), analysis.summary.section(.wind)?.sentences)
        XCTAssertTrue(wind.sentences.contains("Rüzgâr hamlesi bilgisi yok; ani sert esintiler bu değerlerde görünmeyebilir."))
        // The sample has wind, so nobody says that wind data is missing.
        XCTAssertFalse(narration.parts.flatMap(\.sentences).contains { $0.contains("Bu raporda henüz rüzgâr") })
    }

    /// Wind and pressure sit between the long-range trend and the uncertainty, in that order.
    func testWindAndAtmosphereComeAfterTheTrendAndBeforeTheUncertainty() async throws {
        var analysis = try await demoAnalysis()
        analysis.summary.sections.append(.init(kind: .atmosphere, title: "Önemli atmosferik değişimler",
                                               sentences: ["Basınç yarın kadar yaklaşık 8 hektopaskal düşüyor."]))
        let kinds = LongRangeNarration(analysis).parts.map(\.kind)
        XCTAssertEqual(kinds, [.overview, .firstDays, .midRange, .longRange, .wind, .atmosphere, .reliability, .advice])
        XCTAssertEqual(LongRangeNarration(analysis).parts[5].sentences.first, "Önemli atmosferik değişimler.")
    }

    func testBriefingCarriesTheRestAsFollowUpsAndKeepsTheWholeText() async throws {
        let narration = LongRangeNarration(try await demoAnalysis())
        let briefing = try XCTUnwrap(narration.briefing(theme: .cloudy))

        XCTAssertEqual(briefing.sentences, narration.parts[0].sentences)
        XCTAssertEqual(briefing.followUps.map(\.sentences), narration.parts.dropFirst().map(\.sentences))
        XCTAssertEqual(briefing.theme, .cloudy)
        // The text that can be read again is everything that is said.
        XCTAssertEqual(briefing.fullText, narration.parts.flatMap(\.sentences).joined(separator: " "))
        XCTAssertTrue(briefing.followUps.allSatisfy { $0.followUps.isEmpty })
    }

    func testNothingToTellGivesNoBriefing() async throws {
        var analysis = try await demoAnalysis()
        analysis.summary.sections = []
        let narration = LongRangeNarration(analysis)
        XCTAssertTrue(narration.parts.isEmpty)
        XCTAssertNil(narration.briefing(theme: .cloudy))
    }

    func testPlainBriefingIsUnchanged() {
        let briefing = Briefing(sentences: ["Bir.", "İki."], restingMood: .idle, theme: .sunny)
        XCTAssertTrue(briefing.followUps.isEmpty)
        XCTAssertEqual(briefing.fullText, "Bir. İki.")
    }
}
