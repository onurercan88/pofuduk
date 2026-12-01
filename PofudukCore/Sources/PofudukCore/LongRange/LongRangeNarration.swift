import Foundation

/// The long-range report as Pofuduk tells it: parts of a few sentences, each opening with its own title, in the
/// order the listener hears them. Only sentences of the report itself, so nothing is said that the data doesn't
/// contain (the report already states that wind, humidity, pressure and snow are missing).
public struct LongRangeNarration: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var kind: LongRangeSummary.Section.Kind
        /// Spoken as the first sentence of the part.
        public var title: String
        /// The title first, then the sentences of the report section.
        public var sentences: [String]
    }

    public var parts: [Part]

    /// General outlook, first three days (temperature, rain, snow), days 4–7, the long-range trend, wind, pressure and
    /// humidity, how uncertain the forecast is, advice. The source section stays on the screen: reading
    /// attributions out adds nothing. A part only exists when the report has that section.
    private static let order: [(kind: LongRangeSummary.Section.Kind, title: String)] = [
        (.overview, "Genel hava görünümü."),
        (.firstDays, "İlk üç gün."),
        (.midRange, "Dördüncü günden yedinci güne kadar."),
        (.longRange, "Uzun vadeli hava eğilimi."),
        (.wind, "Rüzgâr."),
        (.atmosphere, "Önemli atmosferik değişimler."),
        (.reliability, "Tahminin belirsizliği."),
        (.advice, "Sana öneriler."),
    ]

    public init(_ analysis: LongRangeAnalysis) {
        var parts = Self.order.compactMap { entry -> Part? in
            guard let section = analysis.summary.section(entry.kind) else { return nil }
            return Part(kind: entry.kind, title: entry.title, sentences: [entry.title] + section.sentences)
        }
        // Sample data must be said to be sample data, as on the screen.
        if analysis.isDemo, !parts.isEmpty {
            parts[0].sentences.insert(LongRangeForecastService.demoNotice, at: 0)
        }
        self.parts = parts
    }

    /// The first part, carrying the others as follow-ups; nil if the report has nothing to tell.
    public func briefing(theme: WeatherTheme) -> Briefing? {
        let briefings = parts.map { Briefing(sentences: $0.sentences, restingMood: .idle, theme: theme) }
        guard var first = briefings.first else { return nil }
        first.followUps = Array(briefings.dropFirst())
        return first
    }
}
