import SwiftUI
import RealityKit

/// Shows the scene's `ARView` (a plain, non-AR RealityKit view: no camera, no permission).
struct SkyWorldARViewContainer: UIViewRepresentable {
    let scene: SkyWorldScene

    func makeUIView(context: Context) -> ARView { scene.arView }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
