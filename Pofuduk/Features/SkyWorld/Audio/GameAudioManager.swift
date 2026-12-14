import Foundation
import Observation
import UIKit
import PofudukCore

/// Everything the Sky World says and plays: Pofuduk's Turkish voice (the app's own `SpeechService`, one of its own so
/// the home screen's subtitles stay untouched), the short effects and the haptics. Every sentence he says is also
/// kept as the caption, so the world can be played with the sound off.
@MainActor
@Observable
final class GameAudioManager {
    /// What the voice has reached in `captionLines` (word marking).
    private(set) var track = SubtitleTrack()
    private(set) var captionLines: [String] = []
    /// Goes up with every new caption, also when the words are the same as before (a second "try again").
    private(set) var captionCount = 0

    @ObservationIgnored var isSoundOn: () -> Bool = { true }
    @ObservationIgnored private let makeSpeech: @MainActor () -> SpeechServicing
    @ObservationIgnored private let feedback: WeatherAdventureFeedbackPlaying
    @ObservationIgnored private let isVoiceOverRunning: () -> Bool
    /// The flying games say the way aloud then.
    var usesVoiceOver: Bool { isVoiceOverRunning() }
    @ObservationIgnored private var speech: SpeechServicing?
    @ObservationIgnored private var voice: (identifier: String?, pitch: Float, rate: Float)

    init(makeSpeech: @escaping @MainActor () -> SpeechServicing,
         voice: (identifier: String?, pitch: Float, rate: Float) = (nil, VoiceTone.pofuduk.pitchMultiplier, SpeechService.defaultRate),
         feedback: WeatherAdventureFeedbackPlaying? = nil, isVoiceOverRunning: (() -> Bool)? = nil) {
        self.makeSpeech = makeSpeech
        self.voice = voice
        self.feedback = feedback ?? WeatherAdventureFeedback()
        self.isVoiceOverRunning = isVoiceOverRunning ?? { UIAccessibility.isVoiceOverRunning }
    }

    /// Shows the lines as the caption and says them (silent without sound, without a Turkish voice, or while
    /// VoiceOver reads the screen itself).
    func say(_ lines: [String]) {
        show(lines)
        guard isSoundOn(), !isVoiceOverRunning() else { return }
        let service: SpeechServicing
        if let speech {
            service = speech
        } else {
            // Once: choosing a voice lists every installed one, too slow to do for each line.
            service = makeSpeech()
            service.setVoice(voice.identifier)
            service.setPitch(voice.pitch)
            service.onEvent = { [weak self] event in self?.handle(event) }
            speech = service
        }
        guard service.hasTurkishVoice else { return }
        service.speak(lines, rate: voice.rate)
    }

    /// The caption alone, without the voice.
    func show(_ lines: [String]) {
        speech?.stop()
        captionLines = lines
        captionCount += 1
        track.load(lines)
    }

    func clearCaption() {
        captionLines = []
        track.load([])
    }

    func stopSpeaking() { speech?.stop() }

    /// The world closes: the voice is let go.
    func close() {
        speech?.stop()
        speech = nil
        feedback.close()
    }

    func prepareEffects() { feedback.prepare() }

    func play(_ sound: WeatherAdventureSound) {
        if isSoundOn() { feedback.play(sound) }
    }

    func haptic(_ haptic: WeatherAdventureHaptic) { feedback.haptic(haptic) }

    private func handle(_ event: SpeechEvent) {
        switch event {
        case .started(let i): track.didStart(sentenceAt: i)
        case .willSpeak(let range, let i): track.willSpeak(range, sentenceAt: i)
        case .finished(let i): track.didFinish(sentenceAt: i)
        case .paused: track.didPause()
        case .resumed: track.didResume()
        case .cancelled: track.didStop()
        case .voiceUnavailable: break
        }
    }
}
