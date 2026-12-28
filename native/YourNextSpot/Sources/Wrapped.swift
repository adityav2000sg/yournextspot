import SwiftUI

// MARK: - Chili Hot Takes: your year in restaurants, cafés and bars, as tap-through stories
//
// Shows up on the Passport from 1 to 31 December (with a teaser in November), or any time with -wrapped.
// Every number comes from your own visits that year.

struct WrappedData {
    let year: Int
    let visits: Int
    let spots: Int
    let firstTimers: Int
    let topCuisine: (name: String, count: Int)?
    let number1: (place: Place, visits: Int, rating: Rating)?
    let cities: [(name: String, flag: String, spots: Int)]
    let moment: (name: String, share: Int)?
    let month: (name: String, visits: Int)?
    let obsessed: Int
    let critic: String
    let crew: (name: String, visits: Int)?
    let split: [(Experience, Int)]
    /// The year's best three: best verdict, then your ranking, then most visits. For the share card.
    var top3: [(place: Place, visits: Int, rating: Rating)] = []
    /// The same order, five deep: for the Hot Takes page.
    var top5: [(place: Place, visits: Int, rating: Rating)] = []
    /// Visits in each month, January first.
    var months: [Int] = []
    /// Visits at each verdict, Never again first, Obsessed last.
    var verdicts: [Int] = []

    @MainActor
    static func make(store: Store, year: Int) -> WrappedData {
        let cal = Calendar.current
        // Made to be shown around (and a public page): nothing from a Just me visit is in it.
        let open = store.visits.filter { !$0.isJustMe }
        let vs = open.filter { cal.component(.year, from: $0.visitDate) == year }
        // Same counting as Home and the Passport: a place with several outlets is one spot.
        let spotIDs = Set(vs.map { Outlet.key($0.place) })
        let before = Set(open.filter { cal.component(.year, from: $0.visitDate) < year }.map { Outlet.key($0.place) })

        func top<K: Hashable>(_ keys: [K]) -> (K, Int)? {
            Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +).max { $0.value < $1.value }.map { ($0.key, $0.value) }
        }
        let cuisine = top(vs.compactMap { $0.place.experience == .restaurant ? $0.place.realCuisine : nil })
        let byPlace = Dictionary(grouping: vs) { Outlet.key($0.place) }
        // Most visits, then the best rating, then the latest visit, then the name: the same answer every time.
        func rank(_ g: [Visit]) -> (Int, Int, Date, String) {
            (g.count, g.map(\.rating.rawValue).max() ?? 0, g.map(\.visitDate).max() ?? .distantPast, g.first?.place.name ?? "")
        }
        let n1 = byPlace.values.max { a, b in
            let x = rank(a), y = rank(b)
            if (x.0, x.1, x.2) != (y.0, y.1, y.2) { return (x.0, x.1, x.2) < (y.0, y.1, y.2) }
            return x.3 > y.3
        }
        var number1: (place: Place, visits: Int, rating: Rating)? = nil
        if let group = n1, let latest = group.max(by: { $0.visitDate < $1.visitDate }) {
            let best = group.map(\.rating).max { $0.rawValue < $1.rawValue } ?? latest.rating
            number1 = (place: latest.place, visits: group.count, rating: best)
        }
        let cityGroups = Dictionary(grouping: vs.filter { $0.place.cityKey != "Elsewhere" }, by: \.place.cityKey)
        let cities = cityGroups.map { (name: $0.key, flag: City.flag($0.value.first?.place.country ?? ""), spots: Set($0.value.map { Outlet.key($0.place) }).count) }
            .sorted { ($0.spots, $1.name) > ($1.spots, $0.name) }
        let moment = top(vs.map(\.moment).filter { !$0.isEmpty })
        let month = top(vs.map { cal.component(.month, from: $0.visitDate) })
        let obsessed = vs.filter { $0.rating == .obsessed }.count
        let share = vs.isEmpty ? 0 : Double(obsessed) / Double(vs.count)
        // Kept in English (it goes on your Hot Takes page too) and translated where it's drawn.
        let critic = share > 0.4 ? "The hype machine" : share > 0.15 ? "The fair judge" : obsessed > 0 ? "The tough crowd" : "The unimpressed"
        let crew = top(vs.flatMap { store.companyNames($0) })
        let split = Experience.allCases.map { e in (e, vs.filter { $0.place.experience == e }.count) }
        var place: [String: Int] = [:]
        for e in Experience.allCases { for (i, p) in store.ranked(e).enumerated() { place[Outlet.key(p)] = i } }
        let ranked: [(place: Place, visits: Int, rating: Rating)] = byPlace.values.compactMap { g in
            guard let latest = g.max(by: { $0.visitDate < $1.visitDate }) else { return nil }
            return (place: latest.place, visits: g.count, rating: g.map(\.rating).max { $0.rawValue < $1.rawValue } ?? latest.rating)
        }
        .sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            // Level on verdict: the order you gave them (the November top five included), then the one you kept going to.
            let x = place[Outlet.key(a.place)] ?? .max, y = place[Outlet.key(b.place)] ?? .max
            if x != y { return x < y }
            if a.visits != b.visits { return a.visits > b.visits }
            return a.place.name < b.place.name
        }
        let top3 = Array(ranked.prefix(3))

        return WrappedData(
            year: year, visits: vs.count, spots: spotIDs.count, firstTimers: spotIDs.subtracting(before).count,
            topCuisine: cuisine.map { (name: $0.0, count: $0.1) },
            number1: number1,
            cities: cities,
            moment: moment.map { (name: $0.0, share: Int((Double($0.1) / Double(max(1, vs.count)) * 100).rounded())) },
            month: month.map { (name: cal.monthSymbols[$0.0 - 1], visits: $0.1) },
            obsessed: obsessed, critic: critic,
            crew: crew.map { (name: $0.0, visits: $0.1) },
            split: split,
            top3: top3,
            top5: Array(ranked.prefix(5)),
            months: (1...12).map { m in vs.filter { cal.component(.month, from: $0.visitDate) == m }.count },
            verdicts: Rating.allCases.map { r in vs.filter { $0.rating == r }.count }
        )
    }

    /// What the year-end recap is called. One place to change it.
    static let name = String(localized: "Hot Takes")
    /// How the year's recap is written: "Your 2026 Hot Takes".
    static func title(_ year: Int) -> String { String(localized: "Your \(String(year)) Hot Takes") }

    /// November: the recap is coming. Counts down to 1 December.
    static var teaser: Bool {
        if Launch.has("-wrapped") { return false }
        return Calendar.current.component(.month, from: .now) == 11
    }
    static var daysToGo: Int {
        let cal = Calendar.current
        let y = cal.component(.year, from: .now)
        guard let dec1 = cal.date(from: DateComponents(year: y, month: 12, day: 1)) else { return 0 }
        return max(0, cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: dec1).day ?? 0)
    }

    /// Out 1 to 31 December, like the other year-end recaps.
    static var season: Bool {
        if Launch.has("-wrapped") { return true }
        let c = Calendar.current.dateComponents([.month, .day], from: .now)
        return c.month == 12
    }
    /// It's only out in December, so it's always this year's.
    static var wrappedYear: Int { Calendar.current.component(.year, from: .now) }
}

// MARK: - Hot Takes in Ember
//
// A show, so it keeps the night colours in both modes (like the first screen): char, ember glows, Bricolage
// poster lines and hot numbers. Every slide is its own shape: a rising glow, a count, a wine band, a photo, a
// city league, a month chart, a heat bar, then the poster to share.

/// Hot Takes' fixed night palette.
enum HT {
    static let char = Ember.c(0x0B0807)
    static let cream = Ember.c(0xFFF3E8)
    static let cream2 = Ember.c(0xFFF3E8).opacity(0.62)
    static let kicker = Ember.c(0xFF9A6E)
    static let saffron = Ember.c(0xFFC46B)
    static let line = Color.white.opacity(0.12)
    /// The kind colours as they look at night.
    static func kind(_ e: Experience) -> Color {
        switch e { case .restaurant: Ember.c(0xF0433A); case .coffee: Ember.c(0xF2A93B); case .bar: Ember.c(0xB6F03C) }
    }
}

struct WrappedSlide: Identifiable {
    let id: Int
    let backdrop: AnyView
    let content: AnyView
}

/// A soft ember light behind a slide. Breathes slowly unless Reduce Motion is on.
private struct HTGlow: View {
    var at: UnitPoint = .bottom
    var color: Color = Ember.ember
    var radius: CGFloat = 520
    var strength: Double = 0.6
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        RadialGradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.32), location: 0.45),
                               .init(color: color.opacity(0), location: 1)],
                       center: at, startRadius: 0, endRadius: radius)
            .scaleEffect(breathe ? 1.07 : 0.97, anchor: at)
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) { breathe = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The small saffron line above a poster line.
private struct HTKicker: View {
    let text: String
    var color: Color = HT.kicker
    var body: some View { Text(text).font(.system(size: 16, weight: .semibold)).foregroundStyle(color) }
}

/// The story bars along the top. Owns its own clock, so only it redraws as a slide plays.
private struct WrappedProgress: View {
    let count: Int, index: Int, ink: Color
    /// A binding, so the running clock sees a press-and-hold as it happens.
    @Binding var paused: Bool
    /// VoiceOver or a pinned slide: the clock never runs.
    let still: Bool
    var onFinish: () -> Void
    private let perSlide = 6.0
    @State private var progress: Double = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                GeometryReader { g in
                    Capsule().fill(ink.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Capsule().fill(ink).frame(width: g.size.width * (i < index ? 1 : i == index ? progress : 0))
                        }
                }
                .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
        .task(id: "\(index)-\(still)") {
            progress = 0
            if still { progress = 0.5; return }
            while progress < 1 && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                if !paused { progress += 0.05 / perSlide }
            }
            if !Task.isCancelled { onFinish() }
        }
    }
}

struct WrappedView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let d: WrappedData
    @State private var index = Launch.value("-slide").flatMap(Int.init) ?? 0
    @State private var paused = false
    @State private var shareImage: UIImage?
    /// Your Hot Takes page (G8), once the server has made it: on the poster and in the share text.
    @State private var hotLink: URL?
    /// Built once: the progress bar ticks on its own, so the slides never rebuild 20 times a second.
    @State private var built: [WrappedSlide] = []
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ObservedObject private var music = RecapMusic.shared

    var body: some View {
        let s = built.isEmpty ? makeSlides() : built
        let slide = s[min(index, s.count - 1)]
        ZStack(alignment: .top) {
            HT.char.ignoresSafeArea()
            slide.backdrop
                .ignoresSafeArea()
                .id("bg-\(slide.id)")
                .transition(.opacity)
            slide.content
                .foregroundStyle(HT.cream)
                .padding(.horizontal, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .id(slide.id)
                .transition(.opacity)
            // Tap left to go back, right to go on. Hold to pause.
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { go(-1, count: s.count) }
                Color.clear.contentShape(Rectangle()).onTapGesture { go(1, count: s.count) }
                    .frame(maxWidth: .infinity)
            }
            .onLongPressGesture(minimumDuration: 0.2, pressing: { paused = $0 }, perform: {})
            .accessibilityHidden(true)
            VStack(spacing: 14) {
                // VoiceOver reads at its own pace: no auto-advance, swipe actions instead.
                WrappedProgress(count: s.count, index: index, ink: HT.cream, paused: $paused, still: voiceOver || Launch.has("-slide")) {
                    if index < s.count - 1 { index += 1 }
                }
                HStack(spacing: 10) {
                    Text("Chili \(WrappedData.name)").font(Typo.display(19)).tracking(-0.5)
                    Spacer()
                    if RecapMusic.available {
                        Button { music.toggleMute() } label: {
                            Image(systemName: music.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 15, weight: .bold)).frame(width: 40, height: 40)
                                .background(.white.opacity(0.12), in: Circle()).contentShape(Circle())
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(music.muted ? "Turn music on" : "Turn music off")
                    }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 40, height: 40)
                            .background(.white.opacity(0.12), in: Circle()).contentShape(Circle())
                    }
                    .accessibilityLabel("Close")
                }
                .foregroundStyle(HT.cream)
            }
            .padding(.horizontal, 16).padding(.top, 8)
        }
        .animation(.spring(duration: 0.45, bounce: 0.15), value: index)
        .sensoryFeedback(.impact(weight: .light), trigger: index)
        // Night colours in both modes; a story has no status bar.
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .onAppear {
            if built.isEmpty { built = makeSlides() }
            RecapMusic.shared.start()
            if let p = d.number1?.place { Task { await PlaceImages.shared.prefetchCovers([p]) } }
            if hotLink == nil { hotLink = HotTakesLink.cached(d.year) }
        }
        .task { if let u = await HotTakesLink.publish(d, store: store) { hotLink = u } }
        .onDisappear { RecapMusic.shared.stop() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Next slide") { go(1, count: s.count) }
        .accessibilityAction(named: "Previous slide") { go(-1, count: s.count) }
        .accessibilityScrollAction { edge in go(edge == .trailing || edge == .bottom ? 1 : -1, count: s.count) }
        .sheet(item: Binding(get: { shareImage.map(IdentifiedImage.init) }, set: { shareImage = $0?.image })) { item in
            VStack(spacing: 18) {
                RichShareButton(image: { item.image }, url: nil,
                                text: String(localized: "My \(String(d.year)) in spots, on Chili: \((hotLink ?? HotTakesLink.cached(d.year) ?? ShareLinks.appStore(.story)).absoluteString)"),
                                title: String(localized: "My \(String(d.year)) on Chili")) {
                    Label("Share my \(String(d.year)) Hot Takes", systemImage: "square.and.arrow.up").font(Typo.headline)
                }
                // The year as a 15-second map video, for Reels, TikTok and Stories: a quiet line well under the share button.
                if YearVideo.available(store: store, year: d.year) { YearVideoButton(year: d.year) }
            }
            .presentationDetents([.height(YearVideo.available(store: store, year: d.year) ? 220 : 160)]).presentationBackground(Theme.ground)
        }
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    private func go(_ step: Int, count: Int) {
        let n = index + step
        if n >= count { dismiss(); return }
        index = max(0, n)
    }

    // MARK: Slides

    private func makeSlides() -> [WrappedSlide] {
        var out: [WrappedSlide] = []
        func add<B: View, V: View>(@ViewBuilder _ backdrop: () -> B, @ViewBuilder _ v: () -> V) {
            out.append(WrappedSlide(id: out.count, backdrop: AnyView(backdrop()), content: AnyView(v())))
        }

        // 1. The year, rising out of the glow.
        add({
            ZStack {
                HTGlow(at: .bottom, radius: 620, strength: 0.85)
                HTGlow(at: UnitPoint(x: 0.9, y: 1), color: HT.saffron, radius: 320, strength: 0.4)
            }
        }) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                Text("Your").font(Typo.display(40)).tracking(-1.2)
                Text(String(d.year)).font(Typo.display(168)).tracking(-7).foregroundStyle(Ember.hotNight)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: Ember.ember.opacity(0.55), radius: 30)
                Text("in restaurants, cafés and bars.").font(Typo.display(30)).tracking(-0.9)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Tap through. No skipping the good bits.").font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 16)
                Spacer(); Spacer()
            }
        }

        // 2. How often you went out, and where it went.
        add({ HTGlow(at: .topLeading, radius: 560, strength: 0.5) }) {
            VStack(alignment: .leading, spacing: 8) {
                Spacer()
                HTKicker(text: String(localized: "This year you went out"))
                CountUp(value: d.visits, font: Typo.display(170)).foregroundStyle(Ember.hotNight)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: Ember.ember.opacity(0.45), radius: 26)
                Text("times, to \(d.spots) different spots.").font(Typo.display(30)).tracking(-0.9)
                    .fixedSize(horizontal: false, vertical: true)
                if d.firstTimers > 0 {
                    Text("\(d.firstTimers) of them brand new to you. Adventurous.").font(Typo.body).foregroundStyle(HT.cream2)
                }
                HTSplit(split: d.split).padding(.top, 28)
                Spacer(); Spacer()
            }
        }

        // 3. Cuisine of the year, on a wine band. Only once it's a habit (one visit isn't a trait).
        if let c = d.topCuisine, c.count >= 2 {
            add({
                ZStack {
                    Ember.band
                    HTGlow(at: .topTrailing, color: HT.saffron, radius: 420, strength: 0.28)
                }
            }) {
                VStack(alignment: .leading, spacing: 12) {
                    Spacer()
                    HTKicker(text: String(localized: "Cuisine of the year"), color: Ember.c(0xFFC49A))
                    Text(loc(c.name)).font(Typo.display(92)).tracking(-3.5).lineLimit(2).minimumScaleFactor(0.45)
                    Text(c.count >= 5 ? "\(c.count) times. At this point it's a personality trait." : "\(c.count) times. A pattern is forming.")
                        .font(Typo.display(24)).tracking(-0.6).foregroundStyle(HT.cream.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(); Spacer()
                }
            }
        }

        // 4. Your number one: its photo, full bleed, and a hot 1.
        if let n1 = d.number1 {
            add({
                GeometryReader { g in
                    // The picture ends where the words begin: they need 480pt with a two-line name.
                    let tall = g.size.height * 0.64, art = max(200, min(tall, g.size.height - 480))
                    ZStack(alignment: .top) {
                        PlaceThumb(place: n1.place, size: CGSize(width: g.size.width, height: tall), corner: 0, hero: true,
                                   artTop: g.size.height > 700 ? 130 : 90)
                            .frame(width: g.size.width, height: art).clipped()
                            .overlay(LinearGradient(stops: [.init(color: HT.char.opacity(0.6), location: 0), .init(color: HT.char.opacity(0), location: 0.24),
                                                            .init(color: HT.char.opacity(0), location: 0.7), .init(color: HT.char, location: 1)],
                                                    startPoint: .top, endPoint: .bottom))
                        HTGlow(at: .bottom, radius: 420, strength: 0.55)
                    }
                }
            }) {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer()
                    HTKicker(text: String(localized: "Your number one"))
                    Text("1").font(Typo.display(180)).tracking(-6).foregroundStyle(Ember.hotNight)
                        .shadow(color: Ember.ember.opacity(0.55), radius: 26)
                        .padding(.bottom, -18)
                    Text(n1.place.name).font(Typo.display(44)).tracking(-1.4).lineLimit(2).minimumScaleFactor(0.6)
                    Text(n1.visits > 1 ? "\(n1.visits) visits and still \(n1.rating.word.lowercased()). Loyal." : "Rated \(n1.rating.word.lowercased()). Go back soon.")
                        .font(Typo.body).foregroundStyle(HT.cream2)
                    Spacer().frame(height: 90)
                }
            }
        }

        // 5. Your world: a league of cities, each with its own heat track.
        if !d.cities.isEmpty {
            add({
                ZStack {
                    HTGlow(at: .topTrailing, radius: 480, strength: 0.4)
                    HTGlow(at: .bottomLeading, color: HT.saffron, radius: 360, strength: 0.18)
                }
            }) {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer()
                    HTKicker(text: String(localized: "Your world"))
                    Text(d.cities.count == 1 ? "One city, thoroughly eaten." : "\(d.cities.count) cities, eaten and drunk.")
                        .font(Typo.display(40)).tracking(-1.3).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                    HTCities(cities: Array(d.cities.prefix(5))).padding(.top, 18)
                    Spacer(); Spacer()
                }
            }
        }

        // 6. When you go: the moment, and the year as twelve bars.
        if let m = d.moment {
            add({ HTGlow(at: .topTrailing, color: HT.saffron, radius: 520, strength: 0.42) }) {
                VStack(alignment: .leading, spacing: 6) {
                    Spacer()
                    HTKicker(text: String(localized: "Peak hunger"))
                    Text("You're a").font(Typo.display(34)).tracking(-1)
                    Text(loc(m.name).lowercased()).font(Typo.display(96)).tracking(-4).foregroundStyle(Ember.hotNight)
                        .lineLimit(1).minimumScaleFactor(0.45)
                    Text("person. \(m.share)% of your outings.").font(Typo.display(28)).tracking(-0.8)
                    if d.months.count == 12, d.months.contains(where: { $0 > 0 }) {
                        HTMonths(months: d.months).padding(.top, 30)
                        if let mo = d.month {
                            Text("\(mo.name) was your hungriest month, with \(mo.visits) visits.")
                                .font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 8)
                        }
                    }
                    Spacer(); Spacer()
                }
            }
        }

        // 7. Critic type, with every verdict you gave as one heat bar.
        add({ HTGlow(at: .bottom, color: Ember.wine, radius: 560, strength: 0.9) }) {
            VStack(alignment: .leading, spacing: 10) {
                Spacer()
                HTKicker(text: String(localized: "Critic type"))
                Text(loc(d.critic) + ".").font(Typo.display(58)).tracking(-2).lineLimit(2).minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                if d.verdicts.count == 5, d.verdicts.contains(where: { $0 > 0 }) {
                    HTVerdicts(counts: d.verdicts).padding(.top, 20)
                }
                Text(d.obsessed == 0 ? "Nothing made you Obsessed this year. Next year, surely." : "\(d.obsessed) spots made you Obsessed. They should frame that.")
                    .font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 12)
                if let c = d.crew {
                    VStack(alignment: .leading, spacing: 2) {
                        HTKicker(text: String(localized: "Partner in crime"))
                        Text(c.name).font(Typo.display(30)).tracking(-0.9)
                        Text("\(c.visits) outings together.").font(Typo.body).foregroundStyle(HT.cream2)
                    }
                    .padding(.top, 22)
                }
                Spacer(); Spacer()
            }
        }

        // 8. The poster to share, on the wine band.
        add({
            ZStack {
                Ember.band
                HTGlow(at: .top, color: Ember.ember, radius: 460, strength: 0.4)
            }
        }) {
            VStack(spacing: 22) {
                Spacer()
                // The preview is the share card itself, at its own 9:16 shape, scaled down: nothing cut off.
                poster.frame(width: 360, height: 640).scaleEffect(0.75).frame(width: 270, height: 480)
                    .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
                Button {
                    let r = ImageRenderer(content: posterView(HotTakesLink.cached(d.year)).frame(width: 360, height: 640))
                    r.scale = 3
                    shareImage = r.uiImage
                } label: {
                    Label("Share my year", systemImage: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Ember.c(0x5A0A16))
                        .background(HT.cream, in: Capsule())
                }
                .buttonStyle(.pressable)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        return out
    }

    private var poster: AnyView { posterView(HotTakesLink.cached(d.year)) }

    private func posterView(_ link: URL?) -> AnyView {
        let l = link.map(HotTakesLink.short)
        return d.top3.isEmpty ? AnyView(WrappedFactsCard(d: d, link: l)) : AnyView(WrappedSummaryCard(d: d, link: l))
    }
}

struct WrappedBigNumber: View {
    let value: Int
    let color: Color
    var body: some View { CountUp(value: value, font: Typo.display(130)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5) }
}

/// Restaurants, cafés and bars as three glowing bars, with their counts under them.
private struct HTSplit: View {
    let split: [(Experience, Int)]
    @State private var grow = false
    var body: some View {
        let items = split.filter { $0.1 > 0 }
        let total = max(1, items.map(\.1).reduce(0, +))
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { g in
                HStack(spacing: 5) {
                    ForEach(items, id: \.0) { item in
                        Capsule().fill(HT.kind(item.0))
                            .frame(width: max(10, (g.size.width - CGFloat(max(0, items.count - 1)) * 5) * CGFloat(item.1) / CGFloat(total) * (grow ? 1 : 0.02)))
                            .shadow(color: HT.kind(item.0).opacity(0.6), radius: 10)
                    }
                }
            }
            .frame(height: 14)
            HStack(alignment: .firstTextBaseline, spacing: 26) {
                ForEach(items, id: \.0) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.1)").font(Typo.display(32)).foregroundStyle(HT.kind(item.0))
                        Text(item.0.name).font(.system(size: 14, weight: .medium)).foregroundStyle(HT.cream2)
                    }
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.3)) { grow = true } }
        .accessibilityElement(children: .combine)
    }
}

/// Up to five cities, busiest first: name and count, then a heat track against the busiest.
private struct HTCities: View {
    let cities: [(name: String, flag: String, spots: Int)]
    var body: some View {
        let most = max(1, cities.map(\.spots).max() ?? 1)
        VStack(spacing: 0) {
            ForEach(Array(cities.enumerated()), id: \.offset) { i, c in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text([c.flag, c.name].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.display(26)).tracking(-0.7).lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 10)
                        Text("\(c.spots)").font(Typo.display(26)).foregroundStyle(Ember.hotNight)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.white.opacity(0.08))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Ember.fill).frame(width: max(8, g.size.width * CGFloat(c.spots) / CGFloat(most)))
                            }
                    }
                    .frame(height: 6)
                }
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) { if i < cities.count - 1 { Rectangle().fill(HT.line).frame(height: 1) } }
                .staggerIn(i, step: 0.12)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The year as twelve bars; the busiest month glows.
private struct HTMonths: View {
    let months: [Int]
    @State private var grow = false
    var body: some View {
        let most = max(1, months.max() ?? 1)
        let letters = Calendar.current.veryShortMonthSymbols
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<12, id: \.self) { i in
                let top = months[i] == most
                VStack(spacing: 8) {
                    Capsule()
                        .fill(top ? AnyShapeStyle(Ember.fill) : AnyShapeStyle(Color.white.opacity(months[i] == 0 ? 0.08 : 0.24)))
                        .frame(width: 10, height: grow ? max(8, 88 * CGFloat(months[i]) / CGFloat(most)) : 8)
                        .shadow(color: top ? Ember.ember.opacity(0.7) : .clear, radius: 10)
                    Text(letters.count == 12 ? letters[i] : "").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(top ? HT.kicker : HT.cream.opacity(0.4))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 112, alignment: .bottom)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.25)) { grow = true } }
        .accessibilityHidden(true)
    }
}

/// Every verdict you gave this year as one heat bar, coldest (Never again) to hottest (Obsessed).
private struct HTVerdicts: View {
    /// Counts indexed Never again first, Obsessed last. Drawn Obsessed first.
    let counts: [Int]
    @State private var grow = false
    private static let fills: [UInt32] = [0x5A4A46, 0x8E0F1E, 0xE5303F, 0xFF6A3D, 0xFFC46B]
    private static let texts: [UInt32] = [0xB8A8A2, 0xF0707C, 0xFF6A5A, 0xFF8A5C, 0xFFC46B]
    var body: some View {
        let total = max(1, counts.reduce(0, +))
        let given = Rating.allCases.filter { counts[$0.rawValue - 1] > 0 }
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { g in
                HStack(spacing: 4) {
                    // Hottest first, so the bar reads in the same order as the numbers under it.
                    ForEach(given.reversed()) { r in
                        Capsule().fill(Ember.c(Self.fills[r.rawValue - 1]))
                            .frame(width: max(8, (g.size.width - 4 * CGFloat(max(0, given.count - 1))) * CGFloat(counts[r.rawValue - 1]) / CGFloat(total) * (grow ? 1 : 0.02)))
                    }
                }
            }
            .frame(height: 14)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                ForEach(given.reversed()) { r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(counts[r.rawValue - 1])").font(Typo.display(24)).foregroundStyle(Ember.c(Self.texts[r.rawValue - 1]))
                        Text(r.short).font(.system(size: 13, weight: .medium)).foregroundStyle(HT.cream2).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.3)) { grow = true } }
        .accessibilityElement(children: .combine)
    }
}

/// The poster that gets shared: story-sized, char with an ember glow, your top three of the year as big ranked rows.
struct WrappedSummaryCard: View {
    let d: WrappedData
    /// Your Hot Takes page, without the scheme. Takes the place of the "Get Chili" line.
    var link: String? = nil
    private func heading(_ s: CGFloat) -> Font { .custom("BricolageDisplay-SemiBold", fixedSize: s) }

    /// One line under a ranked name: the facts that fit, then the verdict in the kicker colour.
    private func posterFacts(_ facts: [String], _ t: (place: Place, visits: Int, rating: Rating)) -> some View {
        let meta = facts.filter { !$0.isEmpty }.joined(separator: " · ")
        return (Text(meta.isEmpty ? "" : meta + " · ").foregroundStyle(HT.cream2)
                + Text(t.visits > 1 ? String(localized: "\(t.rating.word), \(t.visits) visits") : t.rating.word).foregroundStyle(HT.kicker))
            .font(.system(size: 14, weight: .medium)).lineLimit(1).fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Chili \(WrappedData.name)").font(heading(18))
                Spacer()
                Text(String(d.year)).font(heading(20)).foregroundStyle(Ember.hotNight)
            }
            Spacer(minLength: 18)
            Text(d.top3.count > 2 ? "My top three" : d.top3.count == 2 ? "My top two" : "My number one").font(heading(42)).tracking(-1.4)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text("of \(String(d.year))").font(heading(42)).tracking(-1.4).foregroundStyle(Ember.hotNight)
            Spacer(minLength: 22)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(d.top3.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(i + 1)").font(heading(i == 0 ? 60 : 44)).tracking(-2).foregroundStyle(Ember.hotNight)
                            .frame(width: 46, alignment: .leading)
                        // Names never shrink to fit the height (they did, and came out smaller than the line under them):
                        // only a long name narrows, and the facts sit on one line.
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.place.name).font(heading(i == 0 ? 28 : 23)).tracking(-0.6)
                                .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                            // Never cut off with "…" on a card people share: drop the area, then the cuisine, before the verdict.
                            let kind = loc(t.place.realCuisine ?? t.place.experience.single)
                            let area = t.place.area.ifEmpty(t.place.cityName)
                            ViewThatFits(in: .horizontal) {
                                posterFacts([kind, area], t)
                                posterFacts([kind], t)
                                posterFacts([], t)
                            }
                        }
                    }
                    if i < d.top3.count - 1 { Rectangle().fill(HT.line).frame(height: 1) }
                }
            }
            Spacer(minLength: 18)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(d.spots)").font(heading(28)).foregroundStyle(Ember.hotNight)
                Text(countWord(d.spots, String(localized: "\(d.spots) spots"))).font(.system(size: 15, weight: .medium)).foregroundStyle(HT.cream2)
                if !d.cities.isEmpty {
                    Text("·").foregroundStyle(HT.cream2)
                    Text("\(d.cities.count)").font(heading(28)).foregroundStyle(Ember.hotNight)
                    Text(countWord(d.cities.count, String(localized: "\(d.cities.count) cities"))).font(.system(size: 15, weight: .medium)).foregroundStyle(HT.cream2)
                }
            }
            hotTakesFooter(link, String(localized: "What's your top three? Get Chili.")).padding(.top, 6)
        }
        .foregroundStyle(HT.cream)
        .padding(26)
        .background {
            ZStack {
                HT.char
                RadialGradient(stops: [.init(color: Ember.ember.opacity(0.55), location: 0), .init(color: Ember.wine.opacity(0.35), location: 0.45),
                                       .init(color: .clear, location: 1)],
                               center: UnitPoint(x: 0.85, y: 0), startRadius: 0, endRadius: 460)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

/// The poster for a year with no spots to rank: your count and the year's facts, in the same Ember look.
struct WrappedFactsCard: View {
    let d: WrappedData
    var link: String? = nil
    private func heading(_ s: CGFloat) -> Font { .custom("BricolageDisplay-SemiBold", fixedSize: s) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Chili \(WrappedData.name)").font(heading(18))
                Spacer()
                Text(String(d.year)).font(heading(20)).foregroundStyle(Ember.hotNight)
            }
            Spacer(minLength: 16)
            Text("\(d.spots)").font(heading(110)).tracking(-4).foregroundStyle(Ember.hotNight).lineLimit(1).minimumScaleFactor(0.5)
            Text(d.spots == 1 ? "spot this year" : "spots this year").font(heading(26)).tracking(-0.8)
            Spacer(minLength: 16)
            VStack(alignment: .leading, spacing: 12) {
                if let n1 = d.number1 { fact(String(localized: "Number one"), n1.place.name) }
                if let c = d.topCuisine { fact(String(localized: "Cuisine of the year"), loc(c.name)) }
                if let m = d.moment { fact(String(localized: "Peak hunger"), loc(m.name)) }
                fact(String(localized: "Critic type"), loc(d.critic))
                if !d.cities.isEmpty { fact(d.cities.count == 1 ? String(localized: "City") : String(localized: "Cities"), d.cities.prefix(3).map(\.name).joined(separator: ", ")) }
            }
            Spacer(minLength: 16)
            hotTakesFooter(link, String(localized: "What's your year look like? Get Chili."))
        }
        .foregroundStyle(HT.cream)
        .padding(24)
        .background {
            ZStack {
                HT.char
                RadialGradient(stops: [.init(color: Ember.ember.opacity(0.55), location: 0), .init(color: Ember.wine.opacity(0.35), location: 0.45),
                                       .init(color: .clear, location: 1)],
                               center: UnitPoint(x: 0.85, y: 0), startRadius: 0, endRadius: 460)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(HT.kicker)
            Text(value).font(.system(size: 19, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// November's teaser on Passport: it's coming, keep logging.
struct RecapTeaserCard: View {
    let year: Int
    var body: some View {
        let days = WrappedData.daysToGo
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(WrappedData.title(year)).font(Typo.display(24)).foregroundStyle(.white)
                Text("Served 1 December. Every spot you log until then counts.")
                    .font(Typo.secondary).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text("\(days)").font(Typo.display(30)).foregroundStyle(.white).contentTransition(.numericText())
                Text(days == 1 ? "day" : "days").font(Typo.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: 64, height: 64)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(20)
        .background(
            LinearGradient(colors: [Color(uiColor: UIColor(hex: 0x5A0E14)), Color(uiColor: UIColor(hex: 0x2A0A10))],
                           startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The Passport's way in, in season.
struct WrappedEntryCard: View {
    let year: Int
    var action: () -> Void
    @State private var shimmer = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(WrappedData.title(year)).font(Typo.display(26)).foregroundStyle(.white)
                    Text("Your year in food and drink is ready").font(Typo.secondary).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.primaryOnWhite)
                    .frame(width: 46, height: 46).background(.white, in: Circle())
                    .scaleEffect(shimmer ? 1.06 : 1)
            }
            .padding(20)
            .background(
                LinearGradient(colors: [Color(uiColor: UIColor(hex: 0xC21E2B)), Color(uiColor: UIColor(hex: 0x5A0E14))],
                               startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.pressable)
        .onAppear { if still { return }; withAnimation(.easeInOut(duration: 1.2).repeatForever()) { shimmer = true } }
    }
}

/// The poster's last line: your Hot Takes page when there is one, else the nudge to get Chili.
@ViewBuilder func hotTakesFooter(_ link: String?, _ fallback: String) -> some View {
    if let link {
        VStack(alignment: .leading, spacing: 1) {
            Text("All my picks").font(.system(size: 13, weight: .semibold)).foregroundStyle(HT.kicker)
            Text(link).font(.system(size: 14, weight: .semibold)).foregroundStyle(HT.cream.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.6)
        }
    } else {
        Text(fallback).font(.system(size: 14, weight: .medium)).foregroundStyle(HT.cream.opacity(0.5))
    }
}
