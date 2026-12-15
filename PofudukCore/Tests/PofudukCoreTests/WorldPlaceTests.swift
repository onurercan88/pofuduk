import XCTest
@testable import PofudukCore

/// Owner's report: "Düsseldorf'ta hava nasıl?" was answered with Istanbul's weather. Places outside the 81 provinces
/// are read from the offline city list, or looked up by the app; none is ever swapped for another.
final class WorldPlaceTests: XCTestCase {
    private let parser = WeatherQueryParser()
    private let now = TestClock.date(hour: 9)

    // MARK: - The city list

    func testTheListIsSane() {
        let cities = WorldCities.all
        XCTAssertGreaterThan(cities.count, 200)
        XCTAssertEqual(Set(cities.map(\.name)).count, cities.count, "a name twice")

        var seen: [String: String] = [:]
        let provinces = Set(TurkishProvinces.all.map { TurkishProvinces.normalize($0.name) })
        for city in cities {
            XCTAssertNotNil(TimeZone(identifier: city.timeZoneIdentifier), "\(city.name): \(city.timeZoneIdentifier)")
            XCTAssertTrue((-90...90).contains(city.coordinate.latitude), city.name)
            XCTAssertTrue((-180...180).contains(city.coordinate.longitude), city.name)
            XCTAssertFalse(city.forms.isEmpty, city.name)
            XCTAssertFalse(city.country.isEmpty, city.name)
            for form in city.forms {
                XCTAssertEqual(form, WorldCities.normalize(form), "\(form) is not normalized")
                XCTAssertTrue(form.allSatisfy { $0.isASCII && ($0.isLetter || $0 == " ") }, "\(form) has other characters")
                XCTAssertFalse(provinces.contains(form), "\(form) is also a province")
                XCTAssertNil(seen[form], "\(form): \(city.name) and \(seen[form] ?? "")")
                seen[form] = city.name
            }
        }
    }

    func testEveryCityIsFoundByEachOfItsSpellings() {
        for city in WorldCities.all {
            for form in city.forms {
                let intent = parser.parse("\(form)'da hava nasıl")
                XCTAssertEqual(intent.namedPlace?.name, city.name, form)
                XCTAssertNil(intent.province, form)
                XCTAssertNil(intent.placeMention, form)
            }
        }
    }

    func testTheLocationPickerFindsCitiesByNameSpellingOrCountry() {
        func names(_ query: String, _ region: WorldCities.Region) -> [String] {
            WorldCities.search(query, in: region).map(\.name)
        }
        XCTAssertEqual(names("londra", .europe), ["Londra"])
        XCTAssertEqual(names("London", .europe), ["Londra"])
        XCTAssertTrue(names("Almanya", .europe).contains("Düsseldorf"))
        XCTAssertTrue(names("londra", .asia).isEmpty)
        XCTAssertTrue(names("japonya", .asia).contains("Tokyo"))
        XCTAssertEqual(WorldCities.Region.allCases.reduce(0) { $0 + WorldCities.search("", in: $1).count },
                       WorldCities.all.count)
    }

    func testAPlaceCarriesWhatTheForecastNeeds() throws {
        let place = try XCTUnwrap(parser.parse("Düsseldorf'ta hava nasıl?").namedPlace)
        XCTAssertEqual(place.name, "Düsseldorf")
        XCTAssertEqual(place.timeZoneIdentifier, "Europe/Berlin")
        XCTAssertEqual(place.coordinate.latitude, 51.23, accuracy: 0.01)
        XCTAssertEqual(place.source, .manual)
        XCTAssertNil(place.province, "not a Turkish province: no MGM warnings, no traffic")
    }

    // MARK: - Questions that name a city

    func testCitiesInTheWayPeopleWrite() {
        let questions: [(String, String)] = [
            ("Düsseldorf'ta hava nasıl?", "Düsseldorf"), ("düsseldorf da hava nasıl", "Düsseldorf"),
            ("Dusseldorfta yağmur var mı", "Düsseldorf"), ("Londra'da yarın hava nasıl", "Londra"),
            ("London'da hava", "Londra"), ("Tokyo'da kar var mı", "Tokyo"), ("Kuala Lumpur'da hava nasıl", "Kuala Lumpur"),
            ("Tel Aviv'de yağmur yağıyor mu", "Tel Aviv"), ("Moskova'da kar var mı", "Moskova"),
            ("New York'ta hava nasıl", "New York"), ("Berlin için hava nasıl", "Berlin"), ("Paris hava durumu", "Paris"),
            ("Bakü'de bugün hava nasıl", "Bakü"), ("Münih'te hava", "Münih"), ("Munich'te hava", "Münih"),
            ("Köln'de yağmur var mı", "Köln"), ("Dubai'de hava kaç derece", "Dubai"),
        ]
        for (question, name) in questions {
            let intent = parser.parse(question)
            XCTAssertEqual(intent.namedPlace?.name, name, question)
            XCTAssertNil(intent.placeMention, question)
            XCTAssertFalse(intent.isFollowUp, question)
        }
    }

    func testTheDestinationWins() {
        let intent = parser.parse("İstanbul'dan Londra'ya gideceğim")
        XCTAssertEqual(intent.namedPlace?.name, "Londra")
        XCTAssertNil(intent.province)
        // The other way round: a province is the destination.
        let home = parser.parse("Londra'dan Ankara'ya gideceğim")
        XCTAssertEqual(home.province?.name, "Ankara")
        XCTAssertNil(home.namedPlace)
        XCTAssertEqual(parser.parse("Yarın Ankara'dan Berlin'e gideceğim").namedPlace?.name, "Berlin")
    }

    func testWordsThatOnlyStartLikeACityAreNot() {
        for question in ["Sam yeli var mı", "Romatizma için hava nasıl", "Hamburger yerken hava nasıl", "Parisli arkadaşım var hava nasıl",
                         "Portokal suyu içerken hava nasıl", "Roman okuyacağım hava nasıl", "Bonnie ile hava nasıl"] {
            XCTAssertNil(parser.parse(question).namedPlace, question)
        }
        // "Şam" the city is asked by its other names; the word itself is a wind.
        XCTAssertEqual(parser.parse("Dimaşk'ta hava nasıl").namedPlace?.name, "Şam")
    }

    func testABareCityIsAFollowUp() {
        let intent = parser.parse("Peki Londra?")
        XCTAssertEqual(intent.namedPlace?.name, "Londra")
        XCTAssertFalse(intent.hasTopic, "keeps the topic of the conversation")
        XCTAssertEqual(parser.parse("Tel Aviv?").topic, .overview)
    }

    func testTheConversationKeepsTheCityUntilAnotherPlaceIsNamed() {
        var conversation = ConversationManager()
        XCTAssertEqual(conversation.interpret("Londra'da hava nasıl?", now: now).namedPlace?.name, "Londra")

        let tomorrow = conversation.interpret("Peki yarın?", now: now)
        XCTAssertEqual(tomorrow.namedPlace?.name, "Londra")
        XCTAssertNil(tomorrow.province)

        let ankara = conversation.interpret("Peki Ankara?", now: now)
        XCTAssertEqual(ankara.province?.name, "Ankara")
        XCTAssertNil(ankara.namedPlace, "one place at a time")

        let afterwards = conversation.interpret("Peki akşam?", now: now)
        XCTAssertEqual(afterwards.province?.name, "Ankara")
        XCTAssertNil(afterwards.namedPlace)
    }

    func testAnAnswerForACityNamesIt() throws {
        var conversation = ConversationManager()
        let query = conversation.interpret("Düsseldorf'ta hava nasıl?", now: now)
        let place = try XCTUnwrap(query.namedPlace)
        let snapshot = MockWeatherData.snapshot(.sunny, now: now, place: place)
        let answer = WeatherAnswerEngine().answer(query, snapshot: snapshot, now: now)
        XCTAssertEqual(answer.sentences.first, "Düsseldorf için bakıyorum.")
        XCTAssertTrue(answer.sentences.joined(separator: " ").contains("Düsseldorf'ta"), "the forecast is the city's own")

        // A question about the place the user is in is not announced.
        var plain = ConversationManager()
        let here = plain.interpret("Hava nasıl?", now: now)
        XCTAssertNotEqual(WeatherAnswerEngine().answer(here, snapshot: MockWeatherData.snapshot(.sunny, now: now), now: now)
            .sentences.first, "İstanbul için bakıyorum.")
        // A greeting names no place.
        let greeting = plain.interpret("Merhaba Londra", now: now)
        XCTAssertFalse(WeatherAnswerEngine().answer(greeting, snapshot: snapshot, now: now).sentences.contains { $0.contains("için bakıyorum") })
    }

    func testTheOutlookOfACityOpensItsOwnScreen() throws {
        var conversation = ConversationManager()
        let query = conversation.interpret("Kars'ta kar ne zaman yağacak?", now: now)
        XCTAssertNil(query.namedPlace)

        var london = ConversationManager()
        let abroad = london.interpret("Londra'da kar ne zaman yağacak?", now: now)
        let place = try XCTUnwrap(abroad.namedPlace)
        let days = (1...15).map { offset -> OutlookDay in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = place.timeZone
            return OutlookDay(date: calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!,
                              rainChance: 30, snowChance: 0)
        }
        let snapshot = MockWeatherData.snapshot(.sunny, now: now, place: place)
        let answer = WeatherAnswerEngine().answer(abroad, snapshot: snapshot, now: now, longRange: days)
        XCTAssertEqual(answer.action, .openLongRange(place))
        XCTAssertEqual(answer.sentences.first, "Londra için bakıyorum.")
    }

    // MARK: - Names no list knows

    func testANameWithAnApostropheIsLookedUp() {
        for (question, name) in [("Kadıköy'de hava nasıl", "Kadıköy"), ("Yarın Kadıköy'e gideceğim", "Kadıköy"),
                                 ("Lüleburgaz'da kar var mı", "Lüleburgaz")] {
            let intent = parser.parse(question)
            XCTAssertEqual(intent.placeMention, name, question)
            XCTAssertFalse(intent.placeMentionIsGuess, question)
            XCTAssertNil(intent.namedPlace, question)
            XCTAssertFalse(intent.isFollowUp, "a named place is not a follow-up: " + question)
        }
        XCTAssertNil(parser.parse("Iğdır'da hava nasıl").placeMention, "a province needs no lookup")
    }

    func testAWordWithoutAnApostropheIsOnlyAGuess() {
        for (question, name) in [("kadıköy de yağmur var mı", "Kadıköy"), ("Esenler için hava nasıl", "Esenler"),
                                 ("Esenler hava durumu nasıl", "Esenler"), ("bodrum da hava nasıl", "Bodrum"),
                                 // As people type: no apostrophe, or no ending at all.
                                 ("kadıköyde hava nasıl", "Kadıköy"), ("kadikoyde hava nasil", "Kadikoy"),
                                 ("kadıköy hava nasıl", "Kadıköy"), ("bodrumda yağmur var mı", "Bodrum"),
                                 ("kaşta hava nasıl", "Kaş"), ("urla yarın hava nasıl", "Urla"),
                                 ("gökçeada da hava nasıl", "Gökçeada"), ("lüleburgazda kar var mı", "Lüleburgaz")] {
            let intent = parser.parse(question)
            XCTAssertEqual(intent.placeMention, name, question)
            XCTAssertTrue(intent.placeMentionIsGuess, question)
            XCTAssertNil(intent.namedPlace, question)
        }
    }

    func testWordsThatAreNotPlacesAreNotLookedUp() {
        for question in ["Hava nasıl?", "Bugün de hava nasıl", "Yarın da yağmur var mı", "Sen de hava durumu nasıl",
                         "Akşam hava nasıl", "Saat 5'te yağmur var mı", "Cumartesi'ye hava nasıl", "Kasım'da kar var mı",
                         "Hafta sonu için hava nasıl", "Pofuduk'a teşekkürler", "Pofuduk'un söylediği hava", "Merhaba",
                         "Peki akşam?", "Bu aksam icin yagmur var mi", "Abi hava durumu nasıl", "Avrupa'da hava nasıl",
                         "Türkiye'de kar var mı", "Orada hava nasıl", "Aşk nedir",
                         // Found in review: a word before "da/de", "için" or "hava durumu" that is no name.
                         "Merak ettim de yarın yağmur yağacak mı?", "Hava o kadar da soğuk mu?",
                         "Yürüyüşe çıkacağım da hava nasıl?", "Çok da sıcak olacak mı?", "Araba da yıkayacağım",
                         "Şu anki hava durumu", "Buranın hava durumu nasıl", "Günlük hava durumu", "Saatlik hava durumu",
                         "Güncel hava durumu", "Günün hava durumu", "Haftanın hava durumu",
                         "Araba yıkatmak için hava uygun mu?", "Çamaşır asmak için hava uygun mu?",
                         "Benim için yarın hava nasıl?", "Piknik için hava nasıl?", "Bağdat Caddesi'nde hava nasıl?",
                         "Bağdat caddesi hava nasıl", "Havalar ne zaman düzelecek", "Güneş ne zaman çıkar",
                         "Bana hava durumunu söyler misin", "Yarın hava nasıl olacak acaba", "Parkta hava nasıl",
                         "Gün batımı saat kaçta?", "Şemsiye almalı mıyım?"] {
            XCTAssertNil(parser.parse(question).placeMention, question)
        }
    }

    /// The questions the app itself offers never start a lookup.
    func testSuggestedQuestionsNameNoPlace() {
        for question in [QuestionSuggestionEngine.longRangeQuestion, "Yağmur ne zaman duracak?",
                         "Yağmur saat kaçta başlayacak?", "Şemsiye gerekir mi?", "Rüzgâr çok mu esecek?",
                         "Güneş kremi gerekir mi?", "Sis var mı?", "Bugün ne giysem?", "Akşam yağmur var mı?",
                         "Yarın hava nasıl?", "Yarın ne giysem?", "Yarın yağmur var mı?", "Hafta sonu hava nasıl?",
                         "Gün batımı saat kaçta?"] {
            XCTAssertNil(parser.parse(question).placeMention, question)
        }
    }

    func testAGuessKeepsThePlaceOfTheConversation() {
        var conversation = ConversationManager()
        _ = conversation.interpret("Ankara'da hava nasıl?", now: now)
        // "Ordu" is a province; "Halı saha" is nothing the app knows.
        let query = conversation.interpret("Halısaha için hava nasıl?", now: now)
        XCTAssertEqual(query.placeMention, "Halısaha")
        XCTAssertTrue(query.placeMentionIsGuess)
        XCTAssertEqual(query.province?.name, "Ankara", "until the name is found, Ankara stays")

        conversation.resolveMention(with: nil)
        XCTAssertEqual(conversation.interpret("Peki yarın?", now: now).province?.name, "Ankara")
    }

    func testCityNamesInsideOtherNames() {
        XCTAssertEqual(parser.parse("Ankara Kazan'da hava nasıl?").province?.name, "Ankara")
        XCTAssertNil(parser.parse("Ankara Kazan'da hava nasıl?").namedPlace)
        XCTAssertNil(parser.parse("Bağdat Caddesi'nde hava nasıl?").namedPlace)
        XCTAssertNil(parser.parse("Limanın hava durumu").namedPlace)
        XCTAssertEqual(parser.parse("Kazan'da hava nasıl?").namedPlace?.name, "Kazan")
        XCTAssertEqual(parser.parse("Montreal'de hava nasıl?").topic, .overview, "not about a \"mont\"")
    }

    func testTheNameIsNotInheritedByTheNextQuestion() {
        var conversation = ConversationManager()
        let first = conversation.interpret("Kadıköy'de hava nasıl", now: now)
        XCTAssertEqual(first.placeMention, "Kadıköy")

        let place = Place(name: "İstanbul", district: "Kadıköy", province: "İstanbul",
                          coordinate: Coordinate(latitude: 40.99, longitude: 29.03), timeZoneIdentifier: "Europe/Istanbul",
                          source: .manual)
        conversation.resolveMention(with: place)
        let next = conversation.interpret("Peki yarın?", now: now)
        XCTAssertNil(next.placeMention)
        XCTAssertEqual(next.namedPlace, place)

        var nothing = ConversationManager()
        _ = nothing.interpret("Xyzabc'ta hava nasıl", now: now)
        nothing.resolveMention(with: nil)
        let afterwards = nothing.interpret("Peki yarın?", now: now)
        XCTAssertNil(afterwards.placeMention)
        XCTAssertNil(afterwards.namedPlace)

        // Without a pending name it changes nothing.
        var plain = ConversationManager()
        _ = plain.interpret("Londra'da hava nasıl", now: now)
        plain.resolveMention(with: place)
        XCTAssertEqual(plain.interpret("Peki yarın?", now: now).namedPlace?.name, "Londra")
    }

    func testNotFindingTheNameIsSaidNotAnsweredForAnotherPlace() {
        let reply = WeatherAnswerEngine().placeNotFound("Xyzabc")
        XCTAssertEqual(reply.sentences.first, "Xyzabc için bir yer bulamadım.")
        XCTAssertFalse(reply.fullText.contains("derece"))
    }

    // MARK: - What the geocoder returns

    private func place(_ name: String, district: String? = nil, province: String? = nil) -> Place {
        Place(name: name, district: district, province: province, coordinate: Coordinate(latitude: 1, longitude: 1),
              timeZoneIdentifier: "Europe/Istanbul", source: .manual)
    }

    func testOnlyThePlaceThatWasAskedForIsAccepted() {
        func named(_ mention: String, _ place: Place, exactly: Bool = false) -> String? {
            PlaceMention.named(mention, by: place, exactly: exactly)?.name
        }
        XCTAssertEqual(named("Dusseldorf", place("Düsseldorf", district: "Düsseldorf")), "Düsseldorf")
        // Called what was asked, not the province it is in.
        XCTAssertEqual(named("Kadıköy", place("İstanbul", district: "Kadıköy", province: "İstanbul")), "Kadıköy")
        XCTAssertEqual(named("Lüleburgaz", place("Kırklareli", district: "Lüleburgaz", province: "Kırklareli")), "Lüleburgaz")
        XCTAssertEqual(named("Frankfurt", place("Frankfurt am Main")), "Frankfurt am Main")
        XCTAssertEqual(named("Hannovr", place("Hannover")), "Hannover", "one letter off")

        XCTAssertNil(named("Üsküdar", place("İstanbul", district: "Kadıköy", province: "İstanbul")))
        XCTAssertNil(named("Esen", place("Esenyurt")), "the start of another name")
        XCTAssertNil(named("Ali", place("Alanya")))
        XCTAssertNil(named("Paris", place("Parrish")))
        XCTAssertNil(named("Almanya", place(PlaceMention.unnamedPlace, district: "Almanya")),
                     "a country is not a place to give a forecast for")

        // A guess is taken only when a place is called exactly that.
        XCTAssertEqual(named("Bodrum", place("Muğla", district: "Bodrum", province: "Muğla"), exactly: true), "Bodrum")
        XCTAssertNil(named("Hannovr", place("Hannover"), exactly: true))
        XCTAssertNil(named("Frankfurt", place("Frankfurt am Main"), exactly: true))
    }

    func testTheFirstMatchingResultIsTaken() {
        let results = [place("Kadıköy", district: "Çankaya"), place("İstanbul", district: "Kadıköy", province: "İstanbul")]
        let found = PlaceMention.firstMatch(for: "Kadıköy", in: results)
        XCTAssertEqual(found?.name, "Kadıköy")
        XCTAssertNil(found?.province, "the first one")
        XCTAssertNil(found?.district, "said once, by its name")
        XCTAssertNil(PlaceMention.firstMatch(for: "Üsküdar", in: results))
        XCTAssertEqual(PlaceMention.editDistance("kitten", "sitting"), 3)
    }
}
