import AppKit
import SceneKit

final class App: NSObject, NSApplicationDelegate {
    private static let sizes: [(name: String, scale: Double)] = [("Small", 0.7), ("Medium", 1), ("Large", 1.5), ("Absolute unit", 2.4)]
    private static let bedRules = ["At Nap Time", "Always Out", "No Bed"]
    private static let bedSpots = ["Left", "Middle", "Right"]

    private let defaults = UserDefaults.standard
    private var rig: CatRig!
    private var brain = Brain(position: .zero)
    private var window: NSPanel!
    private var bedWindow: NSPanel!
    private var bedShown = false
    private var bird = Bird()
    private var birdRig: BirdRig!
    private var birdWindow: NSPanel!
    private var status: NSStatusItem!
    private var link: CADisplayLink?
    private var lastTick = 0.0
    private var frameRate: Float = 0
    private var clickMonitor: Any?
    private let laptop = Laptop()
    private var senses = Senses()
    private var preview: (senses: Senses, until: Date)?
    private var pluggedIn: Bool?
    private var ledges: [Ledge] = []
    private var ledgesAt = 0.0
    private var stats = CommandLine.arguments.contains("--stats") ? Stats() : nil

    func applicationDidFinishLaunching(_ note: Notification) {
        let bed: (scene: SCNScene, camera: SCNNode)
        do { rig = try CatRig(); birdRig = try BirdRig(); bed = try Stage.bed() } catch {
            let alert = NSAlert()
            alert.messageText = "The models could not be loaded"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return NSApp.terminate(nil)
        }
        defaults.register(defaults: ["size": 1, "coat": 0, "chase": true, "windows": true, "react": true, "bed": 0, "bedSpot": 2, "bird": true])
        // The bed first, so the cat is in front of it.
        bedWindow = overlay(bed.scene, bed.camera)
        bedWindow.alphaValue = 0
        window = overlay(rig.scene, rig.camera)
        birdWindow = overlay(birdRig.scene, birdRig.camera)
        let m = NSEvent.mouseLocation
        brain.position = SIMD2(m.x + 200, m.y - 60)
        makeMenu()
        applySettings()

        // Mouse clicks can be observed without any special permission.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.brain.click()
        }
        laptop.start { [weak self] in self?.notice($0) }
        link = window.contentView!.displayLink(target: self, selector: #selector(tick))
        setFrameRate()
        link!.add(to: .main, forMode: .common)
    }

    private func notice(_ s: Senses) {
        senses = s
        let plugged = Laptop.battery()?.pluggedIn
        if plugged == true, pluggedIn == false, defaults.bool(forKey: "react") { brain.cheer() }
        pluggedIn = plugged
    }

    /// A see-through window that never takes clicks.
    private func overlay(_ scene: SCNScene, _ camera: SCNNode) -> NSPanel {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = SCNView(frame: .zero)
        view.scene = scene
        view.pointOfView = camera
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        window.contentView = view
        return window
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = min(lastTick == 0 ? 1 / 60 : link.timestamp - lastTick, 0.05)
        lastTick = link.timestamp
        if defaults.bool(forKey: "windows"), link.timestamp - ledgesAt > 0.4 {
            ledges = Windows.ledges(headroom: 72 * brain.size)
            ledgesAt = link.timestamp
        }
        let m = NSEvent.mouseLocation
        let screen = screen(at: m)?.frame ?? .zero
        let floor = self.screen(at: NSPoint(x: brain.position.x, y: brain.position.y + 1))?.visibleFrame ?? screen
        let was = brain.mood
        if let p = preview, p.until < Date() { preview = nil }
        brain.senses = preview?.senses ?? (defaults.bool(forKey: "react") ? senses : Senses())
        var world = Brain.World(mouse: SIMD2(m.x, m.y), min: SIMD2(screen.minX, screen.minY), max: SIMD2(screen.maxX, screen.maxY),
                                ground: Ledge(id: Ledge.ground, y: floor.minY, minX: floor.minX, maxX: floor.maxX), ledges: ledges)
        if let l = brain.ledge, l.id > 0 { world.perch = Windows.one(l.id) }
        let bedRule = defaults.integer(forKey: "bed")
        if bedRule != 2 {
            // Stays put on the screen with the Dock and menu bar.
            let home = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? floor
            let edge = 85 * brain.size
            let x = [home.minX + edge, home.midX, home.maxX - edge][min(max(defaults.integer(forKey: "bedSpot"), 0), 2)]
            if floor.minX...floor.maxX ~= x { world.bed = SIMD2(x, floor.minY) }
        }
        if defaults.bool(forKey: "bird") {
            bird.update(dt: dt, ledges: ledges, ground: world.ground, min: world.min, max: world.max, cat: brain)
            if bird.mood != .away { world.bird = bird.position; world.birdLedge = bird.ledge }
        }
        brain.update(dt: dt, world)
        placeBed(world.bed, out: bedRule == 1 || brain.bedtime || brain.ledge?.id == Ledge.bed)
        rig.update(brain, dt: dt)
        placeWindow()
        placeBird(dt)
        if was != brain.mood || bird.mood != .away { setFrameRate() }
        stats?.count(brain, at: link.timestamp)
    }

    private func screen(at p: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }

    /// Only a running cat needs every frame; drawing less keeps the CPU use low.
    private func setFrameRate() {
        var fps: Float = switch brain.mood { case .chase, .jump, .fall: 60; case .sit, .stroll: 30; case .nap: 15 }
        if bird.mood == .fly { fps = 60 } else if bird.mood == .perch { fps = max(fps, 30) }
        guard fps != frameRate else { return }
        frameRate = fps
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        for w in [window!, birdWindow!] { (w.contentView as? SCNView)?.preferredFramesPerSecond = Int(fps) }
    }

    private func placeBed(_ at: SIMD2<Double>?, out: Bool) {
        let show = out && at != nil
        if let at {
            let side = Stage.side * brain.size
            let frame = NSRect(x: at.x - side / 2, y: at.y + Brain.bedLift * brain.size - side * Stage.feet, width: side, height: side)
            if frame != bedWindow.frame { bedWindow.setFrame(frame, display: true) }
        }
        guard show != bedShown else { return }
        bedShown = show
        NSAnimationContext.runAnimationGroup { $0.duration = show ? 0.25 : 0.6; bedWindow.animator().alphaValue = show ? 1 : 0 }
    }

    private func placeBird(_ dt: Double) {
        let here = bird.mood != .away
        if here {
            birdRig.update(bird, dt: dt)
            let side = BirdRig.side * brain.size
            birdWindow.setFrame(NSRect(x: bird.position.x - side / 2, y: bird.position.y + 5 * brain.size - side * BirdRig.feet,
                                       width: side, height: side), display: false)
        }
        if here != birdWindow.isVisible { here ? birdWindow.orderFrontRegardless() : birdWindow.orderOut(nil) }
    }

    private func placeWindow() {
        let side = Stage.side * brain.size
        let origin = NSPoint(x: brain.position.x - side / 2, y: brain.position.y + brain.lift * brain.size - side * Stage.feet)
        if origin != window.frame.origin { window.setFrameOrigin(origin) }
    }

    // MARK: Menu

    private func makeMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "Desk Cat")
        let menu = NSMenu()
        menu.addItem(item("Pause", #selector(togglePause), key: "p"))
        menu.addItem(.separator())
        menu.addItem(item("Chase the Pointer", #selector(toggleChase)))
        menu.addItem(item("Climb on Windows", #selector(toggleWindows)))
        menu.addItem(item("React to the Laptop", #selector(toggleReact)))
        menu.addItem(submenu("Preview a Reaction", ["Busy CPU", "Low Battery", "Music"], #selector(pickPreview)))
        menu.addItem(.separator())
        menu.addItem(item("Bird Visits", #selector(toggleBird)))
        menu.addItem(item("Call the Bird", #selector(callBird)))
        menu.addItem(.separator())
        menu.addItem(submenu("Bed", Self.bedRules, #selector(pickBed)))
        menu.addItem(submenu("Bed Spot", Self.bedSpots, #selector(pickBedSpot)))
        menu.addItem(submenu("Coat", Coat.all.map(\.name), #selector(pickCoat)))
        menu.addItem(submenu("Size", Self.sizes.map(\.name), #selector(pickSize)))
        menu.addItem(.separator())
        menu.addItem(item("Quit Desk Cat", #selector(quit), key: "q"))
        status.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func submenu(_ title: String, _ names: [String], _ action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (n, name) in names.enumerated() {
            let i = item(name, action)
            i.tag = n
            sub.addItem(i)
        }
        parent.submenu = sub
        return parent
    }

    private func applySettings() {
        let coat = min(max(defaults.integer(forKey: "coat"), 0), Coat.all.count - 1)
        let size = min(max(defaults.integer(forKey: "size"), 0), Self.sizes.count - 1)
        rig.wear(Coat.all[coat])
        brain.size = Self.sizes[size].scale
        bird.size = brain.size
        status.menu?.item(withTitle: "Bird Visits")?.state = defaults.bool(forKey: "bird") ? .on : .off
        brain.chases = defaults.bool(forKey: "chase")
        brain.climbs = defaults.bool(forKey: "windows")
        status.menu?.item(withTitle: "Chase the Pointer")?.state = brain.chases ? .on : .off
        status.menu?.item(withTitle: "Climb on Windows")?.state = brain.climbs ? .on : .off
        status.menu?.item(withTitle: "React to the Laptop")?.state = defaults.bool(forKey: "react") ? .on : .off
        let side = Stage.side * brain.size
        window.setContentSize(NSSize(width: side, height: side))
        placeWindow()
        bedWindow.orderFrontRegardless()
        window.orderFrontRegardless()
        check("Bed", defaults.integer(forKey: "bed"))
        check("Bed Spot", defaults.integer(forKey: "bedSpot"))
        check("Coat", coat)
        check("Size", size)
    }

    private func check(_ menu: String, _ tag: Int) {
        status.menu?.item(withTitle: menu)?.submenu?.items.forEach { $0.state = $0.tag == tag ? .on : .off }
    }

    @objc private func pickBed(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "bed"); applySettings() }
    @objc private func pickBedSpot(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "bedSpot"); applySettings() }
    @objc private func pickCoat(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "coat"); applySettings() }
    @objc private func pickSize(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "size"); applySettings() }
    @objc private func toggleChase() { defaults.set(!brain.chases, forKey: "chase"); applySettings() }
    @objc private func toggleWindows() { defaults.set(!brain.climbs, forKey: "windows"); applySettings() }
    @objc private func toggleBird() {
        defaults.set(!defaults.bool(forKey: "bird"), forKey: "bird")
        bird.shoo()
        applySettings()
    }
    @objc private func callBird() {
        if !defaults.bool(forKey: "bird") { toggleBird() }
        bird.call()
    }
    @objc private func toggleReact() { defaults.set(!defaults.bool(forKey: "react"), forKey: "react"); applySettings() }
    @objc private func pickPreview(_ i: NSMenuItem) {
        preview = (Senses(hot: i.tag == 0, tired: i.tag == 1, music: i.tag == 2), Date() + 12)
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func togglePause(_ i: NSMenuItem) {
        let pause = !link!.isPaused
        link!.isPaused = pause
        lastTick = 0
        i.title = pause ? "Resume" : "Pause"
        if pause { birdWindow.orderOut(nil) }
        for w in [bedWindow!, window!] { pause ? w.orderOut(nil) : w.orderFrontRegardless() }
    }
}

/// `--stats` prints mood, frame rate and CPU use every two seconds.
struct Stats {
    private var frames = 0, since = 0.0, cpu = 0.0

    mutating func count(_ brain: Brain, at now: Double) {
        frames += 1
        guard now - since > 2 else { return }
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        let used = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        if since > 0 {
            let took = now - since
            let on = brain.ledge.map { $0.id == Ledge.ground ? "ground" : $0.id == Ledge.bed ? "bed" : "window" } ?? "-"
            let s = brain.senses
            fputs("\(brain.hunting ? "hunting " : "")\(s.hot ? "hot " : "")\(s.tired ? "tired " : "")\(s.music ? "music " : "")\(brain.mood) on \(on)  \(Int(Double(frames) / took)) fps  \(Int((used - cpu) / took * 100))% cpu\n", stderr)
        }
        (frames, since, cpu) = (0, now, used)
    }
}
