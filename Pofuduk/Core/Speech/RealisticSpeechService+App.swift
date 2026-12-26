import AVFoundation
import PofudukCore
import UIKit

/// The model files in the app.
struct VoiceFiles: Sendable {
    let folder: URL

    static var bundled: VoiceFiles? {
        guard let folder = Bundle.main.url(forResource: "Voice", withExtension: nil),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(stepTable).path) else { return nil }
        return VoiceFiles(folder: folder)
    }

    private static let stepTable = "ema_step_table.bin"

    /// - Parameter packed: see `LiteRTVoiceGraphs`.
    func open(packed: URL) throws -> VoiceSynthesizer {
        guard let table = VoiceStepTable(data: try Data(contentsOf: folder.appendingPathComponent(Self.stepTable))) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let graphs = try LiteRTVoiceGraphs(folder: folder, packed: packed, threads: min(4, ProcessInfo.processInfo.activeProcessorCount))
        return VoiceSynthesizer(graphs: graphs, table: table)
    }
}

extension RealisticVoice {
    convenience init(files: VoiceFiles, folder: URL) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        self.init(folder: folder, version: version) { try files.open(packed: $0) }
    }
}

extension RealisticSpeechService {
    /// nil when the model files are not in the app.
    static func make() -> RealisticSpeechService? {
        guard let files = VoiceFiles.bundled else { return nil }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let voice = RealisticVoice(files: files, folder: caches.appendingPathComponent("Voice"))
        let system = SpeechService()
        let service = RealisticSpeechService(system: system, voice: voice, player: VoicePlayer(), session: SharedSpokenSession(),
                                             isAppInBackground: { UIApplication.shared.applicationState == .background })
        system.recordedEffect = { [weak service] in service?.recording(of: $0).map { files.folder.appendingPathComponent($0) } }
        service.followApp(voice)
        return service
    }

    /// Speaks only: memory and crashes are looked after by the object that made it.
    func forGame() -> RealisticSpeechService {
        let service = forGame(system: SpeechService(), player: VoicePlayer())
        service.followSound()
        return service
    }

    private func followApp(_ voice: RealisticVoice) {
        followSound()
        observe(UIApplication.didReceiveMemoryWarningNotification) { service, _ in service.memoryIsLow() }
        observe(UIApplication.willResignActiveNotification) { [weak voice] _, _ in voice?.appIsActive(false) }
        observe(UIApplication.didBecomeActiveNotification) { [weak voice] _, _ in voice?.appIsActive(true) }
    }

    private func followSound() {
        observe(UIApplication.didEnterBackgroundNotification) { service, _ in service.appEnteredBackground() }
        observe(AVAudioSession.interruptionNotification) { service, info in
            guard let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            service.soundWasInterrupted()
        }
        observe(AVAudioSession.routeChangeNotification) { service, info in
            guard let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            service.soundWasInterrupted()
        }
    }

    private func observe(_ name: Notification.Name, _ react: @escaping @MainActor (RealisticSpeechService, [AnyHashable: Any]) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo ?? [:]
            MainActor.assumeIsolated {
                if let self { react(self, info) }
            }
        })
    }
}

/// `AVAudioPlayer` for one sentence at a time.
@MainActor
final class VoicePlayer: NSObject, VoicePlaying {
    private var player: AVAudioPlayer?
    private(set) var isFinished = false

    var position: Int { player.map { Int($0.currentTime * Double(VoicePlayback.playbackRate)) } ?? 0 }

    func play(_ sentence: VoiceSentence) -> Bool {
        stop()
        guard let player = try? AVAudioPlayer(data: VoicePlayback.wavData(sentence.samples)) else { return false }
        player.delegate = self
        self.player = player
        return player.play()
    }

    func pause() { player?.pause() }

    func resume() -> Bool { isFinished || player?.play() == true }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        isFinished = false
    }
}

extension VoicePlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in   // keeps `player` alive, so that a new one cannot be mistaken for it
            if self.player === player { self.isFinished = true }
        }
    }
}

@MainActor
final class SharedSpokenSession: SpokenSession {
    func claim(for owner: AnyObject) { SpeechService.sessionOwner = owner }

    func open() async {
        await withCheckedContinuation { (opened: CheckedContinuation<Void, Never>) in
            SpeechService.sessionQueue.async {
                SpeechService.openSpokenSession()
                opened.resume()
            }
        }
    }

    func close(for owner: AnyObject) {
        if SpeechService.sessionOwner === owner { SpeechService.closeSpokenSession() }
    }
}
