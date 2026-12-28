import XCTest
import PofudukCore
@testable import Pofuduk

/// Loading, letting go and giving up, with graphs that only pretend.
@MainActor
final class RealisticVoiceTests: XCTestCase {
    /// Makes a sound of the right length for any text.
    private final class PretendGraphs: VoiceGraphs {
        let before: @Sendable () throws -> Void
        init(_ before: @escaping @Sendable () throws -> Void) { self.before = before }
        func text(ids: [Int32], mask: [Float], letters: Int) throws -> (features: [Float], durations: [Float]) {
            try before()
            return ([Float](repeating: 0.1, count: letters * 224), [Float](repeating: 1, count: letters))
        }
        func align(features: [Float], letterPositions: [Float], framePositions: [Float], allow: [Float],
                   letters: Int, frames: Int) throws -> [Float] { [Float](repeating: 0.1, count: frames * 224) }
        func step(x: [Float], condition: [Float], bc: [Float], sg: [Float], bias: [Float], frames: Int) throws -> [Float] { x }
        func decode(latents: [Float], masks: [[Float]], frames: Int) throws -> [Float] {
            (0..<frames * 1_920).map { 0.3 * sin(Float($0) / 20) }
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func up() { lock.withLock { count += 1 } }
    }

    private struct Broken: Error {}

    private var folder = URL(fileURLWithPath: "")
    private let opened = Counter()
    private let rendered = Counter()

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var guardText: String? { try? String(contentsOf: folder.appendingPathComponent("guard"), encoding: .utf8) }

    private func makeVoice(idleTime: Duration = .seconds(60), opening: @escaping @Sendable () throws -> Void = {},
                           rendering: @escaping @Sendable () throws -> Void = {}) -> RealisticVoice {
        let numbers = VoiceSampler.times + [Float](repeating: 0, count: 28_688 / 4 - VoiceSampler.times.count)
        let table = VoiceStepTable(data: numbers.withUnsafeBytes { Data($0) })
        return RealisticVoice(folder: folder, version: "7", idleTime: idleTime) { [opened, rendered] packed in
            opened.up()
            try opening()
            try Data("weights".utf8).write(to: packed.appendingPathComponent("weights"))
            let graphs = PretendGraphs { rendered.up(); try rendering() }
            return VoiceSynthesizer(graphs: graphs, table: try XCTUnwrap(table))
        }
    }

    private func wait(for condition: () -> Bool, _ what: String, line: UInt = #line) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("Never happened: \(what)", line: line)
    }

    func testLoadsOnceAndLetsGo() async throws {
        let voice = makeVoice(idleTime: .milliseconds(200))
        XCTAssertFalse(voice.isLoaded)
        voice.prepare()
        voice.prepare()
        await wait(for: { self.rendered.value == 1 }, "the sentence nobody hears")
        let hello = SpokenWords.spoken("Merhaba!")
        let first = try await voice.render(hello, rate: 1)
        XCTAssertFalse(first.samples.isEmpty)
        let second = try await voice.render(hello, rate: 1)
        XCTAssertEqual(first, second)
        XCTAssertEqual(rendered.value, 2, "a sentence is rendered only once")
        XCTAssertEqual(opened.value, 1)
        XCTAssertTrue(voice.isLoaded)
        await wait(for: { !voice.isLoaded }, "let go after a while")
        let again = try await voice.render(hello, rate: 1)
        XCTAssertEqual(again, first)
        XCTAssertEqual(rendered.value, 2, "a finished sentence is still there after the silence")
        XCTAssertEqual(opened.value, 1)
        let goodbye = SpokenWords.spoken("Görüşürüz!")
        _ = try await voice.render(goodbye, rate: 1)
        XCTAssertEqual(rendered.value, 3)
        XCTAssertEqual(opened.value, 2, "a new one loads the model again")
        voice.release()   // the app was left, or memory is low
        _ = try await voice.render(hello, rate: 1)
        XCTAssertEqual(rendered.value, 4, "the sentences go then, too")
        XCTAssertEqual(opened.value, 3)
        XCTAssertEqual(guardText, "0 0")
        voice.remove()
        await wait(for: { !FileManager.default.fileExists(atPath: self.folder.appendingPathComponent("packed").path) }, "files removed")
        XCTAssertFalse(voice.isLoaded)
    }

    /// The player thinks longer than the silence lasts: the next line must not wait for the model.
    func testAnOpenGameKeepsItLoaded() async throws {
        let voice = makeVoice(idleTime: .milliseconds(50))
        let quiz = NSObject(), game = NSObject()
        voice.keepLoaded(true, for: quiz)
        voice.keepLoaded(true, for: quiz)
        voice.keepLoaded(true, for: game)
        _ = try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(voice.isLoaded)
        voice.keepLoaded(false, for: quiz)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(voice.isLoaded, "the other one is still open")
        voice.keepLoaded(false, for: game)
        await wait(for: { !voice.isLoaded }, "let go after a while")

        voice.keepLoaded(true, for: game)
        _ = try await voice.render(SpokenWords.spoken("Görüşürüz!"), rate: 1)
        XCTAssertTrue(voice.isLoaded)
        voice.release()
        await wait(for: { !voice.isLoaded }, "low memory comes first")
        voice.keepLoaded(false, for: game)
    }

    func testAGameThatIsGoneKeepsNothingLoaded() async throws {
        let voice = makeVoice(idleTime: .milliseconds(50))
        var game: NSObject? = NSObject()
        if let game { voice.keepLoaded(true, for: game) }
        _ = try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(voice.isLoaded)
        game = nil
        await wait(for: { !voice.isLoaded }, "let go after a while")
    }

    /// The app is left, or the voice switched off, while the model loads.
    func testLettingGoDuringTheLoadIsFinal() async {
        let packed = folder.appendingPathComponent("packed").path
        for isRemoved in [false, true] {
            let before = opened.value
            let voice = makeVoice(opening: { Thread.sleep(forTimeInterval: 0.1) })
            voice.prepare()
            await wait(for: { self.opened.value == before + 1 }, "loading")
            if isRemoved { voice.remove() } else { voice.release() }
            try? await Task.sleep(for: .milliseconds(400))
            XCTAssertEqual(opened.value, before + 1, "not loaded again")
            XCTAssertFalse(voice.isLoaded)
            if isRemoved { XCTAssertFalse(FileManager.default.fileExists(atPath: packed)) }
        }
        XCTAssertEqual(rendered.value, 0)
    }

    func testAnErrorTurnsItOff() async {
        let voice = makeVoice(opening: { throw Broken() })
        var changes = 0
        voice.onUsableChange = { changes += 1 }
        voice.prepare()
        await wait(for: { !voice.isUsable }, "off")
        XCTAssertEqual(changes, 1)
        voice.prepare()
        XCTAssertEqual(opened.value, 1)
        voice.retry()
        XCTAssertTrue(voice.isUsable)
        XCTAssertEqual(changes, 2)
        do {
            _ = try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1)
            XCTFail("no error")
        } catch {
            XCTAssertTrue(error is Broken)
        }
        XCTAssertFalse(voice.isUsable)
    }

    func testAnUnknownLetterDoesNotTurnItOff() async {
        let voice = makeVoice()
        do {
            _ = try await voice.render(SpokenWords.spoken("雨"), rate: 1)
            XCTFail("no error")
        } catch {
            XCTAssertEqual(error as? VoiceError, .unsupportedText)
        }
        XCTAssertTrue(voice.isUsable)
    }

    func testCancelledWorkIsNoFailure() async {
        let voice = makeVoice(rendering: { Thread.sleep(forTimeInterval: 0.1) })
        let task = Task { try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1) }
        await wait(for: { self.rendered.value == 1 }, "rendering")
        task.cancel()
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? VoiceError, .cancelled) }
        XCTAssertTrue(voice.isUsable)
    }

    /// A sentence came too late while the model was still loading: how fast the phone is has to be measured afterwards.
    func testPreparingDuringOtherWorkIsMadeUpFor() async {
        let gate = DispatchSemaphore(value: 0)
        let voice = makeVoice(rendering: { gate.wait() })
        let task = Task { try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1) }
        await wait(for: { self.rendered.value == 1 }, "rendering")
        voice.prepare()
        task.cancel()
        gate.signal()
        await wait(for: { self.rendered.value == 2 }, "the sentence nobody hears")
        gate.signal()

        let next = makeVoice(opening: { Thread.sleep(forTimeInterval: 0.1) })
        next.prepare()
        await wait(for: { self.opened.value == 2 }, "loading")
        next.release()
        next.prepare()
        await wait(for: { self.rendered.value == 3 }, "back before the loading was over")
    }

    func testLateTwiceTurnsItOff() {
        let voice = makeVoice()
        voice.late(isTooSlow: false)
        voice.onTime()
        voice.late(isTooSlow: false)
        XCTAssertTrue(voice.isUsable)
        voice.late(isTooSlow: false)
        XCTAssertFalse(voice.isUsable)
        XCTAssertEqual(guardText, "0 0", "a player that stands still says nothing about the phone's speed")
    }

    func testATooSlowPhoneIsNotTriedAtEveryLaunch() {
        for launch in 1..<VoiceGuard.slowLaunches { makeVoice().late(isTooSlow: true); XCTAssertEqual(guardText, "0 0 \(launch)") }
        makeVoice().onTime()
        XCTAssertEqual(guardText, "0 0", "in a row")
        for launch in 1...VoiceGuard.slowLaunches {
            let voice = makeVoice()
            XCTAssertTrue(voice.isUsable, "launch \(launch)")
            voice.late(isTooSlow: true)
        }
        let voice = makeVoice()
        XCTAssertFalse(voice.isUsable)
        voice.prepare()
        XCTAssertEqual(opened.value, 0)
        voice.retry()
        XCTAssertTrue(voice.isUsable)
        XCTAssertEqual(guardText, "0 0")
    }

    /// Loading that does not end in time counts in the same way, once in a launch.
    func testSlowLoadingIsRememberedForTheNextLaunches() {
        for launch in 1...VoiceGuard.slowLaunches {
            let voice = makeVoice()
            XCTAssertTrue(voice.isUsable, "launch \(launch)")
            for _ in 1...3 { voice.startedLate() }
            XCTAssertEqual(voice.isUsable, launch < VoiceGuard.slowLaunches, "launch \(launch)")
        }
        XCTAssertFalse(makeVoice().isUsable)
    }

    /// The file a launch leaves behind when the app dies in the middle of the voice's work.
    private func pretendCrash(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("packed/6"), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: folder.appendingPathComponent("packed/6/weights"))
        try Data(text.utf8).write(to: folder.appendingPathComponent("guard"))
    }

    func testOneCrashMakesNewFilesTwoTurnItOff() async throws {
        try pretendCrash("0 1")
        let voice = makeVoice()
        XCTAssertTrue(voice.isUsable)
        _ = try await voice.render(SpokenWords.spoken("Merhaba!"), rate: 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("packed").path), ["7"])
        XCTAssertEqual(guardText, "1 0")
        voice.proven()
        XCTAssertEqual(guardText, "0 0")

        try pretendCrash("1 1")
        let next = makeVoice()
        XCTAssertFalse(next.isUsable)
        next.retry()
        XCTAssertTrue(next.isUsable)
        XCTAssertEqual(guardText, "0 0")
    }

    /// Closing the app from the app switcher while a sentence is made is no crash.
    func testLeavingTheAppIsNoCrash() async throws {
        let file = VoiceGuardFile(folder.appendingPathComponent("guard"))
        file.working(true)
        XCTAssertEqual(guardText, "0 1")
        file.appIsActive(false)
        XCTAssertEqual(guardText, "0 0")
        file.appIsActive(true)
        XCTAssertEqual(guardText, "0 1")
        file.working(false)
        XCTAssertEqual(guardText, "0 0")
    }
}
