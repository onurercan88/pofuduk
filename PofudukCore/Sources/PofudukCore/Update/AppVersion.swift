import Foundation

/// A version compared number by number, as the stores count: 1.0.9 comes before 1.0.10. Google Play gives the Android app a
/// version code instead of a name; a single number ("35") is a version here, too.
public struct AppVersion: Comparable, Hashable, Sendable {
    /// Without the zeros at the end: 1.0 and 1.0.0 are the same version.
    private let numbers: [Int]

    /// nil for anything else than numbers with dots between them.
    public init?(_ text: String) {
        var numbers: [Int] = []
        for part in text.split(separator: ".", omittingEmptySubsequences: false) {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        while numbers.count > 1, numbers.last == 0 { numbers.removeLast() }
        self.numbers = numbers
    }

    /// To be read again by `init`, not to be shown: "1.0" comes back as "1".
    var text: String { numbers.map(String.init).joined(separator: ".") }

    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.numbers.lexicographicallyPrecedes(b.numbers) }
}
