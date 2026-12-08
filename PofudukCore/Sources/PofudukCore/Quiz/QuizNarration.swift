import Foundation

/// A sentence Pofuduk says in the quiz, and where the same words stand on screen, so that they are marked there
/// instead of being written a second time.
public struct QuizSpokenLine: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// Only said: the screen already shows it in another way ("Soru 1.", "Doğru! 100 puan kazandın.").
        case nowhere
        case question
        case option(String)
        /// What Pofuduk has to say: the joker's, the lost round's or the champion's message.
        case message
        case explanation
    }

    public let text: String
    public let place: Place
    /// Where `text` begins in the words on screen (UTF-16). Negative: it starts with words that are not there
    /// ("A şıkkı: ").
    public let offset: Int

    public init(_ text: String, at place: Place = .nowhere, offset: Int = 0) {
        self.text = text
        self.place = place
        self.offset = offset
    }

    /// The part of `shown` to mark while `word` (a range in `text`) is being said; nil = nothing to mark.
    public func mark(_ word: TextRange, in shown: String) -> TextRange? {
        let start = max(0, word.location + offset)
        let end = min(shown.utf16.count, word.location + word.length + offset)
        return start < end ? TextRange(location: start, length: end - start) : nil
    }
}

/// What Pofuduk reads out in each moment of the quiz.
public enum QuizNarration {
    public static let joker = [QuizSpokenLine(QuizTexts.jokerMessage, at: .message)]

    /// The question, then the options on screen.
    public static func question(number: Int, question: QuizQuestion, options: [QuizAnswer]) -> [QuizSpokenLine] {
        QuizTexts.spokenQuestion(number: number, question: question, options: options).enumerated().map { index, text in
            switch index {
            case 0: return QuizSpokenLine(text)
            case 1: return QuizSpokenLine(text, at: .question)
            default:
                let leadIn = "\(QuizTexts.letter(index - 2)) şıkkı: ".utf16.count
                return QuizSpokenLine(text, at: .option(options[index - 2].id), offset: -leadIn)
            }
        }
    }

    public static func correct(points: Int, isChampion: Bool, question: QuizQuestion) -> [QuizSpokenLine] {
        let cheer = isChampion
            ? QuizSpokenLine(QuizTexts.successMessage, at: .message)
            : QuizSpokenLine(QuizTexts.correctMessage(points: points))
        return [cheer] + paragraph(question.explanation, at: .explanation)
    }

    /// A lost round: Pofuduk's words, the right answer and why.
    public static func failure(message: String, question: QuizQuestion) -> [QuizSpokenLine] {
        let answer = QuizSpokenLine(QuizTexts.spokenCorrectAnswer(question), at: .option(question.correctOptionId),
                                    offset: -"Doğru cevap: ".utf16.count)
        return paragraph(message, at: .message) + [answer] + paragraph(question.explanation, at: .explanation)
    }

    /// A text shown whole on screen and said sentence by sentence.
    private static func paragraph(_ text: String, at place: QuizSpokenLine.Place) -> [QuizSpokenLine] {
        var from = text.startIndex
        return SentenceSegmenter.split(text).map { sentence in
            guard let found = text.range(of: sentence, range: from..<text.endIndex) else {
                return QuizSpokenLine(sentence)
            }
            from = found.upperBound
            return QuizSpokenLine(sentence, at: place, offset: text[..<found.lowerBound].utf16.count)
        }
    }
}
