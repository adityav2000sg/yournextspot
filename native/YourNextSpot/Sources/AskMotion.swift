#if !APPCLIP
import Foundation

/// What the living shape can be. The numbers are the ones AskShape.metal draws.
enum AskForm: Int, CaseIterable {
    case drop = 0, cup, bowl, coupe, pin, person, card, pizza, cake, question, suitcase, ring, fork, cone

    /// The metal picks up a little of what it's holding: honey for coffee, lime for a bar, chili for the rest.
    var tint: SIMD3<Float> {
        switch self {
        case .cup: SIMD3(1.15, 0.62, 0.12)
        case .coupe: SIMD3(0.5, 0.72, 0.16)
        default: SIMD3(1.1, 0.09, 0.12)
        }
    }
}

/// What the screen is doing. The shape works out the rest.
enum AskPose: Equatable {
    /// Nobody has asked anything. It breathes, and now and then daydreams of a cup or a cake.
    case resting
    /// They're writing. It starts to become what they're writing about, before they send it.
    case typing(AskForm?)
    /// It's looking, going through these in order. The last one stays until the answer is there.
    case looking([AskForm])
    /// One photo, this big in drawing points, with its middle this far above the middle of the view.
    case photo(width: Float, height: Float, above: Float)
    /// It holds one shape: the dish, the suitcase, or a ring when nothing was found.
    case holding(AskForm)
    /// That many little things, twelve at most.
    case count(AskForm, Int)
    /// Up to four friends, sized by how much they know (0 to 1).
    case people([Float])
    /// Friends disagree: two halves pulling apart, sized by how many are on each side (0 to 1).
    case split(Float, Float)
    /// It won't answer that. A small shake of the head, or a question mark when it needs one more word.
    case declining(AskForm)
}

struct AskSpring {
    var x: Float, v: Float = 0
    init(_ x: Float) { self.x = x }
    /// `w` is how quick it is, `z` how damped (1 never overshoots). Two small steps, so a dropped frame can't throw it.
    mutating func go(_ to: Float, _ w: Float, _ dt: Float, _ z: Float = 1, snap: Bool = false) {
        if snap { x = to; v = 0; return }
        let h = dt / 2
        for _ in 0..<2 {
            v += (w * w * (to - x) - 2 * z * w * v) * h
            x += v * h
        }
    }
}

/// Moves the living shape and lists what the shader needs. No drawing here, so it can be run and tested without a screen.
///
/// Distances on screen are in *drawing points*: the picture is 390 by 560 of them, scaled to fit whatever view it's in,
/// measured from the middle of the view, up being positive.
struct AskMotion {
    static let width: Float = 390, height: Float = 560
    static let floats = 28

    private(set) var pose = AskPose.resting
    /// Seconds since the pose changed, and since anybody did anything.
    private(set) var age: Float = 0, idle: Float = 0
    /// Its own time. It slows to a stop when nobody is doing anything, so the screen can stop drawing.
    private(set) var clock: Float = 0
    private var pace: Float = 1
    /// Moves the picture up to make room for the words, in drawing points.
    var lift: Float = 0
    /// Nothing has been logged yet: it starts out smaller.
    var isSmall = false
    var hasPhoto = false
    /// Width over height of the photo coming up through the metal.
    var photoShape: Float = 0.8
    var reduceMotion = false
    /// A finger on the glass, in drawing points.
    private(set) var finger: SIMD2<Float>?

    private var from = AskForm.drop, to = AskForm.drop, queue: [AskForm] = []
    private var morph = AskSpring(1), key: Float = 0, dream: Float = 6
    private var centre = [AskSpring(0), AskSpring(1.3), AskSpring(0)], size = AskSpring(0.2)
    private var turn = AskSpring(0), tilt = AskSpring(0), wobble = AskSpring(0), melt = AskSpring(0.3)
    private var card = (AskSpring(1), AskSpring(1)), photo = AskSpring(0), counted = AskSpring(0)
    private var tint = [AskSpring(1.1), AskSpring(0.09), AskSpring(0.12)]
    private var camera = (x: AskSpring(0), lift: AskSpring(0), focus: AskSpring(5.75), light: AskSpring(1))
    private var drops = [[AskSpring]](repeating: [AskSpring(0), AskSpring(1.3), AskSpring(0), AskSpring(0)], count: 12)
    private var friends = [(at: SIMD2<Float>, size: AskSpring)](repeating: (SIMD2(0, 1.2), AskSpring(0)), count: 4)
    private var ring = SIMD4<Float>(0, 1.3, 0.62, 0), ringAge: Float = 0
    private var next: AskPose?, fade: Float = 1

    // MARK: Told what to do

    mutating func set(_ p: AskPose) {
        idle = 0
        guard p != (next ?? pose) else { return }
        // Reduce Motion: no morphing. It fades out, changes while nobody can see, and fades back in.
        if reduceMotion { next = p } else { next = nil; apply(p) }
    }

    private mutating func apply(_ p: AskPose) {
        let was = pose
        pose = p; age = 0; idle = 0
        switch p {
        case .typing(let f):
            dream = clock + 7
            // Each word replaces the last thought: it never works through a backlog.
            queue.removeAll()
            want(f ?? .drop)
        case .looking(let seq):
            queue.removeAll()
            for f in seq.isEmpty ? [.fork] : seq { want(f) }
        case .resting:
            dream = clock + (was == .resting ? 6 : 8)
            queue.removeAll(); want(.drop)
        case .photo: queue.removeAll(); want(.card)
        case .holding(let f), .declining(let f): queue.removeAll(); want(f)
        case .count, .people, .split: queue.removeAll()
        }
        // The answer lands with a ring across the metal.
        switch p {
        case .photo, .holding, .count, .people, .split: if !reduceMotion { ripple(at: nil, 0.5) }
        default: break
        }
    }

    /// One shape at a time: a change always finishes before the next begins.
    private mutating func want(_ f: AskForm) { if (queue.last ?? to) != f { queue.append(f) } }

    /// A keystroke gives it a small nudge.
    mutating func nudge() { idle = 0; key = min(1, key + 0.35) }

    /// Something happened: it comes back to life if it had settled.
    mutating func stir() { idle = 0 }

    mutating func touch(_ p: SIMD2<Float>?, began: Bool = false) {
        idle = 0
        finger = p
        if began, let p { ripple(at: p, 0.8) }
    }

    private mutating func ripple(at p: SIMD2<Float>?, _ strength: Float) {
        let w = p.map { AskMotion.world($0, z: 0.62, x: camera.x.x, lift: camera.lift.x) } ?? SIMD3(0, 1.3, 0.62)
        ring = SIMD4(w.x, w.y, 0.62, strength); ringAge = 0
    }

    /// True once nothing on screen is changing: the view stops drawing until something happens.
    var isStill: Bool {
        if case .looking = pose { return reduceMotion && fade >= 1 && next == nil && idle > 1 }
        return next == nil && fade >= 1 && idle > (reduceMotion ? 1.5 : patience + 3)
    }
    /// Moving slowly enough that thirty frames a second look the same.
    var isCalm: Bool {
        guard finger == nil, idle > 1.5, key < 0.02, ring.w < 0.02, morph.x > 0.97, queue.isEmpty else { return false }
        switch pose { case .looking: return false; case .resting: return true; default: return age > 3 }
    }
    private var patience: Float {
        switch pose { case .resting, .typing: 45; default: 12 }
    }

    // MARK: One frame

    mutating func step(_ real: Float) {
        let dt = min(max(real, 0), 1 / 30)
        var snap = false
        if reduceMotion {
            if let p = next {
                fade -= dt / 0.16
                if fade <= 0 { fade = 0; next = nil; apply(p); snap = true }
            } else if fade < 1 { fade = min(1, fade + dt / 0.22) }
            pace = 0
            if age == 0 { snap = true }
        } else {
            fade = 1
            var going: Float = 1
            if case .looking = pose {} else if idle > patience { going = 0 }
            pace += (going - pace) * min(1, dt * (going > pace ? 6 : 1.8))
            if pace < 0.004, going == 0 { pace = 0 }
        }
        clock += dt * pace; age += dt; idle += dt
        let t = clock, still = reduceMotion

        var y: Float = 1.28, big: Float = 0.95, k: Float = 0.34, wob: Float = 0, up: Float = 0
        var yaw = sin(t * 0.5) * 0.45, lean: Float = 0, spin: Float = 0, light: Float = 1, focus: Float = 5.75
        var colour = to.tint, at = [SIMD4<Float>](repeating: SIMD4(0, 1.28, 0, 0), count: 12)
        var people = [SIMD3<Float>?](repeating: nil, count: 4), out: Float = 0, x: Float = 0
        let lean2 = (finger?.x ?? 0) / 195

        switch pose {
        case .resting, .typing:
            var about = false
            if case .typing(let f) = pose { about = f != nil }
            if pose == .resting, !still, t > dream {
                // Left alone, it daydreams now and then.
                let f: AskForm = [.cup, .coupe, .cake, .bowl][Int(t / 9) % 4]
                if t > dream + 2.6 { queue.removeAll(); want(.drop); dream = t + 8 } else if queue.isEmpty { want(f) }
            }
            big = (isSmall ? 0.74 : 0.95) * (about ? 1.02 : 1)
            y = 1.3 + sin(t * 1.1) * 0.03
            wob = still ? 0 : 0.12 + key * 0.5
            if !still {
                for i in 0..<4 {
                    let f = Float(i), a = t * (0.42 + f * 0.06) + f * 2.4
                    at[i] = SIMD4(cos(a) * (0.74 + 0.14 * sin(t * 0.9 + f)), 1.28 + sin(a * 1.13) * (0.68 + 0.12 * cos(t * 0.7 + f)),
                                  sin(a) * 0.4, (0.1 + 0.03 * sin(t * 1.3 + f * 2)) * (to == .drop ? 1 : 0.25))
                }
                if let finger {
                    // It stretches towards a finger held near it.
                    let w = AskMotion.world(finger, z: 0.3, x: camera.x.x, lift: camera.lift.x)
                    let d = SIMD2(w.x - centre[0].x, w.y - centre[1].x), l = max((d.x * d.x + d.y * d.y).squareRoot(), 0.001)
                    let m = min(l, 1.2), n = d / l
                    at[10] = SIMD4(centre[0].x + n.x * m, centre[1].x + n.y * m, 0.25, l < 2 ? 0.13 : 0)
                    at[11] = SIMD4(centre[0].x + n.x * m * 0.72, centre[1].x + n.y * m * 0.72, 0.2, l < 2 ? 0.2 : 0)
                    k = 0.42; x = lean2 * 0.2; yaw += lean2 * 0.5; lean = -lean2 * 0.1
                }
            }
        case .looking:
            k = 0.16; y = 1.36 + sin(t * 2.2) * 0.03; wob = still ? 0 : 0.3; big = 1; spin = still ? 0 : 1.5
            if !still {
                for i in 0..<7 {
                    let f = Float(i), a = t * (1.9 + f * 0.21) + f * 1.9
                    let far = pow(0.5 + 0.5 * sin(t * (2.2 + f * 0.27) + f * 2.1), 1.4)
                    at[i] = SIMD4(cos(a) * (0.35 + 1.15 * far), 1.35 + sin(a * 1.31 + f) * (0.3 + 0.85 * far),
                                  sin(a) * (0.3 + 0.9 * far), (0.085 + 0.06 * (1 - far)) * AskMotion.ease(0, 0.4, age))
                }
            }
        case .photo(let w, let h, let above):
            // The card is exactly the photo's size, so the real picture can take over from the metal one without a jump.
            yaw = 0; big = 1; k = 0.2; light = 0.45
            y = AskMotion.world(SIMD2(0, above), z: 0, x: 0, lift: 0).y
            let q = AskMotion.screen(SIMD3(0, y, 0), x: 0, lift: 0).z
            card.0.go(w / 2 / q * 0.985, 9, dt, snap: snap); card.1.go(h / 2 / q * 0.97, 9, dt, snap: snap)
            up = hasPhoto && to == .card ? AskMotion.ease(0.35, 0.9, morph.x) : 0
            if !still {
                // Two drops run round the edge, then settle with everything else.
                let life = AskMotion.ease(1, 1.7, age) * (1 - AskMotion.ease(8, 11, age))
                for i in 0..<2 {
                    let f = Float(i), a = t * (0.5 + f * 0.13) + f * 3.4, c = cos(a), s = sin(a)
                    let m = max(abs(c) / (w / 2 / q + 0.01), abs(s) / (h / 2 / q + 0.01))
                    at[i] = SIMD4(c / m, y + s / m, -0.05, life * (0.075 + 0.02 * sin(t * 1.4 + f * 2)))
                }
            }
        case .holding(let f):
            y = 1.4; wob = still ? 0 : 0.05
            let sway = still ? 0 : sin(t * 0.6)
            switch f {
            case .ring: big = 0.86; yaw = sway * 0.5
            case .suitcase: yaw = -0.35 + sway * 0.3
            default: yaw = -0.5 + sway * 0.3
            }
        case .declining(let f):
            y = 1.4; big = 0.86; wob = still ? 0 : 0.05
            yaw = f == .question && !still ? sin(t * 0.6) * 0.5 : 0
            if f != .question, !still {
                let shake = AskMotion.ease(0, 0.15, age) * (1 - AskMotion.ease(0.7, 1.3, age))
                x = sin(age * 24) * 0.11 * shake
            }
        case .count(let f, let n):
            big = 0; focus = 6.1; colour = f.tint
            out = (still || age > 0.12) && n > 0 ? Float(min(n, 12) - 1) * 0.55 + 1 : 0
        case .people(let know):
            big = 0; colour = AskForm.drop.tint
            let n = min(know.count, 4)
            for i in 0..<n {
                let s = 0.36 + min(max(know[i], 0), 1) * 0.18
                let p = SIMD2<Float>((Float(i) - Float(n - 1) / 2) * 0.8, 1.3 + (still ? 0 : sin(t * 1.2 + Float(i) * 1.7) * 0.02))
                people[i] = SIMD3(p.x, p.y, s)
                at[i] = SIMD4(p.x, p.y, 0, age < 0.3 && !still ? s * 0.55 : 0)
            }
        case .split(let a, let b):
            big = 0; k = 0.55; colour = AskForm.drop.tint
            let pull = still ? 1 : 1 + 0.05 * sin(t * 1.1)
            let parts: [SIMD3<Float>] = [SIMD3(-0.66, 1.3, 0.3 + 0.2 * a), SIMD3(0.66, 1.3, 0.3 + 0.2 * b), SIMD3(-0.05, 1.3, 0.05), SIMD3(0.2, 1.3, 0.045)]
            for (i, p) in parts.enumerated() {
                at[i] = SIMD4(p.x * pull, p.y + (still ? 0 : sin(t * 1.3 + Float(i)) * 0.02), 0, p.z * (still ? 1 : 1 + 0.03 * sin(t * 1.9 + Float(i) * 2)))
            }
        }

        // Shapes, one after another.
        if snap, let f = queue.last { from = f; to = f; queue.removeAll(); morph = AskSpring(1) }
        if !queue.isEmpty, morph.x > 0.93 {
            from = to; to = queue.removeFirst(); morph = AskSpring(0); key = max(key, 0.4)
        }
        var searching = false
        if case .looking = pose { searching = true }
        morph.go(1, searching ? 15 : 11, dt, 0.82, snap: snap)
        switch pose { case .count, .people, .split: break; default: colour = to.tint }
        for i in 0..<3 { tint[i].go(colour[i], 5, dt, snap: snap) }

        key *= exp(-dt * 5); ringAge += dt; ring.w *= exp(-dt * 2.6)
        size.go(big, big > 0 ? 10 : 17, dt, big > 0 ? 0.6 : 1, snap: snap)
        // The shake of the head follows its own path; a spring would swallow it.
        if case .declining = pose, age < 1.3 { centre[0].x = x; centre[0].v = 0 } else { centre[0].go(x, 7, dt, 0.8, snap: snap) }
        centre[1].go(y, 8, dt, 0.75, snap: snap)
        if spin > 0 { turn.v += (spin - turn.v) * min(1, dt * 6); turn.x += turn.v * dt } else {
            // Unwind the short way round.
            turn.x -= (turn.x / (2 * .pi)).rounded() * 2 * .pi
            turn.go(yaw, 8, dt, snap: snap)
        }
        tilt.go(lean, 7, dt, snap: snap); melt.go(k, 9, dt, snap: snap); wobble.go(wob, 8, dt, snap: snap)
        photo.go(up, up > 0 ? 8 : 13, dt, snap: snap)
        if out > 0 || counted.x > 0.02 { counted.go(out, out > 0 ? 3.4 : 12, dt, snap: snap) } else { counted = AskSpring(0) }
        for i in 0..<12 {
            for j in 0..<3 { drops[i][j].go(at[i][j], searching ? 15 : i > 9 ? 13 : 9, dt, 0.72, snap: snap) }
            drops[i][3].go(at[i].w, 11, dt, snap: snap)
        }
        for i in 0..<4 {
            if let p = people[i] {
                friends[i].at = SIMD2(p.x, p.y)
                friends[i].size.go(still || age > 0.1 + Float(i) * 0.1 ? p.z : 0, 11, dt, 0.55, snap: snap)
            } else { friends[i].size.go(0, 20, dt, snap: snap) }
        }
        camera.x.go(still ? 0 : lean2 * 0.6, 5, dt, snap: snap)
        camera.lift.go(lift, 8, dt, snap: snap)
        camera.focus.go(focus, 7, dt, snap: snap); camera.light.go(light, 6, dt, snap: snap)
        if case .count(let f, let n) = pose { counting = (f, min(max(n, 0), 12)) }
    }
    private var counting = (form: AskForm.cup, many: 0)

    // MARK: What the shader reads (AskShape.metal, `uScreen` and on)

    func uniforms(pixelWidth: Float, pixelHeight: Float, unit: Float) -> [SIMD4<Float>] {
        let m = min(max(morph.x, 0), 1), s = max(0, size.x)
        // The photo is still coming up while the surface moves; both settle together.
        var moving: Float = 0
        if case .photo = pose { moving = reduceMotion ? 0 : 1 - AskMotion.ease(0.5, 1.25, age) }
        let crop = card.0.x / max(card.1.x, 0.01) / photoShape
        var u: [SIMD4<Float>] = [
            SIMD4(pixelWidth, pixelHeight, unit, clock),
            SIMD4(camera.x.x, camera.lift.x, camera.focus.x, camera.light.x),
            SIMD4(tint[0].x, tint[1].x, tint[2].x, 0),
            SIMD4(centre[0].x, centre[1].x, centre[2].x, s),
            SIMD4(card.0.x, card.1.x, 0.1, Float(counting.many)),
            SIMD4(Float(from.rawValue), Float(to.rawValue), m, wobble.x + (reduceMotion ? 0 : 0.4 * sin(m * .pi))),
            SIMD4(turn.x, tilt.x, max(melt.x, 0.01), ringAge * 13),
            SIMD4(ring.x, ring.y, ring.z, reduceMotion ? 0 : ring.w * 0.12),
            SIMD4(counted.x > 0.02 ? 1 : 0, 1.42, Float(counting.form.rawValue), counted.x),
            SIMD4(min(max(photo.x, 0), 1), moving, crop > 1 ? 1 : crop, crop > 1 ? 1 / crop : 1),
            .zero,
            SIMD4(fade, reduceMotion ? 0 : clock.truncatingRemainder(dividingBy: 1), 0, 0),
        ]
        for f in friends { u.append(SIMD4(f.at.x, f.at.y, 0, max(0, f.size.x))) }
        for d in drops { u.append(SIMD4(d[0].x, d[1].x, d[2].x, max(0, d[3].x))) }
        u[10] = bounds(u, morphing: m)
        return u
    }

    /// One sphere around everything the shader will draw above the floor. Anything outside it costs nothing.
    private func bounds(_ u: [SIMD4<Float>], morphing m: Float) -> SIMD4<Float> {
        let c = AskMotion.reach(card: u[4])
        return AskMotion.sphere(u, far: (from == .card && m < 0.999) || to == .card ? max(c, from == to ? 0 : 1.34) : 1.34)
    }
    /// How far the photo card reaches from its middle.
    static func reach(card c: SIMD4<Float>) -> Float { (c.x * c.x + c.y * c.y).squareRoot() + 0.12 }

    /// `far` is how far the one big shape reaches from its middle, at size 1.
    static func sphere(_ u: [SIMD4<Float>], far: Float) -> SIMD4<Float> {
        var balls: [SIMD4<Float>] = []
        let S = u[3]
        if S.w > 0.02 {
            // Room for the wobble and the ring from a touch.
            balls.append(SIMD4(S.x, S.y, S.z, S.w * (far + 0.11 * u[5].w) + u[7].w * 0.5))
        }
        if u[8].x > 0.5 { balls.append(SIMD4(0, u[8].y, 0, 1.8)) }
        for i in 12..<16 where u[i].w >= 0.02 { balls.append(SIMD4(u[i].x, u[i].y, 0, u[i].w * 1.3)) }
        // Two drops that melt together bulge by a sixth of the melt.
        for i in 16..<28 where u[i].w >= 0.004 { balls.append(SIMD4(u[i].x, u[i].y, u[i].z, u[i].w + u[6].z / 6)) }
        guard var lo = balls.first, var hi = balls.first else { return SIMD4(0, 1.3, 0, 0.01) }
        for b in balls {
            let r = SIMD4(b.w, b.w, b.w, 0)
            lo = pointwiseMin(lo, b - r); hi = pointwiseMax(hi, b + r)
        }
        let c = (lo + hi) / 2
        var r: Float = 0
        for b in balls {
            let d = b - c
            r = max(r, (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot() + b.w)
        }
        return SIMD4(c.x, c.y, c.z, r)
    }

    // MARK: The camera, the same one the shader uses

    static func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func view(_ x: Float) -> (eye: SIMD3<Float>, f: SIMD3<Float>, r: SIMD3<Float>, u: SIMD3<Float>) {
        let eye = SIMD3<Float>(x * 0.32, 2.35, 6), aim = SIMD3<Float>(x * 0.1, 1.2, 0)
        func unit(_ v: SIMD3<Float>) -> SIMD3<Float> { v / (v * v).sum().squareRoot() }
        let f = unit(aim - eye), r = unit(SIMD3(-f.z, 0, f.x))
        return (eye, f, r, SIMD3(r.y * f.z - r.z * f.y, r.z * f.x - r.x * f.z, r.x * f.y - r.y * f.x))
    }
    /// Where something in the picture lands: across, up, and how many drawing points one unit is there.
    static func screen(_ p: SIMD3<Float>, x: Float, lift: Float) -> SIMD3<Float> {
        let c = view(x), d = p - c.eye, w = (d * c.f).sum()
        return SIMD3(660 * (d * c.r).sum() / w, 660 * (d * c.u).sum() / w + lift, 660 / w)
    }
    /// The other way: what's under this point of the screen, at this depth.
    static func world(_ q: SIMD2<Float>, z: Float, x: Float, lift: Float) -> SIMD3<Float> {
        let c = view(x), d = c.f * 660 + c.r * q.x + c.u * (q.y - lift)
        return c.eye + d * ((z - c.eye.z) / d.z)
    }
    /// Where to write a friend's name or a side of the argument: under each shape, in drawing points.
    func labels() -> [SIMD2<Float>] {
        func under(_ x: Float, _ y: Float) -> SIMD2<Float> {
            let s = AskMotion.screen(SIMD3(x, y, 0), x: 0, lift: lift)
            return SIMD2(s.x, s.y)
        }
        switch pose {
        case .people(let k):
            let n = min(k.count, 4)
            return (0..<n).map { under((Float($0) - Float(n - 1) / 2) * 0.8, 0.72) }
        case .split: return [under(-0.66, 0.68), under(0.66, 0.68)]
        default: return []
        }
    }
}

/// What the words make it think of, before anything is sent. Only for the shape: the answer never depends on it.
enum AskWords {
    /// Starts of words, in the languages Chili speaks; a space at the end means the whole word. The first list that matches wins.
    private static let lists: [(AskForm, [String])] = [
        (.cup, ["coffee", "latte", "caf", "matcha", "flat white", "espresso", "cappuc", "cortado", "kaw", "kafej", "tea ", "herbat"]),
        (.coupe, ["cocktail", "negroni", "wine", "bar ", "bars ", "drink", "martini", "beer", "coctel", "cóctel", "vino", "vinho", "bebid", "cerveza", "cerveja", "copas", "drinki", "wino", "piwo", "koktajl"]),
        (.pizza, ["pizz", "margherita"]),
        (.cake, ["tiramis", "cake", "dessert", "croissant", "postre", "tarta", "sobremesa", "bolo", "ciast", "deser", "tort "]),
        (.cone, ["gelat", "ice cream", "helado", "sorvete", "gelado", "lody"]),
        (.bowl, ["ramen", "noodle", "pho ", "hummus", "curry", "soup", "laksa", "pasta", "paella", "sopa", "zup", "makaron", "poke "]),
        (.person, ["who", "friend", "quién", "quien", "amig", "quem", "kto", "znajom"]),
        (.suitcase, ["trip", "going to", "days in", "flight", "viaj", "viag", "vuelo", "voo", "podróż", "podroz", "wyjazd", "lot "]),
        (.pin, ["where", "near", "dónde", "donde", "cerca", "onde", "perto", "gdzie", "blisko", "niedaleko"]),
        (.fork, ["eat ", "eating", "food", "order", "dinner", "lunch", "breakfast", "brunch", "vegetarian", "falafel", "shawarma", "burger", "sushi", "taco",
                 "comer", "comida", "cena", "almuerzo", "almoço", "jantar", "jeść", "jesc", "kolacj", "obiad", "śniadan"]),
    ]
    static func form(_ text: String) -> AskForm? {
        // A space each side, so "bar" is found in "a bar" but not in "embarrassing".
        let t = " " + text.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined() + " "
        guard t.count > 4 else { return nil }
        return lists.first { $0.1.contains { t.contains(" " + $0) } }?.0
    }
}
#endif
