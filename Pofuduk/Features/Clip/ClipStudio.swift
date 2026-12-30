import Foundation
import Observation
import PofudukCore

/// "Pofuduk'tan Video Gönder", from the forecast to the finished file (Android `ClipStudio.kt`).
@MainActor
@Observable
final class ClipStudio {
    typealias Make = @MainActor (WeatherClip, _ onProgress: @escaping @MainActor (Double) -> Void) async throws -> URL

    private(set) var recipient = ClipRecipient.everyone
    /// Whom he greets by name and who sends his regards, as typed. Gone with the screen, never saved.
    var receiver = "" { didSet { if receiver != oldValue { rewrite() } } }
    var sender = "" { didSet { if sender != oldValue { rewrite() } } }
    private(set) var isFetching = false
    /// What he is going to say; nil until the forecast is there.
    private(set) var clip: WeatherClip?
    /// 0...1 while the video is being made.
    private(set) var progress: Double?
    private(set) var file: URL?
    /// What went wrong, in words for the user.
    private(set) var problem: String?

    @ObservationIgnored private let voice: RealisticVoicing
    @ObservationIgnored private let forecast: ClipForecast
    @ObservationIgnored private let make: Make
    @ObservationIgnored private let clear: @MainActor () -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let engine = WeatherClipEngine()
    /// Whether the voice is needed after a clip: false while "Gerçekçi ses" is off.
    @ObservationIgnored var keepsVoice: () -> Bool = { true }
    @ObservationIgnored private var home: WeatherSnapshot?
    @ObservationIgnored private var told: WeatherSnapshot?
    @ObservationIgnored private var job: Task<Void, Never>?

    init(voice: RealisticVoicing, forecast: ClipForecast, now: @escaping () -> Date, make: @escaping Make, clear: @escaping @MainActor () -> Void) {
        self.voice = voice
        self.forecast = forecast
        self.now = now
        self.make = make
        self.clear = clear
    }

    convenience init(voice: RealisticVoicing, forecast: ClipForecast, now: @escaping () -> Date, maker: ClipMaker) {
        self.init(voice: voice, forecast: forecast, now: now, make: { try await maker.make($0, onProgress: $1) }, clear: { maker.clear() })
    }

    /// False on a phone that turned out to be too slow for the voice, or where it does not work.
    var isAvailable: Bool { voice.isUsable }

    var receiverCheck: ClipName.Check { ClipName.check(recipient.takesName ? receiver : "") }
    var senderCheck: ClipName.Check { ClipName.check(sender) }

    func open(home: WeatherSnapshot) {
        close()
        self.home = home
        fetch()
    }

    func fetch() {
        guard let home else { return }
        isFetching = true
        told = nil
        clip = nil
        problem = nil
        start { [weak self, forecast, now] in
            let snapshot = try await forecast.snapshot(for: home, now: now())
            try Task.checkCancellation()
            guard let self else { return }
            isFetching = false
            told = snapshot
            write()
            if clip == nil { problem = WeatherClipTexts.noForecast }
        }
    }

    /// The screen may have been open for long: by now the forecast can be old, and "yarın" another day.
    /// True when the text is being written anew.
    @discardableResult
    func renewIfOld() -> Bool {
        guard let told, file == nil, progress == nil else { return false }
        if !told.isStale(at: now()), engine.clip(of: told, for: recipient, now: now())?.date == clip?.date { return false }
        fetch()
        return true
    }

    func choose(_ recipient: ClipRecipient) {
        self.recipient = recipient
        rewrite()
    }

    private func rewrite() {
        problem = nil
        write()
    }

    /// The words follow the choice and the names; a name that he refuses is not in them.
    private func write() {
        clip = told.flatMap {
            engine.clip(of: $0, for: recipient, now: now(), receiver: receiverCheck.name, sender: senderCheck.name)
        }
    }

    /// Makes nothing while a name is refused.
    func makeVideo() {
        guard receiverCheck.refusal == nil, senderCheck.refusal == nil else { return }
        guard let clip, progress == nil, !renewIfOld() else { return }
        progress = 0
        file = nil
        problem = nil
        start { [weak self, make, voice, keepsVoice] in
            defer { if !keepsVoice() { voice.remove() } }
            let made = try await make(clip) { done in
                if !Task.isCancelled { self?.progress = done }
            }
            try Task.checkCancellation()
            self?.progress = nil
            self?.file = made
        }
    }

    /// Back to the choice of whom to greet.
    func again() {
        file = nil
        problem = nil
        renewIfOld()
    }

    func cancel(problem: String? = nil) {
        job?.cancel()
        progress = nil
        isFetching = false
        self.problem = problem
    }

    /// Without a screen the phone would soon stop the work, and it may not draw.
    func appLeftScreen() {
        if progress != nil { cancel(problem: WeatherClipTexts.interrupted) }
    }

    func close() {
        cancel()
        recipient = .everyone
        home = nil
        told = nil
        receiver = ""
        sender = ""
        clip = nil
        file = nil
    }

    /// "Verilerimi sil".
    func erase() {
        close()
        clear()
    }

    /// One thing at a time: the one before has stopped before the next one begins.
    private func start(_ work: @escaping @MainActor () async throws -> Void) {
        let before = job
        before?.cancel()
        job = Task { [weak self] in
            await before?.value
            guard !Task.isCancelled else { return }
            do {
                try await work()
            } catch {
                guard !Task.isCancelled, let self else { return }
                isFetching = false
                progress = nil
                problem = clip == nil ? WeatherClipTexts.noForecast : WeatherClipTexts.failed
            }
        }
    }
}
