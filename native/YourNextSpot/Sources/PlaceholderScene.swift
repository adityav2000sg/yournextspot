import SwiftUI

/// What a place shows when there's no photo: a small illustrated scene of its kind at work. A cook tossing a pan,
/// a barista pulling a shot, a bartender shaking and straining. Flat, geometric figures with no faces, cream (or char)
/// on a dark wine backdrop, one soft light from the left. Weighty, eased motion; never a bounce.
/// Animates only at 120 pt tall or more, while on screen, at 30 fps; smaller (thumbnails) and with Reduce Motion it's a
/// still frame, cropped to the hands at work.
struct PlaceholderScene: View {
    let kind: Experience
    /// Set false for pictures that are rendered once (share cards): always the still frame.
    var animates = true

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme
    @State private var onScreen = false

    var body: some View {
        GeometryReader { g in
            let big = g.size.height >= 120
            let live = animates && big && !still && onScreen
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live)) { tl in
                Canvas { ctx, size in
                    let t = live ? tl.date.timeIntervalSinceReferenceDate : KindScene.stillTime(kind)
                    KindScene.draw(kind, in: &ctx, size: size, t: t, dark: scheme == .dark, crop: !big)
                }
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .accessibilityHidden(true)
    }
}

/// The drawing itself, in a 200 x 150 stage scaled to fit. Pure functions of time: nothing is allocated per frame
/// beyond the paths being drawn.
enum KindScene {
    static let stage = CGSize(width: 200, height: 150)
    static let counterY: CGFloat = 112

    static func loop(_ kind: Experience) -> Double {
        switch kind { case .restaurant: 4.8; case .coffee: 6.0; case .bar: 5.6 }
    }

    /// The frame shown when nothing moves: mid-action.
    static func stillTime(_ kind: Experience) -> Double {
        switch kind { case .restaurant: 0.62; case .coffee: 2.0; case .bar: 3.7 }
    }

    /// Where the hands are, for thumbnails.
    static func focus(_ kind: Experience) -> CGRect {
        switch kind {
        case .restaurant: CGRect(x: 90, y: 58, width: 74, height: 58)
        case .coffee: CGRect(x: 98, y: 50, width: 80, height: 64)
        case .bar: CGRect(x: 84, y: 34, width: 82, height: 80)
        }
    }

    struct Palette {
        let back0, back1, figure, figureShade, prop, propShade, line, light: Color
        let accent: Color
    }

    static func palette(_ kind: Experience, dark: Bool) -> Palette {
        let accent: Color = switch kind {
        case .restaurant: Color(uiColor: UIColor(hex: dark ? 0xD42F38 : 0xC21E2B))
        case .coffee: Color(uiColor: UIColor(hex: dark ? 0xF2A93B : 0xE09A2A))
        case .bar: Color(uiColor: UIColor(hex: dark ? 0xB6F03C : 0x6FA80F))
        }
        if dark {
            return Palette(back0: Color(uiColor: UIColor(hex: 0x1A1311)), back1: Color(uiColor: UIColor(hex: 0x2B1518)),
                           figure: Color(uiColor: UIColor(hex: 0xF1E4D4)), figureShade: Color(uiColor: UIColor(hex: 0xC9B6A3)),
                           prop: Color(uiColor: UIColor(hex: 0x4A2A26)), propShade: Color(uiColor: UIColor(hex: 0x37201D)),
                           line: Color(uiColor: UIColor(hex: 0xF1E4D4)).opacity(0.28), light: Color(uiColor: UIColor(hex: 0xFFD9B0)).opacity(0.10),
                           accent: accent)
        }
        return Palette(back0: Color(uiColor: UIColor(hex: 0xF7EEE4)), back1: Color(uiColor: UIColor(hex: 0xEEDDCC)),
                       figure: Color(uiColor: UIColor(hex: 0x2A201C)), figureShade: Color(uiColor: UIColor(hex: 0x4A3B34)),
                       prop: Color(uiColor: UIColor(hex: 0xD9BFA8)), propShade: Color(uiColor: UIColor(hex: 0xC8AA92)),
                       line: Color(uiColor: UIColor(hex: 0x2A201C)).opacity(0.22), light: Color.white.opacity(0.55),
                       accent: accent)
    }

    // MARK: Easing

    /// Smooth in and out (cosine): weight at both ends, no overshoot.
    static func ease(_ x: Double) -> Double { let c = min(1, max(0, x)); return 0.5 - 0.5 * cos(.pi * c) }
    /// 0 outside [a, b], easing 0 to 1 across it.
    static func ramp(_ x: Double, _ a: Double, _ b: Double) -> Double { ease((x - a) / (b - a)) }
    /// Up and back down across [a, b]: 0, 1 at the middle, 0.
    static func hump(_ x: Double, _ a: Double, _ b: Double) -> Double {
        guard x > a, x < b else { return 0 }
        return 0.5 - 0.5 * cos(2 * .pi * (x - a) / (b - a))
    }

    // MARK: Drawing

    static func draw(_ kind: Experience, in ctx: inout GraphicsContext, size: CGSize, t: Double, dark: Bool, crop: Bool) {
        let p = palette(kind, dark: dark)
        let full = CGRect(origin: .zero, size: size)
        ctx.fill(Path(full), with: .linearGradient(Gradient(colors: [p.back0, p.back1]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        // One soft light from the left.
        ctx.fill(Path(full), with: .radialGradient(Gradient(colors: [p.light, .clear]), center: CGPoint(x: 0, y: size.height * 0.3),
                                                   startRadius: 0, endRadius: max(size.width, size.height) * 0.9))

        // Fit the stage (or, for thumbnails, its busy part) into the frame, centred.
        let area = crop ? focus(kind) : CGRect(x: 18, y: 16, width: 176, height: 110)
        let s = crop ? max(size.width / area.width, size.height / area.height) : min(size.width / area.width, size.height / area.height) * 0.96
        var c = ctx
        c.translateBy(x: size.width / 2, y: size.height / 2)
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -area.midX, y: -area.midY)
        let x = t.truncatingRemainder(dividingBy: loop(kind))
        switch kind {
        case .restaurant: cook(&c, p, x)
        case .coffee: barista(&c, p, x)
        case .bar: bartender(&c, p, x)
        }
    }

    /// A figure behind the counter: shoulders, a plain head, and whatever's on it.
    private static func figure(_ c: inout GraphicsContext, _ p: Palette, x cx: CGFloat, hat: Bool = false, lean: CGFloat = 0) {
        let torso = Path(roundedRect: CGRect(x: cx - 17 + lean, y: 62, width: 34, height: 54), cornerRadius: 12)
        c.fill(torso, with: .color(p.figure))
        // The shaded side, away from the light.
        c.fill(Path(roundedRect: CGRect(x: cx + 6 + lean, y: 64, width: 9, height: 50), cornerRadius: 5), with: .color(p.figureShade.opacity(0.55)))
        c.fill(Path(roundedRect: CGRect(x: cx - 4 + lean * 0.8, y: 54, width: 8, height: 10), cornerRadius: 3), with: .color(p.figure))
        c.fill(Path(ellipseIn: CGRect(x: cx - 10 + lean * 0.7, y: 33, width: 20, height: 22)), with: .color(p.figure))
        if hat {
            c.fill(Path(roundedRect: CGRect(x: cx - 10 + lean * 0.7, y: 26, width: 20, height: 11), cornerRadius: 4), with: .color(p.figureShade))
        }
    }

    /// An arm from the shoulder to the hand: one tapered stroke and a round hand.
    private static func arm(_ c: inout GraphicsContext, _ p: Palette, from a: CGPoint, to h: CGPoint, elbowOut: CGFloat = 10) {
        let mid = CGPoint(x: (a.x + h.x) / 2 + elbowOut * 0.3, y: (a.y + h.y) / 2 + elbowOut)
        var path = Path()
        path.move(to: a)
        path.addQuadCurve(to: h, control: mid)
        c.stroke(path, with: .color(p.figure), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        c.fill(Path(ellipseIn: CGRect(x: h.x - 4.5, y: h.y - 4.5, width: 9, height: 9)), with: .color(p.figure))
    }

    private static func counter(_ c: inout GraphicsContext, _ p: Palette) {
        // The counter hides the figures below the waist: backdrop-coloured, with one soft line on top.
        c.fill(Path(CGRect(x: -400, y: counterY, width: 1000, height: 400)), with: .color(p.back1))
        var line = Path()
        line.move(to: CGPoint(x: -400, y: counterY)); line.addLine(to: CGPoint(x: 600, y: counterY))
        c.stroke(line, with: .color(p.line), lineWidth: 1.2)
    }

    private static func steam(_ c: inout GraphicsContext, _ p: Palette, at o: CGPoint, t: Double, period: Double, height: CGFloat, strength: Double = 1) {
        for i in 0..<2 {
            let q = ((t / period) + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let rise = CGFloat(q) * height
            let alpha = sin(.pi * q) * 0.45 * strength
            guard alpha > 0.01 else { continue }
            var w = Path()
            let x0 = o.x + CGFloat(i) * 5 - 2
            w.move(to: CGPoint(x: x0, y: o.y - rise))
            w.addCurve(to: CGPoint(x: x0 + 2, y: o.y - rise - 16),
                       control1: CGPoint(x: x0 + 6, y: o.y - rise - 5), control2: CGPoint(x: x0 - 5, y: o.y - rise - 10))
            c.stroke(w, with: .color(p.figure.opacity(alpha)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }

    // MARK: Restaurant: a cook tossing a pan over a flame.

    private static func cook(_ c: inout GraphicsContext, _ p: Palette, _ t: Double) {
        let toss = 1.6
        let q = t.truncatingRemainder(dividingBy: toss) / toss          // 0...1 within one toss
        let lift = hump(q, 0.0, 0.55)                                    // the pan rises and settles
        let tilt = -0.20 * hump(q, 0.02, 0.5)

        figure(&c, p, x: 62, hat: true, lean: CGFloat(lift) * 2)
        // The far arm rests on the counter.
        arm(&c, p, from: CGPoint(x: 52, y: 72), to: CGPoint(x: 44, y: 106), elbowOut: 4)

        // The stove, on the counter.
        let stove = CGRect(x: 100, y: counterY - 6, width: 70, height: 6)
        c.fill(Path(roundedRect: stove, cornerRadius: 2), with: .color(p.prop))
        c.fill(Path(roundedRect: CGRect(x: 104, y: counterY - 9, width: 62, height: 3), cornerRadius: 1.5), with: .color(p.propShade))

        // The flame licks up as the pan lifts off it.
        let flame = hump(q, 0.06, 0.6)
        if flame > 0.01 {
            let fh = 8 + 16 * flame
            var f = Path()
            let fx: CGFloat = 136, fy = counterY - 9
            f.move(to: CGPoint(x: fx - 9, y: fy))
            f.addQuadCurve(to: CGPoint(x: fx, y: fy - fh), control: CGPoint(x: fx - 8, y: fy - fh * 0.6))
            f.addQuadCurve(to: CGPoint(x: fx + 9, y: fy), control: CGPoint(x: fx + 8, y: fy - fh * 0.6))
            f.closeSubpath()
            c.fill(f, with: .color(p.accent.opacity(0.85)))
            var core = Path()
            core.move(to: CGPoint(x: fx - 4, y: fy))
            core.addQuadCurve(to: CGPoint(x: fx, y: fy - fh * 0.55), control: CGPoint(x: fx - 4, y: fy - fh * 0.35))
            core.addQuadCurve(to: CGPoint(x: fx + 4, y: fy), control: CGPoint(x: fx + 4, y: fy - fh * 0.35))
            core.closeSubpath()
            c.fill(core, with: .color(Color(uiColor: UIColor(hex: 0xFFC56B)).opacity(0.9)))
        } else {
            c.fill(Path(roundedRect: CGRect(x: 128, y: counterY - 12, width: 16, height: 3), cornerRadius: 1.5), with: .color(p.accent.opacity(0.6)))
        }

        // The pan: pivots at the hand, lifts and tips forward to throw.
        let hand = CGPoint(x: 104, y: 94 - CGFloat(lift) * 10)
        var pan = c
        pan.translateBy(x: hand.x, y: hand.y)
        pan.rotate(by: .radians(tilt))
        pan.stroke(Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: 18, y: 0)) }, with: .color(p.propShade), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        var bowl = Path()
        bowl.move(to: CGPoint(x: 16, y: -3))
        bowl.addLine(to: CGPoint(x: 52, y: -3))
        bowl.addQuadCurve(to: CGPoint(x: 46, y: 5), control: CGPoint(x: 52, y: 5))
        bowl.addLine(to: CGPoint(x: 22, y: 5))
        bowl.addQuadCurve(to: CGPoint(x: 16, y: -3), control: CGPoint(x: 16, y: 5))
        pan.fill(bowl, with: .color(p.prop))
        pan.fill(Path(CGRect(x: 18, y: -3.5, width: 32, height: 1.5)), with: .color(p.figure.opacity(0.35)))

        // Three pieces arc up out of the pan and land back in it.
        let pieces: [(dx: CGFloat, up: CGFloat, size: CGFloat, delay: Double, tone: Int)] = [
            (30, 26, 4.5, 0.0, 0), (38, 34, 3.5, 0.04, 1), (24, 20, 3.8, 0.08, 2),
        ]
        for piece in pieces {
            let a = 0.16 + piece.delay, b = 0.72 + piece.delay
            let k = (q - a) / (b - a)
            guard k > 0, k < 1 else { continue }
            let h = 4 * k * (1 - k)                                    // a parabola: up and down under gravity
            let px = hand.x + piece.dx + CGFloat(sin(.pi * k)) * 4
            let py = hand.y - 6 - piece.up * CGFloat(h)
            let col: Color = piece.tone == 0 ? p.accent : (piece.tone == 1 ? Color(uiColor: UIColor(hex: 0x8FAF5A)) : p.figure.opacity(0.85))
            c.fill(Path(roundedRect: CGRect(x: px - piece.size / 2, y: py - piece.size / 2, width: piece.size, height: piece.size * 0.8),
                        cornerRadius: piece.size * 0.35), with: .color(col))
        }

        // The near arm holds the pan.
        arm(&c, p, from: CGPoint(x: 72, y: 72), to: hand, elbowOut: 8)
        counter(&c, p)
        steam(&c, p, at: CGPoint(x: 140, y: 84 - CGFloat(lift) * 8), t: t, period: 2.4, height: 26)
    }

    // MARK: Café: a barista pulling a shot.

    private static func barista(_ c: inout GraphicsContext, _ p: Palette, _ t: Double) {
        let brew = ramp(t, 0.6, 3.0)              // the cup fills
        let stream = t > 0.5 && t < 3.1
        let puff = hump(t, 3.2, 4.2)              // the steam wand
        let slide = ramp(t, 4.3, 5.3)             // the cup slides forward
        let fade = 1 - ramp(t, 5.55, 5.95) + ramp(t, 0.0, 0.35) - 1 // fades out at the end, back in at the start
        let cupAlpha = min(1, max(0, t < 0.35 ? ramp(t, 0, 0.35) : 1 - ramp(t, 5.55, 5.95)))
        _ = fade

        figure(&c, p, x: 52)
        // The machine.
        let body = CGRect(x: 112, y: 50, width: 64, height: counterY - 50)
        c.fill(Path(roundedRect: body, cornerRadius: 6), with: .color(p.prop))
        c.fill(Path(roundedRect: CGRect(x: 112, y: 50, width: 64, height: 8), cornerRadius: 4), with: .color(p.propShade))
        c.fill(Path(roundedRect: CGRect(x: 120, y: 98, width: 48, height: 4), cornerRadius: 2), with: .color(p.propShade))
        // The group head and portafilter.
        c.fill(Path(roundedRect: CGRect(x: 122, y: 66, width: 16, height: 8), cornerRadius: 2), with: .color(p.propShade))
        c.fill(Path(roundedRect: CGRect(x: 104, y: 73, width: 26, height: 4), cornerRadius: 2), with: .color(p.figureShade))
        // A dial with the honey accent.
        c.fill(Path(ellipseIn: CGRect(x: 152, y: 62, width: 12, height: 12)), with: .color(p.accent.opacity(0.9)))

        // The cup: under the spout, then pushed forward along the counter.
        let cx = 130 - CGFloat(slide) * 46
        let cupTop: CGFloat = 89
        if cupAlpha > 0.01 {
            var cup = Path()
            cup.move(to: CGPoint(x: cx - 7, y: cupTop))
            cup.addLine(to: CGPoint(x: cx + 7, y: cupTop))
            cup.addQuadCurve(to: CGPoint(x: cx + 4, y: counterY - 1), control: CGPoint(x: cx + 7, y: counterY - 2))
            cup.addLine(to: CGPoint(x: cx - 4, y: counterY - 1))
            cup.addQuadCurve(to: CGPoint(x: cx - 7, y: cupTop), control: CGPoint(x: cx - 7, y: counterY - 2))
            c.fill(cup, with: .color(p.figure.opacity(cupAlpha)))
            c.stroke(Path(ellipseIn: CGRect(x: cx + 6, y: cupTop + 4, width: 6, height: 8)), with: .color(p.figure.opacity(cupAlpha)), lineWidth: 1.8)
            // The crema line rises as it fills.
            let level = cupTop + 2 + CGFloat(1 - brew) * 14
            if brew > 0.02 {
                c.fill(Path(roundedRect: CGRect(x: cx - 5.5, y: level, width: 11, height: max(1.5, counterY - 3 - level)), cornerRadius: 2),
                       with: .color(Color(uiColor: UIColor(hex: 0x6B3A22)).opacity(cupAlpha)))
                c.fill(Path(CGRect(x: cx - 5.5, y: level, width: 11, height: 1.4)), with: .color(p.accent.opacity(0.9 * cupAlpha)))
            }
        }
        // The thin stream of espresso.
        if stream {
            let a = min(ramp(t, 0.5, 0.75), 1 - ramp(t, 2.85, 3.1))
            var s = Path()
            s.move(to: CGPoint(x: 130, y: 77)); s.addLine(to: CGPoint(x: 130, y: cupTop + 2 + CGFloat(1 - brew) * 14))
            c.stroke(s, with: .color(Color(uiColor: UIColor(hex: 0x8A4A28)).opacity(a)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        // The steam wand, with a puff.
        var wand = Path()
        wand.move(to: CGPoint(x: 170, y: 70)); wand.addLine(to: CGPoint(x: 182, y: 92))
        c.stroke(wand, with: .color(p.propShade), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        if puff > 0.01 {
            for i in 0..<3 {
                let r = 3 + 7 * puff * (0.6 + 0.2 * Double(i))
                let o = CGPoint(x: 184 + CGFloat(i) * 4, y: 92 - CGFloat(puff) * (6 + CGFloat(i) * 6))
                c.fill(Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)), with: .color(p.figure.opacity(0.22 * puff)))
            }
        }

        // Arms: one on the portafilter while it brews, then guiding the cup forward.
        arm(&c, p, from: CGPoint(x: 42, y: 72), to: CGPoint(x: 38, y: 106), elbowOut: 4)
        let onHandle = CGPoint(x: 104, y: 75)
        let onCup = CGPoint(x: cx - 9, y: 100)
        let reach = ramp(t, 3.7, 4.3) * (1 - ramp(t, 5.3, 5.9))
        let hand = CGPoint(x: onHandle.x + (onCup.x - onHandle.x) * reach, y: onHandle.y + (onCup.y - onHandle.y) * reach)
        arm(&c, p, from: CGPoint(x: 62, y: 72), to: hand, elbowOut: 8)
        counter(&c, p)
        if brew > 0.3, cupAlpha > 0.2 {
            steam(&c, p, at: CGPoint(x: cx - 2, y: cupTop - 2), t: t, period: 3.0, height: 18, strength: min(1, brew) * cupAlpha)
        }
    }

    // MARK: Bar: a bartender shaking and straining into a coupe.

    private static func bartender(_ c: inout GraphicsContext, _ p: Palette, _ t: Double) {
        let shaking = 1 - ramp(t, 2.3, 2.7)
        let toPour = ramp(t, 2.5, 3.2) * (1 - ramp(t, 4.4, 5.2))
        let back = ramp(t, 4.4, 5.2)
        _ = back
        // The shake: a weighty up-and-down at shoulder height.
        let shake = CGFloat(sin(t * 2 * .pi * 2.2)) * 5 * CGFloat(shaking)
        let rest = CGPoint(x: 96, y: 52 + shake)
        let pour = CGPoint(x: 132, y: 70)
        let at = CGPoint(x: rest.x + (pour.x - rest.x) * toPour, y: rest.y + (pour.y - rest.y) * toPour)
        let tip = -2.0 * toPour                     // tips over the glass to strain

        figure(&c, p, x: 72)

        // The coupe on the counter.
        let gx: CGFloat = 150, rim: CGFloat = 88
        var bowl = Path()
        bowl.move(to: CGPoint(x: gx - 13, y: rim))
        bowl.addQuadCurve(to: CGPoint(x: gx + 13, y: rim), control: CGPoint(x: gx, y: rim + 18))
        c.stroke(bowl, with: .color(p.figure.opacity(0.9)), lineWidth: 1.6)
        var stem = Path()
        stem.move(to: CGPoint(x: gx, y: rim + 9)); stem.addLine(to: CGPoint(x: gx, y: counterY - 1))
        stem.move(to: CGPoint(x: gx - 8, y: counterY - 0.8)); stem.addLine(to: CGPoint(x: gx + 8, y: counterY - 0.8))
        c.stroke(stem, with: .color(p.figure.opacity(0.9)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        // The drink fills, then empties away at the end of the loop.
        let fill = ramp(t, 3.3, 4.4) * (1 - ramp(t, 5.15, 5.55))
        if fill > 0.01 {
            let depth = 7 * CGFloat(fill)
            var d = Path()
            let top = rim + 9 - depth
            let half = 12 * sqrt(max(0.05, Double(depth) / 9))
            d.move(to: CGPoint(x: gx - CGFloat(half), y: top))
            d.addLine(to: CGPoint(x: gx + CGFloat(half), y: top))
            d.addQuadCurve(to: CGPoint(x: gx - CGFloat(half), y: top), control: CGPoint(x: gx, y: rim + 15))
            c.fill(d, with: .color(p.accent.opacity(0.85)))
        }
        // The citrus twist drops in.
        let drop = ramp(t, 4.45, 4.85)
        let twistGone = ramp(t, 5.15, 5.55)
        if drop > 0, twistGone < 1 {
            let y = 40 + (rim + 3 - 40) * CGFloat(drop)
            var tw = Path()
            tw.move(to: CGPoint(x: gx + 4, y: y))
            tw.addCurve(to: CGPoint(x: gx + 10, y: y + 2), control1: CGPoint(x: gx + 7, y: y - 4), control2: CGPoint(x: gx + 11, y: y - 2))
            c.stroke(tw, with: .color(Color(uiColor: UIColor(hex: 0xF2B33D)).opacity(1 - twistGone)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        // One glint on the glass.
        let glint = hump(t, 4.85, 5.3)
        if glint > 0.01 {
            let o = CGPoint(x: gx - 8, y: rim + 3)
            let r = 4 * CGFloat(glint)
            var g = Path()
            g.move(to: CGPoint(x: o.x - r, y: o.y)); g.addLine(to: CGPoint(x: o.x + r, y: o.y))
            g.move(to: CGPoint(x: o.x, y: o.y - r)); g.addLine(to: CGPoint(x: o.x, y: o.y + r))
            c.stroke(g, with: .color(Color.white.opacity(0.9 * glint)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }

        // The shaker: two hands on it, tipping over the glass to strain.
        var sh = c
        sh.translateBy(x: at.x, y: at.y)
        sh.rotate(by: .radians(tip * 0.75))
        var tin = Path()
        tin.move(to: CGPoint(x: -6, y: -16)); tin.addLine(to: CGPoint(x: 6, y: -16))
        tin.addLine(to: CGPoint(x: 8, y: 14)); tin.addLine(to: CGPoint(x: -8, y: 14)); tin.closeSubpath()
        sh.fill(tin, with: .color(p.figureShade))
        sh.fill(Path(roundedRect: CGRect(x: -5, y: -22, width: 10, height: 7), cornerRadius: 2), with: .color(p.prop))
        sh.fill(Path(CGRect(x: -7, y: -2, width: 15, height: 2)), with: .color(p.figure.opacity(0.3)))
        // The strain: a thin stream from the lip to the glass.
        if t > 3.2, t < 4.45 {
            let a = min(ramp(t, 3.2, 3.45), 1 - ramp(t, 4.2, 4.45))
            var s = Path()
            let lip = CGPoint(x: at.x + 17, y: at.y + 6)
            s.move(to: lip)
            s.addQuadCurve(to: CGPoint(x: gx - 2, y: rim + 6), control: CGPoint(x: lip.x + 6, y: lip.y + 4))
            c.stroke(s, with: .color(p.accent.opacity(0.85 * a)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        arm(&c, p, from: CGPoint(x: 62, y: 72), to: CGPoint(x: at.x - 4, y: at.y + 8), elbowOut: 10)
        arm(&c, p, from: CGPoint(x: 82, y: 72), to: CGPoint(x: at.x + 3, y: at.y - 10), elbowOut: 6)
        counter(&c, p)
    }
}

#if DEBUG
/// Screenshots: -kindScenes shows the three scenes at hero size, then a list of thumbnails.
struct KindScenesPreview: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(Experience.allCases, id: \.self) { k in
                    PlaceholderScene(kind: k).frame(height: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                ForEach(Experience.allCases, id: \.self) { k in
                    HStack(spacing: 12) {
                        PlaceholderScene(kind: k).frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k == .restaurant ? "Kiln" : k == .coffee ? "Nylon Coffee" : "Jigger & Pony").font(Typo.headline).foregroundStyle(Theme.ink)
                            Text(k.single).font(Typo.secondary).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .padding(16).padding(.top, 40)
        }
        .background(Theme.ground.ignoresSafeArea())
    }
}
#endif
