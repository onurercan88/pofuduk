import Foundation

/// How what is falling now and the wet period of the forecast are told together, the same in both talks and in the
/// answers: never "it goes on" or "it starts again" about something the forecast does not have.
enum PrecipitationWords {
    enum Change {
        /// The same thing goes on (drizzle and rain count as one).
        case same
        /// Hail, a thunderstorm, heavy or mixed rain now, but only rain in the period: just "yağış" goes on.
        case milder
        /// Something else is coming, told by its name.
        case other
    }

    /// `underWay`: the period includes the current hour. Snow now is then the snow of the whole period, as in
    /// `WeatherSummaryEngine.analyze`.
    static func change(from now: WeatherCondition, to period: PrecipitationOutlook, underWay: Bool) -> Change {
        switch period.kind {
        case .snow: return now == .snow ? .same : .other
        case .thunderstorm: return now == .thunderstorm ? .same : .other
        case .hail: return now == .hail ? .same : .other
        case .sleet: return now == .sleet || (now == .snow && underWay) ? .same : .other
        case .rain:
            switch now {
            case .snow: return underWay ? .same : .other
            case .sleet, .thunderstorm, .hail: return .milder
            case .heavyRain: return period.intensity == .heavy ? .same : .milder
            default: return .same
            }
        }
    }

    /// Something else is only possible in a period under way, which may be just the current hour.
    static func alsoPossible(_ start: String, _ p: PrecipitationOutlook) -> String {
        let chance = p.maxProbability.map { "yüzde \($0) civarında" } ?? "var"
        return p.durationHours <= 1 ? "\(start); \(noun(p.kind)) ihtimali de \(chance)."
            : "\(start). Önümüzdeki saatlerde \(noun(p.kind)) ihtimali \(chance)."
    }

    /// "Hafif bir yağış bekleniyor" right after "dolu var" or "kuvvetli yağmur var", told as going on, sounds wrong.
    static func contradicts(_ intensity: PrecipitationIntensity, now: WeatherCondition) -> Bool {
        (intensity == .light || intensity == .moderate) && WeatherSummaryEngine.strength(of: now) >= 3
    }

    /// "kar yağışı": the voice reads a bare "kar" as "kâr" (profit).
    static func noun(_ kind: PrecipitationKind) -> String {
        switch kind {
        case .rain: return "yağmur"
        case .snow: return "kar yağışı"
        case .sleet: return "karla karışık yağmur"
        case .thunderstorm: return "gök gürültülü sağanak"
        case .hail: return "dolu"
        }
    }

    /// "… bekleniyor"
    static func turning(into kind: PrecipitationKind) -> String {
        switch kind {
        case .rain: return "yağmura dönmesi"
        case .snow: return "kar yağışına dönmesi"
        case .sleet: return "karla karışık yağmura dönmesi"
        case .thunderstorm: return "gök gürültülü sağanağa dönmesi"
        case .hail: return "doluya dönmesi"
        }
    }

    /// "Şu sıralar yağmur var ve yaklaşık 3 saat sürebilir." for a period that is under way or simply goes on.
    /// `lasting`: "yaklaşık 3 saat sürebilir"; nil when nothing is said about how long.
    static func goingOn(_ start: String, _ change: Change, _ kind: PrecipitationKind, lasting: String?) -> [String] {
        switch change {
        case .same: return [start + (lasting.map { " ve \($0)." } ?? ".")]
        case .milder: return [start + (lasting.map { "; yağış \($0)." } ?? ".")]
        case .other: return ["\(start); \(noun(kind)) da bekleniyor."] + (lasting.map { ["Yağış \($0)."] } ?? [])
        }
    }
}
