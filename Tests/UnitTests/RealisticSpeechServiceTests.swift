import AVFoundation
import XCTest
import PofudukCore
@testable import Pofuduk

/// "Gerçekçi ses" without the model and without sound: who speaks, from which sentence, and what the home screen hears of it.
/// The tests move the clock themselves.
@MainActor
final class RealisticSpeechServiceTests: XCTestCase {
    private final class Voice: RealisticVoicing {
        var isUsable = true
        var onUsableChange: (() -> Void)?
        var isLoaded = true
        /// What rendering a sentence ends in; it waits until its sentence is here.
        var results: [String: Result<VoiceSentence, Error>] = [:]
        private(set) var asked: [String] = []
        private(set) var cancelled = 0
        private(set) var calls: [String] = []
        func prepare() { calls.append("prepare") }
        func release() { calls.append("release") }
        private(set) var keepers: [ObjectIdentifier] = []
        func keepLoaded(_ isKept: Bool, for screen: AnyObject) {
            let id = ObjectIdentifier(screen)
            keepers.removeAll { $0 == id }
            if isKept { keepers.append(id) }
        }
        func retry() { calls.append("retry") }
        func remove() { calls.append("remove") }
        func late(isTooSlow: Bool) { calls.append(isTooSlow ? "too slow" : "late") }
        func startedLate() { calls.append("started late") }
        func onTime() { calls.append("onTime") }
        func proven() { calls.append("proven") }
        func appIsActive(_ isActive: Bool) {}
        func render(_ text: SpokenWordsText, rate: Double) async throws -> VoiceSentence {
            asked.append(text.subtitle)
            while true {
                if Task.isCancelled { cancelled += 1; throw VoiceError.cancelled }
                if let result = results[text.subtitle] { return try result.get() }
                try? await Task.sleep(for: .milliseconds(1))
            }
        }
    }

    private final class Player: VoicePlaying {
        var position = 0
        var isFinished = false
        var starts = true
        private(set) var calls: [String] = []
        func play(_ sentence: VoiceSentence) -> Bool {
            calls.append("play")
            position = 0
            isFinished = false
            return starts
        }
        func pause() { calls.append("pause") }
        func resume() -> Bool { calls.append("resume"); return starts }
        func stop() { calls.append("stop") }
    }

    private final class Session: SpokenSession {
        private(set) var calls: [String] = []
        private weak var owner: AnyObject?
        func claim(for owner: AnyObject) { self.owner = owner; calls.append("claim") }
        func open() async { calls.append("open") }
        func close(for owner: AnyObject) { if self.owner === owner { calls.append("close") } }
        func forget() { calls = [] }
    }

    private let system = PreviewSpeechService()
    private let voice = Voice()
    private let player = Player()
    private let session = Session()
    private var isInBackground = false
    private var events: [SpeechEvent] = []
    private let sentences = ["Merhaba, ben Pofuduk.", "Bugün hava güneşli.", "Yarın görüşürüz!"]

    private func makeService(isOn: Bool = true) -> RealisticSpeechService {
        let service = RealisticSpeechService(system: system, voice: voice, player: player, session: session,
                                             isAppInBackground: { [unowned self] in self.isInBackground }, tickLength: nil)
        service.isOn = isOn
        service.onEvent = { [unowned self] in self.events.append($0) }
        return service
    }

    /// Two words, at the beginning and at sample 1,000.
    private let sound = VoiceSentence(samples: [Int16](repeating: 1, count: 2_000), words: [
        VoiceWordTime(sample: 0, subtitle: TextRange(location: 0, length: 3)),
        VoiceWordTime(sample: 1_000, subtitle: TextRange(location: 4, length: 2)),
    ])

    private func render(_ sentences: [String]) {
        for sentence in sentences { voice.results[sentence] = .success(sound) }
    }

    /// Lets the tasks run until `condition` holds.
    private func wait(for condition: () -> Bool, _ what: String, line: UInt = #line) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("Never happened: \(what)", line: line)
    }

    /// Ticks until the sentence starts.
    private func start(_ i: Int, _ service: RealisticSpeechService, line: UInt = #line) async {
        for _ in 0..<1_000 where !events.contains(.started(sentence: i)) {
            service.tick(0.001)
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertTrue(events.contains(.started(sentence: i)), "Sentence \(i) never started", line: line)
    }

    private func finishSentence(_ service: RealisticSpeechService) {
        player.isFinished = true
        service.tick(0.025)
    }

    // MARK: - Speaking

    func testOffMeansThePhonesVoice() {
        let service = makeService(isOn: false)
        service.speak(sentences, rate: 0.6)
        XCTAssertEqual(system.spokenSentences, sentences)
        XCTAssertEqual(system.lastRate, 0.6)
        XCTAssertEqual(events, [.started(sentence: 0)])
        XCTAssertEqual(voice.asked, [])
        XCTAssertEqual(session.calls, [])
        service.pause()
        service.resume()
        service.stop()
        XCTAssertEqual(events, [.started(sentence: 0), .paused, .resumed, .cancelled])
    }

    func testSpeaksEverythingItself() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: SpeechService.defaultRate)
        for i in sentences.indices {
            await start(i, service)
            service.tick(0.025)
            player.position = 1_000
            service.tick(0.025)
            finishSentence(service)
        }
        XCTAssertEqual(events, sentences.indices.flatMap { i -> [SpeechEvent] in
            [.started(sentence: i), .willSpeak(TextRange(location: 0, length: 3), sentence: i),
             .willSpeak(TextRange(location: 4, length: 2), sentence: i), .finished(sentence: i)]
        })
        XCTAssertEqual(system.spokenHistory, [])
        XCTAssertEqual(session.calls, ["claim", "open", "close"])
        XCTAssertEqual(voice.calls, ["proven", "onTime"])
        XCTAssertEqual(voice.asked, sentences)
    }

    /// Between two sentences there is a short silence, and a word that was not announced yet still is.
    func testSilenceBetweenSentences() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: SpeechService.defaultRate)
        await start(0, service)
        await wait(for: { self.voice.asked.count == 3 }, "all rendered")
        try? await Task.sleep(for: .milliseconds(20))
        finishSentence(service)
        XCTAssertEqual(events.count, 4)
        service.tick(0.2)
        XCTAssertEqual(events.last, .finished(sentence: 0))
        service.tick(0.2)
        XCTAssertEqual(events.last, .started(sentence: 1))
    }

    func testUnknownLettersAreForThePhonesVoice() {
        let service = makeService()
        service.speak(["Merhaba!", "雨"], rate: SpeechService.defaultRate)
        XCTAssertEqual(system.spokenSentences, ["Merhaba!", "雨"])
        XCTAssertEqual(voice.asked, [])
    }

    func testAnUnusableVoiceIsNotTried() {
        voice.isUsable = false
        let service = makeService()
        service.speak(sentences, rate: SpeechService.defaultRate)
        XCTAssertEqual(system.spokenSentences, sentences)
    }

    // MARK: - The phone's voice takes over

    func testSlowStart() async {
        let service = makeService()
        service.speak(sentences, rate: 0.6)
        await wait(for: { self.session.calls.contains("open") }, "session open")
        service.tick(2.4)
        XCTAssertEqual(system.spokenHistory, [])
        service.tick(0.2)
        XCTAssertEqual(system.spokenHistory, [sentences])
        XCTAssertEqual(system.lastRate, 0.6)
        XCTAssertEqual(voice.calls, ["too slow", "prepare"])
        XCTAssertEqual(events, [.started(sentence: 0)])
        await wait(for: { self.voice.cancelled == 1 }, "rendering cancelled")
        XCTAssertFalse(session.calls.contains("close"), "the session belongs to the phone's voice now")
    }

    func testASessionThatDoesNotOpenIsNoSlowness() {
        let service = makeService()
        service.speak(sentences, rate: 0.6)
        service.tick(2.6)   // nothing else has run yet
        XCTAssertEqual(system.spokenHistory, [sentences])
        XCTAssertEqual(voice.calls, ["late"])
    }

    func testLoadingTheModelIsNotLate() async {
        voice.isLoaded = false
        let service = makeService()
        service.speak(sentences, rate: 0.6)
        await wait(for: { self.session.calls.contains("open") }, "session open")
        service.tick(7.9)
        XCTAssertEqual(system.spokenHistory, [], "opening the app, he waits for his own voice")
        service.tick(0.2)
        XCTAssertEqual(system.spokenHistory, [sentences])
        XCTAssertEqual(voice.calls, ["started late", "prepare"], "how fast the phone is shows afterwards")
    }

    func testTheFirstWordsWaitForTheModel() async {
        voice.isLoaded = false
        let service = makeService()
        service.speak(sentences, rate: 0.6)
        await wait(for: { self.session.calls.contains("open") }, "session open")
        service.tick(5)
        voice.isLoaded = true
        service.tick(2.4)
        XCTAssertEqual(events, [])
        render(sentences)
        await start(0, service)
        XCTAssertEqual(system.spokenHistory, [])
    }

    func testSlowSecondSentence() async {
        let service = makeService()
        render([sentences[0]])
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        finishSentence(service)
        service.tick(0.4)
        service.tick(1.4)
        XCTAssertEqual(system.spokenHistory, [])
        service.tick(0.2)
        XCTAssertEqual(system.spokenHistory, [Array(sentences[1...])])
        XCTAssertEqual(voice.calls, ["too slow", "prepare"])
        XCTAssertEqual(events.suffix(2), [.finished(sentence: 0), .started(sentence: 1)])
        // What the phone's voice says is counted on from there.
        system.onEvent?(.willSpeak(TextRange(location: 0, length: 5), sentence: 1))
        system.onEvent?(.finished(sentence: 1))
        XCTAssertEqual(events.suffix(2), [.willSpeak(TextRange(location: 0, length: 5), sentence: 2), .finished(sentence: 2)])
    }

    func testBrokenSentence() async {
        let service = makeService()
        render([sentences[0]])
        voice.results[sentences[1]] = .failure(VoiceError.badOutput)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        await wait(for: { self.voice.asked.count == 2 }, "second asked")
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(system.spokenHistory, [], "the first sentence is heard to its end")
        finishSentence(service)
        service.tick(0.4)
        XCTAssertEqual(system.spokenHistory, [Array(sentences[1...])])
        XCTAssertEqual(voice.calls, [], "an error is not lateness")
        XCTAssertEqual(voice.asked.count, 2, "nothing is rendered after an error")
    }

    func testPlayerThatDoesNotStart() async {
        player.starts = false
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        for _ in 0..<500 where system.spokenHistory.isEmpty {
            service.tick(0.001)
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertEqual(system.spokenHistory, [sentences])
        XCTAssertEqual(events, [.started(sentence: 0)])
    }

    func testPlayerThatStandsStill() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.tick(2.4)
        XCTAssertEqual(system.spokenHistory, [], "starting may take long")
        player.position = 20_000
        service.tick(0.1)
        service.tick(0.9)
        XCTAssertEqual(system.spokenHistory, [])
        service.tick(0.2)
        XCTAssertEqual(system.spokenHistory, [sentences], "the broken sentence is repeated from its beginning")
        XCTAssertEqual(voice.calls, ["late"])
    }

    func testWithoutAPhoneVoiceTheScreenIsTold() async {
        let service = makeService()
        XCTAssertTrue(service.hasTurkishVoice)
        system.hasTurkishVoice = false
        XCTAssertTrue(service.hasTurkishVoice)
        voice.isUsable = false
        XCTAssertFalse(service.hasTurkishVoice)
        voice.isUsable = true
        service.speak(sentences, rate: 0.6)
        system.dropsUtterances = true
        service.tick(2.6)
        system.onEvent?(.voiceUnavailable)
        XCTAssertEqual(events, [.voiceUnavailable])
        XCTAssertEqual(session.calls.last, "close", "other apps' sound must not stay low")
    }

    // MARK: - Stop, pause, interruptions

    func testStopIsSilentAtOnce() async {
        let service = makeService()
        render([sentences[0]])
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.stop()
        service.stop()
        XCTAssertEqual(events.filter { $0 == .cancelled }.count, 1)
        XCTAssertEqual(player.calls.last, "stop")
        XCTAssertFalse(session.calls.contains("close"), "the next answer may follow at once")
        await wait(for: { self.voice.cancelled == 1 }, "rendering cancelled")
        await wait(for: { self.session.calls.contains("close") }, "session closed")
        service.tick(5)
        XCTAssertEqual(system.spokenHistory, [])
        XCTAssertEqual(events.last, .cancelled)
    }

    func testTheNextAnswerKeepsTheSession() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.stop()
        events = []
        service.speak(["Bugün hava güneşli."], rate: 0.6)
        await start(0, service)
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(session.calls.contains("close"))
        XCTAssertEqual(events, [.started(sentence: 0)])
    }

    func testPauseInASentence() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        service.pause()
        XCTAssertEqual(events, [], "nothing is heard yet")
        await start(0, service)
        service.pause()
        service.pause()
        XCTAssertEqual(events.last, .paused)
        XCTAssertEqual(player.calls.last, "pause")
        service.tick(60)
        XCTAssertEqual(events.last, .paused)
        service.resume()
        XCTAssertEqual(events.last, .resumed)
        await wait(for: { self.player.calls.last == "resume" }, "player resumed")
        finishSentence(service)
        XCTAssertEqual(events.last, .finished(sentence: 0))
        XCTAssertEqual(system.spokenHistory, [])
    }

    func testPauseBetweenSentences() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        finishSentence(service)
        service.pause()
        service.tick(60)
        XCTAssertEqual(events.last, .paused)
        service.resume()
        await start(1, service)
        XCTAssertFalse(player.calls.contains("resume"))
        XCTAssertEqual(system.spokenHistory, [])
    }

    func testPlayerThatDoesNotGoOn() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.pause()
        player.starts = false
        service.resume()
        await wait(for: { self.system.spokenHistory == [self.sentences] }, "the phone's voice")
        XCTAssertEqual(voice.calls, ["onTime"], "until the pause")
    }

    func testLeavingTheApp() async {
        let service = makeService()
        render(sentences)
        service.speak(sentences, rate: 0.6)
        isInBackground = true
        service.appEnteredBackground()
        XCTAssertEqual(events, [.cancelled], "before the first sound")
        XCTAssertEqual(voice.calls, ["release"])
        service.prepare()
        XCTAssertEqual(voice.calls, ["release"])

        isInBackground = false
        events = []
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        isInBackground = true
        service.appEnteredBackground()
        XCTAssertEqual(events.last, .paused)
        XCTAssertEqual(voice.calls, ["release", "onTime", "release"], "it kept up, and the app may not come back")
        isInBackground = false
        service.resume()
        await wait(for: { self.player.calls.last == "resume" }, "player resumed")
    }

    /// Headphones pulled out: the phone's voice must not go on aloud either.
    func testThePhonesVoiceIsPausedToo() {
        let service = makeService(isOn: false)
        service.soundWasInterrupted()
        XCTAssertEqual(events, [], "nothing is being said")
        service.speak(sentences, rate: 0.6)
        service.soundWasInterrupted()
        XCTAssertEqual(events, [.started(sentence: 0), .paused])
        service.resume()
        XCTAssertEqual(events.last, .resumed)
        XCTAssertEqual(system.spokenSentences, sentences)
    }

    func testThePhonesVoiceDoesNotBeginOnTheLoudspeaker() {
        system.dropsUtterances = true   // its audio session is still opening
        let service = makeService(isOn: false)
        service.speak(sentences, rate: 0.6)
        service.soundWasInterrupted()
        XCTAssertEqual(events, [.cancelled])
        XCTAssertEqual(system.spokenSentences, [])
    }

    // MARK: - Around it

    func testGigglesDoNotInterrupt() async {
        let service = makeService()
        render(sentences)
        service.playEffect("Hihi")
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.playEffect("Haha")
        XCTAssertEqual(system.effects, ["Hihi"])
        service.memoryIsLow()
        XCTAssertEqual(voice.calls, [], "the model is needed")
        service.stop()
        XCTAssertEqual(voice.calls, ["onTime"], "in time for as long as anyone listened")
        service.memoryIsLow()
        XCTAssertEqual(voice.calls, ["onTime", "release"])
    }

    func testGigglesAreRecordedWhileTheVoiceIsInUse() throws {
        let service = makeService()
        let folder = try XCTUnwrap(VoiceFiles.bundled).folder
        for laugh in TapReaction.laughs {
            let file = folder.appendingPathComponent(try XCTUnwrap(service.recording(of: laugh)))
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: file).duration, 0.3, laugh)
        }
        voice.isUsable = false
        XCTAssertNil(service.recording(of: TapReaction.laughs[0]), "the phone's voice speaks")
        voice.isUsable = true
        service.isOn = false
        XCTAssertNil(service.recording(of: TapReaction.laughs[0]))
    }

    // MARK: - The quiz and the games

    private let gameSystem = PreviewSpeechService()

    private func makeGame(of home: RealisticSpeechService) -> RealisticSpeechService {
        let game = home.forGame(system: gameSystem, player: player)
        game.onEvent = { [unowned self] in self.events.append($0) }
        return game
    }

    func testAGameHasTheSameVoiceAndSubtitlesOfItsOwn() async {
        let home = makeService()
        var heardAtHome: [SpeechEvent] = []
        home.onEvent = { heardAtHome.append($0) }
        let game = makeGame(of: home)
        render(sentences)
        game.speak(sentences, rate: 0.6)
        await start(0, game)
        home.memoryIsLow()
        XCTAssertEqual(voice.calls, [], "the game needs the model")
        game.stop()
        XCTAssertEqual(events, [.started(sentence: 0), .cancelled])
        XCTAssertEqual(heardAtHome, [])
        XCTAssertEqual(gameSystem.spokenHistory, [])
        home.memoryIsLow()
        XCTAssertEqual(voice.calls, ["onTime", "release"])
    }

    /// The quiz and the games ask for it, each for itself; low memory comes first all the same.
    func testAnOpenGameKeepsTheVoiceReady() {
        let home = makeService()
        let game = makeGame(of: home), next = makeGame(of: home)
        game.keepReady(true)
        next.keepReady(true)
        XCTAssertEqual(voice.keepers, [ObjectIdentifier(game), ObjectIdentifier(next)])
        game.keepReady(false)
        XCTAssertEqual(voice.keepers, [ObjectIdentifier(next)])
        home.memoryIsLow()
        XCTAssertEqual(voice.calls, ["release"])
        next.keepReady(false)
        XCTAssertEqual(voice.keepers, [])
    }

    func testAGameFollowsTheSetting() {
        let home = makeService(isOn: false)
        let game = makeGame(of: home)
        game.speak(sentences, rate: 0.6)
        XCTAssertEqual(gameSystem.spokenHistory, [sentences])
        home.turn(true)
        XCTAssertTrue(game.isOn)
        home.turn(false)
        XCTAssertFalse(game.isOn)
        XCTAssertEqual(voice.asked, [])
    }

    /// The 3D world keeps the phone busy: the voice must not be switched off everywhere for that.
    func testBeingLateInAGameCountsForThatGameOnly() async {
        let home = makeService()
        let game = makeGame(of: home)
        for i in 1...2 {
            session.forget()
            game.speak(sentences, rate: 0.6)
            await wait(for: { self.session.calls.contains("open") }, "session open")
            game.tick(2.6)
            XCTAssertEqual(gameSystem.spokenHistory.count, i)
        }
        game.prepare()
        XCTAssertEqual(voice.calls, [], "nothing about the phone, and nothing loaded or measured for a voice this game gave up")
        let asked = voice.asked.count
        game.speak(sentences, rate: 0.6)
        XCTAssertEqual(gameSystem.spokenHistory.count, 3, "twice late: this game does not wait any more")
        XCTAssertEqual(voice.asked.count, asked)
        render(sentences)
        events = []
        home.speak(sentences, rate: 0.6)
        await start(0, home)
        XCTAssertEqual(system.spokenHistory, [])
        let next = makeGame(of: home)
        XCTAssertTrue(next.isOn)
        next.speak(sentences, rate: 0.6)
        XCTAssertEqual(gameSystem.spokenHistory.count, 3, "the next game tries again")
    }

    func testAGameDoesNotWaitForTheModel() async {
        voice.isLoaded = false
        let game = makeGame(of: makeService())
        game.speak(sentences, rate: 0.6)
        await wait(for: { self.session.calls.contains("open") }, "session open")
        game.tick(2.6)
        XCTAssertEqual(gameSystem.spokenHistory, [sentences])
    }

    func testAClosedGameGivesTheSessionBack() async {
        let home = makeService()
        var game: RealisticSpeechService? = makeGame(of: home)
        render(sentences)
        game?.speak(sentences, rate: 0.6)
        if let game { await start(0, game) }
        game?.stop()
        game = nil
        await wait(for: { self.session.calls.contains("close") }, "session closed")
    }

    func testTheSetting() async {
        let service = makeService(isOn: false)
        service.prepare()
        XCTAssertEqual(voice.calls, [])
        service.turn(true)
        XCTAssertEqual(voice.calls, ["retry", "prepare"])
        render(sentences)
        service.speak(sentences, rate: 0.6)
        await start(0, service)
        service.turn(false)
        XCTAssertEqual(events.last, .cancelled)
        XCTAssertEqual(voice.calls, ["retry", "prepare", "onTime", "remove"])
        service.speak(sentences, rate: 0.6)
        XCTAssertEqual(system.spokenHistory, [sentences])
    }
}
