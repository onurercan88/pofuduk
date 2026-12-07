import XCTest
@testable import PofudukCore

/// TEMPORARY, goes with `VoiceTest`.
final class VoiceTestTests: XCTestCase {
    func testOnlyTheExactCommandStartsIt() {
        for asked in ["ses testi", "Ses testi.", " SES TESTİ "] {
            XCTAssertEqual(VoiceTest.briefing(for: asked)?.sentences, VoiceTest.sentences, asked)
        }
        XCTAssertNil(VoiceTest.briefing(for: "yarın hava nasıl"))
        XCTAssertNil(VoiceTest.briefing(for: "ses testi yap"))
    }

    func testTheAttemptsReachTheVoiceAsWritten() {
        for sentence in VoiceTest.sentences {
            XCTAssertEqual(SpeechTextNormalizer.spoken(sentence).text, sentence)
        }
        XCTAssertEqual(VoiceTest.sentences.compactMap { VoiceTest.ipa(for: $0)?.word }, ["kar"])
        XCTAssertEqual(VoiceTest.ipa(for: VoiceTest.sentences[3])?.notation, "kɑɾ")
        XCTAssertNil(VoiceTest.ipa(for: VoiceTest.sentences[0]), "the first one is what the app says today")
    }
}
