import AVFoundation
import UIKit
import PofudukCore

enum WeatherAdventureHaptic: Equatable {
    case collect, shield, damage, success, failure
}

/// Sound effects and haptics of the mini game (a stand-in records them in tests).
@MainActor
protocol WeatherAdventureFeedbackPlaying: AnyObject {
    /// Before a game starts.
    func prepare()
    func play(_ sound: WeatherAdventureSound)
    func haptic(_ haptic: WeatherAdventureHaptic)
    /// The game is closed.
    func close()
}

extension WeatherAdventureFeedbackPlaying {
    func close() {}
}

/// Effects are built in the app (`WeatherAdventureSound`) and played in the ambient category, so they follow the
/// silent switch and leave other audio playing. Haptics use the system generators, which honour the system settings.
@MainActor
final class WeatherAdventureFeedback: WeatherAdventureFeedbackPlaying {
    private var players: [WeatherAdventureSound: AVAudioPlayer] = [:]
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let notice = UINotificationFeedbackGenerator()

    func prepare() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        if players.isEmpty {
            for sound in WeatherAdventureSound.allCases {
                guard let player = try? AVAudioPlayer(data: sound.wavData()) else { continue }
                player.prepareToPlay()
                players[sound] = player
            }
        }
        light.prepare()
        medium.prepare()
    }

    func play(_ sound: WeatherAdventureSound) {
        guard let player = players[sound] else { return }
        // In line behind a voice that is closing the audio session, which would otherwise cut the sound off.
        SpeechService.sessionQueue.async {
            player.currentTime = 0
            player.play()
        }
    }

    /// Hands the audio back, so other apps' sound returns to full volume even if the voice's session was left open
    /// when the effects took over. Off the main thread: closing a session can take a while.
    func close() {
        // First, so a voice that was just stopped leaves the session to the line below.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        DispatchQueue.global(qos: .utility).async {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    func haptic(_ haptic: WeatherAdventureHaptic) {
        switch haptic {
        case .collect: light.impactOccurred(intensity: 0.7)
        case .shield: light.impactOccurred()
        case .damage: medium.impactOccurred()
        case .success: notice.notificationOccurred(.success)
        case .failure: notice.notificationOccurred(.warning)
        }
    }
}
