import Foundation
import Observation
import UIKit
import PofudukCore

/// "Yağış Haritası": the published hourly images, and which hour is on screen.
@MainActor
@Observable
final class RainMapViewModel {
    struct Loaded {
        let manifest: RainMapManifest
        let frames: [RainMapFrame]
        let images: [UIImage]
    }

    enum State {
        case loading
        case loaded(Loaded)
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var index = 0
    private(set) var isPlaying = false
    var place: () -> Place? = { nil }
    /// The home place's forecast: "Toplam yağış" adds up its hours.
    var snapshot: () -> WeatherSnapshot? = { nil }
    var provider: () -> RainMapProviding? = { nil }
    var now: () -> Date = { Date() }
    /// "Toplam yağış" adds up the hours to the one on the slider (false) or all the hours of the map (true).
    var totalsWholeMap = false

    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var playTask: Task<Void, Never>?
    /// The map covers Turkey, so its hours are Turkey's hours.
    static let timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .current

    var loaded: Loaded? {
        if case .loaded(let loaded) = state { return loaded }
        return nil
    }

    var image: UIImage? {
        guard let loaded, loaded.images.indices.contains(index) else { return nil }
        return loaded.images[index]
    }

    /// "Şimdi", "Yarın 02.00".
    var hourTitle: String {
        guard let loaded, loaded.frames.indices.contains(index) else { return "" }
        return RainMap.hourLabel(loaded.frames[index].start, now: now(), timeZone: Self.timeZone)
    }

    /// "23.00–00.00 arasında beklenen yağış"
    var hourDetail: String {
        guard let loaded, loaded.frames.indices.contains(index) else { return "" }
        let start = loaded.frames[index].start
        let from = TurkishFormatting.clockTime(start, timeZone: Self.timeZone)
        let to = TurkishFormatting.clockTime(start.addingTimeInterval(3600), timeZone: Self.timeZone)
        return "\(from)–\(to) arasında beklenen yağış"
    }

    /// "Toplam yağış": what the place's own hourly forecast adds up to. Not read from the images, which carry colours only.
    struct Totals {
        let amount: RainMapTotals.Amount
        let from: Date
        let until: Date
        let hours: Int
        let placeName: String
        let source: String
        /// The forecast the amounts come from has expired (a cached one is served for hours when a provider fails).
        let isStale: Bool
    }

    /// The totals of the window the slider or the switch chooses; nil without a place, its hours or images.
    var totals: Totals? {
        guard let loaded, let snapshot = snapshot(), !snapshot.hourly.isEmpty,
              let window = RainMapTotals.window(frameStarts: loaded.frames.map(\.start), shownIndex: index,
                                                wholeMap: totalsWholeMap) else { return nil }
        return Totals(amount: RainMapTotals.total(snapshot.hourly, from: window.from, until: window.until),
                      from: window.from, until: window.until, hours: loaded.frames.count,
                      placeName: snapshot.place.name, source: snapshot.source.attribution,
                      isStale: snapshot.isStale(at: now()))
    }

    /// "Şimdi – Yarın 02.00 arası"
    func windowText(_ totals: Totals) -> String {
        let current = now()
        let from = RainMap.hourLabel(totals.from, now: current, timeZone: Self.timeZone)
        let until = RainMap.hourLabel(totals.until, now: current, timeZone: Self.timeZone)
        return "\(from) – \(until) arası"
    }

    func load() async {
        // Opened again within half an hour, in the same hour: the images on hand are still the right ones.
        if let loaded, let loadedAt, RainMap.canReuse(loaded.frames, loadedAt: loadedAt, now: now()) { return }
        guard let provider = provider() else { return }
        state = .loading
        do {
            let content = try await provider.content(now: now())
            let images = content.images.compactMap { UIImage(data: $0) }
            guard images.count == content.frames.count else { throw RainMapError.invalidData }
            index = 0
            loadedAt = now()
            state = .loaded(Loaded(manifest: content.manifest, frames: content.frames, images: images))
        } catch RainMapError.outdated {
            state = .failed("Yağış haritası bir süredir güncellenemedi. Daha sonra tekrar bak.")
        } catch RainMapError.invalidData {
            state = .failed("Harita verisini okuyamadım. Daha sonra tekrar dene.")
        } catch {
            state = .failed("Haritayı indiremedim. İnternet bağlantını kontrol edip tekrar dene.")
        }
    }

    func play() {
        guard let count = loaded?.frames.count, count > 1 else { return }
        playTask?.cancel()
        isPlaying = true
        playTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self else { return }
                self.index = (self.index + 1) % count
            }
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    func select(_ newIndex: Int) {
        guard let count = loaded?.frames.count else { return }
        stop()
        index = min(max(newIndex, 0), count - 1)
    }
}

/// Demo mode: a few made-up showers drifting east, so the screen can be seen without a network.
struct DemoRainMapProvider: RainMapProviding {
    func content(now: Date) async throws -> RainMapContent {
        let start = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let size = CGSize(width: 384, height: 192)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let frames = (0..<RainMap.hoursShown).map {
            RainMapFrame(start: start.addingTimeInterval(Double($0) * 3600), path: "v1/frames/demo_\($0).png")
        }
        let images: [Data] = frames.indices.map { hour in
            renderer.pngData { context in
                for shower in 0..<5 {
                    let x = CGFloat((hour * 9 + shower * 83) % 420) - 40
                    let y = CGFloat(30 + (shower * 47) % 120)
                    UIColor(red: 0.31, green: 0.57, blue: 0.96, alpha: 0.45).setFill()
                    context.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: 90, height: 44))
                    UIColor(red: 0.24, green: 0.35, blue: 0.88, alpha: 0.55).setFill()
                    context.cgContext.fillEllipse(in: CGRect(x: x + 24, y: y + 10, width: 38, height: 20))
                }
            }
        }
        let manifest = RainMapManifest(run: start, publishedAt: now, attribution: "Örnek veri — gerçek tahmin değil",
                                       frames: frames)
        return RainMapContent(manifest: manifest, frames: frames, images: images)
    }
}
