import Foundation

/// A place the user chose to drive to on the traffic screen: a district, or a province's centre.
public struct TripDestination: Codable, Equatable, Sendable {
    public let province: String
    public let district: String?
    public let coordinate: Coordinate

    public init(province: String, district: String?, coordinate: Coordinate) {
        self.province = province
        self.district = district
        self.coordinate = coordinate
    }

    /// The province's centre.
    public init(province: TurkishProvinces.Province) {
        self.init(province: province.name, district: nil, coordinate: province.coordinate)
    }

    /// "Kadıköy, İstanbul"; the province alone when no district was chosen. Also tells two districts of the same
    /// name apart (Yenişehir in Mersin and in Bursa).
    public var title: String {
        district.map { "\($0), \(province)" } ?? province
    }

    /// As a drive of the traffic screen, asked like a far one (with and without toll roads).
    public func destination(from origin: Coordinate) -> NearbyDestination {
        NearbyDestination(name: title, coordinate: coordinate,
                          straightLineKm: NearbyDestinations.distanceKm(origin, coordinate), isFar: true)
    }

    /// Districts offered without a search: only İstanbul has a built-in list (those a car can reach), in
    /// alphabetical order. Elsewhere the district is searched for.
    public static func builtInDistricts(of province: TurkishProvinces.Province) -> [TripDestination] {
        guard province.plate == 34 else { return [] }
        return IstanbulDistricts.all.filter(\.isReachableByRoad).map {
            TripDestination(province: province.name, district: $0.name, coordinate: $0.coordinate)
        }
    }

    /// The search results that are districts of `province`, one per district, in the search's order. A result
    /// for the province itself is left out (it is offered as "İl merkezi").
    public static func districts(from places: [Place], in province: TurkishProvinces.Province) -> [TripDestination] {
        let wanted = TurkishProvinces.normalize(province.name)
        var seen: Set<String> = [wanted]
        return places.compactMap { place in
            guard TurkishProvinces.normalize(place.province ?? "") == wanted, let district = place.district,
                  seen.insert(TurkishProvinces.normalize(district)).inserted else { return nil }
            return TripDestination(province: province.name, district: district, coordinate: place.coordinate)
        }
    }
}
