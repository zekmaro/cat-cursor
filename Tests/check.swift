import Foundation
import simd

var failures = 0
func expect(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

let ground = Ledge(id: 0, y: 70, minX: 0, maxX: 1280)
func world(_ mouse: SIMD2<Double>, _ windows: [WindowFrame], on b: Brain) -> Brain.World {
    .init(mouse: mouse, min: [0, 0], max: [1280, 800], ground: ground, ledges: visibleLedges(windows),
          perch: windows.first { $0.id == b.ledge?.id })
}
let win = WindowFrame(id: 5, minX: 200, minY: 200, maxX: 900, maxY: 550)
let dt = 1 / 60.0

/// A cat that has already climbed onto `win`.
func perched(chases: Bool = true) -> Brain {
    while true {
        var b = Brain(position: [500, 300])
        b.chases = chases
        for _ in 0..<1200 {
            b.update(dt: dt, world([440, 340], [win], on: b))
            if b.ledge?.id == 5, b.mood == .sit { return b }
        }
    }
}

// Which edges are visible
let front = WindowFrame(id: 9, minX: 400, minY: 100, maxX: 600, maxY: 700)
expect(visibleLedges([front, win]).filter { $0.id == 5 }.map { [$0.minX, $0.maxX] } == [[200, 400], [600, 900]], "a window in front splits the edge")
expect(visibleLedges([win, front]).filter { $0.id == 5 }.count == 1, "a window behind does not")
expect(visibleLedges([WindowFrame(id: 9, minX: 0, minY: 0, maxX: 1280, maxY: 800), win]).count == 1, "a covered window has no edge")

var b = perched()
expect(b.position.y == 550, "climbs onto the window when bored")

// Gentle drag
var w = win
let x0 = b.position.x
for _ in 0..<60 { w.minX += 2; w.maxX += 2; w.maxY -= 1; w.minY -= 1; b.update(dt: dt, world([440, 340], [w], on: b)) }
expect(b.ledge?.id == 5 && b.position.y == w.maxY && b.position.x > x0 + 40, "rides a window that moves gently")

// Rough drag
b = perched(); w = win
var fell = false
for _ in 0..<60 { w.minX += 30; w.maxX += 30; b.update(dt: dt, world([440, 340], [w], on: b)); fell = fell || b.mood == .fall }
for _ in 0..<60 { b.update(dt: dt, world([440, 340], [w], on: b)) }
expect(fell, "is thrown off by a fast drag")
expect(b.ledge?.id != 5, "and does not land straight back on it")

// Window closes
b = perched(chases: false)
for _ in 0..<90 { b.update(dt: dt, world([440, 340], [], on: b)) }
expect(b.ledge?.id == 0 && b.position.y == 70, "falls to the ground when the window closes")

// Window closes above another
b = perched(chases: false)
let low = WindowFrame(id: 6, minX: 0, minY: 80, maxX: 1280, maxY: 300)
for _ in 0..<60 { b.update(dt: dt, world([440, 340], [low], on: b)) }
expect(b.ledge?.id == 6, "lands on a window below")

// Covered by another window
b = perched(chases: false)
let cover = WindowFrame(id: 8, minX: 0, minY: 0, maxX: 1280, maxY: 790)
b.update(dt: dt, world([440, 340], [cover, win], on: b))
expect(b.mood == .fall, "slips when another window covers its edge")

// Called back
b = perched()
for i in 0..<400 { b.update(dt: dt, world([700 + 300 * sin(Double(i) / 8), 300], [win], on: b)) }
expect(b.ledge == nil, "comes down when the pointer moves a lot")

// Senses
var g = Gate(on: 0.65, off: 0.45, onAfter: 6, offAfter: 4)
for _ in 0..<3 { _ = g.feed(0.9, dt: 1.5) }
_ = g.feed(0.3, dt: 1.5)
for _ in 0..<3 { _ = g.feed(0.9, dt: 1.5) }
expect(!g.isOn, "CPU spikes are not a fever")
g = Gate(on: 0.65, off: 0.45, onAfter: 6, offAfter: 4)
for _ in 0..<4 { _ = g.feed(0.9, dt: 1.5) }
expect(g.isOn && g.feed(0.55, dt: 9), "steady load is, and it does not flicker in between")
_ = g.feed(0.2, dt: 4)
expect(!g.isOn, "it cools down again")

func moodAfter(_ seconds: Double, _ s: Senses) -> Brain.Mood {
    var b = Brain(position: [502, 302])
    b.climbs = false
    b.senses = s
    for _ in 0..<Int(seconds * 60) { b.update(dt: dt, world([440, 340], [], on: b)) }
    return b.mood
}
expect(moodAfter(6, Senses()) == .sit && moodAfter(6, Senses(tired: true)) == .nap, "naps sooner on low battery")
expect(moodAfter(60, Senses(music: true)) == .sit, "stays up while music plays")

// Bed
func world(_ mouse: SIMD2<Double>, _ windows: [WindowFrame], bed: SIMD2<Double>?, on b: Brain) -> Brain.World {
    var w = world(mouse, windows, on: b); w.bed = bed; return w
}
let bedSpot = SIMD2<Double>(1190, 70)
for (chases, climbs) in [(true, true), (true, false), (false, true), (false, false)] {
    b = Brain(position: [502, 302])
    (b.chases, b.climbs) = (chases, climbs)
    var asleepAt: Double?, elsewhere = false
    for i in 0..<(120 * 60) where asleepAt == nil {
        b.update(dt: dt, world([440, 340], [win], bed: bedSpot, on: b))
        if b.mood == .nap { asleepAt = Double(i) / 60; elsewhere = b.ledge?.id != Ledge.bed }
    }
    expect(asleepAt != nil && !elsewhere, "sleeps in the bed (chase \(chases), climb \(climbs)) after \(Int(asleepAt ?? -1)) s")
    if chases {
        for i in 0..<400 { b.update(dt: dt, world([600 + 300 * sin(Double(i) / 8), 400], [win], bed: bedSpot, on: b)) }
        expect(b.ledge == nil, "gets out of bed for the pointer")
    }
}
b = Brain(position: [502, 302]); b.chases = false; b.climbs = false
for _ in 0..<(40 * 60) { b.update(dt: dt, world([440, 340], [], bed: bedSpot, on: b)) }
b.update(dt: dt, world([440, 340], [], on: b))
expect(b.mood == .fall, "is dropped when the bed is taken away")

// The bird
var landings = 0, pounces = 0, caught = 0, birdSane = true
for run in 0..<6 {
    b = Brain(position: [502, 302]); b.chases = run % 2 == 0
    var bird = Bird(), wasBird = bird.mood, wasMood = b.mood, wasHunting = false
    for _ in 0..<(600 * 60) {
        if bird.mood == .away { bird.call() }
        let ledges = visibleLedges([win, low])
        bird.update(dt: dt, ledges: ledges, ground: ground, min: [0, 0], max: [1280, 800], cat: b)
        var w = world([440, 340], [win, low], bed: bedSpot, on: b)
        if bird.mood != .away { w.bird = bird.position; w.birdLedge = bird.ledge }
        b.update(dt: dt, w)
        if bird.mood == .perch && wasBird == .fly { landings += 1 }
        if b.mood == .jump && wasMood != .jump && wasHunting && b.hunting { pounces += 1 }
        if bird.mood == .perch && simd_distance(b.position, bird.position) < 30 { caught += 1 }
        birdSane = birdSane && bird.position.x.isFinite && bird.position.x > -200 && bird.position.x < 1500
        (wasBird, wasMood, wasHunting) = (bird.mood, b.mood, b.hunting)
    }
}
expect(landings > 20 && birdSane, "the bird visits (\(landings) landings in an hour)")
expect(pounces > 10, "the cat pounces (\(pounces) times)")
expect(caught == 0, "and never catches it")

// Long soak: stays on screen, stays finite, visits everything
var seen = Set<String>(), sane = true
for run in 0..<20 {
    b = Brain(position: [600, 300])
    b.chases = run % 2 == 0
    b.senses = Senses(hot: run % 3 == 0, tired: run % 5 == 0, music: run % 7 == 0)
    var mouse = SIMD2<Double>(600, 300), a = win, busy = false
    for i in 0..<18000 {
        if i % 1500 == 0 { busy.toggle() }
        if busy { mouse = simd_clamp(mouse + [.random(in: -40...40), .random(in: -40...40)], [0, 0], [1280, 800]) }
        if i % 4000 > 3900 { a.minX += 12; a.maxX += 12 }
        if i % 4000 == 0 { a = win }
        if i % 5000 == 0 { b.click() }
        b.update(dt: dt, world(mouse, i % 7000 > 6500 ? [low] : [a, low], bed: run % 4 == 0 ? nil : bedSpot, on: b))
        seen.insert("\(b.mood)")
        sane = sane && b.position.x.isFinite && b.yaw.isFinite && b.position.x > -50 && b.position.x < 1330 && b.position.y > -20 && b.position.y < 850
    }
}
expect(sane, "never leaves the screen in 100 simulated minutes")
expect(seen.count == 6, "does all six moods: \(seen.sorted())")
exit(failures == 0 ? 0 : 1)
