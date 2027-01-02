import Foundation
import MapKit
import PofudukCore

/// App-facing location API. Policy lives in `LocationResolver` (PofudukCore).
@MainActor
protocol LocationServicing: AnyObject {
    var preference: LocationPreference { get }
    var isIPAvailable: Bool { get }
    /// Place usable without asking for location (background refresh).
    var backgroundPlace: Place? { get }
    func resolve() async -> LocationResolution
    func requestPermission() async
    func setMode(_ mode: LocationMode)
    func selectManual(_ place: Place)
    /// Forget the saved location choice and last place.
    func reset()
}

@MainActor
final class LocationService: LocationServicing {
    private let device: CoreLocationProvider
    private let ipProvider: LocationProvider?
    private let store: LocationPreferenceStore
    private let resolver = LocationResolver()
    private(set) var preference: LocationPreference

    init(device: CoreLocationProvider? = nil, ipProvider: LocationProvider?,
         store: LocationPreferenceStore = UserDefaultsLocationPreferenceStore()) {
        self.device = device ?? CoreLocationProvider()
        self.ipProvider = ipProvider
        self.store = store
        self.preference = store.load()
    }

    var isIPAvailable: Bool { ipProvider != nil }

    func resolve() async -> LocationResolution {
        let device = self.device
        var ip: (() async throws -> Place)?
        if let provider = ipProvider {
            ip = { try await provider.currentPlace() }
        }
        // Only the device mode depends on the permission; the others must not wait for it.
        let permission: LocationPermission
        if preference.mode == .automatic {
            permission = await device.settledPermission()
        } else {
            permission = device.permission
        }
        let result = await resolver.resolve(
            preference: preference,
            permission: permission,
            gps: { try await device.currentPlace() },
            ip: ip)
        // A last-known fallback must not refresh its own timestamp (it would never expire).
        if case .resolved(let place) = result, place.source != .lastKnown {
            preference.lastPlace = LocationPreference.coarsened(place)
            preference.lastPlaceAt = Date()
            store.save(preference)
        }
        return result
    }

    var backgroundPlace: Place? { preference.backgroundPlace }

    func requestPermission() async {
        setMode(.automatic)
        _ = await device.requestWhenInUse()
    }

    func setMode(_ mode: LocationMode) {
        preference.mode = mode
        store.save(preference)
    }

    func reset() {
        store.clear()
        preference = LocationPreference()
    }

    func selectManual(_ place: Place) {
        var p = place
        p.source = .manual
        preference = LocationPreference(mode: .manual, manualPlace: p)
        store.save(preference)
    }
}

/// District/city search via Apple's geocoding (no API key), limited to Turkey unless asked otherwise.
enum PlaceSearch {
    /// `turkeyOnly: false`: the whole world, for travel destinations and for "Konum seç" abroad.
    static func search(_ text: String, turkeyOnly: Bool = true) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = .address
        if turkeyOnly {
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.0, longitude: 35.2),
                                                span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 20))
        }
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.compactMap { item in
            let pm = item.placemark
            let isInTurkey = pm.isoCountryCode == "TR"
            guard !turkeyOnly || isInTurkey else { return nil }
            // With a wrong time zone the hours and days of the forecast are wrong: abroad a place without one is left out.
            let fallbackZone = isInTurkey ? "Europe/Istanbul" : pm.timeZone?.identifier
            guard let timeZone = item.timeZone?.identifier ?? fallbackZone else { return nil }
            let province = pm.administrativeArea
            let district = pm.subAdministrativeArea ?? pm.locality ?? item.name
            // Abroad, the city (locality) is the natural name; in Turkey the province.
            let name = isInTurkey ? (province ?? district) : (pm.locality ?? province)
            return Place(name: name ?? "Seçilen konum", district: district, province: province,
                         coordinate: Coordinate(latitude: pm.coordinate.latitude, longitude: pm.coordinate.longitude),
                         timeZoneIdentifier: timeZone, source: .manual)
        }
    }
}
