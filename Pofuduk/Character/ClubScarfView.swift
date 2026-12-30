import SwiftUI
import PofudukCore

/// The knitted scarf in a club's colours ("Maç Günü"): thicker than the weather one, with bold stripes and fringes.
/// Drawn in the 200×200 character space; the Android `drawClubScarf` has the same numbers.
struct ClubScarfView: View {
    let scarf: ClubScarf
    let time: TimeInterval

    var body: some View {
        ZStack {
            // The end behind the knot, in its shadow.
            end(CGRect(x: 109, y: 166, width: 26, height: 30), degrees: 14 + sin(time * 1.5 + 1) * 3, shade: 0.12)
            band
            end(CGRect(x: 127, y: 162, width: 26, height: 34), degrees: -7 + sin(time * 1.5) * 3, shade: 0)
        }
        .frame(width: 200, height: 200)
    }

    private var band: some View {
        let rect = CGRect(x: 24, y: 155, width: 152, height: 22)
        let shape = Path(roundedRect: rect, cornerRadius: 11)
        return ZStack {
            Path(rect).fill(Color(scarf.body))
            Path { p in
                for i in 0..<6 { p.addRect(CGRect(x: 29 + 26 * CGFloat(i), y: rect.minY, width: 12, height: rect.height)) }
            }
            .fill(Color(scarf.stripe))
            ribs(in: rect)
            Path(CGRect(x: rect.minX, y: 170, width: rect.width, height: 7)).fill(.black.opacity(0.10))
        }
        .clipShape(shape)
        .overlay(shape.stroke(Color(ClubScarf.outline), lineWidth: 1))
    }

    /// One end of the scarf, hanging from the middle of its top edge.
    private func end(_ rect: CGRect, degrees: Double, shade: Double) -> some View {
        let wool = Path(roundedRect: rect, cornerRadius: 4)
        let fringe = Path { p in
            for i in 0..<6 {
                p.addRoundedRect(in: CGRect(x: rect.minX + 1 + 4.16 * CGFloat(i), y: rect.maxY - 2, width: 3.2, height: 9),
                                 cornerSize: CGSize(width: 1.6, height: 1.6))
            }
        }
        return ZStack {
            fringe.fill(Color(scarf.fringe))
            fringe.stroke(Color(ClubScarf.outline), lineWidth: 1)
            ZStack {
                Path(rect).fill(Color(scarf.body))
                Path { p in
                    p.addRect(CGRect(x: rect.minX, y: rect.maxY - 17, width: rect.width, height: 5))
                    p.addRect(CGRect(x: rect.minX, y: rect.maxY - 8, width: rect.width, height: 5))
                }
                .fill(Color(scarf.stripe))
                ribs(in: rect)
                Path(rect).fill(.black.opacity(shade))
            }
            .clipShape(wool)
            wool.stroke(Color(ClubScarf.outline), lineWidth: 1)
        }
        .rotationEffect(.degrees(degrees), anchor: UnitPoint(x: rect.midX / 200, y: rect.minY / 200))
    }

    /// Knitted ribs: a dark line beside a light one shows on every colour.
    private func ribs(in rect: CGRect) -> some View {
        func lines(from first: CGFloat) -> Path {
            Path { p in
                for x in stride(from: rect.minX + first, to: rect.maxX, by: 4) {
                    p.addRect(CGRect(x: x, y: rect.minY, width: 1, height: rect.height))
                }
            }
        }
        return ZStack {
            lines(from: 2).fill(.black.opacity(0.13))
            lines(from: 3).fill(.white.opacity(0.16))
        }
    }
}

private extension Color {
    init(_ color: ClubColor) { self.init(red: color.red, green: color.green, blue: color.blue) }
}
