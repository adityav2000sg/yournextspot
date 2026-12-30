#if !APPCLIP
import Foundation

/// The film for 1.3.6: what happens when, and where the liquid metal is. No drawing here, so it can be run and tested
/// without a screen. Drawn first as a web page Boss approved, second for second.
///
/// The logo opens into a dark room and turns to chrome (shape 14 in AskShape.metal), becomes the bowl somebody is asking
/// for, then its photo; a suitcase drops, bursts into a city, and lands as three days; the map dives into a street full of
/// places, which settles into the last row of the list.
enum NewsFilm {
    static let features: [NewsFeature] = [.ask, .trip, .street]
    /// The title holds until here; the suitcase; the moment it hits the city; the dive into the street; the list.
    static let lead = 1.15, trip = 5.0, hit = 6.75, street = 8.9, list = 12.3
    /// Where a tap goes, and when the phone taps back: the hit is the hard one.
    static let stops = [lead, trip - 0.05, street - 0.05, list], thuds = [1.8, 4.0, trip + 0.78, hit + 0.02, street + 1.72]
    static let hard = 4

    /// Typed the way people type: a longer language types faster, so the bowl is there when the sentence is.
    static let typing = 2.0
    static func typed(_ s: String, at t: Double) -> Int { min(s.count, max(0, Int((t - typing) * max(24, Double(s.count) / 1.04)))) }

    // MARK: The metal

    private static let c = 14, drop = 0, bowl = 2, card = 6, bag = 10
    private static let turns: [(Double, Double, Int, Int)] = [(2.5, 3.15, c, bowl), (3.45, 4.0, bowl, card), (trip - 0.05, trip + 0.55, card, bag), (hit - 0.42, hit - 0.1, bag, drop)]
    /// How high the c floats, and where the picture's middle is, in the shader's units.
    static let height = 1.3
    private static let middle = Double(AskMotion.world(SIMD2(0, -6), z: 0, x: 0, lift: 0).y)
    /// Where the c is over the middle of the picture, and how tall one unit is there, in drawing points.
    static let logo: (up: Double, unit: Double) = { let p = AskMotion.screen(SIMD3(0, Float(height), 0), x: 0, lift: 0); return (Double(p.y), Double(p.z)) }()
    static let logoSize = 0.95

    /// What AskShape.metal needs for the frame at `t`: the same 28 numbers of four as Ask's own shape.
    static func uniforms(_ t: Double, pixelWidth: Float, pixelHeight: Float, unit: Float) -> [SIMD4<Float>] {
        var from = c, to = c, m = 1.0, busy = 0.0
        for (a, b, x, y) in turns where t >= a { from = x; to = y; m = Ease.soft(t, a, b); busy = sin(.pi * Ease.part(t, a, b)) }
        let live = Ease.part(t, 1.95, 2.4)
        let photo = Ease.inOut(t, 3.4, 4) * (1 - Ease.inOut(t, trip - 0.1, trip + 0.5)), packed = Ease.inOut(t, trip, trip + 0.55)
        var y = Ease.mix(height, middle, photo) + sin(t * 1.9) * 0.02 * live * (1 - photo)
        var size = Ease.mix(logoSize, 1, photo)
        let turn = sin((t - 1.9) * 1.5) * 0.42 * live * (1 - photo) * (1 - packed) + packed * Ease.mix(-1.1, -0.36, Ease.out(t, trip + 0.1, trip + 1.1))
        var ring = 0.0, ringAge = 0.0
        // The suitcase drops to the floor, hops, and lets go.
        if packed > 0 {
            let f = Ease.part(t, trip + 0.5, trip + 0.78), hop = Ease.part(t, trip + 0.78, trip + 1.05)
            y = Ease.mix(y, 0.63, f * f * packed)
            if hop > 0, hop < 1 { y += 0.12 * 4 * hop * (1 - hop) }
            ringAge = t - (trip + 0.78)
            if ringAge > 0 { ring = 0.5 * exp(-ringAge * 5) }
            y = Ease.mix(y, 1.75, Ease.inOut(t, hit - 0.55, hit - 0.12))
            size = Ease.mix(size, 0.42, Ease.inOut(t, hit - 0.4, hit - 0.08))
            let d = Ease.part(t, hit - 0.12, hit)
            y = Ease.mix(y, middle, d * d); size *= 1 - 0.55 * d
        }
        let settled = t - 4
        if settled > 0, settled < 1.2, ring == 0 { ring = 0.55 * exp(-settled * 4); ringAge = settled }
        let up = Ease.soft(t, 3.8, 4.15) * (1 - Ease.soft(t, trip - 0.15, trip + 0.1)), moving = 1 - Ease.soft(t, 3.9, 4.55) + Ease.soft(t, trip - 0.15, trip + 0.1)

        func f(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
        var u: [SIMD4<Float>] = [
            SIMD4(pixelWidth, pixelHeight, unit, Float(t)),
            f(0, 0, Ease.mix(5.75, 6.1, photo), 1),
            f(1.1, 0.09, 0.12, 0),
            f(0, y, 0, size),
            f(1, 1.25, 0.1, 0),
            f(Double(from), Double(to), m, 0.02 * live + busy * 0.45),
            f(turn, 0, 0.22, ringAge * 13),
            f(0, y, 0.62, ring * 0.12),
            f(0, 1.42, 1, 0),
            f(up, moving, 1, 1),
            .zero,
            f(1, t.truncatingRemainder(dividingBy: 1), 0, 0),
        ]
        u += Array(repeating: .zero, count: 4)
        for i in 0..<12 {
            // Drops that fly off while it changes from one thing to the next.
            guard i < 6, busy > 0.01 else { u.append(f(0, y, 0, 0)); continue }
            let q = t * (2.1 + Double(i) * 0.23) + Double(i) * 1.9
            u.append(f(cos(q) * (0.55 + 0.5 * busy), y + sin(q * 1.3 + Double(i)) * (0.35 + 0.5 * busy), sin(q) * 0.5, busy * (0.1 + 0.02 * Double(i))))
        }
        u[10] = AskMotion.sphere(u, far: from == card || to == card ? max(AskMotion.reach(card: u[4]), 1.34) : 1.34)
        return u
    }
}

enum Ease {
    static func part(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    static func out(_ t: Double, _ a: Double, _ b: Double) -> Double { 1 - pow(1 - part(t, a, b), 4) }
    static func inOut(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let p = part(t, a, b)
        return p < 0.5 ? 8 * pow(p, 4) : 1 - pow(-2 * p + 2, 4) / 2
    }
    static func soft(_ t: Double, _ a: Double, _ b: Double) -> Double { let p = part(t, a, b); return p * p * (3 - 2 * p) }
    /// Springs past and settles.
    static func pop(_ t: Double, _ a: Double, _ d: Double) -> Double {
        let p = part(t, a, a + d)
        return p <= 0 ? 0 : p >= 1 ? 1 : 1 - exp(-6.5 * p) * cos(p * 7)
    }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    static func rect(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        CGRect(x: mix(a.minX, b.minX, p), y: mix(a.minY, b.minY, p), width: mix(a.width, b.width, p), height: mix(a.height, b.height, p))
    }
}
#endif
