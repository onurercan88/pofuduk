import Foundation

// The precipitation forecast map ("Yağış Haritası"). A scheduled job (.github/workflows/rain-map.yml,
// tools/rain-map/build_frames.py) turns DWD ICON-EU model output into one transparent image per hour over
// Turkey; the app draws them on Apple's map. It is a model forecast, not radar.

/// What an image covers, in degrees. The images are Web Mercator, like Apple's map.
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

public struct RainMapFrame: Codable, Equatable, Sendable {
    /// The image shows the precipitation of the hour that begins here.
    public var start: Date
    /// Relative to the published folder.
    public var path: String

    public init(start: Date, path: String) {
        self.start = start
        self.path = path
    }
}

public struct RainMapManifest: Codable, Equatable, Sendable {
    public var schema: Int
    /// When the model run began.
    public var run: Date
    public var publishedAt: Date
    public var bounds: RainMapBounds
    public var attribution: String
    public var frames: [RainMapFrame]

    public init(schema: Int = RainMap.schema, run: Date, publishedAt: Date, bounds: RainMapBounds = RainMap.coverage,
                attribution: String, frames: [RainMapFrame]) {
        self.schema = schema
        self.run = run
        self.publishedAt = publishedAt
        self.bounds = bounds
        self.attribution = attribution
        self.frames = frames
    }
}

public enum RainMapError: Error, Equatable, Sendable {
    case network
    case invalidData
    /// The published forecast no longer reaches the present hour.
    case outdated
}

/// A loaded map: one image per frame, the running hour first.
public struct RainMapContent: Sendable {
    public var manifest: RainMapManifest
    public var frames: [RainMapFrame]
    public var images: [Data]

    public init(manifest: RainMapManifest, frames: [RainMapFrame], images: [Data]) {
        self.manifest = manifest
        self.frames = frames
        self.images = images
    }
}

public protocol RainMapProviding: Sendable {
    func content(now: Date) async throws -> RainMapContent
}

public enum RainMap {
    public static let schema = 1
    public static let manifestPath = "v1/manifest.json"
    public static let hoursShown = 24
    /// What the published images cover (`BOUNDS` in build_frames.py).
    public static let coverage = RainMapBounds(west: 25, south: 35, east: 45.5, north: 43)
    /// Older than this, the screen says so.
    public static let staleAfter: TimeInterval = 12 * 3600
    static let largestImage = 600_000

    /// Reads and checks the manifest: it comes from the network and decides what is downloaded next.
    public static func manifest(from data: Data) throws -> RainMapManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(RainMapManifest.self, from: data), manifest.schema == schema,
              (1...72).contains(manifest.frames.count),
              manifest.bounds.west >= -180, manifest.bounds.east <= 180, manifest.bounds.west < manifest.bounds.east,
              manifest.bounds.south >= -85, manifest.bounds.north <= 85, manifest.bounds.south < manifest.bounds.north,
              manifest.frames.allSatisfy({ isFramePath($0.path) }),
              zip(manifest.frames, manifest.frames.dropFirst()).allSatisfy({ $0.start < $1.start })
        else { throw RainMapError.invalidData }
        return manifest
    }

    /// A plain file name inside `v1/frames/`: never another host or folder.
    static func isFramePath(_ path: String) -> Bool {
        guard path.hasPrefix("v1/frames/"), path.hasSuffix(".png") else { return false }
        let name = path.dropFirst("v1/frames/".count).dropLast(".png".count)
        return !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    static func isImage(_ data: Data) -> Bool {
        data.count <= largestImage && data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    /// The hours that have not ended yet, the running one first.
    public static func upcoming(_ manifest: RainMapManifest, now: Date) -> [RainMapFrame] {
        Array(manifest.frames.filter { $0.start.addingTimeInterval(3600) > now }.prefix(hoursShown))
    }

    public static func isStale(_ manifest: RainMapManifest, now: Date) -> Bool {
        now.timeIntervalSince(manifest.publishedAt) > staleAfter
    }

    /// Images loaded within the last half hour are still the right ones, unless the hour they begin with has ended:
    /// then the first image is a past hour and "Toplam yağış" would add up a finished hour.
    public static func canReuse(_ frames: [RainMapFrame], loadedAt: Date, now: Date) -> Bool {
        guard let first = frames.first else { return false }
        return now.timeIntervalSince(loadedAt) < 1800 && first.start.addingTimeInterval(3600) > now
    }

    /// "Şimdi", "Bugün 23.00", "Yarın 02.00", then the weekday.
    public static func hourLabel(_ start: Date, now: Date, timeZone: TimeZone) -> String {
        if start <= now, now < start.addingTimeInterval(3600) { return "Şimdi" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: start)).day ?? 0
        let day: String
        switch days {
        case 0: day = "Bugün"
        case 1: day = "Yarın"
        default: day = TurkishFormatting.weekday(start, timeZone: timeZone)
        }
        return "\(day) \(TurkishFormatting.clockTime(start, timeZone: timeZone))"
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
        do {
            return try await load(now: now)
        } catch RainMapError.network {
            // The files may have been replaced between the manifest and a frame: read the new list once.
            return try await load(now: now)
        }
    }

    private func load(now: Date) async throws -> RainMapContent {
        let manifest = try RainMap.manifest(from: try await file(RainMap.manifestPath))
        let frames = RainMap.upcoming(manifest, now: now)
        guard !frames.isEmpty else { throw RainMapError.outdated }
        let images = try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            for (index, frame) in frames.enumerated() {
                group.addTask {
                    let data = try await file(frame.path)
                    guard RainMap.isImage(data) else { throw RainMapError.invalidData }
                    return (index, data)
                }
            }
            var images = [Data](repeating: Data(), count: frames.count)
            for try await (index, data) in group { images[index] = data }
            return images
        }
        return RainMapContent(manifest: manifest, frames: frames, images: images)
    }

    private func file(_ path: String) async throws -> Data {
        guard let response = try? await http.get(baseURL.appendingPathComponent(path)),
              response.statusCode == 200 else { throw RainMapError.network }
        return response.data
    }
}
