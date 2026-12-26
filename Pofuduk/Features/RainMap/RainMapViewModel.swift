import Foundation
import Observation
import PofudukCore

/// "Yağış Haritası": the published rain areas, and which period or hour is on screen.
@MainActor
@Observable
final class RainMapViewModel {
    enum State {
        case loading
        case loaded(RainMapContent)
        case failed(String)
    }

    enum Mode: Hashable {
        /// Six hours at a time, and all of them together.
        case periods
        /// Hour by hour, with a slider.
        case hours
    }

    private(set) var state: State = .loading
    private(set) var mode: Mode = .periods
    /// The hour on the slider.
    private(set) var hour = 0
    /// The chosen period; one past the last is all of them together.
    private(set) var period = 0
    private(set) var isPlaying = false
    /// Where the rain is around the place, in words.
    private(set) var surroundings = ""
    var place: () -> Place? = { nil }
    /// The home place's forecast: "Toplam yağış" adds up its hours.
    var snapshot: () -> WeatherSnapshot? = { nil }
    var provider: () -> RainMapProviding? = { nil }
    var now: () -> Date = { Date() }
    /// Hour by hour, "Toplam yağış" adds up the hours to the one on the slider (false) or all the hours of the map (true).
    var totalsWholeMap = false

    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    /// The map covers Turkey, so its hours are Turkey's hours.
    static let timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .current

    var loaded: RainMapContent? {
        if case .loaded(let loaded) = state { return loaded }
        return nil
    }

    /// What the map shows.
    var frame: RainMapFrame? {
        guard let loaded else { return nil }
        if mode == .hours { return loaded.hours.indices.contains(hour) ? loaded.hours[hour] : nil }
        return loaded.periods.indices.contains(period) ? loaded.periods[period] : loaded.total
    }

    /// The amounts at which its colours begin.
    var levels: [Double] {
        guard let loaded else { return [] }
        if mode == .hours { return loaded.hourLevels }
        return loaded.periods.indices.contains(period) ? loaded.periodLevels : loaded.totalLevels
    }

    /// "Şimdi", "Yarın 02.00"; "Bugün 12.00–18.00", "Bugün 12.00 – Yarın 12.00".
    var title: String {
        guard let frame else { return "" }
        return mode == .hours ? RainMap.hourLabel(frame.start, now: now(), timeZone: Self.timeZone)
            : RainMap.spanLabel(frame, now: now(), timeZone: Self.timeZone)
    }

    /// "23.00–00.00 arasında beklenen yağış"; "6 saatlik toplam yağış".
    var detail: String {
        guard let frame else { return "" }
        return mode == .hours ? "\(RainMap.clockSpan(frame, timeZone: Self.timeZone)) arasında beklenen yağış"
            : "\(frame.hours) saatlik toplam yağış"
    }

    /// "Toplam yağış": what the place's own hourly forecast adds up to.
    struct Totals {
        let amount: RainMapTotals.Amount
        let from: Date
        let until: Date
        let placeName: String
        let source: String
        /// The forecast the amounts come from has expired (a cached one is served for hours when a provider fails).
        let isStale: Bool
    }

    /// The totals of the hours on the map; nil without a place or its hours.
    var totals: Totals? {
        guard let loaded, let frame, let snapshot = snapshot(), !snapshot.hourly.isEmpty else { return nil }
        let window: (from: Date, until: Date)? = mode == .periods ? RainMapTotals.window(of: frame, now: now())
            : RainMapTotals.window(frameStarts: loaded.hours.map(\.start), shownIndex: hour, wholeMap: totalsWholeMap)
        guard let window else { return nil }
        return Totals(amount: RainMapTotals.total(snapshot.hourly, from: window.from, until: window.until),
                      from: window.from, until: window.until,
                      placeName: snapshot.place.name, source: snapshot.source.attribution, isStale: snapshot.isStale(at: now()))
    }

    /// "Şimdi – Yarın 02.00 arası"
    func windowText(_ totals: Totals) -> String {
        let current = now()
        let from = RainMap.hourLabel(totals.from, now: current, timeZone: Self.timeZone)
        let until = RainMap.hourLabel(totals.until, now: current, timeZone: Self.timeZone)
        return "\(from) – \(until) arası"
    }

    func load() async {
        // Opened again within half an hour, in the same hour: what is on hand is still right.
        if let loaded, let loadedAt, RainMap.canReuse(loaded, loadedAt: loadedAt, now: now()) {
            describeSurroundings(loaded)
            return
        }
        guard let provider = provider() else { return }
        state = .loading
        do {
            show(try await provider.content(now: now()))
        } catch RainMapError.outdated {
            state = .failed("Yağış haritası bir süredir güncellenemedi. Daha sonra tekrar bak.")
        } catch RainMapError.invalidData {
            state = .failed("Harita verisini okuyamadım. Daha sonra tekrar dene.")
        } catch {
            state = .failed("Haritayı indiremedim. İnternet bağlantını kontrol edip tekrar dene.")
        }
    }

    /// Back to the app: hours may have ended meanwhile. What is on the map stays when there is nothing newer.
    func refresh() async {
        guard let loaded, let loadedAt, !RainMap.canReuse(loaded, loadedAt: loadedAt, now: now()),
              let content = try? await provider()?.content(now: now()) else { return }
        stop()
        show(content)
    }

    private func show(_ content: RainMapContent) {
        hour = 0
        period = 0
        loadedAt = now()
        describeSurroundings(content)
        state = .loaded(content)
    }

    /// Kept, not worked out on every redraw: it reads all the areas at some 700 points.
    private func describeSurroundings(_ content: RainMapContent) {
        surroundings = place().map {
            RainMapSurroundings.text(periods: content.periods, levels: content.periodLevels, bounds: content.bounds,
                                     place: $0, now: now(), timeZone: Self.timeZone)
        } ?? ""
    }

    func play() {
        guard let loaded else { return }
        let count = mode == .hours ? loaded.hours.count : loaded.periods.count
        guard count > 1 else { return }
        playTask?.cancel()
        isPlaying = true
        // A period has more to look at than an hour.
        let pause: Duration = mode == .hours ? .milliseconds(700) : .milliseconds(1600)
        playTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled, let self else { return }
                if self.mode == .hours {
                    self.hour = (self.hour + 1) % count
                } else {
                    // After "all of them together" comes the first.
                    self.period = self.period + 1 < count ? self.period + 1 : 0
                }
            }
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    /// Hour by hour plays by itself, the periods wait to be read.
    func select(_ newMode: Mode, autoPlay: Bool) {
        guard newMode != mode else { return }
        stop()
        mode = newMode
        if newMode == .hours, autoPlay { play() }
    }

    func select(hour newHour: Int) {
        guard let count = loaded?.hours.count else { return }
        stop()
        hour = min(max(newHour, 0), count - 1)
    }

    func select(period newPeriod: Int) {
        guard let loaded else { return }
        stop()
        period = min(max(newPeriod, 0), loaded.total == nil ? loaded.periods.count - 1 : loaded.periods.count)
    }

    /// The screen closed: it opens again with the periods.
    func close() {
        stop()
        mode = .periods
        totalsWholeMap = false
    }
}

/// Demo mode: made-up showers, so the screen can be seen without a network.
struct DemoRainMapProvider: RainMapProviding {
    func content(now: Date) async throws -> RainMapContent { RainMapSample.content(now: now) }
}
