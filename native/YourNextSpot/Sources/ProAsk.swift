#if !APPCLIP
import SwiftUI

// MARK: - Asking for Pro where a free limit ends
//
// One photo, what they get, the button, and the free way on beside it. The limit and the price are always there, small and
// plain. All the words are here together, so they can be changed in one go (docs/brand/VOICE.md).

struct ProAsk: Identifiable, Equatable {
    let id: String
    /// docs/brand/IMAGES.md: each photo has one job. `up` lifts it so the words stay clear of the food.
    let photo: String, up: CGFloat
    let big: String, line: String
    /// What's free, in one plain sentence.
    let free: String
    /// The way on without Pro. Nil: the close button is.
    var other: String? = nil
    let from: ProFrom

    static var receipt: ProAsk {
        .init(id: "receipt", photo: "oyster", up: 60, big: String(localized: "Chili reads the receipt."), line: String(localized: "Every item and its price, ready to split. Typing the bill in works as it always has."),
              free: String(localized: "Five receipts a month are free."), other: String(localized: "Type it in"), from: .receipt)
    }
    static func list(_ other: String?) -> ProAsk {
        .init(id: "list", photo: "yakitori", up: 40, big: String(localized: "Make more lists"), line: String(localized: "Make as many as you like with Pro. The ones you have stay yours to change and share."),
              free: String(localized: "Three lists of your own are free."), other: other, from: .list)
    }
    static func hotTakes(_ what: String) -> ProAsk {
        .init(id: "hottakes", photo: "old-fashioned", up: 40, big: String(localized: "\(what), in Hot Takes."), line: String(localized: "Where you went most, what you ordered and your top three, ready to share."),
              free: String(localized: "Your year in December is free."), from: .hottakes)
    }
    static func past(_ where_: String?) -> ProAsk {
        .init(id: "past", photo: "old-fashioned", up: 40, big: where_.map { String(localized: "Find the places you went to in \($0)") } ?? String(localized: "Find places you went to over a year ago"),
              line: PastFinds.on ? String(localized: "Chili looks through your older plans and photos for where you ate and drank. Adding a place by hand is free, however long ago it was.")
                : String(localized: "Chili looks through your older plans for where you ate and drank. Adding a place by hand is free, however long ago it was."),
              free: String(localized: "The last 12 months are free."), from: .past)
    }
    /// Your calendar, for the past or for a trip. iOS only asks once they have Pro.
    static func calendar(trip: Bool, other: String? = nil) -> ProAsk {
        .init(id: "calendar", photo: trip ? "nigiri" : "old-fashioned", up: trip ? 30 : 40, big: trip ? String(localized: "Plan around your calendar") : String(localized: "Find past visits in your calendar"),
              line: trip ? String(localized: "Chili sees the flights, hotels and dinners you've booked, and finds somewhere good around them. Your calendar stays on your phone.")
                : String(localized: "Chili finds the restaurants, cafés and bars you booked, and asks how they were. Your calendar stays on your phone."),
              free: trip ? String(localized: "Picking the dates yourself is free.") : String(localized: "Adding a place by hand is free."), other: other, from: .calendar)
    }
    static func tab(_ first: String?) -> ProAsk {
        .init(id: "tab", photo: "oyster", up: 60, big: String(localized: "Split bills with all your friends"), line: first.map { String(localized: "Yours with \($0) stays free. With Pro there's one for every friend, and a whole trip settles in as few payments as possible.") }
                ?? String(localized: "One for every friend, and a whole trip settles in as few payments as possible."),
              free: String(localized: "A tab with one friend is free."), from: .tab)
    }
}

extension View {
    /// Puts up the ask. `then` runs once they have Pro, `other` when they take the free way.
    func proAsk(_ ask: Binding<ProAsk?>, other: @escaping () -> Void = {}, then: @escaping () -> Void = {}) -> some View { modifier(ProAsking(ask: ask, other: other, then: then)) }
}

private struct ProAsking: ViewModifier {
    @Binding var ask: ProAsk?
    let other: () -> Void, then: () -> Void
    @State private var tookOther = false
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $ask, onDismiss: {
            // Only once it's gone: what comes next is often a sheet of its own.
            defer { tookOther = false }
            if tookOther { other() } else if Pro.shared.active { then() }
        }) { a in ProAskCover(ask: a) { tookOther = true; ask = nil } }
    }
}

/// The ask, then the plans in its place.
private struct ProAskCover: View {
    let ask: ProAsk
    let other: () -> Void
    @State private var picking = false
    var body: some View {
        ZStack {
            if picking { ChiliProView(carriesOn: true, from: ask.from).transition(.opacity) }
            else { ProAskView(ask: ask, go: { withAnimation(Weight.fade) { picking = true } }, other: other).transition(.opacity) }
        }
        .background(ProPromoView.dark.ignoresSafeArea())
    }
}

struct ProAskView: View {
    let ask: ProAsk
    let go: () -> Void, other: () -> Void
    @ObservedObject private var pro = Pro.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            let u = min(size.width / 390, size.height / 844, 1.5)
            ZStack(alignment: .bottom) {
                PhotoBehind(photo: ask.photo, up: ask.up, size: size)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        // design-ok: sized to the picture, as on the opening ones (ProPromo)
                        Text(tight: ask.big, -1.5 * u).font(Typo.fixedDisplay(48 * u)).lineLimit(4).minimumScaleFactor(0.6).foregroundStyle(Ember.cream)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(ask.line).font(.system(.body)).foregroundStyle(Ember.ink.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityIdentifier("pro.ask")
                    EmberButton(title: trial ? yearly?.free.button ?? Pro.FreeTime.month.button : String(localized: "See the prices"), action: go)
                        .accessibilityIdentifier("pro.ask.go").padding(.top, 32)
                    if let o = ask.other {
                        Button(o, action: other).buttonStyle(QuietButtonStyle(height: 52)).accessibilityIdentifier("pro.ask.other").padding(.top, 12)
                    }
                    Text(terms).font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.76)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 560, maxHeight: size.height - g.safeAreaInsets.top - 64, alignment: .bottomLeading)
                // Any larger and the words cover their own picture.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, Theme.margin).padding(.bottom, max(g.safeAreaInsets.bottom, 12) + 8)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .overlay(alignment: .topLeading) {
            IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40, overImagery: true) { dismiss() }
                .padding(.leading, Theme.margin).padding(.top, 8)
        }
        .background(ProPromoView.dark.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
    }

    private var yearly: Pro.Plan? { pro.plans.first(where: \.yearly) }
    private var trial: Bool { yearly?.trial == true }
    private var terms: String {
        guard let y = yearly else { return ask.free }
        return ask.free + " " + (trial ? (y.free == .month ? String(localized: "Pro is \(y.price) a year after the free month.") : String(localized: "Pro is \(y.price) a year after the free time.")) : String(localized: "Pro is \(y.price) a year."))
    }
}

/// A photo from the set, filling the page and fading into the dark the words sit on.
struct PhotoBehind: View {
    let photo: String
    /// How far it's lifted, on a 390 pt wide screen.
    let up: CGFloat
    let size: CGSize
    var body: some View {
        // Drawn for a tall iPhone (390 by 847). A shorter screen lifts it by part of what's missing; a wide one (iPad) fills its width.
        let w = size.width, h = w * 2868 / 1320, u = min(w / 390, size.height / 844)
        let y = min(up * u + max(0, h - size.height) * (w > 600 ? 0.18 : 0.42), max(0, h - size.height * 0.6))
        let dark = ProPromoView.dark
        Image("Photo-\(photo)").resizable().interpolation(.high).frame(width: w, height: h).offset(y: -y)
            .frame(width: size.width, height: size.height, alignment: .top).clipped()
            .overlay {
                LinearGradient(stops: [.init(color: dark.opacity(0.28), location: 0), .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.26),
                                       .init(color: dark.opacity(0.8), location: 0.54), .init(color: dark, location: 0.8)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }
}
#endif

#if APPCLIP
import SwiftUI
/// The Clip sells nothing and limits nothing (FreeRules.open), so it never asks.
struct ProAsk: Identifiable, Equatable {
    let id = ""
    static let receipt = ProAsk()
    static func list(_ other: String?) -> ProAsk { ProAsk() }
    static func hotTakes(_ what: String) -> ProAsk { ProAsk() }
    static func past(_ where_: String?) -> ProAsk { ProAsk() }
    static func calendar(trip: Bool, other: String? = nil) -> ProAsk { ProAsk() }
    static func tab(_ first: String?) -> ProAsk { ProAsk() }
}
extension View {
    func proAsk(_ ask: Binding<ProAsk?>, other: @escaping () -> Void = {}, then: @escaping () -> Void = {}) -> some View { self }
}
#endif
