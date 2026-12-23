import AVFoundation
import XCTest
import PofudukCore
@testable import Pofuduk

/// The real model, in the app as it is shipped. `AUDIT:` lines show up in the CI log.
@MainActor
final class LiteRTVoiceGraphsTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var megabytes: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) / 1_048_576 : -1
    }

    /// The same sentence was rendered on the PC with the model's own code (`tools/voice/golden.py`).
    func testSoundsLikeTheReference() async throws {
        let files = try XCTUnwrap(VoiceFiles.bundled, "The model is not in the app")
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "voice-sentence", withExtension: "bin"))
        let reference = try Data(contentsOf: url).withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Int16(littleEndian: $0) } }

        var report = ["\(megabytes) MB before"]
        let voice = RealisticVoice(files: files, folder: folder)
        func say(_ text: String) async throws -> VoiceSentence {
            let started = ContinuousClock.now
            let sentence = try await voice.render(SpokenWords.spoken(text), rate: 1)
            let seconds: Double = (ContinuousClock.now - started) / .seconds(1)
            report.append(String(format: "%.2f s, %d MB", seconds, megabytes))
            return sentence
        }
        let own = try await say("Ankara'da şu an 6 derece, hava bulutlu.")
        _ = try await say("Merhaba! Ben Pofuduk.")
        _ = try await say("Öğleden sonra yağmur bekleniyor, dışarı çıkarsan yanına şemsiye almanı öneririm, akşam da hava serin olacak.")
        _ = try await say("Bugün en yüksek sıcaklık 12 derece, en düşük 4 derece.")

        XCTAssertEqual(own.samples.count, reference.count)
        var signal = 0.0, error = 0.0
        for (mine, theirs) in zip(own.samples, reference) {
            let wanted = Double(theirs), difference = Double(mine) - wanted
            signal += wanted * wanted
            error += difference * difference
        }
        let ratio = 10 * log10(signal / max(error, 1))
        XCTAssertGreaterThan(ratio, 30, "not the same voice")
        XCTAssertTrue(voice.isUsable)

        voice.release()
        for _ in 0..<200 where voice.isLoaded { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(voice.isLoaded)
        try await Task.sleep(for: .milliseconds(200))
        let steps = report.joined(separator: "; ")
        print("AUDIT: voice \(Int(ratio.rounded())) dB; \(steps); \(megabytes) MB after")
    }

    /// 56,640 samples a second is no usual rate.
    func testThePlayerTakesThisSampleRate() throws {
        let samples = (0..<VoicePlayback.playbackRate).map { (i: Int) -> Int16 in Int16(8_000 * sin(Double(i) / 20)) }
        let player = try AVAudioPlayer(data: VoicePlayback.wavData(samples))
        XCTAssertEqual(player.duration, 1, accuracy: 0.01)
        XCTAssertEqual(player.format.sampleRate, 56_640)
        XCTAssertTrue(player.prepareToPlay())
    }

    func testTheLicencesAreInTheApp() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "Licenses", withExtension: nil))
        for name in ["bildirimler.txt", "LiteRT-LICENSE.txt", "LiteRT-THIRD_PARTY_NOTICE.txt"] {
            XCTAssertGreaterThan(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).count, 500, name)
        }
    }
}
