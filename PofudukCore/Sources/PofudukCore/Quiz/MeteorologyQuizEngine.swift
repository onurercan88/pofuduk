import Foundation

/// The questions chosen for one game.
public struct QuizGamePlan: Equatable, Sendable {
    /// 15 questions in playing order (easy to final), their options shuffled.
    public let questions: [QuizQuestion]
    /// Ids to drop from the "already asked" record, because their level has run out of new questions.
    public let forgottenIds: Set<String>
}

/// Chooses the questions of a game: random within each level, new ones first.
public struct MeteorologyQuizEngine: Sendable {
    public let bank: MeteorologyQuestionBank

    public init(bank: MeteorologyQuestionBank) { self.bank = bank }

    /// - Parameter seen: ids already asked in earlier games, oldest first.
    public func makeGame(seen: [String], using random: inout QuizRandom) -> QuizGamePlan {
        var questions: [QuizQuestion] = []
        var forgotten = Set<String>()
        let asked = Set(seen)
        for level in QuizDifficulty.allCases {
            let pool = bank.questions(for: level)
            let needed = level.questionsPerGame
            let fresh = pool.filter { !asked.contains($0.id) }
            var picked = Array(fresh.shuffled(using: &random).prefix(needed))
            if picked.count < needed {
                // The level has run out: start it again, but leave out the ones asked most recently.
                let poolIds = Set(pool.map(\.id))
                let seenHere = seen.filter { poolIds.contains($0) }
                let keep = max(0, min(pool.count / 4, pool.count - needed))
                let recent = Set(seenHere.suffix(keep))
                let pickedIds = Set(picked.map(\.id))
                let again = pool.filter { !recent.contains($0.id) && !pickedIds.contains($0.id) }
                picked += again.shuffled(using: &random).prefix(needed - picked.count)
                forgotten.formUnion(Set(seenHere).subtracting(recent))
            }
            questions += picked.map { question in
                var shuffled = question
                shuffled.options = question.options.shuffled(using: &random)
                return shuffled
            }
        }
        return QuizGamePlan(questions: questions, forgottenIds: forgotten)
    }
}
