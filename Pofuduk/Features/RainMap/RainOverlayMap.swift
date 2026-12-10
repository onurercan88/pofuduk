import SwiftUI
import MapKit
import PofudukCore

/// Apple's map with a rain image over it. The image is an overlay of the map itself, so place names and Apple's
/// mark and legal link stay on top of it.
struct RainOverlayMap: UIViewRepresentable {
    let bounds: RainMapBounds
    let image: UIImage?
    let place: Coordinate?
    let placeName: String

    func makeCoordinator() -> Coordinator { Coordinator(bounds: bounds) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        // No closer than a city: the forecast has no street detail.
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 80_000,
                                                        maxCenterCoordinateDistance: 6_000_000)
        map.delegate = context.coordinator
        map.addOverlays(context.coordinator.layers, level: .aboveRoads)
        if let place {
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            let pin = MKPointAnnotation()
            pin.coordinate = center
            pin.title = placeName
            map.addAnnotation(pin)
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 500_000, longitudinalMeters: 500_000),
                          animated: false)
        } else {
            map.setVisibleMapRect(context.coordinator.layers[0].boundingMapRect, animated: false)
        }
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.use(bounds, on: map)
        context.coordinator.show(image)
    }

    /// Two copies of the layer: the next hour is drawn on the hidden one, then they swap, so playing doesn't flicker.
    final class Coordinator: NSObject, MKMapViewDelegate {
        private(set) var layers: [RainOverlay]
        private var bounds: RainMapBounds
        private var renderers: [ObjectIdentifier: RainOverlayRenderer] = [:]
        private var front = 0
        private var shown: UIImage?
        private var swap: Task<Void, Never>?

        init(bounds: RainMapBounds) {
            self.bounds = bounds
            layers = [RainOverlay(bounds: bounds), RainOverlay(bounds: bounds)]
        }

        /// The published images say what they cover.
        @MainActor
        func use(_ newBounds: RainMapBounds, on map: MKMapView) {
            guard newBounds != bounds else { return }
            swap?.cancel()
            map.removeOverlays(layers)
            bounds = newBounds
            layers = [RainOverlay(bounds: newBounds), RainOverlay(bounds: newBounds)]
            renderers = [:]
            front = 0
            shown = nil
            map.addOverlays(layers, level: .aboveRoads)
        }

        private func renderer(_ index: Int) -> RainOverlayRenderer {
            let key = ObjectIdentifier(layers[index])
            if let existing = renderers[key] { return existing }
            let renderer = RainOverlayRenderer(overlay: layers[index])
            renderer.alpha = index == front ? 1 : 0.01
            renderers[key] = renderer
            return renderer
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let index = layers.firstIndex(where: { $0 === overlay as AnyObject }) else {
                return MKOverlayRenderer(overlay: overlay)
            }
            return renderer(index)
        }

        @MainActor
        func show(_ image: UIImage?) {
            guard image !== shown else { return }
            shown = image
            swap?.cancel()
            let back = 1 - front
            renderer(back).image = image
            renderer(back).setNeedsDisplay()
            swap = Task { @MainActor [weak self] in
                // Time for the map to draw the hidden layer.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self else { return }
                self.renderer(back).alpha = 1
                self.renderer(self.front).alpha = 0.01
                self.front = back
            }
        }
    }
}

final class RainOverlay: NSObject, MKOverlay {
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect

    init(bounds: RainMapBounds) {
        // The images are Web Mercator, like the map: the corners are enough.
        let topLeft = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.north, longitude: bounds.west))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.south, longitude: bounds.east))
        boundingMapRect = MKMapRect(x: topLeft.x, y: topLeft.y,
                                    width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
        coordinate = CLLocationCoordinate2D(latitude: (bounds.north + bounds.south) / 2,
                                            longitude: (bounds.west + bounds.east) / 2)
    }
}

final class RainOverlayRenderer: MKOverlayRenderer {
    // MapKit draws on its own threads.
    private let lock = NSLock()
    private var stored: UIImage?

    var image: UIImage? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let image else { return }
        UIGraphicsPushContext(context)
        image.draw(in: rect(for: overlay.boundingMapRect))
        UIGraphicsPopContext()
    }
}
