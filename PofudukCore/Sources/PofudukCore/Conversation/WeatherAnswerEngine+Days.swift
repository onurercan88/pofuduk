import Foundation

/// Several days asked about at once ("Cumaya kadar yağmur var mı?", "Cuma gidip pazar döneceğim, hava nasıl?"): the days
/// are told together, by what is worth knowing on them.
extension WeatherAnswerEngine {
    func days(_ topic: WeatherTopic, _ days: [DayContext]) -> [String] {
        guard days.count > 1 else { return days.first.map { answer(topic, $0) } ?? [] }
        let label = "Bu günlerde", noData = "Bu günler için bu bilgiye ait tahmin verisi yok."
        switch topic {
        case .rain, .rainTiming: return [rain(on: days)]
        case .umbrella:
            let isLikely = days.contains { chance(on: $0) == .likely }, isPossible = days.contains { chance(on: $0) == .possible }
            return [isLikely ? "Evet, şemsiye almanı öneririm." : isPossible ? "Belki lazım olur." : "Şemsiyeye gerek yok gibi görünüyor.", rain(on: days)]
        case .snow: return told(days, "kar", none: "\(label) kar beklenmiyor.") { [.snow, .sleet].contains($0) }
        case .hail: return told(days, "dolu", none: "\(label) dolu görünmüyor.") { $0 == .hail }
        case .thunder: return told(days, "gök gürültülü sağanak", none: "\(label) gök gürültülü sağanak görünmüyor.") { $0 == .thunderstorm }
        case .fog:
            let foggy = days.filter { $0.daily?.condition == .fog || $0.hours.contains { $0.condition == .fog } }
            return [foggy.isEmpty ? "\(label) sis beklenmiyor." : "\(names(foggy)) sis bekleniyor."]
        case .sunny:
            let sunny = days.filter { chance(on: $0) == nil && [.clear, .partlyCloudy].contains($0.daily?.condition) }
            let clear = sunny.filter { $0.daily?.condition == .clear }
            let look = clear.count == sunny.count ? "güneşli" : clear.isEmpty ? "parçalı bulutlu" : "güneşli ya da parçalı bulutlu"
            let sky = sunny.isEmpty ? "\(label) güneşli bir gün görünmüyor."
                : sunny.count == days.count ? "\(label) hava \(look) görünüyor." : "\(names(sunny)) hava \(look) görünüyor."
            return [sky, rain(on: days)]
        case .wind: return [wind(on: days) ?? "Bu günler için rüzgâr tahmini yok."]
        case .uv:
            guard let peak = days.compactMap({ day in day.daily?.uvIndexMax.map { (day, $0) } }).max(by: { $0.1 < $1.1 }) else {
                return [noData]
            }
            return ["En yüksek UV indeksi \(names([peak.0]).lowercasedDay) görünüyor: \(Int(peak.1.rounded()))."
                + (peak.1 >= thresholds.highUVIndex ? " Güneş kremi kullanmanı öneririm." : "")]
        case .humidity: return [noData]
        case .feelsLike: return [feelsLike(on: days) ?? noData]
        case .sun: return [answer(.sun, days[0]).first, answer(.sun, days[days.count - 1]).first].compactMap { $0 }
        case .temperature: return [temperature(on: days) ?? noData]
        case .clothing:
            guard let low = days.compactMap(\.daily?.minTemperature).min() else { return [noData] }
            return [temperature(on: days), "En soğuk saatler için \(ClothingRecommendationEngine(thresholds: thresholds).coreAdvice(low)).", rain(on: days)]
                .compactMap { $0 }
        default:
            var out = [temperature(on: days), rain(on: days)].compactMap { $0 }
            if days.contains(where: { ($0.daily?.maxWindKmh ?? 0) >= thresholds.strongWindKmh }), let wind = wind(on: days) { out.append(wind) }
            return out
        }
    }

    private enum Chance { case likely, possible }

    /// Of today only the hours that are left count, of a part of a day its own.
    private func chance(on day: DayContext) -> Chance? {
        if day.isToday || day.dayPart != nil || day.daily?.precipitationProbability == nil, !day.hours.isEmpty {
            return WeatherSummaryEngine(thresholds: thresholds).precipitationOutlook(in: day.hours).map { $0.isLikely ? .likely : .possible }
        }
        guard let outlook = WeatherSummaryEngine(thresholds: thresholds).tomorrowOutlook(day.daily) else { return nil }
        return outlook.precipitationLikely ? .likely : outlook.precipitationPossible ? .possible : nil
    }

    private func rain(on days: [DayContext]) -> String {
        let likely = days.filter { chance(on: $0) == .likely }, possible = days.filter { chance(on: $0) == .possible }
        if likely.isEmpty, possible.isEmpty { return "Bu günlerde yağış beklenmiyor." }
        if days.count > 2, likely.count == days.count || possible.count == days.count {
            return "Her gün yağış \(likely.isEmpty ? "ihtimali var" : "bekleniyor")."
        }
        if possible.isEmpty { return "\(names(likely)) yağış bekleniyor." }
        if likely.isEmpty { return "\(names(possible)) yağış ihtimali var." }
        return "\(names(likely)) yağış bekleniyor; \(names(possible).lowercasedDay) ihtimal var."
    }

    private func told(_ days: [DayContext], _ noun: String, none: String, _ isIt: (WeatherCondition) -> Bool) -> [String] {
        let found = days.filter { day in
            guard chance(on: day) != nil else { return false }
            return day.daily.map { isIt($0.condition) } == true || day.hours.contains { isIt($0.condition) }
        }
        return found.isEmpty ? [none] : ["\(names(found)) \(noun) ihtimali var."]
    }

    private func temperature(on days: [DayContext]) -> String? {
        let forecasts = days.compactMap(\.daily)
        guard let low = forecasts.map(\.minTemperature).min(), let high = forecasts.map(\.maxTemperature).max() else { return nil }
        let from = TurkishFormatting.temperature(low).replacingOccurrences(of: " derece", with: "")
        return "Bu günlerde \(days[0].place) sıcaklık \(from) ile \(TurkishFormatting.temperature(high)) arasında olacak."
    }

    /// Known by the hour only, so not for the last days.
    private func feelsLike(on days: [DayContext]) -> String? {
        let known = days.filter { $0.hours.contains { $0.feelsLike != nil } }, felt = known.flatMap(\.hours).compactMap(\.feelsLike)
        guard let low = felt.min(), let high = felt.max() else { return nil }
        let from = TurkishFormatting.temperature(low).replacingOccurrences(of: " derece", with: "")
        let when = known.count == days.count ? "Bu günlerde" : names(known)
        return "\(when) \(days[0].place) hissedilen sıcaklık \(from) ile \(TurkishFormatting.temperature(high)) arasında olacak."
    }

    private func wind(on days: [DayContext]) -> String? {
        guard let peak = days.compactMap({ day in day.daily?.maxWindKmh.map { (day, $0) } }).max(by: { $0.1 < $1.1 }) else { return nil }
        return "En kuvvetli rüzgâr \(names([peak.0]).lowercasedDay) görünüyor, saatte \(Int(peak.1.rounded())) kilometreye kadar çıkabilir."
    }

    /// "Bugün, yarın ve Cuma günü"
    private func names(_ days: [DayContext]) -> String {
        let names = days.enumerated().map { $0.offset == 0 ? $0.element.label : $0.element.label.lowercasedDay }
        let last = names[names.count - 1]
        let isNear = days[days.count - 1].dayPart != nil || ["bugün", "yarın"].contains(last.lowercasedDay)
        return (names.count == 1 ? "" : names.dropLast().joined(separator: ", ") + " ve ") + last + (isNear ? "" : " günü")
    }
}

extension String {
    /// "Bugün", "Bu akşam" and "Yarın" in the middle of a sentence; the name of a weekday keeps its capital.
    var lowercasedDay: String {
        hasPrefix("Bugün") || hasPrefix("Bu ") || hasPrefix("Yarın") || hasPrefix("Haftaya") || hasPrefix("Önümüzdeki") ? prefix(1).lowercased() + dropFirst() : self
    }
}
