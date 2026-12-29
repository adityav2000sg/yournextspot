import SwiftUI

/// The Passport: type-led colour blocks, not a stack of white cards. Every number comes from your own visits.
struct PassportView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Experience? = Launch.value("-filter").flatMap(Experience.init(rawValue:))
    /// Pages opened on top of Passport.
    @State private var path = NavigationPath()
    @State private var showSearch = false
    @State private var showProfile = false
    @State private var showWrapped = Launch.has("-wrapped")
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var card = WalletCard.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var pro = Pro.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    /// The status bar's height: the page runs up under it, so the type's art reaches the top edge.
    @State private var topInset: CGFloat = 59
    /// Scrolled past the art: the status bar gets the page colour behind it again.
    @State private var pastHero = false
    /// Worked out when the filter or your visits change, not on every render.
    @State private var data: (key: String, d: PassportData)?
    /// Best dishes, worked out with the rest (reading every order on every scroll frame added up with thousands of visits).
    @State private var dishes: (key: String, list: [BestDish])?
    /// November and December: countries' bests are level and waiting for a winner.
    @State private var finalOpen = false
    private var dataKey: String {
        "\(filter?.rawValue ?? "all")|\(store.visits.count)|\(store.visits.reduce(0) { $0 &+ $1.rating.rawValue &* 31 &+ $1.answers.count })|\(store.visits.first?.id ?? "")"
    }
    private var recapReady: Bool {
        store.visits.filter { Calendar.current.component(.year, from: $0.visitDate) == WrappedData.wrappedYear }.count >= 5
    }

    private var accent: Color { filter?.color ?? Theme.primary }
    private var since: String {
        guard let first = store.visits.map(\.visitDate).min() else { return String(localized: "Your first spot is waiting") }
        return String(localized: "Collecting since \(first.formatted(.dateTime.month(.wide).year()))")
    }

    var body: some View {
        NavigationStack(path: $path) {
          GeometryReader { outer in
            ScrollView {
                TidyStack(spacing: 0) {
                    // Your eating type leads, about all of you, so it stays put whatever the filter: its art fills the top
                    // of the page under the status bar, with the filter, share and profile floating over it on glass.
                    if let a = types.current, !store.visits.isEmpty {
                        // Creds ride along in the type's description, one quiet line; the hero grows to keep it clear of the button.
                        let also = a.alsoLine
                        // In the finish you're wearing. Scoville has no art up here, so the type keeps its own.
                        let worn = finishKey == "scoville" ? a.key : CardWear.worn(finishKey, own: a.key)
                        TypeHero(key: worn, title: a.title, line: a.line, card: a.card?.wearing(worn, own: a.key), also: also,
                                 height: 430 + topInset * 0.4 + (also == nil ? 0 : 56), textTop: 115 + topInset * 0.4) {
                            WhatMakesYouButton()
                        }
                        .overlay(alignment: .top) { topBar.padding(.top, topInset + 8) }
                        CollectingSinceRow(since: since).padding(.horizontal, Theme.margin).padding(.top, -48)
                    } else {
                        topBar.padding(.top, topInset + 8)
                    }

                    let d = data.flatMap { $0.key == dataKey ? $0.d : nil } ?? PassportData.make(filter, store: store)
                    if d.visits == 0 {
                        EmptyPassport(filter: filter, accent: accent) { showSearch = true }.padding(.horizontal, Theme.margin).gapAbove(24)
                    } else {
                        EmberHeroNumbers(filter: filter, d: d).padding(.horizontal, Theme.margin).gapAbove(types.current != nil ? 20 : 36)
                        if WrappedData.season && recapReady {
                            HotTakesBand(year: WrappedData.wrappedYear, ready: true) { showWrapped = true }.zoomTile("hottakes", corner: 0).gapAbove(32)
                        } else if WrappedData.teaser {
                            HotTakesBand(year: Calendar.current.component(.year, from: .now), ready: false) {}.gapAbove(32)
                        }
                        if filter == nil, finalOpen { YearFinalRow().padding(.horizontal, Theme.margin).gapAbove(24) }
                        Group {
                            // Three spots don't make anyone a kind of person yet.
                            if d.spots >= 5 { EmberCritic(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            EmberHunger(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            if !d.orders.isEmpty { EmberCrave(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            let best = dishes.flatMap { $0.key == dataKey ? $0.list : nil }
                                ?? BestDish.make(store.visits.filter { filter == nil || $0.place.experience == filter }, store: store)
                            if !best.isEmpty { EmberBestDishes(dishes: best).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if !d.cities.isEmpty { EmberCities(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if d.areas > 0 { EmberAreas(filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if !d.bests.isEmpty { EmberBests(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            EmberCrew(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section)
                        }
                        .id(filter?.rawValue ?? "all")
                        // About all of you, not one kind of spot: shown on Everything only.
                        if filter == nil {
                            if YearVideo.available(store: store) { YearVideoRow().padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            TasteTwinCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            MoneyEntryCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            #if !APPCLIP
                            YearHabitsRow().padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            #endif
                        }
                    }
                }
                .padding(.bottom, 40)
                // No red aura behind the top: it read as a stray dot and stopped in a hard line under the status bar (gone from Friends too).
                .animation(Weight.settle, value: filter)
                .readableColumn()
            }
            .ignoresSafeArea(edges: .top)
            // Pulled down: your visits from the server (another phone's logs), then your eating type on top of them.
            .refreshable { await store.refresh(); await types.load() }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 380 } action: { _, past in
                withAnimation(Weight.fade) { pastHero = past }
            }
            .overlay(alignment: .top) {
                Theme.ground.frame(height: topInset).ignoresSafeArea(edges: .top).opacity(pastHero ? 1 : 0).allowsHitTesting(false)
            }
            .onAppear { topInset = outer.safeAreaInsets.top }
            .onChange(of: outer.safeAreaInsets.top) { _, t in topInset = t }
          }
            .background(Theme.ground)
            .task(id: dataKey) {
                data = (dataKey, PassportData.make(filter, store: store))
                finalOpen = !YearFinal.kinds(store: store).isEmpty
                dishes = (dataKey, BestDish.make(store.visits.filter { filter == nil || $0.place.experience == filter }, store: store))
            }
            .task(id: store.spotCount) { await types.load() }
            #if DEBUG
            // -demo -tab passport -habits: Year on year (add -pro for all of it).
            .task { if Launch.once("-habits") { path.append(Route.yearHabits) } }
            #endif
            .task(id: "\(ArchetypeStore.shared.current?.key ?? "")|\(store.spotCount)|\(finishKey)|\(pro.active)") { renderShare() }
            .onChange(of: router.openRecap, initial: true) { _, open in
                if open { router.openRecap = false; if WrappedData.season && recapReady { showWrapped = true } }
            }
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            // A tab's root always shows the tab bar, even after a cancelled swipe back from a page that hides it.
            // With a page open, that page decides: forcing it here kept the bar over pages that hide it.
            .toolbar(path.isEmpty ? .visible : .automatic, for: .tabBar)
            .fullScreenCover(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .fullScreenCover(isPresented: $showWrapped) { WrappedView(d: WrappedData.make(store: store, year: WrappedData.wrappedYear)).zoomFrom("hottakes") }
        }
    }

    /// No title over a card: a filter pill on the left, share and profile on the right.
    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Show", selection: $filter) {
                    Text("Everything").tag(Experience?.none)
                    ForEach(Experience.allCases) { e in Text(e.name).tag(Optional(e)) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(filter?.name ?? String(localized: "Everything"))
                    Image(systemName: "chevron.down").scaledFont(11, .bold, cap: 1.35)
                }
                .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                .padding(.horizontal, 16).frame(minHeight: 40)
                .glass(Capsule())
            }
            .sensoryFeedback(.selection, trigger: filter)
            Spacer()
            if let shareImage {
                // With a city worth sending, Share asks which: the card, or your guide to it.
                #if APPCLIP
                let cities: [String] = []
                #else
                let cities = GuideStore.cities()
                #endif
                Group {
                    if cities.isEmpty {
                        ShareLink(item: shareImage, preview: SharePreview("My Chili Passport", image: shareImage)) { IconCircleLabel(icon: "square.and.arrow.up", size: 40) }
                    } else {
                        Menu {
                            ShareLink(item: shareImage, preview: SharePreview("My Chili Passport", image: shareImage)) { Label("Your Passport card", systemImage: "person.text.rectangle") }
                            #if !APPCLIP
                            ForEach(cities.prefix(5), id: \.self) { c in
                                Button("Your guide to \(c)", systemImage: "map") { AppRouter.shared.makeGuide = GuideRef(id: c) }
                            }
                            #endif
                        } label: { IconCircleLabel(icon: "square.and.arrow.up", size: 40) }
                    }
                }
                .buttonStyle(.circle)
                .accessibilityLabel("Share your Passport")
            }
            ProfileCircle(showProfile: $showProfile)
        }
        .padding(.horizontal, Theme.margin)
    }

    static let section: CGFloat = 56
    @State private var shareImage: Image?
    @EnvironmentObject var session: Session

    /// The metal card as a picture, for the share button.
    @MainActor private func renderShare() {
        guard let a = ArchetypeStore.shared.current else { shareImage = nil; return }
        let first = session.user?.displayName?.split(separator: " ").first.map(String.init) ?? ""
        let view = MetalCard(a: a, name: first, number: [session.memberNumberText, String(localized: "\(store.spotCount) spots")].compactMap { $0 }.joined(separator: " · ")).frame(width: 340).padding(30).background(Ember.char)
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 3
        shareImage = r.uiImage.map { Image(uiImage: $0) }
    }
}

// MARK: - Block scaffolding

/// A full-width colour block. The colour does the work; text is big and few.
struct Block<Content: View>: View {
    let fill: Color
    var ink: Color = Theme.ink
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .foregroundStyle(ink)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // A card-coloured block is a plate; any other colour keeps its fill.
                if fill == Theme.card { PlateFill(shape: Corner.shape(Corner.hero), low: true) }
                else if fill == Ember.ember { EmberFill(shape: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous)) }
                else { RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).fill(fill) }
            }
    }
}

struct Kicker: View {
    let text: String
    var body: some View { Text(text).font(.system(.subheadline, weight: .medium)).opacity(0.75) }
}

// MARK: - Blocks

// MARK: - Numbers per category, computed from your visits (every block follows the filter)

struct PassportData {
    var spots: Int, visits: Int, areas: Int
    var critic: [Int]            // never … obsessed
    var criticLine: String
    var craveTitle: String
    var crave: [(String, String)] // (name, detail)
    var craveFoot: String?
    var dishes: [Dish]
    var hungerTitle: String
    var hungerMoment: String
    var days: [Int]              // Mon … Sun
    var citiesTitle: String
    var cities: [(id: String, spots: Int, index: Int)]
    var bests: [(String, String, String)]
    var crewTitle: String
    var crewName: String
    var crewFriend: Friend?      // nil = you, solo
    var crewDetail: String
    var crewFoot: String
    /// Everyone sharing the top spot, when it's a tie (shown as a stack of faces).
    var crewTied: [Friend] = []
    /// What you order, kept apart: food at restaurants, café orders, drinks at bars.
    var orders: [(kind: Experience, dishes: [Dish])] = []

    /// The rating you give most; a tie goes to the higher one.
    var topRating: Rating { Rating(rawValue: (critic.indices.max { (critic[$0], $0) < (critic[$1], $1) } ?? 3) + 1) ?? .goBack }

    @MainActor
    static func make(_ e: Experience?, store: Store) -> PassportData {
        let vs = store.visits.filter { e == nil || $0.place.experience == e }
        let cal = Calendar.current
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(n == 1 ? String(word.dropLast()) : word)" }

        // Critic
        var critic = [0, 0, 0, 0, 0]
        for v in vs { critic[v.rating.rawValue - 1] += 1 }
        let obsessed = critic[4]
        let criticLine: String = {
            if vs.isEmpty { return String(localized: "Log a few and we'll work out what kind of critic you are.") }
            if obsessed == 0 { return String(localized: "Nothing has made you Obsessed yet. Tough crowd.") }
            if Double(obsessed) / Double(vs.count) > 0.4 { return String(localized: "Easily pleased? Or just great taste.") }
            return switch e {
            case .restaurant: String(localized: "Only \(obsessed) of your restaurants made you Obsessed. Standards!")
            case .coffee: String(localized: "Only \(obsessed) of your cafés made you Obsessed. Standards!")
            case .bar: String(localized: "Only \(obsessed) of your bars made you Obsessed. Standards!")
            case nil: String(localized: "Only \(obsessed) of your spots made you Obsessed. Standards!")
            }
        }()

        // Cravings: cuisines for restaurants, your order for coffee and bars
        func top(_ items: [String]) -> [(String, Int)] {
            Dictionary(grouping: items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, by: { $0.lowercased() })
                .map { ($0.value[0], $0.value.count) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        }
        var crave: [(String, String)] = []
        var craveTitle = "Can't stop ordering"
        var craveFoot: String? = nil
        let unit = e == .coffee ? "times" : e == .bar ? "rounds" : "times"
        let dishes = Dishes.tally(vs)
        switch e {
        case .restaurant, .coffee, .bar:
            let repeats = dishes.filter { $0.count > 1 }
            if !repeats.isEmpty {
                craveTitle = e == .coffee ? "Your usual" : e == .bar ? "Your go-to" : "Can't stop ordering"
                crave = repeats.prefix(3).map { ($0.name, "\(plural($0.count, unit))" + ($0.places > 1 ? " at \($0.places) spots" : "")) }
                let more = repeats.count - 3
                if more > 0 { craveFoot = "And \(more) more you keep going back for." }
            } else if !dishes.isEmpty {
                craveTitle = e == .bar ? "Lately drinking" : "Lately ordering"
                crave = dishes.sorted { $0.last > $1.last }.prefix(3).map { ($0.name, $0.lastPlace) }
                craveFoot = "Order anything twice and it moves up here."
            }
        case nil:
            craveTitle = "Your usuals"
            if let c = top(vs.compactMap { $0.place.realCuisine ?? PlaceInfoStore.shared.cached($0.place)?.cuisineName }).first, c.1 > 1 {
                crave.append((c.0, "Top cuisine · " + plural(c.1, "visits")))
            }
            for x in Experience.allCases {
                let d = Dishes.tally(vs.filter { $0.place.experience == x })
                if let top = d.first, top.count > 1 {
                    let label = x == .restaurant ? "Top dish" : x == .coffee ? "Top café order" : "Top drink"
                    crave.append((top.name, "\(label) · " + plural(top.count, "times")))
                }
            }
            if crave.isEmpty, let latest = dishes.sorted(by: { $0.last > $1.last }).first {
                craveTitle = "Lately ordering"
                crave = [(latest.name, latest.lastPlace)]
                craveFoot = "Order anything twice and it moves up here."
            }
        }

        // Peak hunger
        var days = Array(repeating: 0, count: 7)
        for v in vs { days[(cal.component(.weekday, from: v.visitDate) + 5) % 7] += 1 }
        let peakDay = days.indices.max { days[$0] < days[$1] } ?? 5
        let dayName = cal.standaloneWeekdaySymbols[(peakDay + 1) % 7]
        let peakMoment = top(vs.filter { (cal.component(.weekday, from: $0.visitDate) + 5) % 7 == peakDay }.map(\.moment)).first.map { loc($0.0).lowercased() }
        let hungerTitle = e == .coffee ? String(localized: "Peak caffeine") : e == .bar ? String(localized: "Peak thirst") : String(localized: "Peak hunger")

        // Cities
        let verb = e == .coffee ? "sipped" : e == .bar ? "drunk your way through" : e == .restaurant ? "eaten" : "explored"
        // Spots per city in one pass, not a scan of every visit for each city.
        var spotsIn: [String: Set<String>] = [:]
        for v in vs { spotsIn[v.place.cityKey, default: []].insert(Outlet.key(v.place)) }
        let cities = store.cities.filter { !$0.id.isEmpty }.map { c in
            (id: c.id, spots: spotsIn[c.id]?.count ?? 0, index: store.indexes[c.id]?.count(e) ?? 0)
        }.filter { $0.spots > 0 }

        // Personal bests
        var bests: [(String, String, String)] = []
        /// Level on count: the one you went to last wins, so the answer doesn't change from one launch to the next.
        func behind(_ a: [Visit], _ b: [Visit], _ n: ([Visit]) -> Int) -> Bool {
            let (x, y) = (n(a), n(b))
            if x != y { return x < y }
            let (p, q) = (a.map(\.visitDate).max() ?? .distantPast, b.map(\.visitDate).max() ?? .distantPast)
            return p != q ? p < q : a[0].place.id < b[0].place.id
        }
        let byMonth = Dictionary(grouping: vs, by: { cal.dateComponents([.year, .month], from: $0.visitDate) })
        if let m = byMonth.max(by: { behind($0.value, $1.value) { $0.count } }), m.value.count > 1, let d = cal.date(from: m.key) {
            bests.append((String(localized: "Busiest month"), d.formatted(.dateTime.month(.wide)), e == .coffee ? String(localized: "\(m.value.count) cups. Legend.")
                          : e == .bar ? String(localized: "\(m.value.count) rounds. Legend.") : String(localized: "\(m.value.count) visits. Legend.")))
        }
        let byPlace = Dictionary(grouping: vs, by: \.place.id)
        if let r = byPlace.max(by: { behind($0.value, $1.value) { $0.count } }), r.value.count > 1 {
            bests.append((String(localized: "Your regular"), r.value[0].place.name, String(localized: "\(r.value.count) visits")))
        }
        if let o = byPlace.filter({ $0.value.contains { $0.rating == .obsessed } }).max(by: { a, b in
            behind(a.value, b.value) { $0.filter { $0.rating == .obsessed }.count } }) {
            let n = o.value.filter { $0.rating == .obsessed }.count
            bests.append((String(localized: "Most obsessed with"), o.value[0].place.name, n > 1 ? String(localized: "Obsessed \(n) times running") : String(localized: "Straight to Obsessed")))
        }
        // The month you went to the most places for the first time.
        var firstVisit: [String: Date] = [:]
        for v in vs { let k = Outlet.key(v.place); firstVisit[k] = min(firstVisit[k] ?? v.visitDate, v.visitDate) }
        let newByMonth = Dictionary(grouping: firstVisit.values, by: { cal.dateComponents([.year, .month], from: $0) })
        if let m = newByMonth.max(by: { a, b in
            a.value.count != b.value.count ? a.value.count < b.value.count : (a.value.max() ?? .distantPast) < (b.value.max() ?? .distantPast)
        }), m.value.count > 1, let d = cal.date(from: m.key) {
            bests.append((String(localized: "Most new spots"), d.formatted(.dateTime.month(.wide).year()), String(localized: "\(m.value.count) places you'd never been")))
        }

        // Crew
        // A stable order: most outings, then the most recent one, then the name, so ties never shuffle.
        var crewCount: [String: (name: String, n: Int, last: Date)] = [:]
        // Counted by person, not by spelling: tagged friends, and typed names that are a friend, are that friend.
        for v in vs {
            for p in store.company(v) {
                let c = crewCount[p.key] ?? (p.name, 0, .distantPast)
                crewCount[p.key] = (c.name, c.n + 1, max(c.last, v.visitDate))
            }
        }
        let withs: [(String, Int)] = crewCount.values.sorted {
            $0.n != $1.n ? $0.n > $1.n : $0.last != $1.last ? $0.last > $1.last : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }.map { ($0.name, $0.n) }
        let solo = vs.filter { store.company($0).isEmpty }.count
        let crewTitle = e == .coffee ? String(localized: "Café companion") : e == .bar ? String(localized: "Drinking buddy") : e == .restaurant ? String(localized: "Dinner date") : String(localized: "Partner in crime")
        // Each a whole phrase, so it can be translated and counted properly.
        func together(_ n: Int) -> String {
            switch e {
            case .restaurant: String(localized: "\(n) meals together")
            case .coffee: String(localized: "\(n) café visits together")
            case .bar: String(localized: "\(n) rounds together")
            case nil: String(localized: "\(n) outings together")
            }
        }
        func alone(_ n: Int) -> String {
            switch e {
            case .restaurant: String(localized: "\(n) solo meals")
            case .coffee: String(localized: "\(n) solo café visits")
            case .bar: String(localized: "\(n) solo rounds")
            case nil: String(localized: "\(n) solo outings")
            }
        }
        func each(_ n: Int) -> String {
            switch e {
            case .restaurant: String(localized: "\(n) meals each")
            case .coffee: String(localized: "\(n) café visits each")
            case .bar: String(localized: "\(n) rounds each")
            case nil: String(localized: "\(n) outings each")
            }
        }
        func friend(_ n: String) -> Friend { store.friends.first { $0.name == n } ?? Friend(id: n, name: n) }
        let tied = withs.filter { $0.1 == withs.first?.1 }
        var crewName = withs.first?.0 ?? String(localized: "Just you")
        var crewFriend = withs.first.map { friend($0.0) }
        var crewDetail = withs.first.map { together($0.1) } ?? alone(solo)
        var crewFoot: String = {
            if withs.count > 1 { return String(localized: "\(withs[1].0) is close behind on \(withs[1].1).") }
            if withs.isEmpty { return vs.isEmpty ? String(localized: "Add who came along when you log a spot.") : String(localized: "Your me time. Respect.") }
            return String(localized: "You flew solo \(solo) times.")
        }()
        var crewTied: [Friend] = []
        if tied.count > 1, let n = tied.first?.1 {
            crewTied = tied.prefix(3).map { friend($0.0) }
            crewFriend = nil
            let names = Set(tied.map { $0.0.lowercased() })
            let oneOuting = vs.contains { v in names.isSubset(of: Set(store.companyNames(v).map { $0.lowercased() })) }
            if n == 1, oneOuting {
                // Everyone came to the same one: nobody's ahead, and saying so beats picking one at random.
                crewName = String(localized: "Too close to call")
                crewDetail = String(localized: "\(tied.count) people, one outing")
                crewFoot = String(localized: "One big night out doesn't crown anyone. Whoever's at the next one takes the lead.")
            } else if n == 1 {
                crewName = String(localized: "Up for grabs")
                crewDetail = [String(localized: "\(tied.count) people"), each(1)].joined(separator: ", ")
                crewFoot = String(localized: "Lots of people vying for the title. Your next outing decides it.")
            } else {
                crewName = tied.count == 2 ? String(localized: "\(tied[0].0) and \(tied[1].0)") : String(localized: "A \(tied.count)-way tie")
                crewDetail = each(n)
                crewFoot = String(localized: "One more round settles it.")
            }
        }

        return PassportData(
            // Same count as Home: a place with several outlets is one spot.
            spots: Set(vs.map { Outlet.key($0.place) }).count, visits: vs.count,
            areas: store.stamps.filter { e == nil || $0.experience == e }.count,
            critic: critic, criticLine: criticLine, craveTitle: craveTitle, crave: crave, craveFoot: craveFoot, dishes: dishes,
            hungerTitle: hungerTitle, hungerMoment: vs.isEmpty ? String(localized: "Not sure yet") : [dayName, peakMoment].compactMap { $0 }.joined(separator: " "),
            days: days, citiesTitle: "How much of each city you've \(verb)", cities: cities, bests: bests,
            crewTitle: crewTitle, crewName: crewName, crewFriend: crewFriend, crewDetail: crewDetail, crewFoot: crewFoot, crewTied: crewTied,
            orders: Experience.allCases.compactMap { x in
                let d = Dishes.tally(vs.filter { $0.place.experience == x })
                return d.isEmpty ? nil : (x, d)
            })
    }
}

// MARK: - Blocks

struct HeroBlock: View {
    let accent: Color
    let filter: Experience?
    let d: PassportData
    var body: some View {
        ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter))) { card }
            .buttonStyle(.pressable)
            .accessibilityHint("Shows every spot")
    }

    private var card: some View {
        Block(fill: accent, ink: .white) {
            HStack {
                Kicker(text: filter == nil ? "Everything so far" : "Your \(filter!.name.lowercased()) so far")
                Spacer()
                Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).opacity(0.7)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                CountUp(value: d.spots, font: Typo.display(104))
                Text("spots").font(Typo.display(30))
            }
            .padding(.vertical, -10)
            HStack(spacing: 22) {
                HeroFact(value: "\(d.visits)", label: "visits")
                HeroFact(value: "\(d.cities.count)", label: "cities")
                HeroFact(value: "\(d.areas)", label: "new areas")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
    }
}

struct HeroFact: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(Typo.display(26))
            Text(label).font(.subheadline).opacity(0.8)
        }
    }
}

struct CriticBlock: View {
    let d: PassportData
    let accent: Color
    var filter: Experience? = nil
    @State private var grown = false
    var body: some View {
        ZoomLink(value: Route.verdicts(filter)) { card }
            .buttonStyle(.pressable)
            .accessibilityHint("Opens your verdicts")
    }

    private var card: some View {
        let top = d.topRating
        let maxC = max(1, d.critic.max() ?? 1)
        return Block(fill: Theme.peach) {
            HStack {
                Kicker(text: "Critic type")
                Spacer()
                Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).opacity(0.6)
            }
            Text("You're \("aeiou".contains(top.word.lowercased().prefix(1)) ? "an" : "a") \u{201C}\(top.word.lowercased())\u{201D} kind of person").font(Typo.display(28))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Rating.allCases) { r in
                    let c = d.critic[r.rawValue - 1]
                    VStack(spacing: 6) {
                        Text("\(c)").scaledFont(15, .semibold).monospacedDigit()
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(r == top ? r.color : r.color.opacity(0.3))
                            .frame(height: grown ? CGFloat(c) / CGFloat(maxC) * 96 + 8 : 8)
                            .animation(Weight.settle.delay(0.15 + Double(r.rawValue) * 0.06), value: grown)
                        Text(r.short).font(.system(.footnote, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).accessibilityLabel(r.word)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text(d.criticLine).font(.subheadline).opacity(0.75)
        }
        .onAppear { grown = true }
    }
}

struct CraveBlock: View {
    let d: PassportData
    let accent: Color
    var filter: Experience? = nil
    @State private var open: Experience?

    private func label(_ e: Experience) -> String { e == .restaurant ? "Food" : e == .coffee ? "Café" : "Drinks" }
    private func sheetTitle(_ e: Experience) -> String { e == .restaurant ? "Food you order" : e == .coffee ? "Your café orders" : "Your drinks" }

    var body: some View {
        let groups = d.orders.filter { filter == nil || $0.kind == filter }
        Block(fill: Theme.card) {
            Kicker(text: "What you order")
            VStack(alignment: .leading, spacing: 18) {
                ForEach(groups, id: \.kind) { g in
                    Button { open = g.kind } label: { group(g.kind, g.dishes) }
                        .buttonStyle(.pressable)
                        .accessibilityHint("Shows everything in \(label(g.kind).lowercased())")
                }
            }
        }
        .sheet(item: $open) { e in
            AllDishesView(title: sheetTitle(e), dishes: d.orders.first { $0.kind == e }?.dishes ?? [])
        }
    }

    private func group(_ e: Experience, _ dishes: [Dish]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: e.icon).scaledFont(12, .bold, cap: 1.35).foregroundStyle(e.textColor)
                    .frame(width: 26, height: 26).background(e.color.opacity(0.14), in: Circle())
                Text(label(e)).font(Typo.headline).foregroundStyle(Theme.ink)
                Spacer()
                Text(dishes.count == 1 ? "1 thing" : "\(dishes.count) things").font(Typo.secondary).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
            }
            ForEach(Array(dishes.prefix(3).enumerated()), id: \.element.id) { i, x in
                HStack(alignment: .firstTextBaseline) {
                    Text(x.name).font(Typo.display(i == 0 ? 24 : 19)).foregroundStyle(i == 0 ? accent : Theme.ink)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text("\(x.count)×").font(Typo.secondary.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink).fixedSize()
                }
                if !x.topPlace.isEmpty {
                    Text(x.places > 1 ? "Mostly at \(x.topPlace)" : "At \(x.topPlace)").font(Typo.caption).foregroundStyle(.secondary)
                        .lineLimit(1).padding(.top, -6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct HungerBlock: View {
    let d: PassportData
    let accent: Color
    @State private var grown = false
    /// Days run from Monday in the data; show them from the week's first day where you live.
    private var order: [Int] { let s = (Calendar.current.firstWeekday + 5) % 7; return (0..<7).map { (s + $0) % 7 } }
    private func label(_ i: Int) -> String { Calendar.current.veryShortStandaloneWeekdaySymbols[(i + 1) % 7] }
    var body: some View {
        let peak = d.days.indices.max { d.days[$0] < d.days[$1] } ?? 5
        let maxD = max(1, d.days.max() ?? 1)
        Block(fill: Color(uiColor: UIColor(hex: 0x1E1A16)), ink: .white) {
            Kicker(text: d.hungerTitle)
            Text(d.hungerMoment).font(Typo.display(34))
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(order.enumerated()), id: \.element) { n, i in
                    VStack(spacing: 6) {
                        Capsule().fill(i == peak ? accent : .white.opacity(0.18))
                            .frame(width: 22, height: grown ? CGFloat(d.days[i]) / CGFloat(maxD) * 80 + 8 : 8)
                            .animation(Weight.settle.delay(Double(n) * 0.05), value: grown)
                        Text(label(i)).font(.footnote).opacity(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear { grown = true }
    }
}

struct CitiesBlock: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let d: PassportData
    var filter: Experience? = nil
    let accent: Color
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: d.citiesTitle)
            ForEach(d.cities, id: \.id) { row in
                let c = store.cities.first { $0.id == row.id } ?? .anywhere
                ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, city: row.id))) {
                let share = min(1, Double(row.spots) / Double(max(row.index, 1)))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text([c.flag, c.name].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.display(24))
                        Spacer()
                        if row.index > 0 {
                            Text(share, format: .percent.precision(.fractionLength(share < 0.01 ? 2 : 1)))
                                .font(Typo.display(24)).foregroundStyle(accent)
                        }
                    }
                    Text(cityLine(row, c))
                        .scaledFont(15).opacity(0.6)
                    if row.index > 0 {
                        GeometryReader { g in
                            Capsule().fill(Theme.ink.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(accent).frame(width: max(8, g.size.width * min(1, share)))
                                }
                        }
                        .frame(height: 8)
                    }
                }
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .task { await store.loadIndex(for: c) }
            }
            ZoomLink(value: Route.coverage) {
                Label("By country, and by kind", systemImage: "chart.pie.fill").font(Typo.headline).foregroundStyle(accent)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }

    private func cityLine(_ row: (id: String, spots: Int, index: Int), _ c: City) -> String {
        let n = row.spots == 1 ? "1 spot" : "\(row.spots) spots"
        if row.index > 0 {
            if row.spots >= row.index { return "\(n). You've done the lot. Respect." }
            if Double(row.spots) / Double(row.index) > 0.95 { return "\(row.spots) of \(row.index.formatted()) spots. Nearly the whole city." }
            return "\(row.spots) of \(row.index.formatted()) spots. Long way to go, no rush."
        }
        if !session.signedIn { return "\(n) so far. Sign in and we'll count the rest of \(c.name)." }
        if store.indexUnavailable.contains(c.id) { return "\(n) so far." }
        return "\(n) so far. Counting the rest of \(c.name)…"
    }
}

struct StampsBlock: View {
    @EnvironmentObject var store: Store
    let filter: Experience?
    @State private var showAll = false
    var body: some View {
        let stamps = store.stamps.filter { filter == nil || $0.experience == filter }
        Block(fill: Theme.peach.opacity(0.55)) {
            HStack(alignment: .firstTextBaseline) {
                Kicker(text: filter == .coffee ? "Cafés you've tried, by area" : filter == .bar ? "Areas you've drunk in" : "Areas you've eaten in")
                Spacer()
                Text("\(stamps.count)").font(Typo.display(24))
            }
            // A tidy two-column grid that always fits the card: the newest six, then a count of the rest.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(stamps.prefix(6)) { st in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, area: st.area, areaCity: st.city))) {
                    VStack(alignment: .leading, spacing: 4) {
                        Circle().fill(st.experience.color).frame(width: 8, height: 8)
                        Text(st.area).font(Typo.headline).lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                        // City and month on their own lines so neither gets cut off in a half-width cell.
                        if let city = store.cities.first(where: { $0.id == st.city })?.name, !city.isEmpty {
                            Text(city).font(Typo.caption).opacity(0.7).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        Text(st.date).font(Typo.caption).opacity(0.7).lineLimit(1)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    .foregroundStyle(Theme.ink)
                    }
                    .buttonStyle(.pressable)
                }
            }
            if stamps.count > 6 {
                Button { showAll = true } label: {
                    HStack(spacing: 6) { Text("All \(stamps.count) areas"); Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35) }
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .buttonStyle(.pressable)
            }
        }
        .sheet(isPresented: $showAll) { AllAreasSheet(stamps: stamps, filter: filter) }
    }
}

struct BestsBlock: View {
    let d: PassportData
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: "Personal bests")
            VStack(spacing: 0) {
                ForEach(Array(d.bests.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Hairline().padding(.vertical, 10) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(.body).opacity(0.75)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(r.1).font(Typo.display(20))
                            Text(r.2).font(Typo.caption).opacity(0.6)
                        }
                    }
                }
            }
        }
    }
}

struct CrewBlock: View {
    @EnvironmentObject var store: Store
    let d: PassportData
    let accent: Color
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: d.crewTitle)
            HStack(spacing: 14) {
                Group {
                    if !d.crewTied.isEmpty { FaceStack(people: d.crewTied, size: 44) }
                    else if let f = d.crewFriend { Avatar(friend: f, size: 56) }
                    else {
                        Text("A").font(.system(.title2, weight: .semibold)).foregroundStyle(accent)
                            .frame(width: 56, height: 56).background(.white, in: Circle())
                            .environment(\.colorScheme, .light) // the accent's light shade reads on white
                    }
                }
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.crewName).font(Typo.display(34))
                    Text(d.crewDetail).font(.subheadline).opacity(0.85)
                }
            }
            Text(d.crewFoot).font(.subheadline).opacity(0.85)
        }
    }
}

/// Nothing logged yet (or nothing in this category): a peek at the pages you'll unlock.
struct EmptyPassport: View {
    let filter: Experience?
    let accent: Color
    var onSearch: () -> Void
    private var firstUnlock: String { line(String(localized: "Unlocks with your first spot"), String(localized: "Unlocks with your first restaurant"), String(localized: "Unlocks with your first café"), String(localized: "Unlocks with your first bar")) }
    /// The line for what's being shown: everything, or one kind.
    private func line(_ any: String, _ restaurant: String, _ coffee: String, _ bar: String) -> String {
        switch filter { case .restaurant: restaurant; case .coffee: coffee; case .bar: bar; case nil: any }
    }
    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                Poster(kicker: line(String(localized: "Your Passport"), String(localized: "Your restaurants"), String(localized: "Your cafés"), String(localized: "Your bars")),
                       line: filter == nil ? String(localized: "Blank pages. For now.") : filter == .coffee ? String(localized: "Not a single cup. Yet.") : filter == .bar ? String(localized: "Not a single round. Yet.") : String(localized: "Not a single meal. Yet."), size: 40)
                Text(line(String(localized: "Every spot you log unlocks a page. Here's what's waiting."), String(localized: "Every restaurant you log unlocks a page. Here's what's waiting."), String(localized: "Every café you log unlocks a page. Here's what's waiting."), String(localized: "Every bar you log unlocks a page. Here's what's waiting.")))
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                EmberButton(title: line(String(localized: "Log your first spot"), String(localized: "Log your first restaurant"), String(localized: "Log your first café"), String(localized: "Log your first bar")), action: onSearch).padding(.top, 6)
            }
            .padding(.bottom, 10)

            LockedBlock(fill: Ember.d(UIColor(hex: 0x1A1311), UIColor(hex: 0xFFFFFF)), ink: Ember.ink, title: String(localized: "Critic type"), unlock: String(localized: "Unlocks after 5")) {
                Text("You're a \u{201C}would go back\u{201D} kind of person").font(Typo.display(26))
                FakeBars(count: 5, color: Theme.primary, height: 70)
            }
            
            LockedBlock(fill: Ember.d(UIColor(hex: 0x1A1311), UIColor(hex: 0xFFFFFF)), ink: Ember.ink, title: filter == .coffee ? String(localized: "Peak caffeine") : filter == .bar ? String(localized: "Peak thirst") : String(localized: "Peak hunger"), unlock: String(localized: "Unlocks after 3")) {
                Text("Friday dinner").font(Typo.display(30))
                FakeBars(count: 7, color: accent, height: 60)
            }
            
            LockedBlock(fill: Ember.d(UIColor(hex: 0x1A1311), UIColor(hex: 0xFFFFFF)), ink: Ember.ink, title: filter == .coffee ? String(localized: "How much of each city you've sipped") : filter == .bar ? String(localized: "How much of each city you've drunk") : String(localized: "How much of each city you've eaten"), unlock: firstUnlock) {
                Text("Your city  0.4%").font(Typo.display(24))
                Capsule().fill(Theme.ink.opacity(0.08)).frame(height: 8)
                    .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 60, height: 8) }
            }
            
        }
    }
}

/// A Passport page you haven't earned yet: blurred, breathing, with a lock.
struct LockedBlock<Content: View>: View {
    let fill: Color
    let ink: Color
    let title: String
    let unlock: String
    @ViewBuilder var content: Content
    var body: some View {
        Block(fill: fill, ink: ink) {
            Kicker(text: title)
            VStack(alignment: .leading, spacing: 14) { content }
                .blur(radius: 5)
                .opacity(0.55)
                .overlay {
                    Label(unlock, systemImage: "lock.fill")
                        .scaledFont(15, .semibold)
                        .foregroundStyle(ink)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                }
        }
    }
}

/// Bars that rise and fall gently, so a locked page still feels alive.
struct FakeBars: View {
    let count: Int
    let color: Color
    var height: CGFloat = 60
    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                let a = 0.25 + 0.6 * abs(sin(Double(i) * 1.7 + 0.4))
                let b = 0.25 + 0.6 * abs(cos(Double(i) * 1.3 + 0.9))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(i == count / 2 ? color : color.opacity(0.35))
                    .frame(height: height * (phase ? a : b))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height, alignment: .bottom)
        .onAppear { if still { return }; withAnimation(.easeInOut(duration: 1.8).repeatForever()) { phase = true } }
    }
}

// MARK: - What you order, counted properly
//
// Free text doesn't group by itself: "Sea bream", "sea bream!" and "Grilled sea bream, chips" should all count.
// We split each answer into items, fold case and accents, strip filler and plurals, then tally.
// With 200 spots this stays a short list: only things you've had more than once make the block,
// and everything else lives behind "See everything".

struct Dish: Identifiable {
    let id: String
    var name: String
    var count: Int
    var places: Int
    var last: Date
    var lastPlace: String
    var spots: [String]
    /// Where you have it most.
    var topPlace: String = ""
}

enum Dishes {
    static func items(_ text: String) -> [String] {
        var t = text.replacingOccurrences(of: "\n", with: ",")
        for sep in [" and ", " & ", " + ", ";", "/", " plus "] { t = t.replacingOccurrences(of: sep, with: ",", options: .caseInsensitive) }
        return t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }.filter { $0.count > 1 }
    }

    static func key(_ s: String) -> String {
        var words = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let filler: Set<String> = ["a", "an", "the", "some", "x", "my", "usual", "one", "two", "2", "3", "2x", "x2"]
        while let f = words.first, filler.contains(f) || Int(f) != nil, words.count > 1 { words.removeFirst() }
        if var last = words.last, last.count > 4, last.hasSuffix("s"), !last.hasSuffix("ss"), !last.hasSuffix("us"), !last.hasSuffix("is"), !last.hasSuffix("ies") {
            last.removeLast(); words[words.count - 1] = last
        }
        return words.joined(separator: " ")
    }

    static func tally(_ visits: [Visit]) -> [Dish] {
        var out: [String: Dish] = [:]
        var spellings: [String: [String: Int]] = [:]
        var at: [String: [String: Int]] = [:]
        for v in visits {
            for item in v.orderItems.map(\.name) {
                let k = key(item)
                guard !k.isEmpty else { continue }
                spellings[k, default: [:]][item, default: 0] += 1
                at[k, default: [:]][v.place.name, default: 0] += 1
                if var d = out[k] {
                    d.count += 1
                    if !d.spots.contains(v.place.id) { d.spots.append(v.place.id); d.places += 1 }
                    if v.visitDate > d.last { d.last = v.visitDate; d.lastPlace = v.place.name }
                    out[k] = d
                } else {
                    out[k] = Dish(id: k, name: item, count: 1, places: 1, last: v.visitDate, lastPlace: v.place.name, spots: [v.place.id])
                }
            }
        }
        for (k, places) in at {
            out[k]?.topPlace = places.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? ""
        }
        for (k, sp) in spellings {
            if let best = sp.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key {
                out[k]?.name = best.prefix(1).uppercased() + best.dropFirst()
            }
        }
        return out.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.last != $1.last ? $0.last > $1.last : $0.id < $1.id }
    }
}

/// Everything you've ever ordered, most-ordered first.
struct AllDishesView: View {
    let title: String
    let dishes: [Dish]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                let shown = query.isEmpty ? dishes : dishes.filter { $0.name.localizedCaseInsensitiveContains(query) }
                if shown.isEmpty {
                    Text(query.isEmpty ? "Nothing yet. Add what you had when you log a visit." : "Nothing called \"\(query)\".")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                        .listRowBackground(emberRow)
                }
                ForEach(shown) { d in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(Typo.headline)
                            Text(d.places > 1 ? "At \(d.places) spots, mostly \(d.topPlace.isEmpty ? d.lastPlace : d.topPlace)" : "At \(d.lastPlace)").font(Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(d.count)×").font(Typo.display(20)).foregroundStyle(Theme.primaryText)
                    }
                    .listRowBackground(emberRow)
                }
            }
            .searchable(text: $query, prompt: "Find a dish or drink")
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }
}

/// Every area you've been to, newest first; each opens your spots there.
struct AllAreasSheet: View {
    @EnvironmentObject var store: Store
    let stamps: [AreaStamp]
    let filter: Experience?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(stamps) { st in
                NavigationLink(value: Route.spotsIn(SpotsScope(kind: filter, area: st.area, areaCity: st.city))) {
                    HStack(spacing: 12) {
                        Circle().fill(st.experience.color).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(st.area).font(Typo.headline)
                            Text([st.city, st.date].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(st.spots) spots").font(Typo.secondary).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Your areas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .appDestinations()
        }
    }
}
