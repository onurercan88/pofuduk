import Foundation

// "Su Döngüsü Macerası": the journey's steps, their questions and their scenes. The rules are in `WaterCycleEngine`.

/// The six steps of the drop's journey, in the order they happen.
public enum WaterStage: Int, CaseIterable, Sendable {
    case evaporation, rising, condensation, cloud, rain, ground

    public var title: String {
        switch self {
        case .evaporation: return "Buharlaşma"
        case .rising: return "Yükselme"
        case .condensation: return "Soğuma ve yoğuşma"
        case .cloud: return "Bulut oluşumu"
        case .rain: return "Yağış"
        case .ground: return "Yeryüzüne dönüş"
        }
    }

    public var question: WaterQuestion {
        switch self {
        case .evaporation:
            return WaterQuestion(
                prompt: "Güneş su birikintisini ısıtıyor. Sence damlamıza şimdi ne olur?",
                answer: WaterOption("evaporate", "Buharlaşır"),
                distractors: [WaterOption("freeze", "Donar"), WaterOption("melt", "Erir"), WaterOption("condense", "Yoğuşur")],
                hint: "Isınan su, gözle görülmeyen bir gaza dönüşür.")
        case .rising:
            return WaterQuestion(
                prompt: "Damlamız artık su buharı. Ilık hava onu nereye götürür?",
                answer: WaterOption("up", "Yukarıya, gökyüzüne"),
                distractors: [WaterOption("underground", "Toprağın derinlerine"), WaterOption("stay", "Hiçbir yere, hep aynı yerde kalır"),
                              WaterOption("sun", "Güneş'in yanına kadar")],
                hint: "Isınan hava hafifler ve yükselir.")
        case .condensation:
            return WaterQuestion(
                prompt: "Yükseklerde hava daha soğuk. Su buharı soğuyunca ne olur?",
                answer: WaterOption("droplets", "Minik damlacıklara dönüşür"),
                distractors: [WaterOption("vanish", "Yok olur"), WaterOption("warmer", "Daha çok ısınır"), WaterOption("smoke", "Dumana dönüşür")],
                hint: "Soğuk bir bardağın dışında beliren damlaları düşün.")
        case .cloud:
            return WaterQuestion(
                prompt: "Milyonlarca minik damlacık bir araya gelince gökyüzünde ne görürüz?",
                answer: WaterOption("cloud", "Bulut"),
                distractors: [WaterOption("rainbow", "Gökkuşağı"), WaterOption("star", "Yıldız"), WaterOption("smoke", "Duman")],
                hint: "Gökyüzündeki beyaz, pamuk gibi şekilleri düşün.")
        case .rain:
            return WaterQuestion(
                prompt: "Damlacıklar birleşip büyür ve ağırlaşırsa ne olur?",
                answer: WaterOption("fall", "Yağmur olup yere düşer"),
                distractors: [WaterOption("higher", "Daha da yükseğe uçar"), WaterOption("forever", "Havada sonsuza kadar kalır"),
                              WaterOption("dust", "Toza dönüşür")],
                hint: "Ağırlaşan damlalar havada kalamaz.")
        case .ground:
            return WaterQuestion(
                prompt: "Damlamız yeryüzüne yaklaşıyor. Sence yolculuğu bundan sonra ne olur?",
                answer: WaterOption("again", "Toplanır ve yolculuk yeniden başlar"),
                distractors: [WaterOption("gone", "Tamamen yok olur"), WaterOption("still", "Bir daha hiç yerinden kımıldamaz"),
                              WaterOption("sun", "Doğrudan Güneş'e gider")],
                hint: "Dünyadaki su kaybolmaz, yer değiştirir.")
        }
    }

    /// What to do with the pieces of this step.
    public var instruction: String {
        switch self {
        case .evaporation: return "Güneş ışınlarını suya sürükle ya da üstlerine dokun."
        case .rising: return "Su buharını ılık hava kabarcıklarıyla sırayla yukarı taşı."
        case .condensation: return "Buhar parçacıklarını toz taneciğine götür."
        case .cloud: return "Damlacıkları bulutta bir araya getir."
        case .rain: return "Damlacıkları damlamıza kat; ağırlaşsın."
        case .ground: return "Damlamız nereye insin? Dereye, göle ya da toprağa dokun ya da damlayı oraya sürükle."
        }
    }

    /// What just happened, said after the pieces are in place.
    public var explanation: String {
        switch self {
        case .evaporation:
            return "Buna buharlaşma denir. Su ısındıkça daha hızlı buharlaşır. Su buharı görünmez; burada görebilmen için çizdik."
        case .rising:
            return "Ilık ve nemli hava yükselir. Yükseldikçe serinler."
        case .condensation:
            return "Buna yoğuşma denir. Damlacıklar havadaki çok küçük toz ve tuz taneciklerinin üzerinde oluşur."
        case .cloud:
            return "Bulutlar minik su damlacıklarından ya da buz kristallerinden oluşur. Bunlar öyle küçük ki havada süzülürler."
        case .rain:
            return "Buna yağış denir. Hava yeterince soğuksa yağış kar olarak da düşebilir."
        case .ground:
            return "Yağan su derelerde akar, göllerde toplanır, toprağa sızar. Sonra yeniden buharlaşır: su döngüsü budur."
        }
    }

    public var action: WaterAction {
        switch self {
        case .evaporation:
            let puddle = WaterSpot(0.55, 0.86)   // the middle of the drawn puddle
            return .gather(to: puddle, from: [WaterSpot(0.16, 0.16), WaterSpot(0.50, 0.11), WaterSpot(0.85, 0.20)],
                           label: "Güneş ışını", destination: "suya")
        case .rising:
            return .climb(from: WaterSpot(0.50, 0.86), through: [WaterSpot(0.74, 0.60), WaterSpot(0.30, 0.38), WaterSpot(0.62, 0.13)],
                          label: "Su buharı")
        case .condensation:
            return .gather(to: WaterSpot(0.54, 0.37),
                           from: [WaterSpot(0.14, 0.14), WaterSpot(0.86, 0.13), WaterSpot(0.16, 0.60), WaterSpot(0.86, 0.64)],
                           label: "Buhar parçacığı", destination: "toz taneciğine")
        case .cloud:
            return .gather(to: WaterSpot(0.52, 0.36),
                           from: [WaterSpot(0.14, 0.13), WaterSpot(0.86, 0.12), WaterSpot(0.12, 0.58), WaterSpot(0.88, 0.57),
                                  WaterSpot(0.54, 0.82)],
                           label: "Damlacık", destination: "buluta")
        case .rain:
            return .gather(to: WaterSpot(0.50, 0.55),
                           from: [WaterSpot(0.15, 0.20), WaterSpot(0.50, 0.12), WaterSpot(0.85, 0.20), WaterSpot(0.87, 0.64)],
                           label: "Damlacık", destination: "damlamıza")
        case .ground:
            return .choose(from: WaterSpot(0.52, 0.16),
                           among: [(WaterSpot(0.17, 0.60), "Dereye götür"), (WaterSpot(0.52, 0.82), "Göle götür"),
                                   (WaterSpot(0.84, 0.68), "Toprağa götür")])
        }
    }
}

public struct WaterOption: Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String

    public init(_ id: String, _ text: String) {
        self.id = id
        self.text = text
    }
}

public struct WaterQuestion: Equatable, Sendable {
    public let prompt: String
    public let answer: WaterOption
    /// Three wrong ones; the gentler modes show the first two.
    public let distractors: [WaterOption]
    public let hint: String
}

/// A place in the scene: 0...1 from the left and from the top.
public struct WaterSpot: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// One thing to carry from a place to a place: by dragging it, or by tapping it or its destination.
public struct WaterMove: Equatable, Sendable, Identifiable {
    public let id: Int
    public let from: WaterSpot
    public let to: WaterSpot
    /// What VoiceOver calls the move.
    public let label: String
}

public struct WaterAction: Equatable, Sendable {
    public let moves: [WaterMove]
    /// Only the first move not yet made can be made (the climb).
    public let isOrdered: Bool
    /// How many moves finish the step (the last one needs just one of its places).
    public let required: Int

    /// Several things to one place, in any order.
    static func gather(to: WaterSpot, from: [WaterSpot], label: String, destination: String) -> WaterAction {
        let moves = from.enumerated().map { index, spot in
            WaterMove(id: index, from: spot, to: to, label: "\(label) \(index + 1): \(destination) taşı")
        }
        return WaterAction(moves: moves, isOrdered: false, required: moves.count)
    }

    /// One thing through several places, one after the other.
    static func climb(from start: WaterSpot, through places: [WaterSpot], label: String) -> WaterAction {
        var previous = start
        let moves = places.enumerated().map { index, place -> WaterMove in
            defer { previous = place }
            return WaterMove(id: index, from: previous, to: place, label: "\(label): \(index + 1). kabarcığa taşı")
        }
        return WaterAction(moves: moves, isOrdered: true, required: moves.count)
    }

    /// One thing to whichever place the player likes.
    static func choose(from start: WaterSpot, among places: [(WaterSpot, String)]) -> WaterAction {
        let moves = places.enumerated().map { index, place in WaterMove(id: index, from: start, to: place.0, label: place.1) }
        return WaterAction(moves: moves, isOrdered: false, required: 1)
    }
}

/// The cycle's four names, put in order at the end.
public enum WaterStep: String, CaseIterable, Sendable, Identifiable {
    case evaporation, condensation, precipitation, collection

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .evaporation: return "Buharlaşma"
        case .condensation: return "Yoğuşma"
        case .precipitation: return "Yağış"
        case .collection: return "Toplanma"
        }
    }
}
