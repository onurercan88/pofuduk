import CoreLocation
import MapKit
import PofudukCore

/// Drive-time estimates from Apple Maps (`MKDirections.calculateETA`): no key, no server of ours; the start
/// and destination coordinates go to Apple Maps.
struct TrafficETAService {
    struct Estimate: Equatable {
        var seconds: TimeInterval
        var distanceMeters: CLLocationDistance
    }

    /// `departure == nil` asks without a departure date (Apple's own default, the same as "now"). `avoidingTolls`
    /// asks Apple Maps to keep off toll roads (`tollPreference`, iOS 16+); a phone test showed it changes the
    /// route only where the fastest one uses a toll road. The docs do not say what comes back when no toll-free
    /// route exists.
    func estimate(from origin: Coordinate, to destination: Coordinate, departure: Date?,
                  avoidingTolls: Bool = false) async throws -> Estimate {
        let request = MKDirections.Request()
        request.source = Self.mapItem(origin)
        request.destination = Self.mapItem(destination)
        request.transportType = .automobile
        request.departureDate = departure
        request.tollPreference = avoidingTolls ? .avoid : .any
        let response = try await MKDirections(request: request).calculateETA()
        return Estimate(seconds: response.expectedTravelTime, distanceMeters: response.distance)
    }

    private static func mapItem(_ coordinate: Coordinate) -> MKMapItem {
        MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude,
                                                                             longitude: coordinate.longitude)))
    }
}
