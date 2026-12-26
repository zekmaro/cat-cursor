import SceneKit

/// Poses the bird's parts by name.
final class BirdRig {
    /// A smaller window than the cat's, at the same scale.
    static let across = 2.1875, middle = 0.5
    static let side = Stage.side * across / Stage.unitsAcross
    static let feet = 0.5 - middle * Stage.upright / across

    let scene = SCNScene()
    private(set) var camera = SCNNode()
    private let turntable = SCNNode()
    private let shadow = Stage.shadow(width: 0.8, depth: 0.9)
    private var parts: [String: SCNNode] = [:]
    private var open = 0.0      // wings: 0 folded, 1 flying
    private var time = 0.0

    init() throws {
        let model = try Stage.load("bird")
        model.childNodes.forEach { turntable.addChildNode($0) }
        model.addChildNode(turntable)
        model.addChildNode(shadow)
        scene.rootNode.addChildNode(model)
        camera = Stage.light(scene, across: Self.across, middle: Self.middle)
        var found: [String: SCNNode] = [:]
        // The export wraps everything in a node also called "bird"; keep the innermost one.
        turntable.enumerateHierarchy { n, _ in
            if let name = n.name, found[name] == nil || name == "bird" { found[name] = n }
        }
        parts = found
    }

    func update(_ bird: Bird, dt: Double) {
        time += dt
        let flying = bird.mood == .fly
        open += ((flying ? 1 : 0) - open) * (1 - exp(-dt * 16))
        turntable.simdOrientation = simd_quatf(angle: Float(bird.yaw), axis: [0, 0, 1])

        let beat = sin(bird.flap)
        let nod = sin(.pi * bird.peck) * (0.8 + 0.2 * sin(bird.peck * 25))
        let climb = max(-0.5, min(0.5, bird.velocity.y / 700))
        let bounce: Double = 0.14 * sin(.pi * bird.hop)
        let bob: Double = -0.05 * open * beat
        turntable.simdPosition = SIMD3<Float>(0, 0, Float(bounce + bob))
        turn("bird", x: nod * 1.0 - open * climb, y: 0)
        turn("tail", x: -0.25 * nod + open * 0.2 * beat + 0.06 * sin(time * 5), y: 0)
        for (s, left) in [("L", 1.0), ("R", -1.0)] {
            // Folded against the side, or swung up level and beating.
            turn("wing_\(s)", x: 0, y: -left * open * (1.5 + 0.85 * beat))
            parts["wing_\(s)"]?.simdScale = [1, Float(1 + 0.15 * open), Float(1 + 0.75 * open)]
            turn("leg_\(s)", x: open * 1.1 - nod * 1.0, y: 0)
            let blink = sin(time * 1.7) > 0.985
            parts["eye_\(s)"]?.simdScale = [1, 1, blink ? 0.1 : 1]
        }
        shadow.isHidden = flying
    }

    private func turn(_ name: String, x: Double, y: Double) {
        parts[name]?.simdOrientation = simd_quatf(angle: Float(y), axis: [0, 1, 0]) * simd_quatf(angle: Float(x), axis: [1, 0, 0])
    }
}
