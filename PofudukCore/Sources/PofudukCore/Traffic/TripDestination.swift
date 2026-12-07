import Foundation

/// A place the user chose to drive to on the traffic screen: a district, or a province's centre.
public struct TripDestination: Equatable, Sendable {
    /// What is kept on the device: the names only. A coordinate found by an Apple Maps search is Apple's map data,
    /// which Apple's terms allow to be kept only for a while, so it is asked for again.
    public struct Saved: Codable, Equatable, Sendable {
        public let province: String
        public let district: String?

        public init(province: String, district: String?) {
            self.province = province
            self.district = district
        }

        /// "Kadıköy, İstanbul"; the province alone when no district was chosen. Also tells two districts of the
        /// same name apart (Yenişehir in Mersin and in Bursa).
        public var title: String {
            district.map { "\($0), \(province)" } ?? province
        }
    }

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

    public var saved: Saved { Saved(province: province, district: district) }

    public var title: String { saved.title }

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

    /// The saved place from the app's own coordinates (a province's centre, a district of İstanbul). Nil for any
    /// other district, which is searched for again.
    public static func restore(_ saved: Saved) -> TripDestination? {
        guard let province = province(named: saved.province) else { return nil }
        guard let district = saved.district else { return TripDestination(province: province) }
        return builtInDistricts(of: province).first { same($0.district, district) }
    }

    /// The saved district among the results of a search for it.
    public static func restore(_ saved: Saved, from places: [Place]) -> TripDestination? {
        guard let province = province(named: saved.province), let district = saved.district else { return nil }
        return districts(from: places, in: province).first { same($0.district, district) }
    }

    private static func province(named name: String) -> TurkishProvinces.Province? {
        TurkishProvinces.all.first { same($0.name, name) }
    }

    private static func same(_ name: String?, _ other: String) -> Bool {
        TurkishProvinces.normalize(name ?? "") == TurkishProvinces.normalize(other)
    }
}
