import AppKit
import SceneKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
}

/// The camera, light and scale shared by everything on the desktop, so separate windows line up.
enum Stage {
    /// Side of a window in points at size 1, and in model units.
    static let side = 160.0, unitsAcross = 3.5
    /// Height of the standing point in the window, as a fraction of its side.
    static let feet = 0.27
    /// How much shorter upright things look because the camera looks down.
    static let upright = 9 / (9 * 9 + 4.95 * 4.95).squareRoot()

    /// Loads a Blender export into a node that turns Blender's Z-up into SceneKit's Y-up.
    static func load(_ name: String) throws -> SCNNode {
        let model = try SCNScene(url: modelURL(name), options: [.convertToYUp: false])
        let zUp = SCNNode()
        zUp.simdOrientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        model.rootNode.childNodes.forEach { zUp.addChildNode($0) }
        zUp.enumerateHierarchy { n, _ in n.geometry?.materials.forEach { $0.lightingModel = .physicallyBased } }
        return zUp
    }

    static func light(_ scene: SCNScene, across: Double = unitsAcross, middle: Double = 0.95) -> SCNNode {
        let camera = SCNNode()
        let c = SCNCamera()
        c.usesOrthographicProjection = true
        c.orthographicScale = across / 2
        c.zFar = 40
        camera.camera = c
        camera.position = SCNVector3(0, middle + 4.95, 9)
        camera.look(at: SCNVector3(0, middle, 0))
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
        return camera
    }

    static func shadow(width: CGFloat, depth: CGFloat) -> SCNNode {
        let image = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { _ in
            // Many stops along a smooth falloff, so there is no visible rim.
            let stops = (0...16).map { CGFloat($0) / 16 }
            let colors = stops.map { NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42 * pow(1 - $0 * $0, 2.2)) }
            NSGradient(colors: colors, atLocations: stops, colorSpace: .sRGB)!
                .draw(fromCenter: NSPoint(x: 64, y: 64), radius: 0, toCenter: NSPoint(x: 64, y: 64), radius: 64, options: [])
            return true
        }
        let plane = SCNPlane(width: width, height: depth)
        let m = plane.firstMaterial!
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.writesToDepthBuffer = false
        let shadow = SCNNode()
        shadow.geometry = plane
        shadow.renderingOrder = -1
        return shadow
    }

    /// The bed as it stands on the desktop.
    static func bed() throws -> (scene: SCNScene, camera: SCNNode) {
        let scene = SCNScene(), model = try load("bed")
        model.addChildNode(shadow(width: 3.3, depth: 3.1))
        scene.rootNode.addChildNode(model)
        return (scene, light(scene))
    }
}

func modelURL(_ name: String) -> URL {
    Bundle.main.url(forResource: name, withExtension: "usdc")
        ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(name).usdc")
}
