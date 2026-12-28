import Foundation

/// How the user wants their location determined. IP is only ever used when explicitly chosen.
public enum LocationMode: String, Codable, Sendable, CaseIterable {
    /// Device location (When In Use permission only).
    case automatic
    /// Approximate, IP-based. User opt-in; always labelled approximate.
    case ipApproximate
    /// A city/district the user picked.
    case manual
}

public enum LocationPermission: Equatable, Sendable {
    case notDetermined, authorized, denied, restricted, servicesDisabled
}

/// Why a location could not be resolved automatically; the UI offers alternatives.
public enum LocationIssue: Equatable, Sendable {
    case permissionDenied
    case servicesDisabled
    case gpsUnavailable
    case ipUnavailable
    case noManualPlace

    /// - Parameter offersApproximate: the screen has a button for the place found by the internet address. Only
    ///   developer builds have the key for that lookup, so the public app must not promise it.
    public func turkishExplanation(offersApproximate: Bool) -> String {
        switch self {
        case .permissionDenied:
            return offersApproximate
                ? "Konum izni verilmedi. Sorun değil! İstersen bir şehir seçebilir ya da yaklaşık konumunu kullanabilirsin."
                : "Konum izni verilmedi. Sorun değil! İstersen bir şehir ya da ilçe seçebilirsin."
        case .servicesDisabled:
            return "Cihazında konum servisleri kapalı. Bir şehir seçerek devam edebilirsin."
        case .gpsUnavailable:
            return "Şu an konumunu belirleyemedim. Tekrar deneyebilir ya da bir şehir seçebilirsin."
        case .ipUnavailable:
            return "Yaklaşık konumunu bulamadım. Bir şehir seçerek devam edebilirsin."
        case .noManualPlace:
            return "Havayı anlatabilmem için bir şehir seçmen yeterli."
        }
    }
}

public enum LocationResolution: Equatable, Sendable {
    case resolved(Place)
    /// Show Pofuduk's explanation *before* the system permission prompt.
    case needsPermissionExplanation
    case needsUserChoice(LocationIssue)
}

public enum LocationError: Error, Equatable, Sendable {
    case permissionDenied, unavailable, notFound
}

/// Persisted user choice. Contains only what the user selected; GPS fixes are not stored.
public struct LocationPreference: Codable, Equatable, Sendable {
    public var mode: LocationMode
    public var manualPlace: Place?
    /// Last place used for a forecast, coarsened to ~1 km (2 decimals). Used only for background
    /// notification refresh, which cannot ask for location.
    public var lastPlace: Place?
    /// When `lastPlace` was last confirmed by a real fix (nil in data saved by older versions).
    public var lastPlaceAt: Date?

    public init(mode: LocationMode = .automatic, manualPlace: Place? = nil, lastPlace: Place? = nil,
                lastPlaceAt: Date? = nil) {
        self.mode = mode
        self.manualPlace = manualPlace
        self.lastPlace = lastPlace
        self.lastPlaceAt = lastPlaceAt
    }

    /// Place for background work: the user's manual choice, else the last (coarsened) place.
    public var backgroundPlace: Place? { mode == .manual ? manualPlace : lastPlace }

    public static func coarsened(_ place: Place) -> Place {
        var p = place
        p.coordinate = coarsened(place.coordinate)
        return p
    }

    public static func coarsened(_ coordinate: Coordinate) -> Coordinate {
        Coordinate(latitude: (coordinate.latitude * 100).rounded() / 100, longitude: (coordinate.longitude * 100).rounded() / 100)
    }

    /// Just as coarse, on the other side of `coordinate`: the opposite corner of the same ~1 km square.
    public static func coarsenedAcross(_ coordinate: Coordinate) -> Coordinate {
        func across(_ value: Double) -> Double {
            let hundredths = value * 100
            return (hundredths.rounded() <= hundredths ? hundredths.rounded() + 1 : hundredths.rounded() - 1) / 100
        }
        return Coordinate(latitude: across(coordinate.latitude), longitude: across(coordinate.longitude))
    }
}
