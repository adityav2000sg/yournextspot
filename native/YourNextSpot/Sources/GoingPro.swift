#if !APPCLIP
import SwiftUI

// MARK: - Going Pro
//
// The moment someone finds out they're Chili Pro: the screen goes dark, a big "Pro" is lit from behind, the card rises as a
// black slab, the word drives into its logo, and from there the card turns to solid metal. The C never moves, only the light
// on it does. It plays:
//  - right after buying (ChiliProView), then a button carries on with what they were buying,
//  - when an Ask to Buy yes arrives later,
//  - when they've been given First Edition and its free Pro: once per person (`gift` on /me), instead of the What's new film.
//    They press and hold to open it (it opens by itself after five seconds), and it ends on that film's list.
// Restoring a purchase doesn't play it. Reduce Motion and VoiceOver go straight to the end.

/// Decides when the moment plays outside the offer screen.
@MainActor
final class GoingPro: ObservableObject {
    static let shared = GoingPro()
    enum Kind { case gift, bought }

    @Published private(set) var opening: Kind?
    /// Just updated: the launch screen stays a moment longer while the account says whether there's a gift.
    @Published private(set) var asking = false
    /// Started with Home already there: Home stays underneath.
    private(set) var overHome = false
    private var lookedAt = Date.now, answered = false

    private let d = UserDefaults.standard
    /// An Ask to Buy yes that hasn't been shown yet.
    private var owed: Bool { get { d.bool(forKey: "goingPro.owed") } set { d.set(newValue, forKey: "goingPro.owed") } }
    /// They opened it here and the account hasn't heard yet: whose it was.
    private var opened: String? { get { d.string(forKey: "goingPro.opened") } set { d.set(newValue, forKey: "goingPro.opened") } }

    private var due: Kind? {
        guard Pro.shared.active else { return nil }
        if let me = Session.shared.user, me.gift == true, opened != me.id { return .gift }
        return owed ? .bought : nil
    }

    private init() {
        #if DEBUG
        if let k = Launch.value("-goingPro") { opening = k == "gift" ? .gift : .bought; return }
        #endif
        guard !AppConfig.demo, AppNews.shared.hadChili, API.token != nil, ShareInbox.read().isEmpty else { return }
        opening = due
        // The first open after an update is when most gifts are found, and this phone can't know yet.
        if opening == nil, AppNews.shared.opening != nil { asking = true }
    }

    /// At most a second and a half, then Chili opens as it would have. A later answer waits for a calm moment.
    func ask() async {
        guard asking else { return }
        answered = false
        Task { await Session.shared.refresh(); answered = true }
        let until = Date.now + 1.5
        while !answered, Date.now < until, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(40)) }
        opening = due
        asking = false
    }

    /// Chili came to the front.
    func cameBack() { lookedAt = .now; offerIfCalm() }

    /// The account just said there's something to open. Only right after Chili opened and with nothing in the way; else next time.
    func offerIfCalm() {
        guard due != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard opening == nil, !asking, AppNews.shared.opening == nil, !AppConfig.demo, let k = due, Date.now.timeIntervalSince(lookedAt) < 20,
                  UIApplication.shared.applicationState == .active, Self.nothingOpen else { return }
            overHome = true
            withAnimation(.easeInOut(duration: 0.4)) { opening = k }
        }
    }
    static var nothingOpen: Bool {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
        return w?.rootViewController?.presentedViewController == nil && AppRouter.shared.openCrew == nil
    }

    /// Asked to Buy, and the yes came: shown now if nothing's in the way, else on the next open.
    func owe() { owed = true; offerIfCalm() }

    /// They've seen the card turn: never again for this one.
    func saw(_ k: Kind) {
        owed = false
        guard k == .gift, !AppConfig.demo, let me = Session.shared.user?.id else { return }
        opened = me
        Task { await tell() }
    }

    /// Tells the account, so it doesn't play on their other phone. Tried again whenever the account still thinks it's to come.
    func tell() async {
        guard !AppConfig.demo, let me = Session.shared.user, me.gift == true, opened == me.id else { return }
        struct Body: Encodable { let giftSeen = true }
        struct R: Decodable { let user: MeUser }
        guard let r: R = try? await API.call("PATCH", "/me", body: Body()), Session.shared.user?.id == me.id else { return }
        Session.shared.save(r.user)
        // Given again one day, it's a new one to open.
        if r.user.gift != true { opened = nil }
    }

    func close() { opening = nil; overHome = false }
}

/// Home's part: a gift the account has just told us about.
struct GoingProHooks: ViewModifier {
    @ObservedObject private var session = Session.shared
    @ObservedObject private var pro = Pro.shared
    @Environment(\.scenePhase) private var phase
    private var going: GoingPro { .shared }
    func body(content: Content) -> some View {
        content
            .onChange(of: session.user?.gift == true && pro.active, initial: true) { _, on in
                if on { going.offerIfCalm(); Task { await going.tell() } }
            }
            .onChange(of: phase) { _, p in if p == .active { going.cameBack() } }
            .onAppear { going.cameBack() }
    }
}

// MARK: - The moment

struct GoingProView: View {
    let kind: GoingPro.Kind
    /// Under the card at the end.
    let button: String
    /// The new things to list after a gift. None: the button ends it.
    var list: [NewsFeature] = []
    var seen: () -> Void = {}
    let done: (NewsFeature?) -> Void

    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var store = Store.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    @Environment(\.scenePhase) private var phase
    @State private var clock = GoingProClock()
    @State private var still = UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning
    @State private var listing = false
    @State private var sound = GoingProSound()
    @State private var wordsTall: CGFloat = 104
    @State private var thumbs: [NewsFeature: CGRect] = [:]

    static let ground = Color(red: 0.043, green: 0.031, blue: 0.027)

    private var type: Archetype { types.current ?? .init(key: "street", title: "", line: "", mix: nil, facts: nil, card: nil) }
    private var worn: String { CardWear.worn(finishKey, own: type.key) }
    private var first: String { session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "" }

    private var headline: String { first.isEmpty ? String(localized: "You're Pro.") : String(localized: "You're Pro, \(first).") }
    private var line: String {
        if kind == .gift {
            // The name stays on one line, in every language.
            return String(localized: "Your First Edition card, and a year of Chili Pro on us.").replacingOccurrences(of: "Chili Pro", with: "Chili\u{A0}Pro")
        }
        let all = String(localized: "Every trip, pick and answer is yours.")
        guard let c = pro.current else { return all }
        if c.lifetime { return String(localized: "Every trip, pick and answer is yours, for good.") }
        if c.trial, let d = c.expires { return all + " " + String(localized: "Free until \(d.formatted(.dateTime.day().month(.wide))).") }
        return all
    }

    var body: some View {
        GeometryReader { g in
            let p = GoingProPlace(size: g.size, insets: g.safeAreaInsets, words: wordsTall)
            ZStack {
                Self.ground
                if still { end(p) } else { film(p) }
            }
            .ignoresSafeArea()
        }
        .sameInBothModes()
        .preferredColorScheme(.dark)
        .preference(key: PosterUp.self, value: true)   // opened in the app's own window, where the chosen look would win
        .task { GoingProRenderer.shared.warmUp(); sound.prepare(); if types.current == nil { await types.load() } }
        // No graphics, for whatever reason: the end of it is still true.
        .task { try? await Task.sleep(for: .seconds(1.5)); if !GoingProRenderer.shared.ready { still = true } }
        .onChange(of: still, initial: true) { _, s in if s { Haptics.unlocked(); seen() } }
        .onChange(of: phase) { _, p in if p == .background { sound.hush() } }
        .onDisappear { sound.hush() }
    }

    // MARK: Moving

    private func film(_ p: GoingProPlace) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: phase == .background)) { tl in
            let c = clock.at(tl.date, kind: kind, ready: GoingProRenderer.shared.ready)
            let f = GoingProFrame(clock: c, kind: kind, place: p, thumb: list.contains(.card) ? thumbs[.card] : nil)
            ZStack {
                GoingProStage(look: .of(worn), unit: p.unit, picture: f.picture).opacity(f.intro)
                card(f, p)
                if kind == .gift { mark(c.pre, f, p) }
                if f.word > 0 { word(f, p) }
                asking(c, p)
                ending(headline: Ease.out(c.t, GoingProClock.text, GoingProClock.text + 0.8), line: Ease.out(c.t, GoingProClock.text + 0.18, GoingProClock.text + 1),
                       button: Ease.out(c.t, GoingProClock.button, GoingProClock.button + 0.8), gone: Ease.part(c.out, 0, 0.22), p)
                if c.out > 0 { menu(c.out, landing: thumbs[.card] == nil ? nil : .card, p) }
            }
            .contentShape(Rectangle())
            .onChange(of: c.t > 0) { _, on in if on { sound.play(); Haptics.goingPro(rise: GoingProClock.word, hit: GoingProClock.hit) } }
            .onChange(of: c.t > GoingProClock.hit) { _, on in if on { seen() } }
            // Holding: it gathers under the finger.
            .sensoryFeedback(trigger: Int(c.held * 7)) { a, b in b > a && c.t == 0 ? .impact(flexibility: .soft, intensity: 0.25 + 0.1 * Double(b)) : nil }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                clock.down = true
                clock.aim = CGPoint(x: min(0.95, max(0.05, v.location.x / p.size.width)), y: min(0.5, max(0, v.location.y / p.size.height * 1.1 - 0.1)))
            }
            .onEnded { _ in clock.down = false; clock.aim = GoingProClock.rest })
    }

    /// The card they had, in its light, until the dark takes it. Then what's printed on the new one.
    @ViewBuilder private func card(_ f: GoingProFrame, _ p: GoingProPlace) -> some View {
        let k = f.card.width / MetalCard.size.width, isFirst = worn == CardWear.first
        let title = isFirst ? "First Edition" : type.title, corner = isFirst ? type.title : String(localized: "\(store.spotCount) spots")
        let lit = f.before > 0
        ZStack {
            if lit {
                CardArt(key: worn, finish: CardWear.finish(worn, own: type.key, card: type.card), solid: false).opacity(f.before)
            }
            CardPrint(finish: CardWear.finish(worn, own: type.key, card: type.card, solid: !lit), title: title, corner: corner,
                      name: session.user?.displayName ?? "", seal: InviteLadder.hasSeal, k: k, pro: f.pro * f.small, top: f.top * f.small, foot: f.foot * f.small)
        }
        .frame(width: f.card.width, height: f.card.height)
        .clipShape(RoundedRectangle(cornerRadius: f.corner, style: .continuous))
        .position(x: f.card.midX, y: f.card.midY)
        .opacity(f.intro)
        .accessibilityHidden(true)
    }

    /// The launch screen's own tile, growing into the dark slab.
    @ViewBuilder private func mark(_ pre: Double, _ f: GoingProFrame, _ p: GoingProPlace) -> some View {
        // The mark and its red go together: with the mark gone first, a plain red box was left growing on its own.
        let red = 1 - Ease.part(pre, 1.02, 1.36), gone = 1 - Ease.part(pre, 1.0, 1.3), side = 88 * Ease.mix(1, 1.7, f.grown)
        if red > 0, pre > 0.3 {
            RoundedRectangle(cornerRadius: f.corner, style: .continuous).fill(Ember.c(0x870F1D))
                .frame(width: f.card.width, height: f.card.height).position(x: f.card.midX, y: f.card.midY).opacity(red)
        }
        if gone > 0 {
            Image("Logo").resizable().interpolation(.high).frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 20 * side / 88, style: .continuous))
                .position(x: f.card.midX, y: f.card.midY).opacity(gone).accessibilityHidden(true)
        }
        LaunchLook().opacity(GoingPro.shared.overHome ? 0 : 1 - Ease.part(pre, 0.02, 0.3)).allowsHitTesting(false)
    }

    /// One word, as wide as the phone, lit from behind, then driven into the card.
    private func word(_ f: GoingProFrame, _ p: GoingProPlace) -> some View {
        let glow = GoingProLook.of(worn).glow
        func colour(_ a: SIMD3<Double>) -> Color { Color(.sRGB, red: min(1, max(0, a.x)), green: min(1, max(0, a.y)), blue: min(1, max(0, a.z))) }
        func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ q: Double) -> SIMD3<Double> { a + (b - a) * q }
        let own = SIMD3(Double(glow.x), Double(glow.y), Double(glow.z))
        return Canvas { ctx, _ in
            let shape = GoingProWord.shape, m = f.wordSize
            let path = shape.path.applying(CGAffineTransform(a: m, b: 0, c: 0, d: m, tx: f.wordAt.x, ty: f.wordAt.y))
            let w = shape.size.width * m, h = shape.size.height * m, x = f.wordAt.x - w / 2, foot = f.wordAt.y + h / 2
            var halo = ctx
            halo.blendMode = .plusLighter
            halo.opacity = f.halo
            halo.addFilter(.blur(radius: 26 * p.unit * Ease.mix(1, 0.3, f.flight)))
            halo.fill(path, with: .color(colour(mix(SIMD3(1, 0.93, 0.84), own, 0.45))))

            ctx.opacity = f.word
            // Dark metal first, then the light crosses it.
            let low = mix(SIMD3(0.13, 0.10, 0.09), mix(SIMD3(1, 0.95, 0.90), own, 0.10), max(f.wordFace, f.flight))
            let stops = (0...24).map { i in
                let u = Double(i) / 24, q = exp(-pow((u - f.sweep) / 0.20, 2))
                return Gradient.Stop(color: colour(mix(low, SIMD3(1, 0.985, 0.96), q)), location: u)
            }
            ctx.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x, y: foot - w * 0.5), endPoint: CGPoint(x: x + w, y: foot)))
            // Polished: brighter at the top edge, falling away towards the foot.
            let fall = (0...8).map { i in
                let u = Double(i) / 8
                return Gradient.Stop(color: Color(.sRGB, red: 0.078, green: 0.047, blue: 0.031, opacity: 0.42 * (1 - f.flight) * u * u * (3 - 2 * u)), location: u)
            }
            ctx.fill(path, with: .linearGradient(Gradient(stops: fall), startPoint: CGPoint(x: 0, y: foot - h), endPoint: CGPoint(x: 0, y: foot)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Before it's opened. A purchase says nothing here.
    @ViewBuilder private func asking(_ c: GoingProClock.Now, _ p: GoingProPlace) -> some View {
        let gone = 1 - Ease.part(c.t, 0, 0.3)
        if kind == .gift, gone > 0 {
            VStack(spacing: 10) {
                Text(first.isEmpty ? String(localized: "This is yours.") : String(localized: "\(first), this is yours."))
                    .goingProHeadline().modifier(Arrive(q: Ease.out(c.pre, 2.0, 2.8)))
                Text("Press and hold to open it").font(Typo.body).foregroundStyle(Ember.ink2).opacity(Ease.out(c.pre, 2.4, 3.0) * (1 - 0.7 * c.held))
            }
            .modifier(UnderCard(p: p))
            .opacity(gone)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("goingPro.gift")
        }
    }

    /// The type under the card, centred on it, and the one button.
    @ViewBuilder private func ending(headline h: Double, line l: Double, button b: Double, gone: Double, _ p: GoingProPlace) -> some View {
        VStack(spacing: 10) {
            Text(headline).goingProHeadline().modifier(Arrive(q: h)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("goingPro.headline")
            Text(line).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 330).modifier(Arrive(q: l))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsTall = $0 }
        .modifier(UnderCard(p: p))
        .opacity(1 - gone)
        .allowsHitTesting(false)
        // Not there at all until its moment: anything that reads the screen would find a button nobody can see or press.
        if b > 0, gone < 1 {
            EmberButton(title: button) { pressed() }
                .accessibilityIdentifier("goingPro.go")
                .frame(maxWidth: 504).padding(.horizontal, Theme.margin)
                .modifier(Arrive(q: b)).opacity(1 - gone)
                .allowsHitTesting(b > 0.5 && gone == 0)
                .position(x: p.size.width / 2, y: p.buttonTop + 26)
        }
    }

    private func pressed() {
        guard !list.isEmpty else { return done(nil) }
        if still { withAnimation(Weight.fade) { listing = true } } else { clock.leaving = true }
    }

    private func menu(_ t: Double, landing: NewsFeature?, _ p: GoingProPlace) -> some View {
        NewsList(features: list, time: t, landing: landing, insets: p.insets, thumbs: $thumbs) { done($0) }.allowsHitTesting(t > 0.5)
    }

    // MARK: Still

    @ViewBuilder private func end(_ p: GoingProPlace) -> some View {
        if listing {
            menu(9, landing: nil, p).transition(.opacity)
        } else {
            MetalCard(a: type, name: session.user?.displayName ?? "", spots: store.spotCount, solid: true)
                .frame(width: p.card.width).position(x: p.card.midX, y: p.card.midY)
            ending(headline: 1, line: 1, button: 1, gone: 0, p)
        }
    }
}

private extension Text {
    /// One headline size through the whole moment.
    func goingProHeadline() -> some View { typo(.large).foregroundStyle(Ember.ink).minimumScaleFactor(0.6).lineLimit(2) }
}

/// Comes up whole, a little from below.
private struct Arrive: ViewModifier {
    let q: Double
    func body(content: Content) -> some View { content.opacity(q).offset(y: 12 * (1 - q)) }
}

private struct UnderCard: ViewModifier {
    let p: GoingProPlace
    func body(content: Content) -> some View {
        content.multilineTextAlignment(.center)
            .frame(width: min(p.size.width - 40, 560))
            .frame(height: p.size.height - p.wordsTop, alignment: .top)
            .position(x: p.size.width / 2, y: p.wordsTop + (p.size.height - p.wordsTop) / 2)
    }
}

/// The launch screen, drawn again, to start from it without a cut.
struct LaunchLook: View {
    var body: some View {
        Color(uiColor: (UIColor(named: "LaunchGround") ?? .black).resolvedColor(with: UIScreen.main.traitCollection))
            .overlay { Image("LaunchMark").accessibilityHidden(true) }
            // One picture fading, not a ground and a mark each on their own, which dips to dark halfway.
            .compositingGroup()
            .ignoresSafeArea()
    }
}

/// Where things are on this screen: the card as big as the words and the button leave room for, all of it together.
struct GoingProPlace {
    let size: CGSize, insets: EdgeInsets, card: CGRect, wordsTop: CGFloat, buttonTop: CGFloat
    /// Points in one unit of the picture, which is drawn for a card 300 wide.
    var unit: CGFloat { card.width / 300 }

    init(size inner: CGSize, insets: EdgeInsets, words: CGFloat) {
        size = CGSize(width: inner.width + insets.leading + insets.trailing, height: inner.height + insets.top + insets.bottom)
        self.insets = insets
        buttonTop = size.height - max(insets.bottom, 12) - 20 - 52
        let top = insets.top + 16, room = buttonTop - top, gap: CGFloat = room < 600 ? 32 : 50
        let tall = max(150, min(room - gap - words - 24, size.width * 0.77 * 1.4, 560)), over = max(0, room - tall - gap - words)
        card = CGRect(x: (size.width - tall / 1.4) / 2, y: top + over * 0.3, width: tall / 1.4, height: tall)
        wordsTop = card.maxY + gap
    }
}

// MARK: - Time

/// Seconds since it began, and how far the hold has got. Moved on once a frame, and outside the view's state, so nothing redraws twice.
@MainActor
final class GoingProClock {
    /// The beats, from the moment it begins: the word lights, the card comes back, the word goes, it strikes, the type, the button.
    nonisolated static let word = 0.55, card = 2.35, go = 2.72, hit = 3.2, text = hit + 0.95, button = hit + 1.5
    nonisolated static let rest = CGPoint(x: 0.8, y: 0.1)

    struct Now { var pre = 0.0, t = 0.0, held = 0.0, out = 0.0, idle = 0.0, lamp = GoingProClock.rest }
    var down = false, leaving = false, aim = GoingProClock.rest
    private var now = Now(), last: Date?, waited = 0.0

    func at(_ date: Date, kind: GoingPro.Kind, ready: Bool) -> Now {
        defer { last = date }
        // A stall is waited out: it carries on from the frame it stopped on.
        guard ready, let last, date > last else { return now }
        let d = min(0.05, date.timeIntervalSince(last))
        now.lamp.x += (aim.x - now.lamp.x) * min(1, d * 5.6)
        now.lamp.y += (aim.y - now.lamp.y) * min(1, d * 5.6)
        if leaving { now.out += d }
        if now.t > 0 {
            now.t += d
            if now.t > Self.hit { now.idle += d }
            return now
        }
        now.pre += d
        if kind == .bought { if now.pre > 1.1 { now.t = 0.0001 }; return now }
        guard now.pre > 3 else { return now }
        waited += d
        now.held = min(1, max(0, now.held + (down || waited > 5 ? d / 1.05 : -d * 2.2)))
        if now.held >= 1 { now.t = 0.0001 }
        return now
    }
}

/// Everything on screen at one moment.
struct GoingProFrame {
    var picture = GoingProPicture()
    var card = CGRect.zero, corner: CGFloat = 20
    /// The purchase comes in from the offer; how far the tile has grown into the card; how much of the old card's light is left.
    var intro = 1.0, grown = 1.0, before = 0.0
    var pro = 0.0, top = 0.0, foot = 0.0, small = 1.0
    var word = 0.0, wordAt = CGPoint.zero, wordSize = 0.0, wordFace = 0.0, sweep = 0.0, halo = 0.0, flight = 0.0

    @MainActor init(clock c: GoingProClock.Now, kind: GoingPro.Kind, place p: GoingProPlace, thumb: CGRect?) {
        func S(_ t: Double, _ a: Double, _ b: Double) -> Double { let q = Ease.part(t, a, b); return q * q * (3 - 2 * q) }
        let gift = kind == .gift, t = c.t, u = p.unit, begun = t > 0, struck = t > GoingProClock.hit, since = t - GoingProClock.hit
        let C = GoingProClock.card, G = GoingProClock.go, H = GoingProClock.hit, W = GoingProClock.word
        intro = gift ? 1 : S(c.pre, 0.05, 0.5)
        grown = gift ? Ease.inOut(c.pre, 0.95, 1.75) : 1
        let out = Ease.inOut(c.out, 0, 0.75)

        // The card: there, gone into the dark, back in front of the light, struck.
        let back = S(t, C - 0.1, H - 0.1), flash = struck ? exp(-since * 3.4) : 0, shock = struck ? exp(-since * 7) * cos(since * 10) : 0
        let gone = begun ? S(t, 0, 0.5) : 0, seen = begun ? max(1 - gone, S(t, C - 0.05, C + 0.4)) : 1
        var size = begun ? (t < C - 0.05 ? Ease.mix(gift ? 0.988 : 1, 0.94, gone) : Ease.mix(0.90, 1, Ease.out(t, C - 0.05, H - 0.05))) : 1 - 0.012 * c.held
        size *= 1 - 0.030 * shock
        let full = p.card.insetBy(dx: p.card.width * (1 - size) / 2, dy: p.card.height * (1 - size) / 2)
        let tile = CGRect(x: p.size.width / 2 - 44, y: p.size.height / 2 - 44, width: 88, height: 88)
        card = grown < 1 ? Ease.rect(tile, full, grown) : full
        corner = Ease.mix(20, 22 * p.card.width / 360, grown)
        if out > 0, let thumb { card = Ease.rect(card, thumb, out); corner = Ease.mix(corner, 8, out) }
        let leaves = thumb == nil ? 1 - Ease.part(c.out, 0, 0.3) : 1 - Ease.part(c.out, 0.85, 1.25)

        // What's printed.
        let returns = S(t, H + 0.02, H + 0.3)
        before = gift ? 0 : begun ? (t < C ? 1 - gone : 0) : 1
        top = begun ? max(gift ? 0 : 1 - Ease.part(t, 0, 0.35), returns) : gift ? 0 : 1
        foot = struck ? S(t, H + 0.42, H + 0.8) : top
        pro = struck ? 1 : 0
        small = 1 - Ease.part(c.out, 0, 0.25)

        // Where the word lands: its own place in the logo.
        let at = GoingProWord.onCard, k = card.width / 360
        let landing = CGPoint(x: card.minX + at.centre.x * k, y: card.minY + at.centre.y * k)

        // The light on the metal: it comes in from the top left, settles, and never quite stops.
        let come = Ease.out(t, H + 0.1, H + 1.7)
        let lamp = struck ? CGPoint(x: Ease.mix(-0.1, c.lamp.x + 0.05 * sin(c.idle * 0.6), come), y: Ease.mix(-0.25, c.lamp.y + 0.03 * sin(c.idle * 0.8), come)) : GoingProClock.rest

        let breath = gift && !begun ? S(c.pre, 1.7, 2.5) * (0.30 + 0.05 * sin(c.pre * 2) + 0.85 * c.held) : 0, dies = 1 - S(t, 0, 0.45)
        picture.centre = CGPoint(x: card.midX / u, y: card.midY / u)
        picture.half = CGSize(width: card.width / 2 / u, height: card.height / 2 / u)
        picture.corner = corner / u
        picture.shows = (gift ? S(c.pre, 1.0, 1.05) * seen : seen) * leaves
        picture.behind = (begun ? max(back * (struck ? 0.16 + 0.84 * flash : 1), gift ? 1.15 * dies : 0) : breath) * (1 - out)
        picture.top = struck ? 0.5 : 0.75
        picture.strike = CGPoint(x: (landing.x - card.midX) / u, y: (landing.y - card.midY) / u)
        picture.spread = struck ? Ease.mix(6, 560, pow(Ease.part(t, H, H + 0.95), 0.8)) : 0
        picture.ring = struck ? 1 - Ease.part(t, H + 0.15, H + 0.9) : 0
        picture.flood = 0.52 * flash * S(t, H, H + 0.05)
        picture.rim = (begun ? max(back * (struck ? 0.22 + 0.9 * flash : 0.9), gift ? dies : 0) : breath * 0.9) * (1 - out * 0.7)
        picture.sealed = gift ? 1 : begun ? S(t, 0, 0.4) : 0
        picture.solid = struck ? 1 : 0
        picture.lamp = lamp
        picture.wordGlow = S(t, W + 0.1, W + 1) * (1 - S(t, C, G + 0.3))
        picture.turn = 0.9 * (1 - Ease.out(t, H + 0.1, H + 2.2)) + (lamp.x - 0.8) * 0.5

        // Pro.
        let middle = CGPoint(x: p.size.width / 2, y: p.card.midY + 68 * u)
        picture.word = CGPoint(x: middle.x / u, y: middle.y / u)
        guard begun, !struck else { return }
        let f = Ease.part(t, G, H)
        flight = f * f * f * (f * 0.4 + 0.6)
        word = S(t, W, W + 0.55)
        wordAt = CGPoint(x: Ease.mix(middle.x, landing.x, flight), y: Ease.mix(middle.y, landing.y, flight))
        let big = min(186 * u, (p.size.width - 44) / GoingProWord.shape.size.width / 1.03)
        wordSize = Ease.mix(big * Ease.mix(0.965, 1.03, Ease.part(t, W, G)), at.size * k, flight)
        wordFace = S(t, W + 0.55, G)
        sweep = Ease.mix(-0.5, 1.75, Ease.inOut(t, W + 0.15, G + 0.15))
        halo = 0.26 * S(t, W + 0.2, W + 1.1) * (1 - flight * 0.4)
    }
}
#endif
