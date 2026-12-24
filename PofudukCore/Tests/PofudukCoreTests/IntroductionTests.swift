import XCTest
@testable import PofudukCore

/// "Ben Pofuduk" is said once, with the first forecast he tells on a phone.
final class IntroductionTests: XCTestCase {
    private func briefing(_ scenario: MockWeatherData.Scenario = .sunny, hour: Int = 15, style: PersonalityStyle = .friendly,
                          introducing: Bool) -> Briefing {
        let now = TestClock.date(hour: hour)
        let analysis = WeatherSummaryEngine().analyze(MockWeatherData.snapshot(scenario, now: now), now: now)
        return CharacterPersonalityEngine(style: style).briefing(for: analysis, introducing: introducing)
    }

    func testAKnownPofudukGoesStraightToTheWeather() {
        XCTAssertEqual(briefing(introducing: false).sentences[0], "İyi günler! Senin için hava durumunu inceledim.")
        XCTAssertEqual(briefing(hour: 23, introducing: false).sentences[0], "Merhaba! Senin için hava durumunu inceledim.")
        XCTAssertEqual(briefing(style: .playful, introducing: false).sentences[0], "İyi günler! Bulutlarla konuştum bile.")
        for style in PersonalityStyle.allCases {
            for scenario in MockWeatherData.Scenario.allCases {
                let told = briefing(scenario, style: style, introducing: false)
                XCTAssertFalse(told.fullText.contains("Pofuduk"), told.fullText)
                XCTAssertFalse(told.introduces)
            }
        }
    }

    func testTheFirstForecastSaysWhoIsTalkingInEveryStyleAndWeather() {
        XCTAssertEqual(briefing(introducing: true).sentences[0], "İyi günler! Ben Pofuduk, havayı senin için kontrol ettim.")
        XCTAssertEqual(briefing(style: .playful, introducing: true).sentences[0], "İyi günler! Ben Pofuduk, bulutlarla konuştum bile.")
        XCTAssertEqual(briefing(hour: 18, style: .calm, introducing: true).sentences[0],
                       "İyi akşamlar. Ben Pofuduk. Bu akşamın ve yarının havasına birlikte bakalım.")
        XCTAssertEqual(briefing(.stormy, introducing: true).sentences[0], "İyi günler. Ben Pofuduk.", "calm in a storm")
        for style in PersonalityStyle.allCases {
            for scenario in MockWeatherData.Scenario.allCases {
                let first = briefing(scenario, style: style, introducing: true), later = briefing(scenario, style: style, introducing: false)
                XCTAssertTrue(first.introduces)
                XCTAssertTrue(first.sentences[0].contains("Ben Pofuduk"), first.sentences[0])
                XCTAssertEqual(first.onceKnown, later, "told again: the same weather without the introduction")
                XCTAssertEqual(later.onceKnown, later)
            }
        }
    }

    func testTheMorningGreetingIntroducesHimToo() {
        let now = TestClock.date(hour: 8)
        func morning(_ scenario: MockWeatherData.Scenario, introducing: Bool) -> Briefing {
            let snapshot = MockWeatherData.snapshot(scenario, now: now)
            return MorningBriefingEngine().briefing(snapshot: snapshot, analysis: WeatherSummaryEngine().analyze(snapshot, now: now),
                                                    clothing: nil, now: now, introducing: introducing)
        }
        XCTAssertEqual(morning(.sunny, introducing: true).sentences[0], "Günaydın! Ben Pofuduk.")
        XCTAssertTrue(morning(.sunny, introducing: true).introduces)
        XCTAssertEqual(morning(.stormy, introducing: true).sentences[0], "Günaydın. Ben Pofuduk.")
        XCTAssertEqual(morning(.sunny, introducing: false).sentences[0], "Günaydın!")
        XCTAssertEqual(morning(.sunny, introducing: true).onceKnown, morning(.sunny, introducing: false))
        XCTAssertEqual(morning(.stormy, introducing: true).onceKnown, morning(.stormy, introducing: false))
    }

    func testWithoutAPlaceHeSaysWhoHeIsOnlyToANewUser() {
        let engine = CharacterPersonalityEngine()
        XCTAssertEqual(engine.locationNeededBriefing(introducing: true).sentences[0], "Merhaba! Ben Pofuduk.")
        XCTAssertEqual(engine.locationNeededBriefing().sentences[0], "Merhaba!")
        XCTAssertEqual(engine.locationNeededBriefing(introducing: true).onceKnown, engine.locationNeededBriefing())
    }

    func testItIsRememberedOnThePhone() {
        let suite = "IntroductionTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = IntroductionStore(defaults: defaults, knowsUser: false)
        XCTAssertFalse(store.isDone)
        // The app was closed before he spoke, but the place is kept already: still a new user.
        XCTAssertFalse(IntroductionStore(defaults: defaults, knowsUser: true).isDone)
        store.markDone()
        XCTAssertTrue(IntroductionStore(defaults: defaults, knowsUser: false).isDone)
        store.reset()
        XCTAssertFalse(IntroductionStore(defaults: defaults, knowsUser: true).isDone, "Verilerimi sil")
        defaults.removePersistentDomain(forName: suite)
        XCTAssertTrue(IntroductionStore(defaults: defaults, knowsUser: true).isDone, "an update: an older version has said it")
        defaults.removePersistentDomain(forName: suite)
    }
}
