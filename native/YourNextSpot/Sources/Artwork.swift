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

extension Experience {
    @ViewBuilder func glyph(color: Color? = nil, paper: Color = Theme.card) -> some View {
        switch self {
        case .restaurant: PlateGlyph(color: color ?? self.color, paper: paper)
        case .coffee: CupGlyph(color: color ?? self.color, paper: paper)
        case .bar: GlassGlyph(color: color ?? self.color, paper: paper)
        }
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
                    .shadow(color: .black.opacity(0.08), radius: s * 0.06, y: s * 0.03)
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
        .animation(.snappy, value: value)
    }
}

extension Rating {
    var plateValue: Double { Double(rawValue - 1) }
}

// MARK: - Logo concepts (to choose from)

struct LogoBoardView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Logo concepts").font(Typo.display(34)).foregroundStyle(Theme.ink)
                LogoConcept(letter: "A", name: "Table for one",
                            note: "The three things you order, seen from above, laid out like a table. Every icon in the app grows from these.") {
                    TableMark(paper: Theme.primary, ink: Color(uiColor: UIColor(hex: 0xFFF5EA)))
                } wordmark: {
                    HStack(spacing: 10) {
                        TableMark(paper: Theme.ground, ink: Theme.primary).frame(width: 44, height: 44)
                        Text("yournextspot").font(Typo.display(28)).foregroundStyle(Theme.ink)
                    }
                }
                LogoConcept(letter: "B", name: "The spot",
                            note: "A map pin whose head is a plate from above. Swaps to a cup or a glass for coffee and bars.") {
                    PinMark(fill: Color(uiColor: UIColor(hex: 0xFFF5EA)), inner: Theme.primary)
                } wordmark: {
                    HStack(spacing: 14) {
                        ForEach(Experience.allCases) { e in
                            PinMark(fill: e.color, inner: Theme.ground, experience: e).frame(width: 40, height: 52)
                        }
                        Text("nextspot").font(Typo.display(28)).foregroundStyle(Theme.ink)
                    }
                }
                LogoConcept(letter: "C", name: "The o is a plate",
                            note: "Wordmark first. The o in spot is a plate, a cup or a glass depending on where you are in the app.") {
                    PlateGlyph(color: Color(uiColor: UIColor(hex: 0xFFF5EA)), paper: Theme.primary).padding(20)
                } wordmark: {
                    HStack(alignment: .lastTextBaseline, spacing: 0) {
                        Text("sp").font(Typo.display(40))
                        PlateGlyph(color: Theme.primary, paper: Theme.ground).frame(width: 30, height: 30).padding(.horizontal, 1).offset(y: -1)
                        Text("t").font(Typo.display(40))
                        Spacer().frame(width: 18)
                        CupGlyph(color: Theme.coffee, paper: Theme.ground).frame(width: 26, height: 26)
                        Spacer().frame(width: 8)
                        GlassGlyph(color: Theme.bar, paper: Theme.ground).frame(width: 26, height: 26)
                    }
                    .foregroundStyle(Theme.ink)
                }
            }
            .padding(16)
        }
        .background(Theme.ground.ignoresSafeArea())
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
                    Text(note).font(.system(size: 15)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
