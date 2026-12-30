import XCTest
@testable import PofudukCore

final class SpeechTextNormalizerTests: XCTestCase {
    private func range(of word: String, in text: String) -> PofudukCore.TextRange {
        let r = (text as NSString).range(of: word)
        return PofudukCore.TextRange(location: r.location, length: r.length)
    }

    func testClockTimesAreSpokenAsHours() {
        XCTAssertEqual(SpeechTextNormalizer.spoken("Saat 14.00 civarında yağmur başlaması bekleniyor.").text,
                       "Saat 14 civarında yağmur başlaması bekleniyor.")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Saat 09.30 sonrasında kar ihtimali.").text,
                       "Saat 9 30 sonrasında kar yağışı ihtimali.")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Yarın saat 07.00'ye kadar").text, "Yarın saat 7'ye kadar")
        // "20 5" would be heard as 25, and a bare "0" as nothing at all.
        XCTAssertEqual(SpeechTextNormalizer.spoken("Maç bugün, başlama saati 20.05.").text, "Maç bugün, başlama saati 20 sıfır 5")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Saat 00.00 civarında").text, "Saat sıfır sıfır civarında")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Saat 00.30 civarında").text, "Saat 0 30 civarında")
    }

    /// Phone report: "yüzde 96." was read as an ordinal, "yüzde doksan altıncı".
    func testANumberThatEndsASentenceIsNotReadAsAnOrdinal() {
        func said(_ text: String) -> String { SpeechTextNormalizer.spoken(text).text }
        let subtitle = "Yarın yağış bekleniyor, ihtimali yüzde 96."
        XCTAssertEqual(said(subtitle), "Yarın yağış bekleniyor, ihtimali yüzde 96")
        XCTAssertEqual(said("İhtimali yüzde 40. Şemsiyeni al."), "İhtimali yüzde 40, Şemsiyeni al.")
        XCTAssertEqual(said("Yağmur saat 21.00."), "Yağmur saat 21")
        // Real ordinals keep their full stop.
        for text in ["15. soru finaldir.", "8. günden sonrası yalnız eğilimdir.", "Rakip 1. FC Köln."] { XCTAssertEqual(said(text), text) }
        let spoken = SpeechTextNormalizer.spoken(subtitle)
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "96", in: spoken.text)), range(of: "96", in: subtitle))
    }

    func testAbbreviations() {
        XCTAssertEqual(SpeechTextNormalizer.spoken("UV indeksi 7 seviyesine çıkıyor.").text,
                       "ultraviyole indeksi 7 seviyesine çıkıyor.")
        XCTAssertEqual(SpeechTextNormalizer.spoken("Bölgen için MGM tarafından uyarı yayımlanmış.").text,
                       "Bölgen için Meteoroloji tarafından uyarı yayımlanmış.")
        // Only whole words.
        XCTAssertEqual(SpeechTextNormalizer.spoken("UVA ve MGMX").text, "UVA ve MGMX")
    }

    /// Phone report: snow was read as "kâr" (profit).
    func testSnowIsSaidWithWordsThatMakeItSnow() {
        func said(_ text: String) -> String { SpeechTextNormalizer.spoken(text).text }
        XCTAssertEqual(said("Yarın kar bekleniyor."), "Yarın kar yağışı bekleniyor.")
        XCTAssertEqual(said("Şu sıralar kar var."), "Şu sıralar kar yağışı var.")
        XCTAssertEqual(said("Şu anki kar ara verebilir."), "Şu anki kar yağışı ara verebilir.")
        XCTAssertEqual(said("Kar ve rüzgâr değerleri"), "Kar yağışı ve rüzgâr değerleri")
        XCTAssertEqual(said("; kar ihtimali var ama kesin değil."), "; kar yağışı ihtimali var ama kesin değil.")
        XCTAssertEqual(said("Kar beklendiği için bot iyi olur."), "Kar yağışı beklendiği için bot iyi olur.")
        XCTAssertEqual(said("Hava karlı. Karlı bir gün."), "Hava kar yağışlı. Kar yağışlı bir gün.")
        XCTAssertEqual(said("Karlı bir gün, dikkat! Ali selam gönderdi!"), "Kar yağışlı bir gün, dikkat! Ali selam gönderdi!")
        XCTAssertEqual(said("Yerde 8 santimetre kar gösteriyor."), "Yerde 8 santimetre kar örtüsü gösteriyor.")
        // Already clear, or another word.
        for text in ["Kar yağışı bekleniyor.", "Yarın kar yağacak.", "Karla karışık yağmur bekleniyor.",
                     "Yağmur mu kar mı olacağı belli değil.", "Karar senin.", "Karışık bir gün var.",
                     // A surname, in a clip to share.
                     "Merhaba Ali Karlı, ben Pofuduk!", "Canım Karlı Ailesi, merhaba!", "Merhaba Karlı ve Ayşe, ben Pofuduk!",
                     "Karlı'nın Annesi selam gönderdi!", "Karlı Hanım sana selam gönderdi!", "Ali Karlı seni çok seviyor!"] {
            XCTAssertEqual(said(text), text)
        }
        // The added word keeps the written one highlighted, and what follows stays in step.
        let subtitle = "Şu sıralar kar var."
        let spoken = SpeechTextNormalizer.spoken(subtitle)
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "yağışı", in: spoken.text)), range(of: "kar", in: subtitle))
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "var", in: spoken.text)), range(of: "var", in: subtitle))
    }

    /// Whatever the app says on a snowy day.
    func testTheSnowyBriefingLeavesNoBareSnowWord() throws {
        let now = TestClock.date(hour: 8)
        let analysis = WeatherSummaryEngine().analyze(MockWeatherData.snapshot(.snowy, now: now), now: now)
        let sentences = CharacterPersonalityEngine().briefing(for: analysis).sentences
        let spoken = sentences.map { SpeechTextNormalizer.spoken($0).text }.joined(separator: " ")
        let bare = try NSRegularExpression(pattern: #"\b[Kk]ar(?:lı)?\b(?!\s+(?:yağ|örtüsü|olarak|mı)\w*)"#)
        XCTAssertTrue(spoken.contains("kar yağış"), spoken)
        XCTAssertNil(bare.firstMatch(in: spoken, range: NSRange(location: 0, length: (spoken as NSString).length)), spoken)
    }

    func testTextWithoutRulesIsUnchanged() {
        let s = "İstanbul'da şu an 15 derece, hava parçalı bulutlu."
        let spoken = SpeechTextNormalizer.spoken(s)
        XCTAssertEqual(spoken.text, s)
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "derece", in: s)), range(of: "derece", in: s))
    }

    func testSpokenWordRangesMapBackToSubtitle() {
        let subtitle = "Saat 14.00 civarında UV indeksi yükseliyor."
        let spoken = SpeechTextNormalizer.spoken(subtitle)
        XCTAssertEqual(spoken.text, "Saat 14 civarında ultraviyole indeksi yükseliyor.")
        // Words before, inside and after replacements land on the right subtitle words.
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "Saat", in: spoken.text)), range(of: "Saat", in: subtitle))
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "14", in: spoken.text)), range(of: "14.00", in: subtitle))
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "civarında", in: spoken.text)), range(of: "civarında", in: subtitle))
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "ultraviyole", in: spoken.text)), range(of: "UV", in: subtitle))
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "yükseliyor", in: spoken.text)), range(of: "yükseliyor", in: subtitle))
    }

    func testQuizSignsAndUnitsAreWrittenOut() {
        let cases = [
            "−5 °C ile 12 − 13": "eksi 5 °C ile 12 eksi 13",
            "500 hPa'da CAPE 1800 J/kg, hız 60 m/s'dir.": "500 hektopaskal'da CAPE 1800 jul bölü kilogram, hız 60 metre bölü saniye'dir.",
            "√(2×CAPE) ≈ 5-6 × Δx": "karekök (2çarpıCAPE) yaklaşık 5-6 çarpı delta x",
            "Birim 10⁻⁵ s⁻¹, θe": "Birim 10 üzeri eksi 5 bölü saniye, teta e",
        ]
        for (written, said) in cases {
            XCTAssertEqual(SpeechTextNormalizer.spoken(written).text, said)
        }
        let subtitle = "Hava −5 °C olur."
        let spoken = SpeechTextNormalizer.spoken(subtitle)
        XCTAssertEqual(spoken.subtitleRange(for: range(of: "olur", in: spoken.text)), range(of: "olur", in: subtitle))
    }

    func testPreferencesFromOlderVersionKeepTheirValues() throws {
        // Saved before `voiceTone` existed.
        let old = #"{"style":"playful","briefingLength":"short","speechRateMultiplier":1.1,"subtitleSize":"large"}"#
        let p = try JSONDecoder().decode(UserPreferences.self, from: Data(old.utf8))
        XCTAssertEqual(p.style, .playful)
        XCTAssertEqual(p.briefingLength, .short)
        XCTAssertEqual(p.speechRateMultiplier, 1.1)
        XCTAssertEqual(p.subtitleSize, .large)
        XCTAssertEqual(p.voiceTone, .pofuduk)
        XCTAssertNil(p.favouriteClubId)
        XCTAssertTrue(p.realisticVoice, "on until the user turns it off")

        var changed = p
        changed.voiceTone = .natural
        changed.favouriteClubId = "Q6601875"
        changed.realisticVoice = false
        let roundTrip = try JSONDecoder().decode(UserPreferences.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(roundTrip, changed)
        XCTAssertEqual(VoiceTone.natural.pitchMultiplier, 1.0)
    }
}
