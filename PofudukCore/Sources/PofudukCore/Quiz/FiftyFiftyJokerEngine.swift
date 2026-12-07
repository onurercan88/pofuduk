import Foundation

/// "Yarı-Yarıya Joker": takes away two wrong options, so the right one and one random wrong one are left.
public enum FiftyFiftyJokerEngine {
    public static func optionsToRemove(for question: QuizQuestion, using random: inout QuizRandom) -> Set<String> {
        let wrong = question.options.map(\.id).filter { $0 != question.correctOptionId }
        return Set(wrong.shuffled(using: &random).prefix(2))
    }
}
