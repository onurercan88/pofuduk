import CoreLocation
import MapKit
import PofudukCore

/// Drive-time estimates from Apple Maps (`MKDirections.calculateETA`). Prototype: no key, no server of ours;
/// the start and destination coordinates go to Apple Maps.
struct TrafficETAService {
    struct Estimate: Equatable {
        var seconds: TimeInterval
        var distanceMeters: CLLocationDistance
    }

    /// `departure == nil` asks without a departure date (Apple's own default).
    func estimate(from origin: Coordinate, to destination: Coordinate, departure: Date?) async throws -> Estimate {
        let request = MKDirections.Request()
        request.source = Self.mapItem(origin)
        request.destination = Self.mapItem(destination)
        request.transportType = .automobile
        request.departureDate = departure
        let response = try await MKDirections(request: request).calculateETA()
        return Estimate(seconds: response.expectedTravelTime, distanceMeters: response.distance)
    }

    private static func mapItem(_ coordinate: Coordinate) -> MKMapItem {
        MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude,
                                                                             longitude: coordinate.longitude)))
    }
}

extension Optional where Wrapped == TrafficETAService.Estimate {
    /// "55 dk", or a dash when there is no estimate.
    var durationText: String {
        map { TrafficDurationFormatter.format(seconds: $0.seconds) } ?? "—"
    }
}
