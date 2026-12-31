#if !APPCLIP
import SwiftUI

// MARK: - What Pro has done for you, as a film
//
// In the colours of their own Pro card: a huge number, the names they'd go back to, the cities they planned, a question they
// asked, then their card and how it goes on. Only what's true, and what there's none of is left out. A tap goes on to the next.
// The C never moves, only the light on it does. With Reduce Motion or VoiceOver nothing moves, and it waits for the tap.
// It plays before a free week ends, and from the top of the Chili Pro page.
// See it: -demo -onboarded YES -pro -proNudge renewing (or leaving) -proTally full (or quiet, or none).

struct ProFilm: View {
    enum Ending { case week(ProNudge.Week), page }
    let ending: Ending

    private enum Scene: Equatable { case picks, loved, trips, questions, opens, end }
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var tally = ProTally.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var clock = Clock()
    @State private var at = 0
    /// Read once, so nothing changes under them.
    @State private var done: ProTally.Done?
    @State private var managing = false

    private var still: Bool { reduced || spoken }
    private var type: Archetype { types.current ?? .init(key: "street", title: "", line: "", mix: nil, facts: nil, card: nil) }
    private var worn: String { CardWear.worn(finishKey, own: type.key) }
    private static let dark = Color(red: 0.027, green: 0.02, blue: 0.016)

    private func scenes(_ d: ProTally.Done) -> [Scene] {
        [d.picks > 0 ? .picks : nil, d.loved.isEmpty ? nil : .loved, d.cities.isEmpty ? nil : .trips, d.questions > 0 ? .questions : nil, d.opens > 0 ? .opens : nil, .end].compactMap { $0 }
    }
    /// -proFilmHold: each scene stays till it's tapped, for a test on a slow machine that would miss it.
    private static var held: Bool {
        #if DEBUG
        Launch.has("-proFilmHold")
        #else
        false
        #endif
    }
    private static let long: [Scene: Double] = [.picks: 4.2, .loved: 3.9, .trips: 3.6, .questions: 4, .opens: 3.4]

    var body: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
            ZStack {
                Self.dark
                if let done {
                    let all = scenes(done), now = all[min(at, all.count - 1)]
                    if now == .end {
                        Arriving(still: still) { t in end(t, g.safeAreaInsets, size) }
                    } else if still {
                        scene(now, done, 9, size)
                    } else {
                        TimelineView(.animation(minimumInterval: nil, paused: phase == .background)) { tl in
                            let long = Self.long[now] ?? 4, t = min(clock.at(tl.date, at), Self.held ? long - 0.3 : .infinity)
                            scene(now, done, t, size)
                                // Fades as one picture, or the art shows through its own shade on the way out.
                                .compositingGroup()
                                .opacity(Ease.part(t, 0, 0.25) * (1 - Ease.part(t, long - 0.25, long)))
                                .onChange(of: t > long) { _, over in if over { next() } }
                        }
                    }
                }
            }
            .ignoresSafeArea()
        }
        .sensoryFeedback(.impact(weight: .heavy, intensity: 0.7), trigger: at)
        .overlay(alignment: .topLeading) {
            IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40, overImagery: true) { dismiss() }.padding(.leading, Theme.margin).padding(.top, 8)
        }
        .background(Self.dark.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
        .modifier(ManageProSheet(open: $managing, group: pro.groupID))
        .onChange(of: managing) { _, open in if !open { Task { await pro.refresh() } } }
        .task {
            tally.read(); done = tally.done
            if types.current == nil { await types.load() }
            if pro.plans.isEmpty { await pro.loadPlans() }
        }
    }

    private func next() { at += 1 }

    /// Seconds into this scene, moved on once a frame. A stall is waited out.
    @MainActor private final class Clock {
        private var t = 0.0, last: Date?, scene = 0
        func at(_ d: Date, _ s: Int) -> Double {
            if s != scene { scene = s; t = 0; last = d }
            if let last, d > last { t += min(0.05, d.timeIntervalSince(last)) }
            last = d
            return t
        }
    }

    // MARK: The scenes, drawn for a phone 390 by 844

    private func scene(_ s: Scene, _ d: ProTally.Done, _ t: Double, _ size: CGSize) -> some View {
        let u = min(size.width / 390, size.height / 844, 1.5)
        return ZStack(alignment: .bottomLeading) {
            art(s, t, size)
            Group {
                switch s {
                case .picks: number(d.picks, words(String(localized: "\(d.picks) places, picked for you.")), under: went(d), t, u)
                case .loved: names(d, t, u)
                case .trips: cities(d, t, u)
                case .questions: number(d.questions, words(String(localized: "\(d.questions) questions, answered.")), under: quote(d.asked), t, u)
                case .opens: number(d.opens, words(String(localized: "\(d.opens) times, someone opened your guide.")), under: nil, t, u)
                case .end: EmptyView()
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 72 * u)
            .frame(maxWidth: 640, alignment: .leading)
            // Any larger and the words under the number push it off the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onTapGesture { next() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { next() }
        .accessibilityIdentifier("proFilm.scene")
    }

    private func went(_ d: ProTally.Done) -> String? {
        guard d.went > 0 else { return nil }
        let went = String(localized: "You went to \(d.went).")
        return d.lovedCount > 0 ? went + " " + String(localized: "You'd go back to \(d.lovedCount).") : went
    }
    /// Their own words, when they're short enough to be read in passing.
    private func quote(_ q: String) -> String? { q.isEmpty || q.count > 90 ? nil : "“\(q)”" }
    /// The phrase without its number, which is drawn on its own: they're one phrase, so the words always agree with it.
    private func words(_ s: String) -> String {
        String(s.drop { !$0.isLetter })
    }

    private func number(_ n: Int, _ words: String, under: String?, _ t: Double, _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = still ? n : Int((Double(n) * Ease.out(t, 0.1, 1.5)).rounded())
            Text(tight: shown.formatted(), -14 * u).font(Typo.fixedDisplay(280 * u)).lineLimit(1).minimumScaleFactor(0.3).monospacedDigit()
                .foregroundStyle(metal(t))
                .background { Text(tight: shown.formatted(), -14 * u).font(Typo.fixedDisplay(280 * u)).lineLimit(1).minimumScaleFactor(0.3).monospacedDigit().foregroundStyle(metal(t)).blur(radius: 30 * u).opacity(0.7).accessibilityHidden(true) }
                .padding(.vertical, -34 * u)
                .modifier(Come(q: Ease.out(t, 0, 0.7), from: 60 * u))
            said(words, u).modifier(Come(q: Ease.out(t, 0.7, 1.4), from: 24 * u))
            if let under { small(under).padding(.top, 14 * u).modifier(Come(q: Ease.out(t, 1.6, 2.3), from: 18 * u)) }
        }
    }

    private func names(_ d: ProTally.Done, _ t: Double, _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4 * u) {
            Text("The ones you'd go back to").font(.system(.headline)).foregroundStyle(front(1)).modifier(Come(q: Ease.out(t, 0.1, 0.7), from: 18 * u)).padding(.bottom, 16 * u)
            ForEach(Array(d.loved.enumerated()), id: \.offset) { i, n in
                let a = 0.25 + Double(i) * 0.26
                Text(tight: n, -2.2 * u).font(Typo.fixedDisplay(60 * u)).lineLimit(1).minimumScaleFactor(0.4).foregroundStyle(Ember.ink)
                    .modifier(Come(q: Ease.out(t, a, a + 0.7), from: 34 * u))
            }
        }
    }

    private func cities(_ d: ProTally.Done, _ t: Double, _ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(d.cities.enumerated()), id: \.offset) { i, c in
                let a = 0.05 + Double(i) * 0.35
                Text(tight: c, -6 * u).font(Typo.fixedDisplay(124 * u)).lineLimit(1).minimumScaleFactor(0.3).foregroundStyle(metal(t)).padding(.vertical, -8 * u)
                    .modifier(Come(q: Ease.out(t, a, a + 0.8), from: 50 * u))
            }
            said(String(localized: "Every day, planned."), u).padding(.top, 14 * u).modifier(Come(q: Ease.out(t, 1.1, 1.8), from: 24 * u))
        }
    }

    private func said(_ s: String, _ u: CGFloat) -> some View {
        Text(tight: s, -1.3 * u).font(Typo.fixedDisplay(42 * u)).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(Ember.ink).frame(maxWidth: 330 * u, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func small(_ s: String) -> some View {
        Text(s).font(.system(.title3)).foregroundStyle(Ember.ink.opacity(0.76)).fixedSize(horizontal: false, vertical: true)
    }

    private func front(_ i: Int) -> Color { let f = GoingProLook.of(worn).front; return Ember.c(f[min(i, f.count - 1)]) }
    /// The card's own metal: the light comes down through it and settles.
    private func metal(_ t: Double) -> LinearGradient {
        let d = 0.5 * (1 - Ease.out(t, 0.1, 2.4))
        return LinearGradient(stops: [.init(color: front(2).mix(with: .white, by: 0.55), location: 0), .init(color: front(2), location: 0.22), .init(color: front(1), location: 0.62), .init(color: front(0), location: 1)],
                              startPoint: UnitPoint(x: 0.35, y: 0.05 - d), endPoint: UnitPoint(x: 0.6, y: 1.05 - d))
    }

    /// Their card, very close, a different part of it in each scene. The light finds the C, then rests.
    private func art(_ s: Scene, _ t: Double, _ size: CGSize) -> some View {
        let lit = still ? 1 : Ease.out(t, 0.05, 1.6)
        // How wide the card is drawn, and which point of it sits at which point of the screen, both in parts of the whole.
        let (wide, of, on): (CGFloat, UnitPoint, UnitPoint) = switch s {
        case .picks: (2.1, .init(x: 0.45, y: 0.22), .init(x: 0.44, y: 0.2))
        case .loved: (2.9, .init(x: 0.52, y: 0.64), .init(x: 0.62, y: 0.05))
        case .trips: (2.3, .init(x: 0.33, y: 0.53), .init(x: 0.5, y: 0.13))
        case .questions: (2.7, .init(x: 0.28, y: 0.26), .init(x: 0.5, y: 0.2))
        default: (2.4, .init(x: 0.7, y: 0.2), .init(x: 0.6, y: 0.16))
        }
        let w = size.width * wide, h = w / MetalCard.ratio
        // Never past an edge of the picture.
        let x = min(0, max(size.width - w, on.x * size.width - of.x * w)), y = min(0, max(size.height - h, on.y * size.height - of.y * h))
        let metal = "Card-\(worn)-pro", name = UIImage(named: metal) != nil ? metal : "Card-\(worn)"
        return Image(name).resizable().interpolation(.high).frame(width: w, height: h).offset(x: x, y: y)
            .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
            .brightness(-0.5 * (1 - lit)).opacity(0.15 + 0.85 * lit)
            .overlay {
                LinearGradient(stops: [.init(color: Self.dark.opacity(0.3), location: 0), .init(color: .clear, location: 0.18), .init(color: .clear, location: 0.28),
                                       .init(color: Self.dark.opacity(0.8), location: 0.56), .init(color: Self.dark, location: 0.86)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
    }

    // MARK: The end

    private func end(_ t: Double, _ insets: EdgeInsets, _ size: CGSize) -> some View {
        VStack(spacing: 0) {
            // At the largest text sizes the words scroll, and the buttons stay where they are.
            if textSize.isAccessibilitySize { ScrollView { card(t, size).frame(height: 160); closing(t) }.scrollBounceBehavior(.basedOnSize) }
            else { card(t, size).frame(minHeight: 120).layoutPriority(-1); closing(t) }
            Spacer(minLength: 16)
            if case .week = ending {
                VStack(spacing: 4) {
                    EmberButton(title: monthly ? String(localized: "Keep Pro") : String(localized: "Get the yearly plan"), height: 52) { if renews { dismiss() } else { managing = true } }.accessibilityIdentifier("week.keep")
                    Button { if renews { managing = true } else { dismiss() } } label: {
                        Text(renews ? "No thanks" : "Go back to free Chili").font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.62)).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("week.leave")
                }
                .frame(maxWidth: 504)
                .modifier(Come(q: Ease.out(t, 1.7, 2.4), from: 14))
            }
        }
        .padding(.horizontal, Theme.margin)
        // Under the close button.
        .padding(.top, insets.top + 56).padding(.bottom, max(insets.bottom, 12) + 4)
        .frame(width: size.width, height: size.height)
    }

    private func card(_ t: Double, _ size: CGSize) -> some View {
        MetalCard(a: type, name: session.user?.displayName ?? "", spots: store.spotCount, solid: true)
            .aspectRatio(MetalCard.ratio, contentMode: .fit)
            .frame(maxWidth: min(size.width * 0.66, 320), maxHeight: size.height * 0.42)
            .brightness(-0.5 * (1 - Ease.out(t, 0.3, 1.8)))
            .modifier(Come(q: Ease.out(t, 0, 1.1), from: 120))
    }
    private func closing(_ t: Double) -> some View {
        VStack(spacing: 12) {
            Text(headline).typo(.large).foregroundStyle(Ember.ink).lineLimit(textSize.isAccessibilitySize ? nil : 3).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader).accessibilityIdentifier("proFilm.end")
            Text(line).font(.system(.body)).foregroundStyle(Ember.ink.opacity(0.76)).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).frame(maxWidth: 420)
        .padding(.top, 24)
        .modifier(Come(q: Ease.out(t, 1.1, 1.9), from: 24))
    }

    /// As it is now: they may have just said no, or changed their mind.
    private var renews: Bool {
        guard case .week(let w) = ending else { return false }
        return pro.current?.trial == true ? pro.current?.renews == true : w.renews
    }
    private var monthly: Bool { pro.current?.productID == Pro.monthlyID }
    private var headline: String {
        if case .week = ending { return pro.freeNow.over }
        return String(localized: "Your Chili Pro")
    }
    private var line: String {
        switch ending {
        case .week(let w): Self.goesOn(ends: w.ends, renews: renews, plan: pro.plans.first { $0.id == pro.current?.productID } ?? pro.plans.first(where: \.yearly))
        case .page: String(localized: "Since \(Self.day(done?.since ?? .now)), on this iPhone.")
        }
    }

    // The same words on the alerts.
    static func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(.wide)).replacingOccurrences(of: " ", with: "\u{00A0}") }
    static func goesOn(ends: Date, renews: Bool, plan: Pro.Plan?) -> String {
        guard renews else { return String(localized: "Pro ends on \(day(ends)). Your places, your map and Chili itself stay yours.") }
        // Apple counts a change on the last day as too late.
        let by = day(ends.addingTimeInterval(-86_400))
        return plan.map { p in
            p.yearly ? String(localized: "\(p.price) for all of it, from \(day(ends)). Change your mind any time before \(by).")
                : String(localized: "\(p.price) a month for all of it, from \(day(ends)). Change your mind any time before \(by).")
        }
            ?? String(localized: "It carries on from \(day(ends)). Change your mind any time before \(by).")
    }
}

/// Comes up whole, from below.
private struct Come: ViewModifier {
    let q: Double, from: CGFloat
    func body(content: Content) -> some View { content.opacity(q).offset(y: from * (1 - q)) }
}

/// Runs for the first few seconds, then stops redrawing.
private struct Arriving<V: View>: View {
    let still: Bool
    @ViewBuilder var content: (Double) -> V
    @State private var from = Date.now
    @State private var over = false
    var body: some View {
        if still || over { content(9) } else {
            TimelineView(.animation) { tl in content(tl.date.timeIntervalSince(from)) }
                .task { from = .now; try? await Task.sleep(for: .seconds(2.6)); over = true }
        }
    }
}

// MARK: - The top of the Chili Pro page

/// Its first scene, standing still: a tap plays it. Not there until there's something to show.
struct ProFilmTile: View {
    @ObservedObject private var tally = ProTally.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    @State private var playing = false

    var body: some View {
        let d = tally.done
        if !d.isEmpty {
            Button { playing = true } label: { tile(d) }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("pro.film")
                .fullScreenCover(isPresented: $playing) { ProFilm(ending: .page) }
        }
    }

    private func tile(_ d: ProTally.Done) -> some View {
        let key = CardWear.worn(finishKey, own: types.current?.key ?? "street"), f = GoingProLook.of(key).front
        let metal = "Card-\(key)-pro", name = UIImage(named: metal) != nil ? metal : "Card-\(key)"
        let big = d.picks > 0 ? d.picks.formatted() : d.cities.first ?? (d.questions > 0 ? d.questions : d.opens).formatted()
        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 72)
            Text(tight: big, -5).font(Typo.fixedDisplay(112)).lineLimit(1).minimumScaleFactor(0.3)
                .foregroundStyle(LinearGradient(colors: [Ember.c(f[2]).mix(with: .white, by: 0.5), Ember.c(f[2]), Ember.c(f[1])], startPoint: .top, endPoint: .bottom))
                .padding(.vertical, -10)
            Text("What Pro has done for you").typo(.group).foregroundStyle(Ember.ink)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 260, alignment: .bottomLeading)
        .background {
            GeometryReader { g in
                let w = g.size.width * 1.5
                Image(name).resizable().interpolation(.high).frame(width: w, height: w / MetalCard.ratio).offset(x: -0.12 * w, y: -0.12 * w)
                    .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.15), .init(color: Color.black.opacity(0.78), location: 0.42)], startPoint: .top, endPoint: .bottom))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .contentShape(Rectangle())
        .sameInBothModes()   // dark art, so its words stay cream on a light page
        .accessibilityElement(children: .combine)
    }
}
#endif
