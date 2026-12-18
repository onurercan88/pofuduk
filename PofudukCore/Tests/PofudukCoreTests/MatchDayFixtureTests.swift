import XCTest
@testable import PofudukCore

/// `MatchFixture` / `NextMatchResponse` from the Worker's JSON (contract in MATCHDAY.md); mirrored by the Android `MatchFixtureTest`.
final class MatchDayFixtureTests: XCTestCase {
    private func data(_ json: String) -> Data { Data(json.utf8) }

    private let timed = """
    {"id":"m-1","competition":"Süper Lig","uefa":false,"home":"Kasımpaşa","away":"Fenerbahçe",
     "kickoffUtc":"2026-12-18T17:00:00Z","dateOnly":null,"venueName":null,"venueLat":null,"venueLon":null}
    """

    func testDecodesTheContractMatchWithATime() throws {
        let match = try MatchFixture.decode(from: data(timed))
        XCTAssertEqual(match.id, "m-1")
        XCTAssertEqual(match.competition, "Süper Lig")
        XCTAssertFalse(match.isUefa)
        XCTAssertEqual(match.home, "Kasımpaşa")
        XCTAssertEqual(match.away, "Fenerbahçe")
        XCTAssertEqual(match.kickoffUtc, Date(timeIntervalSince1970: 1_797_613_200))
        XCTAssertNil(match.dateOnly)
        XCTAssertNil(match.venueName)
        XCTAssertNil(match.venueLat)
        XCTAssertNil(match.venueLon)
        XCTAssertFalse(match.finished)
    }

    func testDecodesADateOnlyMatchWithAVenue() throws {
        let match = try MatchFixture.decode(from: data("""
        {"id":"m-2","competition":"UEFA Champions League","uefa":true,"home":"Galatasaray","away":"Arsenal",
         "kickoffUtc":null,"dateOnly":"2027-01-20","venueName":"RAMS Park","venueLat":41.1033,"venueLon":28.9906}
        """))
        XCTAssertTrue(match.isUefa)
        XCTAssertNil(match.kickoffUtc)
        XCTAssertEqual(match.dateOnly, "2027-01-20")
        XCTAssertEqual(match.venueName, "RAMS Park")
        XCTAssertEqual(match.venueLat, 41.1033)
        XCTAssertEqual(match.venueLon, 28.9906)
    }

    func testFinishedAndUefaDefaultToFalseAndAreReadWhenPresent() throws {
        let played = try MatchFixture.decode(from: data("""
        {"id":"m-3","home":"A","away":"B","kickoffUtc":"2026-12-18T17:00:00Z","finished":true,"uefa":true}
        """))
        XCTAssertTrue(played.finished)
        XCTAssertTrue(played.isUefa)
        XCTAssertNil(played.competition)
        let plain = try MatchFixture.decode(from: data(timed))
        XCTAssertFalse(plain.finished)
        XCTAssertFalse(plain.isUefa)
    }

    func testDecodesTheNextResponseWithAMatch() throws {
        let response = try NextMatchResponse.decode(from: data("""
        {"club":"Q6601875","generatedAt":"2026-12-18T06:00:00Z","match":\(timed)}
        """))
        XCTAssertEqual(response.club, "Q6601875")
        XCTAssertEqual(response.generatedAt, Date(timeIntervalSince1970: 1_797_573_600))
        XCTAssertEqual(response.match?.id, "m-1")
        XCTAssertEqual(response.match?.away, "Fenerbahçe")
    }

    func testDecodesTheNextResponseWithoutAMatch() throws {
        let response = try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z","match":null}"#))
        XCTAssertEqual(response, NextMatchResponse(club: "Q1", generatedAt: Date(timeIntervalSince1970: 1_797_573_600), match: nil))
    }

    func testAnswerWithoutTheMatchKeyIsBroken() {
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z"}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .missingField("match"))
        }
    }

    func testUnknownFieldsAreIgnoredAndOptionalOnesMayBeAbsent() throws {
        let match = try MatchFixture.decode(from: data(#"{"id":"x","home":"A","away":"B","kickoffUtc":"2026-12-18T17:00:00Z","stadiumCapacity":50000}"#))
        XCTAssertNil(match.competition)
        XCTAssertFalse(match.isUefa)
        XCTAssertNil(match.venueName)
        XCTAssertNil(match.venueLat)
        XCTAssertNil(match.venueLon)
        XCTAssertFalse(match.finished)
    }

    func testMalformedJsonIsATypedErrorNeverACrash() {
        let broken = ["", "   ", "not json", "{", "[]", "null", "42", #"{"id":"m"#, #"{"id":5,"home":"A","away":"B"}"#,
                      #"{"id":"m","home":"A","away":"B","uefa":"yes","kickoffUtc":"2026-12-18T17:00:00Z"}"#,
                      #"{"id":"x","home":"A","away":"B","kickoffUtc":"2026-12-18T17:00:00Z"} trailing"#]
        for text in broken {
            XCTAssertThrowsError(try MatchFixture.decode(from: data(text)), text) {
                XCTAssertEqual($0 as? MatchFixtureError, .malformedJson, text)
            }
            XCTAssertThrowsError(try NextMatchResponse.decode(from: data(text)), text) {
                XCTAssertTrue($0 is MatchFixtureError, text)
            }
        }
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z","match":"x"}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .malformedJson)
        }
    }

    func testAValueOfTheWrongTypeIsMalformedJson() {
        for json in [#"{"id":"x","home":"A","away":"B","dateOnly":"2026-12-18","venueLat":"41.0","venueLon":29}"#,
                     #"{"id":"x","home":"A","away":"B","dateOnly":"2026-12-18","uefa":"yes"}"#,
                     #"{"id":"x","home":"A","away":"B","dateOnly":"2026-12-18","finished":"no"}"#,
                     #"{"id":"x","home":"A","away":"B","dateOnly":"2026-12-18","venueName":5}"#,
                     #"{"id":"x","home":"A","away":"B","dateOnly":"2026-12-18","competition":["a"]}"#,
                     #"{"id":12,"home":"A","away":"B","dateOnly":"2026-12-18"}"#,
                     #"{"id":"x","home":"A","away":"B","kickoffUtc":1766077200}"#] {
            XCTAssertThrowsError(try MatchFixture.decode(from: data(json)), json) {
                XCTAssertEqual($0 as? MatchFixtureError, .malformedJson, json)
            }
        }
        for json in [#"{"club":5,"generatedAt":"2026-12-18T06:00:00Z","match":null}"#,
                     #"{"club":"Q1","generatedAt":1766077200,"match":null}"#] {
            XCTAssertThrowsError(try NextMatchResponse.decode(from: data(json)), json) {
                XCTAssertEqual($0 as? MatchFixtureError, .malformedJson, json)
            }
        }
    }

    func testMissingRequiredFieldsNameTheField() {
        func fail(_ json: String, _ field: String, line: UInt = #line) {
            XCTAssertThrowsError(try MatchFixture.decode(from: data(json)), line: line) {
                XCTAssertEqual($0 as? MatchFixtureError, .missingField(field), line: line)
            }
        }
        fail(#"{"home":"A","away":"B","kickoffUtc":"2026-12-18T17:00:00Z"}"#, "id")
        fail(#"{"id":"m","away":"B","kickoffUtc":"2026-12-18T17:00:00Z"}"#, "home")
        fail(#"{"id":"m","home":"A","kickoffUtc":"2026-12-18T17:00:00Z"}"#, "away")
        fail(#"{"id":"m","home":"  ","away":"B","kickoffUtc":"2026-12-18T17:00:00Z"}"#, "home")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":null,"dateOnly":null}"#, "kickoffUtc")
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"generatedAt":"2026-12-18T06:00:00Z","match":null}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .missingField("club"))
        }
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"club":"Q1","match":null}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .missingField("generatedAt"))
        }
        // an error inside the match comes out as it is
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z","match":{"id":"m","away":"B"}}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .missingField("home"))
        }
    }

    func testTheResponseNeedsClubGeneratedAtAndTheMatchKey() {
        func fail(_ json: String, _ field: String, line: UInt = #line) {
            XCTAssertThrowsError(try NextMatchResponse.decode(from: data(json)), line: line) {
                XCTAssertEqual($0 as? MatchFixtureError, .missingField(field), line: line)
            }
        }
        fail(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z"}"#, "match")
        fail(#"{}"#, "club")
        fail(#"{"club":"","generatedAt":"2026-12-18T06:00:00Z","match":null}"#, "club")
        fail(#"{"club":"  ","generatedAt":"2026-12-18T06:00:00Z","match":null}"#, "club")
        fail(#"{"club":null,"generatedAt":"2026-12-18T06:00:00Z","match":null}"#, "club")
        fail(#"{"club":"Q1","generatedAt":"","match":null}"#, "generatedAt")
        fail(#"{"club":"Q1","generatedAt":" ","match":null}"#, "generatedAt")
        fail(#"{"club":"Q1","generatedAt":null,"match":null}"#, "generatedAt")
        // null is a good value for the match: only the absent key is a broken answer
        XCTAssertNoThrow(try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T06:00:00Z","match":null}"#)))
    }

    func testTheResponseStringsAreTrimmed() throws {
        let response = try NextMatchResponse.decode(from: data(#"{"club":"  Q1\n","generatedAt":" 2026-12-18T06:00:00Z ","match":null}"#))
        XCTAssertEqual(response.club, "Q1")
        XCTAssertEqual(response.generatedAt, Date(timeIntervalSince1970: 1_797_573_600))
        let withOffset = try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"2026-12-18T09:00:00.250+03:00","match":null}"#))
        XCTAssertEqual(withOffset.generatedAt, Date(timeIntervalSince1970: 1_797_573_600))
    }

    func testEveryStringIsTrimmedAndAnEmptyOneIsAbsent() throws {
        let match = try MatchFixture.decode(from: data("""
        {"id":"  m-1 ","competition":"  Süper Lig\\t","home":" Kasımpaşa ","away":"\\nFenerbahçe","kickoffUtc":"  2026-12-18T17:00:00Z ",
         "venueName":" Saha "}
        """))
        XCTAssertEqual(match.id, "m-1")
        XCTAssertEqual(match.competition, "Süper Lig")
        XCTAssertEqual(match.home, "Kasımpaşa")
        XCTAssertEqual(match.away, "Fenerbahçe")
        XCTAssertEqual(match.kickoffUtc, Date(timeIntervalSince1970: 1_797_613_200))
        XCTAssertEqual(match.venueName, "Saha")

        let empty = try MatchFixture.decode(from: data(#"{"id":"m","home":"A","away":"B","kickoffUtc":"","dateOnly":" 2026-12-18 ","competition":"","venueName":"  "}"#))
        XCTAssertNil(empty.kickoffUtc, "an empty kick-off is no kick-off")
        XCTAssertEqual(empty.dateOnly, "2026-12-18")
        XCTAssertNil(empty.competition)
        XCTAssertNil(empty.venueName)
    }

    func testABlankRequiredStringIsMissing() {
        func fail(_ json: String, _ field: String, line: UInt = #line) {
            XCTAssertThrowsError(try MatchFixture.decode(from: data(json)), line: line) {
                XCTAssertEqual($0 as? MatchFixtureError, .missingField(field), line: line)
            }
        }
        fail(#"{"id":"","home":"A","away":"B","dateOnly":"2026-12-18"}"#, "id")
        fail(#"{"id":" \t","home":"A","away":"B","dateOnly":"2026-12-18"}"#, "id")
        fail(#"{"id":"m","home":"","away":"B","dateOnly":"2026-12-18"}"#, "home")
        fail(#"{"id":"m","home":"A","away":"\n","dateOnly":"2026-12-18"}"#, "away")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"","dateOnly":""}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"  "}"#, "kickoffUtc")
    }

    func testABadDateIsATypedError() {
        func fail(_ json: String, _ field: String, line: UInt = #line) {
            XCTAssertThrowsError(try MatchFixture.decode(from: data(json)), line: line) {
                XCTAssertEqual($0 as? MatchFixtureError, .badDate(field), line: line)
            }
        }
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"2026-12-18 17:00"}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"yarın akşam"}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"2026-13-18T17:00:00Z"}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"2026-12-18T25:00:00Z"}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","dateOnly":"2026-02-30"}"#, "dateOnly")
        fail(#"{"id":"m","home":"A","away":"B","dateOnly":"18.12.2026"}"#, "dateOnly")
        // a field that is there and wrong is not quietly replaced by the other one
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"soon","dateOnly":"2026-12-18"}"#, "kickoffUtc")
        fail(#"{"id":"m","home":"A","away":"B","kickoffUtc":"2026-12-18T17:00:00Z","dateOnly":"2026-02-30"}"#, "dateOnly")
        XCTAssertThrowsError(try NextMatchResponse.decode(from: data(#"{"club":"Q1","generatedAt":"soon","match":null}"#))) {
            XCTAssertEqual($0 as? MatchFixtureError, .badDate("generatedAt"))
        }
    }

    // MARK: - instants and dates

    private func kickoff(_ stamp: String) throws -> Date? {
        try MatchFixture.decode(from: data(#"{"id":"m","home":"A","away":"B","kickoffUtc":"\#(stamp)"}"#)).kickoffUtc
    }

    private func dateOnly(_ day: String) throws -> String? {
        try MatchFixture.decode(from: data(#"{"id":"m","home":"A","away":"B","dateOnly":"\#(day)"}"#)).dateOnly
    }

    func testInstantsAcceptZAndOffsetsAndDropFractions() throws {
        let expected = Date(timeIntervalSince1970: 1_797_613_200)   // 2026-12-18T17:00:00Z
        for stamp in ["2026-12-18T17:00:00Z", "2026-12-18T17:00:00.000Z", "2026-12-18T17:00:00.9Z", "2026-12-18T17:00:00.123456789Z",
                      "2026-12-18T20:00:00+03:00", "2026-12-18T20:00:00+0300", "2026-12-18T12:00:00-05:00", "2026-12-18T12:00:00-0500",
                      "2026-12-18T17:00:00+00:00", "2026-12-18T17:00:00-00:00", "2026-12-18T20:00:00.5+03:00",
                      "2026-12-18T17:30:00+00:30", "2026-12-19T06:00:00+13:00"] {
            XCTAssertEqual(try kickoff(stamp), expected, stamp)
        }
        // an offset moves the date too
        XCTAssertEqual(try kickoff("2026-12-18T01:00:00+03:00"), MatchDayTestData.utc("2026-12-17T22:00:00Z"))
        XCTAssertEqual(try kickoff("2026-12-31T23:30:00-05:00"), MatchDayTestData.utc("2027-01-01T04:30:00Z"))
    }

    func testInstantsThatAreNotRealOrNotInTheContractFormAreBadDates() {
        let bad = ["2026-12-18T17:00:00", "2026-12-18T17:00Z", "2026-12-18 17:00:00Z", "2026-12-18T17:00:00z", "2026-12-18t17:00:00Z",
                   "2026-12-18T17:00:00.Z", "2026-12-18T17:00:00,5Z", "2026-12-18T17:00:00Zx", "2026-12-18T17:00:00+03",
                   "2026-12-18T17:00:00+3:00", "2026-12-18T17:00:00+03:0", "2026-12-18T17:00:00+03-00", "2026-12-18T17:00:00+03:00:00",
                   "2026-12-18T17:00:00+24:00", "2026-12-18T17:00:00+03:60", "2026-12-18T17:00:00 +03:00",
                   "2026-12-18T17:00:60Z", "2026-12-18T24:00:00Z", "2026-12-18T17:60:00Z", "2026-12-18T17:00:00UTC",
                   "2026-02-29T12:00:00Z", "2026-04-31T12:00:00Z", "2026-13-18T12:00:00Z", "2026-00-18T12:00:00Z",
                   "2026-12-00T12:00:00Z", "2026-12-32T12:00:00Z", "0000-12-18T17:00:00Z", "0000-01-01T00:00:00Z",
                   "20261218T170000Z", "18.12.2026 17:00", "1766077200"]
        for stamp in bad {
            XCTAssertThrowsError(try kickoff(stamp), stamp) {
                XCTAssertEqual($0 as? MatchFixtureError, .badDate("kickoffUtc"), stamp)
            }
        }
    }

    func testLeapDaysAreRealDatesOnlyInLeapYears() throws {
        for day in ["2028-02-29", "2000-02-29", "2400-02-29"] {
            XCTAssertEqual(try dateOnly(day), day)
            XCTAssertNotNil(try kickoff("\(day)T12:00:00Z"), day)
        }
        for day in ["2027-02-29", "2100-02-29", "1900-02-29", "2026-02-30"] {
            XCTAssertThrowsError(try dateOnly(day), day) { XCTAssertEqual($0 as? MatchFixtureError, .badDate("dateOnly"), day) }
            XCTAssertThrowsError(try kickoff("\(day)T12:00:00Z"), day) { XCTAssertEqual($0 as? MatchFixtureError, .badDate("kickoffUtc"), day) }
        }
        XCTAssertEqual(try kickoff("2000-02-29T12:00:00Z"), Date(timeIntervalSince1970: 951_825_600))
        XCTAssertEqual(try kickoff("2028-02-29T12:00:00Z"), MatchDayTestData.utc("2028-02-29T12:00:00Z"))
    }

    func testTheEdgesOfTheCalendarAreCountedByPlainDayArithmetic() throws {
        XCTAssertEqual(try kickoff("1970-01-01T00:00:00Z"), Date(timeIntervalSince1970: 0))
        XCTAssertEqual(try kickoff("1969-12-31T23:59:59Z"), Date(timeIntervalSince1970: -1))
        XCTAssertEqual(try kickoff("0001-01-01T00:00:00Z"), Date(timeIntervalSince1970: -62_135_596_800))
        XCTAssertEqual(try kickoff("9999-12-31T23:59:59Z"), Date(timeIntervalSince1970: 253_402_300_799))
        XCTAssertEqual(try dateOnly("0001-01-01"), "0001-01-01")
        XCTAssertEqual(try dateOnly("9999-12-31"), "9999-12-31")
    }

    func testADateOnlyMustBeARealDateInTheExactForm() throws {
        XCTAssertEqual(try dateOnly("2026-12-18"), "2026-12-18")
        XCTAssertEqual(try dateOnly("  2026-12-18 "), "2026-12-18")
        for day in ["0000-12-18", "0000-01-01", "2026-00-10", "2026-13-01", "2026-12-00", "2026-12-32", "2026-04-31", "2026-1-18",
                    "2026-12-1", "20261218", "2026/12/18", "18.12.2026", "10000-01-01", "2026-12-18T00:00:00Z", "-001-12-18", "２０２６-12-18"] {
            XCTAssertThrowsError(try dateOnly(day), day) {
                XCTAssertEqual($0 as? MatchFixtureError, .badDate("dateOnly"), day)
            }
        }
    }

    // MARK: - coordinates

    private func venue(_ coordinates: String) throws -> MatchFixture {
        try MatchFixture.decode(from: data(#"{"id":"m","home":"A","away":"B","dateOnly":"2026-12-18","venueName":"Saha",\#(coordinates)}"#))
    }

    func testACompleteFinitePairInRangeIsKept() throws {
        for (coordinates, lat, lon) in [(#""venueLat":41.5,"venueLon":29.5"#, 41.5, 29.5), (#""venueLat":90,"venueLon":180"#, 90.0, 180.0),
                                        (#""venueLat":-90,"venueLon":-180"#, -90.0, -180.0), (#""venueLat":0,"venueLon":0"#, 0.0, 0.0)] {
            let match = try venue(coordinates)
            XCTAssertEqual(match.venueLat, lat, coordinates)
            XCTAssertEqual(match.venueLon, lon, coordinates)
        }
    }

    func testCoordinatesThatAreNotACompleteValidPairAreBothLeftOut() throws {
        for bad in [#""venueLat":91,"venueLon":29"#, #""venueLat":90.0001,"venueLon":29"#, #""venueLat":-90.0001,"venueLon":29"#,
                    #""venueLat":41,"venueLon":-181"#, #""venueLat":41,"venueLon":180.0001"#, #""venueLat":41"#, #""venueLon":29"#,
                    #""venueLat":null,"venueLon":29"#, #""venueLat":41,"venueLon":null"#, #""venueLat":null,"venueLon":null"#,
                    #""venueLat":95,"venueLon":200"#] {
            let match = try venue(bad)
            XCTAssertNil(match.venueLat, bad)
            XCTAssertNil(match.venueLon, bad)
            XCTAssertEqual(match.venueName, "Saha", bad)
        }
    }
}
