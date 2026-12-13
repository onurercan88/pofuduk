import SwiftUI
import PofudukCore

/// The colours of the workshop: pale ice on a deep blue plate, so the crystal stands out clearly.
enum SnowPalette {
    static let plate = Color(red: 0.11, green: 0.21, blue: 0.38)
    static let ice = Color(red: 0.92, green: 0.97, blue: 1)
    static let iceEdge = Color(red: 0.52, green: 0.74, blue: 0.95)
    static let iceSide = Color(red: 0.55, green: 0.73, blue: 0.9)
    static let iceBack = Color(red: 0.34, green: 0.52, blue: 0.74)
}

/// Snowy mountains, pines, an ice arch and soft falling snow behind the workshop.
struct SnowBackdrop: View {
    let time: TimeInterval
    let reducesMotion: Bool

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.6, green: 0.78, blue: 0.95), Color(red: 0.9, green: 0.96, blue: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            mountain(in: &context, size: size, peak: CGPoint(x: 0.2, y: 0.5), width: 0.9,
                     color: Color(red: 0.55, green: 0.68, blue: 0.86))
            mountain(in: &context, size: size, peak: CGPoint(x: 0.82, y: 0.44), width: 1,
                     color: Color(red: 0.45, green: 0.6, blue: 0.82))
            mountain(in: &context, size: size, peak: CGPoint(x: 0.5, y: 0.62), width: 0.8,
                     color: Color(red: 0.66, green: 0.78, blue: 0.92))
            ground(in: &context, size: size)
            // All of it stands above the panel below the plate; behind the panel it would only smudge it.
            for (x, height) in [(0.06, 0.1), (0.16, 0.07), (0.9, 0.11), (0.8, 0.08)] {
                pine(in: &context, at: CGPoint(x: size.width * x, y: size.height * 0.72), height: size.height * height)
            }
            arch(in: &context, size: size)
            snow(in: &context, size: size)
        }
        .accessibilityHidden(true)
    }

    private func mountain(in context: inout GraphicsContext, size: CGSize, peak: CGPoint, width: CGFloat, color: Color) {
        let top = CGPoint(x: size.width * peak.x, y: size.height * peak.y)
        let base = size.height * 0.86
        let half = size.width * width / 2
        var shape = Path()
        shape.move(to: CGPoint(x: top.x - half, y: base))
        shape.addLine(to: top)
        shape.addLine(to: CGPoint(x: top.x + half, y: base))
        shape.closeSubpath()
        context.fill(shape, with: .color(color))
        // The snow cap, a quarter of the way down, with a ragged lower edge.
        let drop = (base - top.y) * 0.25, spread = half * 0.25
        var cap = Path()
        cap.move(to: top)
        cap.addLine(to: CGPoint(x: top.x + spread, y: top.y + drop))
        cap.addLine(to: CGPoint(x: top.x + spread * 0.45, y: top.y + drop * 0.72))
        cap.addLine(to: CGPoint(x: top.x, y: top.y + drop * 1.1))
        cap.addLine(to: CGPoint(x: top.x - spread * 0.5, y: top.y + drop * 0.72))
        cap.addLine(to: CGPoint(x: top.x - spread, y: top.y + drop))
        cap.closeSubpath()
        context.fill(cap, with: .color(.white))
    }

    private func ground(in context: inout GraphicsContext, size: CGSize) {
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: size.height * 0.71))
        hill.addQuadCurve(to: CGPoint(x: size.width, y: size.height * 0.7),
                          control: CGPoint(x: size.width * 0.5, y: size.height * 0.66))
        hill.addLine(to: CGPoint(x: size.width, y: size.height))
        hill.addLine(to: CGPoint(x: 0, y: size.height))
        hill.closeSubpath()
        // Snow in shade, so the white panel still stands out on it.
        context.fill(hill, with: .color(Color(red: 0.84, green: 0.91, blue: 0.99)))
    }

    private func pine(in context: inout GraphicsContext, at base: CGPoint, height: CGFloat) {
        for tier in 0..<3 {
            let top = base.y - height * (0.55 + 0.22 * CGFloat(tier))
            let bottom = base.y - height * 0.22 * CGFloat(tier)
            let half = height * (0.32 - 0.07 * CGFloat(tier))
            var shape = Path()
            shape.move(to: CGPoint(x: base.x, y: top))
            shape.addLine(to: CGPoint(x: base.x + half, y: bottom))
            shape.addLine(to: CGPoint(x: base.x - half, y: bottom))
            shape.closeSubpath()
            context.fill(shape, with: .color(Color(red: 0.16, green: 0.4, blue: 0.38)))
        }
    }

    /// The mouth of an ice cave with a few icicles.
    private func arch(in context: inout GraphicsContext, size: CGSize) {
        let centre = CGPoint(x: size.width * 0.5, y: size.height * 0.72)
        let radius = size.width * 0.13
        var mouth = Path()
        mouth.addArc(center: centre, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        context.stroke(mouth, with: .color(Color(red: 0.7, green: 0.86, blue: 0.98)), lineWidth: 14)
        for step in [-0.6, -0.2, 0.25, 0.65] {
            let x = centre.x + radius * step
            let y = centre.y - radius * (1 - step * step).squareRoot() + 6
            var icicle = Path()
            icicle.move(to: CGPoint(x: x - 4, y: y))
            icicle.addLine(to: CGPoint(x: x + 4, y: y))
            icicle.addLine(to: CGPoint(x: x, y: y + 16))
            icicle.closeSubpath()
            context.fill(icicle, with: .color(.white))
        }
    }

    private func snow(in context: inout GraphicsContext, size: CGSize) {
        let moment = reducesMotion ? 0 : time
        for index in 0..<36 {
            let speed = 0.025 + 0.012 * Double(index % 4)
            let y = (Double(index * 29 % 36) / 36 + moment * speed).truncatingRemainder(dividingBy: 1)
            let x = Double(index * 17 % 36) / 36 + sin(moment * 0.6 + Double(index)) * 0.012
            let radius = 1.5 + Double(index % 3)
            context.fill(Path(ellipseIn: CGRect(x: size.width * x - radius, y: size.height * y - radius,
                                                width: radius * 2, height: radius * 2)),
                         with: .color(.white.opacity(0.85)))
        }
    }
}

/// Where the crystal's unit coordinates land in a view (+y is up there, down on screen).
struct SnowFrame {
    let centre: CGPoint
    let scale: CGFloat

    init(size: CGSize) {
        centre = CGPoint(x: size.width / 2, y: size.height / 2)
        // Arms are 1 long, with the tip's plate reaching a little further.
        scale = min(size.width, size.height) / 2 / 1.14
    }

    func point(_ p: SnowPoint) -> CGPoint {
        CGPoint(x: centre.x + CGFloat(p.x) * scale, y: centre.y - CGFloat(p.y) * scale)
    }

    func path(_ polygon: SnowPolygon) -> Path {
        var path = Path()
        path.addLines(polygon.map { point($0) })
        path.closeSubpath()
        return path
    }
}

/// What the plate shows.
enum SnowPicture: Equatable {
    case whole(SnowArm)
    case missing(SnowArm, at: Int)
    case rings(SnowArm, turns: [Int])
    case broken(SnowArm, survives: [[Bool]], draft: [SnowBranch?])
    /// Put away, to be remembered.
    case hidden
    /// The finished crystal as a thin plate seen from an angle.
    case solid(SnowArm, SnowPose)
}

struct SnowCrystalCanvas: View {
    let picture: SnowPicture

    @Environment(\.colorSchemeContrast) private var contrast

    private var edge: CGFloat { contrast == .increased ? 2.5 : 1.5 }

    var body: some View {
        Canvas { context, size in
            let frame = SnowFrame(size: size)
            switch picture {
            case .whole(let arm):
                draw(SnowGeometry.crystal(arm), in: &context, frame: frame)
            case .missing(let arm, let index):
                draw(SnowGeometry.crystal(arm, missing: index), in: &context, frame: frame)
                gap(at: index, in: &context, frame: frame)
            case .rings(let arm, let turns):
                guides(arm, in: &context, frame: frame)
                // Ring by ring, so it shows which part turns with which button.
                for pieces in SnowGeometry.ringPieces(arm, turns: turns) { draw(pieces, in: &context, frame: frame) }
            case .broken(let arm, let survives, let draft):
                broken(arm, survives: survives, draft: draft, in: &context, frame: frame)
            case .hidden:
                hidden(in: &context, frame: frame)
            case .solid(let arm, let pose):
                solid(SnowGeometry.crystal(arm), pose: pose, in: &context, frame: frame)
            }
        }
    }

    /// Edges first and the faces over them, so only the outline of overlapping parts shows.
    private func draw(_ shapes: [SnowPolygon], in context: inout GraphicsContext, frame: SnowFrame) {
        let paths = shapes.map { frame.path($0) }
        for path in paths { context.stroke(path, with: .color(SnowPalette.iceEdge), lineWidth: edge * 2) }
        for path in paths { context.fill(path, with: .color(SnowPalette.ice)) }
    }

    private func line(from: SnowPoint, to: SnowPoint, in context: inout GraphicsContext, frame: SnowFrame, opacity: Double) {
        var path = Path()
        path.move(to: frame.point(from))
        path.addLine(to: frame.point(to))
        context.stroke(path, with: .color(.white.opacity(opacity)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6]))
    }

    private func mark(at point: SnowPoint, radius: Double, in context: inout GraphicsContext, frame: SnowFrame) {
        let centre = frame.point(point)
        let size = CGFloat(radius) * frame.scale
        let circle = Path(ellipseIn: CGRect(x: centre.x - size, y: centre.y - size, width: size * 2, height: size * 2))
        context.fill(circle, with: .color(SnowPalette.plate))
        context.stroke(circle, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        context.draw(Text("?").font(.system(size: max(10, size * 1.3), weight: .bold, design: .rounded)).foregroundStyle(.white),
                     at: centre)
    }

    /// Where the missing arm belongs.
    private func gap(at index: Int, in context: inout GraphicsContext, frame: SnowFrame) {
        let angle = SnowGeometry.armAngle(index)
        line(from: SnowPoint(0, SnowGeometry.coreRadius).turned(by: angle), to: SnowPoint(0, 1).turned(by: angle),
             in: &context, frame: frame, opacity: 0.8)
        mark(at: SnowPoint(0, 0.62).turned(by: angle), radius: 0.13, in: &context, frame: frame)
    }

    /// Faint lines where the arms belong and circles between the rings, so there is something to line up with.
    private func guides(_ arm: SnowArm, in context: inout GraphicsContext, frame: SnowFrame) {
        for index in 0..<SnowGeometry.armCount {
            line(from: SnowPoint(0, 0), to: SnowPoint(0, 1.1).turned(by: SnowGeometry.armAngle(index)),
                 in: &context, frame: frame, opacity: 0.45)
        }
        for radius in SnowGeometry.ringEdges(arm.branches.count).dropFirst().dropLast() {
            let size = CGFloat(radius) * frame.scale
            context.stroke(Path(ellipseIn: CGRect(x: frame.centre.x - size, y: frame.centre.y - size,
                                                  width: size * 2, height: size * 2)),
                           with: .color(.white.opacity(0.25)), lineWidth: 1)
        }
    }

    /// Whole parts where they survived, the player's choice (outlined with dashes) or a question mark where not.
    private func broken(_ arm: SnowArm, survives: [[Bool]], draft: [SnowBranch?], in context: inout GraphicsContext,
                        frame: SnowFrame) {
        let count = arm.branches.count
        let bare = SnowArm(Array(repeating: .none, count: count))
        var solid = [SnowGeometry.core]
        var chosen: [SnowPolygon] = []
        var marks: [SnowPoint] = []
        for index in 0..<SnowGeometry.armCount {
            let angle = SnowGeometry.armAngle(index)
            func turned(_ shapes: [SnowPolygon]) -> [SnowPolygon] { shapes.map { $0.map { $0.turned(by: angle) } } }
            solid += turned(SnowGeometry.arm(bare))
            for place in 0..<count {
                if survives.indices.contains(index), survives[index].indices.contains(place), survives[index][place] {
                    solid += turned(SnowGeometry.growth(arm.branches[place], place: place, of: count))
                } else if draft.indices.contains(place), let branch = draft[place], branch != .none {
                    chosen += turned(SnowGeometry.growth(branch, place: place, of: count))
                } else if draft.indices.contains(place), draft[place] == nil {
                    marks.append(SnowPoint(0, SnowGeometry.places(count)[place]).turned(by: angle))
                }
            }
        }
        draw(solid, in: &context, frame: frame)
        for shape in chosen {
            let path = frame.path(shape)
            context.fill(path, with: .color(SnowPalette.iceEdge.opacity(0.55)))
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
        for point in marks { mark(at: point, radius: 0.075, in: &context, frame: frame) }
    }

    private func hidden(in context: inout GraphicsContext, frame: SnowFrame) {
        let outline = frame.path(SnowGeometry.core.map { SnowPoint($0.x * 4.5, $0.y * 4.5) })
        context.fill(outline, with: .color(SnowPalette.iceBack.opacity(0.5)))
        context.stroke(outline, with: .color(.white), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        context.draw(Text("?").font(.system(size: frame.scale * 0.55, weight: .bold, design: .rounded)).foregroundStyle(.white),
                     at: frame.centre)
    }

    /// Back face, then the sides, then the front face.
    private func solid(_ shapes: [SnowPolygon], pose: SnowPose, in context: inout GraphicsContext, frame: SnowFrame) {
        let front = shapes.map { shape in shape.map { frame.point(pose.project($0, front: true).point) } }
        let back = shapes.map { shape in shape.map { frame.point(pose.project($0, front: false).point) } }
        func face(_ points: [CGPoint]) -> Path {
            var path = Path()
            path.addLines(points)
            path.closeSubpath()
            return path
        }
        for points in back { context.fill(face(points), with: .color(SnowPalette.iceBack)) }
        for (near, far) in zip(front, back) {
            for index in near.indices {
                let following = (index + 1) % near.count
                context.fill(face([near[index], near[following], far[following], far[index]]),
                             with: .color(SnowPalette.iceSide))
            }
        }
        for points in front { context.stroke(face(points), with: .color(SnowPalette.iceEdge), lineWidth: edge * 2) }
        for points in front { context.fill(face(points), with: .color(SnowPalette.ice)) }
    }
}

/// One arm on its own, pointing up: a choice to pick.
struct SnowArmIcon: View {
    let arm: SnowArm

    var body: some View {
        Canvas { context, size in
            // The arm reaches from about 0.12 to 1.07 and at most 0.29 to each side.
            let scale = min(size.height / 1.0, size.width / 0.62)
            let bottom = (size.height + scale * 0.95) / 2
            let paths = SnowGeometry.arm(arm).map { shape -> Path in
                var path = Path()
                path.addLines(shape.map { CGPoint(x: size.width / 2 + CGFloat($0.x) * scale,
                                                  y: bottom - CGFloat($0.y - 0.12) * scale) })
                path.closeSubpath()
                return path
            }
            for path in paths { context.stroke(path, with: .color(SnowPalette.iceEdge), lineWidth: 3) }
            for path in paths { context.fill(path, with: .color(SnowPalette.ice)) }
        }
    }
}
