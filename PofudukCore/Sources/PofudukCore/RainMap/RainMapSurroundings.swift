import Foundation

/// What the map shows around the place, in words: the dashed circle and the sentences under the map.
/// Same rules and wording as the Android app (`RainMapSurroundings.kt`).
public enum RainMapSurroundings {
    /// The dashed circle around the place.
    public static let radiusKm = 150
    /// The area is read at points this far apart: a little more than the model's cells.
    static let stepKm = 10
    private static let kmPerDegree = 111.2

    /// The points of the circle, the first one repeated at the end.
    public static func circle(around place: Coordinate) -> [Coordinate] {
        (0...120).map { step in
            let angle = Double(step % 120) / 120 * 2 * .pi
            return point(from: place, east: Double(radiusKm) * sin(angle), north: Double(radiusKm) * cos(angle))
        }
    }

    /// Where the rain is widest and where it is heaviest inside the circle, over all the periods.
    public static func text(periods: [RainMapFrame], levels: [Double], bounds: RainMapBounds, place: Place,
                            now: Date, timeZone: TimeZone) -> String {
        guard let end = periods.last?.end else { return "" }
        let samples = self.samples(around: place.coordinate, inside: bounds)
        let count = samples.reduce(0) { $0 + $1.points.count }
        // Near the edge of the data (Lefkoşa, Nahçıvan) nothing is known about a part of the circle.
        let missing = Double(count) < Double(pointsInCircle) * 0.9 ? " Çemberin bir bölümü harita verisinin dışında kalıyor." : ""
        let found = periods.map { peak(in: $0, at: samples) }
        guard let widest = found.indices.max(by: { found[$0].wet < found[$1].wet || (found[$0].wet == found[$1].wet && $0 > $1) }),
              found[widest].wet > 0 else {
            let hours = max(1, Int((end.timeIntervalSince(now) / 3600).rounded()))
            return "Önümüzdeki \(hours) saatte çemberin içinde (\(radiusKm) km) yağış beklenmiyor." + missing
        }
        let heaviest = found.indices.filter { found[$0].level == found.map(\.level).max() }
            .min { found[$0].distanceKm < found[$1].distanceKm || (found[$0].distanceKm == found[$1].distanceKm && $0 < $1) } ?? widest
        let share = max(1, Int((Double(found[widest].wet) / Double(count) * 100).rounded()))
        func when(_ index: Int) -> String {
            let label = RainMap.spanLabel(periods[index], now: now, timeZone: timeZone)
            return label.replacingOccurrences(of: "Bugün", with: "bugün").replacingOccurrences(of: "Yarın", with: "yarın") + " arasında"
        }
        let top = found[heaviest]
        // "Bulunduğun konum" is no name: no capital in the sentence and no apostrophe.
        let named = PlaceMention.hasName(place)
        let name = named ? place.name : place.name == PlaceMention.unnamedHere ? "bulunduğun konum" : "seçilen konum"
        let spot = top.distanceKm < stepKm ? "\(name) çevresinde"
            : "\(named ? TurkishGrammar.ablative(name) : name + "dan") yaklaşık \(top.distanceKm) km \(top.direction)"
        return "Yağış en geniş alana \(when(widest)) yayılıyor: çemberin içindeki (\(radiusKm) km) alanın %\(share) kadarı yağış alabilir. "
            + "En yoğun yağış \(when(heaviest)) \(spot): \(RainMap.amountText(top.level, levels: levels)) \(word(for: top.kind))." + missing
    }

    private static func word(for kind: RainMapKind) -> String {
        switch kind {
        case .rain: return "yağmur"
        case .sleet: return "karla karışık yağmur"
        case .snow: return "kar (su karşılığı)"
        }
    }

    // MARK: Reading the areas

    /// Points on one parallel, from west to east, with what lies between them and the place.
    struct Row {
        var latitude: Double
        var points: [(longitude: Double, east: Int, north: Int)]
    }

    /// The points of a circle that lies wholly inside the data.
    static let pointsInCircle: Int = {
        let steps = radiusKm / stepKm
        return (-steps...steps).reduce(0) { sum, row in
            sum + (-steps...steps).filter { row * row + $0 * $0 <= steps * steps }.count
        }
    }()

    static func samples(around place: Coordinate, inside bounds: RainMapBounds) -> [Row] {
        let steps = radiusKm / stepKm
        return (-steps...steps).compactMap { row in
            let points: [(longitude: Double, east: Int, north: Int)] = (-steps...steps).compactMap { column in
                guard row * row + column * column <= steps * steps else { return nil }
                let point = self.point(from: place, east: Double(column * stepKm), north: Double(row * stepKm))
                return bounds.contains(point) ? (point.longitude, column * stepKm, row * stepKm) : nil
            }
            guard !points.isEmpty else { return nil }
            return Row(latitude: point(from: place, east: 0, north: Double(row * stepKm)).latitude, points: points)
        }
    }

    /// How many points get anything, and the deepest level among them, at the point nearest to the place.
    struct Peak: Equatable {
        var wet = 0
        var level = -1
        var kind = RainMapKind.rain
        var distanceKm = 0
        var direction = ""
    }

    static func peak(in frame: RainMapFrame, at rows: [Row]) -> Peak {
        var peak = Peak()
        for row in rows {
            var levels = [Int](repeating: -1, count: row.points.count)
            var kinds = [RainMapKind](repeating: .rain, count: row.points.count)
            for area in frame.areas {
                let crossings = self.crossings(of: area, latitude: row.latitude)
                guard !crossings.isEmpty else { continue }
                var passed = 0
                for (index, point) in row.points.enumerated() {
                    while passed < crossings.count, crossings[passed] <= point.longitude { passed += 1 }
                    if !passed.isMultiple(of: 2), area.level > levels[index] {
                        levels[index] = area.level
                        kinds[index] = area.kind
                    }
                }
            }
            for (index, point) in row.points.enumerated() where levels[index] >= 0 {
                peak.wet += 1
                let distance = Int(hypot(Double(point.east), Double(point.north)).rounded())
                if levels[index] > peak.level || (levels[index] == peak.level && distance < peak.distanceKm) {
                    peak.level = levels[index]
                    peak.kind = kinds[index]
                    peak.distanceKm = distance
                    peak.direction = direction(east: point.east, north: point.north)
                }
            }
        }
        return peak
    }

    /// Where the outlines and holes cross a parallel, west to east: a point is inside after an odd number of them.
    private static func crossings(of area: RainMapArea, latitude: Double) -> [Double] {
        var result: [Double] = []
        for shape in area.shapes {
            for ring in shape {
                guard var before = ring.last else { continue }
                for point in ring {
                    if (before.latitude > latitude) != (point.latitude > latitude) {
                        let part = (latitude - before.latitude) / (point.latitude - before.latitude)
                        result.append(before.longitude + part * (point.longitude - before.longitude))
                    }
                    before = point
                }
            }
        }
        return result.sorted()
    }

    static func direction(east: Int, north: Int) -> String {
        let names = ["kuzeyde", "kuzeydoğuda", "doğuda", "güneydoğuda", "güneyde", "güneybatıda", "batıda", "kuzeybatıda"]
        let angle = atan2(Double(east), Double(north)) * 180 / .pi
        return names[(Int((angle / 45).rounded()) + 8) % 8]
    }

    private static func point(from place: Coordinate, east: Double, north: Double) -> Coordinate {
        Coordinate(latitude: place.latitude + north / kmPerDegree,
                   longitude: place.longitude + east / (kmPerDegree * cos(place.latitude * .pi / 180)))
    }
}
