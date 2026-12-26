import Foundation
import simd

/// A visitor. It flies in, hops about on a window, and is always gone before the cat arrives.
/// Like `Brain`, no drawing and no AppKit.
struct Bird {
    enum Mood { case away, fly, perch }

    private(set) var mood = Mood.away
    private(set) var position = SIMD2<Double>.zero
    private(set) var velocity = SIMD2<Double>.zero
    private(set) var yaw = 0.6
    private(set) var flap = 0.0
    private(set) var hop = 0.0          // 1 → 0
    private(set) var peck = 0.0         // 1 → 0
    private(set) var ledge: Ledge?
    var size = 1.0

    private var wait = Double.random(in: 15...35)
    private var stay = 0.0
    private var nextMove = 0.0
    private var facing = 1.0
    private var path: (a: SIMD2<Double>, b: SIMD2<Double>, c: SIMD2<Double>, t: Double, length: Double, onto: Ledge?)?

    mutating func call() { if mood == .away { wait = 0 } }

    /// Send it off for good, for when visits are switched off.
    mutating func shoo() { mood = .away; ledge = nil; path = nil; wait = 5 }

    mutating func update(dt: Double, ledges: [Ledge], ground: Ledge, min lo: SIMD2<Double>, max hi: SIMD2<Double>, cat: Brain) {
        hop = max(0, hop - dt / 0.22)
        peck = max(0, peck - dt / 0.45)
        switch mood {
        case .away:
            wait -= dt
            if wait <= 0 { arrive(ledges, ground, lo, hi, cat) }
        case .fly:
            guard var p = path else { return shoo() }
            p.t = min(1, p.t + dt / p.length)
            path = p
            let was = position
            let u = p.onto == nil ? p.t * p.t * 0.5 + p.t * 0.5 : 1 - (1 - p.t) * (1 - p.t)     // brake to land
            position = (1 - u) * (1 - u) * p.a + 2 * u * (1 - u) * p.b + u * u * p.c
            velocity = (position - was) / dt
            if abs(velocity.x) > 20 { facing = velocity.x > 0 ? 1 : -1 }
            flap += 27 * dt
            guard p.t >= 1 else { break }
            path = nil
            velocity = .zero
            guard let onto = p.onto else { mood = .away; wait = .random(in: 45...110); break }
            guard let now = current(onto, ledges, ground) else { return flee(lo, hi, from: position.x - facing) }
            ledge = now
            mood = .perch
            stay = .random(in: 14...28)
            nextMove = 0.6
        case .perch:
            guard let here = ledge, let now = current(here, ledges, ground) else { return flee(lo, hi, from: cat.position.x) }
            ledge = now
            stay -= dt
            nextMove -= dt
            let gap = simd_distance(cat.position, position)
            let pounced = cat.hunting && cat.mood == .jump && gap < 150 * size
            if pounced || stay <= 0 || (cat.mood != .nap && !cat.hunting && gap < 85 * size) || gap < 55 * size {
                return flee(lo, hi, from: cat.position.x)
            }
            if hop > 0 {
                let x = position.x + facing * 95 * size * dt
                if x > now.minX + 20 * size && x < now.maxX - 20 * size { position.x = x }
            }
            if nextMove <= 0 {
                nextMove = .random(in: 0.45...1.6)
                switch Double.random(in: 0...1) {
                case ..<0.4: peck = 1
                case ..<0.65: facing = -facing
                default: hop = 1
                }
            }
        }
        let target = facing * (mood == .fly ? 1.25 : 0.75)
        yaw += (target - yaw) * (1 - exp(-dt * 14))
    }

    private func current(_ l: Ledge, _ ledges: [Ledge], _ ground: Ledge) -> Ledge? {
        l.id == Ledge.ground ? ground : ledges.first { $0.id == l.id && abs($0.y - l.y) < 2 && $0.holds(position.x) }
    }

    private mutating func arrive(_ ledges: [Ledge], _ ground: Ledge, _ lo: SIMD2<Double>, _ hi: SIMD2<Double>, _ cat: Brain) {
        let edge = 30 * size
        let wide = ledges.filter { $0.maxX - $0.minX > edge * 4 && $0.minX >= lo.x - 1 && $0.maxX <= hi.x + 1 }
        for _ in 0..<20 {
            guard let l = wide.isEmpty || Double.random(in: 0...1) < 0.15 ? ground : wide.randomElement() else { break }
            let spot = SIMD2(Double.random(in: (l.minX + edge)...(l.maxX - edge)), l.y)
            guard simd_distance(spot, cat.position) > 200 * size else { continue }
            let side = spot.x < (lo.x + hi.x) / 2 ? lo.x - 60 * size : hi.x + 60 * size
            let from = SIMD2(side, min(spot.y + 170, hi.y - 40))
            position = from
            fly(from, SIMD2((side + spot.x) / 2, max(spot.y - 10, from.y - 190)) + SIMD2(0, 120), spot, onto: l, speed: 330)
            return
        }
        wait = 3
    }

    private mutating func flee(_ lo: SIMD2<Double>, _ hi: SIMD2<Double>, from danger: Double) {
        let right = danger < position.x
        let out = SIMD2(right ? hi.x + 80 * size : lo.x - 80 * size, min(position.y + 320, hi.y + 40))
        fly(position, SIMD2(position.x + (right ? 60 : -60), position.y + 230), out, onto: nil, speed: 520)
    }

    private mutating func fly(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, onto: Ledge?, speed: Double) {
        path = (a, b, c, 0, max(0.7, simd_distance(a, c) / speed), onto)
        ledge = nil
        hop = 0; peck = 0
        mood = .fly
    }
}
