import Foundation

/// All questions of the quiz, by level. Built from the five JSON files that ship with the app.
public struct MeteorologyQuestionBank: Sendable {
    public enum LoadError: Error, Equatable {
        case invalid([String])
    }

    private let pools: [QuizDifficulty: [QuizQuestion]]

    public init(questions: [QuizQuestion]) throws {
        let problems = Self.problems(in: questions)
        guard problems.isEmpty else { throw LoadError.invalid(problems) }
        pools = Dictionary(grouping: questions, by: \.difficultyLevel)
    }

    /// - Parameter data: the contents of a level's file (`QuizDifficulty.resourceName` + ".json").
    public static func load(_ data: (QuizDifficulty) throws -> Data) throws -> MeteorologyQuestionBank {
        var all: [QuizQuestion] = []
        for level in QuizDifficulty.allCases {
            let questions = try JSONDecoder().decode([QuizQuestion].self, from: data(level))
            let strays = questions.filter { $0.difficultyLevel != level }.map { "\($0.id): wrong file for its level" }
            guard strays.isEmpty else { throw LoadError.invalid(strays) }
            all += questions
        }
        return try MeteorologyQuestionBank(questions: all)
    }

    public func questions(for level: QuizDifficulty) -> [QuizQuestion] { pools[level] ?? [] }
    public var count: Int { pools.values.reduce(0) { $0 + $1.count } }

    public func question(id: String) -> QuizQuestion? {
        for level in QuizDifficulty.allCases {
            if let found = questions(for: level).first(where: { $0.id == id }) { return found }
        }
        return nil
    }

    /// What makes a set of questions unplayable. The exact pool sizes are checked by the tests.
    public static func problems(in questions: [QuizQuestion]) -> [String] {
        var problems: [String] = []
        var ids = Set<String>()
        for q in questions {
            func bad(_ text: String) { problems.append("\(q.id): \(text)") }
            if !ids.insert(q.id).inserted { bad("duplicate id") }
            if q.options.count != 4 { bad("needs 4 options") }
            if Set(q.options.map(\.id)).count != q.options.count { bad("option ids repeat") }
            if Set(q.options.map(\.text)).count != q.options.count { bad("option texts repeat") }
            if q.options.filter({ $0.id == q.correctOptionId }).count != 1 { bad("needs exactly one correct option") }
            if [q.topic, q.question, q.explanation, q.sourceName].contains(where: { $0.isEmpty })
                || q.options.contains(where: { $0.text.isEmpty }) { bad("empty text") }
            if q.sourceLink == nil { bad("source is not a web address") }
        }
        for level in QuizDifficulty.allCases where questions.filter({ $0.difficultyLevel == level }).count < level.questionsPerGame {
            problems.append("\(level.rawValue): not enough questions for one game")
        }
        return problems
    }
}
