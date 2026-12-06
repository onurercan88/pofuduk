import Foundation

/// A named point a drive time can be asked for (a district or a province centre).
public struct DestinationPoint: Equatable, Sendable {
    public let name: String
    public let coordinate: Coordinate

    public init(name: String, coordinate: Coordinate) {
        self.name = name
        self.coordinate = coordinate
    }
}

public struct NearbyDestination: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let coordinate: Coordinate
    /// Great-circle distance from the start, not the road distance.
    public let straightLineKm: Double
    /// `false` for the nearby ring, `true` for the farther ring.
    public let isFar: Bool
}

/// Chooses which places a drive time is shown for: the nearest few, then a few farther ones that lie in
/// different directions (so "Silivri" and "Tuzla" come before a second place next to Silivri).
public enum NearbyDestinations {
    /// A candidate closer than this is taken as the place the user is in and is left out.
    public static let sameAreaKm = 3.0

    /// İstanbul's districts plus the provinces' centres (İstanbul itself left out, its districts are listed).
    public static let defaultCandidates: [DestinationPoint] = IstanbulDistricts.all
        + TurkishProvinces.all.filter { $0.plate != 34 }.map { DestinationPoint(name: $0.name, coordinate: $0.coordinate) }

    public static func pick(from origin: Coordinate,
                            candidates: [DestinationPoint] = defaultCandidates,
                            nearCount: Int = 3, farCount: Int = 3,
                            farMinimumKm: Double = 25, farMaximumKm: Double = 110) -> [NearbyDestination] {
        let ranked = candidates
            .map { Ranked(point: $0, km: distanceKm(origin, $0.coordinate), bearing: bearingDegrees(from: origin, to: $0.coordinate)) }
            .filter { $0.km > sameAreaKm }
            .sorted { $0.km < $1.km }

        let near = Array(ranked.prefix(max(0, nearCount)))
        // The far ring starts well beyond the nearby one, so the two rings do not run into each other.
        let lowerBound = max(farMinimumKm, (near.last?.km ?? 0) * 1.5)
        var pool = Array(ranked.dropFirst(near.count)).filter { $0.km >= lowerBound && $0.km <= farMaximumKm }

        var far: [Ranked] = []
        while far.count < max(0, farCount), !pool.isEmpty {
            var bestIndex = 0
            var bestGap = -1.0
            for (index, entry) in pool.enumerated() {
                // The pool is sorted by distance, so on a tie the nearer place stays.
                let gap = far.map { angularGap(entry.bearing, $0.bearing) }.min() ?? 0
                if gap > bestGap + 1e-9 {
                    bestGap = gap
                    bestIndex = index
                }
            }
            far.append(pool.remove(at: bestIndex))
        }

        return near.map { $0.destination(isFar: false) } + far.map { $0.destination(isFar: true) }
    }

    /// Great-circle distance in kilometres (haversine).
    public static func distanceKm(_ a: Coordinate, _ b: Coordinate) -> Double {
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = pow(sin(dLat / 2), 2)
            + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(min(1, h.squareRoot()))
    }

    /// Initial compass bearing from `a` to `b`, 0 = north, clockwise, in [0, 360).
    public static func bearingDegrees(from a: Coordinate, to b: Coordinate) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    private static func angularGap(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    private struct Ranked {
        let point: DestinationPoint
        let km: Double
        let bearing: Double

        func destination(isFar: Bool) -> NearbyDestination {
            NearbyDestination(name: point.name, coordinate: point.coordinate, straightLineKm: km, isFar: isFar)
        }
    }
}
