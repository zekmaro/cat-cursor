import AppKit
import SceneKit

struct Coat {
    let name: String, coat: Int, stripe: Int, cream: Int
    static let all = [
        Coat(name: "Marmalade", coat: 0xF2994A, stripe: 0xC9651F, cream: 0xFFF1DC),
        Coat(name: "Smoke", coat: 0x929CAB, stripe: 0x5F6979, cream: 0xF1F3F6),
        Coat(name: "Midnight", coat: 0x3A3844, stripe: 0x24222C, cream: 0x5A5766),
        Coat(name: "Vanilla", coat: 0xFAEBD3, stripe: 0xE3BF8F, cream: 0xFFFFFF),
        Coat(name: "Matcha", coat: 0xA9C77F, stripe: 0x779A50, cream: 0xF8F6DF),
        Coat(name: "Bubblegum", coat: 0xF7AFC6, stripe: 0xDF7DA0, cream: 0xFFF3F6),
    ]
}

private func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
}

/// Loads the Blender model and poses its parts by name. Axes are Blender's: the cat faces -Y, Z is up.
final class CatRig {
    /// Every number that describes a pose. Poses are blended by easing each value.
    private struct Pose {
        var pitch = 0.0, drop = 0.0
        var frontLeg = 0.0, frontStretch = 1.0, backLeg = 0.0, splay = 0.0
        var headPitch = 0.0, headYaw = 0.0, headRoll = 0.0
        var tailLift = 0.0, tailCurl = 0.0
        var asleep = 0.0, groove = 0.0, sweat = 0.0, tired = 0.0

        mutating func ease(to t: Pose, _ k: Double) {
            func go(_ p: WritableKeyPath<Pose, Double>) { self[keyPath: p] += (t[keyPath: p] - self[keyPath: p]) * k }
            for p in [\Pose.pitch, \.drop, \.frontLeg, \.frontStretch, \.backLeg, \.splay, \.headPitch, \.headYaw,
                      \.headRoll, \.tailLift, \.tailCurl, \.asleep, \.groove, \.sweat, \.tired] { go(p) }
        }
    }

    let scene = SCNScene()
    let camera = SCNNode()
    private let turntable = SCNNode()
    private var parts: [String: SCNNode] = [:]
    private var restPosition: [String: SIMD3<Float>] = [:]
    private var tailRise: [Double] = []   // how steeply each tail segment points up
    private var materials: [String: [SCNMaterial]] = [:]
    private let shadow = SCNNode()
    private var zs: [SCNNode] = []
    private var pose = Pose()
    private var time = 0.0
    private var nextBlink = 2.0

    init(modelURL: URL) throws {
        let model = try SCNScene(url: modelURL, options: [.convertToYUp: false])
        // Blender is Z-up, SceneKit is Y-up.
        let zUp = SCNNode()
        zUp.simdOrientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        scene.rootNode.addChildNode(zUp)
        zUp.addChildNode(turntable)
        model.rootNode.childNodes.forEach { turntable.addChildNode($0) }

        turntable.enumerateHierarchy { node, _ in
            if let name = node.name, self.parts[name] == nil {
                self.parts[name] = node
                self.restPosition[name] = node.simdPosition
            }
            for m in node.geometry?.materials ?? [] {
                m.lightingModel = .physicallyBased
                self.materials[m.name ?? "", default: []].append(m)
            }
        }
        for needed in ["body", "head", "leg_FL", "leg_FR", "leg_BL", "leg_BR", "tail_1", "eye_L", "eye_R", "shut_L", "shut_R"]
        where parts[needed] == nil {
            throw NSError(domain: "DeskCat", code: 1, userInfo: [NSLocalizedDescriptionKey: "The model has no part named “\(needed)”."])
        }
        var n = 1
        while parts["tail_\(n)"] != nil {
            let next = restPosition["tail_\(n + 1)"].map { atan2(Double($0.z), Double($0.y)) }
            tailRise.append(next ?? tailRise.last ?? 0)
            n += 1
        }
        addCameraAndLights()
        addShadow(to: zUp)
        addSnores()
    }

    func wear(_ c: Coat) {
        for (name, hex) in [("coat", c.coat), ("stripe", c.stripe), ("cream", c.cream)] {
            materials[name]?.forEach { $0.diffuse.contents = color(hex) }
        }
    }

    // MARK: Animation

    func update(_ brain: Brain, dt: Double) {
        time += dt
        let pace = min(brain.speed / brain.size / 500, 1)      // 0 stroll … 1 sprint
        let moving = !brain.inAir && (brain.mood == .chase || brain.mood == .stroll || brain.speed > 25)
        let awake = brain.mood != .nap
        let panting = brain.senses.hot && awake
        let breath = sin(time * (panting ? 13 : awake ? 2.6 : 1.7)) * (panting ? 1.9 : 1)

        var t = Pose()
        if brain.mood == .fall {
            // Belly down, legs out, regretting everything.
            t.pitch = 0.12
            t.frontLeg = -0.5 + 0.35 * sin(time * 26); t.backLeg = 0.5 + 0.35 * sin(time * 26 + 2); t.splay = 0.75
            t.headPitch = -0.25
            t.tailLift = 0.5; t.tailCurl = 0.15
        } else if brain.mood == .jump {
            let climb = max(-1, min(1, brain.velocity.y / (700 * brain.size)))
            t.pitch = -0.45 * climb
            t.frontLeg = -1.0; t.backLeg = 0.9 * climb + 0.2
            t.headPitch = 0.2 * climb
            t.tailLift = 0.35; t.tailCurl = 0.12
        } else if moving {
            t.headPitch = -0.08 - 0.12 * pace
            t.pitch = 0.05 * sin(brain.stride * 2) * pace
            t.tailLift = 0.25 - 0.35 * pace
            t.tailCurl = 0.12
        } else if brain.mood == .nap {
            t.drop = 0.29
            t.frontLeg = -1.25; t.backLeg = -1.2; t.splay = 0.18
            t.headPitch = 0.10; t.headRoll = 0.16
            t.tailLift = -0.30
            t.asleep = 1
        } else {
            t.pitch = -0.50; t.drop = 0.13
            t.frontLeg = 0.42; t.frontStretch = 1.42; t.backLeg = -0.95; t.splay = 0.16
            let look = simd_clamp(brain.toMouse / (120 * brain.size), SIMD2(-1, -1), SIMD2(1, 1))
            t.headPitch = 0.44 - 0.28 * look.y
            t.headYaw = max(-0.8, min(0.8, look.x * 0.9 - brain.yaw))
            t.headRoll = 0.10 * sin(time * 0.6)
            t.tailLift = -0.75; t.tailCurl = 0.05
        }
        t.groove = brain.senses.music && awake ? 1 : 0
        t.sweat = panting ? 1 : 0
        t.tired = brain.senses.tired ? 1 : 0
        if brain.mood == .sit {
            if panting { t.headPitch += 0.10 }
            if brain.senses.tired { t.headPitch += 0.16 + 0.12 * max(0, sin(time * 0.9)); t.tailLift -= 0.15 }
        }
        pose.ease(to: t, 1 - exp(-dt * (brain.mood == .nap ? 4 : 12)))
        let p = pose

        turntable.simdOrientation = simd_quatf(angle: Float(brain.yaw), axis: [0, 0, 1])

        let gait = moving ? 0.35 + 0.65 * pace : 0
        let bounce = gait * 0.09 * abs(sin(brain.stride))
        let hop = 0.38 * sin(.pi * brain.startle) + 0.10 * sin(.pi * brain.swat)
        // Dancing on the spot, 118 beats a minute.
        let dance = brain.mood == .sit ? p.groove : 0
        let beat = time * .pi * 118 / 60
        let bop = dance * 0.10 * abs(sin(beat)), sway = dance * sin(beat)
        move("body", up: bop + bounce + hop - p.drop - 0.12 * sin(.pi * brain.squash))
        turn("body", x: p.pitch, y: gait * 0.05 * sin(brain.stride) + 0.10 * sway)
        let puff = 1 + 0.014 * breath, flat = 0.26 * sin(.pi * brain.squash)
        parts["body"]!.simdScale = [Float(puff + flat * 0.6), 1, Float(puff - flat)]

        for (name, front, left) in [("leg_FL", true, 1.0), ("leg_FR", true, -1.0), ("leg_BL", false, 1.0), ("leg_BR", false, -1.0)] {
            // Trot: diagonal legs move together.
            let phase = brain.stride + ((front == (left > 0)) ? 0 : .pi)
            var swing = gait * 0.85 * sin(phase) + (front ? p.frontLeg : p.backLeg)
            var stretch = front ? p.frontStretch : 1.0
            if front {                           // paws take turns on the beat
                let lift = dance * max(0, left * sin(beat))
                swing -= 0.95 * lift
                stretch += 0.05 * lift
            }
            // Swat with the paw nearest the pointer.
            if front, brain.swat > 0, (brain.toMouse.x > 0) == (left > 0) {
                let reach = sin(.pi * brain.swat)
                swing -= 1.75 * reach
                stretch += 0.25 * reach
            }
            turn(name, x: swing, y: -left * p.splay)
            parts[name]!.simdScale = [1, 1, Float(stretch)]
        }

        turn("head", x: p.headPitch - gait * 0.05 * sin(brain.stride * 2), y: p.headRoll + 0.20 * sway, z: p.headYaw)

        let wag = moving ? 0.10 : (p.asleep > 0.5 ? 0.03 : 0.17)
        // The tail is modelled curving upward. To wrap it round the sleeping cat, each joint first
        // flattens its segment, then curls, with the parent's flattening undone.
        let curl = p.asleep * 0.50 * max(-1, min(1, brain.yaw / 0.4))
        func about(_ angle: Double, _ axis: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: Float(angle), axis: axis) }
        var parentRise = 0.0
        for (i, rise) in tailRise.enumerated() {
            let wave = wag * (1 + dance) * sin((dance > 0.5 ? beat : time * (moving ? 7 : 2.1)) - Double(i) * 0.65)
            let flat = rise * p.asleep
            parts["tail_\(i + 1)"]!.simdOrientation =
                about((i == 0 ? p.tailLift : 0) + p.tailCurl + parentRise, [1, 0, 0]) * about(wave + curl, [0, 0, 1]) * about(-flat, [1, 0, 0])
            parentRise = flat
        }

        let twitch = max(0, sin(time * 1.3) - 0.97) * 9 * sin(time * 40)
        turn("ear_L", y: 0.2 * twitch, z: 0)
        turn("ear_R", y: p.asleep * -0.1, z: 0)

        // Eyes: blink while awake, happy arcs while asleep, wide when startled.
        if time > nextBlink + 0.16 { nextBlink = time + .random(in: 1.8...5) }
        let blinking = time > nextBlink ? sin((time - nextBlink) / 0.16 * .pi) : 0
        let shut = p.asleep > 0.6
        for s in ["L", "R"] {
            parts["eye_\(s)"]!.isHidden = shut
            parts["shut_\(s)"]!.isHidden = !shut
            let wide = Float(brain.mood == .fall ? 1.3 : 1 + 0.25 * brain.startle)
            parts["eye_\(s)"]!.simdScale = [wide, 1, wide * Float(max(0.08, 1 - blinking - p.asleep - 0.45 * p.tired))]
        }

        show("headphones", p.groove)
        for i in 1...3 {
            let name = "sweat_\(i)"
            let u = (time * 0.75 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            show(name, p.sweat * min(1, u * 5) * min(1, (1 - u) * 4))
            if let rest = restPosition[name] { parts[name]?.simdPosition = rest + [0, Float(-0.05 * u), Float(-0.24 * u)] }
        }
        // The battery sign floats over the head and always faces the viewer.
        show("battery", p.tired * (0.94 + 0.06 * sin(time * 4)))
        turn("battery", x: -0.35, z: -brain.yaw)
        if let rest = restPosition["battery"] {
            let drop = brain.mood == .nap ? 0.45 : 0
            parts["battery"]?.simdPosition = [0, 0, rest.z + Float(0.03 * sin(time * 2) + hop - drop)]
        }

        let lift = CGFloat(1 - 0.9 * (hop + bounce))
        shadow.isHidden = brain.inAir
        shadow.scale = SCNVector3(lift, lift, 1)
        shadow.simdOrientation = turntable.simdOrientation

        for (i, z) in zs.enumerated() {
            let u = (time * 0.36 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            z.opacity = CGFloat(p.asleep * sin(.pi * u))
            z.isHidden = p.asleep < 0.05
            let side = brain.yaw < 0 ? -1.0 : 1.0
            z.position = SCNVector3(side * (0.55 + 0.35 * u + 0.08 * sin(u * 9)), 1.15 + 0.95 * u, 1.2)
            let s = 0.010 + 0.014 * u
            z.scale = SCNVector3(s, s, s)
        }
    }

    private func turn(_ name: String, x: Double = 0, y: Double = 0, z: Double = 0) {
        parts[name]?.simdOrientation = simd_quatf(angle: Float(z), axis: [0, 0, 1])
            * simd_quatf(angle: Float(y), axis: [0, 1, 0]) * simd_quatf(angle: Float(x), axis: [1, 0, 0])
    }

    /// Pops an accessory in or out. Models without it are fine.
    private func show(_ name: String, _ amount: Double) {
        parts[name]?.isHidden = amount < 0.03
        parts[name]?.simdScale = SIMD3(repeating: Float(max(amount, 0.03)))
    }

    private func move(_ name: String, up: Double) {
        parts[name]!.simdPosition = restPosition[name]! + [0, 0, Float(up)]
    }

    // MARK: Stage

    private func addCameraAndLights() {
        let c = SCNCamera()
        c.usesOrthographicProjection = true
        c.orthographicScale = 1.75
        c.zFar = 40
        camera.camera = c
        camera.position = SCNVector3(0, 5.9, 9)
        camera.look(at: SCNVector3(0, 0.95, 0))
        scene.rootNode.addChildNode(camera)

        func light(_ type: SCNLight.LightType, _ intensity: CGFloat, _ hex: Int, from: SCNVector3? = nil) {
            let n = SCNNode()
            n.light = SCNLight()
            n.light!.type = type
            n.light!.intensity = intensity
            n.light!.color = color(hex)
            if let from { n.position = from; n.look(at: SCNVector3Zero) }
            scene.rootNode.addChildNode(n)
        }
        light(.ambient, 520, 0xEDE6FF)
        light(.directional, 820, 0xFFF3E0, from: SCNVector3(-4, 8, 6))
        light(.directional, 260, 0xD6E4FF, from: SCNVector3(6, 3, -4))
    }

    private func addShadow(to parent: SCNNode) {
        let image = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { _ in
            // Many stops along a smooth falloff, so there is no visible rim.
            let stops = (0...16).map { CGFloat($0) / 16 }
            let colors = stops.map { NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42 * pow(1 - $0 * $0, 2.2)) }
            NSGradient(colors: colors, atLocations: stops, colorSpace: .sRGB)!
                .draw(fromCenter: NSPoint(x: 64, y: 64), radius: 0, toCenter: NSPoint(x: 64, y: 64), radius: 64, options: [])
            return true
        }
        let plane = SCNPlane(width: 1.9, height: 2.4)
        let m = plane.firstMaterial!
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.writesToDepthBuffer = false
        shadow.geometry = plane
        shadow.renderingOrder = -1
        parent.addChildNode(shadow)
    }

    private func addSnores() {
        for _ in 0..<3 {
            let text = SCNText(string: "z", extrusionDepth: 2)
            text.font = NSFont.systemFont(ofSize: 18, weight: .black)
            text.flatness = 0.2
            text.firstMaterial!.lightingModel = .constant
            text.firstMaterial!.diffuse.contents = color(0x8FA8E8)
            let n = SCNNode(geometry: text)
            n.isHidden = true
            scene.rootNode.addChildNode(n)
            zs.append(n)
        }
    }
}
