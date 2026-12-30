#if !APPCLIP
import SwiftUI

// MARK: - Pro, when Chili opens
//
// One still picture, there at once and gone with one tap: four take turns, so it's never the same one twice in a row. Its
// button goes to the plans. (No film here: Boss, 29 December 2026.) When it comes up is ProNudge's business.
// See them: -demo -onboarded YES -proNudge offer, with -proPromo 0, 1, 2 or 3 for a certain one.

struct ProPromo: Equatable {
    /// Whose card metal it's in, and which part of that card fills the screen: how wide it's drawn, and its top left corner.
    let card: String, wide: CGFloat, corner: UnitPoint
    let big: String, size: CGFloat, then: String?, line: String
    /// How many lines the big words may take, so a long word shrinks to fit instead of breaking in two ("Toky" and "o").
    /// The long sentence takes what it needs.
    var lines: Int? { size < 80 ? nil : max(big.split(separator: "\n").count, big.contains(where: \.isWhitespace) ? 2 : 1) }

    @MainActor static var all: [ProPromo] {
        [.init(card: "street", wide: 2.31, corner: .init(x: 0.233, y: 0.095), big: String(localized: "One\ndinner."), size: 112,
               then: String(localized: "That's what a whole year costs."), line: String(localized: "Every trip, pick and answer is in it.")),
         .init(card: "globetrotter", wide: 2.56, corner: .init(x: 0.12, y: 0.343), big: String(localized: "Tokyo"), size: 140,
               then: String(localized: "Every day, planned."), line: String(localized: "Say where and when. Chili does the rest.")),
         .init(card: "cocktail", wide: 2.56, corner: .init(x: 0.09, y: 0.4), big: String(localized: "“Rooftop, four of us, nothing fancy.”"), size: 62,
               then: nil, line: String(localized: "Ask Chili. It knows what you like.")),
         .init(card: "gem", wide: 2.69, corner: .init(x: 0.143, y: 0.116), big: String(localized: "Where\ntonight?"), size: 98,
               then: nil, line: String(localized: "Answered, as often as you ask."))]
    }
    /// The next one in turn.
    @MainActor static func next() -> ProPromo {
        let d = UserDefaults.standard, n = d.integer(forKey: "pro.promo"), all = all
        if let v = Launch.value("-proPromo").flatMap(Int.init), all.indices.contains(v) { return all[v] }
        d.set((n + 1) % all.count, forKey: "pro.promo")
        return all[n % all.count]
    }
}

/// What comes up on opening: the picture, then the plans in its place.
struct ProOpening: View {
    @State private var promo = ProPromo.next()
    @State private var picking = false
    var body: some View {
        ZStack {
            if picking { ChiliProView(from: .open).transition(.opacity) }
            else { ProPromoView(promo: promo) { withAnimation(Weight.fade) { picking = true } }.transition(.opacity) }
        }
        .background(ProPromoView.dark.ignoresSafeArea())
        .task { ProNudge.shared.priceShown(); ProSeen.count(.seen, from: .open) }
    }
}

/// Big words on two or three lines, as one block. (A line spacing below nought does nothing, so before iOS 26 they're a little looser.)
private struct SetClose: ViewModifier {
    let size: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.lineHeight(.multiple(factor: 0.96)).padding(.bottom, 0.16 * size) } else { content }
    }
}

struct ProPromoView: View {
    let promo: ProPromo
    let go: () -> Void
    @ObservedObject private var pro = Pro.shared
    @Environment(\.dismiss) private var dismiss
    static let dark = Color(red: 0.027, green: 0.02, blue: 0.016)

    var body: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let u = min(size.width / 390, size.height / 844, 1.5)
            ZStack(alignment: .bottom) {
                art(size)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(tight: promo.big, -0.045 * promo.size * u).font(Typo.fixedDisplay(promo.size * u))
                            .modifier(SetClose(size: promo.size * u))
                            .lineLimit(promo.lines).minimumScaleFactor(0.4).foregroundStyle(metal).fixedSize(horizontal: false, vertical: promo.size < 80)
                            .frame(maxWidth: 342 * u, alignment: .leading)
                        if let then = promo.then {
                            Text(tight: then, -1.3 * u).font(Typo.fixedDisplay(42 * u)).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(Ember.ink).padding(.top, 10 * u)
                                .frame(maxWidth: 342 * u, alignment: .leading)
                        }
                        Text(promo.line).font(.system(.body)).foregroundStyle(Ember.ink.opacity(0.76)).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityIdentifier("pro.promo")
                    .padding(.horizontal, 4)
                    EmberButton(title: trial ? yearly?.free.button ?? Pro.FreeTime.month.button : String(localized: "Pick your Pro"), height: 56, action: go).accessibilityIdentifier("pro.promo.go").padding(.top, 28 * u)
                    if let y = yearly {
                        Text(trial ? String(localized: "Then \(y.price) a year. Change your mind any time.") : String(localized: "\(y.price) a year. Change your mind any time."))
                            .font(.system(.footnote)).foregroundStyle(Ember.ink.opacity(0.66)).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 12)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 560, maxHeight: size.height - g.safeAreaInsets.top - 64, alignment: .bottomLeading)
                // Any larger and the words under it push the big one off its own picture.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.horizontal, Theme.margin).padding(.bottom, max(g.safeAreaInsets.bottom, 12) + 8)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            HStack {
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40, overImagery: true) { dismiss() }
                Spacer()
                CardLogo(ink: .white, pro: 1).accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8)
        }
        .background(Self.dark.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
    }

    private var yearly: Pro.Plan? { pro.plans.first(where: \.yearly) }
    private var trial: Bool { yearly?.trial == true }
    private var metal: LinearGradient {
        let f = GoingProLook.of(promo.card).front
        return LinearGradient(stops: [.init(color: Ember.c(f[2]).mix(with: .white, by: 0.7), location: 0), .init(color: Ember.c(f[2]).mix(with: .white, by: 0.15), location: 0.24),
                                      .init(color: Ember.c(f[1]), location: 0.66), .init(color: Ember.c(f[0]), location: 1)], startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.55, y: 1))
    }
    private func art(_ size: CGSize) -> some View {
        let w = max(size.width * promo.wide, size.height * MetalCard.ratio), h = w / MetalCard.ratio
        let x = max(size.width - w, -promo.corner.x * w), y = max(size.height - h, -promo.corner.y * h)
        return Image("Card-\(promo.card)-pro").resizable().interpolation(.high).frame(width: w, height: h).offset(x: x, y: y)
            .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
            .overlay {
                LinearGradient(stops: [.init(color: Self.dark.opacity(0.28), location: 0), .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.26),
                                       .init(color: Self.dark.opacity(0.8), location: 0.54), .init(color: Self.dark, location: 0.8)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }
}
#endif
