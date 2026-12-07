import Foundation
import PofudukCore

/// The five question files that ship inside the app (`Features/Quiz/Resources`). No network.
enum QuizResources {
    static func loadBank(from bundle: Bundle = .main) throws -> MeteorologyQuestionBank {
        try MeteorologyQuestionBank.load { level in
            guard let url = bundle.url(forResource: level.resourceName, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try Data(contentsOf: url)
        }
    }
}
