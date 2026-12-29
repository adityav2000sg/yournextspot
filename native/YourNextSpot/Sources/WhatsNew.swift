#if !APPCLIP
import SwiftUI

// MARK: - What's new, the first time an updated Chili opens
//
// It starts on the launch screen, and the logo itself becomes the first new thing. Each one turns into the next, and the
// last settles into a short list, "New on the menu", where a tap opens the real thing. About twelve seconds; a tap moves
// it on and Skip goes to the list. Reduce Motion and VoiceOver get the list straight away.
//
// Every version needs an entry in `NewsRelease.all`: scripts/check-build.py fails without one. Newest first. Three
// features at most; someone who skipped versions sees the best of what they missed. A small update has a `note` instead.

/// One new thing: its words, its scene in the film, and where its row goes.
enum NewsFeature: String, CaseIterable {
    case card, trip, guide

    /// What's really in this build. A feature joins the day it's merged, so the film never shows something people can't open.
    static let built: Set<NewsFeature> = [.card, .trip, .guide]

    @MainActor var title: String {
        switch self {
        case .card: CardWear.hasFirst ? String(localized: "Your First Edition card") : String(localized: "Your card, lit up")
        case .trip: String(localized: "Say where you're going")
        case .guide: String(localized: "Your favourites, in one link")
        }
    }
    var line: String {
        switch self {
        case .card: String(localized: "The colour is your eating type.")
        case .trip: String(localized: "Chili builds the trip around your flights.")
        case .guide: String(localized: "Friends can open it even without Chili.")
        }
    }
    /// Under the title in the list: what a tap does.
    var action: String {
        switch self {
        case .card: String(localized: "See yours in Passport")
        case .trip: String(localized: "Plan a food trip")
        case .guide: String(localized: "Make your first guide")
        }
    }
    /// How long its scene runs, and how far in its words arrive.
    var length: Double { switch self { case .card: 3.05; case .trip: 3.3; case .guide: 3.2 } }
    var words: Double { self == .card ? 0.95 : 0.6 }

    @MainActor func open() {
        switch self {
        case .card: AppRouter.shared.tab = "passport"
        // Home, then the page where you say where you're going.
        case .trip: AppRouter.shared.tab = "home"; AppRouter.shared.openTrips = true
        // The city they know best, open to edit. Too few favourites yet: Passport, and what it takes.
        case .guide:
            AppRouter.shared.tab = "passport"
            guard let city = GuideStore.cities().first else {
                // Once Passport is there to read it over: its few seconds were running while this was still fading.
                Task { try? await Task.sleep(for: .seconds(0.6)); Store.shared.banner = String(localized: "Love three places in one city and you can make its guide.") }
                return
            }
            Task { try? await Task.sleep(for: .seconds(0.6)); AppRouter.shared.makeGuide = GuideRef(id: city) }
        }
    }
}

struct NewsRelease {
    /// A small update: the logo and one line, then Home.
    struct Note: Equatable { let title: String; let line: String }
    let version: String
    var features: [NewsFeature] = []
    var note: Note? = nil

    static let all: [NewsRelease] = [
        NewsRelease(version: "1.3.6", features: [.card, .trip, .guide]),
    ]

    /// What to show someone who last opened `seen` (nil: a version from before Chili kept track).
    static func show(since seen: String?, now: String) -> NewsShow? {
        let missed = all.filter { r in !AppNews.newer(r.version, than: now) && (seen.map { AppNews.newer(r.version, than: $0) } ?? true) }
        var features: [NewsFeature] = []
        for f in missed.flatMap(\.features) where NewsFeature.built.contains(f) && !features.contains(f) { features.append(f) }
        if !features.isEmpty { return NewsShow(features: Array(features.prefix(3))) }
        return missed.first?.note.map { NewsShow(features: [], note: $0) }
    }

    /// Settings: the latest one with something to see.
    static var latest: NewsShow? {
        all.lazy.map { $0.features.filter(NewsFeature.built.contains) }.first { !$0.isEmpty }.map { NewsShow(features: Array($0.prefix(3))) }
    }
}

struct NewsShow: Identifiable, Equatable {
    let id = UUID()
    let features: [NewsFeature]
    var note: NewsRelease.Note? = nil
}

// MARK: - The opening

struct NewsOpening: View {
    let show: NewsShow
    /// It has been seen, or skipped: it won't play again for this version.
    var seen: () -> Void = {}
    /// Done, with the feature they tapped, if they did.
    let close: (NewsFeature?) -> Void

    @EnvironmentObject private var store: Store
    @ObservedObject private var session = Session.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .largeTitle) private var wordsHeight: CGFloat = 204

    @State private var clock: NewsClock?
    @State private var skipped: Date?
    @State private var done = false
    @State private var guide = NewsGuide.example
    @State private var thumbs: [NewsFeature: CGRect] = [:]

    private var still: Bool { reduceMotion || UIAccessibility.isVoiceOverRunning }
    private static let lead = 1.15
    private static let beat = 0.35

    /// When each scene starts, and when the list does.
    private var begins: [Double] {
        var t = Self.lead, out = [t]
        for f in show.features { t += f.length; out.append(t) }
        return out
    }
    private var listAt: Double { begins.last ?? Self.lead }

    var body: some View {
        GeometryReader { g in
            let stage = NewsStage(size: g.size, insets: g.safeAreaInsets, words: wordsHeight)
            ZStack {
                Ember.char
                if let note = show.note { small(note, stage) } else { film(stage) }
            }
            .ignoresSafeArea()
        }
        .task { if show.features.contains(.guide) { guide = NewsGuide.yours(store: store, name: session.user?.displayName) ?? .example } }
        .task { await start() }
        .task(id: phase == .background) { await neverStuck() }
        // Opened by the system in the background: it waits until somebody is looking. Then a beat on the logo, because the
        // app is already active while its launch screen is still opening on top.
        .onChange(of: phase, initial: true) { _, p in
            #if DEBUG
            if Launch.has("-newsLate") { return }
            #endif
            if p == .active, clock == nil { clock = NewsClock(at: .now + (still ? 0 : Self.beat)) }
            // Time in another app doesn't count: the film carries on from where it was left.
            if p == .background { away = away ?? .now } else if let left = away {
                away = nil; back = .now
                clock?.wait(Date.now.timeIntervalSince(left), until: .now)
            }
        }
    }

    /// Nobody waits on a logo. Two seconds after the screen is up the film is moving, or Chili opens without it: once more on
    /// the next open, and if it's late then too, that's it for this version.
    private func neverStuck() async {
        guard phase != .background, !progress.moving else { return }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, !progress.moving else { return }
        let d = UserDefaults.standard, late = "whatsnew.late"
        if d.string(forKey: late) == AppNews.version { seen() } else { d.set(AppNews.version, forKey: late) }
        close(nil)
    }

    /// What has really been drawn, kept out of the view's state so noting it never redraws anything.
    private final class Progress {
        var moving = false
        /// Seconds of stalls waited out so far. Capped: on a phone too busy to keep up, the film drops frames instead of stopping.
        var waited = 0.0
    }
    @State private var progress = Progress()
    @State private var away: Date?
    @State private var back = Date.distantPast

    private func drew(_ t: Double, after a: Date, at b: Date) {
        #if DEBUG
        if Launch.has("-newsSlow") { Thread.sleep(forTimeInterval: 0.2) }
        #endif
        if t > 0.3 || skipped != nil { progress.moving = true }
        let gap = b.timeIntervalSince(a), more = min(gap, 1 - progress.waited)
        guard gap > 0.12, more > 0, away == nil, back < a else { return }
        progress.waited += more
        clock?.wait(more, until: b)
    }

    /// The card scene shows your own type, so the title holds for a moment if it's still on its way.
    private func start() async {
        if show.note != nil {
            while clock == nil { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return } }
            try? await Task.sleep(for: .seconds(still ? 3.5 : 2.6 + Self.beat))
            if !Task.isCancelled { seen(); close(nil) }
            return
        }
        guard !typeReady else { return }
        // On its own, so an answer that never comes holds nothing up: the title is on screen meanwhile.
        Task { await ArchetypeStore.shared.load() }
        let until = Date.now + 1.8
        while types.current == nil, Date.now < until, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        // Both at once, so no frame is ever drawn at the time that passed while it waited.
        if show.features.first == .card { clock?.resume(from: Self.lead) }
        typeReady = true
    }
    @State private var typeReady = ArchetypeStore.shared.current != nil

    // MARK: The film

    private func film(_ s: NewsStage) -> some View {
        TimelineView(.animation(paused: done)) { tl in
            let hold = show.features.first == .card && !typeReady && !still ? Self.lead : .infinity
            let t = min(hold, clock?.time(at: tl.date) ?? 0)
            // Settled: the clock has stopped, and the date it stopped on may be a frame or more behind.
            let list: Double = done ? 9 : skipped.map { max(0, tl.date.timeIntervalSince($0)) } ?? (t - listAt)
            // Skipped: whatever was on screen goes out where it stands.
            let shown = skipped == nil ? 1 : 1 - Ease.part(list, 0, 0.22)
            ZStack {
                NewsList(features: show.features, time: still ? 9 : list, landing: skipped == nil && !still ? show.features.last : nil, insets: s.insets, thumbs: $thumbs) { f in seen(); close(f) }
                    .opacity(still ? Ease.part(list, 0, 0.3) : 1)
                    .allowsHitTesting(list > 0.5)
                    .accessibilityHidden(list <= 0)
                if shown > 0, !still, !done {
                    scenes(t, s).opacity(shown).allowsHitTesting(false).accessibilityHidden(true)
                }
                if list < 0 {
                    Color.clear.contentShape(Rectangle()).onTapGesture { next() }.accessibilityHidden(true)
                }
                skip(t, list, s)
                lobby(t)
            }
            // A stall is waited out, up to a second in all: the film carries on from the frame it stopped on.
            .onChange(of: tl.date) { a, b in drew(t, after: a, at: b) }
            .onChange(of: list > 1.3) { _, over in if over { done = true; seen() } }
            .sensoryFeedback(trigger: landed(t)) { old, new in
                new <= old || skipped != nil || still ? nil : new == 1 ? .impact(weight: .heavy, intensity: 0.8) : .impact(flexibility: .soft, intensity: 0.7)
            }
        }
        .onChange(of: clock == nil, initial: true) { _, none in if !none, still { skipped = .now } }
    }

    /// How many scenes have settled: a thud for each.
    private func landed(_ t: Double) -> Int { begins.filter { t > $0 + 0.75 }.count }

    /// A tap: the scene on screen hurries to its end and the next one starts at its own pace.
    private func next() {
        let now = Date.now
        guard let t = clock?.time(at: now), let stop = begins.first(where: { $0 > t + 0.1 }) else { return }
        clock?.rush(to: stop, at: now)
    }

    private func skip(_ t: Double, _ list: Double, _ s: NewsStage) -> some View {
        Button { seen(); skipped = .now } label: {
            Text("Skip").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2)
                .padding(.horizontal, 20).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(list > 0 || still ? 0 : Ease.out(t, 0.5, 0.9))
        .disabled(list > 0 || still)
        .accessibilityHidden(list > 0 || still)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.top, s.top)
    }

    /// The launch screen follows the phone's setting and Chili follows yours: when they differ, its lights go down or up.
    private func lobby(_ t: Double) -> some View {
        LaunchLook()
            .opacity(still ? (skipped == nil ? 1 : 0) : 1 - Ease.part(t, 0.02, 0.3))
            .animation(still ? Weight.fade : nil, value: skipped == nil)
            .allowsHitTesting(false)
    }

    @ViewBuilder private func scenes(_ t: Double, _ s: NewsStage) -> some View {
        ForEach(Array(show.features.enumerated()), id: \.element) { i, f in
            let b = begins[i], end = begins[i + 1]
            // Only the scene that's on, and the one it's turning into.
            if t > b - 0.05, t < end + 1.4 {
                let before = i > 0 ? show.features[i - 1] : nil, after = i + 1 < show.features.count ? show.features[i + 1] : nil
                switch f {
                case .card: CardScene(t: t - b, out: t - end, stage: s, fromTile: i == 0, toPin: after == .trip, thumb: after == nil ? thumbs[f] : nil,
                                      type: types.current, name: session.user?.displayName ?? "", spots: store.spotCount)
                case .trip: TripFilmScene(t: t - b, out: t - end, stage: s, toGuide: after == .guide)
                case .guide: GuideScene(t: t - b, out: t - end, stage: s, guide: guide, fromTrip: before == .trip, thumb: after == nil ? thumbs[f] : nil)
                }
            }
            if t > b, t < end + 0.1 {
                words(f, t - b - f.words, gone: Ease.part(t, end - 0.25, end - 0.03), s)
            }
        }
        // On top: the red tile fades off the card that has grown underneath it.
        opening(t, s)
    }

    /// The launch mark's tile, `m` of the way to `to`. The card underneath grows inside the same edge.
    static func tile(_ m: Double, _ s: NewsStage, _ to: CGRect) -> CGRect {
        Ease.rect(CGRect(x: s.size.width / 2 - 44, y: s.size.height / 2 - 44, width: 88, height: 88), to, m)
    }
    static func tileCorner(_ m: Double, _ r: CGRect) -> CGFloat { Ease.mix(20, 22 * r.width / 360, m) }

    /// The launch mark with the title under it, then the mark's tile grows into the card.
    @ViewBuilder private func opening(_ t: Double, _ s: NewsStage) -> some View {
        let toCard = show.features.first == .card
        let m = Ease.inOut(t, Self.lead, Self.lead + 0.8)
        let from = CGRect(x: s.size.width / 2 - 44, y: s.size.height / 2 - 44, width: 88, height: 88)
        let to = toCard ? s.rect(CardScene.box) : from
        let r = Self.tile(m, s, to)
        let gone = toCard ? Ease.part(t, 1.52, 1.8) : Ease.part(t, Self.lead, Self.lead + 0.3)
        if toCard, t > Self.lead, t < 2.1 {
            RoundedRectangle(cornerRadius: Self.tileCorner(m, r), style: .continuous).fill(Ember.c(0x870F1D))   // design-ok: the red of the tile it covers
                .frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                .opacity(1 - Ease.part(t, 1.78, 2.1))
        }
        if gone < 1 {
            let y = Ease.mix(from.midY, to.minY + to.height * 0.405, m), side = 88 * Ease.mix(1, 2.75 * s.k, toCard ? m : 0)
            // The tile's own edge melts into the card growing behind it.
            let f = toCard ? Ease.part(t, Self.lead - 0.05, Self.lead + 0.3) : 0
            // The launch mark's own picture, large enough to stay sharp as it grows.
            Image("Logo").resizable().interpolation(.high).frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 20 * side / 88, style: .continuous))
                .mask {
                    Rectangle().fill(RadialGradient(colors: [.black, .black.opacity(1 - f)], center: .center, startRadius: side * 0.36, endRadius: side * 0.44))
                }
                .position(x: r.midX, y: y).opacity(1 - gone)
        }
        let title = Ease.part(t, 1.3, 1.52)
        if title < 1 {
            Text("New on the menu").newsHeadline().foregroundStyle(Ember.ink).multilineTextAlignment(.center)
                .textRenderer(RiseText(t: t - 0.3)).minimumScaleFactor(0.6)
                .padding(.horizontal, 24).frame(maxWidth: .infinity)
                .frame(height: 100, alignment: .top)
                .position(x: s.size.width / 2, y: s.size.height / 2 + 74 + 50)
                .opacity(1 - title)
        }
    }

    private func words(_ f: NewsFeature, _ t: Double, gone: Double, _ s: NewsStage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(f.title + ".").newsHeadline().foregroundStyle(Ember.ink).textRenderer(RiseText(t: t))
                .minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
            Text(f.line).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                .opacity(Ease.out(t, 0.18, 0.8)).offset(y: 10 * (1 - Ease.out(t, 0.18, 0.8)))
        }
        .frame(maxWidth: 350 * max(1, s.k), alignment: .leading)
        .frame(width: max(0, s.size.width - Theme.margin * 2), alignment: s.wide ? .center : .leading)
        .frame(height: s.wordsHeight, alignment: .top)
        .position(x: s.size.width / 2, y: s.wordsTop + s.wordsHeight / 2)
        .opacity(1 - gone)
    }

    // MARK: A small update

    private func small(_ note: NewsRelease.Note, _ s: NewsStage) -> some View {
        TimelineView(.animation) { tl in
            let t = still ? 9 : clock?.time(at: tl.date) ?? 0
            ZStack {
                Image("LaunchMark").position(x: s.size.width / 2, y: s.size.height / 2).accessibilityHidden(true)
                VStack(spacing: 12) {
                    Text(note.title).newsHeadline().foregroundStyle(Ember.ink).textRenderer(RiseText(t: t - 0.3)).minimumScaleFactor(0.6)
                    Text(note.line).font(Typo.body).foregroundStyle(Ember.ink2).opacity(Ease.out(t, 0.5, 1.1))
                }
                .multilineTextAlignment(.center).padding(.horizontal, 24)
                .frame(width: s.size.width, height: s.size.height / 2 - 74, alignment: .top)
                .position(x: s.size.width / 2, y: s.size.height * 0.75 + 37)
                lobby(t)
            }
            .onChange(of: t > 0.3, initial: true) { _, on in if on { progress.moving = true } }
        }
        .contentShape(Rectangle())
        .onTapGesture { seen(); close(nil) }
        .accessibilityElement(children: .combine)
    }
}

/// Fades out, and takes no taps from the moment it starts to: Home is already there underneath.
struct FadeAway: ViewModifier {
    let going: Bool
    func body(content: Content) -> some View { content.opacity(going ? 0 : 1).allowsHitTesting(!going) }
}

private extension Text {
    /// Bricolage at the size of a tab's title.
    func newsHeadline() -> Text { typo(.large) }
}

// MARK: - Time and place

/// Seconds into the film. A tap makes it hurry to a moment, then carry on at its own pace.
struct NewsClock {
    private var t0 = 0.0, d0: Date, stop = 0.0, rate = 1.0
    init(at d: Date) { d0 = d }

    func time(at d: Date) -> Double {
        let dt = max(0, d.timeIntervalSince(d0))
        guard rate > 1 else { return t0 + dt }
        let took = (stop - t0) / rate
        return dt < took ? t0 + dt * rate : stop + dt - took
    }
    mutating func rush(to s: Double, at d: Date) {
        let t = time(at: d)
        self = NewsClock(at: d)
        t0 = t; stop = s; rate = max(1, (s - t) / 0.28)
    }
    /// The seconds up to `d` that nobody saw don't count.
    mutating func wait(_ s: Double, until d: Date) { d0 += min(s, max(0, d.timeIntervalSince(d0))) }
    /// After holding still at `t`.
    mutating func resume(from t: Double) {
        guard time(at: .now) > t else { return }
        self = NewsClock(at: .now)
        t0 = t
    }
}

enum Ease {
    static func part(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    static func out(_ t: Double, _ a: Double, _ b: Double) -> Double { 1 - pow(1 - part(t, a, b), 4) }
    static func inOut(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let p = part(t, a, b)
        return p < 0.5 ? 8 * pow(p, 4) : 1 - pow(-2 * p + 2, 4) / 2
    }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    static func rect(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        CGRect(x: mix(a.minX, b.minX, p), y: mix(a.minY, b.minY, p), width: mix(a.width, b.width, p), height: mix(a.height, b.height, p))
    }
}

/// The scenes are drawn in a 390 x 460 box, fitted above the words on any phone or iPad.
struct NewsStage {
    let size: CGSize
    let insets: EdgeInsets
    let top: CGFloat
    let wordsTop: CGFloat, wordsHeight: CGFloat
    let k: CGFloat
    private let x0: CGFloat, y0: CGFloat

    init(size inner: CGSize, insets: EdgeInsets, words: CGFloat) {
        size = CGSize(width: inner.width + insets.leading + insets.trailing, height: inner.height + insets.top + insets.bottom)
        self.insets = insets
        top = insets.top
        wordsHeight = min(words, size.height * 0.42)
        let room = max(200, size.height - insets.top - 40 - wordsHeight - max(insets.bottom, 12))
        k = min(size.width / 390, room / 460, 1.35)
        x0 = (size.width - 390 * k) / 2
        // On a tall phone or an iPad the picture and its words stay together, in the middle.
        y0 = insets.top + 40 + max(0, (room - 460 * k) / 2)
        wordsTop = y0 + 460 * k + 16
    }
    var wide: Bool { size.width > 500 }
    func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x0 + x * k, y: y0 + y * k) }
    func rect(_ r: CGRect) -> CGRect { CGRect(x: x0 + r.minX * k, y: y0 + r.minY * k, width: r.width * k, height: r.height * k) }
}

/// Each line rises into place from behind its own edge.
struct RiseText: TextRenderer {
    let t: Double
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for (i, line) in layout.enumerated() {
            let p = Ease.out(t, Double(i) * 0.07, 0.65 + Double(i) * 0.07)
            guard p > 0 else { continue }
            let r = line.typographicBounds.rect.insetBy(dx: -8, dy: 0)
            var c = ctx
            if p < 1 { c.clip(to: Path(r)) }
            c.translateBy(x: 0, y: (1 - p) * r.height * 1.1)
            c.draw(line)
        }
    }
}

// MARK: - The card

private struct CardScene: View {
    static let box = CGRect(x: 55, y: 10, width: 280, height: 392)
    let t: Double, out: Double
    let stage: NewsStage
    let fromTile: Bool, toPin: Bool
    let thumb: CGRect?
    let type: ArchetypeStore.Archetype?
    let name: String
    let spots: Int
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""

    var body: some View {
        // Not signed in, or no answer from the server: Chili's own red, with no type claimed.
        let a = type ?? .init(key: "street", title: "", line: "", mix: nil, facts: nil, card: nil)
        let worn = CardWear.worn(finishKey, own: a.key), finish = CardWear.finish(worn, own: a.key, card: a.card)
        let home = stage.rect(Self.box)
        let pin = stage.point(TripFilmScene.milan.x, TripFilmScene.milan.y)
        let target = toPin ? CGRect(x: pin.x - 5, y: pin.y - 7, width: 10, height: 14) : thumb ?? home
        let r = Ease.rect(home, target, toPin ? Ease.inOut(out, -0.1, 0.62) : Ease.inOut(out, 0, 0.75))
        let scale = r.width / home.width
        // Under the tile it's simply there, cut to the tile's edge until that has grown to the card's.
        let seen = fromTile ? (t > 0.45 ? 1 : 0) : Ease.part(t, 0.45, 0.85)
        let m = fromTile ? Ease.inOut(t, 0, 0.8) : 1, edge = NewsOpening.tile(m, stage, home)
        let gone = toPin ? Ease.part(out, 0.5, 0.64) : thumb == nil ? Ease.part(out, 0, 0.3) : Ease.part(out, 0.85, 1.25)
        ZStack {
            finish.base
            // The C lights up along its own stroke, from the top round to the tail.
            CardArt(key: worn, finish: finish).mask { Self.sweep(Ease.inOut(t, 0.47, 1.55)) }
            // The same picture with its words, once the light has gone all the way round. The row's small picture has none,
            // so they leave on the way down to it.
            MetalCard(a: a, name: name, spots: spots, glow: 0).opacity(Ease.part(t, 1.2, 1.7) * (thumb == nil ? 1 : 1 - Ease.part(out, 0.1, 0.45)))
        }
        .frame(width: home.width, height: home.height)
        .mask {
            RoundedRectangle(cornerRadius: NewsOpening.tileCorner(m, edge), style: .continuous)
                .frame(width: edge.width, height: edge.height).position(x: edge.midX - home.minX, y: edge.midY - home.minY)
        }
        .shadow(color: Ember.shadow.opacity(0.3 * Ease.part(t, 0.45, 0.85)), radius: 24, y: 14)
        .scaleEffect(scale)
        .position(x: r.midX, y: r.midY)
        .opacity(seen * (1 - gone))
    }

    private static func sweep(_ q: Double) -> some View {
        let soft = 70.0, h = q * (300 + soft)
        // The gap by the tip lights last, both sides of it exactly as bright, so no edge is left standing in the dark.
        let tip = Color.black.opacity(Ease.part(h, 300, 300 + soft))
        return AngularGradient(stops: [.init(color: tip, location: 0), .init(color: tip, location: max(0, 300 - h) / 360),
                                       .init(color: .black, location: min(300, max(0, 300 - h + soft)) / 360), .init(color: .black, location: 300.0 / 360),
                                       .init(color: tip, location: 330.0 / 360), .init(color: tip, location: 1)],
                               center: UnitPoint(x: 0.5, y: 0.405), startAngle: .degrees(-30), endAngle: .degrees(330))
    }
}

// MARK: - The trip

struct TripFilmScene: View {
    let t: Double, out: Double
    let stage: NewsStage
    let toGuide: Bool

    private static func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 189 + x * 0.6, y: 216 + y * 0.6) }
    static let milan = place(-161.8, -242.5), rome = place(10.2, 6.8)
    /// Photo, whether it's in Rome, and where it sits from its city.
    static let pins: [(String, Bool, Double, Double)] = [("News-tiramisu", false, -52, 38), ("News-plates", false, 8, 46), ("News-pizza", true, 34, -40),
                                                         ("News-pasta", true, 62, 10), ("News-bar", true, 30, 56), ("News-coffee", true, -30, 52)]
    static func at(_ i: Int) -> CGPoint {
        let p = pins[i], c = p.1 ? rome : milan
        return CGPoint(x: c.x + p.2, y: c.y + p.3)
    }

    var body: some View {
        let k = stage.k, gone = 1 - Ease.part(out, 0, 0.35), a = stage.point(Self.milan.x, Self.milan.y), b = stage.point(Self.rome.x, Self.rome.y)
        ZStack {
            let draw = Ease.inOut(t, 0.42, 1.35), fill = Ease.part(t, 0.8, 1.35)
            let move = CGAffineTransform(a: 0.6 * k, b: 0, c: 0, d: 0.6 * k, tx: stage.point(189, 216).x, ty: stage.point(189, 216).y)
            ForEach(ItalyShape.parts.indices, id: \.self) { i in
                let p = ItalyShape.parts[i].applying(move)
                p.fill(Ember.deckA).opacity(fill)
                p.trim(from: 0, to: draw).stroke(Ember.ink.opacity(0.75), style: .init(lineWidth: 1, lineJoin: .round))
            }
            Path { p in p.move(to: a); p.addQuadCurve(to: b, control: CGPoint(x: a.x + 82 * k, y: a.y + 46 * k)) }
                .trim(from: 0, to: Ease.inOut(t, 1.15, 1.95))
                .stroke(Ember.ember, style: .init(lineWidth: 3, lineCap: .round))
                .opacity(t > 1.16 ? 1 : 0)
            dot(a, Ease.part(t, 0.45, 0.6)); dot(b, Ease.out(t, 1.75, 2.0))
            city("Milan", CGPoint(x: a.x + 16 * k, y: a.y - 24 * k), .leading).opacity(Ease.out(t, 1.0, 1.4))
            city("Rome", CGPoint(x: b.x - 12 * k, y: b.y + 12 * k), .trailing).opacity(Ease.out(t, 1.8, 2.2))
        }
        .opacity(gone)
        ForEach(Self.pins.indices, id: \.self) { i in
            let from = (Self.pins[i].1 ? 1.85 : 1.05) + Double(i % 3) * 0.07, s = Ease.out(t, from, from + 0.5), c = Self.at(i), p = stage.point(c.x, c.y)
            // Rome's four go on into the guide, which draws them from here.
            let left = toGuide && Self.pins[i].1 ? (out > 0 ? 1 : 0) : Ease.part(out, 0, 0.25)
            NewsPin(image: Self.pins[i].0, side: 46 * k * s, round: 1).position(p).opacity(s > 0 ? 1 - left : 0)
        }
    }

    private func dot(_ p: CGPoint, _ s: Double) -> some View {
        Circle().fill(Ember.ink).frame(width: 10 * stage.k, height: 10 * stage.k).scaleEffect(s).position(p)
    }
    private func city(_ name: LocalizedStringKey, _ p: CGPoint, _ side: Alignment) -> some View {
        Text(name).font(.system(size: 15 * stage.k, weight: .semibold)).foregroundStyle(Ember.ink)
            .frame(width: 90, alignment: side).position(x: p.x + (side == .leading ? 45 : -45), y: p.y)
    }
}

/// A photo that's a round pin (`round` 1) or a small rounded tile (0).
private struct NewsPin: View {
    var image: String? = nil
    var photo: UIImage? = nil
    var kind: Experience = .restaurant
    let side: CGFloat
    let round: Double
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * Ease.mix(0.24, 0.5, round), style: round > 0.99 ? .circular : .continuous)
        Group {
            if let photo { Image(uiImage: photo).resizable().scaledToFill() }
            else if let image { Image(image).resizable().scaledToFill() }
            else { PlaceTile(experience: kind, corner: 0) }
        }
        .frame(width: max(0, side), height: max(0, side))
        .clipShape(shape)
        .overlay { shape.strokeBorder(Ember.cream, lineWidth: 2 * round) }
        .shadow(color: Ember.shadow.opacity(0.35 * round), radius: 7, y: 4)
    }
}

// MARK: - The guide

/// The guide the film makes: your own best-covered city when you have four spots and a photo there, else a made-up one.
struct NewsGuide {
    struct Row { let name: String; let kind: Experience; var photo: UIImage? = nil; var image: String? = nil }
    let title: String
    var cover: UIImage? = nil
    let rows: [Row]

    static let example = NewsGuide(title: String(localized: "Four days in Rome"), rows: [
        .init(name: "Bonci", kind: .restaurant, image: "News-pizza"), .init(name: "Da Enzo", kind: .restaurant, image: "News-pasta"),
        .init(name: "Drink Kong", kind: .bar, image: "News-bar"), .init(name: "Faro", kind: .coffee, image: "News-coffee")])

    @MainActor static func yours(store: Store, name: String?) -> NewsGuide? {
        guard let first = name?.split(separator: " ").first.map(String.init), !first.isEmpty else { return nil }
        // Never one you kept to yourself, though nobody else sees this.
        let all = store.visits.filter { !$0.isJustMe && !$0.place.city.isEmpty }
        // Only what you'd send a friend to, as in the real guide: somewhere you've gone off since doesn't count.
        let good = Set(Dictionary(grouping: all, by: \.place.id).compactMap { id, vs in
            (vs.max { $0.visitDate < $1.visitDate }?.rating.rawValue ?? 0) >= GuideDraft.lowest ? id : nil
        })
        let visits = all.filter { good.contains($0.place.id) && $0.rating.rawValue >= GuideDraft.lowest }
        let cities = Dictionary(grouping: visits, by: \.place.city)
        guard let best = cities.max(by: { Set($0.value.map(\.place.id)).count < Set($1.value.map(\.place.id)).count }) else { return nil }
        // Spots with your photo first, best verdict first.
        var seen = Set<String>()
        let spots = best.value.sorted { ($0.photoFiles.isEmpty ? 0 : 1, $0.rating.rawValue) > ($1.photoFiles.isEmpty ? 0 : 1, $1.rating.rawValue) }
            .filter { seen.insert($0.place.id).inserted }
        guard spots.count >= 4, let f = spots[0].photoFiles.first, let cover = PhotoCache.image(f, maxSide: 1000) else { return nil }
        return NewsGuide(title: String(localized: "\(first)'s \(best.key)"), cover: cover,
                         rows: spots.prefix(4).map { .init(name: $0.place.name, kind: $0.place.experience, photo: $0.photoFiles.first.flatMap(PhotoCache.thumb)) })
    }
}

private struct GuideScene: View {
    let t: Double, out: Double
    let stage: NewsStage
    let guide: NewsGuide
    let fromTrip: Bool
    let thumb: CGRect?

    private static let start = CGRect(x: 45, y: 38, width: 300, height: 432), page = CGRect(x: 45, y: 10, width: 300, height: 446)
    private static let sent = CGRect(x: 122, y: 60, width: 240, height: 214)

    var body: some View {
        let k = stage.k
        let grow = Ease.inOut(t, 0.05, 0.8), send = Ease.inOut(t, 1.35, 2.0), land = thumb == nil ? 0 : Ease.inOut(out, 0, 0.75)
        let r = Ease.rect(stage.rect(Ease.rect(Ease.rect(Self.start, Self.page, grow), Self.sent, send)), thumb ?? .zero, land)
        let cover = Ease.mix(Ease.mix(168, 146, send) * k, r.height, land)
        let gone = thumb == nil ? Ease.part(out, 0, 0.3) : Ease.part(out, 0.85, 1.25)
        let text = 1 - Ease.part(out, 0, 0.3), rows = 1 - Ease.part(t, 1.35, 1.6)
        ZStack(alignment: .topLeading) {
            Ember.solidGlass
            picture.frame(width: r.width, height: cover).clipped()
            VStack(alignment: .leading, spacing: 2 * k) {
                Text(guide.title).font(Typo.fixedDisplay(24 * k)).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)   // design-ok: a miniature, drawn to the scale of its picture
                Text("Four places to start with").font(.system(size: 13 * k)).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: max(0, r.width - 36 * k), alignment: .leading)
            .offset(x: 18 * k, y: cover + 12 * k).opacity(text)
            ForEach(guide.rows.indices, id: \.self) { i in
                let q = Ease.out(t, 0.65 + Double(i) * 0.05, 1.05 + Double(i) * 0.05)
                let name = Text(guide.rows[i].name).font(.system(size: 15 * k, weight: .semibold)).foregroundStyle(Ember.ink)
                // A long name takes both lines, so none is ever cut short.
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 0) {
                        name
                        Text(loc(guide.rows[i].kind.single)).font(.system(size: 13 * k)).foregroundStyle(Ember.ink2)
                    }
                    .lineLimit(1)
                    name.lineLimit(2).minimumScaleFactor(0.5)
                }
                .frame(width: 204 * k, height: 40 * k, alignment: .leading)
                .offset(x: 78 * k, y: (242 + Double(i) * 47) * k).opacity(q * rows)
            }
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Ease.mix(Ease.mix(30, 22, send) * k, NewsList.thumbCorner, land), style: .continuous))
        .shadow(color: Ember.shadow.opacity(0.3 * (1 - land)), radius: 24, y: 14)
        .position(x: r.midX, y: r.midY)
        .opacity(Ease.part(t, 0.2, 0.6) * (1 - gone))
        .dynamicTypeSize(.large)   // a picture of a page: its lettering stays in proportion

        ForEach(guide.rows.indices, id: \.self) { i in
            // From the map, round, into its row. With no map before it, it fades in where it belongs.
            let q = fromTrip ? Ease.inOut(t, 0.05 + Double(i) * 0.03, 0.8 + Double(i) * 0.03) : 1
            let a = TripFilmScene.at(i + 2), row = guide.rows[i]
            let p = stage.point(Ease.mix(a.x, 85, q), Ease.mix(a.y, 272 + Double(i) * 47, q))
            let shown = fromTrip ? (t > 0 ? 1 : 0) : Ease.out(t, 0.55 + Double(i) * 0.05, 0.95 + Double(i) * 0.05)
            ZStack {
                NewsPin(image: row.image, photo: row.photo, kind: row.kind, side: Ease.mix(46, 40, q) * k, round: 1 - q)
                // The trip's example photo turns into yours on the way.
                if fromTrip, row.image == nil, q < 1 {
                    NewsPin(image: TripFilmScene.pins[i + 2].0, side: Ease.mix(46, 40, q) * k, round: 1 - q).opacity(1 - Ease.part(q, 0.2, 0.8))
                }
            }
            .position(p).opacity(shown * rows)
        }

        let said = Ease.out(t, 2.15, 2.55)
        Text("Saving every one of these").font(.system(size: 17 * k)).foregroundStyle(Ember.ink)
            .padding(.horizontal, 16 * k).padding(.vertical, 11 * k)
            .background(Ember.deckA, in: RoundedRectangle(cornerRadius: 22 * k, style: .continuous))
            .scaleEffect(Ease.mix(0.8, 1, said), anchor: .bottomLeading)
            .frame(width: 334 * k, alignment: .leading)
            .position(stage.point(195, 316))
            .opacity(said * (1 - Ease.part(out, -0.05, 0.15)))
            .dynamicTypeSize(.large)
    }

    @ViewBuilder private var picture: some View {
        if let c = guide.cover { Image(uiImage: c).resizable().scaledToFill() } else { Image("News-rome").resizable().scaledToFill() }
    }
}

// MARK: - The list it settles into

struct NewsList: View {
    static let thumbCorner: CGFloat = 8
    let features: [NewsFeature]
    /// Seconds since it started; the rows come up one after another.
    let time: Double
    /// The scene whose picture is still flying to its row: the row leaves room for it.
    let landing: NewsFeature?
    /// The film fills the whole screen, edge to edge, so the list keeps clear of the clock and the home bar itself. Handed
    /// down, never asked of the window: that lays the screen out again halfway through drawing it, and the list froze.
    let insets: EdgeInsets
    @Binding var thumbs: [NewsFeature: CGRect]
    let open: (NewsFeature?) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("New on the menu").newsHeadline().foregroundStyle(Ember.ink).textRenderer(RiseText(t: time - 0.3))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 24)
                // Only one thing new: a proper picture of it, not one small row on an empty page.
                if features.count == 1, let f = features.first { Button { open(f) } label: { alone(f) }.buttonStyle(.pressable) }
                ForEach(Array((features.count == 1 ? [] : features).enumerated()), id: \.element) { i, f in
                    let q = Ease.out(time, 0.35 + Double(i) * 0.08, 1 + Double(i) * 0.08)
                    if i > 0 { Hairline().opacity(Ease.out(time, 0.5, 1)) }
                    Button { open(f) } label: { row(f, q) }.buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 48).padding(.bottom, 24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            let q = Ease.out(time, 0.55, 1.1)
            // Not there until its turn, only its room: hidden behind the film, VoiceOver still found it.
            ZStack {
                Color.clear.frame(height: 54)
                if q > 0 { EmberButton(title: String(localized: "Open Chili"), height: 54) { open(nil) } }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 12).frame(maxWidth: 560)
            .opacity(q).offset(y: 16 * (1 - q))
        }
        .safeAreaPadding(insets)
    }

    private func alone(_ f: NewsFeature) -> some View {
        let q = Ease.out(time, 0.35, 1)
        return VStack(alignment: .leading, spacing: 20) {
            NewsThumb(feature: f)
                .frame(width: 220, height: 308).clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                .shadow(color: Ember.shadow.opacity(0.2 * q), radius: 20, y: 12)
                .opacity(landing == f && time < 0.8 ? 0 : q)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in if time < 1.28 { thumbs[f] = r } }
                .frame(maxWidth: .infinity)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(f.title).typo(.section).foregroundStyle(Ember.ink)
                    Text(f.action).font(.system(.body)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                EmberChevron()
            }
            .opacity(q).offset(y: 16 * (1 - q))
        }
        .multilineTextAlignment(.leading).contentShape(Rectangle())
    }

    private func row(_ f: NewsFeature, _ q: Double) -> some View {
        // The words beside the picture that's still flying wait until it's out of their way.
        let words = landing == f ? Ease.out(time, 0.62, 1.15) : q
        return HStack(spacing: 24) {
            NewsThumb(feature: f)
                .frame(width: 60, height: 84).clipShape(RoundedRectangle(cornerRadius: Self.thumbCorner, style: .continuous))
                // Drawn at this size it's smoother than the big one shrunk, so it's there underneath while that one fades.
                .opacity(landing == f && time < 0.8 ? 0 : q)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in if time < 1.28 { thumbs[f] = r } }
            VStack(alignment: .leading, spacing: 4) {
                Text(f.title).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(f.action).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .opacity(words).offset(y: 16 * (1 - words))
            Spacer(minLength: 0)
            EmberChevron().opacity(words)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 12).contentShape(Rectangle())
    }
}

/// A row's small picture: where each scene ended.
private struct NewsThumb: View {
    let feature: NewsFeature
    @ObservedObject private var types = ArchetypeStore.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    var body: some View {
        Group {
            switch feature {
            case .card:
                let own = types.current?.key ?? "street", worn = CardWear.worn(finishKey, own: own)
                CardArt(key: worn, finish: CardWear.finish(worn, own: own, card: types.current?.card))
            case .trip:
                Canvas { c, size in
                    let k = size.width / 680
                    c.translateBy(x: size.width / 2 - 14 * k, y: size.height / 2 - 9 * k)
                    c.scaleBy(x: k, y: k)
                    for p in ItalyShape.parts { c.fill(p, with: .color(Ember.deckA)); c.stroke(p, with: .color(Ember.ink.opacity(0.7)), lineWidth: 8) }
                    c.stroke(Path { p in p.move(to: CGPoint(x: -161.8, y: -242.5)); p.addQuadCurve(to: CGPoint(x: 10.2, y: 6.8), control: CGPoint(x: -25, y: -166)) },
                             with: .color(Ember.ember), style: .init(lineWidth: 26, lineCap: .round))
                }
            case .guide: NewsGuideThumb()
            }
        }
        .accessibilityHidden(true)
    }
}

private struct NewsGuideThumb: View {
    @EnvironmentObject private var store: Store
    @State private var cover: UIImage?
    var body: some View {
        Color.clear.overlay {
            if let cover { Image(uiImage: cover).resizable().scaledToFill() } else { Image("News-rome").resizable().scaledToFill() }
        }
        .clipped()
        .task { cover = NewsGuide.yours(store: store, name: Session.shared.user?.displayName)?.cover }
    }
}

/// Italy, simplified: the mainland, Sardinia, Sicily and Elba, about 600 x 730 around the middle (Natural Earth, public domain).
enum ItalyShape {
    static let parts: [Path] = outlines.map { line in
        Path { p in
            p.addLines(line.split(separator: ",").compactMap { s in
                let n = s.split(separator: " ").compactMap { Double($0) }
                return n.count == 2 ? CGPoint(x: n[0], y: n[1]) : nil
            })
            p.closeSubpath()
        }
    }
    private static let outlines = [
        "-275 -275,-271 -272,-268 -271,-255 -274,-248 -279,-242 -278,-239 -275,-232 -274,-229 -279,-224 -280,-222 -286,-218 -289,-217 -294,-220 -298,-209 -306,-207 -310,-203 -312,-200 -309,-201 -296,-197 -295,-192 -289,-182 -286,-180 -285,-184 -279,-178 -276,-176 -272,-177 -268,-172 -267,-168 -273,-173 -277,-171 -279,-172 -283,-169 -284,-168 -288,-160 -296,-157 -303,-159 -311,-157 -315,-153 -315,-152 -313,-149 -315,-149 -307,-144 -301,-136 -300,-134 -304,-132 -304,-124 -306,-122 -305,-117 -295,-116 -295,-111 -298,-115 -303,-112 -308,-118 -311,-118 -317,-115 -322,-110 -324,-107 -323,-107 -320,-104 -319,-96 -318,-96 -324,-99 -325,-100 -327,-96 -340,-92 -339,-86 -340,-81 -338,-82 -335,-68 -334,-65 -337,-63 -344,-59 -347,-51 -349,-46 -348,-43 -350,-29 -348,-6 -356,-5 -354,-10 -350,-9 -344,-2 -341,-1 -335,2 -334,5 -328,13 -326,23 -325,28 -323,44 -321,49 -319,61 -319,73 -316,72 -312,68 -311,55 -300,58 -295,61 -296,70 -293,69 -289,63 -285,61 -280,63 -278,68 -279,69 -278,66 -268,77 -262,83 -254,81 -251,73 -252,78 -253,75 -255,74 -259,66 -265,64 -263,65 -262,57 -257,56 -258,59 -259,58 -261,56 -262,48 -265,44 -263,43 -264,43 -262,41 -261,40 -259,44 -259,41 -255,34 -254,25 -249,6 -241,7 -244,9 -244,9 -245,11 -244,15 -249,12 -247,11 -250,8 -248,8 -246,5 -248,7 -245,1 -244,-2 -241,-4 -232,-7 -232,-6 -228,-4 -230,-4 -224,-2 -224,0 -226,2 -217,0 -219,0 -216,3 -215,4 -211,4 -215,10 -208,11 -209,12 -208,8 -197,7 -203,6 -202,5 -198,7 -197,5 -195,0 -199,-2 -198,-2 -187,4 -158,19 -141,33 -134,50 -119,61 -113,63 -114,69 -109,80 -79,86 -56,92 -42,118 -16,125 -12,127 -6,140 -1,149 5,164 7,194 4,200 6,202 8,202 15,187 27,189 37,223 56,248 64,259 71,269 82,278 85,294 93,294 95,297 94,299 101,309 108,319 121,323 133,318 141,317 153,314 154,300 146,296 140,297 137,295 136,297 133,293 128,292 122,289 120,271 119,265 117,255 111,257 109,256 107,260 107,261 105,254 106,253 104,247 104,243 106,224 134,225 142,219 151,218 156,221 164,225 166,233 167,237 171,253 182,250 191,252 195,251 204,252 207,255 208,254 213,250 217,242 214,236 216,222 225,220 231,222 250,217 256,210 259,201 270,197 284,193 286,180 285,176 283,174 279,175 277,173 274,173 265,183 259,187 247,188 241,184 236,184 234,193 229,200 229,202 228,204 217,197 205,194 186,192 179,186 171,182 161,181 148,173 135,168 135,162 140,156 137,154 138,154 135,147 128,143 128,136 123,137 117,140 115,140 112,133 98,129 93,121 95,118 97,114 96,106 100,106 96,113 91,113 89,104 81,100 82,99 84,93 82,93 85,91 85,90 76,84 68,81 60,74 52,67 52,66 53,66 55,65 56,51 49,39 54,35 47,31 42,18 37,17 39,8 26,2 20,-3 19,-8 7,-15 0,-20 -3,-25 -2,-33 -19,-48 -28,-57 -29,-58 -26,-62 -27,-63 -30,-59 -31,-58 -34,-59 -39,-61 -39,-71 -52,-82 -56,-79 -63,-81 -65,-87 -67,-92 -66,-93 -65,-94 -66,-95 -69,-93 -72,-91 -80,-92 -87,-97 -97,-103 -103,-107 -129,-109 -134,-115 -142,-120 -144,-122 -143,-128 -148,-129 -146,-128 -145,-128 -143,-146 -157,-149 -157,-160 -165,-161 -161,-166 -166,-184 -170,-199 -161,-202 -154,-210 -149,-216 -139,-215 -137,-220 -133,-239 -125,-250 -125,-250 -132,-240 -145,-242 -150,-242 -152,-258 -149,-273 -157,-277 -157,-282 -165,-282 -169,-280 -170,-284 -177,-278 -184,-278 -188,-273 -188,-275 -198,-289 -204,-290 -211,-294 -212,-296 -217,-289 -221,-284 -219,-278 -225,-273 -225,-270 -228,-271 -233,-267 -239,-277 -246,-278 -255,-285 -259,-287 -264,-286 -268,-278 -270,-275 -275",
        "168 259,174 262,170 264,167 274,152 297,150 308,146 315,146 326,154 332,154 334,153 333,152 335,152 333,151 333,151 338,153 339,153 342,156 343,155 347,158 349,155 350,155 352,149 355,145 364,147 373,145 374,142 371,140 372,134 369,129 371,119 365,114 365,108 352,99 344,93 342,83 343,74 338,66 331,58 328,46 316,37 315,34 310,19 311,15 305,11 303,7 294,9 292,10 278,14 275,16 276,19 272,21 272,22 267,27 275,31 278,40 274,39 270,42 267,47 268,53 265,56 268,57 273,63 272,65 277,70 280,78 282,90 277,93 278,103 279,115 277,122 274,127 269,136 267,145 271,150 269,153 261,153 265,156 266,168 259",
        "-130 101,-129 103,-130 108,-139 122,-138 130,-134 134,-136 143,-134 145,-136 148,-138 176,-140 186,-139 189,-141 191,-141 197,-145 203,-146 201,-149 201,-156 195,-160 194,-163 197,-171 192,-170 194,-167 194,-171 200,-169 206,-170 210,-179 219,-186 215,-190 220,-190 218,-192 217,-192 214,-193 213,-195 206,-198 204,-204 194,-201 189,-204 184,-203 181,-204 177,-199 168,-201 157,-197 161,-194 161,-197 160,-195 155,-197 157,-195 149,-200 146,-201 150,-202 148,-203 146,-202 139,-204 138,-198 134,-200 129,-199 120,-204 115,-203 109,-208 98,-212 100,-214 97,-216 100,-216 96,-213 92,-217 89,-212 78,-214 75,-213 72,-212 76,-207 81,-197 82,-190 77,-184 76,-181 74,-171 61,-164 59,-163 53,-160 52,-157 56,-157 55,-157 56,-154 57,-154 55,-150 57,-149 64,-148 60,-144 60,-142 61,-145 69,-143 68,-143 69,-137 70,-140 70,-142 75,-145 75,-142 77,-138 76,-140 78,-134 81,-137 84,-135 87,-130 101",
        "-97 -59,-97 -55,-99 -53,-98 -52,-98 -50,-102 -54,-103 -52,-104 -53,-112 -52,-114 -55,-110 -57,-106 -56,-105 -58,-101 -56,-98 -61,-97 -59",
    ]
}
#endif
