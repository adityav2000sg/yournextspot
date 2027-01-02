#if !APPCLIP
import SwiftUI

// MARK: - What's new, the first time an updated Chili opens
//
// It starts on the launch screen, and the logo itself becomes the first new thing. Each one turns into the next, and the
// last settles into a short list, "What's new", where a tap opens the real thing. About thirteen seconds; a tap moves
// it on and Skip goes to the list. Reduce Motion and VoiceOver get the list straight away.
//
// The film is made for one release: NewsFilm (when, and the liquid metal), NewsMetal and NewsStreet (drawing). A release with
// other features shows the list until it has a film of its own.
//
// Every version needs an entry in `NewsRelease.all`: scripts/check-build.py fails without one. Newest first. Three
// features at most; someone who skipped versions sees the best of what they missed. A small update has a `note` instead.

/// One new thing: its words, and where its row goes.
enum NewsFeature: String, CaseIterable {
    case ask, trip, street

    /// What's really in this build. A feature joins the day it's merged, so the film never shows something people can't open.
    static let built: Set<NewsFeature> = [.ask, .trip, .street]

    /// In the film.
    var headline: String {
        switch self {
        case .ask: String(localized: "What are you craving?")
        case .trip: String(localized: "Pack light.\nEat heavy.")
        case .street: String(localized: "More places\non the map")
        }
    }
    var line: String {
        switch self {
        case .ask: String(localized: "Tell Chili. It knows a place.")
        case .trip: String(localized: "Get places to eat for each day.")
        case .street: String(localized: "Several can share one address.")
        }
    }
    /// In the list, and under it what a tap does.
    var title: String {
        switch self {
        case .ask: String(localized: "Ask Chili")
        case .trip: String(localized: "Trips")
        case .street: String(localized: "The map")
        }
    }
    var action: String {
        switch self {
        case .ask: String(localized: "Find somewhere to go")
        case .trip: String(localized: "Plan where to eat")
        case .street: String(localized: "Zoom in to see more places")
        }
    }

    @MainActor func open() {
        AppRouter.shared.tab = switch self { case .ask: "ask"; case .trip: "trips"; case .street: "home" }
    }
}

struct NewsRelease {
    /// A small update: the logo and one line, then Home.
    struct Note: Equatable { let title: String; let line: String }
    let version: String
    var features: [NewsFeature] = []
    var note: Note? = nil
    /// The rest, in one line under the list.
    var also: String? = nil

    static let all: [NewsRelease] = [
        NewsRelease(version: "1.3.7", note: Note(title: String(localized: "Easier to log, easier to find"), line: String(localized: "The whole form at once, search by mall or landmark, and a clearer Passport."))),
        NewsRelease(version: "1.3.6", features: [.ask, .trip, .street], also: String(localized: "Also new: city guides to send, and a new logo.") + " " + String(localized: "We've updated our terms and privacy policy for chats.")),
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

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .largeTitle) private var wordsHeight: CGFloat = 204

    @State private var clock: NewsClock?
    @State private var skipped: Date?
    @State private var done = false
    @State private var metal = NewsMetal()
    @State private var city: NewsCity?
    @State private var thumbs: [NewsFeature: CGRect] = [:]

    private var still: Bool { reduceMotion || UIAccessibility.isVoiceOverRunning || show.features != NewsFilm.features }
    private static let beat = 0.35
    /// The dark part of the film is on. The clock's own room is kept while it's hidden, or a phone with a home button would jump.
    @State private var night = false
    @State private var bar: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let stage = NewsStage(size: g.size, insets: g.safeAreaInsets, bar: bar, words: wordsHeight)
            ZStack {
                Ember.char.onChange(of: g.safeAreaInsets.top, initial: true) { _, top in bar = max(bar, top) }
                if let note = show.note { small(note, stage) } else { film(stage) }
            }
            .ignoresSafeArea()
        }
        // In light mode the clock is black, and so is the room the metal stands in.
        .statusBarHidden(night && scheme == .light)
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

    /// The title holds for a moment if the metal or the city is still on its way. If they don't come, it's straight to the list.
    private func start() async {
        if show.note != nil {
            while clock == nil { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return } }
            try? await Task.sleep(for: .seconds(still ? 3.5 : 2.6 + Self.beat))
            if !Task.isCancelled { seen(); close(nil) }
            return
        }
        guard !still else { return }
        // On their own, so one that never comes holds nothing up: the title is on screen meanwhile.
        Task { await metal.prepare() }
        Task { city = await NewsCity.load(dark: scheme == .dark) }
        while clock == nil { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return } }
        let until = Date.now + NewsFilm.lead + 2.5
        while !(metal.ready && city != nil), Date.now < until, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        guard metal.ready, city != nil else { if skipped == nil { skipped = .now }; return }
        // Both at once, so no frame is ever drawn at the time that passed while it waited.
        clock?.resume(from: NewsFilm.lead)
        ready = true
    }
    /// The Home Screen icon they chose; nil is the original.
    @State private var chosen = UIApplication.shared.alternateIconName
    @State private var ready = false

    // MARK: The film

    private func film(_ s: NewsStage) -> some View {
        TimelineView(.animation(paused: done)) { tl in
            let hold = ready || still ? .infinity : NewsFilm.lead
            let t = min(hold, clock?.time(at: tl.date) ?? 0)
            // Settled: the clock has stopped, and the date it stopped on may be a frame or more behind.
            let list: Double = done ? 9 : skipped.map { max(0, tl.date.timeIntervalSince($0)) } ?? (t - NewsFilm.list)
            // Skipped: the page comes up over whatever was on screen, as one piece, and the list is already rising on it.
            let shown = skipped == nil ? 1 : 1 - Ease.part(list, 0, 0.22)
            ZStack {
                NewsList(features: show.features, time: still ? 9 : skipped == nil ? list : list + 0.25, landing: skipped == nil && !still ? show.features.last : nil, insets: s.insets, thumbs: $thumbs) { f in seen(); close(f) }
                    .opacity(still ? Ease.part(list, 0, 0.3) : 1)
                    .allowsHitTesting(list > 0.5)
                    .accessibilityHidden(list <= 0)
                    .zIndex(skipped == nil || still ? 0 : 1)
                if shown > 0, !still, !done {
                    ZStack {
                        scenes(t, s)
                        if shown < 1 { Ember.char.opacity(1 - shown) }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                if list < 0 {
                    Color.clear.contentShape(Rectangle()).onTapGesture { next() }.accessibilityHidden(true)
                }
                skip(t, list, s)
                lobby(t)
            }
            // A stall is waited out, up to a second in all: the film carries on from the frame it stopped on.
            .onChange(of: tl.date) { a, b in drew(t, after: a, at: b) }
            .onChange(of: skipped == nil && t > 1.45 && t < NewsFilm.hit + 0.15) { _, on in withAnimation(Weight.fade) { night = on } }
            .onChange(of: list > 1.3) { _, over in if over { done = true; seen() } }
            .sensoryFeedback(trigger: landed(t)) { old, new in
                new <= old || skipped != nil || still ? nil : new == NewsFilm.hard ? .impact(weight: .heavy, intensity: 0.9) : .impact(flexibility: .soft, intensity: 0.7)
            }
        }
        .onChange(of: clock == nil, initial: true) { _, none in if !none, still { skipped = .now } }
    }

    /// How many scenes have settled: a thud for each.
    private func landed(_ t: Double) -> Int { NewsFilm.thuds.filter { t > $0 }.count }

    /// A tap: the scene on screen hurries to its end and the next one starts at its own pace.
    private func next() {
        let now = Date.now
        guard let t = clock?.time(at: now), let stop = NewsFilm.stops.first(where: { $0 > t + 0.1 }) else { return }
        clock?.rush(to: stop, at: now)
    }

    private func skip(_ t: Double, _ list: Double, _ s: NewsStage) -> some View {
        Button { seen(); skipped = .now } label: {
            Text("Skip").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2)
                .padding(.horizontal, 20).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(list > 0 || still ? 0 : Ease.out(t, 0.5, 0.9))
        // The first two are told in the dark, whatever Chili's own setting.
        .environment(\.colorScheme, t > 1.45 && t < NewsFilm.hit + 0.04 ? .dark : scheme)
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

    // MARK: The scenes

    @ViewBuilder private func scenes(_ t: Double, _ s: NewsStage) -> some View {
        let middle = s.point(195, 213)
        let room = t < NewsFilm.hit + 0.6
        if room { tile(t, s) }
        if t < NewsFilm.hit + 0.12, metal.device != nil {
            NewsMetalView(metal: metal, t: t, unit: s.k)
                .frame(width: s.size.width, height: 560 * s.k).position(x: s.size.width / 2, y: middle.y)
                .opacity(Ease.soft(t, 1.86, 2.1))
        }
        if t < 2.2 { mark(t, s, middle) }
        if t > NewsFilm.hit - 0.02, let city {
            NewsMap(map: NewsStreet(city: city), t: t, middle: middle, k: s.k, fade: s.wordsTop, thumb: thumbs[.street], size: s.size, clear: CGRect(x: s.size.width - 84, y: 0, width: 84, height: s.top + 52))
            plate(t, s, middle)
        }
        title(t, s)
        if t > NewsFilm.typing - 0.05, t < NewsFilm.trip { question(t, s) }
        words(.ask, t, NewsFilm.typing, said: 3.75, gone: NewsFilm.trip - 0.2, s).environment(\.colorScheme, .dark)
        // The words change colour exactly where the opening circle passes.
        words(.trip, t, NewsFilm.trip + 0.35, said: NewsFilm.hit + 0.35, gone: NewsFilm.street - 0.15, s)
            .environment(\.colorScheme, t < NewsFilm.hit + 0.3 ? .dark : scheme)
        if scheme == .light, t > NewsFilm.hit, t < NewsFilm.hit + 0.3 {
            let r = NewsMap.opening(t, s.size)
            words(.trip, t, NewsFilm.trip + 0.35, said: NewsFilm.hit + 0.35, gone: NewsFilm.street - 0.15, s)
                .mask { Circle().frame(width: r * 2, height: r * 2).position(middle) }
        }
        words(.street, t, NewsFilm.street + 0.5, said: NewsFilm.street + 1.75, gone: NewsFilm.list - 0.1, s)
    }

    /// The launch mark's tile grows until it is the room, and its red goes out.
    private func tile(_ t: Double, _ s: NewsStage) -> some View {
        let o = Ease.inOut(t, NewsFilm.lead - 0.03, 1.8), dark = Ease.soft(t, 1.4, 1.84)
        // From the icon you chose, or the logo's own red, to the ground the metal stands on.
        let red = Color(.sRGB, red: Ease.mix(0.529, 0.035, dark), green: Ease.mix(0.055, 0.027, dark), blue: Ease.mix(0.118, 0.024, dark))
        return RoundedRectangle(cornerRadius: Ease.mix(20, 60, o), style: .continuous).fill(red)
            .overlay {
                if let chosen, dark < 1 { Image("Ground-\(chosen)").resizable().scaledToFill().opacity(1 - dark) }
            }
            .clipShape(RoundedRectangle(cornerRadius: Ease.mix(20, 60, o), style: .continuous))
            .frame(width: Ease.mix(88, s.size.width * 1.2, o), height: Ease.mix(88, s.size.height * 1.12, o))
            .position(x: s.size.width / 2, y: s.size.height / 2)
    }

    /// The c off the logo, growing to where the metal one takes over from it.
    private func mark(_ t: Double, _ s: NewsStage, _ middle: CGPoint) -> some View {
        let m = Ease.inOut(t, NewsFilm.lead - 0.03, 1.86)
        // In the logo's own drawing, 1024 across, the c is 257 from its middle to the middle of the stroke's outside.
        let big = 0.85 * NewsFilm.logoSize * NewsFilm.logo.unit * s.k / (257.0 / 1024)
        let side = Ease.mix(88, big, m), u = side / 1024
        let x = s.size.width / 2 - Ease.mix(0, 486 - 512, m) * u
        let y = Ease.mix(s.size.height / 2, middle.y - NewsFilm.logo.up * s.k, m) - Ease.mix(0, 534 - 512, m) * u
        return ZStack {
            Image("News-c").resizable()
            Image("News-stem").renderingMode(OpeningIcon.creamStem(chosen) ? .template : .original).resizable().foregroundStyle(Ember.cream).opacity(1 - Ease.part(t, 1.75, 2.05))
        }
        .frame(width: side, height: side).position(x: x, y: y)
        .opacity(1 - Ease.soft(t, 1.9, 2.2))
    }

    @ViewBuilder private func title(_ t: Double, _ s: NewsStage) -> some View {
        let gone = Ease.part(t, NewsFilm.lead, 1.34)
        if gone < 1 {
            Text("What's new").newsHeadline().foregroundStyle(Ember.ink).multilineTextAlignment(.center)
                .textRenderer(RiseText(t: t - 0.3)).minimumScaleFactor(0.6)
                .padding(.horizontal, 24).frame(maxWidth: .infinity)
                .frame(height: 100, alignment: .top)
                .position(x: s.size.width / 2, y: s.size.height / 2 + 74 + 50)
                .opacity(1 - gone)
        }
    }

    /// The question types itself.
    private func question(_ t: Double, _ s: NewsStage) -> some View {
        let all = String(localized: "tiny ramen place in tokyo"), n = NewsFilm.typed(all, at: t)
        return HStack(spacing: 4) {
            Text(all.prefix(n)).typo(.section).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
            Rectangle().fill(Ember.ember).frame(width: 2, height: 25).opacity(t < 3.6 ? 1 : 0)
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: min(s.size.width - Theme.margin * 2, 350 * max(1, s.k)), alignment: .leading)
        .position(x: s.size.width / 2, y: max(s.point(0, 12).y, s.top + 58))
        .opacity(1 - Ease.part(t, NewsFilm.trip - 0.25, NewsFilm.trip - 0.05))
    }

    /// One door, seven places.
    @ViewBuilder private func plate(_ t: Double, _ s: NewsStage, _ middle: CGPoint) -> some View {
        let from = NewsFilm.street + 1.65, q = Ease.out(t, from, from + 0.4)
        let shown = Ease.part(t, from, from + 0.13) * (1 - Ease.part(t, NewsFilm.list - 0.02, NewsFilm.list + 0.16))
        if shown > 0 {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text(7.formatted()).font(.system(size: 17, weight: .bold)).foregroundStyle(Ember.char)
                        .frame(width: 36, height: 36).background(Ember.ink, in: Circle())
                    Text(verbatim: "12 Lantern Lane").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ember.ink)
                }
                .frame(height: 40)
                door("Ramen Ichi", .restaurant, 1); door("Kissa Mori", .coffee, 3); door("Bar Nana", .bar, 6)
                Text("And four more").font(.system(size: 15)).foregroundStyle(Ember.ink2).frame(height: 32)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(width: 236, alignment: .leading)
            // At night the usual card is the map's own brown: a step lighter, with an edge.
            .background(scheme == .dark ? Ember.deckB : Ember.solidGlass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay { if scheme == .dark { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ember.ink.opacity(0.16), lineWidth: 1) } }
            .shadow(color: Ember.shadow.opacity(0.3), radius: 22, y: 14)
            .dynamicTypeSize(.large)   // a picture of the map's own card: it stays in proportion
            .scaleEffect(Ease.mix(0.2, 1, q) * Ease.mix(1, 0.3, Ease.inOut(t, NewsFilm.list - 0.05, NewsFilm.list + 0.4)), anchor: UnitPoint(x: 0.5, y: 32.0 / 160))
            // It opens from the pin: its number starts where the pin's was.
            .position(x: middle.x, y: middle.y + 48 - 46 * s.k * q)
            .opacity(shown)
        }
    }
    private func door(_ name: String, _ kind: Experience, _ floor: Int) -> some View {
        HStack(spacing: 12) {
            Circle().fill(kind.flat).frame(width: 10, height: 10)
            Text(verbatim: name).font(.system(size: 15)).foregroundStyle(Ember.ink)
            Spacer(minLength: 8)
            Text("Floor \(floor)").font(.system(size: 13)).foregroundStyle(Ember.ink2)
        }
        .frame(height: 32)
    }

    @ViewBuilder private func words(_ f: NewsFeature, _ t: Double, _ from: Double, said: Double, gone: Double, _ s: NewsStage) -> some View {
        if t > from, t < gone + 0.2 {
            let q = Ease.out(t, said, said + 0.6)
            VStack(alignment: .leading, spacing: 12) {
                Text(f.headline).newsHeadline().foregroundStyle(Ember.ink).textRenderer(RiseText(t: t - from))
                    .minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                Text(f.line).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    .opacity(q).offset(y: 10 * (1 - q))
            }
            .frame(maxWidth: 350 * max(1, s.k), alignment: .leading)
            .frame(width: max(0, s.size.width - Theme.margin * 2), alignment: s.wide ? .center : .leading)
            .frame(height: s.wordsHeight, alignment: .top)
            .position(x: s.size.width / 2, y: s.wordsTop + s.wordsHeight / 2)
            .opacity(1 - Ease.part(t, gone, gone + 0.2))
        }
    }

    // MARK: A small update

    private func small(_ note: NewsRelease.Note, _ s: NewsStage) -> some View {
        TimelineView(.animation) { tl in
            let t = still ? 9 : clock?.time(at: tl.date) ?? 0
            ZStack {
                OpeningIcon().position(x: s.size.width / 2, y: s.size.height / 2)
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

/// The scenes are drawn in a 390 x 460 box, fitted above the words on any phone or iPad.
struct NewsStage {
    let size: CGSize
    let insets: EdgeInsets
    let top: CGFloat
    let wordsTop: CGFloat, wordsHeight: CGFloat
    let k: CGFloat
    private let x0: CGFloat, y0: CGFloat

    init(size inner: CGSize, insets now: EdgeInsets, bar: CGFloat, words: CGFloat) {
        let insets = EdgeInsets(top: max(now.top, bar), leading: now.leading, bottom: now.bottom, trailing: now.trailing)
        size = CGSize(width: inner.width + insets.leading + insets.trailing, height: inner.height + now.top + insets.bottom)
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
    private var also: String? { NewsRelease.all.first { $0.features == features }?.also }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("What's new").newsHeadline().foregroundStyle(Ember.ink).textRenderer(RiseText(t: time - 0.42))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 24)
                // Only one thing new: a proper picture of it, not one small row on an empty page.
                if features.count == 1, let f = features.first { Button { open(f) } label: { alone(f) }.buttonStyle(.pressable) }
                ForEach(Array((features.count == 1 ? [] : features).enumerated()), id: \.element) { i, f in
                    let q = Ease.out(time, 0.47 + Double(i) * 0.08, 1.1 + Double(i) * 0.08)
                    if i > 0 { Hairline().opacity(Ease.out(time, 0.5, 1)) }
                    Button { open(f) } label: { row(f, q) }.buttonStyle(.pressable)
                }
                if let also {
                    let q = Ease.out(time, 0.72, 1.27)
                    Hairline().opacity(Ease.out(time, 0.62, 1.1))
                    Text(also).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 20).opacity(q).offset(y: 16 * (1 - q))
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 48).padding(.bottom, 24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        // At the largest text it scrolls: it fades out before the clock and before the button.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
            }
        }
        .safeAreaInset(edge: .bottom) {
            let q = Ease.out(time, 0.55, 1.1)
            // Not there until its turn, only its room: hidden behind the film, VoiceOver still found it.
            ZStack {
                Color.clear.frame(height: 54)
                if q > 0 { EmberButton(title: String(localized: "Open Chili"), height: 52) { open(nil) } }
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
    @Environment(\.colorScheme) private var scheme
    @State private var city: NewsCity?
    var body: some View {
        Group {
            if feature == .ask {
                Image("News-bowl").resizable().scaledToFill()
            } else if let city {
                Canvas { c, size in
                    let map = NewsStreet(city: city)
                    if feature == .trip { map.trip(c, size) } else { map.street(c, size) }
                }
            } else { Ember.deckA }
        }
        .task(id: scheme) { if feature != .ask { city = await NewsCity.load(dark: scheme == .dark) } }
        .accessibilityHidden(true)
    }
}
#endif
