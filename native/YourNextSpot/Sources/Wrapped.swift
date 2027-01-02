import SwiftUI

// MARK: - Chili Hot Takes: your year in restaurants, cafés and bars, as tap-through stories
//
// Shows up on the Passport from 1 to 31 December (with a teaser in November), or any time with -wrapped.
// Every number comes from your own visits that year.

struct WrappedData {
    let year: Int
    /// Hot Takes for a city, over every year: its key. Nil: the year's.
    var city: String? = nil
    /// The year going on now: only that one says "this year" and has a page on the web.
    var current: Bool { city == nil && year == Facts.thisYear }
    /// "2026", or "Tokyo".
    var title: String { city.map { locCity($0) } ?? String(year) }
    let visits: Int
    let spots: Int
    let firstTimers: Int
    let topCuisine: (name: String, count: Int)?
    let number1: (place: Place, visits: Int, rating: Rating)?
    let cities: [(name: String, flag: String, spots: Int)]
    /// When you were out the most, and the moment you're a person of, once it's a third of your year.
    let peak: Facts.Peak?
    let person: (moment: String, share: Int)?
    let month: (index: Int, name: String, visits: Int)?
    let obsessed: Int
    let critic: String
    /// Who you were out with the most. More than one: they're level, and nobody's crowned.
    let crew: [Facts.Person]
    let split: [(Experience, Int)]
    /// The year's best three. For the share card.
    var top3: [(place: Place, visits: Int, rating: Rating)] = []
    /// The same order, five deep: for the Hot Takes page.
    var top5: [(place: Place, visits: Int, rating: Rating)] = []
    /// Visits in each month, January first.
    var months: [Int] = []
    /// Visits at each verdict, Never again first, Obsessed last.
    var verdicts: [Int] = []

    @MainActor
    static func make(store: Store, year: Int, city: String? = nil) -> WrappedData {
        // Made to be shown around (and a public page): nothing from a Just me visit is in it.
        let vs = store.openVisits.filter { v in city.map { v.place.cityKey == $0 } ?? (v.year == year) }
        let cityGroups = Dictionary(grouping: vs.filter { $0.place.cityKey != Facts.nowhere }, by: \.place.cityKey)
        let cities = cityGroups.map { (name: $0.key, flag: City.flag($0.value.first { !$0.place.country.isEmpty }?.place.country ?? ""), spots: Facts.spots($0.value).count) }
            .sorted { ($0.spots, $1.name) > ($1.spots, $0.name) }
        let critic = Facts.critic((1...5).map { r in vs.count { $0.rating.rawValue == r } })
        // By the year's last verdict on each, then your overall order (the November top five included).
        let ranked = store.rankedOverall(in: vs).map { (place: $0.place, visits: $0.visits, rating: $0.rating) }
        let leaders = Facts.leaders(store.crew(vs))

        return WrappedData(
            year: year, city: city, visits: vs.count, spots: ranked.count,
            firstTimers: city == nil ? store.newSpots(in: year).filter { !$0.isJustMe }.count : 0,
            topCuisine: Facts.cuisines(vs).first.map { (name: $0.name, count: $0.visits) },
            number1: ranked.first,
            cities: city == nil ? cities : [],
            peak: Facts.peak(vs), person: Facts.person(vs),
            month: city != nil ? nil : Facts.busiestMonth(vs).map { (index: $0.month.month - 1, name: Facts.calendar.standaloneMonthSymbols[$0.month.month - 1], visits: $0.visits) },
            obsessed: ranked.count { $0.rating == .obsessed }, critic: critic,
            crew: leaders,
            split: Facts.mix(vs).map { ($0.kind, $0.visits) },
            top3: Array(ranked.prefix(3)),
            top5: Array(ranked.prefix(5)),
            months: city == nil ? Facts.months(vs) : [],
            verdicts: Rating.allCases.map { r in vs.filter { $0.rating == r }.count }
        )
    }

    var cuisineWords: String { city == nil ? String(localized: "Cuisine of the year") : String(localized: "What you ate and drank most") }

    /// What the year-end recap is called. One place to change it.
    static let name = String(localized: "Hot Takes")
    /// How the year's recap is written: "Your 2026 Hot Takes".
    static func title(_ year: Int) -> String { String(localized: "Your \(String(year)) Hot Takes") }

    /// November: the recap is coming. Counts down to 1 December.
    static var teaser: Bool {
        if Launch.has("-wrapped") { return false }
        return Facts.thisMonth == 11
    }
    static var daysToGo: Int {
        let cal = Facts.calendar
        let y = Facts.thisYear
        guard let dec1 = cal.date(from: DateComponents(year: y, month: 12, day: 1)) else { return 0 }
        return max(0, cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: dec1).day ?? 0)
    }

    /// Out 1 to 31 December, like the other year-end recaps.
    static var season: Bool {
        if Launch.has("-wrapped") { return true }
        return Facts.thisMonth == 12
    }
    /// It's only out in December, so it's always this year's.
    static var wrappedYear: Int { Facts.thisYear }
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
    static let kicker = Ember.c(0xFF4438)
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
    /// A photo slide: its words sit at the bottom, clear of the top row by themselves.
    var full = false
    /// It has a button of its own, so it lies over the tap areas.
    var hasButton = false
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
            // Never smaller than the screen: that left a strip down each side.
            .scaleEffect(breathe ? 1.1 : 1, anchor: at)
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
                .padding(.horizontal, Theme.margin)
                // Centred in the room under the top row, not behind it.
                .padding(.top, slide.full ? 0 : 72)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .id(slide.id)
                .transition(.opacity)
                // The page with the share button lies over the tap areas, or they'd take its taps.
                .zIndex(slide.hasButton ? 1 : 0)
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
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 40, height: 40)
                            .background(.white.opacity(0.12), in: Circle()).contentShape(Circle())
                    }
                    .accessibilityLabel("Close")
                    Text("Chili \(WrappedData.name)").font(Typo.fixedDisplay(19)).tracking(-0.5)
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
                }
                .foregroundStyle(HT.cream)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8)
        }
        .animation(.spring(duration: 0.45, bounce: 0.15), value: index)
        .sensoryFeedback(.impact(weight: .light), trigger: index)
        // Night colours in both modes; a story has no status bar.
        .environment(\.colorScheme, .dark)
        .statusBarHidden(true)
        .onAppear {
            if built.isEmpty { built = makeSlides() }
            RecapMusic.shared.start()
            if let p = d.number1?.place { Task { await PlaceImages.shared.prefetch([p], size: CGSize(width: 900, height: 1000)) } }
            if hotLink == nil { hotLink = HotTakesLink.cached(d) }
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
                                text: String(localized: "My \(d.title) in spots, on Chili: \((hotLink ?? HotTakesLink.cached(d) ?? ShareLinks.appStore(.story)).absoluteString)"),
                                title: String(localized: "My \(d.title) on Chili"), counts: .hottakes) {
                    Label("Share my \(d.title) Hot Takes", systemImage: "square.and.arrow.up").font(Typo.headline)
                }
                // The year as a 15-second map video, for Reels, TikTok and Stories: a quiet line well under the share button.
                if d.city == nil, YearVideo.available(store: store, year: d.year) { YearVideoButton(year: d.year) }
            }
            .presentationDetents([.height(d.city == nil && YearVideo.available(store: store, year: d.year) ? 220 : 160)]).presentationBackground(Theme.ground)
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
        func add<B: View, V: View>(full: Bool = false, hasButton: Bool = false, @ViewBuilder _ backdrop: () -> B, @ViewBuilder _ v: () -> V) {
            out.append(WrappedSlide(id: out.count, backdrop: AnyView(backdrop().frame(maxWidth: .infinity, maxHeight: .infinity)), content: AnyView(v()), full: full, hasButton: hasButton))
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
                Text("Your").font(Typo.fixedDisplay(40)).tracking(-1.2)
                Text(d.title).font(Typo.fixedDisplay(168)).tracking(-7).foregroundStyle(Ember.hotNight)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: Ember.ember.opacity(0.55), radius: 30)
                Text("in restaurants, cafés and bars.").font(Typo.fixedDisplay(30)).tracking(-0.9)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Tap through. No skipping the good bits.").font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 16)
                Spacer()
            }
        }

        // 2. How often you went out, and where it went.
        add({ HTGlow(at: .topLeading, radius: 560, strength: 0.5) }) {
            VStack(alignment: .leading, spacing: 8) {
                Spacer()
                HTKicker(text: d.current ? String(localized: "This year you went out") : String(localized: "In \(d.title) you went out"))
                CountUp(value: d.visits, fixed: 170).foregroundStyle(Ember.hotNight)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: Ember.ember.opacity(0.45), radius: 26)
                Text("times, to \(d.spots) different spots.").font(Typo.fixedDisplay(30)).tracking(-0.9)
                    .fixedSize(horizontal: false, vertical: true)
                if d.firstTimers > 0 {
                    Text("\(d.firstTimers) of them brand new to you. Adventurous.").font(Typo.body).foregroundStyle(HT.cream2)
                }
                HTSplit(split: d.split).padding(.top, 28)
                Spacer()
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
                    HTKicker(text: d.cuisineWords, color: Ember.c(0xFFC49A))
                    Text(loc(c.name)).font(Typo.fixedDisplay(92)).tracking(-3.5).lineLimit(2).minimumScaleFactor(0.45)
                    Text(c.count >= 5 ? "\(c.count) times. At this point it's a personality trait." : "\(c.count) times. A pattern is forming.")
                        .font(Typo.fixedDisplay(24)).tracking(-0.6).foregroundStyle(HT.cream.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            }
        }

        // 4. Your number one: its photo, full bleed, and a hot 1.
        if let n1 = d.number1 {
            add(full: true, {
                GeometryReader { g in
                    // The picture ends where the words begin: they need 480pt with a two-line name.
                    let art = max(200, min(g.size.height * 0.64, g.size.height - 480))
                    ZStack(alignment: .top) {
                        PlaceThumb(place: n1.place, size: CGSize(width: 900, height: 1000), corner: 0, hero: true)
                            .environment(\.noStreet, true)   // it's shaded to its foot, and sent to friends
                            .frame(width: g.size.width, height: art).clipped()
                            .overlay(LinearGradient(stops: [.init(color: HT.char.opacity(0.6), location: 0), .init(color: HT.char.opacity(0), location: 0.24),
                                                            .init(color: HT.char.opacity(0), location: 0.36), .init(color: HT.char.opacity(0.18), location: 0.55),
                                                            .init(color: HT.char.opacity(0.55), location: 0.75), .init(color: HT.char.opacity(0.88), location: 0.9), .init(color: HT.char, location: 1)],
                                                    startPoint: .top, endPoint: .bottom))
                        HTGlow(at: .bottom, radius: 420, strength: 0.55)
                    }
                }
            }) {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer()
                    HTKicker(text: String(localized: "Your number one"))
                    Text("1").font(Typo.fixedDisplay(180)).tracking(-6).foregroundStyle(Ember.hotNight)
                        .shadow(color: Ember.ember.opacity(0.55), radius: 26)
                        .padding(.bottom, -18)
                    Text(n1.place.name).font(Typo.fixedDisplay(44)).tracking(-1.4).lineLimit(4).minimumScaleFactor(0.6)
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
                    Text(d.cities.count == 1 ? d.visits < 10 ? "One city so far." : "One city, thoroughly eaten." : "\(d.cities.count) cities, eaten and drunk.")
                        .font(Typo.fixedDisplay(40)).tracking(-1.3).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                    // The map goes when a small iPhone has no room for it over five cities.
                    ViewThatFits(in: .vertical) {
                        VStack(spacing: 8) { HTWorld(cities: d.cities); HTCities(cities: Array(d.cities.prefix(5))) }
                        HTCities(cities: Array(d.cities.prefix(5)))
                    }
                    .padding(.top, 20)
                    Spacer()
                }
            }
        }

        // 6. When you go: the moment, and the year as twelve bars.
        // Level days name no day, and the page still has your year to show.
        if d.peak != nil || d.person != nil || (d.month?.visits ?? 0) > 2 {
            add({ HTGlow(at: .topTrailing, color: HT.saffron, radius: 520, strength: 0.42) }) {
                VStack(alignment: .leading, spacing: 6) {
                    Spacer()
                    HTKicker(text: d.peak == nil && d.person == nil ? String(localized: "When you go") : String(localized: "Peak hunger"))
                    if let m = d.person {
                        Text("You're a").font(Typo.fixedDisplay(34)).tracking(-1)
                        Text(loc(m.moment).lowercased()).font(Typo.fixedDisplay(96)).tracking(-4).foregroundStyle(Ember.hotNight)
                            .lineLimit(1).minimumScaleFactor(0.45)
                        Text("person. \(m.share)% of your outings.").font(Typo.fixedDisplay(28)).tracking(-0.8)
                        if let peak = d.peak { Text("\(peak.label.prefix(1).uppercased() + peak.label.dropFirst()) most of all.").font(Typo.body).foregroundStyle(HT.cream2) }
                    } else if let peak = d.peak {
                        // No one moment has a third of your year: the day you're out the most, and no more than that.
                        Text(peak.label.prefix(1).uppercased() + peak.label.dropFirst()).font(Typo.fixedDisplay(72)).tracking(-3).foregroundStyle(Ember.hotNight)
                            .lineLimit(2).minimumScaleFactor(0.45)
                        Text("That's \(peak.visits) of your \(d.visits) visits.").font(Typo.fixedDisplay(28)).tracking(-0.8)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if d.months.count == 12, d.months.contains(where: { $0 > 0 }) {
                        HTMonths(months: d.months, busiest: d.month?.index).padding(.top, 30)
                        if let mo = d.month {
                            Text("\(mo.name) was your hungriest month, with \(mo.visits) visits.")
                                .font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 8)
                        }
                    }
                    Spacer()
                }
            }
        }

        // 7. Critic type, with every verdict you gave as one heat bar.
        add({ HTGlow(at: .bottom, color: Ember.wine, radius: 560, strength: 0.9) }) {
            VStack(alignment: .leading, spacing: 10) {
                Spacer()
                HTKicker(text: String(localized: "Critic type"))
                Text(loc(d.critic) + ".").font(Typo.fixedDisplay(58)).tracking(-2).lineLimit(2).minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                if d.verdicts.count == 5, d.verdicts.contains(where: { $0 > 0 }) {
                    HTVerdicts(counts: d.verdicts).padding(.top, 20)
                }
                Text(d.obsessed == 0 ? d.current ? "Nothing made you Obsessed this year. Next year, surely." : "Nothing made you Obsessed." : "\(d.obsessed) spots made you Obsessed. They should frame that.")
                    .font(Typo.body).foregroundStyle(HT.cream2).padding(.top, 12)
                if let c = d.crew.first, d.crew.count == 1 || c.n > 1 {
                    VStack(alignment: .leading, spacing: 2) {
                        HTKicker(text: String(localized: "Who you go out with most"))
                        // Level at the top: the same words as on Passport, and nobody's crowned.
                        Text(d.crew.count == 1 ? c.name : d.crew.count == 2 ? String(localized: "\(c.name) and \(d.crew[1].name)") : String(localized: "A \(d.crew.count)-way tie"))
                            .font(Typo.fixedDisplay(30)).tracking(-0.9).fixedSize(horizontal: false, vertical: true)
                        Text(d.crew.count == 1 ? String(localized: "\(c.n) outings together") : String(localized: "\(c.n) outings each")).font(Typo.body).foregroundStyle(HT.cream2)
                    }
                    .padding(.top, 22)
                }
                Spacer()
            }
        }

        // 8. The poster to share, on the wine band.
        add(hasButton: true, {
            ZStack {
                Ember.band
                HTGlow(at: .top, color: Ember.ember, radius: 460, strength: 0.4)
            }
        }) {
            // A small phone gets a smaller preview, or the page is taller than the screen and pushes the story bars off the top.
            let tall = min(480, max(360, UIScreen.main.bounds.height - 230))
            VStack(spacing: 22) {
                Spacer()
                // The preview is the share card itself, at its own 9:16 shape, scaled down: nothing cut off.
                poster.frame(width: 360, height: 640).scaleEffect(tall / 640).frame(width: tall * 9 / 16, height: tall)
                    .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
                    .allowsHitTesting(false)   // taps on the poster still go back or on
                Button {
                    let r = ImageRenderer(content: posterView(HotTakesLink.cached(d)).frame(width: 360, height: 640))
                    r.scale = 3
                    shareImage = r.uiImage
                } label: {
                    Label(d.current ? "Share my year" : "Share my \(d.title)", systemImage: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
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

    private var poster: AnyView { posterView(HotTakesLink.cached(d)) }

    private func posterView(_ link: URL?) -> AnyView {
        let l = link.map(HotTakesLink.short)
        return d.top3.isEmpty ? AnyView(WrappedFactsCard(d: d, link: l)) : AnyView(WrappedSummaryCard(d: d, link: l))
    }
}

struct WrappedBigNumber: View {
    let value: Int
    let color: Color
    var body: some View { CountUp(value: value, fixed: 130).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5) }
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
                        Text("\(item.1)").font(Typo.fixedDisplay(32)).foregroundStyle(HT.kind(item.0))
                        Text(item.0.name).font(.system(size: 14, weight: .medium)).foregroundStyle(HT.cream2)
                    }
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.3)) { grow = true } }
        .accessibilityElement(children: .combine)
    }
}

/// The year's cities on the same map as Passport's, always the night one.
private struct HTWorld: View {
    let cities: [(name: String, flag: String, spots: Int)]
    @EnvironmentObject private var store: Store
    var body: some View {
        WorldMap(cities: cities.compactMap { c in store.cities.first { $0.id == c.name }.map { ($0, c.spots) } })
            .frame(height: 200).environment(\.colorScheme, .dark)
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
                        Text([c.flag, locCity(c.name)].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.fixedDisplay(26)).tracking(-0.7).lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 10)
                        Text("\(c.spots)").font(Typo.fixedDisplay(26)).foregroundStyle(Ember.hotNight)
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
    /// The one the line under it names: level with another, only that one glows.
    let busiest: Int?
    @State private var grow = false
    var body: some View {
        let most = max(1, months.max() ?? 1)
        let letters = Calendar.current.veryShortMonthSymbols
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<12, id: \.self) { i in
                let top = i == busiest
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

/// Every verdict you gave this year as one bar, Never again to Obsessed, in the verdicts' own colours.
private struct HTVerdicts: View {
    /// Counts indexed Never again first, Obsessed last.
    let counts: [Int]
    @State private var grow = false
    var body: some View {
        let total = max(1, counts.reduce(0, +))
        let given = Rating.allCases.filter { counts[$0.rawValue - 1] > 0 }
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { g in
                HStack(spacing: 4) {
                    ForEach(given) { r in
                        Capsule().fill(r.color)
                            .frame(width: max(8, (g.size.width - 4 * CGFloat(max(0, given.count - 1))) * CGFloat(counts[r.rawValue - 1]) / CGFloat(total) * (grow ? 1 : 0.02)))
                    }
                }
            }
            .frame(height: 14)
            // One column each, all the same width: the dot says which part of the bar it is.
            HStack(alignment: .top, spacing: 8) {
                ForEach(given) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(r.color).frame(width: 8, height: 8)
                            Text("\(counts[r.rawValue - 1])").font(Typo.fixedDisplay(24)).foregroundStyle(HT.cream)
                        }
                        Text(r.short).font(.system(size: 13, weight: .medium)).foregroundStyle(HT.cream2).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.3)) { grow = true } }
        .accessibilityElement(children: .combine)
    }
}

/// The poster that gets shared: story-sized, char with an ember glow, your top three of the year as big ranked rows.
struct WrappedSummaryCard: View {
    let d: WrappedData
    /// Your Hot Takes page, without the scheme. Takes the place of the "Get Chili" line.
    var link: String? = nil
    private func heading(_ s: CGFloat) -> Font { Typo.fixedDisplay(s) }

    /// One line under a ranked name: the facts that fit, then the verdict in the kicker colour.
    private func posterFacts(_ facts: [String], _ t: (place: Place, visits: Int, rating: Rating)) -> some View {
        let meta = facts.filter { !$0.isEmpty }.joined(separator: ", ")
        return (Text(meta.isEmpty ? "" : meta + ", ").foregroundStyle(HT.cream2)
                + Text(t.visits > 1 ? String(localized: "\(t.rating.word), \(t.visits) visits") : t.rating.word).foregroundStyle(HT.kicker))
            .font(.system(size: 14, weight: .medium)).lineLimit(1).fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Chili \(WrappedData.name)").font(heading(18))
                Spacer()
                Text(d.title).font(heading(20)).foregroundStyle(Ember.hotNight)
            }
            Spacer(minLength: 18)
            Text(d.top3.count > 2 ? "My top three" : d.top3.count == 2 ? "My top two" : "My number one").font(heading(42)).tracking(-1.4)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(d.city == nil ? "of \(d.title)" : "in \(d.title)").font(heading(42)).tracking(-1.4).foregroundStyle(Ember.hotNight)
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(d.spots)").font(heading(28)).foregroundStyle(Ember.hotNight)
                Text(countWord(d.spots, String(localized: "\(d.spots) spots"))).font(.system(size: 15, weight: .medium)).foregroundStyle(HT.cream2)
                if !d.cities.isEmpty {
                    Text("\(d.cities.count)").font(heading(28)).foregroundStyle(Ember.hotNight).padding(.leading, 12)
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
    private func heading(_ s: CGFloat) -> Font { Typo.fixedDisplay(s) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Chili \(WrappedData.name)").font(heading(18))
                Spacer()
                Text(d.title).font(heading(20)).foregroundStyle(Ember.hotNight)
            }
            Spacer(minLength: 16)
            Text("\(d.spots)").font(heading(110)).tracking(-4).foregroundStyle(Ember.hotNight).lineLimit(1).minimumScaleFactor(0.5)
            Text(!d.current ? (d.spots == 1 ? "spot" : "spots") : d.spots == 1 ? "spot this year" : "spots this year").font(heading(26)).tracking(-0.8)
            Spacer(minLength: 16)
            VStack(alignment: .leading, spacing: 12) {
                if let n1 = d.number1 { fact(String(localized: "Number one"), n1.place.name) }
                if let c = d.topCuisine { fact(d.cuisineWords, loc(c.name)) }
                if let p = d.peak { fact(String(localized: "Peak hunger"), p.label.prefix(1).uppercased() + p.label.dropFirst()) }
                fact(String(localized: "Critic type"), loc(d.critic))
                if !d.cities.isEmpty { fact(d.cities.count == 1 ? String(localized: "City") : String(localized: "Cities"), d.cities.prefix(3).map { locCity($0.name) }.joined(separator: ", ")) }
            }
            Spacer(minLength: 16)
            hotTakesFooter(link, d.current ? String(localized: "What's your year look like? Get Chili.") : String(localized: "Get Chili."))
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
                Text(WrappedData.title(year)).typo(.section).foregroundStyle(.white)
                Text("Ready on 1 December. Every spot you log until then counts.")
                    .font(Typo.secondary).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text("\(days)").typo(.title).foregroundStyle(.white).contentTransition(.numericText())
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
                    Text(WrappedData.title(year)).typo(.section).foregroundStyle(.white)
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
