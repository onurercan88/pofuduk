import Foundation

/// The suggestion chips above the ask bar: questions worth asking now, from the time of day and the forecast.
/// Every suggestion is a question the parser understands (a test checks that).
public struct QuestionSuggestionEngine: Sendable {
    public var thresholds: WeatherThresholds
    private let parser = WeatherQueryParser()

    /// Always the last chip, so the long report stays easy to find.
    public static let longRangeQuestion = "Detaylı hava analizini anlat."

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
    }

    /// `snapshot` may be nil (not loaded yet): then only the time of day decides.
    /// `lastTopic`: the topic just asked is left out, so a tap never repeats the previous question.
    public func suggestions(now: Date, timeZone: TimeZone, snapshot: WeatherSnapshot?,
                            lastTopic: WeatherTopic? = nil, limit: Int = 5) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: now)
        var list: [String] = []

        // What the weather itself makes worth asking, first.
        if let snapshot {
            let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
            let today = snapshot.hourly.filter { calendar.isDate($0.time, inSameDayAs: now) && $0.time >= hourStart }
            let summary = WeatherSummaryEngine(thresholds: thresholds)
            if snapshot.current.condition.isPrecipitation {
                list.append("Yağmur ne zaman duracak?")
            } else if summary.precipitationOutlook(in: today) != nil {
                list += ["Yağmur saat kaçta başlayacak?", "Şemsiye gerekir mi?"]
            }
            let wind = (today.compactMap(\.windSpeedKmh) + [snapshot.current.windSpeedKmh]).max() ?? 0
            if wind >= thresholds.strongWindKmh { list.append("Rüzgâr çok mu esecek?") }
            if hour >= 8, hour < 17, (today.compactMap(\.uvIndex).max() ?? 0) >= thresholds.highUVIndex {
                list.append("Güneş kremi gerekir mi?")
            }
            if snapshot.current.condition == .fog || today.contains(where: { $0.condition == .fog }) {
                list.append("Sis var mı?")
            }
        }

        // Then the usual questions of this part of the day.
        switch hour {
        case ..<12: list += ["Bugün ne giysem?", "Şemsiye gerekir mi?", "Akşam yağmur var mı?", "Yarın hava nasıl?"]
        case 12..<17: list += ["Akşam yağmur var mı?", "Şemsiye gerekir mi?", "Yarın hava nasıl?", "Yarın ne giysem?"]
        default: list += ["Yarın hava nasıl?", "Yarın ne giysem?", "Yarın yağmur var mı?", "Şemsiye gerekir mi?"]
        }
        // Thursday, Friday: the weekend is near.
        if [5, 6].contains(calendar.component(.weekday, from: now)) { list.append("Hafta sonu hava nasıl?") }
        if (12..<19).contains(hour) { list.append("Gün batımı saat kaçta?") }

        var seen = Set<String>()
        var chosen = list.filter { seen.insert($0).inserted }
        if let lastTopic { chosen.removeAll { parser.parse($0).topic == lastTopic } }
        let tail = lastTopic == .longRange ? [] : [Self.longRangeQuestion]
        return Array(chosen.prefix(max(0, limit - tail.count))) + tail
    }
}
