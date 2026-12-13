import SwiftUI
import RealityKit
import UIKit
import simd
import os
import PofudukCore

/// What stands in the 3D storm valley: its camera and lights, Pofuduk and pools of hazards and pickups. Everything is
/// made once; each frame only places and shows it from the engine's state, in the same spots as the flat drawing.
/// Nothing here decides anything about the game.
@MainActor
final class StormEscapeStage {
    let anchor = AnchorEntity(world: .zero)
    private let character = Pofuduk3DCharacter()
    private let animations: CharacterAnimationController
    private let shieldRing = StormEntityFactory.circle(StormEntityFactory.shieldPink, dashes: 20)
    private let shieldMark = StormEntityFactory.template(.shield)
    private let protectionRing = StormEntityFactory.circle(StormEntityFactory.protectionMint, dashes: nil)
    private var dizzy: [Entity] = []
    private var arrows: [Entity] = []
    private var pools: [StormDrawn.Kind: [Entity]] = [:]
    private var inUse: [StormDrawn.Key: Entity] = [:]

    init() {
        animations = CharacterAnimationController(character: character, animation: .floating)
        for _ in 0..<3 { dizzy.append(StormEntityFactory.dizzyStar()) }
        for _ in 0..<StormLook.windStreakCount { arrows.append(StormEntityFactory.windArrow()) }
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = Float(StormSceneMapping.verticalFieldOfView)
        camera.camera.near = 1
        camera.camera.far = 200
        anchor.addChild(camera)

        let sun = DirectionalLight()
        sun.light.intensity = 3200
        sun.look(at: .zero, from: SIMD3<Float>(3, 8, 6), relativeTo: nil)
        anchor.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 1400
        fill.look(at: .zero, from: SIMD3<Float>(-4, 2, 7), relativeTo: nil)
        anchor.addChild(fill)

        character.setGround(up: SIMD3<Float>(0, 1, 0), landed: false)   // he flies: no shadow
        character.root.isEnabled = false
        anchor.addChild(character.root)
        for entity in [shieldRing, shieldMark, protectionRing] + dizzy + arrows {
            entity.isEnabled = false
            anchor.addChild(entity)
        }
        for kind in StormDrawn.Kind.allCases {
            let template = StormEntityFactory.template(kind)
            pools[kind] = (0..<StormLook.capacity(kind)).map { _ in
                let copy = template.clone(recursive: true)
                copy.isEnabled = false
                anchor.addChild(copy)
                return copy
            }
        }
    }

    func dress(_ outfit: [SkyAccessory]) { character.setOutfit(outfit) }

    /// How many things of a kind are on screen (the tests compare this with the rules).
    func shownCount(_ kind: StormDrawn.Kind) -> Int { pools[kind]?.filter { $0.isEnabled }.count ?? 0 }

    func update(engine: StormEscapeEngine, mood: CharacterMood, field size: CGSize, focalLength: Double,
                time: TimeInterval, reducesMotion: Bool) {
        let field = StormFieldProjection(width: Double(size.width), height: Double(size.height))
        let mapping = StormSceneMapping(field: field, focalLength: focalLength)
        placePofuduk(engine, mood: mood, mapping: mapping, time: time, still: reducesMotion)
        placeThings(engine.drawnObjects, mapping: mapping, time: time, still: reducesMotion)
        placeWind(engine.activeWind, mapping: mapping, time: time, still: reducesMotion)
    }

    // MARK: Pofuduk

    private func placePofuduk(_ engine: StormEscapeEngine, mood: CharacterMood, mapping: StormSceneMapping,
                              time: TimeInterval, still: Bool) {
        let field = mapping.field
        let spot = field.point(x: engine.playerX, depth: 0)
        let side = field.playerSide
        let middle = spot.y - side * 0.37
        let depth = mapping.playerViewDepth
        let centre = mapping.place(screenX: spot.x, screenY: middle, viewDepth: depth).position.simd
        let blinking = engine.isInvulnerable && !engine.isProtected

        animations.intensity = still ? 0.35 : 1
        animations.rest(in: StormLook.pose(mood: mood, dazed: engine.isDazed), at: time)
        animations.update(at: time)
        character.root.isEnabled = true
        // The body's middle is 0.145 above its origin.
        character.root.position = centre - SIMD3<Float>(0, 0.145, 0)
        let pulse: Float = blinking && !still ? 1 + 0.04 * Float(sin(time * 12)) : 1
        character.root.scale = SIMD3<Float>(repeating: pulse)

        // Rings and the umbrella lie just in front of him.
        func front(_ x: Double, _ y: Double, lift: Double = 0) -> (position: SkyVec3, shrink: Float) {
            mapping.place(screenX: x, screenY: y, viewDepth: depth, towardCamera: StormSceneMapping.forwardBias + lift)
        }
        func ring(_ entity: Entity, shown: Bool, radius: Double) {
            entity.isEnabled = shown
            guard shown else { return }
            let placed = front(spot.x, middle)
            entity.position = placed.position.simd
            entity.scale = SIMD3<Float>(repeating: mapping.metres(points: side * radius, viewDepth: depth) * placed.shrink)
        }
        ring(shieldRing, shown: engine.hasShield, radius: 0.575)
        ring(protectionRing, shown: engine.isProtected, radius: 0.65)   // clear of the shield's dashes
        shieldMark.isEnabled = engine.hasShield
        if engine.hasShield {
            // Under him, on the ring: beside or above him it would look like one more umbrella to collect.
            let placed = front(spot.x, middle + side * 0.6, lift: 0.1)
            shieldMark.position = placed.position.simd
            shieldMark.scale = SIMD3<Float>(repeating: mapping.metres(points: side * 0.09, viewDepth: depth) * placed.shrink)
        }
        character.setFaded(blinking)
        for (index, star) in dizzy.enumerated() {
            star.isEnabled = engine.isDazed
            let angle = Float(still ? 0 : time * 4) + Float(index) * 2 * .pi / 3
            star.position = centre + SIMD3<Float>(cos(angle) * 0.42, 0.62 + sin(angle) * 0.07, 0.3 + sin(angle) * 0.2)
        }
    }

    // MARK: Hazards and pickups

    private func placeThings(_ things: [StormDrawn], mapping: StormSceneMapping, time: TimeInterval, still: Bool) {
        let present = Set(things.map(\.key))
        for (key, entity) in inUse where !present.contains(key) {
            entity.isEnabled = false
            inUse[key] = nil
        }
        for thing in things {
            let entity: Entity
            if let used = inUse[thing.key] {
                entity = used
            } else {
                guard let free = pools[thing.kind]?.first(where: { !$0.isEnabled }) else { continue }
                inUse[thing.key] = free
                entity = free
            }
            entity.isEnabled = true
            if thing.kind == .lightning {
                placeLightning(entity, thing, mapping: mapping, time: time, still: still)
            } else {
                place(entity, thing, mapping: mapping, time: time, still: still)
            }
        }
    }

    private func place(_ entity: Entity, _ thing: StormDrawn, mapping: StormSceneMapping, time: TimeInterval, still: Bool) {
        let spot = mapping.field.point(x: thing.x, depth: thing.depth)
        let half = max(StormLook.minimumHalfPoints(thing.kind), mapping.field.length(thing.halfWidth, depth: thing.depth))
        let depth = mapping.viewDepth(depth: thing.depth)
        let placed = mapping.place(screenX: spot.x, screenY: spot.y, viewDepth: depth,
                                   towardCamera: StormSceneMapping.forwardBias)
        entity.position = placed.position.simd
        entity.scale = SIMD3<Float>(repeating: mapping.metres(points: half, viewDepth: depth) * placed.shrink * Float(thing.fade))
        guard !still else { return }
        let phase = Float(time) + Float(thing.key.id)
        switch thing.kind {
        case .hail:
            entity.findEntity(named: "tumble")?.orientation = simd_quatf(angle: phase * 2.2, axis: simd_normalize(SIMD3<Float>(1, 1, 0)))
        case .star, .energy:
            entity.orientation = simd_quatf(angle: sin(phase * 2.4) * 0.6, axis: SIMD3<Float>(0, 1, 0))
        case .sun:
            entity.orientation = StormEntityFactory.turn(phase * 0.8)
        case .stormCloud, .lightning, .shield:
            break
        }
    }

    private func placeLightning(_ entity: Entity, _ thing: StormDrawn, mapping: StormSceneMapping,
                                time: TimeInterval, still: Bool) {
        let field = mapping.field
        let ground = field.point(x: thing.x, depth: 0)
        let half = max(StormLook.minimumHalfPoints(.lightning), field.length(thing.halfWidth, depth: 0))
        let depth = mapping.playerViewDepth

        /// Puts a part at a point of the screen; returns its position and the metres one screen point takes there.
        func at(_ x: Double, _ y: Double, lift: Double = 0) -> (position: SIMD3<Float>, point: Float) {
            let placed = mapping.place(screenX: x, screenY: y, viewDepth: depth,
                                       towardCamera: StormSceneMapping.forwardBias + lift)
            return (placed.position.simd, mapping.metres(points: 1, viewDepth: depth) * placed.shrink)
        }

        if let cloud = entity.findEntity(named: "cloud") {
            cloud.isEnabled = thing.phase == .approaching
            let spot = at(ground.x, field.height * 0.04 + half * 0.45)
            let size = spot.point * Float(half)
            cloud.position = spot.position
            cloud.scale = SIMD3<Float>(size, size * 0.6, size * 0.6)
        }
        let warning = thing.phase == .warning
        // The warning lies on the ground: seen at a slant, 0.42 as tall as it is wide.
        let flat = simd_quatf(angle: -acos(0.42), axis: SIMD3<Float>(1, 0, 0))
        if let ring = entity.findEntity(named: "ring") {
            ring.isEnabled = warning
            let spot = at(ground.x, ground.y)
            let pulse = still ? 1 : 1 + 0.08 * Float(sin(time * 14))
            ring.position = spot.position
            ring.orientation = flat
            ring.scale = SIMD3<Float>(repeating: spot.point * Float(half + 4) * pulse)
        }
        if let disc = entity.findEntity(named: "disc") {
            disc.isEnabled = warning
            let spot = at(ground.x, ground.y)
            let size = spot.point * Float(half * (0.95 + 0.1 * thing.warningProgress))
            disc.position = spot.position
            disc.orientation = flat
            disc.scale = SIMD3<Float>(size, size, size * 0.02)
        }
        if let mark = entity.findEntity(named: "mark") {
            mark.isEnabled = warning
            let spot = at(ground.x, ground.y, lift: 0.4)
            mark.position = spot.position
            mark.scale = SIMD3<Float>(repeating: spot.point * Float(max(10, half * 0.48)))   // inside the patch
        }
        if let beam = entity.findEntity(named: "beam") {
            beam.isEnabled = warning
            let bottom = ground.y - half * 0.9
            let dash = bottom / Double(StormEntityFactory.beamDots) * 0.45
            for (index, dot) in Array(beam.children).enumerated() {
                // Behind him: the beam must not cross his face.
                let spot = at(ground.x, bottom * (Double(index) + 0.5) / Double(StormEntityFactory.beamDots),
                              lift: -(StormSceneMapping.forwardBias + 0.7))
                dot.position = spot.position
                dot.scale = SIMD3<Float>(spot.point * Float(2 + 1.5 * thing.warningProgress), spot.point * Float(dash),
                                         spot.point)
            }
        }
        if let bolt = entity.findEntity(named: "bolt") {
            bolt.isEnabled = thing.phase == .active
            guard thing.phase == .active else { return }
            let pieces = Array(bolt.children)
            let corners = StormLook.boltPoints(steps: StormEntityFactory.boltSteps)
            let widths = [max(10, half * 0.5), max(6, half * 0.3), max(2, half * 0.1)]
            for (layer, width) in widths.enumerated() {
                for step in 0..<StormEntityFactory.boltSteps {
                    let index = layer * StormEntityFactory.boltSteps + step
                    guard index < pieces.count, step + 1 < corners.count else { continue }
                    let lift = Double(layer) * 0.05
                    let from = at(ground.x + corners[step].x * half, ground.y * corners[step].t, lift: lift)
                    let to = at(ground.x + corners[step + 1].x * half, ground.y * corners[step + 1].t, lift: lift)
                    let delta = to.position - from.position
                    let thickness = from.point * Float(width)
                    pieces[index].position = (from.position + to.position) / 2
                    pieces[index].orientation = StormEntityFactory.turn(atan2(delta.y, delta.x))
                    pieces[index].scale = SIMD3<Float>(simd_length(delta) + thickness * 0.5, thickness, 0.02)
                }
            }
        }
    }

    // MARK: Wind

    private func placeWind(_ wind: Double, mapping: StormSceneMapping, time: TimeInterval, still: Bool) {
        let blowing = wind != 0
        // Behind everything else.
        let depth = mapping.viewDepth(depth: 1) + 2
        for (index, arrow) in arrows.enumerated() {
            arrow.isEnabled = blowing
            guard blowing else { continue }
            let streak = StormLook.windStreak(index, time: time, direction: wind, still: still)
            let placed = mapping.place(screenX: streak.x * mapping.field.width, screenY: streak.y * mapping.field.height,
                                       viewDepth: depth)
            arrow.position = placed.position.simd
            arrow.orientation = StormEntityFactory.turn(wind > 0 ? 0 : .pi)
            arrow.scale = SIMD3<Float>(repeating: mapping.metres(points: 46, viewDepth: depth))
        }
    }
}

/// The 3D valley's view: its own clear `ARView` (non-AR: no camera, no permission) over the flat sky and ground.
/// It is made for the first storm round, kept for the next ones and let go when the world closes. It has no frame
/// work of its own: the game's clock draws it.
@MainActor
final class StormEscapeScene {
    let arView: ARView
    let stage = StormEscapeStage()
    private var measured: (size: CGSize, focalLength: Double)?

    init() {
        arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        arView.environment.background = .color(.clear)
        arView.isOpaque = false
        arView.backgroundColor = .clear
        arView.renderOptions.insert(.disableMotionBlur)
        arView.renderOptions.insert(.disableDepthOfField)
        arView.renderOptions.insert(.disableHDR)
        arView.isUserInteractionEnabled = false
        arView.isAccessibilityElement = false
        arView.accessibilityElementsHidden = true
        arView.scene.addAnchor(stage.anchor)
    }

    func draw(_ engine: StormEscapeEngine, mood: CharacterMood, time: TimeInterval, reducesMotion: Bool) {
        let size = arView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        stage.update(engine: engine, mood: mood, field: size, focalLength: focalLength(for: size), time: time,
                     reducesMotion: reducesMotion)
    }

    /// The camera's focal length as RealityKit really has it: which side its field of view is measured along is not
    /// documented before iOS 18.
    private func focalLength(for size: CGSize) -> Double {
        if let measured, measured.size == size { return measured.focalLength }
        let expected = StormSceneMapping.focalLength(verticalFieldOfView: StormSceneMapping.verticalFieldOfView,
                                                     height: Double(size.height))
        guard let middle = arView.project(SIMD3<Float>(0, 0, -10)),
              let aside = arView.project(SIMD3<Float>(1, 0, -10)) else { return expected }
        let focal = Double(aside.x - middle.x) * 10
        // Nothing sensible yet: use the expected one and measure again next frame.
        guard focal > expected * 0.4, focal < expected * 2.5 else { return expected }
        measured = (size, focal)
        #if DEBUG
        Logger(subsystem: "com.pofuduk.app", category: "skyworld")
            .notice("STORM3D focal length \(focal, privacy: .public), expected \(expected, privacy: .public)")
        #endif
        return focal
    }
}

/// Holds the scene's view. A new holder for each game screen adopts it, so a screen on its way out cannot take it.
struct StormEscapeSceneContainer: UIViewRepresentable {
    let scene: StormEscapeScene

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.isUserInteractionEnabled = false
        scene.arView.frame = holder.bounds
        scene.arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(scene.arView)
        return holder
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
