import AppKit
import Metal
import SceneKit

/// `DeskCat --demo [readme|wide|tall]` acts out a demo on a pretend desktop and writes raw RGBA video
/// frames to standard output, and the time of each caption and sound to standard error.
/// `DeskCat --art <folder>` draws the README pictures. See docs/make.sh and docs/video.sh.
/// Everything shown is the real behaviour, animation and models; only the desktop is drawn.
enum Demo {
    struct Layout {
        var size: NSSize, fps: Int, cat: Double, ground: Double, bed: Double
        var main: WindowFrame, other: WindowFrame
        var perch: Double           // where on the main window scenes start
        var isVideo = true
        var isTall: Bool { size.height > size.width }

        static let readme = Layout(size: NSSize(width: 900, height: 560), fps: 20, cat: 1.3, ground: 0, bed: 760,
                                   main: .init(id: 1, minX: 70, minY: 120, maxX: 520, maxY: 385),
                                   other: .init(id: 2, minX: 560, minY: 190, maxX: 850, maxY: 330), perch: 270, isVideo: false)
        static let wide = Layout(size: NSSize(width: 960, height: 540), fps: 60, cat: 1.4, ground: 0, bed: 820,
                                 main: .init(id: 1, minX: 70, minY: 88, maxX: 560, maxY: 306),
                                 other: .init(id: 2, minX: 605, minY: 160, maxX: 905, maxY: 280), perch: 240)
        static let tall = Layout(size: NSSize(width: 540, height: 960), fps: 60, cat: 1.55, ground: 150, bed: 415,
                                 main: .init(id: 1, minX: 20, minY: 420, maxX: 520, maxY: 640),
                                 other: .init(id: 2, minX: 250, minY: 230, maxX: 510, maxY: 370), perch: 130)
    }

    static var layout = Layout.readme
    static let pixels = 2
    private static var size: NSSize { layout.size }
    private static var ground: Ledge { Ledge(id: Ledge.ground, y: layout.ground, minX: 0, maxX: size.width) }
    private static var bedAt: SIMD2<Double> { SIMD2(layout.bed, layout.ground) }

    /// One instant. All value types, so a scene can be acted first and drawn afterwards.
    private struct Moment {
        var brain: Brain, bird: Bird
        var mouse: SIMD2<Double>
        var windows: [WindowFrame]
        var sinceClick = 9.0
    }

    private struct Clip {
        var caption: String, moments: [Moment]
        var opening: String?        // shown first, for a moment
    }

    // MARK: Acting

    private static func act(from start: Moment, seconds: Double, _ direct: (Double, inout Moment) -> Void = { _, _ in }) -> [Moment] {
        var m = start, out: [Moment] = []
        let dt = 1 / 60.0
        for i in 0..<Int(seconds * 60) {
            m.sinceClick += dt
            direct(Double(i) * dt, &m)
            let ledges = visibleLedges(m.windows).filter { $0.y < size.height - 90 }
            var w = Brain.World(mouse: m.mouse, min: [0, 0], max: [size.width, size.height - 25], ground: ground, ledges: ledges,
                                perch: m.windows.first { $0.id == m.brain.ledge?.id }, bed: bedAt)
            m.bird.update(dt: dt, ledges: ledges, ground: ground, min: w.min, max: w.max, cat: m.brain)
            if m.bird.mood != .away { w.bird = m.bird.position; w.birdLedge = m.bird.ledge }
            m.brain.update(dt: dt, w)
            out.append(m)
        }
        return out
    }

    /// The cat makes its own choices, so try again until it does what the scene is about.
    private static func retry(_ what: String, _ take: () -> [Moment]?) -> [Moment] {
        for _ in 0..<4000 { if let t = take() { return t } }
        fatalError("The cat would not \(what)")
    }

    private static func cut(_ all: [Moment], around i: Int, before: Double, after: Double) -> [Moment]? {
        let a = i - Int(before * 60), b = i + Int(after * 60)
        return a >= 0 && b <= all.count ? Array(all[a..<b]) : nil
    }

    private static func fresh(at p: SIMD2<Double>, mouse: SIMD2<Double>) -> Moment {
        var brain = Brain(position: p), bird = Bird()
        (brain.size, bird.size) = (layout.cat, layout.cat)
        bird.shoo()
        return Moment(brain: brain, bird: bird, mouse: mouse, windows: [layout.other, layout.main])
    }

    private static func onLeftWindow() -> Moment {
        retry("climb") {
            var m = fresh(at: [layout.perch, layout.main.maxY - 225], mouse: [size.width * 0.69, layout.main.maxY + 65])
            m.brain.chases = false
            return act(from: m, seconds: 6) { _, m in m.bird.shoo() }
                .first { $0.brain.ledge?.id == 1 && $0.brain.mood == .sit && $0.brain.squash == 0 && abs($0.brain.position.x - layout.perch) < (layout.isTall ? 40 : 90) }.map { [$0] }
        }[0]
    }

    private static func script() -> [Clip] {
        var clips: [Clip] = []

        func path(_ t: Double) -> SIMD2<Double> {
            let s = min(max(t - 0.4, 0), 3.2)
            return [size.width * (0.5 + 0.3 * sin(s * 2.0 - 0.95)), size.height * (0.45 + 0.23 * sin(s * 2.7 - 0.9))]
        }
        var m = fresh(at: path(0) - [80, 60], mouse: path(0))
        m.brain.climbs = false
        clips.append(Clip(caption: "Chases your pointer. Swats when you click.", moments: act(from: m, seconds: 5.4) { t, m in
            m.bird.shoo()
            m.mouse = path(t)
            for at in [4.2, 4.75] where abs(t - at) < 1 / 120.0 { m.brain.click(); m.sinceClick = 0 }
        }, opening: layout.isVideo ? "My desktop has a cat now." : nil))

        clips.append(Clip(caption: "Gets bored and climbs your windows.", moments: retry("climb and stroll") {
            var m = fresh(at: [size.width * 0.78, layout.ground + 90], mouse: [size.width * 0.66, layout.ground + 130])
            m.brain.chases = false
            let all = act(from: m, seconds: 9) { _, m in m.bird.shoo() }
            guard let i = all.firstIndex(where: { $0.brain.mood == .jump }), let take = cut(all, around: i, before: 0.5, after: 4.2),
                  take.last!.brain.ledge?.id == 1, take.contains(where: { $0.brain.mood == .stroll && $0.brain.speed > 50 }),
                  !take.dropFirst(120).contains(where: { $0.brain.inAir }) else { return nil }
            return take
        }))

        clips.append(Clip(caption: "Rides along. Until you fling the window.", moments: retry("fall") {
            var m = onLeftWindow()
            m.mouse = [layout.main.maxX - 100, layout.main.maxY - 13]
            let all = act(from: m, seconds: 4.2) { t, m in
                m.bird.shoo()
                let v = t < 0.5 ? 0 : t < 1.9 ? 55.0 : t < 2.05 ? 0 : t < 2.33 ? 1250 : 0
                m.windows[1].minX += v / 60; m.windows[1].maxX += v / 60; m.mouse.x += v / 60
            }
            let falling = all.filter { $0.brain.mood == .fall }.count
            return all[..<118].allSatisfy({ !$0.brain.inAir }) && falling > 20 && [0, 2].contains(all.last!.brain.ledge?.id) ? all : nil
        }))

        clips.append(Clip(caption: "Stalks a visiting bird. Never catches it.", moments: retry("hunt") {
            var m = onLeftWindow()
            m.brain.chases = false
            m.mouse = [layout.main.minX + 330, layout.main.minY + 90]
            m.bird.call()
            let all = act(from: m, seconds: 13)
            guard all.first?.bird.mood == .fly, let land = all.firstIndex(where: { $0.bird.mood == .perch }), all[land].bird.ledge?.id == 1,
                  let pounce = all.firstIndex(where: { $0.brain.hunting && $0.brain.mood == .jump }), all[pounce - 1].brain.ledge?.id == 1,
                  pounce - land < 330, all[..<pounce].allSatisfy({ $0.brain.ledge?.id == 1 }),
                  pounce + 90 <= all.count, all[pounce + 60].bird.mood != .perch else { return nil }
            return Array(all[max(0, land - 60)..<(pounce + 90)])
        }))

        for (caption, senses, length) in [("Dances when your music plays.", Senses(music: true), 2.6),
                                          ("Sweats when the CPU is busy.", Senses(hot: true), 2.0),
                                          ("Droops when the battery is low.", Senses(tired: true), 2.2)] {
            var m = onLeftWindow()
            m.mouse = [layout.main.minX + 360, layout.main.minY + 130]
            clips.append(Clip(caption: caption, moments: act(from: m, seconds: length) { _, m in m.bird.shoo(); m.brain.senses = senses }))
        }

        clips.append(Clip(caption: "And has its own bed.", moments: retry("sleep") {
            var m = fresh(at: [max(60, layout.bed - 254 * layout.cat), layout.ground], mouse: [size.width * 0.37, size.height * 0.54])
            (m.brain.chases, m.brain.climbs) = (false, false)
            let all = act(from: m, seconds: 22) { _, m in m.bird.shoo() }
            guard let i = all.firstIndex(where: { $0.brain.mood == .jump && $0.brain.isInsideBed }) else { return nil }
            return cut(all, around: i, before: 1.5, after: 4.2)
        }))
        return clips
    }

    // MARK: Drawing

    private final class Studio {
        let rig: CatRig, birdRig: BirdRig
        private let cat, bird, bed: SCNRenderer
        private var bedImage: NSImage?
        private var still: [String: NSImage] = [:]

        init() throws {
            rig = try CatRig()
            birdRig = try BirdRig()
            let bedScene = try Stage.bed()
            let gpu = MTLCreateSystemDefaultDevice()
            func renderer(_ s: SCNScene, _ c: SCNNode) -> SCNRenderer {
                let r = SCNRenderer(device: gpu, options: nil)
                r.scene = s
                r.pointOfView = c
                return r
            }
            cat = renderer(rig.scene, rig.camera)
            bird = renderer(birdRig.scene, birdRig.camera)
            bed = renderer(bedScene.scene, bedScene.camera)
        }

        /// Things that never change are drawn once.
        func cached(_ key: String, _ size: NSSize, _ body: () -> Void) -> NSImage {
            if let i = still[key] { return i }
            let image = NSImage(size: size)
            image.addRepresentation(Demo.canvas(size, body))
            still[key] = image
            return image
        }

        private func shot(_ r: SCNRenderer, _ side: Double) -> NSImage {
            SCNTransaction.flush()
            let px = side * Double(Demo.pixels)
            return r.snapshot(atTime: 0, with: CGSize(width: px, height: px), antialiasingMode: .multisampling4X)
        }

        func drawCat(_ b: Brain) {
            let side = Stage.side * b.size
            shot(cat, side).draw(in: NSRect(x: b.position.x - side / 2, y: b.position.y + b.lift * b.size - side * Stage.feet, width: side, height: side))
        }

        func drawBird(_ b: Bird) {
            let side = BirdRig.side * b.size
            shot(bird, side).draw(in: NSRect(x: b.position.x - side / 2, y: b.position.y + 5 * b.size - side * BirdRig.feet, width: side, height: side))
        }

        func drawBed(at: SIMD2<Double>, size: Double, alpha: Double = 1) {
            let side = Stage.side * size
            if bedImage == nil { bedImage = shot(bed, side) }
            bedImage!.draw(in: NSRect(x: at.x - side / 2, y: at.y + Brain.bedLift * size - side * Stage.feet, width: side, height: side),
                           from: .zero, operation: .sourceOver, fraction: alpha)
        }
    }

    private static func round(_ r: NSRect, _ radius: Double, _ c: NSColor) {
        c.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }

    private static func wallpaper(_ size: NSSize) {
        NSGradient(colors: [color(0xF9C9A7), color(0xF2A5A0), color(0x9C86C9), color(0x5C6BB5)])!.draw(in: NSRect(origin: .zero, size: size), angle: 90)
        for (base, wave, shift, hex) in [(0.34, 0.07, 0.4, 0x8B78C0), (0.22, 0.06, 2.3, 0x6E62AB), (0.10, 0.05, 4.1, 0x514B8E)] {
            let p = NSBezierPath()
            p.move(to: .zero)
            for x in stride(from: 0, through: size.width, by: 6) {
                let u = x / size.width * 7 + shift
                p.line(to: NSPoint(x: x, y: size.height * (base + wave * sin(u) + wave * 0.4 * sin(u * 2.3))))
            }
            p.line(to: NSPoint(x: size.width, y: 0))
            p.close()
            color(hex).setFill()
            p.fill()
        }
    }

    private static func drawWindow(_ w: WindowFrame) {
        let r = NSRect(x: w.minX, y: w.minY, width: w.maxX - w.minX, height: w.maxY - w.minY)
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow()
        s.shadowBlurRadius = 24 * Double(pixels); s.shadowOffset = NSSize(width: 0, height: -10 * pixels); s.shadowColor = NSColor(white: 0, alpha: 0.35)
        s.set()
        let dark = w.id == 1
        round(r, 11, color(dark ? 0x262335 : 0xFFFCF5))
        NSGraphicsContext.restoreGraphicsState()
        let bar = NSBezierPath(roundedRect: r, xRadius: 11, yRadius: 11)
        NSGraphicsContext.saveGraphicsState()
        bar.addClip()
        color(dark ? 0x322E46 : 0xF1EBDF).setFill()
        NSRect(x: r.minX, y: r.maxY - 28, width: r.width, height: 28).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            round(NSRect(x: r.minX + 13 + Double(i) * 18, y: r.maxY - 19.5, width: 11, height: 11), 5.5, color(hex))
        }
        // Lines of pretend code or notes.
        let inks = dark ? [0xF2994A, 0x7CCBFF, 0xA9C77F, 0xF7AFC6, 0x6D6791] : [0xCFC5B4, 0xCFC5B4, 0xE3BF8F, 0xCFC5B4, 0xCFC5B4]
        var y = r.maxY - 50, n = 0
        while y > r.minY + 14 {
            var x = r.minX + 20 + (dark ? Double([0, 1, 2, 2, 1, 0, 1][n % 7]) * 18 : 0)
            for k in 0..<(dark ? 3 : 1) {
                let width = dark ? Double([52, 88, 40, 116, 64][(n * 3 + k * 2) % 5]) : r.width - Double([60, 90, 140, 70][n % 4])
                guard x + width < r.maxX - 16 else { break }
                round(NSRect(x: x, y: y, width: width, height: 7), 3.5, color(inks[(n + k * 2) % 5]).withAlphaComponent(0.85))
                x += width + 9
            }
            y -= 18; n += 1
        }
    }

    private static func text(_ s: String, _ size: Double, _ weight: NSFont.Weight, _ c: NSColor) -> NSAttributedString {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c])
    }

    private static func draw(_ m: Moment, _ caption: String, bed: Double, _ studio: Studio) {
        studio.cached("wallpaper", size) { wallpaper(size) }.draw(in: NSRect(origin: .zero, size: size))
        if layout.ground > 0 { drawDock() }
        NSColor(white: 1, alpha: 0.28).setFill()
        NSRect(x: 0, y: size.height - 25, width: size.width, height: 25).fill()
        text("Desk Cat", 12.5, .bold, .black).draw(at: NSPoint(x: 18, y: size.height - 21))
        if let icon = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: nil) {
            icon.draw(in: NSRect(x: size.width - 42, y: size.height - 21, width: 20, height: 16))
        }
        for w in m.windows.reversed() {
            let pad = 60.0, box = NSSize(width: w.maxX - w.minX + 2 * pad, height: w.maxY - w.minY + 2 * pad)
            studio.cached("window \(w.id)", box) {
                drawWindow(WindowFrame(id: w.id, minX: pad, minY: pad, maxX: box.width - pad, maxY: box.height - pad))
            }.draw(in: NSRect(origin: NSPoint(x: w.minX - pad, y: w.minY - pad), size: box))
        }
        drawCaption(caption)          // behind the cat, so it never hides a pounce
        if bed > 0 { studio.drawBed(at: bedAt, size: layout.cat, alpha: bed) }
        studio.drawCat(m.brain)
        if m.bird.mood != .away { studio.drawBird(m.bird) }

        if m.sinceClick < 0.35 {
            let u = m.sinceClick / 0.35, r = 6 + 20 * u
            NSColor(white: 1, alpha: 0.9 * (1 - u)).setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: m.mouse.x - r, y: m.mouse.y - r, width: 2 * r, height: 2 * r))
            ring.lineWidth = 3
            ring.stroke()
        }
        // The pointer.
        let arrow = NSBezierPath()
        for (i, p) in [(0.0, 0.0), (0, -17), (4, -13.2), (6.9, -19.6), (9.6, -18.4), (6.8, -12.2), (12.2, -12.2)].enumerated() {
            let at = NSPoint(x: m.mouse.x + p.0 * 1.5, y: m.mouse.y + p.1 * 1.5)
            i == 0 ? arrow.move(to: at) : arrow.line(to: at)
        }
        arrow.close()
        arrow.lineWidth = 3
        arrow.lineJoinStyle = .round
        NSColor.white.setStroke()
        arrow.stroke()
        NSColor.black.setFill()
        arrow.fill()

    }

    private static func drawCaption(_ caption: String) {
        // Tall videos get big text up top, clear of the buttons that apps draw over the bottom.
        let lines = layout.isTall ? caption.replacingOccurrences(of: ". ", with: ".\n").components(separatedBy: "\n") : [caption]
        for (i, line) in lines.enumerated() {
            let label = text(line, layout.isTall ? 27 : layout.isVideo ? 23 : 19, .semibold, .white), w = label.size()
            let high = w.height + 15
            let pill = NSRect(x: layout.isTall ? (size.width - w.width) / 2 - 19 : 32,
                              y: layout.isTall ? size.height - 108 - Double(i) * (high + 6) : 34, width: w.width + 38, height: high)
            round(pill, high / 2, NSColor(srgbRed: 0.12, green: 0.10, blue: 0.2, alpha: 0.78))
            label.draw(at: NSPoint(x: pill.minX + 19, y: pill.minY + 7.5))
        }
    }

    private static func drawDock() {
        let r = NSRect(x: 12, y: layout.ground - 78, width: size.width - 24, height: 78)
        round(r, 22, NSColor(white: 1, alpha: 0.35))
        let hues = [0x62B1EA, 0xF2994A, 0xA9C77F, 0xF58F98, 0x5E9FA3, 0xFBE6CF, 0x4F7DF0]
        let step = (r.width - 20) / Double(hues.count)
        for (i, hex) in hues.enumerated() {
            round(NSRect(x: r.minX + 10 + (Double(i) + 0.5) * step - 26, y: r.minY + 13, width: 52, height: 52), 13, color(hex))
        }
    }

    /// The last few seconds: a dance through every coat, and where to get it.
    private static func drawEnding(_ b: Brain, _ studio: Studio) {
        studio.cached("wallpaper", size) { wallpaper(size) }.draw(in: NSRect(origin: .zero, size: size))
        func put(_ s: String, _ points: Double, _ weight: NSFont.Weight, _ y: Double) {
            let t = text(s, points, weight, .white)
            t.draw(at: NSPoint(x: layout.isTall ? (size.width - t.size().width) / 2 : 56, y: y))
        }
        let top = layout.isTall ? 740.0 : 290
        put("Desk Cat", layout.isTall ? 96 : 84, .heavy, top)
        put("Free and open source, for Mac", layout.isTall ? 28 : 26, .semibold, top - 42)
        put("github.com/zekmaro/cat-cursor", layout.isTall ? 28 : 26, .bold, top - 84)
        studio.drawCat(b)
    }

    fileprivate static func canvas(_ size: NSSize, _ body: () -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * pixels, pixelsHigh: Int(size.height) * pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: Int(size.width) * pixels * 4, bitsPerPixel: 32)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.imageInterpolation = .high
        body()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    // MARK: Output

    static func film() throws {
        let studio = try Studio()
        var step = 0
        func log(_ what: String) { fputs(String(format: "%.2f %@\n", Double(step) / 60, what), stderr) }
        func shoot(_ body: () -> Void) {
            defer { step += 1 }
            guard step % (60 / layout.fps) == 0 else { return }
            autoreleasepool {
                let rep = canvas(size, body)
                FileHandle.standardOutput.write(Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh))
            }
        }
        for clip in script() {
            log("caption \(clip.caption)")
            var bed = 0.0, before = clip.moments[0]
            // Let the pose settle into the first moment before the camera rolls.
            for _ in 0..<60 { studio.rig.update(clip.moments[0].brain, dt: 1 / 60) }
            for (i, m) in clip.moments.enumerated() {
                let was = before.brain.mood, now = m.brain.mood
                if m.sinceClick < before.sinceClick { log("click") }
                if now == .jump && was != .jump { log("jump") }
                if now == .fall && was != .fall { log("fall") }
                if before.brain.inAir && !m.brain.inAir { log("land") }
                if m.bird.mood != before.bird.mood && m.bird.mood != .away { log("chirp") }
                if now == .nap && was != .nap { log("snore") }
                before = m
                studio.rig.update(m.brain, dt: 1 / 60)
                if m.bird.mood != .away { studio.birdRig.update(m.bird, dt: 1 / 60) }
                bed = max(0, min(1, bed + (m.brain.bedtime || m.brain.ledge?.id == Ledge.bed ? 4 : -2) / 60))
                shoot { draw(m, i < 130 ? clip.opening ?? clip.caption : clip.caption, bed: bed, studio) }
            }
        }
        if layout.isVideo {
            log("ending")
            let at: SIMD2<Double> = layout.isTall ? [270, 250] : [745, 95]
            var b = Brain(position: at)
            (b.size, b.chases, b.climbs, b.senses) = (layout.isTall ? 3.3 : 2.7, false, false, Senses(music: true))
            for i in -60..<270 {
                b.update(dt: 1 / 60, .init(mouse: at + [-60, 260], min: [-5000, -5000], max: [5000, 5000], ground: ground))
                studio.rig.update(b, dt: 1 / 60)
                guard i >= 0 else { continue }
                if i % 30 == 0 { studio.rig.wear(Coat.all[(i / 30) % Coat.all.count]) }
                shoot { drawEnding(b, studio) }
            }
        }
        log("end")
    }

    static func art(to folder: String) throws {
        let studio = try Studio()
        func sitting(_ at: SIMD2<Double>, _ size: Double, look: SIMD2<Double>, _ senses: Senses = Senses(), warm: Double = 1.5) -> Brain {
            var b = Brain(position: at)
            (b.size, b.chases, b.climbs, b.senses) = (size, false, false, senses)
            for _ in 0..<Int(warm * 60) {
                b.update(dt: 1 / 60, .init(mouse: at + look, min: [-5000, -5000], max: [5000, 5000], ground: ground))
                studio.rig.update(b, dt: 1 / 60)
            }
            return b
        }
        func save(_ rep: NSBitmapImageRep, _ name: String) throws {
            try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
        }

        let wide = NSSize(width: 1200, height: 420)
        try save(canvas(wide) {
            wallpaper(wide)
            text("Desk Cat", 92, .heavy, .white).draw(at: NSPoint(x: 70, y: 205))
            text("A little clay cat that lives on your Mac.", 27, .semibold, NSColor(white: 1, alpha: 0.95)).draw(at: NSPoint(x: 76, y: 165))
            studio.rig.wear(Coat.all[0])
            studio.drawCat(sitting([830, 60], 2.7, look: [180, 130]))
            var bird = Bird()
            bird.size = 2.3
            bird.call()
            let perch = Ledge(id: Ledge.ground, y: 60, minX: 1000, maxX: 1180)
            for _ in 0..<1200 where bird.mood != .perch {
                bird.update(dt: 1 / 60, ledges: [], ground: perch, min: [0, 0], max: [1200, 420], cat: Brain(position: [-900, 60]))
            }
            for _ in 0..<30 { studio.birdRig.update(bird, dt: 1 / 60) }
            studio.drawBird(bird)
        }, "banner.png")

        let strip = NSSize(width: 1200, height: 250)
        try save(canvas(strip) {
            wallpaper(strip)
            for (i, coat) in Coat.all.enumerated() {
                studio.rig.wear(coat)
                let x = 100 + Double(i) * 200
                studio.drawCat(sitting([x, 62], 1.25, look: [i < 3 ? 60 : -60, 80]))
                let label = text(coat.name, 17, .semibold, .white)
                label.draw(at: NSPoint(x: x - label.size().width / 2, y: 14))
            }
            studio.rig.wear(Coat.all[0])
        }, "coats.png")
    }
}
