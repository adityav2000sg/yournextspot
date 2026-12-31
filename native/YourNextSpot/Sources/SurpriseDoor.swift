import SwiftUI
import CoreHaptics

// MARK: - Surprise me's door
//
// A tall chili-red door, shut, with light under it and somebody walking past on the other side. It stays shut until the
// answer is in. Then the brass handle goes down, a line of light cracks open and the door swings in, slow to start and
// heavy, onto the spot itself. Picked by Boss on 30 December 2026, in place of the wormhole.

/// Every moment of the door, worked out from the clock, so a skip or a slow answer never makes it jump.
struct DoorMoment {
    /// From the handle going down to the door being all the way open, at its natural pace.
    static let natural = 1.5
    /// When the handle bottoms out and when the door starts to swing, at that pace.
    static let latch = 0.3, swing = 0.63

    /// Up out of the dark, 0 to 1.
    var lit = 0.0
    /// The handle, 0 up to 1 down.
    var press = 0.0
    /// The first crack of light, then the swing itself, each 0 to 1.
    var crack = 0.0, open = 0.0
    /// How far the door has turned, in radians.
    var angle = 0.0
    /// How over-bright the room still is, 1 to 0, and the light that hits you as it opens.
    var glare = 1.0, bloom = 0.0
    /// Where somebody passing by is, 0 to 1 across the door, or nil when nobody is.
    var passer: Double?
    var leftwards = true

    static func ease(_ v: Double) -> Double { let v = min(1, max(0, v)); return v * v * v * (v * (v * 6 - 15) + 10) }
    static func out(_ v: Double) -> Double { 1 - pow(1 - min(1, max(0, v)), 3) }

    init(now: Date, start: Date, exitStart: Date?, exitLength: Double) {
        let t = max(0, now.timeIntervalSince(start))
        lit = Self.ease((t - 0.1) / 0.5)
        // Somebody goes by soon after it comes up, then every couple of seconds, one way and the other.
        let round = 2.3, since = t - 0.35
        if since >= 0 {
            let n = Int(since / round), p = (since - Double(n) * round) / 0.75
            if p < 1 { passer = p; leftwards = n % 2 == 0 }
        }
        guard let exitStart else { return }
        let x = max(0, now.timeIntervalSince(exitStart)) * Self.natural / max(0.3, exitLength)
        press = Self.ease(x / Self.latch) * (1 - Self.ease((x - 0.9) / 0.3))
        crack = Self.out((x - 0.38) / 0.2)
        let v = min(1, max(0, (x - Self.swing) / (Self.natural - Self.swing)))
        open = v * v * (1.25 - 0.25 * v)
        angle = crack * 0.035 + open * 1.5
        glare = 1 - Self.ease((x - Self.swing - 0.15) / 0.7)
        bloom = exp(-pow((x - Self.swing - 0.42) / 0.17, 2)) * 0.5
    }
}

struct SurpriseDoor: View {
    let start: Date
    /// Set when the answer is in and the handle goes down.
    let exitStart: Date?
    let exitLength: Double
    /// The screen underneath at the moment you tapped, which goes dark first. Nil on Another.
    let snapshot: UIImage?
    /// The spot behind the door. Nil until it's known.
    let place: Place?
    /// The page has taken over the picture: only the door itself is left, on its way out.
    var leaving = false

    @State private var art: DoorArt?

    /// The floor in front of the door, and the frame at its right.
    private static let sill: CGFloat = 26, jamb: CGFloat = 9

    var body: some View {
        GeometryReader { g in
            let size = g.size
            let leaf = CGSize(width: max(1, size.width - Self.jamb), height: max(1, size.height - Self.sill))
            TimelineView(.animation) { tl in
                let m = DoorMoment(now: tl.date, start: start, exitStart: exitStart, exitLength: exitLength)
                ZStack(alignment: .topLeading) {
                    if !leaving {
                        ZStack {
                            Ember.night
                            if let place {
                                RoomPicture(place: place).frame(width: size.width, height: size.height)
                                    .brightness(0.35 * m.glare).saturation(1 - 0.25 * m.glare)
                                LinearGradient(colors: [Self.glow, Self.glowDeep], startPoint: .leading, endPoint: .trailing).opacity(m.glare)
                            }
                        }
                        // The page behind has the same picture: this one just goes.
                        .transition(.identity)
                    }
                    if let art { door(art, m, leaf) }
                    Canvas { ctx, s in Self.front(ctx, s, m, leaf) }
                    Canvas { ctx, s in Self.light(ctx, s, m, leaf) }.blendMode(.plusLighter)
                    Ember.night.opacity(1 - m.lit)
                    if let snapshot, tl.date.timeIntervalSince(start) < 0.35 {
                        Image(uiImage: snapshot).resizable().frame(width: size.width, height: size.height)
                            .opacity(1 - DoorMoment.ease(tl.date.timeIntervalSince(start) / 0.3))
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
            }
            .task(id: "\(Int(leaf.width))x\(Int(leaf.height))") { art = await DoorArt.drawn(leaf) }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static let glow = Ember.c(0xFFD694), glowDeep = Ember.c(0xFFB05C)

    /// The door and its handle, turning together on the hinge at the left.
    private func door(_ art: DoorArt, _ m: DoorMoment, _ leaf: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: art.leaf).resizable().frame(width: leaf.width, height: leaf.height)
            Image(uiImage: art.lever)
                .rotationEffect(.radians(-m.press * 0.42), anchor: UnitPoint(x: DoorArt.pivot.x / DoorArt.leverSize.width, y: DoorArt.pivot.y / DoorArt.leverSize.height))
                .offset(x: DoorArt.handle(leaf).x - DoorArt.pivot.x, y: DoorArt.handle(leaf).y - DoorArt.pivot.y)
            // It turns out of our light as it opens.
            Ember.c(0x0A0303).opacity(min(0.86, m.open * 1.5))
        }
        .frame(width: leaf.width, height: leaf.height, alignment: .topLeading)
        .projectionEffect(ProjectionTransform(Self.turn(m.angle, leaf)))
    }

    private static func eye(_ leaf: CGSize) -> CGPoint { CGPoint(x: (leaf.width + jamb) / 2, y: (leaf.height + sill) * 0.47) }
    private static func away(_ leaf: CGSize) -> CGFloat { 2.6 * (leaf.width + jamb) }

    /// Turned away from us about its left edge, seen from the middle of the screen.
    private static func turn(_ angle: Double, _ leaf: CGSize) -> CATransform3D {
        let e = eye(leaf)
        var lens = CATransform3DIdentity
        lens.m34 = -1 / away(leaf)
        var t = CATransform3DMakeRotation(angle, 0, 1, 0)
        t = CATransform3DConcat(t, CATransform3DMakeTranslation(-e.x, -e.y, 0))
        t = CATransform3DConcat(t, lens)
        return CATransform3DConcat(t, CATransform3DMakeTranslation(e.x, e.y, 0))
    }

    /// Where the door's far edge is on the screen: its x, top and foot.
    private static func edge(_ angle: Double, _ leaf: CGSize) -> (x: CGFloat, top: CGFloat, foot: CGFloat, near: CGFloat) {
        let e = eye(leaf), s = away(leaf) / (away(leaf) + leaf.width * sin(angle))
        return (e.x + (leaf.width * cos(angle) - e.x) * s, e.y - e.y * s, e.y + (leaf.height - e.y) * s, s)
    }

    /// The floor, the frame, the door's lit edge and whoever is passing.
    private static func front(_ ctx: GraphicsContext, _ size: CGSize, _ m: DoorMoment, _ leaf: CGSize) {
        let fy = leaf.height
        if m.open > 0 {
            let e = edge(m.angle, leaf), thick = 12 * sin(min(1.5, m.angle)) * e.near
            let r = CGRect(x: e.x - 0.5, y: e.top, width: max(0.5, thick), height: e.foot - e.top)
            ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Ember.c(0xFFCF8C), Ember.c(0xA8592A)]), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0)))
        }
        let shut = 1 - DoorMoment.ease(m.open * 2.6)
        guard shut > 0 else { return }
        var floorCtx = ctx
        floorCtx.opacity = shut
        let strip = CGRect(x: 0, y: fy, width: size.width, height: size.height - fy)
        floorCtx.fill(Path(strip), with: .linearGradient(Gradient(colors: [Ember.c(0x160C08), Ember.c(0x0C0705)]), startPoint: CGPoint(x: 0, y: fy), endPoint: CGPoint(x: 0, y: size.height)))
        floorCtx.fill(Path(strip), with: .linearGradient(Gradient(stops: [
            .init(color: Ember.c(0xFFD696), location: 0), .init(color: Ember.c(0xFFA050).opacity(0.62), location: 0.16), .init(color: Ember.c(0xA03C14).opacity(0.1), location: 1),
        ]), startPoint: CGPoint(x: 0, y: fy), endPoint: CGPoint(x: 0, y: size.height)))
        // Two feet, going by in the light under the door.
        if let p = m.passer {
            for step in [0.0, 43] {
                let along = (size.width + 60) - (size.width + 140) * p + step
                let x = m.leftwards ? along : size.width - along
                let c = CGPoint(x: x, y: fy + 8)
                floorCtx.fill(Path(strip), with: .radialGradient(Gradient(stops: [
                    .init(color: Ember.c(0x0C0503).opacity(0.96), location: 0), .init(color: Ember.c(0x0C0503).opacity(0.8), location: 0.55), .init(color: Ember.c(0x0C0503).opacity(0), location: 1),
                ]), center: c, startRadius: 0, endRadius: 37))
            }
        }
        // The frame, and the line of light in the gap.
        floorCtx.fill(Path(CGRect(x: leaf.width + 2, y: 0, width: jamb, height: size.height)), with: .color(Ember.c(0x120706)))
        if m.open < 0.06 {
            let b = 0.55 + m.crack * 0.45
            floorCtx.fill(Path(CGRect(x: leaf.width, y: 0, width: 1.8 + m.crack * 2.5, height: fy)), with: .linearGradient(Gradient(colors: [
                Ember.c(0xFFBE6E).opacity(0.25 * b), Ember.c(0xFFE2AA).opacity(b), Ember.c(0xFFC882).opacity(0.8 * b),
            ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: fy)))
        }
    }

    /// What the light does to the door, and the warm light that reaches you as it opens. Added, never painted over.
    private static func light(_ ctx: GraphicsContext, _ size: CGSize, _ m: DoorMoment, _ leaf: CGSize) {
        let fy = leaf.height, shut = 1 - DoorMoment.ease(m.open * 2.6)
        if shut > 0 {
            ctx.fill(Path(CGRect(x: 0, y: fy - 75, width: size.width, height: 75)), with: .linearGradient(Gradient(colors: [
                Ember.c(0xFF823C).opacity(0), Ember.c(0xFF823C).opacity(0.2 * shut)]), startPoint: CGPoint(x: 0, y: fy - 75), endPoint: CGPoint(x: 0, y: fy)))
            ctx.fill(Path(CGRect(x: leaf.width - 45, y: 0, width: 45, height: fy)), with: .linearGradient(Gradient(colors: [
                Ember.c(0xFF7832).opacity(0), Ember.c(0xFF9646).opacity((0.1 + 0.4 * m.crack) * shut)]), startPoint: CGPoint(x: leaf.width - 45, y: 0), endPoint: CGPoint(x: leaf.width, y: 0)))
        }
        if m.bloom > 0.01 {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [
                Ember.c(0xFFC478).opacity(m.bloom), Ember.c(0xFF7832).opacity(0)]), center: CGPoint(x: size.width * 0.62, y: size.height * 0.45), startRadius: 0, endRadius: size.height * 0.7))
        }
    }

    /// What is on screen right now, under the door (which is still invisible when this runs).
    @MainActor static func screen() -> UIImage? {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        return UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }
    }
}

/// The room behind the door, and the top of the page once you're in: the spot's real photo, or with none, its colour as
/// warm light. Never a giant icon or a street view.
struct RoomPicture: View {
    let place: Place
    @State private var photo: UIImage?
    static let size = CGSize(width: 900, height: 700)

    init(place: Place) {
        self.place = place
        _photo = State(initialValue: PlaceImages.shared.ready(place, size: Self.size, credited: true))
    }

    private var credit: String? {
        guard let c = PlaceImages.shared.credit(place) else { return nil }
        switch PlaceImages.shared.source(place, credited: true) {
        case .website?: return String(localized: "Photo from \(c.by)")
        case .wikimedia?: return String(localized: "Photo: \(c.by), \(c.licence), cropped")
        default: return nil
        }
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                KindLight(kind: place.experience)
                if let photo {
                    if let credit {
                        // Somebody else's photo: at least two thirds of it shows, with whose it is, as on the page (KindLight.swift).
                        let shape = photo.size.width / max(1, photo.size.height)
                        let tall = min(g.size.height, g.size.width * 1.5 / max(0.1, shape)), short = tall < g.size.height - 1
                        LinearGradient(colors: [place.experience.flat, place.experience.deep], startPoint: .top, endPoint: .bottom)
                        Image(uiImage: photo).resizable().scaledToFill().frame(width: g.size.width, height: tall).clipped()
                            .mask { LinearGradient(stops: [.init(color: .black, location: short ? 0.66 : 1), .init(color: short ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom) }
                            .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        Text(credit).scaledFont(11, .medium).foregroundStyle(Ember.paper.opacity(0.8)).multilineTextAlignment(.trailing)
                            .padding(20)
                            .frame(width: g.size.width, height: g.size.height, alignment: .bottomTrailing)
                    } else {
                        Image(uiImage: photo).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                    }
                }
            }
        }
        .accessibilityHidden(true)
        .task(id: place.id) {
            // The same picture the page shows, asked for as soon as the pick came in.
            guard photo == nil else { return }
            photo = await PlaceImages.shared.image(for: place, size: Self.size, open: true, credited: true)
        }
    }
}

// MARK: - The door, drawn

/// The door and its handle, drawn once for this screen: lacquer, two moulded panels, brass. Any size of screen gets its own.
struct DoorArt: Sendable {
    let leaf: UIImage
    let lever: UIImage

    static let leverSize = CGSize(width: 160, height: 70)
    /// What the lever turns on, inside its own picture.
    static let pivot = CGPoint(x: 132, y: 30)
    /// Where the handle sits on the door: at the right, between the panels.
    static func handle(_ leaf: CGSize) -> CGPoint { CGPoint(x: leaf.width - 38, y: (leaf.height + 26) * 0.515) }

    @MainActor private static var kept: (size: CGSize, art: DoorArt)?
    @MainActor static func drawn(_ size: CGSize) async -> DoorArt {
        if let kept, kept.size == size { return kept.art }
        let art = await Task.detached(priority: .userInitiated) { DoorArt(leaf: draw(size), lever: drawLever()) }.value
        kept = (size, art)
        return art
    }
    /// It's a big picture: not kept once the page has closed.
    @MainActor static func forget() { kept = nil }

    private static func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor { UIColor(hex: hex).withAlphaComponent(alpha).cgColor }
    private static func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
    }
    private static let on: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]

    private static func draw(_ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        // Sharp on a phone; a tablet's is drawn a little smaller, so it never takes tens of megabytes.
        format.scale = min(2, max(1, (5_000_000 / (size.width * size.height)).squareRoot()))
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            let c = r.cgContext, w = size.width, h = size.height, all = CGRect(origin: .zero, size: size)
            c.drawLinearGradient(gradient([(colour(0x3D0B13), 0), (colour(0x6B1420), 0.32), (colour(0x7D1826), 0.5), (colour(0x5A101B), 0.72), (colour(0x430B14), 1)]),
                                 start: .zero, end: CGPoint(x: w, y: h * 0.25), options: on)
            c.drawLinearGradient(gradient([(colour(0, 0.6), 0), (colour(0, 0.08), 0.3), (colour(0, 0.12), 0.62), (colour(0, 0.62), 1)]),
                                 start: .zero, end: CGPoint(x: 0, y: h), options: [])
            // Two panels, one over the other; on a wide screen, two of each side by side.
            let k = h / 848, left: CGFloat = 44, right: CGFloat = 82, across = w > 600 ? 2 : 1
            let each = (w - left - right - CGFloat(across - 1) * 44) / CGFloat(across)
            for i in 0..<across {
                let x = left + CGFloat(i) * (each + 44)
                panel(c, CGRect(x: x, y: 56 * k, width: each, height: 372 * k))
                panel(c, CGRect(x: x, y: 478 * k, width: each, height: 300 * k))
            }
            // The lacquer: a soft tall reflection, and a grain too fine to see but not to miss.
            c.saveGState()
            c.clip(to: all)
            c.drawLinearGradient(gradient([(colour(0xFFDCD2, 0), 0), (colour(0xFFDCD2, 0.085), 0.5), (colour(0xFFDCD2, 0), 1)]),
                                 start: CGPoint(x: w * 0.2, y: 0), end: CGPoint(x: w * 0.52, y: 0), options: [])
            if let grain {
                c.setBlendMode(.overlay)
                c.setAlpha(0.07)
                c.draw(grain, in: CGRect(x: 0, y: 0, width: 128, height: 128), byTiling: true)
            }
            c.restoreGState()
            plate(c, handle(size))
        }
    }

    /// A moulding: a shadowed step in, a lit step out, then the raised field.
    private static func panel(_ c: CGContext, _ r: CGRect) {
        for (inset, dark, lit) in [(0, 0x1F0509, 0xA83A46), (5, 0x8C2A35, 0x260609), (13, 0x2A070C, 0x7D2530)] as [(CGFloat, UInt32, UInt32)] {
            let q = r.insetBy(dx: inset, dy: inset)
            c.setLineWidth(2.4)
            c.setLineJoin(.miter)
            c.setStrokeColor(colour(dark, 0.8))
            c.addLines(between: [CGPoint(x: q.minX, y: q.maxY), CGPoint(x: q.minX, y: q.minY), CGPoint(x: q.maxX, y: q.minY)])
            c.strokePath()
            c.setStrokeColor(colour(lit, 0.8))
            c.addLines(between: [CGPoint(x: q.maxX, y: q.minY), CGPoint(x: q.maxX, y: q.maxY), CGPoint(x: q.minX, y: q.maxY)])
            c.strokePath()
        }
        let field = r.insetBy(dx: 16, dy: 16)
        c.saveGState()
        c.clip(to: field)
        c.drawLinearGradient(gradient([(colour(0xFFBEB4, 0.1), 0), (colour(0xFFAAA0, 0.02), 0.35), (colour(0, 0.12), 0.62), (colour(0, 0.3), 1)]),
                             start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), options: on)
        c.restoreGState()
    }

    private static func plate(_ c: CGContext, _ at: CGPoint) {
        let r = CGRect(x: at.x - 16.5, y: at.y - 57.5, width: 33, height: 133)
        let shape = UIBezierPath(roundedRect: r, cornerRadius: 16.5).cgPath
        c.saveGState()
        c.setShadow(offset: CGSize(width: -4, height: 6), blur: 13, color: colour(0, 0.6))
        c.addPath(shape); c.setFillColor(colour(0x80571F)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        c.drawLinearGradient(gradient([(colour(0x6D4A1C), 0), (colour(0xE9C27A), 0.28), (colour(0xB98A3E), 0.46), (colour(0x80571F), 0.8), (colour(0xC79A50), 1)]),
                             start: CGPoint(x: r.minX, y: 0), end: CGPoint(x: r.maxX, y: 0), options: on)
        c.restoreGState()
        c.addPath(shape); c.setStrokeColor(colour(0xFFECBE, 0.55)); c.setLineWidth(1); c.strokePath()
        c.setFillColor(colour(0x120606))
        c.fillEllipse(in: CGRect(x: at.x - 4.5, y: at.y + 41.5, width: 9, height: 9))
        c.fill(CGRect(x: at.x - 2, y: at.y + 47, width: 4, height: 13))
    }

    private static func drawLever() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: leverSize, format: format).image { r in
            let c = r.cgContext
            c.translateBy(x: pivot.x, y: pivot.y)
            let arm = CGMutablePath()
            arm.move(to: CGPoint(x: 7, y: -11.5))
            arm.addCurve(to: CGPoint(x: -98, y: -10), control1: CGPoint(x: -30, y: -12.5), control2: CGPoint(x: -60, y: -9))
            arm.addCurve(to: CGPoint(x: -98, y: 9.5), control1: CGPoint(x: -113, y: -10), control2: CGPoint(x: -113, y: 9))
            arm.addCurve(to: CGPoint(x: 7, y: 12.5), control1: CGPoint(x: -60, y: 9), control2: CGPoint(x: -30, y: 13.5))
            arm.closeSubpath()
            c.saveGState()
            c.setShadow(offset: CGSize(width: -3, height: 10), blur: 14, color: colour(0, 0.65))
            c.addPath(arm); c.setFillColor(colour(0xA87631)); c.fillPath()
            c.restoreGState()
            c.saveGState()
            c.addPath(arm); c.clip()
            c.drawLinearGradient(gradient([(colour(0xFFF0C4), 0), (colour(0xE7BD70), 0.2), (colour(0xA87631), 0.55), (colour(0x5F3C12), 0.82), (colour(0xC4924A), 1)]),
                                 start: CGPoint(x: 0, y: -11.5), end: CGPoint(x: 0, y: 12.5), options: on)
            c.restoreGState()
            c.addEllipse(in: CGRect(x: -16, y: -16, width: 32, height: 32)); c.clip()
            c.drawRadialGradient(gradient([(colour(0xFFF3CF), 0), (colour(0xD9AB5B), 0.4), (colour(0x7A5220), 1)]),
                                 startCenter: CGPoint(x: -3.5, y: -4.5), startRadius: 1, endCenter: .zero, endRadius: 17, options: on)
        }
    }

    /// Even noise, the same every time.
    private static let grain: CGImage? = {
        let n = 128
        var s: UInt64 = 5
        let bytes = (0..<n * n).map { _ -> UInt8 in s = s * 16_807 % 2_147_483_647; return UInt8(s % 256) }
        guard let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

// MARK: - What the door feels like

/// Footsteps while it's shut, the latch as the handle bottoms out, a low build through the swing, and one hard thud when
/// it's open. Without Core Haptics, the same shape from impacts.
@MainActor
final class DoorHaptics {
    private var player: CHHapticPatternPlayer?
    private var beats: Task<Void, Never>?

    private static func tap(_ t: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: t)
    }
    private static func hum(_ t: Double, _ d: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: t, duration: d)
    }
    private func play(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) -> Bool {
        guard let e = Haptics.engine(), let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
              let p = try? e.makePlayer(with: pattern), (try? p.start(atTime: CHHapticTimeImmediate)) != nil else { return false }
        player = p
        return true
    }

    /// Somebody on the other side, for as long as the door is shut: two soft steps each time they pass.
    func waiting() {
        stop()
        beats = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled {
                if !play([Self.tap(0, 0.35, 0.1), Self.tap(0.27, 0.28, 0.1)]) { Haptics.impact(.soft, 0.35) }
                try? await Task.sleep(for: .milliseconds(2300))
            }
        }
    }

    /// The handle, then the swing, over `length` seconds.
    func opening(over length: Double) {
        stop()
        let k = length / DoorMoment.natural, latch = DoorMoment.latch * k, swing = DoorMoment.swing * k
        let build = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1), .init(relativeTime: latch + 0.1 * k, value: 1), .init(relativeTime: swing, value: 0.12), .init(relativeTime: swing + (length - swing) * 0.6, value: 0.35), .init(relativeTime: length, value: 0.8),
        ], relativeTime: 0)
        if play([Self.tap(latch, 0.9, 0.9), Self.tap(latch + 0.07, 0.45, 0.6), Self.hum(swing, max(0.1, length - swing), 0.9, 0.08)], curves: [build]) { return }
        beats = Task { @MainActor in
            try? await Task.sleep(for: .seconds(latch))
            guard !Task.isCancelled else { return }
            Haptics.impact(.rigid, 0.9)
        }
    }

    /// All the way open: one hard hit, with a short low tail so it has weight.
    func thud() {
        stop()
        if play([Self.tap(0, 1, 0.75), Self.hum(0.01, 0.14, 0.45, 0.05)]) { return }
        Haptics.impact(.heavy, 1)
    }

    func stop() {
        beats?.cancel(); beats = nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}
