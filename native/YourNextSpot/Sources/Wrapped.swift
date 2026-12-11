import SwiftUI

// MARK: - Chili Wrapped: your year in food and drink, as tap-through stories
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
    /// The year's best three: best verdict, then most visits, then the latest. For the share card.
    var top3: [(place: Place, visits: Int, rating: Rating)] = []

    @MainActor
    static func make(store: Store, year: Int) -> WrappedData {
        let cal = Calendar.current
        let vs = store.visits.filter { cal.component(.year, from: $0.visitDate) == year }
        // Same counting as Home and the Passport: a place with several outlets is one spot.
        let spotIDs = Set(vs.map { Outlet.key($0.place) })
        let before = Set(store.visits.filter { cal.component(.year, from: $0.visitDate) < year }.map { Outlet.key($0.place) })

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
        let critic = share > 0.4 ? "The hype machine" : share > 0.15 ? "The fair judge" : obsessed > 0 ? "The tough crowd" : "The unimpressed"
        let crew = top(vs.flatMap(\.with))
        let split = Experience.allCases.map { e in (e, vs.filter { $0.place.experience == e }.count) }
        let top3: [(place: Place, visits: Int, rating: Rating)] = byPlace.values.compactMap { g in
            guard let latest = g.max(by: { $0.visitDate < $1.visitDate }) else { return nil }
            return (place: latest.place, visits: g.count, rating: g.map(\.rating).max { $0.rawValue < $1.rawValue } ?? latest.rating)
        }
        .sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            if a.visits != b.visits { return a.visits > b.visits }
            return a.place.name < b.place.name
        }
        .prefix(3).map { $0 }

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
            top3: top3
        )
    }

    /// What the year-end recap is called. One place to change it.
    static let name = "Hot Takes"
    /// How the year's recap is written: "Your 2026 Hot Takes".
    static func title(_ year: Int) -> String { "Your \(String(year)) \(name)" }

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

struct WrappedSlide: Identifiable {
    let id: Int
    let paper: Color
    let ink: Color
    let content: AnyView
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
    /// Built once: the progress bar ticks on its own, so the slides never rebuild 20 times a second.
    @State private var built: [WrappedSlide] = []
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ObservedObject private var music = RecapMusic.shared

    var body: some View {
        let s = built.isEmpty ? makeSlides() : built
        let slide = s[min(index, s.count - 1)]
        ZStack(alignment: .top) {
            slide.paper.ignoresSafeArea()
            slide.content
                .foregroundStyle(slide.ink)
                .padding(.horizontal, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .id(slide.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)), removal: .opacity))
            // Tap left to go back, right to go on. Hold to pause.
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { go(-1, count: s.count) }
                Color.clear.contentShape(Rectangle()).onTapGesture { go(1, count: s.count) }
                    .frame(maxWidth: .infinity)
            }
            .onLongPressGesture(minimumDuration: 0.2, pressing: { paused = $0 }, perform: {})
            .accessibilityHidden(true)
            VStack(spacing: 12) {
                // VoiceOver reads at its own pace: no auto-advance, swipe actions instead.
                WrappedProgress(count: s.count, index: index, ink: slide.ink, paused: $paused, still: voiceOver || Launch.has("-slide")) {
                    if index < s.count - 1 { index += 1 }
                }
                HStack {
                    Text("Chili \(WrappedData.name)").font(Typo.headline)
                    Spacer()
                    if RecapMusic.available {
                        Button { music.toggleMute() } label: {
                            Image(systemName: music.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(music.muted ? "Turn music on" : "Turn music off")
                    }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close")
                }
                .foregroundStyle(slide.ink)
            }
            .padding(.horizontal, 16).padding(.top, 8)
        }
        .animation(.spring(duration: 0.45, bounce: 0.15), value: index)
        .sensoryFeedback(.impact(weight: .light), trigger: index)
        .onAppear {
            if built.isEmpty { built = makeSlides() }
            RecapMusic.shared.start()
            if let p = d.number1?.place { Task { await PlaceImages.shared.prefetchCovers([p]) } }
        }
        .onDisappear { RecapMusic.shared.stop() }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Next slide") { go(1, count: s.count) }
        .accessibilityAction(named: "Previous slide") { go(-1, count: s.count) }
        .accessibilityScrollAction { edge in go(edge == .trailing || edge == .bottom ? 1 : -1, count: s.count) }
        .sheet(item: Binding(get: { shareImage.map(IdentifiedImage.init) }, set: { shareImage = $0?.image })) { item in
            RichShareButton(image: { item.image }, url: nil,
                            text: "My \(String(d.year)) in spots, on Chili: \(ShareLinks.appStore?.absoluteString ?? AppConfig.apiBase.absoluteString)",
                            title: "My \(String(d.year)) on Chili") {
                Label("Share my \(String(d.year)) \(WrappedData.name)", systemImage: "square.and.arrow.up").font(Typo.headline)
            }
            .presentationDetents([.height(160)]).presentationBackground(Theme.ground)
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
        let chilli = Color(uiColor: UIColor(hex: 0xC21E2B)), ink = Color(uiColor: UIColor(hex: 0x1E1A16))
        let cream = Color(uiColor: UIColor(hex: 0xFFF5EA)), peach = Color(uiColor: UIColor(hex: 0xF6D5D1))
        let green = Color(uiColor: UIColor(hex: 0x2F7D32)), caramel = Color(uiColor: UIColor(hex: 0x7A4A2E))
        var out: [WrappedSlide] = []
        func add<V: View>(_ paper: Color, _ inkc: Color, @ViewBuilder _ v: () -> V) {
            out.append(WrappedSlide(id: out.count, paper: paper, ink: inkc, content: AnyView(v())))
        }

        add(chilli, .white) {
            VStack(alignment: .leading, spacing: 14) {
                Spacer()
                Text("Your").font(Typo.display(44))
                Text(String(d.year)).font(Typo.display(120)).minimumScaleFactor(0.6).lineLimit(1)
                Text("in food and drink.").font(Typo.display(36))
                Text("Tap through. No skipping the good bits.").font(Typo.body).opacity(0.85).padding(.top, 8)
                Spacer(); Spacer()
            }
        }

        add(cream, ink) {
            VStack(alignment: .leading, spacing: 18) {
                Spacer()
                Text("This year you went out").font(Typo.display(30))
                WrappedBigNumber(value: d.visits, color: chilli)
                Text("times, to \(d.spots) different \(d.spots == 1 ? "spot" : "spots").").font(Typo.display(28))
                if d.firstTimers > 0 {
                    Text("\(d.firstTimers) of them were brand new to you. Adventurous.").font(Typo.body).opacity(0.7)
                }
                WrappedSplit(split: d.split)
                Spacer(); Spacer()
            }
        }

        if let c = d.topCuisine {
            add(peach, ink) {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer()
                    Text("Your cuisine of the year").font(Typo.display(28))
                    Text(c.name).font(Typo.display(76)).minimumScaleFactor(0.5).lineLimit(2)
                    Text("\(c.count) \(c.count == 1 ? "visit" : "visits"). At this point it's a personality trait.").font(Typo.body).opacity(0.75)
                    Spacer(); Spacer()
                }
            }
        }

        if let n1 = d.number1 {
            add(n1.rating.color, .white) {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer()
                    Text("Your number one").font(Typo.display(28))
                    PlaceThumb(place: n1.place, size: CGSize(width: 340, height: 260), corner: 26, hero: true)
                        .frame(height: 240)
                        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white, lineWidth: 4))
                    Text(n1.place.name).font(Typo.display(42)).minimumScaleFactor(0.6).lineLimit(2)
                    Text(n1.visits > 1 ? "\(n1.visits) visits and still \(n1.rating.word.lowercased()). Loyal." : "Rated \(n1.rating.word.lowercased()). Go back soon.")
                        .font(Typo.body).opacity(0.9)
                    Spacer()
                }
            }
        }

        if !d.cities.isEmpty {
            add(green, .white) {
                VStack(alignment: .leading, spacing: 14) {
                    Spacer()
                    Text(d.cities.count == 1 ? "One city, thoroughly eaten" : "You ate your way through \(d.cities.count) cities").font(Typo.display(32))
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(d.cities.prefix(5).enumerated()), id: \.offset) { i, c in
                            HStack {
                                Text("\(c.flag) \(c.name)".trimmingCharacters(in: .whitespaces)).font(Typo.display(26))
                                Spacer()
                                Text("\(c.spots) \(c.spots == 1 ? "spot" : "spots")").font(Typo.body).opacity(0.8)
                            }
                            .staggerIn(i, step: 0.15)
                        }
                    }
                    .padding(.top, 8)
                    Spacer(); Spacer()
                }
            }
        }

        if let m = d.moment {
            add(caramel, .white) {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer()
                    Text("You're a").font(Typo.display(30))
                    Text(m.name.lowercased()).font(Typo.display(84)).minimumScaleFactor(0.5).lineLimit(1)
                    Text("person. \(m.share)% of your outings, to be exact.").font(Typo.display(26))
                    if let mo = d.month {
                        Text("And \(mo.name) was your hungriest month, with \(mo.visits) \(mo.visits == 1 ? "visit" : "visits").")
                            .font(Typo.body).opacity(0.85).padding(.top, 10)
                    }
                    Spacer(); Spacer()
                }
            }
        }

        add(ink, .white) {
            VStack(alignment: .leading, spacing: 16) {
                Spacer()
                Text("Critic type").font(Typo.display(26)).opacity(0.8)
                Text(d.critic).font(Typo.display(58)).minimumScaleFactor(0.6).lineLimit(2)
                Text(d.obsessed == 0 ? "Nothing made you Obsessed this year. Next year, surely." : "\(d.obsessed) \(d.obsessed == 1 ? "spot" : "spots") made you Obsessed. They should frame that.")
                    .font(Typo.body).opacity(0.85)
                if let c = d.crew {
                    Text("Partner in crime: \(c.name), \(c.visits) \(c.visits == 1 ? "outing" : "outings") together.")
                        .font(Typo.body).opacity(0.85).padding(.top, 6)
                }
                Spacer(); Spacer()
            }
        }

        add(chilli, .white) {
            VStack(spacing: 18) {
                Spacer()
                // The preview is the share card itself, at its own 9:16 shape, scaled down: nothing cut off.
                (d.top3.isEmpty ? AnyView(WrappedFactsCard(d: d)) : AnyView(WrappedSummaryCard(d: d))).frame(width: 360, height: 640).scaleEffect(0.75).frame(width: 270, height: 480)
                    .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                Button {
                    let r = ImageRenderer(content: (d.top3.isEmpty ? AnyView(WrappedFactsCard(d: d)) : AnyView(WrappedSummaryCard(d: d))).frame(width: 360, height: 640))
                    r.scale = 3
                    shareImage = r.uiImage
                } label: {
                    Label("Share my year", systemImage: "square.and.arrow.up").font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(ink).background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressable)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        return out
    }
}

struct WrappedBigNumber: View {
    let value: Int
    let color: Color
    var body: some View { CountUp(value: value, font: Typo.display(130)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5) }
}

/// Restaurants, coffee, bars as one bar split three ways.
struct WrappedSplit: View {
    let split: [(Experience, Int)]
    @State private var grow = false
    var body: some View {
        let total = max(1, split.map(\.1).reduce(0, +))
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 4) {
                    ForEach(split.filter { $0.1 > 0 }, id: \.0) { item in
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(item.0.color)
                            .frame(width: max(8, (g.size.width - 8) * CGFloat(item.1) / CGFloat(total) * (grow ? 1 : 0.02)))
                    }
                }
            }
            .frame(height: 22)
            HStack(spacing: 14) {
                ForEach(split.filter { $0.1 > 0 }, id: \.0) { item in
                    HStack(spacing: 5) {
                        Circle().fill(item.0.color).frame(width: 9, height: 9)
                        Text("\(item.1) \(item.0.name.lowercased())").font(Typo.secondary)
                    }
                }
            }
        }
        .padding(.top, 10)
        .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.3)) { grow = true } }
    }
}

/// The poster that gets shared: story-sized, burgundy, your top three of the year as big ranked rows.
struct WrappedSummaryCard: View {
    let d: WrappedData
    private let burgundy = Color(uiColor: UIColor(hex: 0x5C1A1F))
    private let cream = Color(uiColor: UIColor(hex: 0xFFF5EA))
    private func heading(_ s: CGFloat) -> Font { .custom("BricolageDisplay-SemiBold", fixedSize: s) }
    private func number(_ s: CGFloat) -> Font { .custom("FrauncesDisplay-SemiBold", fixedSize: s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFit().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Chili \(WrappedData.name)").font(heading(18))
                Spacer()
                Text(String(d.year)).font(number(20))
            }
            Spacer(minLength: 18)
            Text(d.top3.count > 1 ? "My top \(d.top3.count == 2 ? "two" : "three")" : "My number one").font(heading(40)).lineLimit(1).minimumScaleFactor(0.6)
            Text("of \(String(d.year))").font(heading(40)).opacity(0.55)
            Spacer(minLength: 22)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(d.top3.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(i + 1)").font(number(i == 0 ? 64 : 48)).frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.place.name).font(heading(i == 0 ? 28 : 23)).lineLimit(2).minimumScaleFactor(0.6)
                            Text([t.place.realCuisine ?? t.place.experience.single, t.place.area.ifEmpty(t.place.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 14, weight: .medium)).opacity(0.7).lineLimit(1)
                            Text(t.visits > 1 ? "\(t.rating.word) · \(t.visits) visits" : t.rating.word)
                                .font(.system(size: 14, weight: .semibold)).opacity(0.9)
                        }
                    }
                    if i < d.top3.count - 1 { Rectangle().fill(cream.opacity(0.18)).frame(height: 1) }
                }
            }
            Spacer(minLength: 18)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(d.spots)").font(number(26))
                Text(d.spots == 1 ? "spot" : "spots").font(.system(size: 15, weight: .medium)).opacity(0.75)
                if !d.cities.isEmpty {
                    Text("·").opacity(0.5)
                    Text("\(d.cities.count)").font(number(26))
                    Text(d.cities.count == 1 ? "city" : "cities").font(.system(size: 15, weight: .medium)).opacity(0.75)
                }
            }
            Text("What's your top three? Get Chili.").font(.system(size: 14, weight: .medium)).opacity(0.6).padding(.top, 6)
        }
        .foregroundStyle(cream)
        .padding(26)
        .background(burgundy)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

/// The earlier cream poster, kept for a year with no spots to rank.
struct WrappedFactsCard: View {
    let d: WrappedData
    var body: some View {
        let chilli = Color(uiColor: UIColor(hex: 0xC21E2B)), ink = Color(uiColor: UIColor(hex: 0x1E1A16))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image("Logo").resizable().scaledToFit().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("Chili \(WrappedData.name)").font(Typo.display(20))
                Spacer()
                Text(String(d.year)).font(Typo.display(20))
            }
            Spacer(minLength: 16)
            Text("\(d.spots)").font(Typo.display(96)).foregroundStyle(chilli).lineLimit(1).minimumScaleFactor(0.5)
            Text(d.spots == 1 ? "spot this year" : "spots this year").font(Typo.display(24))
            Spacer(minLength: 16)
            VStack(alignment: .leading, spacing: 12) {
                if let n1 = d.number1 { fact("Number one", n1.place.name) }
                if let c = d.topCuisine { fact("Cuisine of the year", c.name) }
                if let m = d.moment { fact("Peak hunger", m.name) }
                fact("Critic type", d.critic)
                if !d.cities.isEmpty { fact(d.cities.count == 1 ? "City" : "Cities", d.cities.prefix(3).map(\.name).joined(separator: ", ")) }
            }
            Spacer(minLength: 16)
            Text("What's your year look like? Get Chili.").font(Typo.secondary).opacity(0.7)
        }
        .foregroundStyle(ink)
        .padding(24)
        .background(Color(uiColor: UIColor(hex: 0xFFF5EA)))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(Typo.caption).opacity(0.6)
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
        .onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { shimmer = true } }
    }
}
