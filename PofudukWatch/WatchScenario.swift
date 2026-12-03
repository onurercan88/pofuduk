#if DEBUG
import Foundation
import PofudukCore

/// Fixed samples for the CI screenshots (`-pofuduk.watchScenario <name>`). Built with the same
/// `WatchGlanceBuilder` as the real data; the clock is frozen so a scenario looks the same at any hour.
enum WatchScenario: String, CaseIterable {
    /// Sample weather (labelled "Örnek veri").
    case sunny, rainyAfternoon, stormy, snowy, night
    /// Real-looking sources: Apple Weather forecast with Open-Meteo's precipitation check (no mark image: shows the fallback).
    case apple
    /// Open-Meteo forecast checked by Apple Weather; approximate location.
    case openMeteo
    /// 3 hours old, 7 hours old, nothing received yet.
    case stale, expired, empty
    /// The watch fetching by itself: asking for the location permission, waiting for the forecast, and an old reading
    /// that could not be replaced.
    case needsLocation, fetching, staleFailed
    /// Not a screen state: the complication views of fresh, old and missing data (see ComplicationGallery).
    case complications

    var fetchStatus: FetchStatus {
        switch self {
        case .needsLocation: return .problem(.needsPermission)
        case .fetching: return .working
        case .staleFailed: return .problem(.forecastUnavailable)
        default: return .idle
        }
    }

    func make() -> (glance: WatchGlance?, now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        func today(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date() }

        let now = self == .night ? today(22) : today(11)
        func glance(_ scenario: MockWeatherData.Scenario, generatedAt: Date, adjust: (inout WeatherSnapshot) -> Void = { _ in },
                    attribution: WatchAppleAttribution? = nil) -> WatchGlance {
            var snapshot = MockWeatherData.snapshot(scenario, now: generatedAt)
            adjust(&snapshot)
            return WatchGlanceBuilder.make(snapshot: snapshot, now: generatedAt, attribution: attribution)
        }

        switch self {
        case .sunny: return (glance(.sunny, generatedAt: now), now)
        case .rainyAfternoon: return (glance(.rainyAfternoon, generatedAt: now), now)
        case .stormy: return (glance(.stormy, generatedAt: now), now)
        case .snowy: return (glance(.snowy, generatedAt: now), now)
        case .night: return (glance(.cloudy, generatedAt: now), now)
        case .apple:
            let attribution = WatchAppleAttribution(serviceName: "Apple Weather", markLightURL: nil, markDarkURL: nil,
                                                    legalPageURL: WatchGlance.appleLegalPage)
            return (glance(.rainyAfternoon, generatedAt: now, adjust: {
                $0.source = .appleWeather
                $0.crossCheckSource = .openMeteo
                $0.place.source = .gps
            }, attribution: attribution), now)
        case .openMeteo:
            return (glance(.sunny, generatedAt: now, adjust: {
                $0.source = .openMeteo
                $0.crossCheckSource = .appleWeather
                $0.place.source = .ipApproximate
            }), now)
        case .stale, .staleFailed:
            return (glance(.rainyAfternoon, generatedAt: now.addingTimeInterval(-3 * 3600), adjust: { $0.source = .appleWeather }), now)
        case .expired:
            return (glance(.sunny, generatedAt: now.addingTimeInterval(-7 * 3600), adjust: { $0.source = .appleWeather }), now)
        case .empty, .needsLocation, .fetching, .complications:
            return (nil, now)
        }
    }
}
#endif
