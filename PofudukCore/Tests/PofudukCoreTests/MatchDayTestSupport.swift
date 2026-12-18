import Foundation
@testable import PofudukCore

/// Shared data of the MatchDay tests: synthetic calendar text and a small club table (five Turkish clubs plus one in
/// London for the clock-change cases). The Android `MatchDayTestData` holds exactly the same clubs (ids, names,
/// aliases, stadium names, coordinates and zones), and the test cases of the two platforms are twins with the same
/// inputs and expected values: change one side, change the other.
enum MatchDayTestData {
    /// An instant written as "2026-12-18T17:00:00Z"; read by Foundation, not by the code under test.
    static func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    static let istanbul = "Europe/Istanbul"
    static let london = "Europe/London"

    static let fenerbahce = Club(id: "fenerbahce", name: "Fenerbahçe", aliases: ["Fenerbahce", "Fenerbahçe SK"],
                                 stadium: Stadium(name: "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi", lat: 40.9877, lon: 29.0369, timezone: istanbul))
    static let galatasaray = Club(id: "galatasaray", name: "Galatasaray", aliases: ["Galatasaray SK", "Galatasaray A.Ş."],
                                  stadium: Stadium(name: "RAMS Park", lat: 41.1033, lon: 28.9906, timezone: istanbul))
    static let besiktas = Club(id: "besiktas", name: "Beşiktaş", aliases: ["Besiktas", "Beşiktaş JK"],
                               stadium: Stadium(name: "Beşiktaş Stadyumu", lat: 41.0391, lon: 28.9946, timezone: istanbul))
    static let trabzonspor = Club(id: "trabzonspor", name: "Trabzonspor", aliases: ["Trabzonspor A.Ş."],
                                  stadium: Stadium(name: "Papara Park", lat: 40.9983, lon: 39.7742, timezone: istanbul))
    static let kasimpasa = Club(id: "kasimpasa", name: "Kasımpaşa", aliases: ["Kasimpasa SK"],
                                stadium: Stadium(name: "Recep Tayyip Erdoğan Stadyumu", lat: 41.0366, lon: 28.9657, timezone: istanbul))
    static let arsenal = Club(id: "arsenal", name: "Arsenal", aliases: ["Arsenal FC"],
                              stadium: Stadium(name: "Emirates Stadium", lat: 51.5549, lon: -0.1084, timezone: london))

    static let catalog = ClubCatalog(clubs: [fenerbahce, galatasaray, besiktas, trabzonspor, kasimpasa, arsenal])

    /// A calendar file around the given VEVENT blocks (CRLF line ends, as real feeds have).
    static func calendar(_ events: [String]) -> String {
        (["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Synthetic test feed//EN"] + events + ["END:VCALENDAR"])
            .joined(separator: "\r\n") + "\r\n"
    }

    /// One VEVENT block from its property lines.
    static func event(_ lines: String...) -> String {
        (["BEGIN:VEVENT"] + lines + ["END:VEVENT"]).joined(separator: "\r\n")
    }

    /// A fixture with just what the rule and venue tests need.
    static func fixture(home: String = "Kasımpaşa", away: String = "Fenerbahçe", kickoff: Date? = nil, dateOnly: String? = nil,
                        uefa: Bool = false, venueName: String? = nil, lat: Double? = nil, lon: Double? = nil) -> MatchFixture {
        MatchFixture(id: "t-1", competition: "Süper Lig", isUefa: uefa, home: home, away: away, kickoffUtc: kickoff,
                     dateOnly: dateOnly, venueName: venueName, venueLat: lat, venueLon: lon)
    }
}
