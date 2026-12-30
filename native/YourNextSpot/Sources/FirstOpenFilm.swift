import SwiftUI
import CoreHaptics

// MARK: - The first open, as a film title
//
// Black. One ember lights where you are. Then a city, then another, faster and faster, until the whole night side of the
// globe is lit; the lights draw together into the chili mark on one deep thump. Then the mark steps up to the corner and the
// lights fly back out of it to their cities, on a globe that stays: the first screen. The line settles in under it.
// About five seconds, once ever; a tap skips to the end. Reduce Motion: straight to the last frame.

/// The beats, in seconds from the first frame. The haptics and the picture read the same numbers.
enum FilmBeat {
    static let first = 0.35        // the one ember
    static let cities = 1.0        // the rest begin
    static let lit = 2.5           // the last city is on
    static let gather = 2.6        // they start to draw in
    static let land = 3.3          // the mark, and the thump
    static let leave = 3.75        // the mark sets off for the corner, the lights for home
    static let line = 4.2          // the words
    static let button = 4.6        // the way in
    static let rest = 7.0          // the globe has turned to a stop: nothing moves after this
    /// Seen once: after that the first screen opens on its last frame.
    static let seenKey = "firstOpen.seen"
}

/// Sparks as plain numbers: where each city sits on the globe, when it lights, and where on the mark it lands.
struct SparkField {
    struct Spark {
        let lat: Double, lng: Double
        /// When it lights.
        let on: Double
        let size: Double
        /// 0…1 across the shape it gathers into.
        let target: CGPoint
        /// A little of its own timing, so they don't all arrive on one frame.
        let lag: Double
        let warm: Double
    }
    let sparks: [Spark]

    /// The longitude your clock lives at: the globe faces home, and home lights first.
    static let homeLng = Double(TimeZone.current.secondsFromGMT()) / 240

    /// The mark, in a square: its own opaque pixels, spread evenly.
    static let mark: SparkField = make(targets: glyphPoints(count: 460))
    /// All over a card's face, for the reveal: they fall into it, they never trace its edge.
    static let card: SparkField = make(targets: cardPoints(count: 460))

    private static func make(targets: [CGPoint]) -> SparkField {
        var rng = Seeded(7)
        // Home first, then cities by how far round they are, with some disorder: it spreads, it doesn't sweep.
        let home = cities.min { gap($0.1, homeLng) + abs($0.0 - 25) / 60 < gap($1.1, homeLng) + abs($1.0 - 25) / 60 } ?? (25.2, 55.3)
        var spots: [(Double, Double, Double)] = []   // lat, lng, order
        for c in cities {
            let near = gap(c.1, home.1) / 180 + abs(c.0 - home.0) / 120
            for k in 0..<3 {
                let r = k == 0 ? 0 : 3.2
                spots.append((c.0 + rng.next(-r, r), c.1 + rng.next(-r, r), near + rng.next(0, 0.7)))
            }
        }
        spots.sort { $0.2 < $1.2 }
        let n = min(spots.count, targets.count)
        let landing = targets.shuffled(using: &rng)
        var out = [Spark(lat: home.0, lng: home.1, on: FilmBeat.first, size: 2.4, target: landing.first ?? .init(x: 0.5, y: 0.5), lag: 0, warm: 1)]
        for i in 1..<max(2, n) {
            // Slow at first, then a rush: the gap between lights keeps shrinking.
            let q = pow(Double(i) / Double(n), 0.42)
            out.append(Spark(lat: spots[i].0, lng: spots[i].1, on: FilmBeat.cities + (FilmBeat.lit - FilmBeat.cities) * q,
                             size: rng.next(0.6, 1.5), target: landing[i], lag: rng.next(0, 0.16), warm: rng.next(0, 1)))
        }
        return SparkField(sparks: out)
    }

    private static func gap(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    private static func glyphPoints(count: Int) -> [CGPoint] {
        guard let img = UIImage(named: "ChiliMark") else { return cardPoints(count: count) }
        let side = 96
        var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = img.cgImage else { return cardPoints(count: count) }
        let s = Double(side) / Double(max(cg.width, cg.height))
        let w = Double(cg.width) * s, h = Double(cg.height) * s
        ctx.draw(cg, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        var all: [CGPoint] = []
        for y in 0..<side { for x in 0..<side where px[(y * side + x) * 4 + 3] > 128 {
            all.append(CGPoint(x: (Double(x) + 0.5) / Double(side), y: (Double(y) + 0.5) / Double(side)))
        } }
        guard all.count > 20 else { return cardPoints(count: count) }
        var rng = Seeded(3)
        all.shuffle(using: &rng)
        return (0..<count).map { all[$0 % all.count] }
    }

    private static func cardPoints(count: Int) -> [CGPoint] {
        var rng = Seeded(11)
        return (0..<count).map { _ in CGPoint(x: rng.next(0.09, 0.91), y: rng.next(0.13, 0.87)) }
    }

    /// The same sky every time.
    private struct Seeded: RandomNumberGenerator {
        var s: UInt64
        init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 }
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func next(_ a: Double, _ b: Double) -> Double { a >= b ? a : Double.random(in: a...b, using: &self) }
    }

    /// Where people eat out: latitude, longitude.
    private static let cities: [(Double, Double)] = [
        (51.5, -0.1), (53.5, -2.2), (55.9, -3.2), (53.3, -6.3), (48.9, 2.4), (45.8, 4.8), (43.3, 5.4), (44.8, -0.6), (52.4, 4.9), (50.9, 4.4),
        (52.5, 13.4), (53.6, 10.0), (48.1, 11.6), (50.1, 8.7), (47.4, 8.5), (48.2, 16.4), (50.1, 14.4), (52.2, 21.0), (50.1, 19.9), (54.4, 18.6),
        (47.5, 19.0), (44.4, 26.1), (42.7, 23.3), (38.0, 23.7), (41.0, 29.0), (39.9, 32.9), (41.9, 12.5), (45.5, 9.2), (40.9, 14.3), (43.8, 11.3),
        (40.4, -3.7), (41.4, 2.2), (37.4, -6.0), (39.5, -0.4), (38.7, -9.1), (41.2, -8.6), (55.7, 12.6), (59.3, 18.1), (59.9, 10.8), (60.2, 24.9),
        (64.1, -21.9), (59.4, 24.8), (55.8, 37.6), (59.9, 30.3), (50.5, 30.5), (33.6, -7.6), (31.6, -8.0), (36.8, 10.2), (36.8, 3.1), (30.0, 31.2),
        (31.2, 29.9), (31.8, 35.2), (33.9, 35.5), (32.0, 35.9), (25.2, 55.3), (24.5, 54.4), (25.3, 51.5), (24.7, 46.7), (21.5, 39.2), (29.4, 48.0),
        (26.2, 50.6), (23.6, 58.4), (35.7, 51.4), (33.3, 44.4), (24.9, 67.0), (31.5, 74.3), (33.7, 73.0), (28.6, 77.2), (19.1, 72.9), (13.0, 77.6),
        (13.1, 80.3), (17.4, 78.5), (22.6, 88.4), (18.5, 73.9), (23.0, 72.6), (26.9, 75.8), (9.9, 76.3), (6.9, 79.9), (23.8, 90.4), (27.7, 85.3),
        (16.8, 96.2), (13.8, 100.5), (18.8, 99.0), (7.9, 98.3), (21.0, 105.8), (10.8, 106.7), (16.1, 108.2), (11.6, 104.9), (3.1, 101.7), (5.4, 100.3),
        (1.35, 103.8), (-6.2, 106.8), (-8.7, 115.2), (-7.8, 110.4), (14.6, 121.0), (10.3, 123.9), (22.3, 114.2), (22.2, 113.5), (23.1, 113.3), (22.5, 114.1),
        (31.2, 121.5), (30.3, 120.2), (39.9, 116.4), (30.6, 104.1), (29.6, 106.5), (34.3, 108.9), (25.0, 121.6), (22.6, 120.3), (37.6, 127.0), (35.2, 129.1),
        (35.7, 139.7), (34.7, 135.5), (35.0, 135.8), (43.1, 141.4), (33.6, 130.4), (26.2, 127.7), (47.9, 106.9), (43.2, 76.9), (41.3, 69.3), (41.7, 44.8),
        (-33.9, 151.2), (-37.8, 145.0), (-27.5, 153.0), (-32.0, 115.9), (-34.9, 138.6), (-42.9, 147.3), (-36.8, 174.8), (-41.3, 174.8), (-45.0, 168.7), (-17.7, 178.1),
        (-33.9, 18.4), (-26.2, 28.0), (-29.9, 31.0), (-1.3, 36.8), (-6.8, 39.3), (0.3, 32.6), (-1.9, 30.1), (9.0, 38.7), (6.5, 3.4), (5.6, -0.2),
        (14.7, -17.5), (5.3, -4.0), (-4.3, 15.3), (-8.8, 13.2), (-20.2, 57.5), (-18.9, 47.5), (40.7, -74.0), (42.4, -71.1), (40.0, -75.2), (38.9, -77.0),
        (33.7, -84.4), (25.8, -80.2), (30.0, -90.1), (29.8, -95.4), (30.3, -97.7), (32.8, -96.8), (41.9, -87.6), (42.3, -83.0), (45.0, -93.3), (39.7, -105.0),
        (36.2, -115.1), (34.1, -118.2), (32.7, -117.2), (37.8, -122.4), (45.5, -122.7), (47.6, -122.3), (49.3, -123.1), (51.0, -114.1), (43.7, -79.4), (45.5, -73.6),
        (21.3, -157.9), (36.2, -86.8), (19.4, -99.1), (20.7, -103.3), (17.1, -96.7), (21.2, -86.8), (23.1, -82.4), (18.5, -69.9), (18.5, -66.1), (14.6, -90.5),
        (9.9, -84.1), (9.0, -79.5), (4.7, -74.1), (6.2, -75.6), (10.4, -75.5), (-0.2, -78.5), (-12.0, -77.0), (-13.5, -72.0), (-16.5, -68.1), (-33.4, -70.7),
        (-34.6, -58.4), (-32.9, -68.8), (-34.9, -56.2), (-23.6, -46.6), (-22.9, -43.2), (-19.9, -43.9), (-15.8, -47.9), (-13.0, -38.5), (-8.0, -34.9), (-30.0, -51.2),
    ]
}

/// Draws the sparks at one moment: on the globe, then drawn into the shape at `into`.
struct SparkCanvas: View {
    let field: SparkField
    /// Seconds since the start.
    let t: Double
    /// Where they gather, in this view's space.
    let into: CGRect
    /// The reveal starts with everything already lit and falls straight in.
    var falling = false
    /// 1 while they're loose, 0 once the shape has taken over.
    var strength: Double = 1

    static func ease(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * c * (c * (c * 6 - 15) + 10) }

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            guard strength > 0, let dot = ctx.resolveSymbol(id: 0), let hot = ctx.resolveSymbol(id: 1) else { return }
            ctx.blendMode = .plusLighter
            // Wider than the screen and in the middle of it, then it rises as the lights are drawn in.
            let radius = min(size.width * 0.58, size.height * 0.36, 460)
            let rise = falling ? 1 : Self.ease((t - FilmBeat.gather + 0.25) / 0.85)
            let centre = CGPoint(x: size.width / 2, y: size.height * 0.47 * (1 - rise) + into.midY * rise)
            // The globe turns a little, east to west, never tilts.
            let spin = SparkField.homeLng - 8 + t * 7
            // A breath of light round the rim, so the lights sit on something.
            let shown = falling ? 0 : Self.ease((t - 0.8) / 1.2) * (1 - Self.ease((t - FilmBeat.gather) / 0.5))
            if shown > 0 {
                let rim = Path(ellipseIn: CGRect(x: centre.x - radius * 1.06, y: centre.y - radius * 1.06, width: radius * 2.12, height: radius * 2.12))
                ctx.fill(rim, with: .radialGradient(Gradient(stops: [.init(color: Ember.glow.opacity(0.015 * shown), location: 0), .init(color: Ember.glow.opacity(0.05 * shown), location: 0.72),
                                                                      .init(color: Ember.emberHi.opacity(0.26 * shown), location: 0.94), .init(color: .clear, location: 1)]),
                                                    center: centre, startRadius: 0, endRadius: radius * 1.06))
            }
            for (i, s) in field.sparks.enumerated() {
                let lit = falling ? 1 : Self.ease((t - s.on) / 0.22)
                guard lit > 0 else { continue }
                let lng = (s.lng - spin) * .pi / 180, lat = (s.lat - 14) * .pi / 180
                let x = cos(lat) * sin(lng), y = -sin(lat), z = cos(lat) * cos(lng)
                var p = CGPoint(x: centre.x + x * radius, y: centre.y + y * radius)
                // The far side is dark; those lights arrive from the rim when the mark calls them in.
                var alpha = z > 0 ? 0.35 + 0.65 * z : 0
                let start = falling ? 0.05 + s.lag * 3 : FilmBeat.gather + s.lag
                let length = falling ? 1.0 : FilmBeat.land - FilmBeat.gather - 0.16
                let g = Self.ease((t - start) / length)
                if falling {
                    // From all round the screen.
                    let a = Double(i) * 2.399963, r = 0.35 + 0.65 * (Double(i % 97) / 97)
                    p = CGPoint(x: centre.x + cos(a) * size.width * r, y: centre.y + sin(a) * size.height * 0.62 * r)
                    alpha = min(1, t / 0.25) * 0.8
                }
                let to = CGPoint(x: into.minX + s.target.x * into.width, y: into.minY + s.target.y * into.height)
                // A slight curl on the way in, like sparks up a chimney.
                let bend = sin(g * .pi) * 34 * (i % 2 == 0 ? 1 : -1)
                let dx = to.x - p.x, dy = to.y - p.y, d = max(1, hypot(dx, dy))
                p = CGPoint(x: p.x + dx * g - dy / d * bend, y: p.y + dy * g + dx / d * bend)
                alpha += (1 - alpha) * g
                // Into the card, not onto it: each one goes out as it arrives, and the card is what lights.
                if falling { alpha *= 1 - Self.ease((g - 0.72) / 0.28) }
                // Each one flares as it catches.
                let flare = falling ? 0 : max(0, 1 - (t - s.on) / 0.45)
                let px = (s.size * (i == 0 ? 15 : 10.5) + flare * 20) * (1 - 0.5 * g)
                ctx.opacity = alpha * lit * strength
                ctx.draw(s.warm > 0.6 || i == 0 ? hot : dot, in: CGRect(x: p.x - px / 2, y: p.y - px / 2, width: px, height: px))
            }
        } symbols: {
            Self.glow(core: Ember.c(0xFFC09A), Ember.ember).tag(0)   // design-ok: a spark in the film
            Self.glow(core: Ember.c(0xFFF1E2), Ember.c(0xFF8A4A)).tag(1)   // design-ok: a spark in the film
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func glow(core: Color, _ c: Color) -> some View {
        Circle().fill(RadialGradient(stops: [.init(color: core, location: 0), .init(color: c.opacity(0.9), location: 0.24), .init(color: c.opacity(0.22), location: 0.55),
                                             .init(color: c.opacity(0), location: 1)], center: .center, startRadius: 0, endRadius: 16))
            .frame(width: 32, height: 32)
    }
}

/// The globe the first screen keeps: the world in dots, and every city's light, flown back out of the mark.
private struct CityGlobe: View, Animatable {
    let t: Double
    /// Where the mark landed, and the corner it goes to: the lights leave from wherever it is.
    let landed: CGRect, corner: CGRect
    /// The top of the screen's usable part, and the top of the words. It sits between them, whatever joins the words.
    let top: CGFloat
    var wordsTop: CGFloat
    /// Light mode: chili dots on a cream globe.
    let day: Bool
    var animatableData: CGFloat {
        get { wordsTop }
        set { wordsTop = newValue }
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            guard let dot = ctx.resolveSymbol(id: 0), let hot = ctx.resolveSymbol(id: 1) else { return }
            let gap: CGFloat = 20
            let full = min(size.width * 0.6, (wordsTop - gap - top) / 2 * 1.05, 460)
            // Hardly any room (a lot of words on a small phone): no globe rather than a ball.
            guard full > 90 else { return }
            let out = SparkCanvas.ease((t - FilmBeat.leave) / 0.95), shown = SparkCanvas.ease((t - FilmBeat.leave - 0.15) / 1)
            let radius = full * CGFloat(0.92 + 0.08 * out)
            let centre = CGPoint(x: size.width / 2, y: wordsTop - gap - full)
            let sparks = SparkField.mark.sparks
            // It turns on a little and comes to a stop with home in front.
            let spin = SparkField.homeLng - 2 - 14 * exp(-(t - FilmBeat.leave + 0.25) * 1.3)
            let lean = min(30, max(-20, (sparks.first?.lat ?? 25) * 0.8)) * .pi / 180
            func place(_ lat: Double, _ lng: Double) -> (x: Double, y: Double, z: Double) {
                let a = (lng - spin) * .pi / 180, b = lat * .pi / 180
                let x = cos(b) * sin(a), y = sin(b), z = cos(b) * cos(a)
                let up = y * cos(lean) - z * sin(lean)
                return (Double(centre.x) + x * Double(radius), Double(centre.y) - up * Double(radius), y * sin(lean) + z * cos(lean))
            }

            // The ball, its edge brighter towards the foot, and the land.
            ctx.opacity = shown
            let ball = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
            let skin: [Gradient.Stop] = day ? [.init(color: Ember.c(0xFFFDF9), location: 0), .init(color: Ember.c(0xF6E4D2), location: 1)]   // design-ok: the globe
                : [.init(color: Ember.c(0x241513), location: 0), .init(color: Ember.c(0x170E0C), location: 0.7), .init(color: Ember.c(0x1F1110), location: 1)]   // design-ok: the globe
            ctx.fill(ball, with: .radialGradient(Gradient(stops: skin), center: CGPoint(x: centre.x - radius * 0.2, y: centre.y - radius * 0.35), startRadius: radius * 0.1, endRadius: radius * 1.3))
            let edge = day ? Ember.emberLo : Ember.emberHi
            ctx.stroke(ball, with: .linearGradient(Gradient(colors: [edge.opacity(day ? 0.05 : 0.12), edge.opacity(day ? 0.3 : 0.75)]),
                                                   startPoint: CGPoint(x: centre.x, y: centre.y - radius), endPoint: CGPoint(x: centre.x, y: centre.y + radius)), lineWidth: 1.2)
            // Five shades from the rim to the middle, each one path: three thousand dots, five fills.
            var land = [Path](repeating: Path(), count: 5)
            for d in LandDots.all {
                let q = place(d.lat, d.lng)
                guard q.z > 0.02 else { continue }
                let r = 0.55 + 0.75 * q.z
                land[min(4, Int(q.z * 5))].addEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: r * 2, height: r * 2))
            }
            for (i, p) in land.enumerated() {
                ctx.opacity = shown * (0.25 + 0.6 * (Double(i) + 0.5) / 5)
                ctx.fill(p, with: .color(day ? Ember.c(0xC9A48C) : Ember.c(0x7A4038)))   // design-ok: the globe
            }

            // The lights, out of the mark and home.
            if !day { ctx.blendMode = .plusLighter }
            func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(out) }
            for (i, s) in sparks.enumerated() {
                let g = SparkCanvas.ease((t - FilmBeat.leave - 0.05 - s.lag * 2.5) / 0.95)
                guard g > 0 else { continue }
                let home = place(s.lat, s.lng)
                guard home.z > 0.03 else { continue }
                let x = Double(between(landed.minX, corner.minX) + s.target.x * between(landed.width, corner.width))
                let y = Double(between(landed.minY, corner.minY) + s.target.y * between(landed.height, corner.height))
                let dx = home.x - x, dy = home.y - y, d = max(1, hypot(dx, dy)), bend = sin(g * .pi) * 30 * (i % 2 == 0 ? 1 : -1)
                let px = s.size * (i == 0 ? 22 : 11.2)
                ctx.opacity = min(1, g * 3) * (0.35 + 0.65 * home.z)
                ctx.draw(s.warm > 0.5 || i == 0 ? hot : dot, in: CGRect(x: x + dx * g - dy / d * bend - px / 2, y: y + dy * g + dx / d * bend - px / 2, width: px, height: px))
            }
        } symbols: {
            SparkCanvas.glow(core: day ? Ember.emberLo : Ember.c(0xFFC09A), day ? Ember.emberLo : Ember.ember).tag(0)   // design-ok: a light on the globe
            SparkCanvas.glow(core: day ? Ember.emberLo : Ember.c(0xFFF1E2), day ? Ember.emberLo : Ember.c(0xFF8A4A)).tag(1)   // design-ok: a light on the globe
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The whole title sequence, and the globe it leaves behind the first screen's words.
struct FirstOpenFilm: View {
    /// Skipped, already seen, or Reduce Motion: the last frame.
    let still: Bool
    let started: Date
    /// Everything has settled: nothing moves any more, so nothing is redrawn.
    var done = false
    /// The look the screen ends in. The film itself is always night.
    var day = false
    /// The launch screen's own colour, light or dark: the film opens by turning its lights down.
    private static let lobby: Color = Color(uiColor: (UIColor(named: "LaunchGround") ?? .black).resolvedColor(with: UIScreen.main.traitCollection))
    /// Where the mark lands, down the screen.
    var markY: CGFloat = 0.33
    /// Where the mark ends up, in the corner beside Sign in.
    var corner: CGRect? = nil
    /// The top of the words, down the screen, once laid out. The mark lands clear of it and the globe stays above it, whatever
    /// joins the words: an invite, the paste row, large text or a longer language.
    var wordsTop: CGFloat? = nil

    /// Where `markY` puts it, moved up and then made smaller only as far as the words need.
    static func markBox(in size: CGSize, markY: CGFloat, wordsTop: CGFloat?) -> CGRect {
        let ceiling = size.height * 0.09, floor = (wordsTop ?? size.height) - 32
        let side = max(0, min(size.width * 0.46, size.height * 0.27, 300, floor - ceiling))
        let y = max(ceiling, min(size.height * markY - side / 2, floor - side))
        // Too little room left for it to read as the logo: better none than a scrap.
        guard side >= 72 else { return CGRect(x: size.width / 2, y: y, width: 0, height: 0) }
        return CGRect(x: (size.width - side) / 2, y: y, width: side, height: side)
    }

    var body: some View {
        GeometryReader { g in
            let box = Self.markBox(in: g.size, markY: markY, wordsTop: wordsTop), side = box.width
            let corner = self.corner ?? CGRect(x: Theme.margin, y: 64, width: 40, height: 40)
            TimelineView(.animation(paused: still || done)) { tl in
                let t = still || done ? FilmBeat.rest : max(0, tl.date.timeIntervalSince(started))
                let landed = min(1, max(0, (t - FilmBeat.land + 0.08) / 0.16))
                let since = t - FilmBeat.land
                let settled = { let q = min(1, max(0, since / 0.45)); return q * q * (3 - 2 * q) }()
                // The mark to its corner, and the page's own colour coming up.
                let away = SparkCanvas.ease((t - FilmBeat.leave) / 0.95), page = SparkCanvas.ease((t - FilmBeat.leave + 0.05) / 0.8)
                let at = CGRect(x: box.minX + (corner.minX - box.minX) * away, y: box.minY + (corner.minY - box.minY) * away,
                                width: box.width + (corner.width - box.width) * away, height: box.height + (corner.height - box.height) * away)
                ZStack {
                    Color.black
                    // The mark's own ground: one flat colour, the app's night, reached as the flash dies away.
                    Ember.night.opacity(settled)
                    if day { Ember.paper.opacity(page) }
                    // The flash as it lands. It goes out completely: behind the mark there's no glow.
                    RadialGradient(colors: [Ember.glow.opacity(0.55), Ember.emberLo.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: max(1, side * 1.7))
                        .frame(width: side * 3.4, height: side * 3.4)
                        .position(x: box.midX, y: box.midY)
                        .opacity(landed * (1 - settled))
                    if since > 0, since < 0.45 {
                        // One ring of heat off the thump.
                        let q = since / 0.45
                        Circle().strokeBorder(Ember.emberHi.opacity(0.5 * pow(1 - q, 2)), lineWidth: 2 + 10 * (1 - q)).blur(radius: 3 + 5 * q)
                            .frame(width: side * (0.9 + 2.6 * q), height: side * (0.9 + 2.6 * q))
                            .position(x: box.midX, y: box.midY)
                    }
                    if t < FilmBeat.land + 0.5 {
                        SparkCanvas(field: .mark, t: t, into: box, strength: 1 - min(1, max(0, since / 0.45)))
                    }
                    if t > FilmBeat.leave, let wordsTop {
                        CityGlobe(t: t, landed: box, corner: corner, top: corner.minY, wordsTop: wordsTop, day: day)
                    }
                    ZStack {
                        Image("ChiliMark").renderingMode(.template).resizable().scaledToFit().foregroundStyle(Ember.cream)
                        if day { Image("ChiliMark").renderingMode(.template).resizable().scaledToFit().foregroundStyle(Ember.emberLo).opacity(page) }
                    }
                    .frame(width: at.width, height: at.height)
                    .shadow(color: Ember.glow.opacity(0.6 * (1 - settled)), radius: 26)
                    .position(x: at.midX, y: at.midY)
                    .opacity(landed)
                    if t < 0.3 {
                        ZStack { Self.lobby; Image("LaunchMark") }.opacity(pow(1 - t / 0.3, 2))
                    }
                }
            }
            // A skip fades from wherever the film was to its last frame.
            .id(still).transition(.opacity)
        }
        .background(Ember.night)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - What it feels like

/// The film's haptics as one Core Haptics score, started with the picture and stopped by a skip.
@MainActor
final class FilmScore {
    private var player: CHHapticPatternPlayer?
    private var fallback: Task<Void, Never>?

    func play() {
        stop()
        if let e = Haptics.engine() {
            var events = [Self.hit(FilmBeat.first, 0.45, 0.1)]
            // Ticks that quicken and harden as the cities catch.
            for i in 0..<24 {
                let q = pow(Double(i) / 24, 0.55)
                events.append(Self.hit(FilmBeat.cities + (FilmBeat.lit - FilmBeat.cities) * q, Float(0.16 + 0.42 * q), Float(0.25 + 0.45 * q)))
            }
            let swell = FilmBeat.land - FilmBeat.lit
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: 0.55), .init(parameterID: .hapticSharpness, value: 0.1),
                                                                                  .init(parameterID: .attackTime, value: Float(swell * 0.8))], relativeTime: FilmBeat.lit, duration: swell - 0.08))
            events.append(Self.hit(FilmBeat.land, 1, 0.35))
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: 0.7), .init(parameterID: .hapticSharpness, value: 0.02),
                                                                                  .init(parameterID: .releaseTime, value: 0.25)], relativeTime: FilmBeat.land + 0.01, duration: 0.22))
            if let p = try? e.makePlayer(with: CHHapticPattern(events: events, parameters: [])), (try? p.start(atTime: CHHapticTimeImmediate)) != nil { player = p; return }
        }
        fallback = Task { @MainActor in
            let soft = UIImpactFeedbackGenerator(style: .soft), heavy = UIImpactFeedbackGenerator(style: .heavy)
            soft.prepare()
            try? await Task.sleep(for: .seconds(FilmBeat.first))
            guard !Task.isCancelled else { return }
            soft.impactOccurred(intensity: 0.5)
            try? await Task.sleep(for: .seconds(FilmBeat.land - FilmBeat.first))
            guard !Task.isCancelled else { return }
            heavy.impactOccurred(intensity: 1)
        }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        fallback?.cancel(); fallback = nil
    }

    private static func hit(_ t: Double, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: t)
    }
}
