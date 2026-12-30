import Foundation
import Observation
import PofudukCore

/// "Önümüzdeki Günlerde Hava Nasıl?": loads the analysis for the place shown on the home screen.
@MainActor
@Observable
final class LongRangeViewModel {
    enum State: Equatable {
        case loading
        case loaded(LongRangeAnalysis)
        case failed(String)
    }

    private(set) var state: State = .loading
    var place: () -> Place? = { nil }
    var service: () -> LongRangeForecasting? = { nil }
    /// The regular forecast on the home screen: it already holds the days right after tomorrow. nil when the report is
    /// about another place.
    var snapshot: () -> WeatherSnapshot? = { nil }
    var now: () -> Date = { Date() }

    /// The days after tomorrow: those of the regular forecast (no extra request), then the report's, up to day 16. For
    /// another place there is only the report.
    var nextDays: DayOutlookSeries? {
        guard case .loaded(let analysis) = state else { return nil }
        return DayOutlookEngine().daysAfterTomorrow(in: snapshot(), goingOnWith: analysis.report, now: now())
    }
    /// Set by the home screen, which owns speech and subtitles: it tells the report part by part.
    @ObservationIgnored var onNarrate: (Briefing) -> Void = { _ in }

    /// "Pofuduk anlatsın": nothing is told before there is a report to tell it from.
    func narrate() {
        guard case .loaded(let analysis) = state,
              let briefing = LongRangeNarration(analysis).briefing(theme: .cloudy) else { return }
        onNarrate(briefing)
    }

    func load() async {
        guard let place = place(), let service = service() else {
            state = .failed("Önce bir konum seçmelisin.")
            return
        }
        // Keep what is on screen while refreshing the same place.
        if case .loaded(let shown) = state, shown.placeName == place.displayName {} else { state = .loading }
        do {
            state = .loaded(try await service.analysis(for: place))
        } catch is CancellationError {
            // The sheet was closed.
        } catch let error as LongRangeError {
            state = .failed(error.turkishMessage)
        } catch {
            state = .failed("Analizi hazırlayamadım. Biraz sonra tekrar dene.")
        }
    }

    /// "Delete my data": nothing from before stays on screen.
    func reset() { state = .loading }
}
