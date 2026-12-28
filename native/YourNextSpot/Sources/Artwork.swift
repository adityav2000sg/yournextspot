import SwiftUI

// MARK: - Top-down glyphs: a plate, a cup and a glass, all seen from above.
// Flat vector, our own, no emoji. Nothing is ever rotated for effect.

struct PlateGlyph: View {
    var color: Color = Theme.primary
    var paper: Color = Theme.card
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(paper)
                Circle().strokeBorder(color, lineWidth: s * 0.075)
                Circle().strokeBorder(color.opacity(0.35), lineWidth: s * 0.03).padding(s * 0.17)
                // Knife and fork resting on the plate, so it never reads as a plain ring
                HStack(spacing: s * 0.1) {
                    VStack(spacing: s * 0.02) {
                        HStack(spacing: s * 0.025) {
                            ForEach(0..<3, id: \.self) { _ in Capsule().fill(color).frame(width: s * 0.03, height: s * 0.14) }
                        }
                        Capsule().fill(color).frame(width: s * 0.06, height: s * 0.3)
                    }
                    Capsule().fill(color).frame(width: s * 0.07, height: s * 0.46)
                }
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct CupGlyph: View {
    var color: Color = Theme.coffee
    var paper: Color = Theme.card
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().strokeBorder(color.opacity(0.4), lineWidth: s * 0.04)          // saucer
                Capsule().fill(color).frame(width: s * 0.24, height: s * 0.11).offset(x: s * 0.33) // handle
                Circle().fill(color).frame(width: s * 0.62)                            // cup
                Circle().fill(paper).frame(width: s * 0.22)                            // the crema dot
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct GlassGlyph: View {
    var color: Color = Theme.bar
    var paper: Color = Theme.card
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(paper)
                Circle().strokeBorder(color, lineWidth: s * 0.07)                      // coupe rim
                Circle().fill(color.opacity(0.3)).padding(s * 0.16)                   // the drink
                // A citrus wheel hooked on the rim
                ZStack {
                    Circle().fill(paper)
                    Circle().strokeBorder(color, lineWidth: s * 0.045)
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(color).frame(width: s * 0.025, height: s * 0.2)
                            .rotationEffect(.degrees(Double(i) * 60))
                    }
                }
                .frame(width: s * 0.38, height: s * 0.38)
                .offset(x: s * 0.27, y: -s * 0.27)
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The category mark: cutlery, a cup or a martini, drawn in one fine line. The filled drawing (Phosphor, MIT licence) is only
/// for the smallest badges, where a fine line would vanish.
struct ExperienceIcon: View {
    let experience: Experience
    var color: Color
    var solid = false
    var body: some View {
        Image("\(solid ? "exp" : "kind")-\(experience.rawValue)")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

extension Experience {
    /// `paper` is kept for older call sites; the icon is a single solid shape.
    func glyph(color: Color? = nil, paper: Color = Theme.card) -> some View {
        ExperienceIcon(experience: self, color: color ?? self.color)
    }
}

// MARK: - Rating artwork: how much you left on the plate

/// A pie wedge from 12 o'clock, clockwise.
struct Wedge: Shape {
    var fraction: Double
    var animatableData: Double { get { fraction } set { fraction = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard fraction > 0.001 else { return p }
        let c = CGPoint(x: r.midX, y: r.midY), rad = min(r.width, r.height) / 2
        p.move(to: c)
        p.addArc(center: c, radius: rad, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The plate tells the rating: barely touched means never again, licked clean means obsessed.
struct RatingPlate: View {
    /// 0 = never again … 4 = obsessed. Continuous, so the slider animates it.
    var value: Double
    var color: Color = Theme.primary
    var paper: Color = Theme.card

    private var left: Double {           // how much food is still on the plate
        let t = min(max(value / 4, 0), 1)
        return 0.92 * (1 - t)
    }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(paper)
                    .shadow(color: Ember.shadow.opacity(0.08), radius: s * 0.06, y: s * 0.03)
                Circle().strokeBorder(Theme.ink.opacity(0.08), lineWidth: max(1, s * 0.012))
                Circle().strokeBorder(Theme.ink.opacity(0.06), lineWidth: max(1, s * 0.01)).padding(s * 0.12)
                Wedge(fraction: left).fill(color).padding(s * 0.2)
                // Crumbs when it's nearly gone
                if value > 2.4 && value < 3.8 {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(color.opacity(0.7))
                            .frame(width: s * 0.045)
                            .offset(x: s * [0.12, -0.15, 0.04][i], y: s * [0.15, 0.1, 0.2][i])
                    }
                }
                // A clean shine when obsessed
                if value >= 3.8 {
                    Circle().trim(from: 0.58, to: 0.72)
                        .stroke(color, style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
                        .padding(s * 0.24)
                    Circle().trim(from: 0.76, to: 0.8)
                        .stroke(color, style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
                        .padding(s * 0.24)
                }
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(Weight.settle, value: value)
    }
}

extension Rating {
    var plateValue: Double { Double(rawValue - 1) }
}

// MARK: - Logo concepts (to choose from)

struct LogoBoardView: View {
    private let cream = Color(uiColor: UIColor(hex: 0xFFF5EA))
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Logo concepts, round 2").font(Typo.display(30)).foregroundStyle(Theme.ink)
                LogoConcept(letter: "A", name: "The hop",
                            note: "Where you've been, and where you're going next. A solid spot hops to an open one.") {
                    HopMark(color: cream)
                } wordmark: {
                    HStack(spacing: 10) {
                        HopMark(color: Theme.primary).frame(width: 52, height: 34)
                        Text("nextspot").font(Typo.display(30)).foregroundStyle(Theme.ink)
                    }
                }
                LogoConcept(letter: "B", name: "The sticker",
                            note: "A chunky scalloped badge, like a sticker you slap on a place you love. Works as a stamp, a button and an icon.") {
                    StickerMark(fill: cream, dot: Theme.primary)
                } wordmark: {
                    HStack(spacing: 10) {
                        StickerMark(fill: Theme.primary, dot: Theme.ground).frame(width: 40, height: 40)
                        Text("chili").font(Typo.display(28)).foregroundStyle(Theme.ink)
                    }
                }
                LogoConcept(letter: "C", name: "Three spots",
                            note: "Food, coffee and drinks as three overlapping spots. Abstract, but it quietly holds all three.") {
                    TrioMark(colors: [cream, cream.opacity(0.75), cream.opacity(0.5)])
                } wordmark: {
                    HStack(spacing: 10) {
                        TrioMark(colors: [Theme.restaurant, Theme.coffee, Theme.bar]).frame(width: 54, height: 40)
                        Text("chili").font(Typo.display(28)).foregroundStyle(Theme.ink)
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.ground.ignoresSafeArea())
    }
}

/// A: a solid dot, a dashed hop, an open dot.
struct HopMark: View {
    var color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let d = min(h * 0.62, w * 0.36)
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: d * 0.5, y: h - d * 0.5))
                    p.addQuadCurve(to: CGPoint(x: w - d * 0.5, y: h - d * 0.5), control: CGPoint(x: w / 2, y: -h * 0.35))
                }
                .stroke(color, style: StrokeStyle(lineWidth: max(2, d * 0.16), lineCap: .round, dash: [d * 0.01, d * 0.3]))
                Circle().fill(color).frame(width: d, height: d).position(x: d * 0.5, y: h - d * 0.5)
                Circle().strokeBorder(color, lineWidth: d * 0.2).frame(width: d, height: d).position(x: w - d * 0.5, y: h - d * 0.5)
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
    }
}

/// B: a scalloped badge with a dot.
struct StickerMark: View {
    var fill: Color
    var dot: Color
    var body: some View {
        ZStack {
            Scallop(lobes: 12, depth: 0.09).fill(fill)
            Circle().fill(dot).scaleEffect(0.34)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct Scallop: Shape {
    var lobes: Int
    var depth: Double
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        let n = 240
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 * .pi
            let rad = R * (1 - depth + depth * cos(Double(lobes) * t))
            let pt = CGPoint(x: c.x + rad * cos(t - .pi / 2), y: c.y + rad * sin(t - .pi / 2))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

/// C: three overlapping spots.
struct TrioMark: View {
    var colors: [Color]
    var body: some View {
        GeometryReader { g in
            let h = g.size.height, w = g.size.width
            let d = min(h, w / 2.1)
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(colors[i]).frame(width: d, height: d)
                        .position(x: d / 2 + CGFloat(i) * (w - d) / 2, y: h / 2)
                        .blendMode(i == 0 ? .normal : .multiply)
                }
            }
            .compositingGroup()
        }
    }
}

struct LogoConcept<Icon: View, Word: View>: View {
    let letter: String
    let name: String
    let note: String
    @ViewBuilder var icon: Icon
    @ViewBuilder var wordmark: Word
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.primary)
                    .frame(width: 96, height: 96)
                    .overlay(icon.padding(14))
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(letter). \(name)").font(Typo.display(22))
                    Text(note).scaledFont(15, cap: 1.8).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            wordmark
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// Concept A: plate, cup and glass from above, arranged like a table setting.
struct TableMark: View {
    var paper: Color
    var ink: Color
    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                PlateGlyph(color: ink, paper: paper).frame(width: s * 0.62, height: s * 0.62).offset(x: -s * 0.16, y: s * 0.14)
                CupGlyph(color: ink, paper: paper).frame(width: s * 0.4, height: s * 0.4).offset(x: s * 0.26, y: s * 0.26)
                GlassGlyph(color: ink, paper: paper).frame(width: s * 0.36, height: s * 0.36).offset(x: s * 0.22, y: -s * 0.26)
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Concept B: a pin with a plate (or cup, or glass) for a head.
struct PinMark: View {
    var fill: Color
    var inner: Color
    var experience: Experience = .restaurant
    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width, g.size.height * 0.78)
            ZStack(alignment: .top) {
                PinShape().fill(fill).frame(width: w, height: w * 1.28)
                experience.glyph(color: inner, paper: fill)
                    .frame(width: w * 0.66, height: w * 0.66)
                    .padding(.top, w * 0.17)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PinShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, c = CGPoint(x: r.midX, y: r.minY + w / 2), rad = w / 2
        p.addArc(center: c, radius: rad, startAngle: .degrees(150), endAngle: .degrees(30), clockwise: false)
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.midX + rad * 0.25, y: r.maxY - w * 0.04))
        p.addQuadCurve(to: CGPoint(x: c.x + rad * cos(.pi * 150 / 180), y: c.y + rad * sin(.pi * 150 / 180)),
                       control: CGPoint(x: r.midX - rad * 0.25, y: r.maxY - w * 0.04))
        p.closeSubpath()
        return p
    }
}
