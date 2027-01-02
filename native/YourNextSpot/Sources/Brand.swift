import SwiftUI
import CoreText

// MARK: - Fonts (bundled, open licence; registered at launch)

enum BrandFonts {
    static func register() { BrandFace.register() }
}

// MARK: - Marks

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
        case .never: String(localized: "You wouldn't go back.")
        case .meh: String(localized: "It was okay.")
        case .solid: String(localized: "It was good.")
        case .goBack: String(localized: "You'd go again.")
        case .obsessed: String(localized: "One of your favourites.")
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
        // A chili ripening: ash, pale straw, honey, hot red, deep red. None is green: green reads as good.
        case .never: Theme.dynamic(light: 0x6B645C, dark: 0x7B736B)     // design-ok: verdict colours are written here
        case .meh: Ember.c(0xE8CFA0)                                    // design-ok: verdict colours are written here
        case .solid: Ember.c(0xE09A2A)                                  // design-ok: verdict colours are written here
        case .goBack: Theme.dynamic(light: 0xC8332A, dark: 0xCC4039)    // design-ok: verdict colours are written here
        // Deeper than Go back by day; at night the deep red sinks into black, so it lifts to the button's.
        case .obsessed: Theme.dynamic(light: 0x8E0F1E, dark: 0xB0142E)  // design-ok: verdict colours are written here
        }
    }
    /// Straw and honey are pale: what sits on them is dark ink. White on the rest.
    var pale: Bool { self == .meh || self == .solid }
    /// Symbols and words on a fill of the verdict's colour.
    var on: Color { pale ? Theme.inkOnLight : .white }
    /// The verdict's symbol on white, where straw and honey would vanish.
    var markInk: Color { pale ? Theme.inkOnLight : color }
}

/// The rating card fills with the verdict's colour; the word is the hero.
/// Drag anywhere on the card. Snaps to five steps with a haptic tick each. Until you've said, it only asks: nothing is picked for you.
struct RatingSlider: View {
    @Binding var rating: Rating?
    /// The first screen's one-at-a-time verdicts: a finger down, then the let-go that settles it.
    var onTouch: (() -> Void)? = nil
    var onSettle: (() -> Void)? = nil
    /// Inside another card its corners are that card's, less the room between them.
    var corner = Corner.hero
    @State private var drag: CGFloat? = nil
    /// What it said before this slide.
    @State private var before: Rating? = nil
    @State private var pulse = 0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize

    static func thump(_ r: Rating) -> SensoryFeedback? {
        if r == .obsessed { return .impact(weight: .heavy, intensity: 1) }
        let strength: Double = 0.25 + 0.17 * Double(r.rawValue - 1)
        return .impact(flexibility: .solid, intensity: strength)
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 40, thumb: CGFloat = 30
            let step = (w - thumb) / 4
            // One view around both: the slide lives on it, and must outlast the question fading away under the finger.
            ZStack {
                if let rating { face(rating, x: drag ?? CGFloat(rating.rawValue - 1) * step, step: step, thumb: thumb) } else { asking(step: step, thumb: thumb) }
            }
            .contentShape(Rectangle())
            // Sideways moves the slider and a tap picks a spot on it. Up and down belongs to the page:
            // scrolling past the card must never change a verdict.
            .gesture(SlidePan { at in
                if drag == nil { before = rating; onTouch?() }
                move(to: at, step: step, end: w - thumb)
            } onEnd: { letGo in
                withAnimation(.spring(duration: 0.35, bounce: 0.3)) { drag = nil }
                // A call or the Home Screen cut it short: that's no answer, so it says what it said before.
                if letGo { onSettle?() } else { withAnimation(.easeInOut(duration: 0.35)) { rating = before } }
            })
            .onTapGesture(coordinateSpace: .local) { at in
                onTouch?()
                move(to: at.x, step: step, end: w - thumb)
                withAnimation(.spring(duration: 0.35, bounce: 0.3)) { drag = nil }; onSettle?()
            }
            // Stronger at every level: a light tick at "Never again", a solid thump at "Obsessed".
            .sensoryFeedback(trigger: rating) { _, r in r.flatMap(Self.thump) }
        }
        // No taller than its words need, so nothing looks missing before you've said. Bigger text needs the room.
        .frame(height: typeSize.isAccessibilitySize ? 400 : typeSize <= .large ? 220 : 250)
        // VoiceOver can't drag the card: it's one adjustable control instead (swipe up or down for the next verdict).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verdict")
        .accessibilityValue(rating.map { Text("\($0.word). \($0.line)") } ?? Text("Not picked yet"))
        .accessibilityHint("Five verdicts, from Never again to Obsessed. Swipe up or down to change it.")
        .accessibilityAdjustableAction { dir in
            // The first swipe starts in the middle.
            let next: Rating? = switch dir {
            case .increment: rating.map { Rating(rawValue: $0.rawValue + 1) } ?? .solid
            case .decrement: rating.map { Rating(rawValue: $0.rawValue - 1) } ?? .solid
            @unknown default: nil
            }
            if let next { withAnimation(.easeInOut(duration: 0.35)) { rating = next }; pulse += 1 }
        }
    }

    /// Before you've said: the question, and the five answers where the slider will stop.
    private func asking(step: CGFloat, thumb: CGFloat) -> some View {
        // Big enough to tap.
        // Drawn in a little where there's room, so "Obsessed" keeps clear of the card's edge.
        let mark: CGFloat = 44, inset: CGFloat = step > 70 ? 6 : 0, between = step + (thumb - mark) / 4 - inset / 2
        return VStack(alignment: .leading, spacing: 0) {
            Text("So, how was it?").typo(.title).lineLimit(2).minimumScaleFactor(0.7)
            Text("Tap one, or slide.").scaledFont(17, cap: 1.8).foregroundStyle(Ember.ink2).padding(.top, 4)
            Spacer(minLength: 16)
            ZStack(alignment: .leading) {
                Capsule().fill(Ember.ink.opacity(0.14)).frame(height: 6).padding(.horizontal, 8)
                ForEach(Rating.allCases) { r in RatingMark(rating: r, size: mark).offset(x: inset + CGFloat(r.rawValue - 1) * between) }
            }
            .frame(height: mark)
            if typeSize > .xLarge {
                HStack { Text("Never again"); Spacer(); Text("Obsessed") }
                    .scaledFont(13, .medium, cap: 1.8).foregroundStyle(Ember.ink2).padding(.top, 8)
            } else {
                // Each one's name under it, in the middle: nobody should have to guess what an arrow means.
                ZStack(alignment: .leading) {
                    ForEach(Rating.allCases) { r in
                        Text(r.short).scaledFont(13, .medium, cap: 1.2).foregroundStyle(Ember.ink2)
                            .fixedSize()
                            .frame(width: between, alignment: .center)
                            .offset(x: inset + CGFloat(r.rawValue - 1) * between + (mark - between) / 2)
                    }
                }
                .padding(.top, 8)
            }
        }
        .foregroundStyle(Ember.ink)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .quiet(Corner.shape(corner))
    }

    private func face(_ rating: Rating, x: CGFloat, step: CGFloat, thumb: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // The chili warms with the verdict and gives a little jump at the top.
                ChiliWarmth(rating: rating, jump: rating == .obsessed ? pulse : 0, still: still)
                Text("So, how was it?").scaledFont(15, .medium, cap: 1.8).lineLimit(1).minimumScaleFactor(0.87).opacity(0.8)
                Spacer()
                // The heat meter: one more flame per level.
                HStack(spacing: 4) {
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
            // As tall as the biggest word, so the line under it stays put when a long one shrinks.
            ZStack(alignment: .leading) {
            Text(verbatim: "S").typo(.hero).hidden()
            HStack(spacing: 12) {
                RatingMark(rating: rating, size: 40, inverted: true)
                    .contentTransition(.identity).animation(nil, value: rating)
            Text(rating.word)
                .typo(.hero)
                .lineLimit(1).minimumScaleFactor(0.35)   // shrinks to fit: a verdict is never cut
                // The new words take the old ones' place at once: fading past each other, the two were read as one.
                .contentTransition(.identity).animation(nil, value: rating)
                .keyframeAnimator(initialValue: 1.0, trigger: pulse) { v, s in v.scaleEffect(s, anchor: .leading) } keyframes: { _ in
                    SpringKeyframe(1.06, duration: 0.1)
                    SpringKeyframe(1.0, duration: 0.3, spring: .bouncy)
                }
            }
            }
            // The longest languages (Polish, Portuguese) give a little on a small iPhone, instead of ending in dots.
            Text(rating.line).scaledFont(17, cap: 1.8).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.77)
                .fixedSize(horizontal: false, vertical: true)   // only for width: a short card mustn't make it small
                .opacity(0.85)
                .contentTransition(.identity).animation(nil, value: rating)
            Spacer(minLength: 16)
            ZStack(alignment: .leading) {
                Capsule().fill(rating.on.opacity(0.28)).frame(height: 6)
                Capsule().fill(rating.on).frame(width: x + thumb / 2, height: 6)
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(rating.on).frame(width: 6, height: 6)
                        .offset(x: CGFloat(i) * step + thumb / 2 - 3)
                }
                Circle().fill(rating.on)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: Ember.shadow.opacity(0.2), radius: 6, y: 2)
                    .scaleEffect(drag == nil ? 1 : 1.25)
                    .offset(x: x)
            }
            .frame(height: thumb)
            HStack { Text("Never again"); Spacer(); Text("Obsessed") }
                .scaledFont(13, .medium, cap: 1.8).opacity(0.75).padding(.top, 8)
        }
        .foregroundStyle(rating.on)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(rating.color)
        )
    }

    private func move(to at: CGFloat, step: CGFloat, end: CGFloat) {
        let nx = min(max(at - 20 - 15, 0), end)
        withAnimation(.interactiveSpring) { drag = nx }
        let r = Rating(rawValue: Int((nx / step).rounded()) + 1) ?? .solid
        // The question gives way at once: fading, it was read through the first verdict.
        if r != rating { withAnimation(rating == nil ? nil : .easeInOut(duration: 0.2)) { rating = r }; pulse += 1 }
    }
}

/// The five answers as circles, with the one you've picked written out above them. Setup's own: it stays put when you've
/// answered, so you can think again. Tap one, or slide.
struct VerdictPicker: View {
    @Binding var rating: Rating?
    @State private var before: Rating?
    @State private var sliding = false
    @Environment(\.dynamicTypeSize) private var type
    private let mark: CGFloat = 48, side: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rating?.word ?? String(localized: "How was it?")).typo(.large).foregroundStyle(Ember.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.identity).animation(nil, value: rating)   // fading past each other, two verdicts read as one
            // Both lines are kept, so nothing moves when one is longer.
            Text(rating?.line ?? String(localized: "Tap one, or slide.")).scaledFont(17, cap: 1.8).foregroundStyle(Ember.ink2)
                .lineLimit(2).minimumScaleFactor(0.77).contentTransition(.identity).animation(nil, value: rating)
                .padding(.top, 4)
            GeometryReader { g in
                let step = (g.size.width - side * 2) / 4
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Ember.ink.opacity(0.14)).frame(width: max(0, step * 4), height: 4).offset(x: side, y: mark / 2 - 2)
                    ForEach(Rating.allCases) { r in
                        let on = rating == r, x = side + CGFloat(r.rawValue - 1) * step
                        RatingMark(rating: r, size: mark)
                            .padding(on ? 4 : 0)
                            .overlay { if on { Circle().strokeBorder(Ember.ink, lineWidth: 2.5) } }
                            .scaleEffect(on ? 1.1 : 1)
                            .position(x: x, y: mark / 2)
                        if type <= .xLarge || r == .never || r == .obsessed {
                            Text(r.short).scaledFont(13, on ? .semibold : .medium, cap: 1.5).foregroundStyle(on ? Ember.ink : Ember.ink2)
                                .lineLimit(1).fixedSize()
                                .frame(width: step, alignment: .center)
                                .position(x: x, y: mark + 8 + label / 2)
                        }
                    }
                }
            }
            .frame(height: mark + 8 + label)
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(SlidePan { x in
            if !sliding { sliding = true; before = rating }
            pick(x)
        } onEnd: { letGo in
            sliding = false
            // A call or the Home Screen cut it short: that's no answer.
            if !letGo { withAnimation(Weight.fade) { rating = before } }
        })
        .onTapGesture(coordinateSpace: .local) { pick($0.x) }
        .sensoryFeedback(trigger: rating) { _, r in r.flatMap(RatingSlider.thump) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verdict")
        .accessibilityValue(rating.map { Text("\($0.word). \($0.line)") } ?? Text("Not picked yet"))
        .accessibilityHint("Five verdicts, from Never again to Obsessed. Swipe up or down to change it.")
        .accessibilityAdjustableAction { dir in
            let next: Rating? = switch dir {
            case .increment: rating.map { Rating(rawValue: $0.rawValue + 1) } ?? .solid
            case .decrement: rating.map { Rating(rawValue: $0.rawValue - 1) } ?? .solid
            @unknown default: nil
            }
            if let next { withAnimation(Weight.fade) { rating = next } }
        }
    }

    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var label: CGFloat = 20

    private func pick(_ x: CGFloat) {
        let step = (width - side * 2) / 4
        guard step > 0 else { return }
        let r = Rating(rawValue: Int((min(max(x - side, 0), step * 4) / step).rounded()) + 1) ?? .solid
        if r != rating { withAnimation(Weight.settle) { rating = r } }
    }
}

/// A pan that only begins when the finger moves sideways, so the page underneath keeps its scroll.
private struct SlidePan: UIGestureRecognizerRepresentable {
    var onMove: (CGFloat) -> Void
    /// True when the finger let go, false when iOS cut it short.
    var onEnd: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.maximumNumberOfTouches = 1
        return g
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: onMove(context.converter.localLocation.x)
        // Where the finger let go counts too: a quick slide's last stretch only comes with the lift.
        case .ended: onMove(context.converter.localLocation.x); onEnd(true)
        case .cancelled: onEnd(false)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y)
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
        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
            .frame(height: 18)
            .foregroundStyle(rating.on.opacity(0.55 + 0.11 * lv))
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

extension View {
    /// A verdict's mark beside words that can wrap: it stays with the first line instead of floating between two.
    func onFirstLine() -> some View { modifier(FirstLineMark()) }
}
private struct FirstLineMark: ViewModifier {
    // Grows with the words beside it, so with the app's limit on text size too, not only the phone's setting.
    @ScaledMetric(relativeTo: .footnote) private var half: CGFloat = 4.5
    func body(content: Content) -> some View { content.alignmentGuide(.firstTextBaseline) { [half] in $0[VerticalAlignment.center] + half } }
}
