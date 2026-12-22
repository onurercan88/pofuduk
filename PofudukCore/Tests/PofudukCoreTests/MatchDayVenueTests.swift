import XCTest
@testable import PofudukCore

/// `VenueResolver`: where the match is played; mirrored by the Android `VenueResolverTest`.
final class MatchDayVenueTests: XCTestCase {
    private typealias T = MatchDayTestData

    private func resolve(_ fixture: MatchFixture) -> ResolvedVenue? { VenueResolver.resolve(fixture, catalog: T.catalog) }

    func testTheFixturesOwnCoordinatesComeFirst() {
        let venue = resolve(T.fixture(home: "Kasımpaşa", venueName: "Neutral Arena", lat: 36.9, lon: 30.7))
        XCTAssertEqual(venue, ResolvedVenue(name: "Neutral Arena", lat: 36.9, lon: 30.7, timezone: nil, source: .fixtureCoordinates, approximate: false))
    }

    func testTheZoneOfOwnCoordinatesIsLookedUpFromTheStadiumName() {
        let venue = resolve(T.fixture(home: "Arsenal", venueName: "EMIRATES STADIUM", lat: 51.55, lon: -0.11))
        XCTAssertEqual(venue?.source, .fixtureCoordinates)
        XCTAssertEqual(venue?.name, "EMIRATES STADIUM")
        XCTAssertEqual(venue?.lat, 51.55)
        XCTAssertEqual(venue?.timezone, T.london)
    }

    func testCoordinatesWithoutAVenueNameHaveNoNameAndNoZone() {
        let venue = resolve(T.fixture(home: "Arsenal", lat: 51.55, lon: -0.11))
        XCTAssertEqual(venue?.source, .fixtureCoordinates)
        XCTAssertEqual(venue?.name, "")
        XCTAssertNil(venue?.timezone)
    }

    func testAStadiumNameThatTheCatalogKnowsGivesTheCatalogStadium() {
        let venue = resolve(T.fixture(home: "Somebody Else", venueName: "RAMS PARK"))
        XCTAssertEqual(venue, ResolvedVenue(name: "RAMS Park", lat: 41.1033, lon: 28.9906, timezone: T.istanbul, source: .catalogStadium, approximate: false))
        let folded = resolve(T.fixture(home: "Somebody Else", venueName: "ulker stadyumu sukru saracoglu spor kompleksi"))
        XCTAssertEqual(folded?.source, .catalogStadium)
        XCTAssertEqual(folded?.name, "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi")
    }

    func testTheHomeClubsStadiumIsUsedWithoutAnyVenueInfo() {
        let venue = resolve(T.fixture(home: "Fenerbahçe", away: "Galatasaray"))
        XCTAssertEqual(venue, ResolvedVenue(name: "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi", lat: 40.9877, lon: 29.0369,
                                            timezone: T.istanbul, source: .homeClubStadium, approximate: false))
    }

    func testTheDerbyIsAtKadikoyOnlyWhenFenerbahceIsHome() {
        XCTAssertEqual(resolve(T.fixture(home: "Fenerbahçe", away: "Galatasaray"))?.lat, 40.9877)
        let away = resolve(T.fixture(home: "Galatasaray", away: "Fenerbahçe"))
        XCTAssertEqual(away?.name, "RAMS Park")
        XCTAssertEqual(away?.lat, 41.1033)
        XCTAssertEqual(away?.source, .homeClubStadium)
    }

    func testAnUnknownVenueNameFallsBackToTheHomeClub() {
        let venue = resolve(T.fixture(home: "Trabzonspor", venueName: "Some Unknown Ground"))
        XCTAssertEqual(venue?.source, .homeClubStadium)
        XCTAssertEqual(venue?.name, "Papara Park")
        XCTAssertEqual(venue?.approximate, true) // it may be neutral ground
    }

    func testTheHomeGroundIsRecognisedWithItsCityBehindAComma() {
        let own = resolve(T.fixture(home: "Trabzonspor", venueName: "Papara Park, Trabzon"))
        XCTAssertEqual(own?.source, .catalogStadium)
        XCTAssertEqual(own?.approximate, false)
        // Somebody else's ground is not: the name before the comma could be anybody's.
        let other = resolve(T.fixture(home: "Trabzonspor", venueName: "RAMS Park, İstanbul"))
        XCTAssertEqual(other?.name, "Papara Park")
        XCTAssertEqual(other?.approximate, true)
        XCTAssertNil(resolve(T.fixture(home: "Real Madrid", venueName: ", Madrid")))
    }

    func testAHomeClubFoundByPrefixIsApproximate() {
        let venue = resolve(T.fixture(home: "Kasimp"))
        XCTAssertEqual(venue?.name, "Recep Tayyip Erdoğan Stadyumu")
        XCTAssertEqual(venue?.approximate, true)
        XCTAssertEqual(resolve(T.fixture(home: "KASIMPAŞA SK"))?.approximate, false)
    }

    func testNothingIsKnownGivesNil() {
        XCTAssertNil(resolve(T.fixture(home: "Real Madrid", away: "Fenerbahçe")))
        XCTAssertNil(resolve(T.fixture(home: "Real Madrid", venueName: "Santiago Bernabéu")))
        XCTAssertNil(VenueResolver.resolve(T.fixture(home: "Fenerbahçe"), catalog: ClubCatalog(clubs: [])))
    }

    func testIncompleteOrImpossibleCoordinatesAreIgnored() {
        XCTAssertEqual(resolve(T.fixture(home: "Galatasaray", lat: 41.0, lon: nil))?.source, .homeClubStadium)
        XCTAssertEqual(resolve(T.fixture(home: "Galatasaray", lat: nil, lon: 29.0))?.source, .homeClubStadium)
        XCTAssertEqual(resolve(T.fixture(home: "Galatasaray", lat: 95, lon: 29.0))?.source, .homeClubStadium)
        XCTAssertEqual(resolve(T.fixture(home: "Galatasaray", lat: 41, lon: 200))?.source, .homeClubStadium)
        XCTAssertEqual(resolve(T.fixture(home: "Galatasaray", venueName: "RAMS Park", lat: .nan, lon: 29))?.source, .catalogStadium)
    }

    func testABlankVenueNameIsNoVenueName() {
        XCTAssertEqual(resolve(T.fixture(home: "Besiktas", venueName: "  "))?.source, .homeClubStadium)
        XCTAssertEqual(resolve(T.fixture(home: "Besiktas", venueName: "FC"))?.source, .homeClubStadium)
    }

    func testADayOnlyFixtureResolvesLikeATimedOne() {
        let venue = resolve(T.fixture(home: "Trabzonspor", away: "Fenerbahçe", dateOnly: "2026-12-22"))
        XCTAssertEqual(venue?.name, "Papara Park")
        XCTAssertEqual(venue?.source, .homeClubStadium)
    }

    func testNoVenueWhenTheHomeClubIsAmbiguousOrOnlyALegalWord() {
        func club(_ id: String, _ name: String) -> Club {
            Club(id: id, name: name, stadium: Stadium(name: "Saha \(id)", lat: 40, lon: 30, timezone: T.istanbul))
        }
        let catalog = ClubCatalog(clubs: [club("a", "Ankaragücü"), club("b", "Ankara Keçiörengücü")])
        XCTAssertNil(VenueResolver.resolve(T.fixture(home: "Ankara", away: "Fenerbahçe"), catalog: catalog))
        XCTAssertNotNil(VenueResolver.resolve(T.fixture(home: "Ankaragücü", away: "Fenerbahçe"), catalog: catalog))
        XCTAssertNil(resolve(T.fixture(home: "FK", away: "Fenerbahçe")))
        XCTAssertNil(resolve(T.fixture(home: "A.Ş.", away: "Fenerbahçe")))
    }
}
