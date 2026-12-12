import Foundation

/// A point or direction in the Sky World's 3D space (metres; +x right, +y up, +z towards the camera).
/// Plain values so the rules stay testable without RealityKit.
public struct SkyVec3: Equatable, Hashable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float

    public init(_ x: Float, _ y: Float, _ z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = SkyVec3(0, 0, 0)

    public static func + (a: SkyVec3, b: SkyVec3) -> SkyVec3 { SkyVec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: SkyVec3, b: SkyVec3) -> SkyVec3 { SkyVec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: SkyVec3, s: Float) -> SkyVec3 { SkyVec3(a.x * s, a.y * s, a.z * s) }

    public var length: Float { (x * x + y * y + z * z).squareRoot() }

    public var normalized: SkyVec3 {
        let l = length
        return l > 1e-6 ? self * (1 / l) : SkyVec3(0, 1, 0)
    }

    public func distance(to other: SkyVec3) -> Float { (self - other).length }

    public func dot(_ other: SkyVec3) -> Float { x * other.x + y * other.y + z * other.z }

    public static func lerp(_ a: SkyVec3, _ b: SkyVec3, _ t: Float) -> SkyVec3 { a + (b - a) * t }
}

/// The five mini games. Each one is its own module (rules in `SkyWorld/<Game>`); the island only names it.
public enum SkyGame: String, CaseIterable, Codable, Sendable {
    case starCatcher, waterCycle, snowflakeWorkshop, stormEscape, rainbowRescue

    public var island: SkyIsland {
        switch self {
        case .starCatcher: return .sun
        case .waterCycle: return .rainforest
        case .snowflakeWorkshop: return .snow
        case .stormEscape: return .storm
        case .rainbowRescue: return .rainbow
        }
    }

    public var title: String {
        switch self {
        case .starCatcher: return "Yıldız Avcısı"
        case .waterCycle: return "Su Döngüsü Macerası"
        case .snowflakeWorkshop: return "Kar Tanesi Atölyesi"
        case .stormEscape: return "Fırtınadan Kaçış"
        case .rainbowRescue: return "Gökkuşağını Kurtar"
        }
    }

    /// What the player does, in one or two sentences (the island card shows it).
    public var summary: String {
        switch self {
        case .starCatcher:
            return "Pofuduk'la gökyüzünde süzül, yıldızları topla; fırtına bulutlarından ve balonlardan kaç."
        case .waterCycle:
            return "Minik bir su damlasına yardım et: buharlaş, yüksel, bulut ol, yağmur olup yeryüzüne dön."
        case .snowflakeWorkshop:
            return "Kar tanesi parçalarını döndür, eşleştir, eksik parçayı bul; kristali tamamla."
        case .stormEscape:
            return "Fırtına Vadisi'nde yıldırımlardan, dolu tanelerinden ve rüzgârdan kaç; yıldız topla."
        case .rainbowRescue:
            return "Fırtınanın dağıttığı renkleri doğru sıraya diz ve gökkuşağını onar."
        }
    }

    /// The game's one short line of what it teaches.
    public var topic: String {
        switch self {
        case .starCatcher: return "Güneş ışığı ve güneş enerjisi"
        case .waterCycle: return "Su döngüsü"
        case .snowflakeWorkshop: return "Kar kristalleri ve buz"
        case .stormEscape: return "Yıldırım, dolu, rüzgâr ve fırtına"
        case .rainbowRescue: return "Işığın kırılması ve gökkuşağı"
        }
    }
}

/// The five islands around the Sky Square. All are open from the first minute (no lock, no payment).
public enum SkyIsland: String, CaseIterable, Codable, Sendable, Identifiable {
    case sun, rainforest, snow, storm, rainbow

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .sun: return "Güneş Adası"
        case .rainforest: return "Yağmur Ormanı"
        case .snow: return "Karlı Dağlar"
        case .storm: return "Fırtına Vadisi"
        case .rainbow: return "Gökkuşağı Adası"
        }
    }

    public var game: SkyGame {
        switch self {
        case .sun: return .starCatcher
        case .rainforest: return .waterCycle
        case .snow: return .snowflakeWorkshop
        case .storm: return .stormEscape
        case .rainbow: return .rainbowRescue
        }
    }

    /// The atmosphere in a few words (also read out by VoiceOver).
    public var atmosphere: String {
        switch self {
        case .sun: return "Sıcak, neşeli ve güneşli; sarı ve turuncu tonlar, parlayan yıldızlar."
        case .rainforest: return "Şelaleler, yeşil bitkiler, minik su birikintileri ve yağmur."
        case .snow: return "Kar kaplı dağlar, buz mağaraları ve çam ağaçları."
        case .storm: return "Mor ve koyu mavi bulutlar, parlak ama sevimli yıldırımlar."
        case .rainbow: return "Büyük bir gökkuşağı, renkli kristaller ve parlak bulutlar."
        }
    }

    /// What Pofuduk wears while he is on this island (free, only for the visit).
    public var themedAccessories: [SkyAccessory] {
        switch self {
        case .sun: return [.sunglasses]
        case .rainforest: return [.rainCoat]
        case .snow: return [.scarf, .beanie]
        case .storm: return [.umbrella, .stormShield]
        case .rainbow: return [.rainbowHat]
        }
    }

    /// The badge for finishing this island's game.
    public var badge: SkyBadge {
        switch self {
        case .sun: return .sun
        case .rainforest: return .cloudStar
        case .snow: return .snowCrystal
        case .storm: return .stormMaster
        case .rainbow: return .rainbow
        }
    }
}

/// How hard the games are. The player chooses it (never asked from age or birth date) and can change it at any
/// time; every game reads its numbers from here.
public enum SkyDifficulty: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, adventure, master

    public static let `default`: SkyDifficulty = .adventure

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .easy: return "Rahat Keşif"
        case .adventure: return "Macera"
        case .master: return "Usta"
        }
    }

    public var summary: String {
        switch self {
        case .easy: return "Süre baskısı yok, ipuçları var, kolay kontrol, yavaş tempo. Can kaybı yok."
        case .adventure: return "Standart süre ve hız, dengeli zorluk, üç can."
        case .master: return "Hızlı engeller, az ipucu, zamana karşı bulmacalar, yüksek puan hedefleri."
        }
    }

    public var hasTimePressure: Bool { self != .easy }
    public var canLoseLives: Bool { self != .easy }
    public var offersHints: Bool { self != .master }
    /// A wrong answer is explained (not just marked) in Rahat Keşif.
    public var explainsMistakes: Bool { self == .easy }
    /// Games speed (falling things, moving obstacles).
    public var speedFactor: Double {
        switch self {
        case .easy: return 0.75
        case .adventure: return 1.0
        case .master: return 1.3
        }
    }
    /// Lives in the games that have them (nil: none to lose).
    public var lives: Int? { canLoseLives ? 3 : nil }
}

public enum SkyGraphicsQuality: String, CaseIterable, Codable, Sendable, Identifiable {
    case automatic, high, low

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: return "Otomatik"
        case .high: return "Yüksek"
        case .low: return "Düşük (pil dostu)"
        }
    }

    /// Share of the decorative particles and small clouds drawn (the game objects never change).
    public func effectDensity(isLowPowerMode: Bool) -> Double {
        switch self {
        case .high: return 1.0
        case .low: return 0.35
        case .automatic: return isLowPowerMode ? 0.35 : 0.8
        }
    }
}
