import Combine
import RealityKit
import UIKit
import simd
import PofudukCore

/// The 3D Sky World: sky, the square with Pofuduk, five floating islands joined by rainbow bridges, drifting clouds,
/// and a little weather over each island. Everything is built once from simple shapes; per frame only transforms
/// change (no entities are created while it runs). Rules and numbers come from the core; this class only draws them.
@MainActor
final class SkyWorldScene {
    let arView: ARView
    let character = Pofuduk3DCharacter()
    let animations: CharacterAnimationController
    let camera = SkyWorldCameraController(start: SkyCameraPlan.arrival)

    /// Called with the island that was tapped, or with nil for Pofuduk himself.
    var onTap: ((SkyIsland?) -> Void)?
    /// Called once, when the view is on screen and has run a few frames.
    var onFirstFrames: (() -> Void)?
    private var framesOnScreen = 0
    /// 0 ... 1 (low power / low quality draws fewer moving things).
    var effectDensity: Float = 1 { didSet { applyDensity() } }
    var reducesMotion = false {
        didSet { animations.intensity = reducesMotion ? 0.35 : 1 }
    }

    private let anchor = AnchorEntity(world: .zero)
    private let cameraEntity = PerspectiveCamera()
    private var islands: [SkyIsland: Entity] = [:]
    private var clouds: [Entity] = []
    /// Small quick clouds that cross the sky.
    private var puffs: [Entity] = []
    private var weather: [SkyIsland: SkyIslandWeatherNode] = [:]
    private var bolts: [Entity] = []
    /// The island names, shown while the camera rests on the whole square.
    private var signs: [Entity] = []
    private var lookingAtSquare = false
    /// Where Pofuduk stands (without the island's bobbing), where he is heading and the flight under way.
    private var stand = SkyFlight.square
    private var destination: SkyIsland?
    private var flight: (from: SkyFlight.Stand, start: TimeInterval)?
    private var highlighted: SkyIsland?
    private let tapTarget = SkyTapTarget()
    private var subscription: Cancellable?
    private var lastTime: TimeInterval?
    private var time: TimeInterval = 0

    init() {
        arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        animations = CharacterAnimationController(character: character, animation: .idle)
        // The sky is a gradient drawn behind the view (SkyWorldView), so the view itself is clear.
        arView.environment.background = .color(.clear)
        arView.isOpaque = false
        arView.backgroundColor = .clear
        arView.renderOptions.insert(.disableMotionBlur)
        arView.renderOptions.insert(.disableDepthOfField)
        arView.renderOptions.insert(.disableHDR)
        arView.isAccessibilityElement = false
        arView.accessibilityElementsHidden = true
        buildScene()
        tapTarget.onTap = { [weak self] point in self?.handleTap(at: point) }
        arView.addGestureRecognizer(UITapGestureRecognizer(target: tapTarget, action: #selector(SkyTapTarget.handle(_:))))
        applyShot(camera.shot)
        showSigns()
        resume()
    }

    /// The per-frame work (again, once a game that covered the world is over).
    func resume() {
        guard subscription == nil else { return }
        subscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            let delta = event.deltaTime
            MainActor.assumeIsolated { self?.update(deltaTime: delta) }
        }
    }

    /// Stops the per-frame work (the world is closed or covered by a game).
    func stop() {
        subscription?.cancel()
        subscription = nil
    }

    // MARK: Building

    private func buildScene() {
        arView.scene.addAnchor(anchor)
        anchor.addChild(cameraEntity)
        cameraEntity.camera.near = 0.1
        cameraEntity.camera.far = 80

        let sun = DirectionalLight()
        sun.light.intensity = 3200
        sun.look(at: .zero, from: SIMD3<Float>(3, 8, 6), relativeTo: nil)
        anchor.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 1400
        fill.look(at: .zero, from: SIMD3<Float>(-4, 2, 7), relativeTo: nil)
        anchor.addChild(fill)

        // The square: a soft white platform with a pink rim and a rocky underside.
        let square = Entity()
        square.name = "square"
        square.addChild(SkyWorldEntityFactory.sphere(SkyWorldPalette.cloudWhite, radius: SkyWorldLayout.squareRadius,
                                                     stretch: SIMD3<Float>(1, 0.2, 1)))
        square.addChild(SkyWorldEntityFactory.sphere(SkyWorldPalette.cloudPink, radius: SkyWorldLayout.squareRadius * 1.04,
                                                     at: SIMD3<Float>(0, -0.03, 0), stretch: SIMD3<Float>(1, 0.1, 1)))
        let rock = SkyWorldEntityFactory.cone(SkyWorldPalette.rock, radius: SkyWorldLayout.squareRadius * 0.85, height: 1.0,
                                              at: SIMD3<Float>(0, -0.15, 0))
        rock.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        square.addChild(rock)
        anchor.addChild(square)

        character.root.scale = SIMD3<Float>(repeating: stand.scale)
        character.root.position = stand.position.simd
        character.root.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.75)]))
        anchor.addChild(character.root)

        for placement in SkyWorldLayout.placements {
            let island = SkyWorldEntityFactory.island(placement.island, radius: placement.radius)
            island.position = placement.position.simd
            island.components.set(CollisionComponent(shapes: [.generateSphere(radius: placement.radius * 1.25)]))
            anchor.addChild(island)
            islands[placement.island] = island
            bolts += Self.entities(named: "bolt", in: island)
            signs += Self.entities(named: "sign", in: island)
            let particles = SkyIslandWeatherNode(island: placement.island, radius: placement.radius)
            island.addChild(particles.root)
            weather[placement.island] = particles
        }
        for bridge in SkyWorldLayout.bridges {
            anchor.addChild(SkyWorldEntityFactory.bridge(bridge))
        }

        let colors = [SkyWorldPalette.cloudWhite, SkyWorldPalette.cloudPink, SkyWorldPalette.cloudWhite]
        let spots: [(Float, Float, Float, Float)] = [
            (-4.5, 1.8, -3.0, 1.1), (4.6, 5.2, -7.0, 1.4), (-5.5, 6.5, -9.0, 1.6), (2.5, -2.4, -1.0, 1.0),
            (-4.0, 6.8, -11.0, 1.8), (5.5, 1.0, -5.0, 1.2), (-3.0, -2.0, -4.0, 1.3), (0.5, 4.8, -12.0, 1.7)
        ]
        for (index, spot) in spots.enumerated() {
            let blobs = PofudukCloudShape.backgroundCloudBlobs(seed: index % 3)
            let cloud = SkyWorldEntityFactory.cloud(blobs: blobs, color: colors[index % 3], scale: spot.3, rings: 14, segments: 28)
            cloud.position = SIMD3<Float>(spot.0, spot.1, spot.2)
            anchor.addChild(cloud)
            clouds.append(cloud)
        }
        // One small shape shared by all the quick puffs.
        let puff = SkyWorldEntityFactory.cloud(blobs: PofudukCloudShape.backgroundCloudBlobs(seed: 1),
                                               color: SkyWorldPalette.cloudWhite, scale: 1, rings: 10, segments: 20)
        for index in 0..<10 {
            let copy = puff.clone(recursive: true)
            let step = Float(index)
            copy.scale = SIMD3<Float>(repeating: 0.16 + 0.05 * Float(index % 3))
            copy.position = SIMD3<Float>(-7 + step * 1.45, -1.6 + Float((index * 7) % 10) * 0.95, -1.5 - Float((index * 3) % 7))
            anchor.addChild(copy)
            puffs.append(copy)
        }
        applyDensity()
    }

    private static func entities(named name: String, in entity: Entity) -> [Entity] {
        var found: [Entity] = entity.name == name ? [entity] : []
        for child in entity.children { found += entities(named: name, in: child) }
        return found
    }

    private func applyDensity() {
        let count = max(2, Int((Float(clouds.count) * effectDensity).rounded()))
        for (index, cloud) in clouds.enumerated() { cloud.isEnabled = index < count }
        let small = Int((Float(puffs.count) * effectDensity).rounded())
        for (index, puff) in puffs.enumerated() { puff.isEnabled = index < small }
    }

    // MARK: Control

    func setOutfit(_ items: [SkyAccessory]) { character.setOutfit(items) }

    func moveCamera(to target: SkyCameraTarget) {
        camera.move(to: target.shot, reduceMotion: reducesMotion)
        applyShot(camera.shot)
        lookingAtSquare = target == .overview
        showSigns()
    }

    /// Closer in, a name would be huge or behind the buttons at the top, so it is only shown from the square.
    private func showSigns() {
        let show = lookingAtSquare && !camera.isMoving
        for sign in signs { sign.isEnabled = show }
    }

    func highlight(_ island: SkyIsland?) { highlighted = island }

    /// Pofuduk flies to a chosen island (nil: home to the square). With Reduce Motion he is simply there.
    func fly(to island: SkyIsland?) {
        guard island != destination else { return }
        // Start from where he is seen, so a flight that is cut short never jumps.
        let seen = SkyFlight.Stand(position: SkyVec3(character.root.position.x, character.root.position.y, character.root.position.z),
                                   scale: character.root.scale.x, up: stand.up)
        destination = island
        character.tintShadow(SkyWorldPalette.shadow(on: island))
        let seconds = SkyFlight.duration(reduceMotion: reducesMotion)
        guard seconds > 0 else {
            flight = nil
            stand = SkyFlight.stand(on: island)
            placeCharacter(settled: 1)
            if island != nil { animations.play(.happy, for: 1.6, at: time) }
            return
        }
        flight = (seen, time)
        animations.play(.flying, for: seconds, then: .happy, for: 1.2, at: time)
    }

    /// Pofuduk's resting clip and one-off clips (a second clip can follow the first).
    func rest(in animation: PofudukAnimation) { animations.rest(in: animation, at: time) }
    func play(_ animation: PofudukAnimation, for seconds: TimeInterval) { animations.play(animation, for: seconds, at: time) }
    func play(_ animation: PofudukAnimation, for seconds: TimeInterval, then next: PofudukAnimation, for after: TimeInterval) {
        animations.play(animation, for: seconds, then: next, for: after, at: time)
    }
    func setSpeechEnergy(_ energy: Double) { animations.speechEnergy = energy }

    // MARK: Frame

    private func update(deltaTime: TimeInterval) {
        if framesOnScreen < 3, arView.window != nil {
            framesOnScreen += 1
            if framesOnScreen == 3 { onFirstFrames?() }
        }
        let dt = min(deltaTime, 0.1)
        time += dt
        applyShot(camera.advance(by: dt))
        showSigns()
        animations.update(at: time)

        let motion: Float = reducesMotion ? 0 : 1
        for placement in SkyWorldLayout.placements {
            guard let island = islands[placement.island] else { continue }
            let bob = motion * 0.09 * sin(Float(time) * 0.8 + placement.bobPhase)
            island.position = SIMD3<Float>(placement.position.x, placement.position.y + bob, placement.position.z)
            let wanted: Float = highlighted == placement.island ? 1.1 : 1
            let current = island.scale.x
            island.scale = SIMD3<Float>(repeating: current + (wanted - current) * min(1, Float(dt) * 8))
        }
        for (index, cloud) in clouds.enumerated() where cloud.isEnabled {
            let drift = motion * 0.15 * sin(Float(time) * 0.2 + Float(index))
            cloud.position.x += drift * Float(dt)
        }
        for (index, puff) in puffs.enumerated() where puff.isEnabled {
            puff.position.x += motion * (0.22 + 0.06 * Float(index % 4)) * Float(dt)
            if puff.position.x > 7.5 { puff.position.x = -7.5 }
        }
        for (_, particles) in weather { particles.update(time: time, density: effectDensity, still: reducesMotion) }
        let boltsShow = reducesMotion || SkyIslandWeather.boltsShow(at: time)
        for bolt in bolts { bolt.isEnabled = boltsShow }
        moveCharacter()
    }

    private func moveCharacter() {
        guard let current = flight else { placeCharacter(settled: 1); return }
        let seconds = SkyFlight.duration(reduceMotion: false)
        let t = Float(min(1, (time - current.start) / seconds))
        stand = SkyFlight.point(from: current.from, to: SkyFlight.stand(on: destination), t: t)
        if t >= 1 { flight = nil }
        placeCharacter(settled: t)
    }

    /// `settled` 0 ... 1: how much he already moves with the island he is landing on (its bobbing and highlight).
    private func placeCharacter(settled: Float) {
        var position = stand.position.simd
        if let destination, let island = islands[destination] {
            let home = SkyWorldLayout.placement(of: destination).position.simd
            let bob = island.position - home
            // A highlighted island grows: his feet (where the shadow lies) stay on its surface.
            let landing = SkyFlight.stand(on: destination)
            let feet = landing.position.simd - SIMD3<Float>(0, SkyFlight.shadowDrop * landing.scale, 0)
            let grown = (feet - home) * (island.scale.x - 1)
            position += (bob + grown) * settled
        }
        character.root.position = position
        character.root.scale = SIMD3<Float>(repeating: stand.scale)
        character.setGround(up: stand.up.simd, landed: flight == nil)
    }

    private func applyShot(_ shot: SkyCameraShot) {
        cameraEntity.camera.fieldOfViewInDegrees = shot.fieldOfView
        cameraEntity.look(at: shot.target.simd, from: shot.position.simd, relativeTo: nil)
    }

    // MARK: Taps

    private func handleTap(at point: CGPoint) {
        // Everything under the finger: Pofuduk stands inside his island's tap sphere, and a tap on him is for him.
        var island: SkyIsland?
        for hit in arView.entities(at: point) {
            var entity: Entity? = hit
            while let current = entity {
                if current.name == "pofuduk" {
                    onTap?(nil)
                    return
                }
                if island == nil, current.name.hasPrefix("island.") {
                    island = SkyIsland(rawValue: String(current.name.dropFirst("island.".count)))
                }
                entity = current.parent
            }
        }
        if let island { onTap?(island) }
    }
}

/// UIKit wants an Objective-C target for a tap recogniser; the scene keeps this one alive.
@MainActor
final class SkyTapTarget: NSObject {
    var onTap: ((CGPoint) -> Void)?

    @objc func handle(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view, recognizer.state == .ended else { return }
        onTap?(recognizer.location(in: view))
    }
}
