import XCTest
@testable import PofudukCore

/// The on-device voice's maths against its reference: `tools/voice/golden.py` runs the model card's own host loop and writes
/// `golden/voice-maths.json`. The Kotlin twin reads a copy of the same file.
final class RealisticVoiceTests: XCTestCase {
    struct Golden: Decodable {
        struct Chunk: Decodable { let text: String; let speed: Double; let pieces: [Piece] }
        struct Piece: Decodable {
            let text: String; let pause: Int
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                text = try c.decode(String.self)
                pause = try c.decode(Int.self)
            }
        }
        struct Timeline: Decodable {
            let text: String, ids: [Int32], durations: [Float], speed: Double, wordFrames: [Int]
            let letterPositions: [Float], framePositions: [Float], letters: Int, frames: Int, allowRows: [Int], allowColumns: [Int]
        }
        struct Noise: Decodable { let seed: UInt32, count: Int, first: [Float], last: [Float] }
        struct Windows: Decodable { let frames: Int, windows: [[Int]] }
        struct Masks: Decodable { let frames: Int, bucket: Int, full: [Int], real: [Int] }
        struct Sentence: Decodable {
            let text: String, rate: Double, frames: [Int], samples: Int, at: [Int], values: [Int], words: [[Int]]
        }
        let chunks: [Chunk], unsupported: [String], timelines: [Timeline], noise: [Noise], windows: [Windows], masks: [Masks]
        let buckets: [[Int]], sentences: [Sentence]
    }

    static func golden() throws -> Golden {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tools/voice/golden/voice-maths.json")
        guard FileManager.default.fileExists(atPath: file.path) else { throw XCTSkip("No golden file at \(file.path)") }
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: file))
    }

    private func assertClose(_ a: [Float], _ b: [Float], _ message: String, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, message, line: line)
        let worst = zip(a, b).map { abs($0 - $1) }.max() ?? 0
        XCTAssertLessThan(worst, 2e-4, message, line: line)
    }

    /// Made-up graphs with the real shapes, the same formulas as in golden.py.
    final class FormulaGraphs: VoiceGraphs {
        var calls = 0
        func text(ids: [Int32], mask: [Float], letters: Int) throws -> (features: [Float], durations: [Float]) {
            calls += 1
            XCTAssertEqual(ids.count, letters)
            XCTAssertEqual(mask.count, letters)
            var h: [Float] = []
            h.reserveCapacity(letters * 224)
            // Small steps with types: longer ones are too much for Xcode's type checker.
            for id in ids {
                for d in 0..<224 {
                    let place: Int = (Int(id) * 31 + d * 7) % 97
                    h.append(Float(Double(place) / 97 - 0.5))
                }
            }
            return (h, ids.map { (id: Int32) -> Float in Float(1 + 0.4 * Double(id % 5)) })
        }
        func align(features: [Float], letterPositions: [Float], framePositions: [Float], allow: [Float],
                   letters: Int, frames: Int) throws -> [Float] {
            calls += 1
            XCTAssertEqual(features.count, letters * 224)
            XCTAssertEqual(allow.count, letters * frames)
            var out = [Float](repeating: 0, count: frames * 224)
            for t in 0..<frames {
                let seen = (0..<letters).filter { allow[t * letters + $0] > 0 }
                let base: Float = 0.01 * framePositions[t] + 0.001 * letterPositions[t % letters]
                for d in 0..<224 {
                    var sum: Float = 0
                    for l in seen { sum += features[l * 224 + d] }
                    out[t * 224 + d] = base + sum / Float(max(1, seen.count))
                }
            }
            return out
        }
        func step(x: [Float], condition: [Float], bc: [Float], sg: [Float], bias: [Float], frames: Int) throws -> [Float] {
            calls += 1
            XCTAssertEqual([x.count, condition.count, bc.count, sg.count, bias.count], [frames * 64, frames * 224, 1_344, 448, frames])
            return x.indices.map { (i: Int) -> Float in
                let t = i / 64, c = i % 64
                var sum: Float = 0.5 * x[i]
                sum += condition[t * 224 + 3 * c]
                sum += 0.01 * bc[5 * c]
                sum += 0.01 * sg[c]
                sum += 1e-6 * bias[t]
                return sum
            }
        }
        func decode(latents: [Float], masks: [[Float]], frames: Int) throws -> [Float] {
            calls += 1
            XCTAssertEqual(latents.count, 64 * frames)
            XCTAssertEqual(masks.count, 7)
            let loud = latents.map { (x: Float) -> Float in Float(0.3 * tanh(Double(x))) }
            return (0..<(frames * 1_920)).map { (n: Int) -> Float in
                let frame = n / 1_920
                let value: Float = loud[(n % 64) * frames + frame]
                return value * masks[0][frame] * masks[6][n]
            }
        }
    }

    static func formulaTable() -> VoiceStepTable {
        var values: [Float] = VoiceSampler.times
        for i in 0..<(4 * 1_344) { values.append(Float(Double(i % 101) / 101)) }
        for i in 0..<(4 * 448) { values.append(Float(Double(i % 89) / 89)) }
        var bytes: [UInt8] = []
        for v in values {
            for k in 0..<4 { bytes.append(UInt8(truncatingIfNeeded: v.bitPattern >> UInt32(8 * k))) }
        }
        return VoiceStepTable(data: Data(bytes))!
    }

    func testChunks() throws {
        let golden = try Self.golden()
        for c in golden.chunks {
            let pieces = VoiceChunker.pieces(c.text, speed: c.speed)
            XCTAssertEqual(pieces.map(\.text), c.pieces.map(\.text), "\(c.speed) \(c.text)")
            XCTAssertEqual(pieces.map(\.pauseSamples), c.pieces.map(\.pause), "\(c.speed) \(c.text)")
            for p in pieces {
                XCTAssertTrue(String(c.text.dropFirst(p.start)).hasPrefix(p.text.dropLast()), "\(p.start) \(p.text)")
            }
        }
        for text in golden.unsupported { XCTAssertEqual(VoiceChunker.pieces(text, speed: 1), []) }
    }

    func testTimelines() throws {
        for t in try Self.golden().timelines {
            XCTAssertEqual(VoiceAlphabet.ids(t.text), t.ids)
            let line = VoiceTimeline(text: t.text, durations: t.durations, speed: t.speed)
            XCTAssertEqual(line.wordFrames, t.wordFrames, t.text)
            XCTAssertEqual(line.frames, t.wordFrames.reduce(0, +))
            XCTAssertEqual(line.wordStarts, t.wordFrames.indices.map { t.wordFrames[..<$0].reduce(0, +) })
            assertClose(line.letterPositions, t.letterPositions, t.text)
            assertClose(line.framePositions, t.framePositions, t.text)
            let allow = line.allow(letters: t.letters, frames: t.frames)
            var rows = [Int](repeating: 0, count: t.frames), columns = [Int](repeating: 0, count: t.letters)
            for f in 0..<t.frames {
                for l in 0..<t.letters where allow[f * t.letters + l] == 1 { rows[f] += 1; columns[l] += 1 }
            }
            XCTAssertEqual(rows, t.allowRows)
            XCTAssertEqual(columns, t.allowColumns)
        }
        XCTAssertNil(VoiceAlphabet.ids("7"))
    }

    func testNoiseIsTorchs() throws {
        for n in try Self.golden().noise {
            let own = VoiceNoise.normal(seed: n.seed, count: n.count)
            assertClose(Array(own.prefix(64)), n.first, "seed \(n.seed)")
            assertClose(Array(own.suffix(16)), n.last, "seed \(n.seed)")
        }
    }

    func testSizes() throws {
        let golden = try Self.golden()
        for w in golden.windows {
            XCTAssertEqual(VoiceBuckets.windows(frames: w.frames).map { [$0.from, $0.to, $0.keepFrom, $0.keepTo] }, w.windows)
        }
        for m in golden.masks {
            XCTAssertEqual(VoiceBuckets.decoder, m.bucket)
            let masks = VoiceBuckets.masks(frames: m.frames)
            XCTAssertEqual(masks.map(\.count), m.full)
            XCTAssertEqual(masks.map { Int($0.reduce(0, +)) }, m.real)
            XCTAssertTrue(masks.allSatisfy { mask in zip(mask, mask.dropFirst()).allSatisfy { $0 >= $1 } })
        }
        for b in golden.buckets {
            let size = VoiceBuckets.sound(letters: b[0], frames: b[1])
            XCTAssertEqual([size?.letters, size?.frames], [b[2], b[3]])
        }
        XCTAssertNil(VoiceBuckets.sound(letters: 20, frames: 513))
        XCTAssertEqual([1, 32, 33, 200, 256].map(VoiceBuckets.text), [32, 32, 64, 256, 256])
        XCTAssertNil(VoiceBuckets.text(letters: 257))
    }

    func testWholeSentencesWithMadeUpGraphs() throws {
        for s in try Self.golden().sentences {
            let own = try VoiceSynthesizer(graphs: FormulaGraphs(), table: Self.formulaTable())
                .sentence(SpokenWords.spoken(s.text), rate: s.rate, isCancelled: { false })
            XCTAssertEqual(own.samples.count, s.samples, s.text)
            XCTAssertEqual(own.words.map { [$0.sample, $0.subtitle.location, $0.subtitle.length] }, s.words, s.text)
            guard own.samples.count == s.samples else { continue }
            let worst = zip(s.at, s.values).map { abs(Int(own.samples[$0]) - $1) }.max() ?? 0
            XCTAssertLessThanOrEqual(worst, 3, s.text)
        }
    }

    func testStopsAtTheNextGraph() {
        let graphs = FormulaGraphs()
        let voice = VoiceSynthesizer(graphs: graphs, table: Self.formulaTable())
        let text = SpokenWords.spoken("Merhaba!")
        XCTAssertThrowsError(try voice.sentence(text, rate: 1, isCancelled: { graphs.calls >= 3 })) {
            XCTAssertEqual($0 as? VoiceError, .cancelled)
        }
        XCTAssertEqual(graphs.calls, 3)
        XCTAssertThrowsError(try voice.sentence(SpokenWords.spoken("\u{1F4A8}"), rate: 1, isCancelled: { false })) {
            XCTAssertEqual($0 as? VoiceError, .unsupportedText)
        }
    }

    func testSilenceIsNoVoice() {
        final class Silent: VoiceGraphs {
            let real = FormulaGraphs()
            func text(ids: [Int32], mask: [Float], letters: Int) throws -> (features: [Float], durations: [Float]) {
                try real.text(ids: ids, mask: mask, letters: letters)
            }
            func align(features: [Float], letterPositions: [Float], framePositions: [Float], allow: [Float],
                       letters: Int, frames: Int) throws -> [Float] { [Float](repeating: 0, count: frames * 224) }
            func step(x: [Float], condition: [Float], bc: [Float], sg: [Float], bias: [Float], frames: Int) throws -> [Float] { x }
            func decode(latents: [Float], masks: [[Float]], frames: Int) throws -> [Float] { [Float](repeating: 0, count: frames * 1_920) }
        }
        XCTAssertThrowsError(try VoiceSynthesizer(graphs: Silent(), table: Self.formulaTable())
            .sentence(SpokenWords.spoken("Merhaba!"), rate: 1, isCancelled: { false })) { XCTAssertEqual($0 as? VoiceError, .badOutput) }
    }

    func testStepTable() {
        XCTAssertNil(VoiceStepTable(data: Data(count: 28_688)), "all zeros are not the table")
        XCTAssertNil(VoiceStepTable(data: Data(count: 10)))
        let table = Self.formulaTable()
        XCTAssertEqual(table.bc(1).first, Float(Double(1_344 % 101) / 101))
        XCTAssertEqual(table.sg(3).count, 448)
    }

    func testPlayedSamples() {
        let own = VoicePlayback.samples([Float](repeating: 0.1, count: 1_000) + [2, -2] + [Float](repeating: 0.1, count: 1_000))
        XCTAssertEqual(own.first, 0)
        XCTAssertEqual(own.last, 0)
        XCTAssertEqual(own[500], 5_964)
        XCTAssertEqual(own[1_000], 32_767)
        XCTAssertEqual(own[1_001], -32_767)
        XCTAssertEqual(VoicePlayback.samples([]), [])
        let wav = VoicePlayback.wavData([1, -2])
        XCTAssertEqual(wav.count, 48)
        XCTAssertEqual([UInt8](wav.suffix(4)), [1, 0, 0xFE, 0xFF])
        XCTAssertEqual([UInt8](wav[24..<28]), [0x40, 0xDD, 0, 0], "56,640 Hz")
        XCTAssertEqual(VoicePlayback.modelSpeed(rate: 1), 0.822, accuracy: 0.001)
        XCTAssertEqual(VoicePlayback.modelSpeed(rate: 9), VoicePlayback.modelSpeed(rate: 1.25))
    }

    // MARK: Order, health, cache

    func testRunPlaysInOrder() {
        var run = VoiceRun(sentences: 2)
        XCTAssertEqual(run.next(waited: 2.4), .wait)
        run.rendered(1)
        XCTAssertEqual(run.next(waited: 2.4), .wait, "the second one does not jump the queue")
        run.rendered(0)
        XCTAssertEqual(run.next(waited: 9), .play(0), "ready beats late")
        run.played(0)
        XCTAssertEqual(run.next(waited: 0), .play(1))
        run.played(1)
        XCTAssertEqual(run.next(waited: 0), .done)
        var nothing = VoiceRun(sentences: 0)
        XCTAssertEqual(nothing.next(waited: 0), .done)
    }

    func testRunGivesUp() {
        var run = VoiceRun(sentences: 4)
        XCTAssertEqual(run.next(waited: 2.5), .system(from: 0, late: true))
        run.failed(1)
        run.rendered(0)
        run.played(0)
        XCTAssertEqual(run.next(waited: 0), .system(from: 1, late: false))
        var second = VoiceRun(sentences: 4, from: 1)
        XCTAssertFalse(second.mayRender(0))
        XCTAssertTrue(second.mayRender(3))
        XCTAssertFalse(VoiceRun(sentences: 4).mayRender(3))
        XCTAssertFalse(second.mayRender(4))
        second.rendered(1)
        second.played(1)
        XCTAssertEqual(second.next(waited: 1.4), .wait)
        XCTAssertEqual(second.next(waited: 1.5), .system(from: 2, late: true))
    }

    func testRunWaitsForTheModel() {
        var run = VoiceRun(sentences: 2)
        XCTAssertEqual(run.next(waited: 2.6, isLoading: true), .wait)
        XCTAssertEqual(run.next(waited: 5, isLoading: true), .wait)
        XCTAssertEqual(run.next(waited: 7.4), .wait, "loaded at 5: now the sentence has its own time")
        XCTAssertEqual(run.next(waited: 7.5), .system(from: 0, late: true))
        run.rendered(0)
        run.played(0)
        XCTAssertEqual(run.next(waited: 1.5, isLoading: true), .system(from: 1, late: true), "only before the first one")
        var never = VoiceRun(sentences: 1)
        XCTAssertEqual(never.next(waited: 7.9, isLoading: true), .wait)
        XCTAssertEqual(never.next(waited: 8, isLoading: true), .system(from: 0, late: true))
    }

    /// What he says at once when the app opens without a forecast or a place.
    func testTheVoiceKnowsTheWordsForNoForecast() {
        let personality = CharacterPersonalityEngine()
        let errors: [WeatherError] = [.network, .invalidResponse, .rateLimited, .missingAPIKey, .outOfForecastRange, .noData]
        let texts = errors.flatMap { personality.unavailableBriefing(reason: $0.turkishExplanation).sentences }
            + personality.locationNeededBriefing(introducing: true).sentences
        for text in texts {
            let pieces = VoiceChunker.pieces(SpokenWords.spoken(text).text, speed: VoicePlayback.modelSpeed(rate: 1))
            XCTAssertFalse(pieces.isEmpty, text)
            XCTAssertTrue(pieces.allSatisfy { VoiceAlphabet.ids($0.text) != nil }, text)
        }
    }

    func testHealth() {
        var h = VoiceHealth()
        h.late(); h.onTime(); h.late()
        XCTAssertTrue(h.isUsable)
        h.late()
        XCTAssertFalse(h.isUsable)
        h.reset()
        XCTAssertFalse(h.warmedUp(seconds: 1.9))
        XCTAssertTrue(h.warmedUp(seconds: 2.1), "measured once more")
        XCTAssertTrue(h.isUsable)
        XCTAssertFalse(h.warmedUp(seconds: 2.1))
        XCTAssertFalse(h.isUsable)
        h.reset()
        h.failed()
        XCTAssertFalse(h.isUsable)
    }

    func testGuardStopsACrashLoop() {
        /// One launch in which the voice starts to work and the app then ends.
        func launch(_ stored: String?, crash: Bool?) -> VoiceGuard {
            var g = VoiceGuard(stored: stored, lastExitWasCrash: crash)
            g.begin()
            return g
        }
        let first = launch(nil, crash: nil)
        let second = launch(first.stored, crash: nil)
        XCTAssertTrue(second.isUsable, "once can be anything")
        XCTAssertFalse(launch(second.stored, crash: true).isUsable)
        XCTAssertTrue(launch(launch(first.stored, crash: false).stored, crash: false).isUsable, "swiped away by the user")
        var good = launch(first.stored, crash: true)
        good.end()
        XCTAssertTrue(launch(good.stored, crash: true).isUsable, "nothing was running")
        good.proven()
        XCTAssertEqual(good.stored, "0 0")
        var off = VoiceGuard(stored: "2 0", lastExitWasCrash: nil)
        XCTAssertFalse(off.isUsable)
        off.reset()
        XCTAssertTrue(off.isUsable)
        for broken in ["", "x", "1", "-3 1", "1 2 3"] { XCTAssertEqual(VoiceGuard(stored: broken, lastExitWasCrash: true).stored, "0 0") }
    }

    func testGuardRemembersASlowPhone() {
        /// One launch in which the phone is too slow.
        func slowLaunch(_ stored: String?) -> VoiceGuard {
            var g = VoiceGuard(stored: stored, lastExitWasCrash: nil)
            g.begin(); g.end()
            g.tooSlow(); g.tooSlow()
            return g
        }
        var last = slowLaunch(nil)
        XCTAssertEqual(last.stored, "0 0 1", "once in a launch")
        for n in 2..<VoiceGuard.slowLaunches {
            last = slowLaunch(last.stored)
            XCTAssertEqual(last.stored, "0 0 \(n)")
            XCTAssertTrue(last.isUsable, "the phone may have been busy")
            XCTAssertFalse(last.hasCrashed)
        }
        var good = VoiceGuard(stored: "1 0 4", lastExitWasCrash: nil)
        good.inTime()
        XCTAssertEqual(good.stored, "1 0", "in a row; a crash is forgiven only after everything was heard")
        good.tooSlow()
        XCTAssertEqual(good.stored, "1 0 1")
        last = slowLaunch(last.stored)
        XCTAssertFalse(last.isUsable)
        var next = VoiceGuard(stored: last.stored, lastExitWasCrash: nil)
        XCTAssertFalse(next.isUsable, "not tried at the next launch either")
        next.reset()
        XCTAssertEqual(next.stored, "0 0")
        let crashed = VoiceGuard(stored: "0 1 2", lastExitWasCrash: true)
        XCTAssertTrue(crashed.hasCrashed)
        XCTAssertEqual(crashed.stored, "1 0 2")
    }

    func testCacheDropsTheOldest() {
        func sentence(_ n: Int) -> VoiceSentence { VoiceSentence(samples: [Int16](repeating: 0, count: n), words: []) }
        var cache = VoiceCache()
        cache.store(sentence(3_000_000), subtitle: "a", rate: 1)
        cache.store(sentence(900_000), subtitle: "b", rate: 1)
        XCTAssertNotNil(cache.sentence("a", rate: 1))
        XCTAssertNil(cache.sentence("a", rate: 1.1))
        cache.store(sentence(200_000), subtitle: "c", rate: 1)
        XCTAssertNil(cache.sentence("a", rate: 1))
        XCTAssertNotNil(cache.sentence("b", rate: 1))
        cache.store(sentence(4_000_001), subtitle: "huge", rate: 1)
        XCTAssertNil(cache.sentence("huge", rate: 1))
        cache.clear()
        XCTAssertNil(cache.sentence("b", rate: 1))
    }
}
