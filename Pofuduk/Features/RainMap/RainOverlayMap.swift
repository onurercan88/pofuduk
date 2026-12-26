import SwiftUI
import MapKit
import PofudukCore

/// Apple's map with the rain on it, printed-map style: opaque colours with thin outlines, the relief shaded over them,
/// the shore, and a dashed circle around the place. All of it are overlays of the map itself, so place names and Apple's
/// mark and legal link stay on top. Always the light map: the colours are made for it (the Android map is the same).
struct RainOverlayMap: UIViewRepresentable {
    let shown: RainMapFrame?
    let place: Place?

    func makeCoordinator() -> Coordinator { Coordinator(place: place) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.overrideUserInterfaceStyle = .light
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        // No closer than a city: the forecast has no street detail.
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 80_000,
                                                        maxCenterCoordinateDistance: 6_000_000)
        map.delegate = context.coordinator
        map.addOverlays(context.coordinator.overlays, level: .aboveRoads)
        if let place {
            let center = place.coordinate.mapKit
            map.addAnnotations([PlaceMark(center, title: place.name),
                                RadiusMark(context.coordinator.circleTop ?? center, title: "\(RainMapSurroundings.radiusKm) km")])
            // The whole circle, with a little around it.
            let across = Double(RainMapSurroundings.radiusKm) * 2 * 1000 * 1.08
            map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: across, longitudinalMeters: across), animated: false)
        } else {
            map.setVisibleMapRect(MKMapRect(RainMap.coverage), animated: false)
        }
        addScale(to: map)
        return map
    }

    private func addScale(to map: MKMapView) {
        let scale = MKScaleView(mapView: map)
        scale.scaleVisibility = .visible
        scale.legendAlignment = .leading
        scale.translatesAutoresizingMaskIntoConstraints = false
        map.addSubview(scale)
        NSLayoutConstraint.activate([scale.topAnchor.constraint(equalTo: map.topAnchor, constant: 10),
                                     scale.leadingAnchor.constraint(equalTo: map.leadingAnchor, constant: 12)])
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.show(shown)
    }

    /// Two copies of the rain: the next frame is drawn on the hidden one, then they swap, so playing doesn't flicker.
    final class Coordinator: NSObject, MKMapViewDelegate {
        /// From the lowest to the highest.
        let overlays: [MKOverlay]
        let circleTop: CLLocationCoordinate2D?
        private let rain = [MapLayer(), MapLayer()]
        private let relief = MapLayer()
        private let shoreHalo = MKMultiPolyline(MapLayer.shore)
        private let shore = MKMultiPolyline(MapLayer.shore)
        private let circle: MKPolyline?
        private var renderers: [RainRenderer] = []
        private var front = 0
        private var shown: RainMapFrame?
        private var swap: Task<Void, Never>?

        private static let rainAlpha: CGFloat = 0.92  // the borders under the rain stay visible
        private static let hidden: CGFloat = 0.01  // still drawn, so that it is ready

        init(place: Place?) {
            let points = place.map { RainMapSurroundings.circle(around: $0.coordinate).map(\.mapKit) } ?? []
            circle = points.isEmpty ? nil : MKPolyline(coordinates: points, count: points.count)
            circleTop = points.first
            overlays = rain + [relief, shoreHalo, shore] + (circle.map { [$0] } ?? [])
            super.init()
            renderers = rain.map { RainRenderer(overlay: $0) }
            renderers[0].alpha = Self.rainAlpha
            renderers[1].alpha = Self.hidden
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let object = overlay as AnyObject
            if let index = rain.firstIndex(where: { $0 === object }) { return renderers[index] }
            if object === relief {
                let renderer = ReliefRenderer(overlay: overlay)
                renderer.alpha = 0.6
                return renderer
            }
            if let lines = overlay as? MKMultiPolyline {
                let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
                renderer.strokeColor = object === shore ? UIColor(red: 0.20, green: 0.24, blue: 0.30, alpha: 1) : .white
                renderer.lineWidth = object === shore ? 1 : 3
                renderer.lineJoin = .round
                return renderer
            }
            if let line = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = UIColor(red: 0.17, green: 0.19, blue: 0.33, alpha: 0.85)
                renderer.lineWidth = 1.5
                renderer.lineDashPattern = [6, 5]
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let mark = annotation as? MapMark else { return nil }
            let view = MKAnnotationView(annotation: mark, reuseIdentifier: nil)
            let picture = mark.picture()
            view.image = picture.image
            view.centerOffset = picture.offset
            view.displayPriority = .required
            view.collisionMode = .rectangle
            view.isEnabled = false
            view.isAccessibilityElement = mark is PlaceMark
            view.accessibilityLabel = mark.title
            return view
        }

        @MainActor
        func show(_ frame: RainMapFrame?) {
            guard frame != shown else { return }
            shown = frame
            swap?.cancel()
            let back = 1 - front
            renderers[back].areas = frame?.areas ?? []
            swap = Task { @MainActor [weak self] in
                // Time for the map to draw the hidden layer.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self else { return }
                self.renderers[back].alpha = Self.rainAlpha
                self.renderers[self.front].alpha = Self.hidden
                self.front = back
            }
        }
    }
}

private extension Coordinate {
    var mapKit: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

private extension MKMapRect {
    init(_ bounds: RainMapBounds) {
        let topLeft = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.north, longitude: bounds.west))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.south, longitude: bounds.east))
        self.init(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }
}

/// The area the rain and the relief are drawn in, and the files that come with the app (tools/rain-map/build_base.py).
final class MapLayer: NSObject, MKOverlay {
    private static let area = RainMapBounds(west: 21, south: 32, east: 50, north: 46)
    static let folder = Bundle.main.url(forResource: "Map", withExtension: nil)
    static let shore: [MKPolyline] = {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("coast.json")) else { return [] }
        return RainMapLines.coast(from: data).map { line in
            MKPolyline(coordinates: line.map(\.mapKit), count: line.count)
        }
    }()

    let coordinate = CLLocationCoordinate2D(latitude: (area.north + area.south) / 2, longitude: (area.west + area.east) / 2)
    let boundingMapRect = MKMapRect(area)
}

/// The areas of one frame, each painted over the lighter one of its kind, with a thin line around it.
final class RainRenderer: MKOverlayRenderer {
    private struct Painted {
        let path: CGPath
        let fill: CGColor
        let line: CGColor
    }

    // MapKit draws on its own threads.
    private let lock = NSLock()
    private var painted: [Painted] = []

    var areas: [RainMapArea] = [] {
        didSet {
            let next = areas.map { area in
                let color = RainMapPalette.color(area.kind, level: area.level)
                return Painted(path: path(area), fill: Self.cgColor(color), line: Self.cgColor(RainMapPalette.outline(color)))
            }
            lock.withLock { painted = next }
            setNeedsDisplay()
        }
    }

    private func path(_ area: RainMapArea) -> CGPath {
        let path = CGMutablePath()
        for ring in area.shapes.joined() {
            path.addLines(between: ring.map { point(for: MKMapPoint($0.mapKit)) })
            path.closeSubpath()
        }
        return path
    }

    private static func cgColor(_ rgb: UInt32) -> CGColor {
        // sRGB, as in the legend: without the label the numbers mean another colour space, with lighter shades.
        CGColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let visible = rect(for: mapRect)
        context.setLineWidth(0.7 / zoomScale)
        context.setLineJoin(.round)
        for area in lock.withLock({ painted }) where area.path.boundingBoxOfPath.intersects(visible) {
            context.addPath(area.path)
            context.setFillColor(area.fill)
            context.fillPath(using: .evenOdd)
            context.addPath(area.path)
            context.setStrokeColor(area.line)
            context.strokePath()
        }
    }
}

/// The shade of the mountains, from the pictures that come with the app.
final class ReliefRenderer: MKOverlayRenderer {
    private static let pictures = NSCache<NSString, UIImage>()
    private static let zooms = 5...7
    private static let pixels = 512.0

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let folder = MapLayer.folder else { return }
        let world = MKMapSize.world.width
        // The pictures whose pixels are about as fine as the screen's.
        let wanted = log2(Double(zoomScale) * Double(contentScaleFactor) * world / Self.pixels)
        let zoom = min(max(Int(wanted.rounded()), Self.zooms.lowerBound), Self.zooms.upperBound)
        let size = world / Double(1 << zoom)
        context.interpolationQuality = .high
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        for column in Int(mapRect.minX / size)...Int(mapRect.maxX / size) {
            for row in Int(mapRect.minY / size)...Int(mapRect.maxY / size) {
                guard let picture = Self.picture("relief/\(zoom)/\(column)/\(row).webp", in: folder) else { continue }
                picture.draw(in: rect(for: MKMapRect(x: Double(column) * size, y: Double(row) * size, width: size, height: size)))
            }
        }
    }

    /// Tiles with nothing on them (the sea) have no file.
    private static func picture(_ name: String, in folder: URL) -> UIImage? {
        if let known = pictures.object(forKey: name as NSString) { return known }
        guard let picture = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        pictures.setObject(picture, forKey: name as NSString)
        return picture
    }
}

/// Something written on the map: a white chip, above its point or on it.
class MapMark: MKPointAnnotation {
    convenience init(_ coordinate: CLLocationCoordinate2D, title: String) {
        self.init()
        self.coordinate = coordinate
        self.title = title
    }

    fileprivate static let ink = UIColor(red: 0.17, green: 0.19, blue: 0.33, alpha: 1)
    fileprivate var font: UIFont { .systemFont(ofSize: 11, weight: .semibold) }
    /// The diameter of the ring under the chip; 0 without one.
    fileprivate var ring: CGFloat { 0 }

    /// The picture, and how far its middle lies from the point.
    fileprivate func picture() -> (image: UIImage, offset: CGPoint) {
        let text = NSAttributedString(string: title ?? "", attributes: [.font: font, .foregroundColor: Self.ink])
        let words = text.size()
        let chip = CGSize(width: ceil(words.width) + 12, height: ceil(words.height) + 4)
        let gap: CGFloat = ring > 0 ? 3 : 0
        let size = CGSize(width: max(chip.width, ring) + 4, height: chip.height + gap + ring + 4)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let box = CGRect(x: (size.width - chip.width) / 2, y: 2, width: chip.width, height: chip.height)
            let shape = UIBezierPath(roundedRect: box, cornerRadius: 5)
            UIColor.white.withAlphaComponent(0.94).setFill()
            shape.fill()
            Self.ink.withAlphaComponent(0.25).setStroke()
            shape.lineWidth = 0.5
            shape.stroke()
            text.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 2))
            if ring > 0 {
                let circle = CGRect(x: (size.width - ring) / 2, y: box.maxY + gap, width: ring, height: ring)
                let outer = UIBezierPath(ovalIn: circle.insetBy(dx: 3, dy: 3))
                for (color, width) in [(UIColor.white, CGFloat(6)), (Self.ink, 3)] {
                    color.setStroke()
                    outer.lineWidth = width
                    outer.stroke()
                }
            }
        }
        return (image, CGPoint(x: 0, y: ring > 0 ? -(size.height / 2 - 2 - ring / 2) : 0))
    }
}

/// The place on the home screen: a ring and its name.
final class PlaceMark: MapMark {
    fileprivate override var font: UIFont { .systemFont(ofSize: 14, weight: .bold) }
    fileprivate override var ring: CGFloat { 18 }
}

/// How far the dashed circle is, written on it.
final class RadiusMark: MapMark {}
