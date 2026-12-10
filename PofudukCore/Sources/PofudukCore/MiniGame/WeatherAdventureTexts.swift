import Foundation

/// Everything the game says. Spoken arrays are exactly what is on screen.
public enum WeatherAdventureTexts {
    public static let title = "Pofuduk'un Hava Macerası"
    public static let invitation = ["Hey! Biraz eğlenmeye ne dersin?", "Benimle mini bir oyun oynamak ister misin?"]
    public static let acceptButton = "Hadi oynayalım!"
    public static let declineButton = "Şimdi değil."
    public static let declined = ["Peki! Ben burada seni bekliyorum.", "Ama sonra oynayacağız, söz mü?"]
    /// The answer to "yes" and the start screen's message in one go (a second "Harika!" is left out).
    public static let ready = ["Harika! Hazır ol, gökyüzünde bizi biraz macera bekliyor!",
                               "Hazır mısın? Yıldırımlardan kaçıp yıldızları toplamaya gidiyoruz!"]
    public struct Rule: Equatable, Sendable {
        public let symbol: String
        public let text: String
    }
    public static let rules = [
        Rule(symbol: "hand.draw.fill", text: "Parmağınla sağa sola sürükle."),
        Rule(symbol: "bolt.fill", text: "Yıldırım, dolu ve buzdan kaç."),
        Rule(symbol: "star.fill", text: "Yıldız topla."),
        Rule(symbol: "umbrella.fill", text: "Şemsiye kalkanını kullan."),
        Rule(symbol: "heart.fill", text: "Üç canını koru.")
    ]
    public static let startButton = "Başla"
    public static let go = "BAŞLA!"
    public static let resumeGo = "DEVAM!"
    public static let pauseTitle = "Biraz dinlenelim mi?"
    public static let resumeButton = "Devam Et"
    public static let quitButton = "Oyundan Çık"
    public static let gameOver = ["Ahh! Bu kez fırtına beni yakaladı.", "Bir daha deneyelim mi?"]
    public static let victory = ["Başardık! Gökyüzünü birlikte fethettik.", "Harika oynadın!"]
    public static let playAgainButton = "Tekrar Oyna"
    public static let homeButton = "Ana Ekrana Dön"
    public static let newRecord = "Yeni rekor!"

    public static func resultMessage(_ outcome: WeatherAdventureOutcome) -> [String] {
        outcome == .victory ? victory : gameOver
    }

    public static func laneName(_ lane: Int) -> String {
        switch lane {
        case 0: return "sol şerit"
        case 1: return "orta şerit"
        default: return "sağ şerit"
        }
    }

    /// What VoiceOver says when something happens; nil for events that need no words.
    public static func announcement(_ event: WeatherAdventureEvent) -> String? {
        switch event {
        case .countdown(let label): return label
        case .started: return nil
        case .lightningWarning(let lane, _): return "Yıldırım: \(laneName(lane))"
        case .windWarning(let direction): return direction < 0 ? "Rüzgâr sola itecek" : "Rüzgâr sağa itecek"
        case .shieldGained: return "Şemsiye kalkanı alındı"
        case .shieldUsed: return "Kalkan seni korudu"
        case .damaged(let lives, _): return lives > 0 ? "Çarptın! \(lives) can kaldı" : "Çarptın!"
        case .windPushed, .collected, .finished: return nil
        }
    }
}
