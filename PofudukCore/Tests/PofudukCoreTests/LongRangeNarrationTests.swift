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

        XCTAssertEqual(narration.parts.map(\.kind), [.overview, .firstDays, .midRange, .longRange, .reliability, .advice])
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

    /// The data has no wind: the narration may only say that, never describe wind.
    func testWindIsOnlyMentionedAsMissing() async throws {
        let narration = LongRangeNarration(try await demoAnalysis())
        let windSentences = narration.parts.flatMap(\.sentences).filter { $0.lowercased().contains("rüzgâr") }
        XCTAssertFalse(windSentences.isEmpty, "The listener is told that wind data is missing")
        for sentence in windSentences {
            XCTAssertTrue(sentence.contains("yok") || sentence.contains("olmadığı"), sentence)
        }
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
