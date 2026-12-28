import Foundation
import os
import PofudukCore

/// "Gerçekçi ses": Pofuduk's own voice, made on this phone; nothing leaves it.
@MainActor
protocol RealisticVoicing: AnyObject {
    /// False after an error, or when this phone turned out to be too slow; until `retry`.
    var isUsable: Bool { get }
    var onUsableChange: (() -> Void)? { get set }
    /// The model is in memory: a sentence that is late now is late because of the phone.
    var isLoaded: Bool { get }
    /// Loads the model, and the first time renders a sentence nobody hears, so that the first real one comes quickly.
    func prepare()
    /// Gives the memory back; the next sentence loads the model again.
    func release()
    /// The quiz or a game with this voice is on the screen, or was closed. Meanwhile no silence is too long for the model:
    /// nothing waits for it there, so a line after a while would come in the phone's voice. `release` still lets it go.
    func keepLoaded(_ isKept: Bool, for screen: AnyObject)
    /// The user turned the voice on: whatever went wrong before, it gets another chance.
    func retry()
    /// The user turned the voice off: its files go too.
    func remove()
    /// Sentences are rendered one after another. Cancelling the task stops at the next graph.
    func render(_ text: SpokenWordsText, rate: Double) async throws -> VoiceSentence
    /// A sentence was not ready in time (`isTooSlow`), or the player stood still.
    func late(isTooSlow: Bool)
    /// The model was still being loaded when he was to speak, and the phone's voice had to begin. This launch goes on trying;
    /// after `VoiceGuard.slowLaunches` in a row nothing waits any more.
    func startedLate()
    /// Every sentence of a `speak()` came in time, up to its end or until it was stopped.
    func onTime()
    /// Every sentence of a `speak()` was heard to its end.
    func proven()
    /// The app is on the screen, or no longer.
    func appIsActive(_ isActive: Bool)
}

/// The model takes about 200 MB while it is loaded, so it is let go after a while of silence, but not while the quiz or a
/// game is open (`keepLoaded`), and when the app leaves the screen.
@MainActor
final class RealisticVoice: RealisticVoicing {
    var onUsableChange: (() -> Void)?
    private static let log = Logger(subsystem: "com.pofuduk.app", category: "voice")
    private let worker: VoiceWorker
    private let guardFile: VoiceGuardFile
    private let idleTime: Duration
    private var health = VoiceHealth()
    private var isWarm = false
    private var warmUp: Stopper?
    /// `prepare()` came while work was going on that nobody wants any more; it is made up for afterwards.
    private var isPrepareWanted = false
    private var rendering = 0
    private var idle: Task<Void, Never>?
    /// The voices of the open quiz and games (`keepLoaded`). Weak: one that is gone keeps nothing loaded.
    private let screens = NSHashTable<AnyObject>.weakObjects()

    /// - Parameters:
    ///   - folder: for files that can be made again; a folder of its own.
    ///   - version: the model's prepared weights belong to one version of the app.
    ///   - open: loads the model; its argument is the folder for those weights.
    init(folder: URL, version: String, idleTime: Duration = .seconds(90),
         open: @escaping @Sendable (URL) throws -> VoiceSynthesizer) {
        self.idleTime = idleTime
        guardFile = VoiceGuardFile(folder.appendingPathComponent("guard"))
        worker = VoiceWorker(packed: folder.appendingPathComponent("packed"), version: version, guardFile: guardFile, open: open)
    }

    var isUsable: Bool { health.isUsable && guardFile.isUsable }
    var isLoaded: Bool { worker.isLoaded }

    func prepare() {
        guard isUsable else { return }
        guard rendering == 0, warmUp?.isStopped != true else {
            isPrepareWanted = true
            return
        }
        guard warmUp == nil else { return }
        idle?.cancel()
        let stopper = Stopper()
        warmUp = stopper
        Task {
            do {
                try await worker.run { try $0.load(stopper) }
                while !isWarm {
                    let seconds = try await worker.run { try $0.warmUp(stopper) }
                    let measureAgain = changing { () -> Bool in
                        let before = health.isUsable
                        let again = health.warmedUp(seconds: seconds)
                        if before, !health.isUsable { guardFile.change { $0.tooSlow() } }
                        return again
                    }
                    isWarm = !measureAgain
                }
            } catch {
                giveUp(after: error)
            }
            warmUp = nil
            unloadLater()
            prepareIfWanted()
        }
    }

    private func prepareIfWanted() {
        guard isPrepareWanted, rendering == 0, warmUp == nil else { return }
        isPrepareWanted = false
        prepare()
    }

    func release() {
        isPrepareWanted = false
        warmUp?.stop()
        idle?.cancel()
        worker.start {
            $0.unload()
            $0.forget()
        }
    }

    func keepLoaded(_ isKept: Bool, for screen: AnyObject) {
        if isKept {
            screens.add(screen)
        } else if screens.contains(screen) {
            screens.remove(screen)
            unloadLater()   // the while of silence begins now
        }
    }

    func retry() {
        changing {
            health.reset()
            guardFile.change { $0.reset() }
        }
    }

    func remove() {
        release()
        worker.start { $0.removeFiles() }
    }

    func render(_ text: SpokenWordsText, rate: Double) async throws -> VoiceSentence {
        warmUp?.stop()   // the real sentence does not wait for the one nobody hears
        idle?.cancel()
        rendering += 1
        defer {
            rendering -= 1
            unloadLater()
            prepareIfWanted()
        }
        let stopper = Stopper()
        do {
            let sentence = try await withTaskCancellationHandler {
                try await worker.run { try $0.sentence(text, rate: rate, stopper) }
            } onCancel: {
                stopper.stop()
            }
            isWarm = true
            return sentence
        } catch {
            giveUp(after: error)
            throw error
        }
    }

    func late(isTooSlow: Bool) {
        Self.log.info("Realistic voice late")
        changing {
            health.late()
            if isTooSlow { guardFile.change { $0.tooSlow() } }
        }
    }

    func startedLate() { changing { guardFile.change { $0.tooSlow() } } }

    func onTime() {
        health.onTime()
        guardFile.change { $0.inTime() }
    }

    func proven() {
        guardFile.change { $0.proven() }
    }

    func appIsActive(_ isActive: Bool) { guardFile.appIsActive(isActive) }

    /// The finished sentences stay: they are small, and a repeated one then starts at once.
    private func unloadLater() {
        idle?.cancel()
        idle = Task { [weak self, idleTime] in
            while true {
                try? await Task.sleep(for: idleTime)
                guard !Task.isCancelled, let self, self.rendering == 0, self.warmUp == nil else { return }
                guard self.screens.allObjects.isEmpty else { continue }
                self.worker.start { $0.unload() }
                return
            }
        }
    }

    /// Never the text, only what kind of error it was.
    private func giveUp(after error: Error) {
        switch error as? VoiceError {
        case .cancelled?: return
        case .tooLong?, .unsupportedText?: Self.log.info("Realistic voice: sentence skipped")
        default:
            Self.log.error("Realistic voice off: \(String(describing: type(of: error)), privacy: .public)")
            changing { health.failed() }
            worker.start { $0.unload() }
        }
    }

    @discardableResult
    private func changing<T>(_ change: () -> T) -> T {
        let before = isUsable
        let result = change()
        if isUsable != before { onUsableChange?() }
        return result
    }
}

/// Tells work that has already begun that nobody needs it any more.
final class Stopper: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var isStopped: Bool { lock.withLock { stopped } }
    func stop() { lock.withLock { stopped = true } }
}

/// Owns the model. Everything in it happens on one queue of its own: loading and rendering take long, and the model is for one
/// thread at a time.
private final class VoiceWorker: @unchecked Sendable {
    /// Bytes that must be free, twice what the weights take.
    private static let roomForWeights = 64_000_000
    private let queue = DispatchQueue(label: "com.pofuduk.app.voice", qos: .userInitiated)
    private let packed: URL
    private let version: String
    private let guardFile: VoiceGuardFile
    private let open: @Sendable (URL) throws -> VoiceSynthesizer
    private var synthesizer: VoiceSynthesizer? { didSet { lock.withLock { loaded = synthesizer != nil } } }
    private var cache = VoiceCache()
    private var areWeightsSuspect: Bool
    private let lock = NSLock()
    private var loaded = false

    init(packed: URL, version: String, guardFile: VoiceGuardFile, open: @escaping @Sendable (URL) throws -> VoiceSynthesizer) {
        self.packed = packed
        self.version = version
        self.guardFile = guardFile
        self.open = open
        areWeightsSuspect = guardFile.crashed
    }

    /// Any thread.
    var isLoaded: Bool { lock.withLock { loaded } }

    func start(_ work: @escaping @Sendable (VoiceWorker) -> Void) {
        queue.async { work(self) }
    }

    func run<T: Sendable>(_ work: @escaping @Sendable (VoiceWorker) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Result { try work(self) }) }
        }
    }

    // On the queue

    func load(_ stopper: Stopper) throws {
        if stopper.isStopped { throw VoiceError.cancelled }
        _ = try opened()
    }

    /// - Returns: seconds, without loading.
    func warmUp(_ stopper: Stopper) throws -> Double {
        if stopper.isStopped { throw VoiceError.cancelled }   // let go meanwhile: it must not be loaded again
        let voice = try opened()
        let started = DispatchTime.now().uptimeNanoseconds
        _ = try guarded {
            try voice.sentence(SpokenWords.spoken(VoiceSynthesizer.warmUpText), rate: 1, isCancelled: { stopper.isStopped })
        }
        return Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9
    }

    func sentence(_ text: SpokenWordsText, rate: Double, _ stopper: Stopper) throws -> VoiceSentence {
        if stopper.isStopped { throw VoiceError.cancelled }   // before loading the model for nothing
        if let known = cache.sentence(text.subtitle, rate: rate) { return known }
        let voice = try opened()
        let sentence = try guarded { try voice.sentence(text, rate: rate, isCancelled: { stopper.isStopped }) }
        cache.store(sentence, subtitle: text.subtitle, rate: rate)
        return sentence
    }

    func unload() { synthesizer = nil }

    /// The finished sentences, too.
    func forget() { cache.clear() }

    func removeFiles() { try? FileManager.default.removeItem(at: packed) }

    private func opened() throws -> VoiceSynthesizer {
        if let synthesizer { return synthesizer }
        return try guarded {
            let files = FileManager.default
            let own = packed.appendingPathComponent(version)
            // The app died while the voice was working: the prepared weights may be the reason, so they are made again.
            if areWeightsSuspect { try? files.removeItem(at: packed) }
            areWeightsSuspect = false
            for old in (try? files.contentsOfDirectory(at: packed, includingPropertiesForKeys: nil)) ?? []
            where old.lastPathComponent != version {
                try? files.removeItem(at: old)
            }
            try files.createDirectory(at: own, withIntermediateDirectories: true)
            // LiteRT ends the whole app when the disk fills up while it writes the weights.
            if let free = try? own.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
               free < Self.roomForWeights { throw CocoaError(.fileWriteOutOfSpace) }
            let voice = try open(own)
            synthesizer = voice
            return voice
        }
    }

    /// An error in native code cannot be caught: the file says "busy" while it runs, for the next launch to find.
    private func guarded<T>(_ work: () throws -> T) rethrows -> T {
        guardFile.working(true)
        defer { guardFile.working(false) }
        return try work()
    }
}

/// `VoiceGuard` in its file, for any thread. Closing the app from the app switcher is no crash, so work that goes on while the
/// app is not active does not count as busy.
final class VoiceGuardFile: @unchecked Sendable {
    private let file: URL
    private let lock = NSLock()
    private var state: VoiceGuard
    private var written: String?
    private var isWorking = false
    private var isActive = true
    /// The launch before this one ended in the middle of the voice's work.
    let crashed: Bool

    init(_ file: URL) {
        self.file = file
        written = try? String(contentsOf: file, encoding: .utf8)
        state = VoiceGuard(stored: written, lastExitWasCrash: nil)
        crashed = state.hasCrashed
    }

    var isUsable: Bool { lock.withLock { state.isUsable } }

    func change(_ change: (inout VoiceGuard) -> Void) {
        lock.withLock {
            change(&state)
            save()
        }
    }

    func working(_ isWorking: Bool) {
        lock.withLock {
            self.isWorking = isWorking
            save()
        }
    }

    func appIsActive(_ isActive: Bool) {
        lock.withLock {
            self.isActive = isActive
            save()
        }
    }

    private func save() {
        if isWorking && isActive { state.begin() } else { state.end() }
        guard state.stored != written else { return }
        if written == nil {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        written = state.stored
        try? Data(state.stored.utf8).write(to: file, options: .atomic)
    }
}
