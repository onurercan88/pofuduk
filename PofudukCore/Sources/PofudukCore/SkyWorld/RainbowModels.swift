import Foundation

/// The seven colours in the order of the main rainbow, outermost first. Each has a shape too, so nothing is ever told
/// by colour alone.
public enum RainbowColor: Int, CaseIterable, Sendable, Identifiable {
    case red, orange, yellow, green, blue, indigo, violet

    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .red: return "kırmızı"
        case .orange: return "turuncu"
        case .yellow: return "sarı"
        case .green: return "yeşil"
        case .blue: return "mavi"
        case .indigo: return "lacivert"
        case .violet: return "mor"
        }
    }

    /// The name at the start of a sentence.
    public var title: String {
        name.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + name.dropFirst()
    }

    /// "… of the yellow one": "sarının".
    public var genitive: String {
        switch self {
        case .red: return "kırmızının"
        case .orange: return "turuncunun"
        case .yellow: return "sarının"
        case .green: return "yeşilin"
        case .blue: return "mavinin"
        case .indigo: return "lacivertin"
        case .violet: return "morun"
        }
    }

    /// "after the yellow one": "sarıdan".
    public var ablative: String {
        switch self {
        case .red: return "kırmızıdan"
        case .orange: return "turuncudan"
        case .yellow: return "sarıdan"
        case .green: return "yeşilden"
        case .blue: return "maviden"
        case .indigo: return "lacivertten"
        case .violet: return "mordan"
        }
    }

    public var shapeName: String {
        switch self {
        case .red: return "kalp"
        case .orange: return "üçgen"
        case .yellow: return "yıldız"
        case .green: return "yaprak"
        case .blue: return "damla"
        case .indigo: return "ay"
        case .violet: return "elmas"
        }
    }
}

/// One clue about crystals standing in a row, left to right.
public enum RainbowClue: Equatable, Hashable, Sendable {
    case first(RainbowColor)
    case last(RainbowColor)
    case rightBefore(RainbowColor, RainbowColor)
    case before(RainbowColor, RainbowColor)
    case apart(RainbowColor, RainbowColor)

    public func holds(in row: [RainbowColor]) -> Bool {
        switch self {
        case .first(let a): return row.first == a
        case .last(let a): return row.last == a
        case .rightBefore(let a, let b):
            guard let x = row.firstIndex(of: a), let y = row.firstIndex(of: b) else { return false }
            return y == x + 1
        case .before(let a, let b):
            guard let x = row.firstIndex(of: a), let y = row.firstIndex(of: b) else { return false }
            return x < y
        case .apart(let a, let b):
            guard let x = row.firstIndex(of: a), let y = row.firstIndex(of: b) else { return false }
            return abs(x - y) > 1
        }
    }

    /// The colours it speaks of, in the order it names them.
    public var colors: [RainbowColor] {
        switch self {
        case .first(let a), .last(let a): return [a]
        case .rightBefore(let a, let b), .before(let a, let b), .apart(let a, let b): return [a, b]
        }
    }

    public var text: String {
        switch self {
        case .first(let a): return "\(a.title) en solda."
        case .last(let a): return "\(a.title) en sağda."
        case .rightBefore(let a, let b): return "\(a.title), \(b.genitive) hemen solunda."
        case .before(let a, let b): return "\(a.title), \(b.genitive) solunda bir yerde."
        case .apart(let a, let b): return "\(a.title) ile \(b.name) yan yana değil."
        }
    }

    public var isEnd: Bool {
        switch self {
        case .first, .last: return true
        default: return false
        }
    }

    public var isBeside: Bool {
        if case .rightBefore = self { return true }
        return false
    }
}

public enum RainbowClueMaker {
    /// The most clues a row of this length may have, so they can all be read at a glance.
    public static func limit(_ count: Int) -> Int { count <= 3 ? 2 : count }

    /// Every order of the colours.
    public static func orders(of colors: [RainbowColor]) -> [[RainbowColor]] {
        guard colors.count > 1 else { return [colors] }
        return colors.indices.flatMap { index -> [[RainbowColor]] in
            var rest = colors
            let head = rest.remove(at: index)
            return orders(of: rest).map { [head] + $0 }
        }
    }

    /// Clues that are true of `solution`, fit no other order of the same colours, and have none to spare. At most one
    /// is about an end and at most one says "right beside", so the row is worked out and not read off. Three crystals
    /// (for the youngest) always get one of each.
    public static func clues(for solution: [RainbowColor], using random: inout QuizRandom) -> [RainbowClue] {
        if solution.count == 3 {
            return Bool.random(using: &random)
                ? [.first(solution[0]), .rightBefore(solution[1], solution[2])]
                : [.last(solution[2]), .rightBefore(solution[0], solution[1])]
        }
        let all = orders(of: solution)
        var candidates: [RainbowClue] = []
        if let first = solution.first, let last = solution.last { candidates += [.first(first), .last(last)] }
        for i in solution.indices {
            for j in solution.indices where j > i {
                candidates.append(.before(solution[i], solution[j]))
                if j == i + 1 {
                    candidates.append(.rightBefore(solution[i], solution[j]))
                } else {
                    candidates.append(.apart(solution[i], solution[j]))
                }
            }
        }
        func fits(_ clues: [RainbowClue]) -> Int { all.filter { row in clues.allSatisfy { $0.holds(in: row) } }.count }

        var best: [RainbowClue]?
        // Several tries; the shortest list wins.
        for _ in 0..<40 {
            var chosen: [RainbowClue] = []
            var left = all.count
            for clue in candidates.shuffled(using: &random) where left > 1 {
                if clue.isEnd, chosen.contains(where: \.isEnd) { continue }
                if clue.isBeside, chosen.contains(where: \.isBeside) { continue }
                let after = fits(chosen + [clue])
                if after < left {
                    chosen.append(clue)
                    left = after
                }
            }
            for clue in chosen {
                let without = chosen.filter { $0 != clue }
                if fits(without) == 1 { chosen = without }
            }
            if chosen.count <= limit(solution.count), chosen.count < (best?.count ?? .max) { best = chosen }
        }
        // A chain of "somewhere to the left of" always pins the row, should no try be short enough.
        return best ?? solution.indices.dropLast().map { .before(solution[$0], solution[$0 + 1]) }
    }
}
