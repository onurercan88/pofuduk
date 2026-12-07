import SwiftUI
import MapKit
import PofudukCore

/// Apple's map with the places a screen takes from Apple Maps (drive times, search results). Apple's terms allow
/// such data only beside its map (Developer Program License Agreement, attachment 6, 2.4), so the screens keep this
/// above their lists. Nothing may cover the Apple Maps mark and legal link at its bottom.
struct TrafficMap: View {
    struct Pin: Identifiable, Equatable {
        let id: String
        let name: String
        let coordinate: Coordinate
        var isChosen = false
    }

    var origin: Coordinate? = nil
    let pins: [Pin]
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera) {
            if let origin {
                Marker("Çıkış", systemImage: "location.fill", coordinate: Self.location(origin)).tint(.blue)
            }
            ForEach(pins) { pin in
                Marker(pin.name, coordinate: Self.location(pin.coordinate))
                    .tint(pin.isChosen ? Color.red : Color.orange)
            }
        }
        // Frame the new set of places, also after the user has moved the map.
        .onChange(of: pins) { camera = .automatic }
    }

    private static func location(_ coordinate: Coordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
