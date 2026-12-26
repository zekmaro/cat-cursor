import AppKit
import SceneKit

final class App: NSObject, NSApplicationDelegate {
    private static let sizes: [(name: String, scale: Double)] = [("Small", 0.7), ("Medium", 1), ("Large", 1.5), ("Absolute unit", 2.4)]
    private static let baseSide = 160.0
    /// Height of the cat's feet in the window, as a fraction of its side.
    private static let feet = 0.27

    private let defaults = UserDefaults.standard
    private var rig: CatRig!
    private var brain = Brain(position: .zero)
    private var window: NSPanel!
    private var status: NSStatusItem!
    private var link: CADisplayLink?
    private var lastTick = 0.0
    private var lift = 0.0
    private var clickMonitor: Any?
    private let laptop = Laptop()
    private var senses = Senses()
    private var preview: (senses: Senses, until: Date)?
    private var pluggedIn: Bool?
    private var ledges: [Ledge] = []
    private var ledgesAt = 0.0
    private var stats = CommandLine.arguments.contains("--stats") ? Stats() : nil

    func applicationDidFinishLaunching(_ note: Notification) {
        do { rig = try CatRig(modelURL: modelURL()) } catch {
            let alert = NSAlert()
            alert.messageText = "The cat model could not be loaded"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return NSApp.terminate(nil)
        }
        defaults.register(defaults: ["size": 1, "coat": 0, "chase": true, "windows": true, "react": true])
        makeWindow()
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

    private func makeWindow() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = SCNView(frame: .zero)
        view.scene = rig.scene
        view.pointOfView = rig.camera
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        window.contentView = view

        let m = NSEvent.mouseLocation
        brain.position = SIMD2(m.x + 200, m.y - 60)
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
        if let l = brain.ledge, l.id != Ledge.ground { world.perch = Windows.one(l.id) }
        brain.update(dt: dt, world)
        rig.update(brain, dt: dt)
        // The brain tracks the middle of the cat. On an edge, raise it so the front paws, which reach
        // lower on screen, rest on the edge instead of hanging below it (or off the screen).
        let paws = brain.ledge == nil ? (brain.inAir ? lift : 0) : (brain.mood == .nap ? 21 : 10)
        lift += (paws - lift) * (1 - exp(-dt * 12))
        placeWindow()
        if was != brain.mood { setFrameRate() }
        stats?.count(brain, at: link.timestamp)
    }

    private func screen(at p: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }

    /// Only a running cat needs every frame; drawing less keeps the CPU use low.
    private func setFrameRate() {
        let fps: Float = switch brain.mood { case .chase, .jump, .fall: 60; case .sit, .stroll: 30; case .nap: 15 }
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
    }

    private func placeWindow() {
        let side = Self.baseSide * brain.size
        let origin = NSPoint(x: brain.position.x - side / 2, y: brain.position.y + lift * brain.size - side * Self.feet)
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
        brain.chases = defaults.bool(forKey: "chase")
        brain.climbs = defaults.bool(forKey: "windows")
        status.menu?.item(withTitle: "Chase the Pointer")?.state = brain.chases ? .on : .off
        status.menu?.item(withTitle: "Climb on Windows")?.state = brain.climbs ? .on : .off
        status.menu?.item(withTitle: "React to the Laptop")?.state = defaults.bool(forKey: "react") ? .on : .off
        let side = Self.baseSide * brain.size
        window.setContentSize(NSSize(width: side, height: side))
        placeWindow()
        window.orderFrontRegardless()
        status.menu?.item(withTitle: "Coat")?.submenu?.items.forEach { $0.state = $0.tag == coat ? .on : .off }
        status.menu?.item(withTitle: "Size")?.submenu?.items.forEach { $0.state = $0.tag == size ? .on : .off }
    }

    @objc private func pickCoat(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "coat"); applySettings() }
    @objc private func pickSize(_ i: NSMenuItem) { defaults.set(i.tag, forKey: "size"); applySettings() }
    @objc private func toggleChase() { defaults.set(!brain.chases, forKey: "chase"); applySettings() }
    @objc private func toggleWindows() { defaults.set(!brain.climbs, forKey: "windows"); applySettings() }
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
        pause ? window.orderOut(nil) : window.orderFrontRegardless()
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
            let on = brain.ledge.map { $0.id == Ledge.ground ? "ground" : "window" } ?? "-"
            let s = brain.senses
            fputs("\(s.hot ? "hot " : "")\(s.tired ? "tired " : "")\(s.music ? "music " : "")\(brain.mood) on \(on)  \(Int(Double(frames) / took)) fps  \(Int((used - cpu) / took * 100))% cpu\n", stderr)
        }
        (frames, since, cpu) = (0, now, used)
    }
}

func modelURL() -> URL {
    Bundle.main.url(forResource: "cat", withExtension: "usdc")
        ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/cat.usdc")
}
