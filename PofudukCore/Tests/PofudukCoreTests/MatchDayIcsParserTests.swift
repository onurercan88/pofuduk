import XCTest
@testable import PofudukCore

/// The calendar (ICS) parser on synthetic text; mirrored by the Android `IcsFixtureParserTest`.
final class MatchDayIcsParserTests: XCTestCase {
    private typealias T = MatchDayTestData

    private func parse(_ events: String..., competition: String? = "Süper Lig", uefa: Bool = false) -> [MatchFixture] {
        IcsFixtureParser.parse(T.calendar(events), competition: competition, isUefa: uefa)
    }

    func testReadsATimedUtcEvent() {
        let fixtures = parse(T.event("UID:abc-1@example.test", "DTSTAMP:20261201T000000Z", "DTSTART:20261218T170000Z",
                                     "DTEND:20261218T190000Z", "SUMMARY:Kasımpaşa - Fenerbahçe", "STATUS:CONFIRMED"))
        XCTAssertEqual(fixtures, [
            MatchFixture(id: "abc-1@example.test", competition: "Süper Lig", isUefa: false, home: "Kasımpaşa", away: "Fenerbahçe",
                         kickoffUtc: T.utc("2026-12-18T17:00:00Z"), dateOnly: nil, venueName: nil, venueLat: nil, venueLon: nil,
                         finished: false)
        ])
    }

    func testCompetitionAndUefaFlagComeFromTheCaller() {
        let fixtures = parse(T.event("UID:u1", "DTSTART:20261218T170000Z", "SUMMARY:A - B"), competition: nil, uefa: true)
        XCTAssertNil(fixtures[0].competition)
        XCTAssertTrue(fixtures[0].isUefa)
    }

    func testUnfoldsLinesWithCrlfLfSpaceAndTab() {
        let crlf = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:fold-1\r\nDTSTART:20261218T170000Z\r\nSUMMARY:Kasım\r\n paşa - Fener\r\n\tbahçe\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let lf = crlf.replacingOccurrences(of: "\r\n", with: "\n")
        for text in [crlf, lf] {
            let fixtures = IcsFixtureParser.parse(text, competition: nil, isUefa: false)
            XCTAssertEqual(fixtures.count, 1)
            XCTAssertEqual(fixtures.first?.home, "Kasımpaşa")
            XCTAssertEqual(fixtures.first?.away, "Fenerbahçe")
        }
        // the fold may also fall inside the value of a date
        let inDate = IcsFixtureParser.parse("BEGIN:VEVENT\nUID:f2\nDTSTART:2026121\n 8T170000Z\nSUMMARY:Ç - Ü\nEND:VEVENT\n", competition: nil, isUefa: false)
        XCTAssertEqual(inDate.first?.kickoffUtc, T.utc("2026-12-18T17:00:00Z"))
    }

    func testOnlyTheFirstSpacedHyphenSeparatesTheTeams() {
        let fixtures = parse(
            T.event("UID:h1", "DTSTART:20261218T170000Z", "SUMMARY:Bodrum-Spor - Adana Demir-spor"),
            T.event("UID:h2", "DTSTART:20261218T180000Z", "SUMMARY:Home - Away - Reserves"),
            T.event("UID:h3", "DTSTART:20261218T190000Z", "SUMMARY:Home  -  Away"))
        XCTAssertEqual(fixtures.map(\.home), ["Bodrum-Spor", "Home", "Home"])
        XCTAssertEqual(fixtures.map(\.away), ["Adana Demir-spor", "Away - Reserves", "Away"])
    }

    func testATrailingScoreMeansFinishedAndIsNotPartOfTheAwayName() {
        let fixtures = parse(
            T.event("UID:s1", "DTSTART:20261201T170000Z", "SUMMARY:Galatasaray - Beşiktaş (2-1)"),
            T.event("UID:s2", "DTSTART:20261202T170000Z", "SUMMARY:Trabzonspor - Kasımpaşa (0 - 0)"),
            T.event("UID:s3", "DTSTART:20261203T170000Z", "SUMMARY:Fenerbahçe - Arsenal"))
        XCTAssertEqual(fixtures.map(\.away), ["Beşiktaş", "Kasımpaşa", "Arsenal"])
        XCTAssertEqual(fixtures.map(\.finished), [true, true, false])
    }

    func testTheScoreSuffixGrammar() {
        // (summary, away name left, finished)
        let cases: [(String, String, Bool)] = [
            ("Home - Away(2-1)", "Away", true),               // no space needed before the bracket
            ("Home - Away (2-1)", "Away", true),
            ("Home - Away (2 - 1)", "Away", true),
            ("Home - Away (10-12)", "Away", true),
            ("Home - Away (2 -1)", "Away", true),
            ("Home - Away (2- 1)", "Away", true),
            ("Home - Away (U19) (1-0)", "Away (U19)", true),
            ("Home - Away (2-1) ", "Away", true),             // blanks after the bracket are no part of the line
            ("Home - Away ( 2-1)", "Away ( 2-1)", false),     // no spaces right after "("
            ("Home - Away (2-1 )", "Away (2-1 )", false),     // or before ")"
            ("Home - Away (2-)", "Away (2-)", false),
            ("Home - Away (-1)", "Away (-1)", false),
            ("Home - Away (2:1)", "Away (2:1)", false),
            ("Home - Away (a-b)", "Away (a-b)", false),
            ("Home - Away (2-1-0)", "Away (2-1-0)", false),
            ("Home - Away ()", "Away ()", false),
            ("Home - Away (2-1) x", "Away (2-1) x", false),   // only at the very end
            ("Home - Away (2-1", "Away (2-1", false)
        ]
        for (summary, away, finished) in cases {
            let fixtures = parse(T.event("UID:g", "DTSTART:20261218T170000Z", "SUMMARY:\(summary)"))
            XCTAssertEqual(fixtures.map(\.home), ["Home"], summary)
            XCTAssertEqual(fixtures.map(\.away), [away], summary)
            XCTAssertEqual(fixtures.map(\.finished), [finished], summary)
        }
        // a score with nothing before it leaves no teams
        XCTAssertEqual(parse(T.event("UID:g", "DTSTART:20261218T170000Z", "SUMMARY:(2-1)")), [])
    }

    func testBracketsThatAreNotAScoreStay() {
        let fixtures = parse(
            T.event("UID:b1", "DTSTART:20261218T170000Z", "SUMMARY:Fenerbahçe - Galatasaray (U19)"),
            T.event("UID:b2", "DTSTART:20261219T170000Z", "SUMMARY:Fenerbahçe (K) - Galatasaray (K)"))
        XCTAssertEqual(fixtures.map(\.away), ["Galatasaray (U19)", "Galatasaray (K)"])
        XCTAssertEqual(fixtures.map(\.home), ["Fenerbahçe", "Fenerbahçe (K)"])
        XCTAssertEqual(fixtures.map(\.finished), [false, false])
    }

    func testADateOnlyEventHasNoKickoff() {
        let fixtures = parse(T.event("UID:d1", "DTSTART;VALUE=DATE:20261220", "SUMMARY:Konyaspor - Rizespor"))
        XCTAssertNil(fixtures[0].kickoffUtc)
        XCTAssertEqual(fixtures[0].dateOnly, "2026-12-20")
    }

    func testADateNeedsNoValueParameterAndIgnoresAZone() {
        let fixtures = parse(
            T.event("UID:d1", "DTSTART:20261220", "SUMMARY:A - B"),
            T.event("UID:d2", "DTSTART;TZID=Europe/Istanbul:20261221", "SUMMARY:C - D"),
            T.event("UID:d3", "DTSTART;TZID=Nowhere/Land:20261222", "SUMMARY:E - F"),
            T.event("UID:d4", "DTSTART;VALUE=DATE:20261223", "SUMMARY:G - H"))
        XCTAssertEqual(fixtures.map(\.id), ["d1", "d2", "d3", "d4"])
        XCTAssertEqual(fixtures.map(\.dateOnly), ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"])
        XCTAssertEqual(fixtures.map(\.kickoffUtc), [nil, nil, nil, nil])
    }

    func testMidnightInAKnownZoneIsARealInstant() {
        let fixtures = parse(T.event("UID:z", "DTSTART;TZID=Europe/Istanbul:20261218T000000", "SUMMARY:A - B"))
        XCTAssertEqual(fixtures.first?.kickoffUtc, T.utc("2026-12-17T21:00:00Z"))
        XCTAssertNil(fixtures.first?.dateOnly)
    }

    func testMidnightUtcIsAPlaceholderAndStaysDateOnly() {
        let fixtures = parse(T.event("UID:m1", "DTSTART:20261221T000000Z", "SUMMARY:Konyaspor - Rizespor"),
                             T.event("UID:m2", "DTSTART:20261221T000100Z", "SUMMARY:Alanyaspor - Antalyaspor"))
        XCTAssertNil(fixtures[0].kickoffUtc)
        XCTAssertEqual(fixtures[0].dateOnly, "2026-12-21")
        XCTAssertEqual(fixtures[1].kickoffUtc, T.utc("2026-12-21T00:01:00Z"))
        XCTAssertNil(fixtures[1].dateOnly)
    }

    func testLocalTimeWithATzidIsConvertedInThatZone() {
        let fixtures = parse(
            T.event("UID:z1", "DTSTART;TZID=Europe/Istanbul:20261218T200000", "SUMMARY:A - B"),
            T.event("UID:z2", "DTSTART;TZID=\"Europe/London\":20260715T200000", "SUMMARY:C - D"),
            T.event("UID:z3", "DTSTART;TZID=Europe/London:20261215T200000", "SUMMARY:E - F"))
        XCTAssertEqual(fixtures.map(\.id), ["z2", "z3", "z1"])
        XCTAssertEqual(fixtures.first { $0.id == "z1" }?.kickoffUtc, T.utc("2026-12-18T17:00:00Z"))
        // London in July is on summer time (UTC+1), in December on UTC
        XCTAssertEqual(fixtures.first { $0.id == "z2" }?.kickoffUtc, T.utc("2026-07-15T19:00:00Z"))
        XCTAssertEqual(fixtures.first { $0.id == "z3" }?.kickoffUtc, T.utc("2026-12-15T20:00:00Z"))
    }

    func testLocalTimeWithoutAKnownZoneIsSkipped() {
        let fixtures = parse(
            T.event("UID:k1", "DTSTART;TZID=Nowhere/Land:20261218T200000", "SUMMARY:A - B"),
            T.event("UID:k2", "DTSTART:20261218T200000", "SUMMARY:C - D"),
            T.event("UID:k3", "DTSTART:20261218T200000Z", "SUMMARY:E - F"),
            T.event("UID:k4", "DTSTART;TZID=:20261218T200000", "SUMMARY:G - H"),
            T.event("UID:k5", "DTSTART;VALUE=DATE-TIME:20261218T200000", "SUMMARY:I - J"))
        XCTAssertEqual(fixtures.map(\.id), ["k3"])
    }

    func testDateValuesAreReadAsWritten() {
        // 't' and 'z' in lower case are not an ICS date-time
        for value in ["20261218t170000Z", "20261218T170000z", "20261218t170000z"] {
            XCTAssertEqual(parse(T.event("UID:c", "DTSTART:\(value)", "SUMMARY:A - B")), [], value)
        }
        XCTAssertEqual(parse(T.event("UID:c", "DTSTART;TZID=Europe/Istanbul:20261218t200000", "SUMMARY:A - B")), [])
    }

    func testPropertyNamesAreNotCaseSensitive() {
        let text = "begin:vcalendar\r\nbegin:vevent\r\nuid:low\r\nsummary:A - B\r\ndtstart;value=date:20261222\r\nend:vevent\r\nend:vcalendar\r\n"
        let found = IcsFixtureParser.parse(text, competition: nil, isUefa: false)
        XCTAssertEqual(found.map(\.id), ["low"])
        XCTAssertEqual(found.first?.dateOnly, "2026-12-22")
        // the zone name of a parameter keeps its spelling, the parameter's own name does not matter
        let zoned = "begin:vevent\r\nuid:tz\r\ndtstart;tzid=Europe/Istanbul:20261218T200000\r\nsummary:A - B\r\nlocation:Saha\r\nend:vevent\r\n"
        let found2 = IcsFixtureParser.parse(zoned, competition: nil, isUefa: false)
        XCTAssertEqual(found2.first?.kickoffUtc, T.utc("2026-12-18T17:00:00Z"))
        XCTAssertEqual(found2.first?.venueName, "Saha")
    }

    func testALeadingByteOrderMarkIsIgnored() {
        // no VCALENDAR wrapper and one event: the mark is on the very line that opens it
        let body = "BEGIN:VEVENT\r\nUID:bom\r\nDTSTART:20261218T170000Z\r\nSUMMARY:A - B\r\nEND:VEVENT\r\n"
        func ids(_ text: String) -> [String] { IcsFixtureParser.parse(text, competition: nil, isUefa: false).map(\.id) }
        XCTAssertEqual(ids(body), ["bom"])
        XCTAssertEqual(ids("\u{FEFF}" + body), ["bom"])
        XCTAssertEqual(ids("\u{FEFF}" + body.replacingOccurrences(of: "\r\n", with: "\n")), ["bom"])
        // exactly one mark is dropped, and only at the very start of the text
        XCTAssertEqual(ids("\u{FEFF}\u{FEFF}" + body), [])
        XCTAssertEqual(ids(" \u{FEFF}" + body), [])
        XCTAssertEqual(ids("\u{FEFF}" + T.calendar([T.event("UID:w", "DTSTART:20261218T170000Z", "SUMMARY:A - B")])), ["w"])
        XCTAssertEqual(ids("\u{FEFF}"), [])
    }

    func testOnlyLfAndCrlfEndALine() {
        // a lone CR is no line break: the whole text is one line, with no event in it
        XCTAssertEqual(IcsFixtureParser.parse("BEGIN:VEVENT\rUID:cr\rDTSTART:20261218T170000Z\rSUMMARY:A - B\rEND:VEVENT\r", competition: nil, isUefa: false), [])
        // ... and one inside a line stays inside it: this SUMMARY runs on into the next text, so the event never ends
        XCTAssertEqual(IcsFixtureParser.parse("BEGIN:VEVENT\nUID:cr\nDTSTART:20261218T170000Z\nSUMMARY:A - B\rEND:VEVENT\n", competition: nil, isUefa: false), [])
        // LF and CRLF mixed in one file are both line ends
        let mixed = "BEGIN:VEVENT\nUID:mix\r\nDTSTART:20261218T170000Z\nSUMMARY:A - B\r\nEND:VEVENT\n"
        XCTAssertEqual(IcsFixtureParser.parse(mixed, competition: nil, isUefa: false).map(\.id), ["mix"])
    }

    func testLocationIsDecodedAndEmptyOnesAreIgnored() {
        let fixtures = parse(
            T.event("UID:l1", "DTSTART:20261218T170000Z", "SUMMARY:A - B", "LOCATION:Atatürk Olimpiyat Stadı\\, İstanbul"),
            T.event("UID:l2", "DTSTART:20261218T180000Z", "SUMMARY:C - D", "LOCATION:"),
            T.event("UID:l3", "DTSTART:20261218T190000Z", "SUMMARY:E - F", "LOCATION:   "),
            T.event("UID:l4", "DTSTART:20261218T200000Z", "SUMMARY:G - H", "LOCATION:Saha\\; kuzey\\nKapı \\\\ 2"),
            T.event("UID:l5", "DTSTART:20261218T210000Z", "SUMMARY:I - J"))
        XCTAssertEqual(fixtures.map(\.venueName), ["Atatürk Olimpiyat Stadı, İstanbul", nil, nil, "Saha; kuzey\nKapı \\ 2", nil])
    }

    func testOnlyFiveBackslashEscapesAreDecoded() {
        let fixtures = parse(
            T.event("UID:e1", "DTSTART:20261218T170000Z", "SUMMARY:Ev\\, Sahibi - Konuk\\; Takım\\\\2", "LOCATION:A\\\\B\\NC\\nD\\,E\\;F"),
            // any other backslash sequence, and a backslash at the very end, stay exactly as written
            T.event("UID:e2", "DTSTART:20261218T180000Z", "SUMMARY:Ev\\x - Dep\\:", "LOCATION:Saha\\t\\:\\\"\\u0041 end\\"),
            T.event("UID:e3", "DTSTART:20261218T190000Z", "SUMMARY:C\\N\\nD - E", "LOCATION:\\\\\\\\"))
        XCTAssertEqual(fixtures.map(\.home), ["Ev, Sahibi", "Ev\\x", "C\n\nD"])
        XCTAssertEqual(fixtures.map(\.away), ["Konuk; Takım\\2", "Dep\\:", "E"])
        XCTAssertEqual(fixtures.map(\.venueName), ["A\\B\nC\nD,E;F", "Saha\\t\\:\\\"\\u0041 end\\", "\\\\"])
    }

    func testIdFallsBackToAStableStringWithoutAUid() {
        let timed = parse(T.event("DTSTART:20261218T170000Z", "SUMMARY:Kasımpaşa - Fenerbahçe"))
        XCTAssertEqual(timed[0].id, "Kasımpaşa|Fenerbahçe|1797613200")
        XCTAssertEqual(parse(T.event("DTSTART:20261218T170000Z", "SUMMARY:Kasımpaşa - Fenerbahçe (1-0)"))[0].id, timed[0].id)
        let dated = parse(T.event("UID:  ", "DTSTART;VALUE=DATE:20261220", "SUMMARY:Konyaspor - Rizespor"))
        XCTAssertEqual(dated[0].id, "Konyaspor|Rizespor|2026-12-20")
        // an empty UID counts as none; the time is the instant in seconds, whatever zone the file wrote it in
        XCTAssertEqual(parse(T.event("UID:", "DTSTART:20261218T170000Z", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|1797613200")
        XCTAssertEqual(parse(T.event("DTSTART;TZID=Europe/Istanbul:20261218T200000", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|1797613200")
        // a midnight-UTC placeholder is a date, not a time
        XCTAssertEqual(parse(T.event("DTSTART:20261221T000000Z", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|2026-12-21")
    }

    func testEventsWithoutAReadableSummaryOrStartAreSkipped() {
        let fixtures = parse(
            T.event("UID:x1", "DTSTART:20261218T170000Z"),
            T.event("UID:x2", "DTSTART:20261218T170000Z", "SUMMARY:Tek takım adı"),
            T.event("UID:x3", "DTSTART:20261218T170000Z", "SUMMARY: - Away"),
            T.event("UID:x4", "DTSTART:20261218T170000Z", "SUMMARY:Home - "),
            T.event("UID:x5", "SUMMARY:A - B"),
            T.event("UID:x6", "DTSTART:soon", "SUMMARY:A - B"),
            T.event("UID:x7", "DTSTART:20261318T170000Z", "SUMMARY:A - B"),
            T.event("UID:x8", "DTSTART:20261218T250000Z", "SUMMARY:A - B"),
            T.event("UID:x9", "DTSTART:20261218T170000Z", "SUMMARY:Fenerbahçe vs Galatasaray"),
            T.event("UID:x10", "DTSTART:2026", "SUMMARY:A - B"),
            T.event("UID:x11", "DTSTART:20260230T170000Z", "SUMMARY:A - B"),
            T.event("UID:x12", "DTSTART:20261218T176000Z", "SUMMARY:A - B"),
            T.event("UID:x13", "SUMMARY"),
            T.event("UID:ok", "DTSTART:20261218T170000Z", "SUMMARY:A - B"))
        XCTAssertEqual(fixtures.map(\.id), ["ok"])
    }

    func testOnlyVeventBlocksAreRead() {
        let text = [
            "BEGIN:VCALENDAR",
            "BEGIN:VTIMEZONE", "TZID:Europe/Istanbul", "BEGIN:STANDARD", "DTSTART:19700101T000000", "SUMMARY:Not - AMatch", "END:STANDARD", "END:VTIMEZONE",
            "BEGIN:VTODO", "UID:todo", "DTSTART:20261218T170000Z", "SUMMARY:Task - Force", "END:VTODO",
            "BEGIN:VEVENT", "UID:real", "DTSTART:20261218T170000Z", "SUMMARY:Home - Away",
            "BEGIN:VALARM", "ACTION:DISPLAY", "SUMMARY:Alarm - Text", "DTSTART:20250101T000000Z", "END:VALARM",
            "END:VEVENT", "END:VCALENDAR"
        ].joined(separator: "\r\n")
        let fixtures = IcsFixtureParser.parse(text, competition: nil, isUefa: false)
        XCTAssertEqual(fixtures.map(\.id), ["real"])
        XCTAssertEqual(fixtures[0].home, "Home")
        XCTAssertEqual(fixtures[0].kickoffUtc, T.utc("2026-12-18T17:00:00Z"))
    }

    func testAnAlarmInsideAnEventDoesNotReplaceItsSummaryOrStart() {
        let text = [
            "BEGIN:VCALENDAR",
            "BEGIN:VEVENT", "UID:with-alarm",
            "BEGIN:VALARM", "ACTION:DISPLAY", "SUMMARY:Reminder - Soon", "DTSTART:20250101T000000Z", "END:VALARM",
            "SUMMARY:Real - Match", "DTSTART:20261218T170000Z",
            "END:VEVENT", "END:VCALENDAR"
        ].joined(separator: "\r\n")
        let fixtures = IcsFixtureParser.parse(text, competition: nil, isUefa: false)
        XCTAssertEqual(fixtures.map(\.home), ["Real"])
        XCTAssertEqual(fixtures.first?.kickoffUtc, T.utc("2026-12-18T17:00:00Z"))
    }

    func testATruncatedLastEventIsDropped() {
        let whole = T.calendar([T.event("UID:a", "DTSTART:20261218T170000Z", "SUMMARY:A - B")])
        let cut = whole.replacingOccurrences(of: "END:VCALENDAR\r\n", with: "")
            + "BEGIN:VEVENT\r\nUID:cut\r\nSUMMARY:C - D\r\nDTSTART:20261219T170000Z\r\n"
        XCTAssertEqual(IcsFixtureParser.parse(cut, competition: nil, isUefa: false).map(\.id), ["a"])
    }

    func testEmptyAndGarbageTextGivesNoFixtures() {
        for text in ["", "\r\n\r\n", "hello", "BEGIN:VCALENDAR", "\u{0}\u{1}:::;;;", "END:VEVENT\r\nEND:VEVENT", " \r\n \r\n", "\u{FEFF}",
                     "BEGIN:VEVENT\r\nEND:VEVENT"] {
            XCTAssertEqual(IcsFixtureParser.parse(text, competition: nil, isUefa: false), [], text)
        }
    }

    func testSortedByKickoffThenHomeName() {
        let fixtures = parse(
            T.event("UID:o1", "DTSTART:20261219T170000Z", "SUMMARY:Zeta - Y"),
            T.event("UID:o2", "DTSTART:20261218T170000Z", "SUMMARY:Beta - Y"),
            T.event("UID:o3", "DTSTART:20261218T170000Z", "SUMMARY:Alfa - Y"),
            T.event("UID:o4", "DTSTART;VALUE=DATE:20261218", "SUMMARY:Gama - Y"),
            T.event("UID:o5", "DTSTART:20261218T000000Z", "SUMMARY:Alfa - Z"),
            T.event("UID:o6", "DTSTART:20261217T230000Z", "SUMMARY:Omega - Y"))
        // 17 Dec 23:00, then the day-only ones at 18 Dec 00:00 (Alfa, Gama), then 18 Dec 17:00 (Alfa, Beta), then 19 Dec
        XCTAssertEqual(fixtures.map(\.id), ["o6", "o5", "o4", "o3", "o2", "o1"])
    }

    func testGarbageNeverCrashes() {
        let inputs = ["", "\r\n\r\n", "BEGIN:VEVENT", "END:VEVENT", "no colon here\nSUMMARY", ":::\n;;;\n", "BEGIN:VEVENT\nSUMMARY:A - B",
                      "BEGIN:VEVENT\nBEGIN:VEVENT\nUID:r\nDTSTART:20261218T170000Z\nSUMMARY:A - B\nEND:VEVENT\nEND:VEVENT",
                      " leading fold\n continuation", "\u{FEFF}BEGIN:VEVENT\nUID:bom\nDTSTART:20261218T170000Z\nSUMMARY:A - B\nEND:VEVENT",
                      "BEGIN:VEVENT\nDTSTART;TZID=\"Europe/Istanbul:20261218T170000\nSUMMARY:A - B\nEND:VEVENT",
                      "BEGIN:VEVENT\nSUMMARY:A - B (\nDTSTART:20261218T170000Z\nEND:VEVENT", "BEGIN:VEVENT\nSUMMARY:\\\nDTSTART:20261218T170000Z\nEND:VEVENT"]
        for text in inputs { _ = IcsFixtureParser.parse(text, competition: nil, isUefa: false) }
        // an event that restarts (no END) is replaced by the next one; one that is cut off at the end is dropped
        XCTAssertEqual(IcsFixtureParser.parse(inputs[7], competition: nil, isUefa: false).map(\.id), ["r"])
        XCTAssertEqual(IcsFixtureParser.parse(inputs[6], competition: nil, isUefa: false), [])
        XCTAssertEqual(IcsFixtureParser.parse(inputs[9], competition: nil, isUefa: false).map(\.id), ["bom"])
    }

    func testABigFileParsesInWellUnderASecond() {
        func pad2(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        // folded at 75 characters like a real feed
        func fold(_ line: String) -> String {
            var out = ""
            var rest = Substring(line)
            while !rest.isEmpty {
                let chunk = rest.prefix(out.isEmpty ? 75 : 74)
                out += (out.isEmpty ? "" : "\r\n ") + String(chunk)
                rest = rest.dropFirst(chunk.count)
            }
            return out
        }
        let filler = String(repeating: "Lorem ipsum dolor sit amet, ", count: 16)
        var events: [String] = []
        for i in 0..<2000 {
            let stamp = "2026\(pad2(1 + i % 12))\(pad2(1 + i % 28))T\(pad2(10 + i % 12))0000Z"
            events.append(T.event("UID:big-\(i)@example.test", "DTSTAMP:20261201T000000Z", "DTSTART:\(stamp)", "DTEND:\(stamp)",
                                  "SUMMARY:Takım \(i) - Rakip \(i) (1-0)", "CATEGORIES:Football", fold("DESCRIPTION:" + filler),
                                  "LOCATION:Saha \(i)\\, Şehir", "TRANSP:TRANSPARENT"))
        }
        let text = T.calendar(events)
        XCTAssertGreaterThan(text.utf8.count, 1_200_000)
        let started = Date()
        let fixtures = IcsFixtureParser.parse(text, competition: "Test", isUefa: false)
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual(fixtures.count, 2000)
        XCTAssertEqual(fixtures.filter(\.finished).count, 2000)
        XCTAssertLessThan(seconds, 1.0)
        XCTAssertEqual(fixtures.first?.venueName?.hasPrefix("Saha "), true)
        for (a, b) in zip(fixtures, fixtures.dropFirst()) {
            XCTAssertLessThanOrEqual(a.kickoffUtc ?? .distantPast, b.kickoffUtc ?? .distantPast)
        }
    }
}
