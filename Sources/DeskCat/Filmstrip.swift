import AppKit
import Metal
import SceneKit

/// `DeskCat --filmstrip out.png` acts out every behaviour with a pretend mouse and saves the
/// frames as one picture, to check a new model without running the app.
func renderFilmstrip(to path: String) throws {
    let rig = try CatRig(modelURL: modelURL())
    var brain = Brain(position: SIMD2(700, 400))
    let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    renderer.scene = rig.scene
    renderer.pointOfView = rig.camera
    rig.scene.background.contents = NSColor(white: 0.93, alpha: 1)

    let ground = Ledge(id: Ledge.ground, y: 0, minX: 0, maxX: 1280)
    let shots: [(String, Double)] = [
        ("sit", 1.5), ("chase left", 1.75), ("chase left", 1.85), ("chase up-right", 3.2), ("chase down", 4.7),
        ("sit", 7), ("swat", 8.15), ("swat", 8.22), ("nap", 21), ("woken", 22.2),
        ("smoke", 24), ("midnight", 24.1), ("vanilla", 24.2), ("matcha", 24.3), ("bubblegum", 24.4),
    ]
    // Then a second act on a window: wait for each mood and take its picture mid-way.
    let act2: [(Brain.Mood, Double)] = [(.jump, 0.12), (.jump, 0.2), (.sit, 0.13), (.stroll, 0.5), (.fall, 0.2)]
    // Then the reactions, sitting still.
    let act3: [(String, Senses, Double)] = [
        ("busy CPU", Senses(hot: true), 1.5), ("low battery", Senses(tired: true), 2),
        ("music", Senses(music: true), 1.5), ("music", Senses(music: true), 0.25), ("music", Senses(music: true), 0.25),
    ]
    let cell = 300.0, columns = 5
    let rows = (shots.count + act2.count + act3.count + columns - 1) / columns
    let sheet = NSImage(size: NSSize(width: cell * Double(columns), height: cell * Double(rows)))
    var t = 0.0, clicked = false, woke = false
    sheet.lockFocus()
    func shoot(_ n: Int, _ label: String) {
        SCNTransaction.flush()
        let image = renderer.snapshot(atTime: t, with: CGSize(width: cell, height: cell), antialiasingMode: .multisampling4X)
        let at = NSPoint(x: Double(n % columns) * cell, y: Double(rows - 1 - n / columns) * cell)
        image.draw(in: NSRect(origin: at, size: NSSize(width: cell, height: cell)))
        ("\(label) · \(brain.mood)" as NSString).draw(at: NSPoint(x: at.x + 8, y: at.y + 8), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
    }
    for (n, shot) in shots.enumerated() {
        while t < shot.1 {
            t += 1 / 60
            let mouse: SIMD2<Double> = t < 1.6 ? [640, 440] : t < 3 ? [150, 440] : t < 4.4 ? [900, 800] : [900, 150]
            if t > 8, !clicked { brain.click(); clicked = true }
            if t > 22, !woke { brain.click(); woke = true }
            brain.climbs = false
            brain.update(dt: 1 / 60, .init(mouse: mouse, min: [0, 0], max: [1280, 900], ground: ground))
            rig.update(brain, dt: 1 / 60)
        }
        if n >= 10 { rig.wear(Coat.all[n - 9]) }
        shoot(n, shot.0)
    }

    rig.wear(Coat.all[0])
    let window = WindowFrame(id: 7, minX: 300, minY: 100, maxX: 1000, maxY: 500)
    brain = Brain(position: [650, 300])
    brain.chases = false
    for (n, (mood, wait)) in act2.enumerated() {
        var held = 0.0, limit = 60.0
        while held < wait, limit > 0 {
            t += 1 / 60; limit -= 1 / 60
            let gone = mood == .fall
            brain.update(dt: 1 / 60, .init(mouse: [900, 700], min: [0, 0], max: [1280, 900], ground: ground,
                                           ledges: gone ? [] : visibleLedges([window]), perch: gone ? nil : window))
            rig.update(brain, dt: 1 / 60)
            held = brain.mood == mood ? held + 1 / 60 : 0
        }
        shoot(shots.count + n, "window")
    }
    brain = Brain(position: [562, 402])
    for (n, (label, senses, length)) in act3.enumerated() {
        brain.climbs = false
        brain.senses = senses
        for _ in 0..<Int(length * 60) {
            t += 1 / 60
            brain.update(dt: 1 / 60, .init(mouse: [500, 440], min: [0, 0], max: [1280, 900], ground: ground))
            rig.update(brain, dt: 1 / 60)
        }
        shoot(shots.count + act2.count + n, label)
    }
    sheet.unlockFocus()
    let png = NSBitmapImageRep(data: sheet.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: path))
}
