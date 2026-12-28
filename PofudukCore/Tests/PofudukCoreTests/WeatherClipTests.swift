import XCTest
@testable import PofudukCore

final class WeatherClipTests: XCTestCase {
    private let engine = WeatherClipEngine()
    private let now = TestClock.date(hour: 20)   // Saturday, 14 November 2026

    /// Tomorrow is 15 November; `hours` says what each of its hours from 06.00 on brings, nil = no hourly data.
    private func snapshot(_ condition: WeatherCondition, chance: Int? = nil, low: Double = 8, high: Double = 15, wind: Double? = nil,
                          hours: ((Int) -> (WeatherCondition, Int))? = nil) -> WeatherSnapshot {
        let tomorrow = DailyForecast(date: TestClock.date(hour: 0, day: 15), minTemperature: low, maxTemperature: high,
                                     condition: condition, precipitationProbability: chance, maxWindKmh: wind)
        let hourly = hours.map { of in
            (0..<24).map { i -> HourlyForecast in
                let (sky, probability) = of(i)
                return HourlyForecast(time: TestClock.date(hour: 6, day: 15).addingTimeInterval(Double(i) * 3600), temperature: 10,
                                      feelsLike: 10, condition: sky, precipitationProbability: probability)
            }
        } ?? []
        return TestClock.snapshot(hourly: hourly, now: now, daily: [tomorrow])
    }

    private func clip(_ snapshot: WeatherSnapshot, _ recipient: ClipRecipient = .everyone, line: UInt = #line) throws -> WeatherClip {
        try XCTUnwrap(engine.clip(of: snapshot, for: recipient, now: now), line: line)
    }

    // MARK: What is said

    func testRainForEveryone() throws {
        let clip = try clip(snapshot(.rain, chance: 90, low: 10.3, high: 14.7))
        XCTAssertEqual(clip.sentences, ["Merhaba, ben Pofuduk!", "Yarın İstanbul'da yağmur var, hava en fazla 15 derece.",
                                        "Şemsiyeni yanına almayı unutma!", "Beni telefonuna ücretsiz yükleyebilirsin!"],
                       "his name once")
        XCTAssertEqual(clip.theme, .rainy)
        XCTAssertEqual(clip.place, "İstanbul")
        XCTAssertEqual(clip.date, "15 Kasım Pazar", "a clip is still around when \"yarın\" is over")
        XCTAssertEqual(clip.condition, "Yağmurlu")
        XCTAssertEqual(clip.temperatures, "10° / 15°")
    }

    func testSnowForMother() throws {
        let clip = try clip(snapshot(.snow, chance: 80, low: -7, high: -3.2), .mother)
        XCTAssertEqual(clip.sentences, ["Anneciğim, merhaba!", "Yarın İstanbul'da kar yağışı var, hava en fazla eksi 3 derece.",
                                        "Atkını ve bereni takmayı unutma!", "Seni çok seviyorum!",
                                        "Beni telefonuna ücretsiz yükleyebilirsin, adım Pofuduk!"])
        XCTAssertEqual(clip.temperatures, "−7° / −3°")
    }

    func testWhatIsOnlyPossibleIsCalledPossible() throws {
        let rain = try clip(snapshot(.rain, chance: 45))
        XCTAssertEqual(rain.sentences[1], "Yarın İstanbul'da yağmur ihtimali var, hava en fazla 15 derece.")
        XCTAssertEqual(rain.condition, "Yağış ihtimali")
        XCTAssertEqual(try clip(snapshot(.snow, chance: 45)).condition, "Kar ihtimali")
        // Cloudy as a whole, but with a chance that must not be kept back.
        XCTAssertEqual(try clip(snapshot(.cloudy, chance: 40)).sentences[1],
                       "Yarın İstanbul'da yağış ihtimali var, hava en fazla 15 derece.")
    }

    func testHoursDecide() throws {
        // Likely rain in the morning, snow only possible in the evening.
        let mixed = try clip(snapshot(.snow, chance: 90) { $0 < 3 ? (.rain, 80) : (12...14).contains($0) ? (.snow, 35) : (.cloudy, 0) })
        XCTAssertEqual(mixed.sentences[1], "Yarın İstanbul'da sabah yağmur, akşam kar yağışı ihtimali var, hava en fazla 15 derece.")
        XCTAssertEqual(mixed.theme, .rainy)
        // The day is called wet, but no hour is.
        let vague = try clip(snapshot(.rain, chance: 90) { _ in (.cloudy, 20) })
        XCTAssertEqual(vague.sentences[1], "Yarın İstanbul'da yağmur ihtimali var, hava en fazla 15 derece.")
        // The hours are dry: the chance of the day as a whole belongs to the night before.
        let dry = try clip(snapshot(.cloudy, chance: 70) { _ in (.cloudy, 5) })
        XCTAssertEqual(dry.sentences[1], "Yarın İstanbul'da hava bulutlu, en fazla 15 derece.")
    }

    func testItSaysWhenItFalls() throws {
        typealias Part = (WeatherCondition, Int)
        let dry: Part = (.cloudy, 0)
        let cases: [(morning: Part, afternoon: Part, evening: Part, said: String, card: String)] = [
            ((.rain, 80), dry, dry, "sabah yağmur", "Sabah yağmurlu"),
            ((.rain, 90), (.rain, 90), (.rain, 90), "gün boyu yağmur", "Yağmurlu"),
            ((.rain, 45), (.rain, 45), (.rain, 45), "gün boyu yağmur ihtimali", "Yağış ihtimali"),
            ((.rain, 80), dry, (.rain, 80), "sabah ve akşam yağmur", "Sabah ve akşam yağmurlu"),
            ((.rain, 80), dry, (.snow, 35), "sabah yağmur, akşam kar yağışı ihtimali", "Yağmurlu"),
            ((.rain, 80), dry, (.rain, 45), "sabah yağmur, akşam yağmur ihtimali", "Yağmurlu"),
            ((.rain, 80), (.snow, 80), (.rain, 80), "sabah ve akşam yağmur, öğlen kar yağışı", "Karlı"),
            (dry, dry, (.rain, 45), "akşam yağmur ihtimali", "Akşam yağış ihtimali"),
            (dry, (.snow, 45), dry, "öğlen kar yağışı ihtimali", "Öğlen kar ihtimali"),
            // Drizzle joins rain that is as likely, and nothing else.
            ((.drizzle, 80), (.rain, 80), dry, "sabah ve öğlen yağmur", "Sabah ve öğlen yağmurlu"),
            ((.drizzle, 80), (.rain, 45), dry, "sabah çisenti, öğlen yağmur ihtimali", "Çisenti"),
            ((.drizzle, 80), (.heavyRain, 80), dry, "sabah çisenti, öğlen kuvvetli yağmur", "Sağanak"),
            ((.drizzle, 80), dry, dry, "sabah çisenti", "Sabah çisenti"),
        ]
        for (morning, afternoon, evening, said, card) in cases {
            let clip = try clip(snapshot(.rain, chance: 90) { $0 < 6 ? morning : $0 < 12 ? afternoon : $0 < 18 ? evening : dry })
            XCTAssertEqual(clip.sentences[1], "Yarın İstanbul'da \(said) var, hava en fazla 15 derece.")
            XCTAssertEqual(clip.condition, card, said)
            for piece in VoiceChunker.pieces(SpokenWords.spoken(clip.sentences[1]).text, speed: VoicePlayback.modelSpeed(rate: 1)) {
                XCTAssertNotNil(VoiceAlphabet.ids(piece.text), said)
            }
        }
    }

    func testAFewWetHoursAreNotTheWholeDay() throws {
        // `wet` counts from 06.00: 5, 6 and 12 are 11.00, 12.00 and 18.00, one in each part of the day.
        func rain(_ chance: Int, in wet: Set<Int>) throws -> WeatherClip {
            try clip(snapshot(.rain, chance: 90) { wet.contains($0) ? (.rain, chance) : (.cloudy, 0) })
        }
        let few = try rain(80, in: [5, 6, 12])
        XCTAssertEqual(few.sentences[1], "Yarın İstanbul'da sabah, öğlen ve akşam yağmur var, hava en fazla 15 derece.")
        XCTAssertEqual(few.condition, "Yağmurlu")
        let possible = try rain(45, in: [5, 6, 12])
        XCTAssertEqual(possible.sentences[1], "Yarın İstanbul'da sabah, öğlen ve akşam yağmur ihtimali var, hava en fazla 15 derece.")
        XCTAssertEqual(possible.condition, "Yağış ihtimali")
        for piece in VoiceChunker.pieces(SpokenWords.spoken(few.sentences[1]).text, speed: VoicePlayback.modelSpeed(rate: 1)) {
            XCTAssertNotNil(VoiceAlphabet.ids(piece.text))
        }
        // Half of the 18 hours is enough, one less is not; the hours after midnight are another day.
        XCTAssertEqual(try rain(80, in: Set(4...12)).sentences[1], "Yarın İstanbul'da gün boyu yağmur var, hava en fazla 15 derece.")
        XCTAssertEqual(try rain(80, in: Set(5...12).union(18...23)).sentences[1], few.sentences[1])
        // Likely at 11, 12 and 18, merely possible in every other hour: only the possible lasts all day.
        let mixed = try clip(snapshot(.rain, chance: 90) { (.rain, [5, 6, 12].contains($0) ? 80 : 30) })
        XCTAssertEqual(mixed.sentences[1], few.sentences[1])
        let everyHour = try clip(snapshot(.rain, chance: 45) { _ in (.rain, 30) })
        XCTAssertEqual(everyHour.sentences[1], "Yarın İstanbul'da gün boyu yağmur ihtimali var, hava en fazla 15 derece.")
    }

    func testAPossibleStormDoesNotHideTheLikelyRainBesideIt() throws {
        // Both in the afternoon: rain at 13, a storm at 16.
        let rain = try clip(snapshot(.thunderstorm, chance: 80) { $0 == 7 ? (.rain, 80) : $0 == 10 ? (.thunderstorm, 35) : (.cloudy, 0) })
        XCTAssertEqual(rain.sentences[1], "Yarın İstanbul'da öğlen yağmur var, hava en fazla 15 derece.")
        XCTAssertEqual(rain.condition, "Öğlen yağmurlu")
        XCTAssertEqual(rain.theme, .rainy)
        let storm = try clip(snapshot(.thunderstorm, chance: 80) { $0 == 7 ? (.rain, 80) : $0 == 10 ? (.thunderstorm, 70) : (.cloudy, 0) })
        XCTAssertEqual(storm.sentences[1], "Yarın İstanbul'da öğlen gök gürültülü sağanak var, hava en fazla 15 derece.")
        XCTAssertEqual(storm.condition, "Öğlen gök gürültülü")
        XCTAssertEqual(storm.theme, .stormy)
    }

    func testTheHoursAfterMidnightAreAnotherDay() throws {
        var home = snapshot(.cloudy, chance: 5) { $0 >= 18 ? (.rain, 90) : (.cloudy, 0) }
        let dry = "Yarın İstanbul'da hava bulutlu, en fazla 15 derece."
        XCTAssertEqual(try clip(home).sentences[1], dry)
        XCTAssertEqual(try clip(home).condition, "Bulutlu")
        // Tonight is wet too, which makes the day as a whole "rainy".
        home.daily[0].condition = .rain
        home.hourly += (0..<6).map {
            HourlyForecast(time: TestClock.date(hour: $0, day: 15), temperature: 10, feelsLike: 10, condition: .rain, precipitationProbability: 90)
        }
        XCTAssertEqual(try clip(home).sentences[1], dry)
        XCTAssertEqual(try clip(home).theme, .cloudy)
    }

    func testADryDayIsNamedAfterMostOfIt() throws {
        // Fog before dawn makes the day as a whole "foggy".
        let sunny = try clip(snapshot(.fog, chance: 0) { _ in (.clear, 0) })
        XCTAssertEqual(sunny.sentences[1], "Yarın İstanbul'da hava güneşli, en fazla 15 derece.")
        XCTAssertEqual(sunny.sentences[2], "Güzel bir gün seni bekliyor!")
        XCTAssertEqual(sunny.condition, "Güneşli")
        XCTAssertEqual(sunny.theme, .sunny)
    }

    func testAPlaceWithoutANameIsNotForOthers() {
        var place = snapshot(.clear).place
        XCTAssertTrue(PlaceMention.hasName(place))
        for name in [PlaceMention.unnamedHere, PlaceMention.unnamedPlace] {
            place.name = name
            XCTAssertFalse(PlaceMention.hasName(place))
        }
    }

    func testDryDays() throws {
        let sunny = try clip(snapshot(.clear, chance: 0, high: 24))
        XCTAssertEqual(sunny.sentences[1], "Yarın İstanbul'da hava güneşli, en fazla 24 derece.")
        XCTAssertEqual(sunny.sentences[2], "Güneş gözlüğünü takmayı unutma!")
        XCTAssertEqual(sunny.theme, .sunny)
        XCTAssertEqual(try clip(snapshot(.clear, chance: 0, high: 34)).sentences[2], "Bol bol su içmeyi unutma!")
        XCTAssertEqual(try clip(snapshot(.clear, chance: 0, high: 4)).sentences[2], "Sıkı giyinmeyi unutma!")
        XCTAssertEqual(try clip(snapshot(.partlyCloudy, chance: 0)).condition, "Parçalı bulutlu")
        let windy = try clip(snapshot(.clear, chance: 0, wind: 45))
        XCTAssertEqual(windy.theme, .windy)
        XCTAssertEqual(windy.sentences[2], "Rüzgâra dikkat et, şapkan uçmasın!")
    }

    func testThemes() throws {
        let expected: [WeatherCondition: WeatherTheme] = [
            .thunderstorm: .stormy, .hail: .stormy, .sleet: .snowy, .drizzle: .rainy, .heavyRain: .rainy, .fog: .cloudy,
            .windy: .windy, .partlyCloudy: .sunny,
        ]
        for (condition, theme) in expected {
            XCTAssertEqual(try clip(snapshot(condition, chance: condition.isPrecipitation ? 80 : 0)).theme, theme, "\(condition)")
        }
    }

    func testOnlyTheCityIsNamed() throws {
        var home = snapshot(.cloudy, chance: 0)
        home.place.district = "Kadıköy"
        let clip = try clip(home)
        XCTAssertEqual(clip.place, "İstanbul")
        XCTAssertFalse(clip.sentences.contains { $0.contains("Kadıköy") })
    }

    func testNoClipWithoutTomorrow() {
        XCTAssertNil(engine.clip(of: TestClock.snapshot(hourly: [], now: now), for: .everyone, now: now))
    }

    func testTheVoiceKnowsEveryLetter() throws {
        let conditions: [WeatherCondition] = [.clear, .partlyCloudy, .cloudy, .fog, .drizzle, .rain, .heavyRain, .thunderstorm, .snow,
                                              .sleet, .hail, .windy]
        for condition in conditions {
            for chance in [0, 45, 90] {
                for recipient in ClipRecipient.allCases {
                    for sentence in try clip(snapshot(condition, chance: chance, high: -12), recipient).sentences {
                        let pieces = VoiceChunker.pieces(SpokenWords.spoken(sentence).text, speed: VoicePlayback.modelSpeed(rate: 1))
                        XCTAssertFalse(pieces.isEmpty, sentence)
                        XCTAssertTrue(pieces.allSatisfy { VoiceAlphabet.ids($0.text) != nil }, sentence)
                    }
                }
            }
        }
    }

    // MARK: Whose forecast

    private struct OpenMeteo: WeatherProvider {
        let source = WeatherDataSource.openMeteo
        let maxForecastDays = 7
        let answer: WeatherSnapshot
        func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot { answer }
    }

    func testAlwaysOpenMeteosForecast() async throws {
        let forecast = ClipForecast(openMeteo: OpenMeteo(answer: snapshot(.snow, chance: 90)))
        func told(_ home: WeatherSnapshot) async throws -> WeatherCondition? {
            try await forecast.snapshot(for: home, now: now).daily.first?.condition
        }
        let own = snapshot(.rain, chance: 90)
        var checked = own
        checked.crossCheckSource = .appleWeather
        let apple = TestClock.snapshot(hourly: [], now: now, daily: own.daily, source: .appleWeather)
        let old = TestClock.snapshot(hourly: [], now: now, daily: own.daily, retrievedAt: now.addingTimeInterval(-7200))
        let answers = [try await told(own), try await told(checked), try await told(apple), try await told(old)]
        XCTAssertEqual(answers, [.rain, .snow, .snow, .snow])
    }

    // MARK: When it is heard

    /// A second per sentence, its words evenly spread.
    private func voice(_ sentence: String) -> (text: SpokenWordsText, voice: VoiceSentence) {
        let text = SpokenWords.spoken(sentence)
        var pieces: [PofudukCore.TextRange] = []
        for word in text.words where pieces.last != word.subtitle { pieces.append(word.subtitle) }
        let rate = VoicePlayback.playbackRate
        return (text, VoiceSentence(samples: [Int16](repeating: 1_000, count: rate),
                                    words: pieces.enumerated().map { VoiceWordTime(sample: $0 * rate / pieces.count, subtitle: $1) }))
    }

    private func timeline() throws -> ClipTimeline {
        let clip = try clip(snapshot(.rain, chance: 90))
        return ClipTimeline(clip: clip, spoken: clip.sentences.map(voice))
    }

    func testOneAfterTheOther() throws {
        let timeline = try timeline()
        for (sentence, from) in zip(timeline.sentences, [0.7, 2.05, 3.4, 4.75]) { XCTAssertEqual(sentence.from, from, accuracy: 1e-9) }
        XCTAssertEqual(timeline.nameAt, 4.75, accuracy: 1e-9)
        XCTAssertEqual(timeline.duration, 5.75 + 1.6, accuracy: 1e-9)
        XCTAssertEqual(timeline.samples.count, Int(timeline.duration * 48_000))
        func heard(_ at: Double) -> Int16 { timeline.samples[Int(at * 48_000)] }
        XCTAssertEqual(heard(0.3), 0, "it begins with a silent smile")
        XCTAssertEqual(heard(1.2), 1_000)
        XCTAssertEqual(heard(1.9), 0, "a pause between the sentences")
        XCTAssertEqual(heard(2.5), 1_000)
        XCTAssertEqual(heard(4.9), 1_000, "the invitation")
        XCTAssertEqual(heard(5.8), 0, "no giggle")
        XCTAssertEqual(heard(timeline.duration - 0.1), 0)
        for (change, at) in zip(timeline.changes, [0.7, 5.87]) { XCTAssertEqual(change, at, accuracy: 1e-9) }
        XCTAssertEqual(timeline.changes.count, 2)
    }

    func testPicturesFollowTheSound() throws {
        let timeline = try timeline()
        let smile = timeline.moment(at: 0.3)
        XCTAssertNil(smile.sentence)
        XCTAssertEqual(smile.appearance.mood, .happy)
        XCTAssertNil(smile.appearance.speechCue)

        // "Yarın İstanbul'da yağmur var, hava en fazla 15 derece.": nine pieces, the eighth is "15".
        let number = timeline.moment(at: 2.05 + 7.5 / 9)
        XCTAssertEqual(number.appearance.mood, .speaking)
        let text = try XCTUnwrap(number.sentence?.text), range = try XCTUnwrap(number.spoken)
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: range.location, length: range.length)), "15")
        XCTAssertEqual(number.appearance.speechCue?.word, "onbeş", "the mouth says the number")
        XCTAssertEqual(number.sentenceAge, 7.5 / 9, accuracy: 1e-9)

        let pause = timeline.moment(at: 3.2)
        XCTAssertEqual(pause.sentence?.text, "Yarın İstanbul'da yağmur var, hava en fazla 15 derece.", "it stays until the next one")
        XCTAssertNil(pause.spoken)
        XCTAssertNil(pause.outroAge)

        // The app's name comes with the invitation, whose words are followed like all the others.
        let inviting = timeline.moment(at: timeline.nameAt + 0.5)
        XCTAssertEqual(inviting.appearance.mood, .speaking)
        XCTAssertEqual(inviting.sentence?.text, ClipRecipient.everyone.invitation)
        XCTAssertNotNil(inviting.spoken)
        XCTAssertEqual(try XCTUnwrap(inviting.outroAge), 0.5, accuracy: 1e-9)

        let outro = timeline.moment(at: timeline.duration - 0.1)
        XCTAssertEqual(outro.appearance.mood, .celebrating)
        XCTAssertEqual(outro.sentence?.text, ClipRecipient.everyone.invitation, "it stays to be read")
        XCTAssertNil(outro.spoken)
        XCTAssertEqual(try XCTUnwrap(outro.outroAge), 2.5, accuracy: 1e-9)
        // He does not laugh in a video.
        XCTAssertTrue(stride(from: 0, to: timeline.duration, by: 0.1).allSatisfy { timeline.moment(at: $0).appearance.tapReaction == nil })
    }

    // MARK: What goes along with it

    /// Word for word the message of the Android app. The picture names the source too, but a link in it cannot be tapped.
    func testTheMessageNamesTheDataSource() {
        XCTAssertEqual(WeatherClipTexts.message, "Pofuduk'tan sana hava durumu ☁️ (Hava verisi: https://open-meteo.com)")
        XCTAssertTrue(WeatherClipTexts.credit.lowercased().contains("open-meteo.com"))
    }

    // MARK: Another sample rate

    private func tone(_ hertz: Double, _ rate: Int) -> [Int16] {
        (0..<(rate / 4)).map { Int16(20_000 * sin(2 * Double.pi * hertz * Double($0) / Double(rate))) }
    }

    private func loudness(_ sound: [Double]) -> Double {
        let middle = sound.dropFirst(500).dropLast(500)
        return (middle.reduce(0) { $0 + $1 * $1 } / Double(middle.count)).squareRoot()
    }

    func testTonesComeThrough() {
        for hertz in [200.0, 3_000, 12_000] {
            let made = ClipSounds.resampled(tone(hertz, 56_640), from: 56_640, to: 48_000), ideal = tone(hertz, 48_000)
            XCTAssertEqual(made.count, 12_000)
            let error = loudness(zip(made, ideal).map { Double($0) - Double($1) })
            XCTAssertGreaterThan(20 * log10(14_142 / error), 80, "\(hertz) Hz")
        }
        // Above half the new rate: gone, not heard as another tone.
        let gone = loudness(ClipSounds.resampled(tone(26_000, 56_640), from: 56_640, to: 48_000).map(Double.init))
        XCTAssertLessThan(20 * log10(max(gone, 0.1) / 14_142), -70)
    }
}
