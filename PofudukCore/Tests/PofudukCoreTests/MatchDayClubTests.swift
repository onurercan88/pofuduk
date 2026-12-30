import XCTest
@testable import PofudukCore

/// Club name folding and the club catalog; mirrored by the Android `ClubCatalogTest`.
final class MatchDayClubTests: XCTestCase {
    private typealias T = MatchDayTestData

    private func fold(_ name: String) -> String { ClubName.fold(name) }

    private func club(_ id: String, _ name: String, aliases: [String] = [], stadium: String = "Saha") -> Club {
        Club(id: id, name: name, aliases: aliases, stadium: Stadium(name: stadium, lat: 40, lon: 30, timezone: T.istanbul))
    }

    // MARK: - fold

    func testFoldsTurkishLettersAndCase() {
        XCTAssertEqual(fold("Fenerbahçe"), "fenerbahce")
        XCTAssertEqual(fold("FENERBAHÇE"), "fenerbahce")
        XCTAssertEqual(fold("Kasımpaşa"), "kasimpasa")
        XCTAssertEqual(fold("KASIMPAŞA"), "kasimpasa")
        XCTAssertEqual(fold("Gençlerbirliği"), "genclerbirligi")
        XCTAssertEqual(fold("GENÇLERBİRLİĞİ"), "genclerbirligi")
        XCTAssertEqual(fold("Genclerbirligi"), "genclerbirligi")
        XCTAssertEqual(fold("İstanbul Başakşehir"), "istanbul basaksehir")
        XCTAssertEqual(fold("ISPARTA"), "isparta")
        XCTAssertEqual(fold("Eyüpspor"), "eyupspor")
        XCTAssertEqual(fold("Göztepe"), "goztepe")
        XCTAssertEqual(fold("Çaykur Rizespor"), "caykur rizespor")
    }

    func testRemovesOtherAccents() {
        XCTAssertEqual(fold("Atlético Madrid"), "atletico madrid")
        XCTAssertEqual(fold("São Paulo"), "sao paulo")
        XCTAssertEqual(fold("Bayern München"), "bayern munchen")
        XCTAssertEqual(fold("Olympique Lyonnais"), "olympique lyonnais")
        // the same letters written as a base letter plus a combining mark
        XCTAssertEqual(fold("Kasımpas\u{0327}a"), "kasimpasa")
        XCTAssertEqual(fold("Cafe\u{0301}"), "cafe")
    }

    func testPunctuationBecomesSpacesAndSpacesCollapse() {
        XCTAssertEqual(fold("  Genç-lerbirliği  "), "genc lerbirligi")
        XCTAssertEqual(fold("Bodrum.FK / 1461"), "bodrum 1461")
        XCTAssertEqual(fold("1461 Trabzon"), "1461 trabzon")
        XCTAssertEqual(fold("Real   Madrid"), "real madrid")
        XCTAssertEqual(fold(""), "")
        XCTAssertEqual(fold("  - . "), "")
    }

    func testDropsFkSkFcAsAndAsAsOnlyAsWholeWords() {
        XCTAssertEqual(fold("Fenerbahçe SK"), "fenerbahce")
        XCTAssertEqual(fold("İstanbul Başakşehir FK"), "istanbul basaksehir")
        XCTAssertEqual(fold("FC Barcelona"), "barcelona")
        XCTAssertEqual(fold("AS Roma"), "roma")
        XCTAssertEqual(fold("Galatasaray A.Ş."), "galatasaray")
        XCTAssertEqual(fold("TRABZONSPOR A.Ş"), "trabzonspor")
        XCTAssertEqual(fold("Fatih Karagümrük SK"), "fatih karagumruk")
        // inside a word they stay
        XCTAssertEqual(fold("Ascoli"), "ascoli")
        XCTAssertEqual(fold("Fkala"), "fkala")
        XCTAssertEqual(fold("Kasımpaşa"), "kasimpasa")
        XCTAssertEqual(fold("Besiktas JK"), "besiktas jk")
        XCTAssertEqual(fold("Skënderbeu"), "skenderbeu")
    }

    func testDropsTheDottedFormsOfTheLegalWordsToo() {
        XCTAssertEqual(fold("Fenerbahçe S.K."), "fenerbahce")
        XCTAssertEqual(fold("Gaziantep F.K."), "gaziantep")
        XCTAssertEqual(fold("Arsenal F.C."), "arsenal")
        XCTAssertEqual(fold("F.C. Barcelona"), "barcelona")
        XCTAssertEqual(fold("A.S. Roma"), "roma")
        XCTAssertEqual(fold("Bodrum F K"), "bodrum")
        XCTAssertEqual(fold("S K Samsun"), "samsun")
        XCTAssertEqual(fold("Trabzonspor A.Ş."), "trabzonspor")
        // only whole adjacent words: neighbours of other kinds and other letter pairs stay
        XCTAssertEqual(fold("Atlas K"), "atlas k")
        XCTAssertEqual(fold("S Roma K"), "s roma k")
        XCTAssertEqual(fold("K.S. Cracovia"), "k s cracovia")
        XCTAssertEqual(fold("F Troop"), "f troop")
        XCTAssertEqual(fold("Sporting S.Kulübü"), "sporting s kulubu")
        XCTAssertEqual(fold("Ask Kayseri"), "ask kayseri")
    }

    func testNothingIsDroppedWhenThatWouldLeaveNothing() {
        XCTAssertEqual(fold("FC"), "fc")
        XCTAssertEqual(fold("fk"), "fk")
        XCTAssertEqual(fold("A.Ş."), "a s")
        XCTAssertEqual(fold("S.K."), "s k")
        XCTAssertEqual(fold("F.K."), "f k")
        XCTAssertEqual(fold("F.C."), "f c")
        XCTAssertEqual(fold("FK SK"), "fk sk")
        XCTAssertEqual(fold("AS FC"), "as fc")
        // a name with real words still loses them
        XCTAssertEqual(fold("FK Sivas"), "sivas")
    }

    func testAClubNamedLikeALegalWordStillHasAKey() {
        let catalog = ClubCatalog(clubs: [club("fc", "FC"), club("k", "Konyaspor")])
        XCTAssertEqual(catalog.search("").map(\.id), ["fc", "k"])
        XCTAssertEqual(catalog.search("F").map(\.id), ["fc"])
        XCTAssertEqual(catalog.match("FC")?.id, "fc")
        XCTAssertEqual(catalog.lookup("fc")?.approximate, false)
    }

    func testSearchWithEmptyTextListsEveryClub() {
        XCTAssertEqual(T.catalog.search("").map(\.id), T.catalog.clubs.map(\.id))
        XCTAssertEqual(T.catalog.search("  ").map(\.id), T.catalog.clubs.map(\.id))
        XCTAssertEqual(T.catalog.search(" . ").map(\.id), T.catalog.clubs.map(\.id))
    }

    func testSearchWithEmptyTextAlsoListsAClubWhoseNameFoldsToNothing() {
        let catalog = ClubCatalog(clubs: [club("x", "!!!"), club("y", "Beta")])
        XCTAssertEqual(catalog.search("").map(\.id), ["x", "y"])
        XCTAssertEqual(catalog.search(" . ").map(\.id), ["x", "y"])
        XCTAssertEqual(catalog.search("be").map(\.id), ["y"])
    }

    func testGreekFinalSigmaStaysAPlainSigma() {
        XCTAssertEqual(fold("ΟΛΥΜΠΙΑΚΟΣ"), "ολυμπιακοσ")
        XCTAssertEqual(fold("ΑΣΤΕΡΑΣ"), "αστερασ")
    }

    func testOnlyNonSpacingMarksAreRemoved() {
        XCTAssertEqual(fold("a\u{0301}b"), "ab")      // Mn: removed
        XCTAssertEqual(fold("a\u{0903}b"), "a b")     // Mc: not removed, not a letter: a separator
        XCTAssertEqual(fold("a\u{20DD}b"), "a b")     // Me: the same
    }

    // MARK: - catalog file

    private let json = """
    {"clubs":[
      {"id":"Q1","name":"Fenerbahçe","aliases":["Fenerbahce"],"stadium":{"name":"Şükrü Saracoğlu","lat":40.9877,"lon":29.0369,"timezone":"Europe/Istanbul"}},
      {"id":"Q2","name":"Arsenal","stadium":{"name":"Emirates Stadium","lat":51.5549,"lon":-0.1084,"timezone":"Europe/London"}}
    ]}
    """

    func testDecodesTheCatalogShape() throws {
        let catalog = try ClubCatalog.decode(from: Data(json.utf8))
        XCTAssertEqual(catalog.clubs.count, 2)
        XCTAssertEqual(catalog.clubs[0], Club(id: "Q1", name: "Fenerbahçe", aliases: ["Fenerbahce"],
                                              stadium: Stadium(name: "Şükrü Saracoğlu", lat: 40.9877, lon: 29.0369, timezone: "Europe/Istanbul")))
        XCTAssertEqual(catalog.clubs[1].aliases, [])
        XCTAssertEqual(catalog.club(byId: "Q2")?.name, "Arsenal")
        XCTAssertNil(catalog.club(byId: "Q3"))
        XCTAssertEqual(catalog.match("FENERBAHÇE SK")?.id, "Q1")
    }

    func testARejectedCatalogNamesTheClub() {
        func club(_ id: String, _ stadium: String) -> String {
            #"{"id":"\#(id)","name":"X \#(id)","aliases":[],"stadium":\#(stadium)}"#
        }
        let good = club("Q1", #"{"name":"S","lat":40,"lon":29,"timezone":"Europe/Istanbul"}"#)
        let bad = [
            club("Q7", #"{"name":"S","lat":91,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":-90.5,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":181,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":-180.1,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":29,"timezone":""}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":29,"timezone":"  "}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":29}"#),
            club("Q7", #"{"name":"S","lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":"40","lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"","lat":40,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"  ","lat":40,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"lat":40,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":"29","timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":null,"lon":29,"timezone":"Europe/Istanbul"}"#),
            club("Q7", #"{"name":"S","lat":40,"lon":29,"timezone":5}"#),
            club("Q7", "null"),
            club("Q7", "[]"),
            club("Q7", "{}")
        ]
        for stadium in bad {
            let text = #"{"clubs":[\#(good),\#(stadium)]}"#
            XCTAssertThrowsError(try ClubCatalog.decode(from: Data(text.utf8)), stadium) {
                XCTAssertEqual($0 as? ClubCatalogError, .invalidClub("Q7"), stadium)
            }
        }
        // boundary values are fine
        let edge = #"{"clubs":[{"id":"Q1","name":"A","stadium":{"name":"S","lat":90,"lon":-180,"timezone":"UTC"}}]}"#
        XCTAssertNoThrow(try ClubCatalog.decode(from: Data(edge.utf8)))
        // a club without a name or an id
        XCTAssertThrowsError(try ClubCatalog.decode(from: Data(#"{"clubs":[{"id":"Q9","stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}}]}"#.utf8))) {
            XCTAssertEqual($0 as? ClubCatalogError, .invalidClub("Q9"))
        }
        XCTAssertThrowsError(try ClubCatalog.decode(from: Data(#"{"clubs":[{"name":"A","stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}}]}"#.utf8))) {
            XCTAssertEqual($0 as? ClubCatalogError, .invalidClub("#0"))
        }
    }

    func testAClubWithABlankOrUnreadableIdIsNamedByItsPosition() {
        let stadium = #""stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}"#
        let ok = #"{"id":"Q1","name":"A",\#(stadium)}"#
        for id in [#""id":"  ","#, #""id":"","#, #""id":5,"#, #""id":null,"#, ""] {
            let text = #"{"clubs":[\#(ok),\#(ok.replacingOccurrences(of: "Q1", with: "Q2")),{\#(id)"name":"B",\#(stadium)}]}"#
            XCTAssertThrowsError(try ClubCatalog.decode(from: Data(text.utf8)), id) {
                XCTAssertEqual($0 as? ClubCatalogError, .invalidClub("#2"), id)
            }
        }
    }

    func testTextFieldsAreTrimmed() throws {
        let text = #"{"clubs":[{"id":" Q1 ","name":"  Fenerbahçe\n","aliases":["  Fenerbahce ","\tFB"],"#
            + #""stadium":{"name":" Şükrü Saracoğlu ","lat":40,"lon":29,"timezone":" Europe/Istanbul "}}]}"#
        let catalog = try ClubCatalog.decode(from: Data(text.utf8))
        XCTAssertEqual(catalog.clubs, [Club(id: "Q1", name: "Fenerbahçe", aliases: ["Fenerbahce", "FB"],
                                            stadium: Stadium(name: "Şükrü Saracoğlu", lat: 40, lon: 29, timezone: "Europe/Istanbul"))])
        XCTAssertEqual(catalog.club(byId: "Q1")?.name, "Fenerbahçe")
        XCTAssertEqual(catalog.match("FB")?.id, "Q1")
        XCTAssertEqual(catalog.match("fenerbahce")?.id, "Q1")
    }

    func testAliasesThatAreNotAListOfStringsRefuseTheClub() throws {
        func decode(_ aliases: String) throws -> ClubCatalog {
            let stadium = #""stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}"#
            let text = #"{"clubs":[{"id":"Q1","name":"A",\#(stadium)},{"id":"Q2","name":"B","aliases":\#(aliases),\#(stadium)}]}"#
            return try ClubCatalog.decode(from: Data(text.utf8))
        }
        for bad in [#""Fenerbahce""#, "5", "true", "{}", #"{"a":"b"}"#, "[1]", #"["a",2]"#, #"["a",null]"#, #"[["a"]]"#, "[true]"] {
            XCTAssertThrowsError(try decode(bad), bad) {
                XCTAssertEqual($0 as? ClubCatalogError, .invalidClub("Q2"), bad)
            }
        }
        XCTAssertEqual(try decode("[]").clubs[1].aliases, [])
        XCTAssertEqual(try decode("null").clubs[1].aliases, [])
        XCTAssertEqual(try decode(#"["x"," y "]"#).clubs[1].aliases, ["x", "y"])
        // absent aliases mean none
        let absent = try ClubCatalog.decode(from: Data(#"{"clubs":[{"id":"Q1","name":"A","stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}}]}"#.utf8))
        XCTAssertEqual(absent.clubs[0].aliases, [])
    }

    func testMalformedCatalogJsonIsATypedError() {
        for text in ["", "nope", "[]", "{}", #"{"clubs":5}"#, #"{"clubs":[1]}"#, #"{"clubs":null}"#, #"{"clubs":{}}"#,
                     #"{"clubs":"x"}"#, #"{"Clubs":[]}"#, "null", "  ", #"{"clubs":[]} trailing"#] {
            XCTAssertThrowsError(try ClubCatalog.decode(from: Data(text.utf8)), text) {
                XCTAssertEqual($0 as? ClubCatalogError, .malformedJson, text)
            }
        }
        XCTAssertEqual(try ClubCatalog.decode(from: Data(#"{"clubs":[]}"#.utf8)).clubs, [])
    }

    // MARK: - colours and scarf

    func testDecodesTheColoursOfAClub() throws {
        func colors(_ field: String) throws -> [String] {
            let text = #"{"clubs":[{"id":"Q1","name":"A",\#(field)"stadium":{"name":"S","lat":1,"lon":1,"timezone":"UTC"}}]}"#
            return try ClubCatalog.decode(from: Data(text.utf8)).clubs[0].colors.map { String(format: "#%06X", $0.rgb) }
        }
        XCTAssertEqual(try colors(##""colors":["#FFED00","#00205b"],"##), ["#FFED00", "#00205B"])
        XCTAssertEqual(try colors(##""colors":["#010203","#FFFFFF","#000000"],"##), ["#010203", "#FFFFFF", "#000000"])
        // Older tables have none, and colours that cannot be read never cost the club.
        for none in ["", #""colors":null,"#, #""colors":[],"#, ##""colors":"#FFED00","##, #""colors":[1],"#, #""colors":["FFED00"],"#,
                     ##""colors":["#FFED0"],"##, ##""colors":["#FFED0G"],"##, ##""colors":["#FFED00","sarı"],"##,
                     ##""colors":["#010101","#020202","#030303","#040404"],"##] {
            XCTAssertEqual(try colors(none), [], none)
        }
    }

    func testTheScarfTakesTheClubsColoursInOrder() throws {
        func scarf(_ hexes: String...) -> ClubScarf? { ClubScarf(colors: hexes.compactMap(ClubColor.init(hex:))) }
        func hexes(_ scarf: ClubScarf?) -> [String]? {
            scarf.map { [$0.body, $0.stripe, $0.fringe].map { String(format: "#%06X", $0.rgb) } }
        }
        XCTAssertNil(scarf())
        XCTAssertNil(club("x", "Renksiz").scarf)
        XCTAssertEqual(hexes(scarf("#FFED00", "#00205B")), ["#FFED00", "#00205B", "#00205B"])
        XCTAssertEqual(hexes(scarf("#E30A17", "#000000", "#FFFFFF")), ["#E30A17", "#000000", "#FFFFFF"])
        // One colour: white or dark stripes, whichever shows better.
        XCTAssertEqual(hexes(scarf("#E30613")), ["#E30613", "#FFFFFF", "#FFFFFF"])
        XCTAssertEqual(hexes(scarf("#0B1560")), ["#0B1560", "#FFFFFF", "#FFFFFF"])
        XCTAssertEqual(hexes(scarf("#FFFFFF")), ["#FFFFFF", "#1F2233", "#1F2233"])
        XCTAssertEqual(hexes(scarf("#FFED00")), ["#FFED00", "#1F2233", "#1F2233"])
    }

    func testColourPartsAndContrast() throws {
        let color = try XCTUnwrap(ClubColor(hex: "#FF8000"))
        XCTAssertEqual(color.red, 1)
        XCTAssertEqual(color.green, 128.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(color.blue, 0)
        let black = try XCTUnwrap(ClubColor(hex: "#000000")), white = try XCTUnwrap(ClubColor(hex: "#FFFFFF"))
        XCTAssertEqual(black.contrast(with: white), 21, accuracy: 1e-9)
        XCTAssertEqual(white.contrast(with: black), 21, accuracy: 1e-9)
        XCTAssertEqual(color.contrast(with: color), 1)
        // The line around the scarf shows on the cloud, on the light page and on the dark one.
        for page in ["#FFFFFF", "#DBE0FF", "#DCE1F4", "#24263D"] {
            XCTAssertGreaterThan(ClubScarf.outline.contrast(with: try XCTUnwrap(ClubColor(hex: page))), 2, page)
        }
    }

    func testTheScarfIsSaidWithoutACaseEndingOnTheClub() {
        XCTAssertEqual(MatchDayTexts.scarfLabel(club: "Fenerbahçe"), "Pofuduk, Fenerbahçe renklerinde bir atkı takmış")
    }

    // MARK: - match

    func testMatchesTheWholeNameOrAnAliasIgnoringCaseAccentsAndLegalWords() {
        for spelling in ["Fenerbahçe", "FENERBAHÇE", "Fenerbahce", "fenerbahce sk", "FENERBAHÇE SK", "Fenerbahçe."] {
            XCTAssertEqual(T.catalog.match(spelling)?.id, "fenerbahce", spelling)
        }
        XCTAssertEqual(T.catalog.match("Galatasaray A.Ş.")?.id, "galatasaray")
        XCTAssertEqual(T.catalog.match("BEŞİKTAŞ JK")?.id, "besiktas")
        XCTAssertEqual(T.catalog.match("Kasimpasa")?.id, "kasimpasa")
        XCTAssertEqual(T.catalog.match("Arsenal FC")?.id, "arsenal")
        XCTAssertEqual(T.catalog.lookup("Kasimpasa")?.approximate, false)
    }

    func testAUniquePrefixOfAtLeastFourCharactersMatchesApproximately() {
        let found = T.catalog.lookup("Kasimp")
        XCTAssertEqual(found?.club.id, "kasimpasa")
        XCTAssertEqual(found?.approximate, true)
        XCTAssertEqual(T.catalog.match("Trabzon")?.id, "trabzonspor")
        XCTAssertEqual(T.catalog.match("Gala")?.id, "galatasaray")
    }

    func testAShortPrefixDoesNotMatch() {
        XCTAssertNil(T.catalog.match("Gal"))
        XCTAssertNil(T.catalog.match("Fen"))
        XCTAssertNil(T.catalog.match("Ars"))
    }

    func testAnAmbiguousPrefixDoesNotMatch() {
        let catalog = ClubCatalog(clubs: [club("a", "MKE Ankaragücü", aliases: ["Ankaragucu"]), club("b", "Ankara Keçiörengücü"),
                                          club("c", "Konyaspor")])
        XCTAssertNil(catalog.match("Ankara"))
        XCTAssertEqual(catalog.match("Ankaragu")?.id, "a")
        XCTAssertEqual(catalog.match("Ankara Kec")?.id, "b")
        XCTAssertEqual(catalog.match("Ankaragücü")?.id, "a")
    }

    func testAnExactMatchBeatsALongerNameThatStartsTheSame() {
        let catalog = ClubCatalog(clubs: [club("a", "Konyaspor"), club("b", "Konya")])
        XCTAssertEqual(catalog.match("Konya")?.id, "b")
        XCTAssertEqual(catalog.lookup("Konya")?.approximate, false)
        XCTAssertEqual(catalog.match("Konyas")?.id, "a")
    }

    func testTwoClubsWithTheSameFoldedNameAreAmbiguousToo() {
        let catalog = ClubCatalog(clubs: [club("a", "Gençlerbirliği"), club("b", "Genclerbirligi SK")])
        XCTAssertNil(catalog.match("Genclerbirligi"))
        XCTAssertNil(catalog.lookup("GENÇLERBİRLİĞİ"))
    }

    func testTwoClubsThatFitAnExactAliasAreAmbiguous() {
        let catalog = ClubCatalog(clubs: [club("a", "Ankaraspor"), club("b", "Keçiören", aliases: ["ANKARASPOR FK"])])
        XCTAssertNil(catalog.match("Ankaraspor"))
        XCTAssertNil(catalog.lookup("ankaraspor fk"))
        // a club that fits by its name and again by an alias is still one club
        let one = ClubCatalog(clubs: [club("a", "Ankaraspor", aliases: ["Ankaraspor SK", "ANKARASPOR"]), club("b", "Keçiören")])
        XCTAssertEqual(one.match("Ankaraspor")?.id, "a")
        XCTAssertEqual(one.lookup("Ankaraspor")?.approximate, false)
    }

    func testAClubWithTwoAliasesThatBothStartWithTheQueryCountsOnce() {
        let kayseri = club("a", "Kayserispor", aliases: ["Kayseri Spor Kulübü", "Kayseri Erciyes"])
        let catalog = ClubCatalog(clubs: [kayseri, club("b", "Konyaspor")])
        XCTAssertEqual(catalog.match("Kayseri")?.id, "a")
        XCTAssertEqual(catalog.lookup("Kayseri")?.approximate, true)
        XCTAssertEqual(catalog.search("Kayseri").map(\.id), ["a"])
        // two different clubs on one prefix stay ambiguous, however many names each has
        let rivals = ClubCatalog(clubs: [kayseri, club("c", "Kayseri Gençlik")])
        XCTAssertNil(rivals.match("Kayseri"))
        XCTAssertEqual(rivals.search("Kayseri").map(\.id), ["a", "c"])
    }

    func testTheDottedLegalFormsMatchToo() {
        XCTAssertEqual(T.catalog.match("Fenerbahçe S.K.")?.id, "fenerbahce")
        XCTAssertEqual(T.catalog.match("Arsenal F.C.")?.id, "arsenal")
        XCTAssertEqual(T.catalog.match("Galatasaray A.S.")?.id, "galatasaray")
        let catalog = ClubCatalog(clubs: [club("g", "Gaziantep")])
        XCTAssertEqual(catalog.match("Gaziantep F.K.")?.id, "g")
        XCTAssertEqual(catalog.lookup("GAZİANTEP FK")?.approximate, false)
    }

    func testUnknownOrBlankNamesDoNotMatch() {
        XCTAssertNil(T.catalog.match("Real Madrid"))
        XCTAssertNil(T.catalog.match(""))
        XCTAssertNil(T.catalog.match("   "))
        XCTAssertNil(T.catalog.match("FC"))
        XCTAssertNil(T.catalog.match("Fenerbahçe Yeniköy"))
    }

    // MARK: - search

    func testSearchFindsClubsByTheStartOfTheirNameOrAlias() {
        XCTAssertEqual(T.catalog.search("fen").map(\.id), ["fenerbahce"])
        XCTAssertEqual(T.catalog.search("BE").map(\.id), ["besiktas"])
        XCTAssertEqual(T.catalog.search("Beş").map(\.id), ["besiktas"])
        XCTAssertEqual(T.catalog.search("Besiktas JK").map(\.id), ["besiktas"])
        XCTAssertEqual(T.catalog.search("ars").map(\.id), ["arsenal"])
        XCTAssertEqual(T.catalog.search("xyz"), [])
    }

    func testSearchKeepsCatalogOrderAndListsEachClubOnce() {
        XCTAssertEqual(T.catalog.search("gala").map(\.id), ["galatasaray"])
        XCTAssertEqual(T.catalog.search("").map(\.id), T.catalog.clubs.map(\.id))
        let catalog = ClubCatalog(clubs: [club("z", "Samsunspor"), club("y", "Sarıyer", aliases: ["Sariyer SK", "Sarıyer Spor"]), club("x", "Sakaryaspor")])
        XCTAssertEqual(catalog.search("sa").map(\.id), ["z", "y", "x"])
        XCTAssertEqual(catalog.search("sar").map(\.id), ["y"])
    }

    // MARK: - stadiums

    func testFindsAStadiumByItsAliasAndIgnoresAliasesThatAreNotAList() throws {
        func catalog(_ aliases: String) throws -> ClubCatalog {
            try ClubCatalog.decode(from: Data(#"{"clubs":[{"id":"a","name":"A","stadium":{"name":"Beşiktaş Stadyumu",\#(aliases)"lat":41,"lon":29,"timezone":"Europe/Istanbul"}}]}"#.utf8))
        }
        let named = try catalog(#""aliases":[" Beşiktaş Stadium "],"#)
        XCTAssertEqual(named.stadium(named: "besiktas stadium")?.name, "Beşiktaş Stadyumu")
        XCTAssertEqual(named.stadium(named: "Beşiktaş Stadyumu")?.aliases, ["Beşiktaş Stadium"])
        for broken in ["", #""aliases":null,"#, #""aliases":"x","#, #""aliases":[1],"#] {
            XCTAssertEqual(try catalog(broken).clubs[0].stadium.aliases, [], broken)
        }
    }

    func testFindsAStadiumByItsFoldedName() {
        XCTAssertEqual(T.catalog.stadium(named: "RAMS PARK")?.lat, 41.1033)
        XCTAssertEqual(T.catalog.stadium(named: "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi")?.timezone, T.istanbul)
        XCTAssertEqual(T.catalog.stadium(named: "ULKER STADYUMU SUKRU SARACOGLU SPOR KOMPLEKSI")?.name, "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi")
        XCTAssertNil(T.catalog.stadium(named: "Rams"))
        XCTAssertNil(T.catalog.stadium(named: ""))
        XCTAssertNil(T.catalog.stadium(named: "FC"))
    }
}
