import XCTest
@testable import PofudukCore

final class LocationResolverTests: XCTestCase {
    let resolver = LocationResolver()
    let gpsPlace = Place(name: "Kadıköy", coordinate: Coordinate(latitude: 40.99, longitude: 29.03),
                         timeZoneIdentifier: "Europe/Istanbul", source: .manual)
    let ipPlace = Place(name: "Ankara", coordinate: Coordinate(latitude: 39.93, longitude: 32.86),
                        timeZoneIdentifier: "Europe/Istanbul", source: .manual)

    final class Counter: @unchecked Sendable { var gps = 0, ip = 0 }

    private func resolve(_ mode: LocationMode, _ permission: LocationPermission, manual: Place? = nil,
                         gpsFails: Error? = nil, ipFails: Bool = false, ipAvailable: Bool = true,
                         counter: Counter = Counter()) async -> LocationResolution {
        let gps = gpsPlace, ip = ipPlace
        return await resolver.resolve(
            preference: LocationPreference(mode: mode, manualPlace: manual),
            permission: permission,
            gps: { counter.gps += 1; if let gpsFails { throw gpsFails }; return gps },
            ip: ipAvailable ? { counter.ip += 1; if ipFails { throw LocationError.notFound }; return ip } : nil)
    }

    func testPermissionNotDeterminedAsksForExplanationFirst() async {
        let counter = Counter()
        let r = await resolve(.automatic, .notDetermined, counter: counter)
        XCTAssertEqual(r, .needsPermissionExplanation)
        XCTAssertEqual(counter.gps, 0)
    }

    func testPermissionGrantedUsesGPS() async {
        guard case .resolved(let place) = await resolve(.automatic, .authorized) else { return XCTFail() }
        XCTAssertEqual(place.name, "Kadıköy")
        XCTAssertEqual(place.source, .gps)
    }

    func testPermissionDeniedNeverFallsBackToIPSilently() async {
        let counter = Counter()
        let r = await resolve(.automatic, .denied, counter: counter)
        XCTAssertEqual(r, .needsUserChoice(.permissionDenied))
        XCTAssertEqual(counter.ip, 0)
        XCTAssertEqual(counter.gps, 0)
    }

    func testRestrictedAndServicesDisabled() async {
        let restricted = await resolve(.automatic, .restricted)
        XCTAssertEqual(restricted, .needsUserChoice(.permissionDenied))
        let disabled = await resolve(.automatic, .servicesDisabled)
        XCTAssertEqual(disabled, .needsUserChoice(.servicesDisabled))
    }

    func testLocationServiceUnavailable() async {
        let r = await resolve(.automatic, .authorized, gpsFails: LocationError.unavailable)
        XCTAssertEqual(r, .needsUserChoice(.gpsUnavailable))
    }

    /// After a long idle the first fix often fails (cold start): one more attempt runs before "Konumunu bulamadım".
    func testFirstFixFailsSecondWorks() async {
        let counter = Counter()
        let place = gpsPlace
        let r = await resolver.resolve(
            preference: LocationPreference(mode: .automatic), permission: .authorized,
            gps: { counter.gps += 1; if counter.gps == 1 { throw LocationError.unavailable }; return place }, ip: nil)
        guard case .resolved(let resolved) = r else { return XCTFail("\(r)") }
        XCTAssertEqual(resolved.source, .gps)
        XCTAssertEqual(counter.gps, 2)
    }

    func testBothFixesFailGivesGpsUnavailableAfterTwoAttempts() async {
        let counter = Counter()
        let r = await resolve(.automatic, .authorized, gpsFails: LocationError.unavailable, counter: counter)
        XCTAssertEqual(r, .needsUserChoice(.gpsUnavailable))
        XCTAssertEqual(counter.gps, 2)
    }

    func testRecentLastKnownPlaceAndDeniedPermissionDoNotRetry() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var last = gpsPlace
        last.source = .gps
        let counter = Counter()
        let recent = await resolver.resolve(
            preference: LocationPreference(lastPlace: last, lastPlaceAt: now.addingTimeInterval(-3600)),
            permission: .authorized, gps: { counter.gps += 1; throw LocationError.unavailable }, ip: nil, now: now)
        guard case .resolved(let place) = recent else { return XCTFail("\(recent)") }
        XCTAssertEqual(place.source, .lastKnown)
        XCTAssertEqual(counter.gps, 1)

        counter.gps = 0
        let denied = await resolve(.automatic, .authorized, gpsFails: LocationError.permissionDenied, counter: counter)
        XCTAssertEqual(denied, .needsUserChoice(.permissionDenied))
        XCTAssertEqual(counter.gps, 1)
    }

    /// A failed fix falls back to the last GPS place if it is recent (labelled), never to an old or non-GPS one.
    func testFailedFixUsesRecentLastKnownPlace() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var last = gpsPlace
        last.source = .gps
        func run(_ preference: LocationPreference, error: Error = LocationError.unavailable) async -> LocationResolution {
            await resolver.resolve(preference: preference, permission: .authorized,
                                   gps: { throw error }, ip: nil, now: now)
        }
        let recent = await run(LocationPreference(lastPlace: last, lastPlaceAt: now.addingTimeInterval(-3 * 3600)))
        guard case .resolved(let place) = recent else { return XCTFail("\(recent)") }
        XCTAssertEqual(place.name, "Kadıköy")
        XCTAssertEqual(place.source, .lastKnown)

        let old = await run(LocationPreference(lastPlace: last, lastPlaceAt: now.addingTimeInterval(-13 * 3600)))
        XCTAssertEqual(old, .needsUserChoice(.gpsUnavailable))
        let undated = await run(LocationPreference(lastPlace: last))
        XCTAssertEqual(undated, .needsUserChoice(.gpsUnavailable))
        var manual = last
        manual.source = .manual
        let notGPS = await run(LocationPreference(lastPlace: manual, lastPlaceAt: now))
        XCTAssertEqual(notGPS, .needsUserChoice(.gpsUnavailable))
        let denied = await run(LocationPreference(lastPlace: last, lastPlaceAt: now), error: LocationError.permissionDenied)
        XCTAssertEqual(denied, .needsUserChoice(.permissionDenied))
    }

    func testIPSelectedIsMarkedApproximate() async {
        guard case .resolved(let place) = await resolve(.ipApproximate, .denied) else { return XCTFail() }
        XCTAssertEqual(place.source, .ipApproximate)
    }

    func testIPFailureOrUnavailable() async {
        let failed = await resolve(.ipApproximate, .denied, ipFails: true)
        XCTAssertEqual(failed, .needsUserChoice(.ipUnavailable))
        let unavailable = await resolve(.ipApproximate, .denied, ipAvailable: false)
        XCTAssertEqual(unavailable, .needsUserChoice(.ipUnavailable))
    }

    func testManualCitySelected() async {
        let bursa = TurkishProvinces.search("bursa")[0].place
        let counter = Counter()
        let r = await resolve(.manual, .denied, manual: bursa, counter: counter)
        XCTAssertEqual(r, .resolved(bursa))
        XCTAssertEqual(counter.gps + counter.ip, 0)
    }

    func testManualWithoutPlaceAsksUser() async {
        let r = await resolve(.manual, .authorized)
        XCTAssertEqual(r, .needsUserChoice(.noManualPlace))
    }

    func testPreferenceStoreRoundTrip() {
        let defaults = UserDefaults(suiteName: "LocationResolverTests")!
        defaults.removePersistentDomain(forName: "LocationResolverTests")
        let store = UserDefaultsLocationPreferenceStore(defaults: defaults)
        XCTAssertEqual(store.load(), LocationPreference())
        let pref = LocationPreference(mode: .manual, manualPlace: TurkishProvinces.all[33].place)
        store.save(pref)
        XCTAssertEqual(store.load(), pref)
        store.clear()
        XCTAssertEqual(store.load().mode, .automatic)
    }

    /// Only about 1 km is stored, and sent to find the name of the place.
    func testCoarsenedToTwoDecimals() {
        let exact = Coordinate(latitude: 40.98765, longitude: -29.03421)
        let coarse = LocationPreference.coarsened(exact)
        XCTAssertEqual(coarse.latitude, 40.99, accuracy: 1e-9)
        XCTAssertEqual(coarse.longitude, -29.03, accuracy: 1e-9)
        let across = LocationPreference.coarsenedAcross(exact)   // the fix lies between the two
        XCTAssertEqual(across.latitude, 40.98, accuracy: 1e-9)
        XCTAssertEqual(across.longitude, -29.04, accuracy: 1e-9)
        var place = gpsPlace
        place.coordinate = exact
        XCTAssertEqual(LocationPreference.coarsened(place).coordinate, coarse)
        XCTAssertEqual(LocationPreference.coarsened(place).name, place.name)
    }

    func testSearchRowNamesTheDistrictInTurkeyAndTheCityAbroad() {
        func row(_ name: String, _ district: String?, _ province: String?, _ zone: String = "Europe/Istanbul") -> [String?] {
            let row = Place(name: name, district: district, province: province, coordinate: gpsPlace.coordinate,
                            timeZoneIdentifier: zone, source: .manual).searchRow
            return [row.title, row.detail]
        }
        XCTAssertEqual(row("İstanbul", "Kadıköy", "İstanbul"), ["Kadıköy", "İstanbul"])
        XCTAssertEqual(row("Bursa", nil, "Bursa"), ["Bursa", nil])
        XCTAssertEqual(row("Los Angeles", "Los Angeles County", "CA", "America/Los_Angeles"), ["Los Angeles", "CA"])
        XCTAssertEqual(row("Paris", "Paris", "Île-de-France", "Europe/Paris"), ["Paris", "Île-de-France"])
        XCTAssertEqual(row("Berlin", "Berlin", "Berlin", "Europe/Berlin"), ["Berlin", nil])
        XCTAssertEqual(row("England", "Cornwall", "England", "Europe/London"), ["England", "Cornwall"], "no city: the county")
    }
}

final class TurkishProvincesTests: XCTestCase {
    func testAll81UniqueAndInsideTurkey() {
        XCTAssertEqual(TurkishProvinces.all.count, 81)
        XCTAssertEqual(Set(TurkishProvinces.all.map(\.plate)), Set(1...81))
        for p in TurkishProvinces.all {
            XCTAssertTrue((35.8...42.2).contains(p.coordinate.latitude), p.name)
            XCTAssertTrue((25.6...44.9).contains(p.coordinate.longitude), p.name)
        }
    }

    func testTurkishAwareSearch() {
        XCTAssertEqual(TurkishProvinces.search("istanbul").first?.name, "İstanbul")
        XCTAssertEqual(TurkishProvinces.search("sanliurfa").first?.name, "Şanlıurfa")
        XCTAssertEqual(TurkishProvinces.search("IĞDIR").first?.name, "Iğdır")
        XCTAssertEqual(TurkishProvinces.search("35").first?.name, "İzmir")
    }
}

final class LocationIssueTextTests: XCTestCase {
    private let all: [LocationIssue] = [.permissionDenied, .servicesDisabled, .gpsUnavailable, .ipUnavailable, .noManualPlace]

    /// The button for the approximate place exists only where there is a key for that lookup.
    func testTheApproximatePlaceIsOfferedOnlyWhereItsButtonIs() {
        XCTAssertEqual(LocationIssue.permissionDenied.turkishExplanation(offersApproximate: true),
                       "Konum izni verilmedi. Sorun değil! İstersen bir şehir seçebilir ya da yaklaşık konumunu kullanabilirsin.")
        XCTAssertEqual(LocationIssue.permissionDenied.turkishExplanation(offersApproximate: false),
                       "Konum izni verilmedi. Sorun değil! İstersen bir şehir ya da ilçe seçebilirsin.")
        for issue in all {
            XCTAssertFalse(issue.turkishExplanation(offersApproximate: false).contains("yaklaşık"), "\(issue)")
        }
    }

    func testEveryIssueHasItsOwnText() {
        for offers in [false, true] {
            XCTAssertEqual(Set(all.map { $0.turkishExplanation(offersApproximate: offers) }).count, all.count)
        }
    }
}

final class IPLocationProviderTests: XCTestCase {
    func testParsesApproximateCity() async throws {
        let http = StubHTTPClient(json: #"{"city":"Ankara","region":"Ankara","lat":39.93,"lon":32.86,"tz_id":"Europe/Istanbul"}"#)
        let place = try await WeatherAPIIPLocationProvider(http: http, apiKey: { "K" }).currentPlace()
        XCTAssertEqual(place.name, "Ankara")
        XCTAssertEqual(place.source, .ipApproximate)
        XCTAssertTrue(http.requestedURLs[0].absoluteString.contains("q=auto:ip"))
    }

    func testNoKeyMeansUnavailableWithoutRequest() async {
        let http = StubHTTPClient()
        do {
            _ = try await WeatherAPIIPLocationProvider(http: http, apiKey: { nil }).currentPlace()
            XCTFail()
        } catch {
            XCTAssertEqual(error as? LocationError, .unavailable)
            XCTAssertTrue(http.requestedURLs.isEmpty)
        }
    }
}
