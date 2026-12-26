import Foundation

// The precipitation forecast map ("Yağış Haritası"). A scheduled job (.github/workflows/rain-map.yml, tools/rain-map)
// turns DWD ICON-EU model output into the areas of rain, sleet and snow over Turkey, per hour and per six hours; the
// app draws them on Apple's map. It is a model forecast, not radar.

/// What the data cover, in degrees.
public struct RainMapBounds: Codable, Equatable, Sendable {
    public var west: Double
    public var south: Double
    public var east: Double
    public var north: Double

    public init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }

    public func contains(_ point: Coordinate) -> Bool {
        (west...east).contains(point.longitude) && (south...north).contains(point.latitude)
    }
}

/// What falls; the colour family on the map.
public enum RainMapKind: String, Codable, CaseIterable, Sendable {
    case rain, sleet, snow
}

/// Everywhere one kind reaches one of the sheet's levels. Areas are nested: a deeper level is painted over the lighter one.
public struct RainMapArea: Equatable, Sendable {
    public var kind: RainMapKind
    public var level: Int
    /// Polygons, each with its outline first and then its holes. No ring repeats its first point.
    public var shapes: [[[Coordinate]]]

    public init(kind: RainMapKind, level: Int, shapes: [[[Coordinate]]]) {
        self.kind = kind
        self.level = level
        self.shapes = shapes
    }
}

/// What falls from `start` on, for `hours` hours.
public struct RainMapFrame: Equatable, Sendable {
    public var start: Date
    public var hours: Int
    /// Each kind from its lightest to its deepest level: the order they are painted in.
    public var areas: [RainMapArea]

    public init(start: Date, hours: Int, areas: [RainMapArea] = []) {
        self.start = start
        self.hours = hours
        self.areas = areas
    }

    public var end: Date { start.addingTimeInterval(Double(hours) * 3600) }
}

/// One published file: the hours, or the six-hour periods with the totals of four of them in a row.
public struct RainMapSheet: Equatable, Sendable {
    /// When the model run began.
    public var run: Date
    public var publishedAt: Date
    public var bounds: RainMapBounds
    public var attribution: String
    /// Millimetres (snow as water) at which each colour begins.
    public var levels: [Double]
    public var frames: [RainMapFrame]
    public var totalLevels: [Double]
    public var totals: [RainMapFrame]

    public init(run: Date, publishedAt: Date, bounds: RainMapBounds = RainMap.coverage, attribution: String,
                levels: [Double], frames: [RainMapFrame], totalLevels: [Double] = [], totals: [RainMapFrame] = []) {
        self.run = run
        self.publishedAt = publishedAt
        self.bounds = bounds
        self.attribution = attribution
        self.levels = levels
        self.frames = frames
        self.totalLevels = totalLevels
        self.totals = totals
    }
}

public enum RainMapError: Error, Equatable, Sendable {
    case network
    case invalidData
    /// The published forecast no longer reaches the present hour.
    case outdated
}

/// A loaded map. `hours` and `periods` begin with the running one.
public struct RainMapContent: Equatable, Sendable {
    public var publishedAt: Date
    public var bounds: RainMapBounds
    public var attribution: String
    public var hours: [RainMapFrame]
    public var hourLevels: [Double]
    public var periods: [RainMapFrame]
    public var periodLevels: [Double]
    /// All the periods together; nil when the run does not reach that far.
    public var total: RainMapFrame?
    public var totalLevels: [Double]

    init(publishedAt: Date, bounds: RainMapBounds, attribution: String, hours: [RainMapFrame], hourLevels: [Double],
         periods: [RainMapFrame], periodLevels: [Double], total: RainMapFrame?, totalLevels: [Double]) {
        self.publishedAt = publishedAt
        self.bounds = bounds
        self.attribution = attribution
        self.hours = hours
        self.hourLevels = hourLevels
        self.periods = periods
        self.periodLevels = periodLevels
        self.total = total
        self.totalLevels = totalLevels
    }

    /// Nil when one of the files no longer reaches `now`.
    public init?(hours: RainMapSheet, periods: RainMapSheet, now: Date) {
        self.hours = RainMap.upcoming(hours.frames, now: now, limit: RainMap.hoursShown)
        self.periods = RainMap.upcoming(periods.frames, now: now, limit: RainMap.periodsShown)
        guard let first = self.periods.first, !self.hours.isEmpty else { return nil }
        publishedAt = min(hours.publishedAt, periods.publishedAt)
        bounds = periods.bounds
        attribution = periods.attribution
        hourLevels = hours.levels
        periodLevels = periods.levels
        total = periods.totals.first { $0.start == first.start }
        totalLevels = periods.totalLevels
    }
}

public protocol RainMapProviding: Sendable {
    func content(now: Date) async throws -> RainMapContent
}

public enum RainMap {
    public static let schema = 2
    static let hoursPath = "v2/hours.json"
    static let periodsPath = "v2/periods.json"
    public static let hoursShown = 24
    public static let periodsShown = 4
    /// What the published data cover (`BOUNDS` in build_frames.py).
    public static let coverage = RainMapBounds(west: 25, south: 35, east: 45.5, north: 43)
    /// Older than this, the screen says so.
    public static let staleAfter: TimeInterval = 12 * 3600
    static let largestFile = 8_000_000

    /// Reads and checks a published file: it comes from the network and is drawn as it is.
    public static func sheet(from data: Data) throws -> RainMapSheet {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard data.count <= largestFile, let file = try? decoder.decode(RainMapFile.self, from: data), let sheet = file.sheet
        else { throw RainMapError.invalidData }
        return sheet
    }

    /// The frames that have not ended yet, the running one first.
    public static func upcoming(_ frames: [RainMapFrame], now: Date, limit: Int) -> [RainMapFrame] {
        Array(frames.filter { $0.end > now }.prefix(limit))
    }

    public static func isStale(publishedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(publishedAt) > staleAfter
    }

    /// A map loaded within the last half hour is still the right one, unless the hour it begins with has ended:
    /// then its first frame is a past hour and "Toplam yağış" would add up a finished hour.
    public static func canReuse(_ content: RainMapContent, loadedAt: Date, now: Date) -> Bool {
        guard let first = content.hours.first else { return false }
        return now.timeIntervalSince(loadedAt) < 1800 && first.end > now
    }

    /// "Şimdi", "Bugün 23.00", "Yarın 02.00", then the weekday.
    public static func hourLabel(_ start: Date, now: Date, timeZone: TimeZone) -> String {
        if start <= now, now < start.addingTimeInterval(3600) { return "Şimdi" }
        return "\(dayName(start, now: now, timeZone: timeZone)) \(TurkishFormatting.clockTime(start, timeZone: timeZone))"
    }

    /// "12.00–18.00"
    public static func clockSpan(_ frame: RainMapFrame, timeZone: TimeZone) -> String {
        "\(TurkishFormatting.clockTime(frame.start, timeZone: timeZone))–\(TurkishFormatting.clockTime(frame.end, timeZone: timeZone))"
    }

    /// "Bugün 12.00–18.00"; over more than a period "Bugün 12.00 – Yarın 12.00".
    public static func spanLabel(_ frame: RainMapFrame, now: Date, timeZone: TimeZone) -> String {
        let day = dayName(frame.start, now: now, timeZone: timeZone)
        if frame.hours <= 6 { return "\(day) \(clockSpan(frame, timeZone: timeZone))" }
        let end = "\(dayName(frame.end, now: now, timeZone: timeZone)) \(TurkishFormatting.clockTime(frame.end, timeZone: timeZone))"
        return "\(day) \(TurkishFormatting.clockTime(frame.start, timeZone: timeZone)) – \(end)"
    }

    private static func dayName(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        switch calendar.days(from: now, to: date) {
        case 0: return "Bugün"
        case 1: return "Yarın"
        default: return TurkishFormatting.weekday(date, timeZone: timeZone)
        }
    }

    /// The amounts a colour stands for: "5–10 mm", the deepest one "20 mm ve üstü".
    public static func amountText(_ level: Int, levels: [Double]) -> String {
        guard levels.indices.contains(level) else { return "" }
        guard level + 1 < levels.count else { return "\(number(levels[level])) mm ve üstü" }
        return "\(number(levels[level]))–\(number(levels[level + 1])) mm"
    }

    /// "0,2", "2,5", "10"
    public static func number(_ value: Double) -> String {
        let tenths = Int((min(max(value, 0), 100_000) * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(tenths % 10)"
    }
}

/// The colours of the areas and of the legend, light to deep, as 0xRRGGBB.
public enum RainMapPalette {
    public static func colors(_ kind: RainMapKind) -> [UInt32] {
        switch kind {
        case .rain: return [0xCFDFF7, 0xAFCBED, 0x86A5E0, 0x5069C8, 0x303F9C, 0x17195E]
        case .sleet: return [0xD5EDE1, 0xAFD8C6, 0x7FB9A4, 0x558F7D, 0x38695C, 0x24453F]
        case .snow: return [0xEEDDF3, 0xDDB8E7, 0xC08FD4, 0x9D5DB3, 0x77348B, 0x50165F]
        }
    }

    public static func color(_ kind: RainMapKind, level: Int) -> UInt32 {
        let colors = colors(kind)
        return colors[min(max(level, 0), colors.count - 1)]
    }

    /// The thin line around an area: its own colour, darker.
    public static func outline(_ color: UInt32) -> UInt32 {
        func darker(_ shift: UInt32) -> UInt32 { ((color >> shift & 0xFF) * 7 / 10) << shift }
        return darker(16) | darker(8) | darker(0)
    }
}

/// The published JSON (`rain_areas.py`). Rings are whole thousandths of a degree: the first point, then the steps from
/// point to point.
private struct RainMapFile: Decodable {
    struct Area: Decodable {
        var kind: RainMapKind
        var level: Int
        var shapes: [[[Int]]]
    }

    struct Frame: Decodable {
        var start: Date
        var hours: Int
        var areas: [Area]
    }

    var schema: Int
    var run: Date
    var publishedAt: Date
    var bounds: RainMapBounds
    var attribution: String
    var levels: [Double]
    var frames: [Frame]
    var totalLevels: [Double]?
    var totals: [Frame]?

    /// Nil when something in it cannot be right.
    var sheet: RainMapSheet? {
        guard schema == RainMap.schema,
              bounds.west >= -180, bounds.east <= 180, bounds.west < bounds.east,
              bounds.south >= -85, bounds.north <= 85, bounds.south < bounds.north,
              (1...72).contains(frames.count),
              let shown = checked(frames, levels: levels), let sums = checked(totals ?? [], levels: totalLevels ?? [])
        else { return nil }
        return RainMapSheet(run: run, publishedAt: publishedAt, bounds: bounds, attribution: attribution,
                            levels: levels, frames: shown, totalLevels: totalLevels ?? [], totals: sums)
    }

    private func checked(_ frames: [Frame], levels: [Double]) -> [RainMapFrame]? {
        guard frames.isEmpty || (1...6).contains(levels.count), levels.allSatisfy({ $0 > 0 }),
              zip(levels, levels.dropFirst()).allSatisfy({ $0 < $1 }),
              zip(frames, frames.dropFirst()).allSatisfy({ $0.start < $1.start }),
              frames.allSatisfy({ (1...24).contains($0.hours) }) else { return nil }
        var result: [RainMapFrame] = []
        for frame in frames {
            var areas: [RainMapArea] = []
            for area in frame.areas {
                guard levels.indices.contains(area.level) else { return nil }
                var shapes: [[[Coordinate]]] = []
                for shape in area.shapes {
                    var rings: [[Coordinate]] = []
                    for ring in shape {
                        guard ring.count >= 6, let points = RainMapLines.decoded(ring, inside: bounds) else { return nil }
                        rings.append(points)
                    }
                    guard !rings.isEmpty else { return nil }
                    shapes.append(rings)
                }
                areas.append(RainMapArea(kind: area.kind, level: area.level, shapes: shapes))
            }
            result.append(RainMapFrame(start: frame.start, hours: frame.hours, areas: areas))
        }
        return result
    }
}

/// Lines written as whole thousandths of a degree: the areas from the network and the coast that comes with the app.
public enum RainMapLines {
    /// "coast.json" of the app (`tools/rain-map/build_base.py`): the shore lines, open or closed.
    public static func coast(from data: Data) -> [[Coordinate]] {
        struct File: Decodable { var lines: [[Int]] }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        let world = RainMapBounds(west: -180, south: -85, east: 180, north: 85)
        return file.lines.compactMap { $0.count >= 4 ? decoded($0, inside: world) : nil }
    }

    /// Nil when a number is missing or a point lies outside `bounds`.
    static func decoded(_ numbers: [Int], inside bounds: RainMapBounds) -> [Coordinate]? {
        guard numbers.count.isMultiple(of: 2) else { return nil }
        let slack = 0.01
        var points: [Coordinate] = []
        points.reserveCapacity(numbers.count / 2)
        var x = 0, y = 0
        for index in stride(from: 0, to: numbers.count, by: 2) {
            guard numbers[index].magnitude <= 360_000, numbers[index + 1].magnitude <= 360_000 else { return nil }
            x += numbers[index]
            y += numbers[index + 1]
            let point = Coordinate(latitude: Double(y) / 1000, longitude: Double(x) / 1000)
            guard point.longitude >= bounds.west - slack, point.longitude <= bounds.east + slack,
                  point.latitude >= bounds.south - slack, point.latitude <= bounds.north + slack else { return nil }
            points.append(point)
        }
        return points
    }
}

/// Reads the files the job publishes. No coordinates are sent: every phone asks for the same files.
public struct PublishedRainMapProvider: RainMapProviding {
    /// The `rain-map` data branch the workflow writes.
    public static let defaultBaseURL = URL(string: "https://raw.githubusercontent.com/onurercan88/pofuduk/rain-map/")!

    private let http: HTTPClient
    private let baseURL: URL

    public init(http: HTTPClient, baseURL: URL = PublishedRainMapProvider.defaultBaseURL) {
        self.http = http
        self.baseURL = baseURL
    }

    public func content(now: Date) async throws -> RainMapContent {
        async let hours = sheet(RainMap.hoursPath)
        async let periods = sheet(RainMap.periodsPath)
        guard let content = RainMapContent(hours: try await hours, periods: try await periods, now: now)
        else { throw RainMapError.outdated }
        return content
    }

    private func sheet(_ path: String) async throws -> RainMapSheet {
        guard let response = try? await http.get(baseURL.appendingPathComponent(path)),
              response.statusCode == 200 else { throw RainMapError.network }
        return try RainMap.sheet(from: response.data)
    }
}
