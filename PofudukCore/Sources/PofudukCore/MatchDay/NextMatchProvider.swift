import Foundation

/// Why the next match could not be had. The weather has its own `WeatherError`.
public enum MatchDayError: Error, Equatable, Sendable {
    case network
    /// The fixtures service has no data yet, is asked too often or fails for the moment.
    case notReady
    /// The service does not know this club (its club list is older than the app's).
    case unknownClub
    case invalidResponse

    /// Short Turkish explanation for the user.
    public var turkishExplanation: String {
        switch self {
        case .network: return "Maç bilgisine ulaşamadım. İnternet bağlantını kontrol edebilirsin."
        case .notReady: return "Maç bilgisi şu an hazır değil, biraz sonra tekrar deneyelim."
        case .unknownClub: return "Bu takımın maçlarını henüz takip edemiyorum."
        case .invalidResponse: return "Maç bilgisi servisinden anlaşılır bir yanıt alamadım."
        }
    }
}

public protocol NextMatchProvider: Sendable {
    /// Throws `MatchDayError`.
    func nextMatch(clubId: String) async throws -> NextMatchResponse
}

/// `GET /next?club=<id>` of the owner-run fixtures Worker (tools/match-fixtures-worker). Only the club's id is sent.
public struct WorkerNextMatchProvider: NextMatchProvider {
    private let http: HTTPClient
    private let baseURL: URL

    /// `baseURL`: the Worker's address without a path, e.g. "https://fixtures.example.workers.dev".
    public init(http: HTTPClient, baseURL: URL) {
        self.http = http
        self.baseURL = baseURL
    }

    /// The Worker answers this exact query only: one `club`, nothing else.
    func url(clubId: String) -> URL {
        var c = URLComponents(url: baseURL.appendingPathComponent("next"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "club", value: clubId)]
        return c.url!
    }

    public func nextMatch(clubId: String) async throws -> NextMatchResponse {
        let response: HTTPResponse
        do {
            response = try await http.get(url(clubId: clubId))
        } catch {
            // The app's HTTP client reports a cancelled request as a network failure.
            try Task.checkCancellation()
            throw error is CancellationError ? error : MatchDayError.network
        }
        switch response.statusCode {
        case 200: break
        case 400: throw MatchDayError.unknownClub
        case 429, 500...599: throw MatchDayError.notReady
        default: throw MatchDayError.invalidResponse
        }
        // An answer about another club would put the wrong stadium on the screen.
        guard let answer = try? NextMatchResponse.decode(from: response.data), answer.club == clubId else {
            throw MatchDayError.invalidResponse
        }
        return answer
    }
}
