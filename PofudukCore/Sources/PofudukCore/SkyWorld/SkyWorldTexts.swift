import Foundation

/// One short card of what a game teaches. Plain, careful sentences: nothing is promised that is not known.
public struct SkyInfoCard: Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let text: String

    public init(id: String, title: String, text: String) {
        self.id = id
        self.title = title
        self.text = text
    }
}

/// Everything Pofuduk says in the Sky World. Spoken arrays are exactly what is shown as the caption.
/// Nothing here shames a player; a miss is met with encouragement or an explanation.
public enum SkyWorldTexts {
    public static let worldTitle = "Pofuduk'un Gökyüzü Dünyası"
    public static let squareTitle = "Gökyüzü Meydanı"

    // MARK: Invitation (home screen)

    public static let invitation = ["Hey!", "Sana göstermek istediğim çok güzel bir yer var.",
                                    "Benimle Gökyüzü Dünyası'nı keşfetmek ister misin?"]
    public static let acceptButton = "Hadi keşfedelim!"
    public static let declineButton = "Şimdi değil"
    public static let declined = ["Tamam! Ne zaman istersen buradayım.", "Gökyüzü Dünyası seni bekleyecek."]
    public static let accepted = ["Yaşasın! Hadi gidelim!"]
    /// On the loading picture while the world is made (shown, not spoken).
    public static let loading = "Gökyüzü Dünyası hazırlanıyor…"
    /// The older, smaller game stays one tap away in the same bubble.
    public static let quickGameButton = "Hızlı oyun: Hava Macerası"

    // MARK: Square

    public static let welcome = ["Gökyüzü Meydanı'na hoş geldin!",
                                 "Etrafımızda beş yüzen ada var. Birine dokun, oraya birlikte gidelim."]
    public static let welcomeBack = ["Tekrar hoş geldin!", "Bugün hangi adaya gidelim?"]
    public static let backToSquare = ["Meydana döndük. Başka bir ada seçebilirsin."]
    /// Back on the island's card after a round there.
    public static let afterGame = ["Bir daha oynayalım mı?", "İstersen meydana dönüp başka bir ada seçebiliriz."]
    public static let exitButton = "Ana ekrana dön"
    public static let playButton = "Oyna"
    public static let listTitle = "Adalar"
    public static let bestScoreLabel = "En yüksek puan"
    public static let noScoreYet = "Henüz yok"

    public static func islandIntro(_ island: SkyIsland) -> [String] {
        switch island {
        case .sun: return ["Burası Güneş Adası!", "Sıcacık bir yer. Parlayan yıldızları toplayacağız."]
        case .rainforest: return ["Burası Yağmur Ormanı!", "Minik bir su damlasının yolculuğuna yardım edeceğiz."]
        case .snow: return ["Burası Karlı Dağlar!", "Kar tanesi parçalarını birleştireceğiz. Üşüme, atkım bende!"]
        case .storm: return ["Burası Fırtına Vadisi!", "Biraz gürültülü ama çok eğlenceli. Hazırsan yıldırımlardan kaçalım!"]
        case .rainbow: return ["Burası Gökkuşağı Adası!", "Fırtına renkleri dağıtmış. Onları yerine koymamıza yardım eder misin?"]
        }
    }

    // MARK: In games (every game)

    /// An island whose game is not ready yet says so honestly.
    public static func comingSoon(_ game: SkyGame) -> [String] {
        ["\(game.title) çok yakında hazır olacak!", "Şimdilik öteki adalar seni bekliyor."]
    }

    public static let hintOffer = "İpucu ister misin?"
    public static let paused = "Biraz dinlenelim mi?"
    public static let resume = "Devam et"
    public static let quit = "Meydana dön"
    public static let playAgain = "Tekrar oyna"

    public static let praise = ["Harika gidiyorsun!", "Çok güzel!", "Süpersin!", "Tam isabet!"]
    public static let encouragement = ["Olsun, bir daha deneyelim!", "Çok yaklaştın, tekrar deneyelim mi?",
                                       "Her denemede biraz daha iyi oluyoruz!"]

    public static func result(completed: Bool, tier: SkyTier) -> [String] {
        guard completed else { return ["Bu kez olmadı ama güzel denedin.", "İstersen birlikte bir daha deneyelim."] }
        switch tier {
        case .gold: return ["Muhteşem! Hiç takılmadan başardın.", "Seninle oynamak çok güzel!"]
        case .silver: return ["Çok güzel! Başardık.", "Bir dahaki sefere daha da iyi olabilir."]
        default: return ["Başardık! Birlikte çok güzel iş çıkardık."]
        }
    }

    public static func newBadge(_ badge: SkyBadge) -> [String] {
        ["Yeni bir rozet kazandın: \(badge.name)!"]
    }

    /// Said with a new accessory and written on the result card.
    public static let wearHint = "İstersen karakter ekranından takabilirsin."

    public static func newAccessory(_ item: SkyAccessory) -> [String] {
        ["Yeni bir aksesuar açtın: \(item.name)!", wearHint]
    }

    public static func levelUp(_ level: Int) -> [String] { ["Seviye atladın! Şimdi \(level). seviyedesin."] }

    /// What Pofuduk adds after a round's words when something new was earned (nothing new: nothing to add).
    public static func rewardNews(_ outcome: SkyRewardOutcome, for result: SkyGameResult) -> [String] {
        var lines = SkyScoreGoal.isReached(by: result) ? [goalReachedLine] : []
        lines += outcome.newBadges.flatMap { newBadge($0) }
        lines += outcome.newAccessories.map { newAccessory($0)[0] }
        if let item = outcome.newAccessories.first { lines += newAccessory(item).dropFirst() }
        if outcome.leveledUp { lines += levelUp(outcome.levelAfter) }
        return lines
    }

    /// Shown with VoiceOver on in the flying games.
    public static let guideRule = "VoiceOver açıkken yolu söylerim: söylediğim yöne bir kez dokun, boşluğa gideriz."

    // MARK: Usta's score goal

    public static func goalRule(_ points: Int) -> String { "Usta hedefi: \(points) puan." }
    public static let goalReachedLine = "Usta hedefine ulaştın!"

    /// How long words said during a round stay on screen: at least four seconds, longer for longer lines (about
    /// thirteen characters a second, an easy reading pace).
    public static func captionSeconds(for lines: [String]) -> TimeInterval {
        max(4, Double(lines.joined(separator: " ").count) / 13)
    }

    // MARK: Storm Valley

    public static let stormRules: [String] = [
        "Parmağını sağa sola sürükle ya da oklara dokun.",
        "Yıldırımın düşeceği yer önce parlar: oradan uzaklaş.",
        "Dolu tanelerinden ve gezgin bulutlardan kaç.",
        "Yıldız, güneş, şemsiye kalkanı ve koruyucu enerji topla."
    ]
    public static let stormStart = ["Fırtına Vadisi'nde hazır mıyız?", "Yıldırımlar çok gürültülü ama merak etme, ben yanındayım!"]
    public static let stormWarning = "Dikkat!"
    public static let stormShieldGained = ["Şemsiye kalkanı! Bir kez korur."]
    public static let stormShieldUsed = ["Kalkanım seni korudu!"]
    public static let stormHit = ["Hop! Sorun değil."]
    public static let stormEnergyGained = ["Koruyucu enerji! Kısa süre korunuyorsun."]
    /// Said after a bump in a mode with lives, so a lost one is heard and read, not only seen.
    public static func livesLeft(_ count: Int) -> String { "\(count) can kaldı." }
    public static let stormDisclaimer = "Oyundaki yıldırımlar kurgusaldır; gerçek bir hava uyarısı değildir."

    public static let stormInfoCards: [SkyInfoCard] = [
        SkyInfoCard(id: "storm.lightning", title: "Yıldırım nedir?",
                    text: "Yıldırım, fırtına bulutlarında biriken elektriğin boşalmasıdır. Önce çakar, sonra gök gürültüsünü duyarız."),
        SkyInfoCard(id: "storm.hail", title: "Dolu nasıl oluşur?",
                    text: "Güçlü fırtına bulutlarında buz tanecikleri yükselip alçalarak büyüyebilir. Yeterince ağırlaşınca dolu olarak yere düşer."),
        SkyInfoCard(id: "storm.wind", title: "Rüzgâr neden eser?",
                    text: "Rüzgâr, havanın yüksek basınçlı yerden alçak basınçlı yere doğru hareketidir."),
        SkyInfoCard(id: "storm.storm", title: "Fırtına nedir?",
                    text: "Fırtına; kuvvetli rüzgâr, yağmur ya da dolu ve bazen yıldırımla birlikte gelen şiddetli hava olayıdır."),
        SkyInfoCard(id: "storm.safety", title: "Gerçek fırtınada ne yapmalı?",
                    text: "Gerçek bir fırtınada kapalı ve sağlam bir yerde kal; ağaç altında ve açık alanda bekleme. Resmî uyarılar için Meteoroloji'nin duyurularına bak.")
    ]

    /// A short spoken line for each info card, shown while a round loads or after it.
    public static func stormFact(at index: Int) -> SkyInfoCard {
        stormInfoCards[((index % stormInfoCards.count) + stormInfoCards.count) % stormInfoCards.count]
    }

    // MARK: Sun Island

    public static let starRules: [String] = [
        "Parmağını istediğin yöne sürükle ya da oklara dokun.",
        "Yıldızları ve güneş parçacıklarını topla; yıldız dizisi açık yolu gösterir.",
        "Fırtına bulutlarından, balonlardan ve uçurtmalardan uzak dur.",
        "Gökkuşağını yakalarsan puanlar bir süre ikiye katlanır."
    ]
    public static let starStart = ["Güneş Adası'nda yıldız avı!", "Parlayan yıldızları birlikte toplayalım."]
    public static let starRainbow = ["Gökkuşağı zamanı! Puanlar iki kat."]
    public static let starHit = ["Ups! Devam edelim."]

    /// What Pofuduk says when the flight is over.
    public static func starResult(completed: Bool, tier: SkyTier) -> [String] {
        guard completed else { return ["Biraz yorulduk ama güzel uçtuk.", "İstersen birlikte bir daha deneyelim."] }
        switch tier {
        case .gold: return ["Muhteşem! Yıldızların çoğunu topladın.", "Gökyüzü pırıl pırıl!"]
        case .silver: return ["Çok güzel! Bir sürü yıldız topladık."]
        default: return ["Başardık! Uçuşu birlikte tamamladık."]
        }
    }

    public static let starInfoCards: [SkyInfoCard] = [
        SkyInfoCard(id: "sun.star", title: "Güneş nedir?",
                    text: "Güneş bir yıldızdır; bize en yakın yıldız. Dünya'yı ısıtır ve aydınlatır."),
        SkyInfoCard(id: "sun.plants", title: "Bitkiler ve güneş",
                    text: "Bitkiler güneş ışığıyla kendi besinini üretir ve bu sırada havaya oksijen verir. Buna fotosentez denir."),
        SkyInfoCard(id: "sun.weather", title: "Güneş ve hava",
                    text: "Güneş yeryüzünü her yerde aynı ısıtmaz. Bu sıcaklık farkı rüzgârların oluşmasında büyük rol oynar."),
        SkyInfoCard(id: "sun.energy", title: "Güneş enerjisi",
                    text: "Güneş panelleri güneş ışığını elektriğe çevirir. Güneş enerjisi yenilenebilir bir enerjidir."),
        SkyInfoCard(id: "sun.safety", title: "Güneşte güvende kal",
                    text: "Güneşe asla doğrudan bakma. Güneşli günlerde şapka tak, su iç ve ara sıra gölgede dinlen.")
    ]

    public static func starFact(at index: Int) -> SkyInfoCard {
        starInfoCards[((index % starInfoCards.count) + starInfoCards.count) % starInfoCards.count]
    }

    // MARK: Rain Forest

    public static let waterRules: [String] = [
        "Pofuduk'un sorusunu oku ya da dinle, doğru cevaba dokun.",
        "Sonra parçaları sürükle ya da üstlerine dokun.",
        "Altı adımda damlamızın yolculuğunu tamamla, sonunda döngüyü sırala."
    ]
    public static let waterCorrect = "Doğru!"
    public static let waterThinkAgain = "Bir daha düşün."
    public static let waterTimeUp = "Süre doldu. Sorun değil, bir daha düşün."
    public static let waterOrderPrompt = "Şimdi yolculuğun adımlarını sırala. Güneş suyu ısıtınca ilk ne oldu, sonra ne oldu?"
    public static let waterOrderHint = "Damlamız önce ısındı, yükselip soğudu, sonra yağmur olup yere düştü."

    /// What Pofuduk says when the journey is over.
    public static func waterResult(completed: Bool, tier: SkyTier) -> [String] {
        guard completed else { return ["Güzel denedin! Damlamız seni bekliyor.", "İstersen birlikte bir daha deneyelim."] }
        switch tier {
        case .gold: return ["Harika! Su döngüsünü baştan sona tamamladın.", "Damlamız çok mutlu!"]
        case .silver: return ["Çok güzel! Damlamız yolculuğunu tamamladı."]
        default: return ["Başardık! Damlamız yuvasına döndü."]
        }
    }

    public static let waterInfoCards: [SkyInfoCard] = [
        SkyInfoCard(id: "water.cycle", title: "Su döngüsü nedir?",
                    text: "Su buharlaşır, bulut olur, yağar ve yeniden toplanır. Bu yolculuk hiç durmadan sürer."),
        SkyInfoCard(id: "water.vapour", title: "Su buharı görünür mü?",
                    text: "Hayır, su buharı görünmez bir gazdır. Gördüğümüz bulut ve sis, minik su damlacıkları ya da buz kristalleridir."),
        SkyInfoCard(id: "water.kinds", title: "Yağış çeşitleri",
                    text: "Yağmur, kar ve dolu birer yağış çeşididir. Hangisinin yağacağı havanın sıcaklığına ve buluta bağlıdır."),
        SkyInfoCard(id: "water.plants", title: "Bitkiler de katılır",
                    text: "Bitkiler kökleriyle su alır ve yapraklarından havaya su buharı verir. Buna terleme denir."),
        SkyInfoCard(id: "water.save", title: "Suyu koruyalım",
                    text: "Dünya'daki suyun çok azı tatlı sudur. Dişlerini fırçalarken musluğu kapatarak sen de su tasarrufu yapabilirsin.")
    ]

    public static func waterFact(at index: Int) -> SkyInfoCard {
        waterInfoCards[((index % waterInfoCards.count) + waterInfoCards.count) % waterInfoCards.count]
    }

    // MARK: Snowy Mountains

    public static let snowRules: [String] = [
        "Dört bulmacanın her birinde bir kar kristali tamamlayacağız.",
        "Dokunarak seç ve çevir; istersen parçaları sürükle.",
        "Biten kristali parmağınla çevirip farklı açılardan inceleyebilirsin."
    ]
    public static let snowCorrect = "Harika, kristal tamam!"
    public static let snowThinkAgain = "Bir daha düşün."
    public static let snowTimeUp = "Süre doldu. Sorun değil, bir daha dene."
    public static let snowArmHint = "Diğer kollara bir daha bak: nerede dal var, uzun mu kısa mı?"
    public static let snowMemoryHint = "Kristale bir kez daha bakalım."
    public static let snowLookPrompt = "Bu kristale iyi bak. Sonra onu saklayacağız."
    public static let snowLinkedRings = "Dikkat: bir halkayı çevirince dışındaki halka da döner."

    /// `place` is one of `SnowArm.placeNames`.
    public static func snowSymmetryHint(_ place: String) -> String {
        switch place {
        case "içte": return "İçteki yere bir daha bak."
        case "ortada": return "Ortadaki yere bir daha bak."
        default: return "Dıştaki yere bir daha bak."
        }
    }

    public static func snowPrompt(_ puzzle: SnowPuzzle) -> String {
        switch puzzle {
        case .missingArm: return "Bu kristalin bir kolu eksik. Diğerlerine bak: hangisi oraya uyar?"
        case .rings: return "Halkalar kaymış. Onları çevirip kolları yeniden hizala."
        case .symmetry:
            return "Kristalin bazı dalları kırılmış. Altı kol birbirinin aynısıydı: kalan izlere bak, düğmelere dokunup dalları değiştir ve kolu tamamla."
        case .memory: return "Gördüğün kristalin kolu hangisiydi?"
        }
    }

    /// What a finished crystal teaches.
    public static func snowFactLine(_ puzzle: SnowPuzzle) -> String {
        switch puzzle {
        case .missingArm:
            return "Buzdaki su molekülleri altıgen düzende dizilir. Bu yüzden düzgün büyüyen kar kristalleri altı köşeli ya da altı kollu olur."
        case .rings:
            return "Kar, donmuş yağmur damlası değildir. Bulutta su buharı minik bir taneciğin üstünde buza dönüşür ve kristal dışa doğru büyür."
        case .symmetry:
            return "Kristalin şekli havanın sıcaklığına ve nemine bağlıdır. Gerçek kristaller çoğu zaman biraz düzensizdir."
        case .memory:
            return "Su soğuyunca 0 derecede donabilir. Buz, sudan daha az yoğundur; bu yüzden suyun üstünde yüzer."
        }
    }

    /// What Pofuduk says when the workshop closes.
    public static func snowResult(completed: Bool, tier: SkyTier) -> [String] {
        guard completed else { return ["Güzel denedin! Kristallerimiz seni bekliyor.", "İstersen birlikte bir daha deneyelim."] }
        switch tier {
        case .gold: return ["Muhteşem! Dört kristali de tamamladın.", "Atölyemiz ışıl ışıl!"]
        case .silver: return ["Çok güzel! Dört kristal de hazır."]
        default: return ["Başardık! Kristallerimiz tamam."]
        }
    }

    public static let snowInfoCards: [SkyInfoCard] = [
        SkyInfoCard(id: "snow.white", title: "Kar neden beyaz?",
                    text: "Buzun kendisi saydamdır. Kar beyaz görünür, çünkü ışık pek çok buz yüzeyinden her yöne saçılır."),
        SkyInfoCard(id: "snow.blanket", title: "Kar bir battaniye gibi",
                    text: "Kar tanelerinin arasında çok hava kalır. Bu yüzden kar örtüsü, altındaki toprağı ve bitkileri soğuktan korur."),
        SkyInfoCard(id: "snow.flake", title: "Kar tanesi nedir?",
                    text: "Bir kar tanesi tek bir kristal ya da birbirine tutunmuş pek çok kristal olabilir."),
        SkyInfoCard(id: "snow.shapes", title: "Her kristal yıldız değil",
                    text: "Kar kristalleri ince plaka, iğne ya da sütun biçiminde de olabilir."),
        SkyInfoCard(id: "snow.cold", title: "Sıfırın altında sıvı",
                    text: "Bulutlardaki minik su damlaları bazen sıfırın altında bile sıvı kalabilir.")
    ]

    public static func snowFact(at index: Int) -> SkyInfoCard {
        snowInfoCards[((index % snowInfoCards.count) + snowInfoCards.count) % snowInfoCards.count]
    }

    // MARK: Rainbow Island

    public static let rainbowRules: [String] = [
        "Dört bulmaca var; her biri gökkuşağının bir parçasını onarır.",
        "Her rengin bir şekli ve adı var.",
        "Kristallere dokunarak yerleştir."
    ]
    /// Said over the whole rainbow before the storm, so the order is seen and heard before it is asked.
    public static let rainbowStory = "Bak, gökkuşağının renkleri dıştan içe şöyle sıralanır: kırmızı, turuncu, sarı, yeşil, mavi, lacivert, mor."
    public static let rainbowStorm = "Eyvah, fırtına renkleri dağıttı!"
    public static let rainbowCorrect = "Harika, bir parça onarıldı!"
    public static let rainbowThinkAgain = "Bir daha düşün."
    public static let rainbowTimeUp = "Süre doldu. Sorun değil, bir daha dene."
    public static let rainbowMemoryHint = "Sıraya bir kez daha bakalım."
    public static let rainbowClueHint = "İşaretli ipucu tutmuyor."
    public static let rainbowLookPrompt = "Bu sıraya iyi bak. Sonra onu saklayacağız."
    public static let rainbowBesideNote = "Bir renk ötekinin solunda bir yerdeyse, hemen yanında da olabilir."
    public static let rainbowSecondBow = "Dikkat: bu, ikinci gökkuşağından bir parça. Onda renkler ters sıradadır."

    public static func rainbowNameHint(_ color: RainbowColor) -> String {
        "Sıradaki renk: \(color.name), \(color.shapeName) şekli."
    }

    /// Only what it comes after, on the main rainbow.
    public static func rainbowNeighbourHint(_ color: RainbowColor) -> String {
        guard let before = RainbowColor(rawValue: color.rawValue - 1) else { return "En dışta kırmızı vardır." }
        let after = before.ablative
        return "\(after.prefix(1).uppercased(with: Locale(identifier: "tr_TR")))\(after.dropFirst()) sonra \(color.name) gelir."
    }

    public static func rainbowPrompt(_ stage: RainbowStage) -> String {
        switch stage {
        case .order: return "Kristalleri dıştan içe doğru sıraya diz."
        case .missing: return "Gökkuşağından bir parça: soru işaretli yere hangi renk gelecek?"
        case .memory: return "Gördüğün kristallere aynı sırayla dokun."
        case .clues: return "İpuçlarını oku ve kristalleri platformlara soldan sağa diz."
        }
    }

    /// What a repaired quarter teaches.
    public static func rainbowFactLine(_ stage: RainbowStage) -> String {
        switch stage {
        case .order:
            return "Güneş ışığı beyaz görünür ama içinde birçok renk vardır. Yağmur damlaları bu renkleri birbirinden ayırır."
        case .missing:
            return "Gökkuşağında kırmızı en dışta, mor en içtedir. Renkler aslında yavaş yavaş birbirine karışır; yedi renk diye saymak bir alışkanlıktır."
        case .memory:
            return "Güneş ışığı damlaya girerken kırılır, damlanın arka yüzünden yansır ve çıkarken yeniden kırılır."
        case .clues:
            return "Gökkuşağı görmek için Güneş arkanda, yağmur damlaları önünde olmalı."
        }
    }

    /// What Pofuduk says when the rescue is over.
    public static func rainbowResult(completed: Bool, tier: SkyTier) -> [String] {
        guard completed else { return ["Güzel denedin! Renkler seni bekliyor.", "İstersen birlikte bir daha deneyelim."] }
        switch tier {
        case .gold: return ["Muhteşem! Gökkuşağı tamamlandı.", "Gökyüzü yine rengârenk!"]
        case .silver: return ["Çok güzel! Gökkuşağı yine gökyüzünde."]
        default: return ["Başardık! Gökkuşağını kurtardık."]
        }
    }

    public static let rainbowInfoCards: [SkyInfoCard] = [
        SkyInfoCard(id: "rainbow.circle", title: "Gökkuşağı aslında çemberdir",
                    text: "Yerden bakınca genellikle yalnızca bir yay görürüz; uçaktan bakınca bazen tam bir çember görülebilir."),
        SkyInfoCard(id: "rainbow.second", title: "İkinci gökkuşağı",
                    text: "Bazen dış tarafta, daha soluk ikinci bir gökkuşağı da görülür. Onda renklerin sırası terstir."),
        SkyInfoCard(id: "rainbow.own", title: "Herkesin gökkuşağı",
                    text: "Her bakan, ışığı farklı damlalardan görür; yani herkes biraz farklı bir gökkuşağı görür."),
        SkyInfoCard(id: "rainbow.end", title: "Ucuna varılmaz",
                    text: "Gökkuşağı bir yerde duran bir nesne değildir; sen yürüdükçe o da yer değiştirir."),
        SkyInfoCard(id: "rainbow.low", title: "Ne zaman görünür?",
                    text: "Güneş alçakken, sabah ya da akşamüstü, gökkuşağı daha yüksek ve büyük görünür.")
    ]

    public static func rainbowFact(at index: Int) -> SkyInfoCard {
        rainbowInfoCards[((index % rainbowInfoCards.count) + rainbowInfoCards.count) % rainbowInfoCards.count]
    }

    // MARK: Why an answer was wrong (Rahat Keşif)

    public static func snowWhy(_ puzzle: SnowPuzzle) -> String {
        switch puzzle {
        case .missingArm: return "Çünkü altı kol birlikte, aynı havada büyür; bu yüzden birbirine benzer."
        case .rings: return "Çünkü buz altı köşeli dizilir; parçalar altı yönde de aynı yere oturur."
        case .symmetry: return "Çünkü simetride her kol ötekilerin aynısıdır: dallar aynı yerde ve aynı boydadır."
        case .memory: return "Çünkü altı kol birbirinin aynısıdır; tek bir kolu aklında tutman yeter."
        }
    }

    public static func rainbowWhy(_ stage: RainbowStage) -> String {
        switch stage {
        case .order, .missing: return "Çünkü gökkuşağında renkler hep aynı sırayla dizilir: kırmızı en dışta, mor en içte."
        case .memory: return "Bu sıra her turda değişir; renkleri içinden art arda söylemek aklında tutmana yardım eder."
        case .clues: return "Çünkü doğru sırada bütün ipuçları aynı anda tutar."
        }
    }

    // MARK: Character screen

    public static let characterTitle = "Pofuduk'u Hazırla"
    public static let characterEmpty = "Henüz açılmış aksesuar yok. Oyunları oynadıkça burada birikecek."
    public static let collectionTitle = "Koleksiyon"
    public static let badgesTitle = "Rozetler"

    // MARK: Settings

    public static let settingsTitle = "Oyun Ayarları"
    public static let difficultyTitle = "Zorluk"
    public static let soundTitle = "Oyun sesleri ve konuşma"
    public static let reduceCameraTitle = "Kamera hareketini azalt"
    public static let easyControlsTitle = "Kolay kontrol"
    public static let flatViewTitle = "Düz görünüm (3D yerine)"
    public static let qualityTitle = "Görsel kalite"

    // MARK: Daily

    public static let dailyTitle = "Bugünün mini görevleri"
    public static let dailyNote = "İstersen yap; yapmazsan hiçbir şey kaybolmaz."

    /// Every sentence above that Pofuduk can say (used by the tests that check the tone of the text).
    public static var allSpoken: [String] {
        var lines: [String] = []
        lines += invitation + declined + accepted + welcome + welcomeBack + backToSquare + afterGame
        lines += SkyIsland.allCases.flatMap { islandIntro($0) }
        lines += praise + encouragement
        lines += SkyGame.allCases.flatMap { comingSoon($0) }
        lines += [SkyTier.none, .bronze, .silver, .gold].flatMap { result(completed: $0 != .none, tier: $0) }
        lines += result(completed: false, tier: .none)
        lines += SkyBadge.allCases.flatMap { newBadge($0) }
        lines += SkyAccessory.allCases.flatMap { newAccessory($0) }
        lines += levelUp(2) + [goalReachedLine, guideRule]
        lines += SnowPuzzle.allCases.map { snowWhy($0) } + RainbowStage.allCases.map { rainbowWhy($0) }
        lines += stormStart + stormShieldGained + stormShieldUsed + stormHit + stormEnergyGained + stormRules
        lines += [livesLeft(1), livesLeft(2)]
        lines += stormInfoCards.map(\.text)
        lines += starStart + starRainbow + starHit + starRules
        lines += [SkyTier.none, .bronze, .silver, .gold].flatMap { starResult(completed: $0 != .none, tier: $0) }
        lines += starInfoCards.flatMap { [$0.title, $0.text] }
        lines += waterRules + [waterCorrect, waterThinkAgain, waterTimeUp, waterOrderPrompt, waterOrderHint]
        lines += WaterStage.allCases.flatMap { stage in
            [stage.title, stage.question.prompt, stage.question.hint, stage.instruction, stage.explanation,
             stage.question.answer.text] + stage.question.distractors.map(\.text)
        }
        lines += [SkyTier.none, .bronze, .silver, .gold].flatMap { waterResult(completed: $0 != .none, tier: $0) }
        lines += waterInfoCards.flatMap { [$0.title, $0.text] }
        lines += snowRules + [snowCorrect, snowThinkAgain, snowTimeUp, snowArmHint, snowMemoryHint, snowLookPrompt, snowLinkedRings]
        lines += SnowArm.placeNames(3).map { snowSymmetryHint($0) }
        lines += SnowPuzzle.allCases.flatMap { [$0.title, snowPrompt($0), snowFactLine($0)] }
        lines += [SkyTier.none, .bronze, .silver, .gold].flatMap { snowResult(completed: $0 != .none, tier: $0) }
        lines += snowInfoCards.flatMap { [$0.title, $0.text] }
        lines += rainbowRules + [rainbowStory, rainbowStorm, rainbowCorrect, rainbowThinkAgain, rainbowTimeUp,
                                 rainbowMemoryHint, rainbowClueHint, rainbowLookPrompt, rainbowBesideNote, rainbowSecondBow]
        lines += RainbowColor.allCases.flatMap { [rainbowNameHint($0), rainbowNeighbourHint($0)] }
        lines += RainbowStage.allCases.flatMap { [$0.title, rainbowPrompt($0), rainbowFactLine($0)] }
        lines += [SkyTier.none, .bronze, .silver, .gold].flatMap { rainbowResult(completed: $0 != .none, tier: $0) }
        lines += rainbowInfoCards.flatMap { [$0.title, $0.text] }
        lines += SkyGame.allCases.map(\.summary)
        lines += SkyIsland.allCases.map(\.atmosphere)
        return lines
    }
}
