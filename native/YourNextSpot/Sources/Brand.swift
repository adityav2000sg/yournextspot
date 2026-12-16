import SwiftUI
import CoreText

// MARK: - Fonts (bundled, open licence; registered at launch)

enum BrandFonts {
    static func register() {
        for name in ["BricolageDisplay-SemiBold", "FrauncesDisplay-SemiBold", "UnboundedDisplay-SemiBold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

// MARK: - Identity directions (for choosing; one will become the brand)

struct BrandDirection: Identifiable {
    let id: String
    let name: String
    let font: String          // display face, for names and big numbers
    let primary: Color        // the colour people remember
    let partner: Color        // second brand colour
    let ink: Color
    let paper: Color
    let onPrimary: Color
    let mark: Mark
    let tagline: String
    let story: String

    enum Mark { case bite, sparkle, pin }

    func display(_ size: CGFloat) -> Font { .custom(font, fixedSize: size) }

    static let all: [BrandDirection] = [
        BrandDirection(id: "chilli", name: "Chilli", font: "BricolageDisplay-SemiBold",
                       primary: Color(uiColor: UIColor(hex: 0xC21E2B)), partner: Color(uiColor: UIColor(hex: 0xF6D5D1)),
                       ink: Color(uiColor: UIColor(hex: 0x1E1A16)), paper: Color(uiColor: UIColor(hex: 0xFFF5EA)),
                       onPrimary: .white, mark: .bite,
                       tagline: "Every spot, logged.",
                       story: "Hot, hungry and loud. A plate with a bite out of it is the mark. Chunky grotesque type."),
        BrandDirection(id: "butter", name: "Butter", font: "FrauncesDisplay-SemiBold",
                       primary: Color(uiColor: UIColor(hex: 0x16233F)), partner: Color(uiColor: UIColor(hex: 0xFFD34D)),
                       ink: Color(uiColor: UIColor(hex: 0x16233F)), paper: Color(uiColor: UIColor(hex: 0xFBF6EA)),
                       onPrimary: Color(uiColor: UIColor(hex: 0xFFD34D)), mark: .sparkle,
                       tagline: "Remember the good ones.",
                       story: "Ink and butter, like a good menu. Soft serif with personality. A little sparkle marks your spots."),
        BrandDirection(id: "grape", name: "Grape", font: "UnboundedDisplay-SemiBold",
                       primary: Color(uiColor: UIColor(hex: 0x5B3BFF)), partner: Color(uiColor: UIColor(hex: 0xFFB199)),
                       ink: Color(uiColor: UIColor(hex: 0x121016)), paper: Color(uiColor: UIColor(hex: 0xF5F3FF)),
                       onPrimary: .white, mark: .pin,
                       tagline: "Where to next?",
                       story: "Electric and social, built for sharing. Wide rounded type. The mark is a pin that doubles as a speech bubble."),
    ]
}

// MARK: - Marks

struct BrandMark: View {
    let direction: BrandDirection
    var size: CGFloat = 40
    var color: Color? = nil
    var cutout: Color? = nil
    var body: some View {
        let c = color ?? direction.primary
        switch direction.mark {
        case .bite:
            Circle().fill(c)
                .overlay(alignment: .topTrailing) {
                    ZStack {
                        Circle().frame(width: size * 0.34).offset(x: size * 0.02, y: size * 0.12)
                        Circle().frame(width: size * 0.34).offset(x: -size * 0.12, y: -size * 0.03)
                    }
                    .foregroundStyle(cutout ?? direction.paper)
                }
                .frame(width: size, height: size)
        case .sparkle:
            SparkleShape().fill(c).frame(width: size, height: size)
        case .pin:
            PinBubble().fill(c).frame(width: size * 0.86, height: size)
                .overlay(Circle().fill(cutout ?? direction.paper).frame(width: size * 0.3).offset(y: -size * 0.1))
        }
    }
}

struct SparkleShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2, k = R * 0.18
        p.move(to: CGPoint(x: c.x, y: c.y - R))
        p.addQuadCurve(to: CGPoint(x: c.x + R, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + R), control: CGPoint(x: c.x + k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x - R, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - R), control: CGPoint(x: c.x - k, y: c.y - k))
        return p
    }
}

/// A rounded pin whose tail sits bottom-left, so it also reads as a speech bubble.
struct PinBubble: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, body = CGRect(x: r.minX, y: r.minY, width: w, height: r.height * 0.84)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: w * 0.42, height: w * 0.42), style: .continuous)
        p.move(to: CGPoint(x: r.minX + w * 0.18, y: body.maxY - w * 0.2))
        p.addLine(to: CGPoint(x: r.minX + w * 0.12, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + w * 0.5, y: body.maxY - 1))
        p.closeSubpath()
        return p
    }
}

// MARK: - Rating: five playful steps

enum Rating: Int, CaseIterable, Identifiable, Codable {
    case never = 1, meh, solid, goBack, obsessed
    var id: Int { rawValue }
    var word: String {
        switch self {
        case .never: String(localized: "Never again")
        case .meh: String(localized: "Meh")
        case .solid: String(localized: "Solid")
        case .goBack: String(localized: "Would go back")
        case .obsessed: String(localized: "Obsessed")
        }
    }
    /// The verdict in an exported file: the same word in every language, so a file reads back anywhere.
    var exported: String {
        switch self { case .never: "Never again"; case .meh: "Meh"; case .solid: "Solid"; case .goBack: "Would go back"; case .obsessed: "Obsessed" }
    }
    var short: String {
        switch self {
        case .never: String(localized: "Never")
        case .meh: String(localized: "Meh")
        case .solid: String(localized: "Solid")
        case .goBack: String(localized: "Go back")
        case .obsessed: String(localized: "Obsessed")
        }
    }
    /// The verdict's badge: one symbol each, always in a filled roundel of the verdict's colour (see RatingMark).
    var symbol: String {
        switch self {
        case .never: "xmark"
        case .meh: "minus"
        case .solid: "hand.thumbsup.fill"
        case .goBack: "arrow.uturn.backward"
        case .obsessed: "heart.fill"
        }
    }
    var line: String {
        switch self {
        case .never: String(localized: "Life's too short.")
        case .meh: String(localized: "Fine. Forgettable.")
        case .solid: String(localized: "Did the job, happily.")
        case .goBack: String(localized: "Already planning round two.")
        case .obsessed: String(localized: "Tell everyone. Or no one.")
        }
    }
    /// Map the old 1 to 10 sample scores onto the five steps.
    init(score: Double) {
        switch score {
        case 9...: self = .obsessed
        case 8..<9: self = .goBack
        case 7..<8: self = .solid
        case 5..<7: self = .meh
        default: self = .never
        }
    }
}

extension Rating {
    var color: Color {
        switch self {
        // Rising heat: no spice, a green chilli, a golden one, a hot red, a scorching deep red.
        case .never: Color(uiColor: UIColor(hex: 0x6B645C))     // no heat at all
        case .meh: Color(uiColor: UIColor(hex: 0x557D27))       // mild green chilli
        case .solid: Color(uiColor: UIColor(hex: 0x9A7412))     // medium, golden chilli
        case .goBack: Color(uiColor: UIColor(hex: 0xC8332A))    // hot red chilli
        case .obsessed: Color(uiColor: UIColor(hex: 0x8E0F1E))  // the hottest, deep scorching red
        }
    }
}

/// The rating card fills with the verdict's colour; the word is the hero.
/// Drag anywhere on the card. Snaps to five steps with a haptic tick each.
struct RatingSlider: View {
    @Binding var rating: Rating
    @State private var drag: CGFloat? = nil
    @State private var pulse = 0
    @Environment(\.accessibilityReduceMotion) private var still

    static func thump(_ r: Rating) -> SensoryFeedback? {
        if r == .obsessed { return .impact(weight: .heavy, intensity: 1) }
        let strength: Double = 0.25 + 0.17 * Double(r.rawValue - 1)
        return .impact(flexibility: .solid, intensity: strength)
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 40, thumb: CGFloat = 30
            let step = (w - thumb) / 4
            let x = drag ?? CGFloat(rating.rawValue - 1) * step
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    // The chili warms with the verdict and gives a little jump at the top.
                    ChiliWarmth(rating: rating, jump: rating == .obsessed ? pulse : 0, still: still)
                    Text("So, how was it?").scaledFont(15, .medium, cap: 1.8).opacity(0.8)
                    Spacer()
                    // The heat meter: one more flame per level.
                    HStack(spacing: 3) {
                        ForEach(1..<5, id: \.self) { i in
                            Image(systemName: "flame.fill").scaledFont(14, .semibold, cap: 1.35)
                                .opacity(rating.rawValue > i ? 1 : 0.28)
                                .scaleEffect(rating.rawValue == i + 1 ? 1.15 : 1)
                        }
                    }
                    .animation(.spring(duration: 0.3, bounce: 0.5), value: rating)
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 12)
                HStack(spacing: 12) {
                    RatingMark(rating: rating, size: 40, inverted: true)
                        .id("mark-\(rating.rawValue)")
                        .transition(.opacity)
                Text(rating.word)
                    .font(Typo.display(48))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .id(rating)
                    .transition(.push(from: .bottom))
                    .keyframeAnimator(initialValue: 1.0, trigger: pulse) { v, s in v.scaleEffect(s, anchor: .leading) } keyframes: { _ in
                        SpringKeyframe(1.06, duration: 0.1)
                        SpringKeyframe(1.0, duration: 0.3, spring: .bouncy)
                    }
                }
                Text(rating.line).scaledFont(17, cap: 1.8).opacity(0.85)
                    .id("line-\(rating.rawValue)")
                    .transition(.opacity)
                Spacer(minLength: 18)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28)).frame(height: 6)
                    Capsule().fill(.white).frame(width: x + thumb / 2, height: 6)
                    ForEach(0..<5, id: \.self) { i in
                        Circle().fill(.white).frame(width: 6, height: 6)
                            .offset(x: CGFloat(i) * step + thumb / 2 - 3)
                    }
                    Circle().fill(.white)
                        .frame(width: thumb, height: thumb)
                        .shadow(color: Ember.shadow.opacity(0.2), radius: 6, y: 2)
                        .scaleEffect(drag == nil ? 1 : 1.25)
                        .offset(x: x)
                }
                .frame(height: thumb)
                HStack { Text("Never again"); Spacer(); Text("Obsessed") }
                    .scaledFont(13, .medium, cap: 1.8).opacity(0.75).padding(.top, 8)
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [rating.color, rating.color.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(HeatShimmer(level: rating.rawValue - 1, still: still).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous)))
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let nx = min(max(v.location.x - 20 - thumb / 2, 0), w - thumb)
                        withAnimation(.interactiveSpring) { drag = nx }
                        let r = Rating(rawValue: Int((nx / step).rounded()) + 1) ?? .solid
                        if r != rating { withAnimation(.easeInOut(duration: 0.35)) { rating = r }; pulse += 1 }
                    }
                    .onEnded { _ in withAnimation(.spring(duration: 0.35, bounce: 0.3)) { drag = nil } }
            )
            // Stronger at every level: a light tick at "Never again", a solid thump at "Obsessed".
            .sensoryFeedback(trigger: rating) { _, r in Self.thump(r) }
        }
        .frame(height: 250)
        // VoiceOver can't drag the card: it's one adjustable control instead (swipe up or down for the next verdict).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verdict")
        .accessibilityValue("\(rating.word). \(rating.line)")
        .accessibilityHint("Five verdicts, from Never again to Obsessed. Swipe up or down to change it.")
        .accessibilityAdjustableAction { dir in
            let next: Rating? = switch dir {
            case .increment: Rating(rawValue: rating.rawValue + 1)
            case .decrement: Rating(rawValue: rating.rawValue - 1)
            @unknown default: nil
            }
            if let next { withAnimation(.easeInOut(duration: 0.35)) { rating = next }; pulse += 1 }
        }
    }
}

/// The chili mark on the rating card: brighter and warmer as the verdict climbs, a small jump at "Obsessed".
struct ChiliWarmth: View {
    let rating: Rating
    let jump: Int
    let still: Bool
    var body: some View {
        let lv = Double(rating.rawValue - 1)
        let glow: Double = rating.rawValue >= 4 ? 0.25 * (lv - 2) : 0
        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
            .frame(height: 18)
            .foregroundStyle(Color.white.opacity(0.55 + 0.11 * lv))
            .shadow(color: Color.orange.opacity(glow), radius: 6)
            .scaleEffect(0.9 + 0.05 * lv)
            .keyframeAnimator(initialValue: 0.0, trigger: jump) { v, y in
                v.offset(y: still ? 0 : y)
            } keyframes: { _ in
                SpringKeyframe(-7.0, duration: 0.14)
                SpringKeyframe(0.0, duration: 0.4, spring: .bouncy)
            }
            .animation(.spring(duration: 0.3), value: rating)
            .accessibilityHidden(true)
    }
}

/// Heat rising off the card: soft warm plumes drifting up and wavering, more and brighter as the rating climbs.
/// No particles; just a few blurred glows. Still (a faint static glow) with Reduce Motion.
struct HeatShimmer: View {
    let level: Int            // 0 … 4
    var still = false

    var body: some View {
        if level <= 0 {
            Color.clear
        } else if still {
            RadialGradient(colors: [.orange.opacity(0.06 * Double(level)), .clear], center: .bottom, startRadius: 4, endRadius: 260)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                Canvas { c, size in
                    let plumes = 2 + level * 2
                    for i in 0..<plumes {
                        let lv = Double(level)
                        let seed: Double = Double(i) * 1.618
                        let speed: Double = 0.10 + 0.03 * lv + 0.02 * sin(seed)
                        let phase: Double = (t * speed + seed).truncatingRemainder(dividingBy: 1)
                        let across: Double = (seed * 0.37).truncatingRemainder(dividingBy: 1)
                        let sway: Double = sin(t * 1.7 + seed * 3) * 10
                        let x: Double = Double(size.width) * (0.08 + 0.84 * across) + sway
                        let y: Double = Double(size.height) * (1.1 - phase * 1.3)
                        let w: Double = 60 + 26 * lv
                        let h: Double = w * 1.6
                        let fade: Double = sin(phase * .pi)
                        let rect = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                        let glow = Color(red: 1, green: 0.62, blue: 0.3).opacity(0.05 * lv * fade)
                        c.fill(Path(ellipseIn: rect), with: .color(glow))
                    }
                }
                .blur(radius: 18)
                // A gentle waver, like air over a grill.
                .offset(x: sin(t * 3.1) * Double(level) * 0.6)
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

/// Beli-style placing: a few "better or worse?" taps binary-search the spot into your own ranking.
struct RankCompare: View {
    let place: Place
    /// Position in your ranking, from 0 (best). Nil until placed.
    @Binding var rank: Int?
    @EnvironmentObject var store: Store
    @State private var lo = 0
    @State private var hi: Int? = nil

    private var rivals: [Place] { store.ranked(place.experience).filter { !Outlet.same($0, place) } }
    /// Who to ask about: a tea, dessert or bakery spot is compared with its own sort (as soon as you have one),
    /// not with espresso bars; a coffee shop only with coffee shops. Everyone else against the whole list.
    private func pool(_ rivals: [Place]) -> [Place] {
        guard place.experience == .coffee else { return rivals }
        let mine = KindHints.cafeKind(place.name)
        let alike = rivals.filter { (KindHints.cafeKind($0.name) == .coffee) == (mine == .coffee) }
        return alike.isEmpty ? rivals : alike
    }
    private var yourFirst: String {
        switch place.experience {
        case .restaurant: String(localized: "your first restaurant")
        case .coffee: String(localized: "your first café")
        case .bar: String(localized: "your first bar")
        }
    }
    private func ofYour(_ n: Int) -> String {
        switch place.experience {
        case .restaurant: String(localized: "of your \(n) restaurants")
        case .coffee: String(localized: "of your \(n) cafés")
        case .bar: String(localized: "of your \(n) bars")
        }
    }
    private var straightIn: String {
        switch place.experience {
        case .restaurant: String(localized: "Your first restaurant. Straight in at #1.")
        case .coffee: String(localized: "Your first café. Straight in at #1.")
        case .bar: String(localized: "Your first bar. Straight in at #1.")
        }
    }
    /// A place in the pool back to a position in the whole ranking.
    private func fullIndex(_ i: Int, pool: [Place], rivals: [Place]) -> Int {
        if i < pool.count { return rivals.firstIndex { $0.id == pool[i].id } ?? i }
        return (pool.last.flatMap { last in rivals.firstIndex { $0.id == last.id } }).map { $0 + 1 } ?? rivals.count
    }

    var body: some View {
        let rivals = self.rivals
        VStack(alignment: .leading, spacing: 12) {
            if let rank {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("#\(rank + 1)").font(Typo.display(44)).foregroundStyle(Theme.primaryText)
                    Text(rivals.isEmpty ? yourFirst : ofYour(rivals.count + 1)).font(Typo.body).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rivals.isEmpty ? "Number 1, \(yourFirst)" : "Number \(rank + 1) \(ofYour(rivals.count + 1))")
                if !rivals.isEmpty {
                    Button("Redo the ranking") { withAnimation(Weight.settle) { self.rank = nil; lo = 0; hi = nil } }
                        .font(Typo.secondary).foregroundStyle(Theme.primaryText)
                }
            } else if rivals.isEmpty {
                Text(straightIn).font(Typo.display(22))
                    .onAppear { rank = 0 }
            } else {
                let pool = self.pool(rivals)
                let h = hi ?? pool.count
                let rival = pool[min((lo + h) / 2, pool.count - 1)]
                Text("Better or worse than \(rival.name)?").font(Typo.display(22)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    CompareButton(title: String(localized: "Better")) { answer(better: true, pool: pool, rivals: rivals) }
                        .accessibilityLabel("Better than \(rival.name)")
                    CompareButton(title: String(localized: "Worse")) { answer(better: false, pool: pool, rivals: rivals) }
                        .accessibilityLabel("Worse than \(rival.name)")
                }
                // The first time only: what the taps are for.
                FirstUseHint("rank", String(localized: "Better or worse, a few times. That's how Chili works out where it sits against your others."))
            }
        }
        .animation(Weight.settle, value: lo)
        .animation(Weight.settle, value: hi)
        .animation(Weight.settle, value: rank)
    }

    private func answer(better: Bool, pool: [Place], rivals: [Place]) {
        let total = pool.count
        let h = hi ?? total
        let mid = (lo + h) / 2
        if better { hi = mid } else { lo = mid + 1; hi = h }
        if lo >= (hi ?? total) {
            rank = fullIndex(lo, pool: pool, rivals: rivals)
            Haptics.ranked()
        }
    }
}

struct CompareButton: View {
    let title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(Typo.display(22)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 64)
                .emberSurface(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.ink.opacity(0.08)))
        }
        .buttonStyle(.pressable)
    }
}
