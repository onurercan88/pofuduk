import Foundation

/// One way to drive somewhere: how long it takes and how far the road runs.
public struct TrafficRouteTime: Equatable, Sendable {
    public let seconds: Double
    public let distanceKm: Double

    public init(seconds: Double, distanceKm: Double) {
        self.seconds = seconds
        self.distanceKm = distanceKm
    }
}

/// What the traffic screen says about one destination: the fastest drive now, what it says about traffic
/// (against the same drive at night) and, only where it really differs, the drive without toll roads.
public struct TrafficEntry: Equatable, Sendable, Identifiable {
    /// A toll-free drive this much faster or slower than the fastest one is worth naming; less is clutter.
    public static let tollDifferenceSeconds = 300.0

    public let destination: NearbyDestination
    /// The route Apple Maps picks (the fastest) at this moment.
    public let fastest: TrafficRouteTime
    /// The same drive at night, from the cache; nil when it could not be asked.
    public let baselineSeconds: Double?
    /// The drive now with toll roads avoided; nil when it was not asked for or failed.
    public let tollFree: TrafficRouteTime?

    public var id: String { destination.id }

    public init(destination: NearbyDestination, fastest: TrafficRouteTime, baselineSeconds: Double? = nil,
                tollFree: TrafficRouteTime? = nil) {
        self.destination = destination
        self.fastest = fastest
        self.baselineSeconds = baselineSeconds
        self.tollFree = tollFree
    }

    public var reading: TrafficReading {
        TrafficReading(nowSeconds: fastest.seconds, baselineSeconds: baselineSeconds, distanceKm: fastest.distanceKm)
    }

    public var level: TrafficLevel? { reading.level }

    /// "55 dk", "1 sa 20 dk".
    public var timeText: String { TrafficDurationFormatter.format(seconds: fastest.seconds) }

    /// "52 km".
    public var distanceText: String { "\(Int(fastest.distanceKm.rounded())) km" }

    /// "akıcı", or "yoğun · normalden 10 dk uzun"; nil when there is nothing to compare with.
    public var comment: String? {
        guard let level, let delay = reading.delaySeconds else { return nil }
        if level == .free { return level.turkishName }
        return "\(level.turkishName) · normalden \(TrafficDurationFormatter.format(seconds: delay)) uzun"
    }

    /// The drive without toll roads, when it differs from the fastest one by at least 5 minutes. Asking Apple
    /// Maps to avoid tolls changes the route only if the fastest route used a toll road, so a difference also
    /// means the fastest drive is the toll one.
    public var tollFreeAlternative: TrafficRouteTime? {
        guard let tollFree, abs(tollFree.seconds - fastest.seconds) >= Self.tollDifferenceSeconds else { return nil }
        return tollFree
    }

    /// "Ücretli yol 57 dk, ücretsiz yol 1 sa 20 dk (23 dk daha uzun)"; nil when there is no real alternative.
    public var tollNote: String? {
        guard let alternative = tollFreeAlternative else { return nil }
        let gap = alternative.seconds - fastest.seconds
        let compared = gap > 0
            ? "\(TrafficDurationFormatter.format(seconds: gap)) daha uzun"
            : "\(TrafficDurationFormatter.format(seconds: -gap)) daha kısa"
        return "Ücretli yol \(timeText), ücretsiz yol \(TrafficDurationFormatter.format(seconds: alternative.seconds)) (\(compared))"
    }

    /// One sentence for VoiceOver: "Bağcılar: 25 dk, yoğun · normalden 9 dk uzun. Ücretli yol …".
    public var accessibilityText: String {
        var parts = ["\(destination.name): \(timeText)"]
        if let comment { parts.append(comment) }
        if let tollNote { parts.append(tollNote) }
        return parts.joined(separator: ", ")
    }
}

/// Night-time drive times kept on the device: the road's normal time changes little from day to day, so the
/// "normalden … uzun" comment needs the night drive only about once a week per start and destination.
public struct TrafficBaselines: Codable, Equatable, Sendable {
    public static let maxAge: TimeInterval = 7 * 24 * 3600
    /// The start is rounded to this many degrees (about 500 m): the drive times are asked from the rounded
    /// point, so a baseline fits the drives it is compared with and the exact position never leaves the phone.
    public static let originStepDegrees = 0.005

    private struct Item: Codable, Equatable, Sendable {
        var seconds: Double
        var savedAt: Date
    }

    private var items: [String: Item] = [:]

    public init() {}

    public static func snapped(_ coordinate: Coordinate) -> Coordinate {
        Coordinate(latitude: snap(coordinate.latitude), longitude: snap(coordinate.longitude))
    }

    public static func key(origin: Coordinate, destinationID: String) -> String {
        let point = snapped(origin)
        return String(format: "%.3f,%.3f>", point.latitude, point.longitude) + destinationID
    }

    /// The saved night-time seconds, unless they are older than `maxAge` (or dated in the future).
    public func seconds(for key: String, now: Date) -> Double? {
        guard let item = items[key] else { return nil }
        let age = now.timeIntervalSince(item.savedAt)
        return age >= 0 && age <= Self.maxAge ? item.seconds : nil
    }

    public mutating func store(_ seconds: Double, for key: String, now: Date) {
        prune(now: now)
        items[key] = Item(seconds: seconds, savedAt: now)
    }

    /// Deletes what is older than `maxAge` (Apple's terms let its drive times be kept only for a while). True when
    /// something was deleted.
    @discardableResult
    public mutating func prune(now: Date) -> Bool {
        let count = items.count
        items = items.filter { now.timeIntervalSince($0.value.savedAt) <= Self.maxAge }
        return items.count != count
    }

    private static func snap(_ value: Double) -> Double {
        (value / originStepDegrees).rounded() * originStepDegrees
    }
}
