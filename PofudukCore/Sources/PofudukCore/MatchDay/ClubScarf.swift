import Foundation

/// One of a club's colours, as the club table gives it ("#FFED00").
public struct ClubColor: Hashable, Sendable {
    /// 0xRRGGBB
    public let rgb: Int

    /// nil unless the text is exactly "#" and six hex digits.
    public init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count == 7, digits[0] == UInt8(ascii: "#") else { return nil }
        var rgb = 0
        for digit in digits.dropFirst() {
            switch digit {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): rgb = rgb * 16 + Int(digit - UInt8(ascii: "0"))
            case UInt8(ascii: "A")...UInt8(ascii: "F"): rgb = rgb * 16 + Int(digit - UInt8(ascii: "A")) + 10
            case UInt8(ascii: "a")...UInt8(ascii: "f"): rgb = rgb * 16 + Int(digit - UInt8(ascii: "a")) + 10
            default: return nil
            }
        }
        self.rgb = rgb
    }

    init(rgb: Int) { self.rgb = rgb }

    // 0...1
    public var red: Double { Double(rgb >> 16 & 0xFF) / 255 }
    public var green: Double { Double(rgb >> 8 & 0xFF) / 255 }
    public var blue: Double { Double(rgb & 0xFF) / 255 }

    /// Contrast ratio of two colours (WCAG): 1 (none) to 21 (black on white).
    func contrast(with other: ClubColor) -> Double {
        let lighter = max(luminance, other.luminance), darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// The scarf Pofuduk wears on the "Maç Günü" screen: only the club's colours, no crest and no name (those are the club's).
public struct ClubScarf: Equatable, Sendable {
    public let body: ClubColor
    public let stripe: ClubColor
    public let fringe: ClubColor

    /// The thin line around it, for every club: a white scarf would be lost on the cloud, a navy one on the dark page.
    public static let outline = ClubColor(rgb: 0x8A8FA8)

    static let white = ClubColor(rgb: 0xFFFFFF)
    static let dark = ClubColor(rgb: 0x1F2233)

    /// The main colour for the wool, the second for the stripes, the third (else the second) for the fringe. A club with
    /// one colour gets white or dark stripes, whichever shows better on it. nil without a colour: he wears no scarf then.
    public init?(colors: [ClubColor]) {
        guard let body = colors.first else { return nil }
        let plain = body.contrast(with: Self.white) >= body.contrast(with: Self.dark) ? Self.white : Self.dark
        self.body = body
        stripe = colors.count > 1 ? colors[1] : plain
        fringe = colors.count > 2 ? colors[2] : stripe
    }
}

public extension Club {
    var scarf: ClubScarf? { ClubScarf(colors: colors) }
}
