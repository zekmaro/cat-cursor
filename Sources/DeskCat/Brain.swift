import Foundation
import simd

/// Something with a flat top to stand on: the visible part of a window's top edge, or the ground.
struct Ledge: Equatable {
    static let ground = 0, bed = -1
    var id: Int
    var y, minX, maxX: Double
    func holds(_ x: Double) -> Bool { x >= minX - 6 && x <= maxX + 6 }
}

struct WindowFrame: Equatable {
    var id: Int
    var minX, minY, maxX, maxY: Double
}

/// The parts of each window's top edge that no window in front covers. `windows` is front to back.
func visibleLedges(_ windows: [WindowFrame]) -> [Ledge] {
    var out: [Ledge] = []
    for (n, w) in windows.enumerated() {
        var spans = [(w.minX, w.maxX)]
        for f in windows[..<n] where f.minY < w.maxY - 1 && f.maxY >= w.maxY - 1 {
            spans = spans.flatMap { a, b in
                [(a, min(b, f.minX)), (max(a, f.maxX), b)].filter { $0.1 > $0.0 }
            }
        }
        out += spans.map { Ledge(id: w.id, y: w.maxY, minX: $0.0, maxX: $0.1) }
    }
    return out
}

/// Decides where the cat is and what it is doing. No drawing and no AppKit, so it can be simulated.
/// Screen points, y up. `position` is where the cat's feet are.
struct Brain {
    enum Mood { case chase, sit, nap, stroll, jump, fall }

    struct World {
        var mouse: SIMD2<Double>
        /// The screen the pointer is on.
        var min: SIMD2<Double>, max: SIMD2<Double>
        /// Bottom of the usable area (top of the Dock) on the cat's screen.
        var ground: Ledge
        var ledges: [Ledge] = []
        /// Up-to-the-frame position of the window the cat is on; nil once it is gone.
        var perch: WindowFrame?
        /// Where the bed stands on the ground, if there is one.
        var bed: SIMD2<Double>?
        /// The bird, wherever it is, and what it has landed on.
        var bird: SIMD2<Double>?
        var birdLedge: Ledge?
    }

    // Settings
    var size = 1.0
    var chases = true
    var climbs = true
    var senses = Senses()

    private(set) var mood = Mood.sit
    var position: SIMD2<Double>
    private(set) var velocity = SIMD2<Double>.zero
    private(set) var yaw = 0.0            // 0 faces the viewer
    private(set) var stride = 0.0         // walk cycle phase
    private(set) var swat = 0.0           // 1 → 0 after a click
    private(set) var startle = 0.0        // 1 → 0 when woken up
    private(set) var squash = 0.0         // 1 → 0 after landing
    private(set) var toMouse = SIMD2<Double>.zero
    /// What the cat stands on; nil when it is on the open desktop beside the pointer, or in the air.
    private(set) var ledge: Ledge?

    /// How far to draw the cat above `position`, at size 1. On an edge the front paws reach lower on
    /// screen than the middle of the cat, so it is raised until they rest on the edge.
    private(set) var lift = 0.0
    static let bedLift = 27.0
    /// Going to bed, or in it.
    private(set) var bedtime = false
    /// After the bird. While `wiggle` runs from 0 to 1 the cat is about to pounce.
    private(set) var hunting = false
    private(set) var wiggle = 0.0
    private(set) var bedAt: SIMD2<Double>?
    /// The front rim of the bed is between the viewer and the cat.
    var isInsideBed: Bool { ledge?.id == Ledge.bed || (leap?.onto?.id == Ledge.bed && velocity.y < 0) }
    private var perchFrame: WindowFrame?
    private var lostGrip: Int?            // the window it is falling off, which cannot catch it again
    private var shake = 0.0               // how hard the window under the cat is being moved
    private var side = 1.0                // which side of the pointer to sit on
    private var idle = 0.0                // time since anything interesting happened
    private var attention = 0.0           // recent pointer travel; enough of it calls the cat back
    private var perchedFor = 0.0
    private var nextIdea = 0.0
    private var strollTo = 0.0
    private var lastMouse: SIMD2<Double>?
    private var leap: (from: SIMD2<Double>, to: SIMD2<Double>, onto: Ledge?, t: Double, length: Double)?

    init(position: SIMD2<Double>) { self.position = position }

    var speed: Double { simd_length(velocity) }
    var inAir: Bool { mood == .jump || mood == .fall }

    mutating func click() {
        idle = 0
        if mood == .nap { wake() }
        bedtime = false
        if !inAir { swat = 1 }
    }

    /// Good news, such as the charger going in.
    mutating func cheer() {
        if !inAir { wake() }
    }

    private mutating func wake() {
        mood = .sit
        startle = 1
        idle = 0
        bedtime = false
        nextIdea = 2.5
    }

    // MARK: Every frame

    mutating func update(dt: Double, _ w: World) {
        let moved = lastMouse.map { simd_distance($0, w.mouse) } ?? 0
        lastMouse = w.mouse
        attention = attention * exp(-dt / 1.5) + moved
        idle = chases && ledge == nil && moved > 0.5 ? 0 : idle + dt
        swat = max(0, swat - dt / 0.38)
        startle = max(0, startle - dt / 0.45)
        squash = max(0, squash - dt / 0.28)
        bedAt = w.bed
        if senses.music || w.bed == nil { bedtime = false }

        if senses.music && mood == .nap { wake() }       // nobody sleeps through a banger
        switch mood {
        case .jump: fly(dt, w)
        case .fall: drop(dt, w)
        default: if ledge != nil { onLedge(dt, w) } else { onDesktop(dt, w) }
        }

        let height = ledge == nil ? (leap?.onto?.id == Ledge.bed ? Self.bedLift + 4 : inAir ? lift : 0)
            : ledge!.id == Ledge.bed ? Self.bedLift + 4 : mood == .nap ? 21 : 10
        lift += (height - lift) * (1 - exp(-dt * 12))
        stride += min(speed / size * 0.075, 21) * dt
        let watching = ledge != nil || hunting ? w.bird : nil
        toMouse = (watching ?? w.mouse) - (position + SIMD2(0, 45 * size))
        face(dt)
    }

    private mutating func face(_ dt: Double) {
        let target: Double
        if mood == .stroll || inAir {
            target = abs(velocity.x) > 8 ? (velocity.x > 0 ? 1.3 : -1.3) : yaw
        } else if speed > 25 {
            target = atan2(velocity.x, -velocity.y)
        } else if ledge != nil {
            target = mood == .nap ? (yaw < 0 ? -0.75 : 0.75) : max(-0.5, min(0.5, toMouse.x / 400))
        } else {
            target = -side * (mood == .nap ? 0.75 : 0.45)
        }
        let turn = atan2(sin(target - yaw), cos(target - yaw))
        yaw += turn * (1 - exp(-dt * 10))
    }

    // MARK: Hunting

    /// Creeps up on the bird and pounces. True if it has just jumped.
    private mutating func hunt(_ dt: Double, _ w: World) -> Bool {
        guard climbs, !bedtime, !senses.tired, !senses.music, mood != .nap, ledge?.id != Ledge.bed, startle < 0.2, squash == 0,
              let bird = w.bird, let on = w.birdLedge else {
            if hunting { hunting = false; wiggle = 0; if mood == .stroll { mood = .sit; velocity = .zero }; nextIdea = 3 }
            return false
        }
        hunting = true
        idle = 0
        nextIdea = 3
        let edge = 32 * size, dx = bird.x - position.x, toward = dx > 0 ? 1.0 : -1.0
        let near = 125 * size
        guard let here = ledge, here.id == on.id, on.holds(position.x) else {
            // Get onto the same ledge first, at a polite distance.
            let x = bird.x - toward * 240 * size
            let other = bird.x + toward * 240 * size
            let fits = { (x: Double) in x > on.minX + edge && x < on.maxX - edge }
            jump(to: SIMD2(fits(x) ? x : fits(other) ? other : max(on.minX + edge, min(on.maxX - edge, x)), on.y), onto: on)
            return true
        }
        if abs(dx) > near + 12 * size {
            wiggle = 0
            strollTo = bird.x - toward * near
            mood = .stroll
            return false
        }
        if mood == .stroll { mood = .sit; velocity = .zero }
        wiggle += dt / 0.9
        guard wiggle >= 1 else { return false }
        wiggle = 0
        jump(to: SIMD2(max(on.minX + edge, min(on.maxX - edge, bird.x)), on.y), onto: on)
        return true
    }

    // MARK: Going to bed

    /// Sleeps in the bed if there is one, getting there in as many steps as it takes.
    private mutating func turnIn(_ w: World) {
        guard let bed = w.bed, ledge?.id != Ledge.bed else { mood = .nap; return }
        bedtime = true
        let dx = bed.x - position.x
        if abs(dx) < 190 * size {
            jump(to: bed, onto: bedLedge(bed))
        } else if ledge?.id == Ledge.ground {
            strollTo = bed.x - (dx > 0 ? 1 : -1) * 130 * size
            mood = .stroll
        } else {
            jump(to: SIMD2(position.x + max(-260, min(260, dx - (dx > 0 ? 1 : -1) * 130 * size)), w.ground.y), onto: w.ground)
        }
    }

    private func bedLedge(_ at: SIMD2<Double>) -> Ledge {
        Ledge(id: Ledge.bed, y: at.y, minX: at.x - 30 * size, maxX: at.x + 30 * size)
    }

    /// Keeps the cat from standing on the same spot as the bed.
    private func besideBed(_ x: Double, _ w: World) -> Double {
        guard let bed = w.bed, abs(x - bed.x) < 115 * size else { return x }
        let left = bed.x - 115 * size, right = bed.x + 115 * size
        if right > w.ground.maxX - 32 * size { return left }
        if left < w.ground.minX + 32 * size { return right }
        return x < bed.x ? left : right
    }

    // MARK: On the open desktop, beside the pointer

    private mutating func seat(_ w: World) -> SIMD2<Double> {
        // Beside the pointer, never on top of it. Swap sides only when clearly past it.
        let gap = 62 * size, margin = 45 * size
        let dx = position.x - w.mouse.x
        if abs(dx) > gap * 0.6 { side = dx > 0 ? 1 : -1 }
        if w.mouse.x + gap > w.max.x - margin { side = -1 }
        if w.mouse.x - gap < w.min.x + margin { side = 1 }
        return simd_clamp(SIMD2(w.mouse.x + side * gap, w.mouse.y - 38 * size),
                          w.min + SIMD2(margin, 8), w.max - SIMD2(margin, 90 * size))
    }

    private mutating func onDesktop(_ dt: Double, _ w: World) {
        let toGoal = chases ? seat(w) - position : .zero
        let distance = simd_length(toGoal)
        if mood == .sit, distance < 40 * size, idle > 2 || hunting, hunt(dt, w) { return }

        switch mood {
        case .nap: if distance > 60 * size { wake() }
        case .chase: if distance < 5 { mood = .sit }
        default:
            if distance > 40 * size && startle < 0.3 { mood = .chase }
            else if senses.tired && idle > 4 && !senses.music { return turnIn(w) }
            else if climbs && idle > (chases ? 5 : 1.5) && leapSomewhere(w) { return }
            else if idle > 10 && !senses.music { return turnIn(w) }
        }

        var wanted = SIMD2<Double>.zero
        if mood == .chase {
            wanted = toGoal / max(distance, 0.001) * min(max(distance * 4.5, 60), senses.tired ? 650 : 1500)
        }
        velocity += (wanted - velocity) * (1 - exp(-dt * (mood == .chase ? 11 : 18)))
        if mood != .chase && speed < 2 { velocity = .zero }
        position += velocity * dt
    }

    // MARK: On a window

    private mutating func onLedge(_ dt: Double, _ w: World) {
        guard var here = ledge else { return }
        perchedFor += dt

        if here.id == Ledge.ground {
            here = w.ground
        } else if here.id == Ledge.bed {
            guard let bed = w.bed else { return slip() }
            here = bedLedge(bed)
            position.x = bed.x
        } else {
            guard let now = w.perch, now.id == here.id else { return slip() }
            if let old = perchFrame, old != now {
                // Ride along with a gentle move, get thrown off by a rough one.
                let resized = abs((now.maxX - now.minX) - (old.maxX - old.minX)) > 0.5
                let shift = SIMD2(resized ? 0 : now.minX - old.minX, now.maxY - old.maxY)
                here.y = now.maxY
                here.minX += now.minX - old.minX
                here.maxX += now.maxX - old.maxX
                position.x += shift.x
                strollTo += shift.x
                shake += simd_length(shift)
            } else if w.ledges.contains(where: { $0.id == here.id && abs($0.y - here.y) < 1 }) {
                // Another window may have covered part of the edge.
                guard let part = w.ledges.first(where: { $0.id == here.id && $0.holds(position.x) }) else { return slip() }
                here = part
            } else if !w.ledges.contains(where: { $0.id == here.id }) {
                return slip()
            }
            perchFrame = now
            shake *= exp(-dt / 0.15)
            let onScreen = position.x > w.ground.minX - 10 && position.x < w.ground.maxX + 10
            if shake > 130 || !here.holds(position.x) || !onScreen { return slip() }
        }
        ledge = here
        position.y = here.y

        // Lots of pointer movement: go and see what is happening.
        let inBed = here.id == Ledge.bed
        let grounded = !climbs && !bedtime && !inBed
        if chases && perchedFor > 3 && (attention > 900 || grounded || (inBed && !climbs && mood == .sit)) {
            bedtime = false
            let to = seat(w) - position
            let far = simd_length(to)
            return jump(to: position + to * min(1, 260 * size / max(far, 1)), onto: nil)
        }
        if grounded { ledge = nil; mood = .sit; velocity = .zero; return }

        velocity.y = 0
        if hunt(dt, w) { return }
        switch mood {
        case .nap: velocity.x = 0
        case .stroll:
            let dx = strollTo - position.x
            let wanted = abs(dx) < 3 ? 0 : (dx > 0 ? 1.0 : -1.0) * min(max(abs(dx) * 2, 25), bedtime ? 150 : hunting ? 55 : 75) * size
            velocity.x += (wanted - velocity.x) * (1 - exp(-dt * 8))
            position.x += velocity.x * dt
            if wanted == 0 { velocity = .zero; mood = .sit; nextIdea = bedtime ? 0.2 : .random(in: 2.5...6) }
        default:
            velocity.x = 0
            nextIdea -= dt
            if bedtime ? nextIdea <= 0 : idle > (senses.tired || inBed && !climbs ? 6 : 30) && !senses.music { return turnIn(w) } else if nextIdea <= 0 {
                nextIdea = senses.music ? .random(in: 8...16) : .random(in: 2.5...6)
                let edge = 32 * size
                if inBed || Double.random(in: 0...1) < 0.25, climbs, leapSomewhere(w) { return }
                if here.maxX - here.minX > edge * 3 {
                    strollTo = .random(in: (here.minX + edge)...(here.maxX - edge))
                    // Keep walks short enough to look like a wander.
                    strollTo = position.x + max(-320, min(320, strollTo - position.x))
                    if here.id == Ledge.ground { strollTo = besideBed(strollTo, w) }
                    mood = .stroll
                }
            }
        }
    }

    /// Picks another ledge, preferring near ones and windows over the ground.
    private mutating func leapSomewhere(_ w: World) -> Bool {
        let edge = 32 * size
        let options = (w.ledges + [w.ground]).filter { $0 != ledge && $0.id != ledge?.id && $0.maxX - $0.minX > edge * 2.5 }
        let landings = options.map { l -> (Ledge, SIMD2<Double>, Double) in
            var near = max(l.minX + edge, min(l.maxX - edge, position.x + .random(in: -140...140)))
            if l.id == Ledge.ground { near = besideBed(near, w) }
            let at = SIMD2(near, l.y)
            let weight = (l.id == Ledge.ground ? 0.15 : 1) / (150 + simd_distance(at, position))
            return (l, at, weight)
        }
        var pick = Double.random(in: 0..<1) * landings.reduce(0) { $0 + $1.2 }
        for (l, at, weight) in landings {
            pick -= weight
            if pick <= 0 { jump(to: at, onto: l); return true }
        }
        return false
    }

    // MARK: In the air

    private mutating func jump(to: SIMD2<Double>, onto: Ledge?) {
        let length = min(max(0.42 + simd_distance(to, position) / 1600, 0.45), 0.95)
        leap = (position, to, onto, 0, length)
        ledge = nil
        perchFrame = nil
        mood = .jump
    }

    private mutating func slip() {
        lostGrip = ledge?.id
        ledge = nil
        perchFrame = nil
        shake = 0
        bedtime = false
        velocity = SIMD2(velocity.x * 0.5, 160)      // a little hop of surprise
        startle = 0
        mood = .fall
    }

    private mutating func fly(_ dt: Double, _ w: World) {
        guard var l = leap else { return slip() }
        l.t = min(1, l.t + dt / l.length)
        leap = l
        let was = position
        let arc = 55 * size + 0.12 * simd_distance(l.from, l.to)
        position = l.from + (l.to - l.from) * l.t + SIMD2(0, 4 * arc * l.t * (1 - l.t))
        velocity = (position - was) / dt
        guard l.t >= 1 else { return }
        leap = nil
        guard let onto = l.onto else {               // back to the open desktop
            velocity = .zero
            squash = 1
            mood = .sit
            idle = 0
            return
        }
        // The window may have moved while the cat was in the air.
        let target = onto.id == Ledge.ground ? w.ground
            : onto.id == Ledge.bed ? w.bed.map(bedLedge)
            : w.ledges.first { $0.id == onto.id && abs($0.y - position.y) < 12 && $0.holds(position.x) }
        if let target { land(target) } else { slip() }
    }

    private mutating func drop(_ dt: Double, _ w: World) {
        let was = position.y
        velocity.y = max(velocity.y - 2400 * dt, -1700)
        position += velocity * dt
        position.x = max(w.ground.minX + 20, min(w.ground.maxX - 20, position.x))
        guard velocity.y < 0 else { return }
        let catches = w.ledges.filter { $0.id != lostGrip && $0.y <= was + 1 && $0.y >= position.y && $0.holds(position.x) }
        if let l = catches.max(by: { $0.y < $1.y }) { land(l) }
        else if position.y <= w.ground.y { land(w.ground) }
    }

    private mutating func land(_ l: Ledge) {
        ledge = l
        perchFrame = nil
        position.y = l.y
        velocity = .zero
        shake = 0
        squash = 1
        perchedFor = 0
        nextIdea = bedtime ? 0.7 : .random(in: 1.5...4)
        mood = .sit
    }
}
