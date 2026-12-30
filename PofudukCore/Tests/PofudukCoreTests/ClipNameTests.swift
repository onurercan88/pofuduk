import XCTest
@testable import PofudukCore

/// The names in a clip (Android `ClipNameTest`, with the same lists).
final class ClipNameTests: XCTestCase {
    private func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Common in Turkey, and those that come close to a word of the lists.
    private lazy var first = words("""
        Mehmet Mustafa Ahmet Ali Hüseyin Hasan İbrahim İsmail Osman Yusuf Murat Ömer Ramazan Halil Süleyman Abdullah Mahmut Recep Salih Fatih
        Kadir Emre Hakan Adem Kemal Yaşar Bekir Musa Metin Orhan Bayram Serkan Mesut Selim Cemal Onur Burak Gökhan Volkan Uğur Sinan Cengiz
        Tuncay Tolga Barış Deniz Can Cem Eren Kaan Mert Berk Berkay Arda Alperen Yiğit Efe Kerem Emir Ömür Çınar Poyraz Aras Toprak Rüzgar
        Göktuğ Göktürk Oğuz Oğuzhan Umut Ufuk Levent Bülent Ercan Erdem Erkan Erdal Ferhat Fırat Halit Harun İlhan İlker İsmet Kenan Koray
        Malik Mikail Nihat Okan Oktay Ozan Özgür Rıza Sabri Sait Sedat Semih Serdar Soner Şükrü Tahsin Tamer Tarık Tayfun Turgut Ünal Vedat
        Veli Yavuz Zafer Ziya Şeref Şakir Şahin Niyazi Hikmet Hayri Cihan Ammar Amir Emin Toros Oruç Doruk Işık Asım Sıddık Atakan Batuhan
        Fatma Ayşe Emine Hatice Zeynep Elif Meryem Şerife Zehra Sultan Hanife Merve Havva Zeliha Esra Fadime Özlem Hacer Yasemin Hülya
        Melek Rabia Leyla Kübra Sevgi Dilek Büşra Songül Aysel Filiz Sevim Gülsüm Aynur Tuğba Sibel Derya Hayriye Ayten Cemile Emel Aslı
        Pınar Gamze Ebru Seda Ece Ecrin Defne Nehir Azra Asya Eylül Duru Mira Ela Ada Nisa Hiranur Beren Miray Zümra Lina Masal İpek İrem
        İnci İdil Işıl Işın Ilgın Irmak Itır Çağla Çiğdem Canan Damla Didem Dilara Fulya Funda Gonca Gül Gülay Güler Hande Hilal Jale Lale
        Meltem Mine Müge Nazlı Nermin Nesrin Neşe Nilgün Nil Nuray Oya Perihan Pelin Piraye Rana Selin Sema Serap Sıla Sıdıka Simge Suna
        Şebnem Şule Tülay Ümmü Ülkü Vildan Yonca Yeliz Zerrin Hasibe Amine Asude Asiye Sakine Safiye Naciye Hasret Bahar Nazik Naz
        Amin Yara Eşe Ayışın Nazile
        """)
    private lazy var last = words("""
        Yılmaz Kaya Demir Çelik Şahin Yıldız Yıldırım Öztürk Aydın Özdemir Arslan Doğan Kılıç Aslan Çetin Kara Koç Kurt Özkan Şimşek Polat
        Özcan Korkmaz Çakır Erdoğan Yavuz Can Acar Şen Aktaş Güler Yalçın Güneş Bozkurt Bulut Keskin Ünal Turan Gül Özer Işık Kaplan Avcı
        Sarı Tekin Taş Köse Yüksel Ateş Aksoy Coşkun Bilgin Uysal Ak As Al Er Öz Kar Karlı Karaca Kartal Koyuncu Koyun Koyunoğlu Topal Top
        Topçu Böcek Çakal Şişman Deli Delice Dal Sak Sakallı Aptullah Pekcan Biçer Bilir Bingöl Pusat Pala Göçmen Gözübüyük Oskay Ocak Okur
        Osmanoğlu Orusbay Tırpan Timur Turgutlu Tiryaki Erim Eren Erdem Akın Akman Amanoğlu İtmez İter Malkoç Malatyalı Sikorski Şık Öcal
        Çıplak Hıdır Hıncal Hırçın Namık Onursal Suzan Fakir Fuat Penbe Seksen Sezer Sönmez Kopuz Köprülü Esenoğlu İbrahimoğlu Gavaz Gümüş
        """)

    private func refusal(_ typed: String) -> ClipName.Refusal? { ClipName.check(typed).refusal }

    func testRealNamesAreFine() {
        XCTAssertGreaterThan(Set(first).count, 240)
        for name in Set(first + last) { XCTAssertEqual(ClipName.check(name).name?.text, name) }
        for name in ["Pınar", "Işık", "Toros", "Amina", "Şık", "Göksu"] { XCTAssertEqual(ClipName.check(name).name?.text, name) }
        for name in ["Alex", "Max", "Dick", "Niger", "Ångström", "François", "Zoë", "Søren", "Łukasz", "Əli", "Weiß", "Nguyễn", "Anne-Marie",
                     "O'Neill", "D'Angelo", "McDonald", "Takeshita", "Rakshit", "Jean Pierre", "Ayşe'nin Annesi", "Yılmaz Ailesi", "Ayşe ve Ali",
                     "Amina Korkmaz", "Amina Koyuncu", "Toros Bulut", "Toros Pusat", "Ahmet Şık", "Mahsa Amini", "Kofi Annan", "Ayşe Nur", "Mustafa K",
                     "Amina Koyun", "Mina Koyuncu", "Kaan Çiğdem", "Kaancığım", "Hakancığım", "İslamcık", "Ayıcık", "Işık Erim",
                     "Işık Timur", "Şıkoğlu", "Böke", "Öçal", "Dokuzoğlu", "Taşağıl", "Gül Taş Aksu", "Gül Taş Akın", "Ana Nisa", "Bob",
                     "Margot", "Picasso", "Fukuda", "Assad", "Sikorska", "Gottfried", "Torospınar", "Karlı Ailesi", "Abbas Sönmez", "Götürücü", "Piçak",
                     "Muhammed Amin Işık", "Ay Işın", "Yara Gün", "Yara Aksu", "Eşe Gün", "Mina Koyama", "Ayşe Dolu", "Katılmış", "Katılan",
                     "Hitit", "Hırslı", "Kati Lin", "K Atilla"] {
            XCTAssertEqual(ClipName.check(name).name?.text, name, "\(refusal(name).map { "\($0)" } ?? "")")
        }
    }

    /// Two innocent words must not make a swear word together. Without `check`, which would take five times as long.
    func testEveryFirstNameGoesWithEverySurname() {
        let small = { (name: String) in name.lowercased(with: Locale(identifier: "tr_TR")) }
        let first = first.map { (small($0), ClipName.fold($0)) }, last = last.map { (small($0), ClipName.fold($0)) }
        let lock = NSLock()
        var refused: [String] = []
        DispatchQueue.concurrentPerform(iterations: first.count) { i in   // 30 000 pairs
            let one = first[i]
            for other in last where ClipName.isUnfit([one.0, other.0], [one.1, other.1]) { lock.withLock { refused.append("\(one.0) \(other.0)") } }
        }
        XCTAssertEqual(refused, [])
        XCTAssertTrue(ClipName.isUnfit(["sik", "tir"], ["sik", "tir"]))
    }

    func testSpacesAndCapitals() {
        for (typed, name) in [
            "ışıl": "Işıl", "ibrahim": "İbrahim", "IŞIL": "Işıl", "İBRAHİM": "İbrahim", "Ibrahim": "İbrahim", "IBRAHIM": "İbrahim",
            "Ilhami": "İlhami", "Islam": "İslam", "Idris": "İdris", "Inayet": "İnayet", "Ibo": "İbo", "Isfendiyar": "İsfendiyar",
            "  ayşe   nur ": "Ayşe Nur", "ÇAĞRI": "Çağrı", "şükrü": "Şükrü", "ömer": "Ömer", "ümit": "Ümit", "Ian": "Ian",
            "anne-marie": "Anne-Marie", "o’neill": "O'Neill", "AYŞE'NİN annesi": "Ayşe'nin Annesi", "McDonald": "McDonald",
            "Ayşe Ve Ali": "Ayşe ve Ali", "Ayşe-": "Ayşe", "'Ayşe'": "Ayşe", "Ayşe - Nur": "Ayşe Nur", "Ali--Can": "Ali-Can",
            "Ays\u{327}e": "Ayşe", "Ay\u{200B}şe\u{200E}": "Ayşe", "Ayşe\u{A0}Nur\n": "Ayşe Nur", "a": nil, "": nil,
        ] as [String: String?] {
            XCTAssertEqual(ClipName.check(typed).name?.text, name, typed)
        }
    }

    func testNothingTypedIsNoMistake() {
        for typed in ["", " ", "\n", "-", " ' "] { XCTAssertEqual(ClipName.check(typed), ClipName.check(""), typed) }
        XCTAssertNil(ClipName.check("").name)
        XCTAssertNil(refusal(""))
    }

    func testOnlyAFewLetters() {
        for typed in ["Ayşe1", "Ayşe!", "Ali, seni", "Ayşe ❤️", "ali@site", "http://a.b", "Али", "عمر", "Ａｌｉ", "A\u{336}li", "Ali_Can", "“Ali”"] {
            XCTAssertEqual(refusal(typed), .letters, typed)
        }
        XCTAssertEqual(refusal("A"), .tooShort)
        XCTAssertEqual(refusal("a-"), .tooShort)
        XCTAssertNil(refusal("Su"))
        XCTAssertNil(refusal("Abdurrahman Muhammed Can"), "24")
        XCTAssertEqual(refusal("Abdurrahman Muhammed Emin"), .tooLong, "25")
        XCTAssertEqual(refusal("Yarın bize gel olur"), .tooLong, "four words")
        XCTAssertEqual(refusal(String(repeating: "Ali ", count: 50_000)), .tooLong)
    }

    func testNoSwearWords() {
        for typed in words("""
            am amk AMK aq amq amına amcık amcığa amk'ye sik SİK siktir sİkTiR siiiktiiir siqtir sikdir hassiktir sikeyim sikerim sikiş sikik
            göt GÖT götveren götün piç PİÇ piçin pıç oç orospu Orospu OROSPU oruspu orosbu orrospuu piçkurusu yarak yarrak yarrağım taşak daşşak
            ibne ipne İBNE gavat godoş puşt kahpe kaltak sürtük fahişe kaşar pezevenk pezeveng yavşak kancık ananı anan ananısikeyim avradını
            salak aptal gerizekalı gerzek mal manyak dangalak şerefsiz haysiyetsiz namussuz onursuz pislik bok sıçan-bok it köpek eşek eşşek
            eşşoğlueşek domuz öküz hayvan ayı kıro sapık tecavüzcü katil terörist Allah şeytan azrail ölüm pkk fetö hitler penis porno sex
            fuck FUCK fuuuck fucker motherfucker shit bitch asshole ass cunt whore slut nigger nigga faggot bastard pussy dickhead wanker
            Amınakoduğum Amınakodum Aminakodum aminakodugum AMINAKOYIM amcıkağızlı Amınoğlu Piçoğlu piçoğlupiç PİÇLER Kahpeoğlu Puştoğlu
            Gavatoğlu Yarrakkafa Yarrakkafalı yarrağımı Götkafa Götlük götten sikkafalı sikiyorum siktiğimin sqerim ananıskm Bokkafa
            Şıllık Yosma taşağım salağım yavşağın Gerizekalılar manyaksın şerefsizoğlu itoğluit eşşekoğlu Aliorospu Orospuali Ayşesalak Alipiç Piçali Aligötü
            Blowjob bitches
            Siğtir Sigtir Sihtir Sictir Sikdiğimin Sıçtığımın Cocks Retards Fags Naziler Teröristler Katiller Hırsızlar Pkklı Hitlerci Hırsız
            """) where typed != "sıçan-bok" {
            XCTAssertEqual(refusal(typed), .unfit, typed)
        }
        for typed in ["s ik", "s i k", "si-k", "s'ik", "am k", "a m k", "or ospu", "oros pu", "sik tir git", "siktir git", "geri zekalı", "Ali salak",
                      "salak Ali", "orospu çocuğu", "amına koyayım", "amina koyim", "it oğlu it", "o ç", "piç kurusu", "göt lek", "f u ck",
                      "fuck you", "ass hole", "Ayşe'nin götü", "sıçan-bok", "ananı sikeyim", "s\u{200B}ik", "ş erefsiz",
                      "Amina Kodum", "Amina Koydum", "Amina Koyduk", "Amina Koy", "Amina Kodugumun", "AMINA KODUM", "amina-koyim",
                      "Mina Koyim", "Onur Amina Kodum", "am ınakodum", "amına sokayım", "amuna goyim", "piç oğlu", "Ali Piçoğlu",
                      "malın teki", "ibnenin evladı", "geri zekalısın", "gav atoğlu", "yarrağımı ye", "Siktirgit Ali", "Suck My Dick",
                      "Fuk You", "fak yu", "my dick",
                      "Mına Koyum", "Mina Koyum", "Amna Koyum", "Amina Koyum", "Amina Koycam", "Amina Koyucam", "Amina Sokam", "Amina Sokucam",
                      "Siğtir Git", "Sigtir Git", "Sihtir Git", "Sictir Git", "Amini Sikeyim", "Ağzına Sıçtığım", "Ağzına Sıçam",
                      "Annenin Ami", "Bacinin Ami", "Annenin Amı", "Ermeni Dölü"] {
            XCTAssertEqual(refusal(typed), .unfit, typed)
        }
    }

    // MARK: What is said with them

    private let now = TestClock.date(hour: 20)

    private func clip(_ recipient: ClipRecipient, _ receiver: String = "", _ sender: String = "") throws -> WeatherClip {
        let tomorrow = DailyForecast(date: TestClock.date(hour: 0, day: 15), minTemperature: 8, maxTemperature: 15, condition: .cloudy)
        return try XCTUnwrap(WeatherClipEngine().clip(of: TestClock.snapshot(hourly: [], now: now, daily: [tomorrow]), for: recipient, now: now,
                                                      receiver: ClipName.check(receiver).name, sender: ClipName.check(sender).name))
    }

    func testBothNames() throws {
        let weather = "Yarın İstanbul'da hava bulutlu, en fazla 15 derece.", advice = "Güzel bir gün seni bekliyor!"
        let expected: [(ClipRecipient, [String])] = [
            (.everyone, ["Merhaba Ayşe, ben Pofuduk!", "Onur selam gönderdi!", weather, advice, ClipRecipient.everyone.invitation]),
            (.mother, ["Anneciğim, merhaba!", "Onur sana selam gönderdi!", weather, advice, "Onur seni çok seviyor!", ClipRecipient.mother.invitation]),
            (.father, ["Babacığım, merhaba!", "Onur sana selam gönderdi!", weather, advice, "Onur seni çok seviyor!", ClipRecipient.father.invitation]),
            (.lovedOne, ["Canım Ayşe, merhaba!", "Onur sana selam gönderdi!", weather, advice, "Onur seni çok seviyor!",
                         ClipRecipient.lovedOne.invitation]),
            (.friend, ["Canım arkadaşım Ayşe, merhaba!", "Onur sana selam gönderdi!", weather, advice, "Kendine iyi bak!",
                       ClipRecipient.friend.invitation]),
        ]
        XCTAssertEqual(expected.map(\.0), ClipRecipient.allCases)
        for (recipient, sentences) in expected { XCTAssertEqual(try clip(recipient, "ayşe", "onur").sentences, sentences) }
        XCTAssertEqual(ClipRecipient.allCases.filter(\.takesName), [.everyone, .lovedOne, .friend])
    }

    func testOneNameOrNone() throws {
        XCTAssertEqual(try clip(.lovedOne, "Ayşe").sentences.first, "Canım Ayşe, merhaba!")
        XCTAssertEqual(try clip(.lovedOne, "Ayşe").sentences.suffix(2), ["Seni çok seviyorum!", ClipRecipient.lovedOne.invitation])
        XCTAssertEqual(try clip(.everyone, "", "Onur").sentences.prefix(2), ["Merhaba, ben Pofuduk!", "Onur selam gönderdi!"])
        let today = ["Merhaba, ben Pofuduk!", "Anneciğim, merhaba!", "Babacığım, merhaba!", "Canım, merhaba!", "Canım arkadaşım, merhaba!"]
        for (recipient, greeting) in zip(ClipRecipient.allCases, today) {
            let sentences = try clip(recipient).sentences
            XCTAssertEqual(sentences.first, greeting)
            XCTAssertEqual(sentences.count, recipient == .everyone ? 4 : 5)
        }
    }

    // MARK: The voice

    private func spoken(_ sentence: String) -> String {
        let text = SpokenWords.spoken(sentence)
        let pieces = VoiceChunker.pieces(text.text, speed: VoicePlayback.modelSpeed(rate: 1))
        XCTAssertFalse(pieces.isEmpty, sentence)
        XCTAssertTrue(pieces.allSatisfy { VoiceAlphabet.ids($0.text) != nil }, sentence)
        return text.text
    }

    /// Nothing in between takes them for a unit, an abbreviation or the weather.
    func testTheVoiceSaysTheNamesAsTheyAre() throws {
        // All five sentences for those near a word of the weather, one of them for every other name.
        let near = ["Kar", "Karlı", "Ahmet Karlı", "Karlı Ailesi", "Karlı Hanım", "Karlı ve Ayşe", "Ayşe ve Ali", "Yılmaz Ailesi", "Bulut", "Yağmur"]
        for (i, typed) in (near + Set(first + last).subtracting(near).sorted()).enumerated() {
            let name = try XCTUnwrap(ClipName.check(typed).name), small = typed.lowercased(with: Locale(identifier: "tr_TR"))
            let sentences = [
                (ClipRecipient.everyone.greeting(name), "merhaba \(small), ben pofuduk!"),
                (ClipRecipient.everyone.regards(from: name), "\(small) selam gönderdi!"),
                (ClipRecipient.lovedOne.greeting(name), "canım \(small), merhaba!"),
                (ClipRecipient.lovedOne.regards(from: name), "\(small) sana selam gönderdi!"),
                (try XCTUnwrap(ClipRecipient.lovedOne.farewell(from: name)), "\(small) seni çok seviyor!"),
            ]
            for (j, (sentence, said)) in sentences.enumerated() where i < near.count || i % 5 == j { XCTAssertEqual(spoken(sentence), said) }
        }
        XCTAssertEqual(spoken("Merhaba Anne-Marie, ben Pofuduk!"), "merhaba anne marie, ben pofuduk!")
        XCTAssertEqual(spoken("Ayşe'nin Annesi selam gönderdi!"), "ayşe'nin annesi selam gönderdi!")
    }

    /// Whatever letter a name may have, the voice has a sound for it.
    func testTheVoiceKnowsEveryLetterOfAName() throws {
        var letters = 0
        for value in UInt32(0x41)...0x1EFF {
            guard let scalar = Unicode.Scalar(value), let name = ClipName.check("\(scalar)ay\(scalar)").name else { continue }
            letters += 1
            XCTAssertTrue(spoken("Merhaba \(name.text), ben Pofuduk!").hasSuffix(", ben pofuduk!"), name.text)
        }
        XCTAssertGreaterThan(letters, 600)
        XCTAssertEqual(SpokenWords.spoken("Merhaba Ayşe Nur, ben Pofuduk!").words.count, 5)
    }
}
