import Foundation
import PofudukCore

/// Fetches the forecast for the place a question refers to and builds the spoken answer.
@MainActor
final class WeatherQueryService {
    private let container: DependencyContainer
    private let engine = WeatherAnswerEngine()

    init(container: DependencyContainer) {
        self.container = container
    }

    func answer(_ query: ResolvedQuery, currentPlace: Place?, demoScenario: MockWeatherData.Scenario?) async -> Briefing {
        // A greeting, thanks or a question that is not about the weather needs no forecast (and no network).
        if let reply = engine.smallTalk(for: query) { return reply }
        if query.topic == .travel {
            return await travelAnswer(query, currentPlace: currentPlace, demoScenario: demoScenario)
        }
        if query.topic == .longRange {
            return await longRangeAnswer(query, currentPlace: currentPlace, demoScenario: demoScenario)
        }
        guard let place = query.namedPlace ?? query.province?.place ?? currentPlace else {
            return Briefing(sentences: ["Önce bir konum seçmen gerekiyor.", "İstersen sorunda bir il adı da söyleyebilirsin."],
                            restingMood: .idle, theme: .cloudy)
        }
        let repository = container.weatherRepository(demoScenario: demoScenario)
        do {
            let snapshot = try await repository.snapshot(for: place, forceRefresh: false)
            // "Kar ne zaman yağacak?": the coming days are looked up in the long-range report too. Its failure (or a
            // place it does not cover) never fails the answer; it then speaks from the regular forecast alone.
            var longRange: [OutlookDay]?
            if engine.needsLongRange(for: query, snapshot: snapshot, now: container.now()) {
                longRange = await longRangeDays(for: place, demoScenario: demoScenario)
            }
            var briefing = engine.answer(query, snapshot: snapshot, now: container.now(), longRange: longRange)
            if snapshot.source == .demo {
                briefing.sentences.append("Bu cevap örnek verilere dayanıyor.")
            }
            return briefing
        } catch {
            let reason = (error as? WeatherError)?.turkishExplanation ?? WeatherError.network.turkishExplanation
            return container.personality.unavailableBriefing(reason: reason)
        }
    }

    /// A name from the question that no offline list knows ("Kadıköy'de hava nasıl?"): the place Apple's geocoding
    /// finds under it, only when it really is that place (`PlaceMention`); nil when there is none. `exactly`: for a
    /// word that may be no name at all, only a place called just that counts.
    func findPlace(named mention: String, exactly: Bool) async -> Place? {
        let results = await container.searchPlaces(mention)
        return PlaceMention.firstMatch(for: mention, in: results, exactly: exactly)
    }

    /// What is said when no place was found under the name.
    func placeNotFound(_ mention: String) -> Briefing { engine.placeNotFound(mention) }

    /// The long-range days of a place, or nil when it has none (outside its coverage, or any failure).
    private func longRangeDays(for place: Place, demoScenario: MockWeatherData.Scenario?) async -> [OutlookDay]? {
        let service = container.longRangeService(demo: demoScenario != nil, snowy: demoScenario == .snowy)
        guard let analysis = try? await service.analysis(for: place) else { return nil }
        let days = analysis.outlookDays
        return days.isEmpty ? nil : days
    }

    /// "Detaylı hava analizini anlat." → the long-range report of the named or current place, told in parts.
    private func longRangeAnswer(_ query: ResolvedQuery, currentPlace: Place?,
                                 demoScenario: MockWeatherData.Scenario?) async -> Briefing {
        guard let place = query.namedPlace ?? query.province?.place ?? currentPlace else {
            return Briefing(sentences: ["Önce bir konum seçmen gerekiyor.", "İstersen sorunda bir il adı da söyleyebilirsin."],
                            restingMood: .idle, theme: .cloudy)
        }
        let failure = "Analizi hazırlayamadım. Biraz sonra tekrar dene."
        do {
            let analysis = try await container.longRangeService(demo: demoScenario != nil, snowy: demoScenario == .snowy)
                .analysis(for: place)
            return LongRangeNarration(analysis).briefing(theme: .cloudy)
                ?? container.personality.unavailableBriefing(reason: failure)
        } catch {
            return container.personality.unavailableBriefing(reason: (error as? LongRangeError)?.turkishMessage ?? failure)
        }
    }

    /// "Yarın Bursa'ya gideceğim. Hava nasıl?" → destination forecast compared with the current place.
    private func travelAnswer(_ query: ResolvedQuery, currentPlace: Place?, demoScenario: MockWeatherData.Scenario?) async -> Briefing {
        guard let destination = query.namedPlace ?? query.province?.place else {
            return Briefing(sentences: ["Nereye gideceğini anlayamadım.",
                                        "Örneğin \"Yarın Bursa'ya gideceğim\" diyebilir ya da Seyahat Hava Durumu ekranından ilçe arayabilirsin."],
                            restingMood: .thinking, theme: .cloudy)
        }
        let result = await TravelWeatherService(container: container)
            .summary(destination: destination, reference: query.tripDate(now: container.now(), timeZone: destination.timeZone),
                     origin: currentPlace, demoScenario: demoScenario)
        switch result {
        case .success(let summary): return summary.briefing
        case .failure(let error): return container.personality.unavailableBriefing(reason: error.turkishExplanation)
        }
    }
}
