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
    #if !APPCLIP
    @ObservedObject private var built = BuiltTrips.shared
    #endif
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
        // Just me visits are never in Hot Takes, so they can't open it either ("you went out 0 times").
        store.openVisits.filter { $0.isIn(year: WrappedData.wrappedYear) }.count >= 5
    }

    /// Another year to hold this one against, or enough of this one to be worth reading.
    private var yearsToCompare: Bool { store.visits.count >= 10 || store.visits.contains { $0.year < Facts.thisYear } }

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
                        // In the finish you're wearing. Scoville and First Edition have no art up here, so the type keeps its own.
                        let wear = CardWear.worn(finishKey, own: a.key)
                        let worn = CardFinish.palette[wear] == nil ? a.key : wear
                        TypeHero(key: worn, title: a.title, line: a.line, card: a.card?.wearing(worn, own: a.key), also: also,
                                 height: 430 + topInset * 0.4 + (also == nil ? 0 : 56), textTop: 115 + topInset * 0.4, hugs: true) {   // no fixed height: it left a hole under the button
                            WhatMakesYouButton()
                        }
                        .overlay(alignment: .top) { topBar.padding(.top, topInset + 8) }
                        CollectingSinceRow(since: since).padding(.horizontal, Theme.margin).padding(.top, -16)
                    } else {
                        topBar.padding(.top, topInset + 8)
                    }

                    if Follows.on, filter == nil, let me = session.user, let a = me.followerCount, let b = me.followingCount {
                        FollowNumbers(followers: a, following: b).padding(.horizontal, Theme.margin).gapAbove(types.current != nil ? 12 : 24)
                    }

                    let d = data.flatMap { $0.key == dataKey ? $0.d : nil } ?? PassportData.make(filter, store: store)
                    if d.visits == 0 {
                        EmptyPassport(filter: filter, accent: accent) { showSearch = true }.padding(.horizontal, Theme.margin).gapAbove(24)
                    } else {
                        EmberHeroNumbers(filter: filter, d: d).padding(.horizontal, Theme.margin).gapAbove(types.current != nil ? 24 : 32)
                        if WrappedData.season && recapReady {
                            HotTakesBand(year: WrappedData.wrappedYear, ready: true) { showWrapped = true }.zoomTile("hottakes", corner: 0).gapAbove(Self.section)
                        } else if WrappedData.teaser, store.visits.count >= 3 {
                            HotTakesBand(year: Facts.thisYear, ready: false) {}.gapAbove(Self.section)
                        }
                        if filter == nil, finalOpen { YearFinalRow().padding(.horizontal, Theme.margin).gapAbove(24) }
                        Group {
                            // Three spots don't make anyone a kind of person yet.
                            if d.spots >= 5 { EmberCritic(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            // Dots with nothing to say about them wait at the foot, with what brings them.
                            if d.peak != nil || (d.days.max() ?? 0) > 2 { EmberHunger(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if !d.orders.isEmpty { EmberCrave(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            let best = dishes.flatMap { $0.key == dataKey ? $0.list : nil }
                                ?? BestDish.make(store.visits.filter { filter == nil || $0.place.experience == filter }, store: store)
                            // A dish from somewhere you didn't like is nobody's best.
                            let loved = best.filter { ($0.spots.first?.rating.rawValue ?? 0) >= Rating.solid.rawValue }
                            if !loved.isEmpty { EmberBestDishes(dishes: loved, early: d.visits < 3).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if !d.cities.isEmpty { EmberCities(d: d, filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if d.areas > 0 { EmberAreas(filter: filter).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if d.bests.count > 1 { EmberBests(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            // "Just you" says nothing until there's something to compare it with.
                            if d.crewFriend != nil || !d.crewTied.isEmpty || d.visits >= 5 { EmberCrew(d: d).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            if d.spots < 5 || (d.days.max() ?? 0) < 3 { ComingPages(d: d, filter: filter, accent: accent).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                        }
                        .id(filter?.rawValue ?? "all")
                        // About all of you, not one kind of spot: shown on Everything only.
                        if filter == nil {
                            if store.ledCount > 0 { LedToLine(times: store.ledCount).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            #if !APPCLIP
                            let sent = Facts.sent(built.all, store.visits)
                            if sent > 0 { SentLine(places: sent).padding(.horizontal, Theme.margin).gapAbove(Self.section) }
                            #endif
                            TasteTwinCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            MoneyEntryCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)
                            // Two ways to look back, one under the other: a line between them and none round them.
                            VStack(spacing: 0) {
                                if YearVideo.available(store: store), store.visits.count >= 5 {
                                    YearVideoRow()
                                    #if !APPCLIP
                                    if yearsToCompare { Hairline() }
                                    #endif
                                }
                                #if !APPCLIP
                                if yearsToCompare { YearHabitsRow() }
                                if HotTakesShelf.available(store) { Hairline(); HotTakesRow() }
                                Hairline(); YourPastRow()
                                #endif
                            }
                            .padding(.horizontal, Theme.margin).gapAbove(Self.section)
                        }
                    }
                }
                .padding(.bottom, 48)
                // No red aura behind the top: it read as a stray dot and stopped in a hard line under the status bar (gone from Friends too).
                .animation(Weight.settle, value: filter)
                .readableColumn()
            }
            .ignoresSafeArea(edges: .top)
            #if DEBUG
            // -demo -tab passport -scrollTo 900: opens that far down, for the picture tests.
            .modifier(ScrolledTo(y: Launch.value("-scrollTo").flatMap(Double.init)))
            #endif
            // Pulled down: your visits from the server (another phone's logs), then your eating type on top of them.
            .pullToRefresh { await store.refresh(); await types.load() }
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
            // Asked for here: a task on the card itself never ran, because the card is nothing until there's a twin.
            .task(id: session.user?.id) { if session.user != nil { await TasteTwins.shared.load() } }
            .task { if Launch.once("-passportShare") { choosing = true }; if Launch.once("-habits") { path.append(Route.yearHabits) }; if Launch.once("-hotTakesShelf") { path.append(Route.hotTakes) }; if Launch.once("-yourPast") { path.append(Route.yourPast) } }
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
        HStack(spacing: 12) {
            Menu {
                MenuItems {
                    Picker("Show", selection: $filter) {
                        Text("Everything").tag(Experience?.none)
                        ForEach(Experience.allCases) { e in Text(e.name).tag(Optional(e)) }
                    }
                }
            } label: {
                HStack(spacing: 8) {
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
                Button { if cities.isEmpty { sharePassport(shareImage) } else { choosing = true } } label: { IconCircleLabel(icon: "square.and.arrow.up", size: 40) }
                #if !APPCLIP
                .sheet(isPresented: $choosing, onDismiss: { if let c = guideNext { guideNext = nil; AppRouter.shared.makeGuide = GuideRef(id: c) } }) {
                    PassportShareSheet(cities: Array(cities.prefix(6)), share: { sharePassport(shareImage) }) { guideNext = $0; choosing = false }
                }
                #endif
                .buttonStyle(.circle)
                .accessibilityLabel("Share your Passport")
            }
            ProfileCircle(showProfile: $showProfile)
        }
        .padding(.horizontal, Theme.margin)
    }

    static let section = Theme.section
    @State private var shareImage: UIImage?
    @State private var choosing = false
    @State private var guideNext: String?
    @EnvironmentObject var session: Session

    /// The metal card as a picture, for the share button.
    @MainActor private func renderShare() {
        guard let a = ArchetypeStore.shared.current else { shareImage = nil; return }
        let view = MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount).frame(width: 340).padding(32).background(Ember.char)
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: view)
        r.scale = 3
        shareImage = r.uiImage
    }
    private func sharePassport(_ image: UIImage) {
        RichShare.present(image: image, url: nil, text: "", title: String(localized: "My Chili Passport"), counts: .passport)
    }
}

// MARK: - Block scaffolding

/// A full-width colour block. The colour does the work; text is big and few.
struct Block<Content: View>: View {
    let fill: Color
    var ink: Color = Theme.ink
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .foregroundStyle(ink)
            .padding(20)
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
    var craveTitle: String
    var crave: [(String, String)] // (name, detail)
    var craveFoot: String?
    var dishes: [Dish]
    var hungerTitle: String
    /// When you're out the most. Nil until there's a habit to name.
    var peak: Facts.Peak?
    var days: [Int]              // Mon … Sun
    var citiesTitle: String
    var cities: [(id: String, spots: Int, index: Int)]
    /// Cities, without the spots saved with no city ("Elsewhere" has a row, but it isn't one).
    var cityCount: Int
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
    var topRating: Rating { Facts.usual(critic) }

    @MainActor
    static func make(_ e: Experience?, store: Store) -> PassportData {
        let vs = store.visits.filter { e == nil || $0.place.experience == e }
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(n == 1 ? String(word.dropLast()) : word)" }

        // Critic
        var critic = [0, 0, 0, 0, 0]
        for v in vs { critic[v.rating.rawValue - 1] += 1 }
        let obsessed = critic[4]
        // Cravings: cuisines for restaurants, your order for coffee and bars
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
            if let c = Facts.cuisines(vs).first, c.visits > 1 { crave.append((c.name, "Top cuisine, " + plural(c.visits, "visits"))) }
            for x in Experience.allCases {
                let d = Dishes.tally(vs.filter { $0.place.experience == x })
                if let top = d.first, top.count > 1 {
                    let label = x == .restaurant ? "Top dish" : x == .coffee ? "Top café order" : "Top drink"
                    crave.append((top.name, "\(label), " + plural(top.count, "times")))
                }
            }
            if crave.isEmpty, let latest = dishes.sorted(by: { $0.last > $1.last }).first {
                craveTitle = "Lately ordering"
                crave = [(latest.name, latest.lastPlace)]
                craveFoot = "Order anything twice and it moves up here."
            }
        }

        // Peak hunger
        let days = Facts.days(vs), peak = Facts.peak(vs)
        let hungerTitle = e == .coffee ? String(localized: "Peak caffeine") : e == .bar ? String(localized: "Peak thirst") : String(localized: "Peak hunger")

        // Cities
        let verb = e == .coffee ? "sipped" : e == .bar ? "drunk your way through" : e == .restaurant ? "eaten" : "explored"
        // Spots per city in one pass, not a scan of every visit for each city.
        var spotsIn: [String: Set<String>] = [:]
        for v in vs { spotsIn[v.place.cityKey, default: []].insert(Outlet.key(v.place)) }
        let been = store.cities.filter { !$0.id.isEmpty }.map { c in
            (id: c.id, spots: spotsIn[c.id]?.count ?? 0, index: store.indexes[c.id]?.count(e) ?? 0)
        }.filter { $0.spots > 0 }
        // By the spots their bars and pins show; level, the order Home has them in.
        let cities = been.indices.sorted { a, b in been[a].spots != been[b].spots ? been[a].spots > been[b].spots : a < b }.map { been[$0] }

        // Personal bests
        var bests: [(String, String, String)] = []
        if let m = Facts.busiestMonth(vs), m.visits > 1 {
            bests.append((String(localized: "Busiest month"), m.month.date.formatted(.dateTime.month(.wide).year()), e == .coffee ? String(localized: "\(m.visits) café visits")
                          : e == .bar ? String(localized: "\(m.visits) bar visits") : String(localized: "\(m.visits) visits")))
        }
        if let r = Facts.regular(vs) { bests.append((String(localized: "Your regular"), r.place.name, String(localized: "\(r.visits) visits"))) }
        if let o = Facts.obsession(vs, after: store.rankedOverall) {
            bests.append((String(localized: "Most obsessed with"), o.place.name, o.running > 1 ? String(localized: "Obsessed \(o.running) times running")
                          : o.visits == 1 ? String(localized: "Straight to Obsessed") : String(localized: "\(o.visits) visits")))
        }
        if let m = Facts.newestMonth(vs), m.spots > 1 {
            bests.append((String(localized: "Most new spots"), m.month.date.formatted(.dateTime.month(.wide).year()), String(localized: "\(m.spots) places you'd never been")))
        }

        // Crew
        let crew = store.crew(vs)
        let solo = vs.filter { store.company($0).isEmpty }.count
        let crewTitle = e == .coffee ? String(localized: "Who you go to cafés with most") : e == .bar ? String(localized: "Who you go to bars with most") : e == .restaurant ? String(localized: "Who you eat out with most") : String(localized: "Who you go out with most")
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
        func friend(_ p: Facts.Person) -> Friend { store.friends.first { "u:" + $0.id == p.key } ?? Friend(id: p.name, name: p.name) }
        let tied = Facts.leaders(crew)
        var crewName = crew.first?.name ?? String(localized: "Just you")
        var crewFriend = crew.first.map(friend)
        var crewDetail = crew.first.map { together($0.n) } ?? alone(solo)
        var crewFoot: String = {
            // Close is three quarters of the way there. Two against twenty isn't.
            if crew.count > 1 { return crew[1].n * 4 >= crew[0].n * 3 ? String(localized: "\(crew[1].name) is close behind on \(crew[1].n).") : String(localized: "Next is \(crew[1].name), on \(crew[1].n).") }
            if crew.isEmpty { return vs.isEmpty ? String(localized: "Add who came along when you log a spot.") : String(localized: "You went on your own every time.") }
            return String(localized: "You went on your own \(solo) times.")
        }()
        var crewTied: [Friend] = []
        if tied.count > 1, let n = tied.first?.n {
            crewTied = tied.prefix(3).map(friend)
            crewFriend = nil
            let keys = Set(tied.map(\.key))
            let oneOuting = vs.contains { v in keys.isSubset(of: Set(store.company(v).map(\.key))) }
            if n == 1, oneOuting {
                // Everyone came to the same one: nobody's ahead, and saying so beats picking one at random.
                crewName = String(localized: "It's a tie")
                crewDetail = String(localized: "\(tied.count) people, one outing")
                crewFoot = String(localized: "You've only been out together once, so everyone is level.")
            } else if n == 1 {
                crewName = String(localized: "It's a tie")
                crewDetail = [String(localized: "\(tied.count) people"), each(1)].joined(separator: ", ")
                crewFoot = String(localized: "Several people are level right now.")
            } else {
                crewName = tied.count == 2 ? String(localized: "\(tied[0].name) and \(tied[1].name)") : String(localized: "A \(tied.count)-way tie")
                crewDetail = each(n)
                crewFoot = String(localized: "They're level right now.")
            }
        }

        return PassportData(
            // Same count as Home: a place with several outlets is one spot.
            spots: Set(vs.map { Outlet.key($0.place) }).count, visits: vs.count,
            areas: Facts.areas(vs).count,
            critic: critic, craveTitle: craveTitle, crave: crave, craveFoot: craveFoot, dishes: dishes,
            hungerTitle: hungerTitle, peak: peak,
            days: days, citiesTitle: "How much of each city you've \(verb)", cities: cities, cityCount: Facts.cities(vs).count, bests: bests,
            crewTitle: crewTitle, crewName: crewName, crewFriend: crewFriend, crewDetail: crewDetail, crewFoot: crewFoot, crewTied: crewTied,
            orders: Experience.allCases.compactMap { x in
                let d = Dishes.tally(vs.filter { $0.place.experience == x })
                return d.isEmpty ? nil : (x, d)
            })
    }
}

// MARK: - Blocks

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
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                Poster(line: filter == nil ? String(localized: "You haven't logged any spots yet") : filter == .coffee ? String(localized: "You haven't logged a café yet") : filter == .bar ? String(localized: "You haven't logged a bar yet") : String(localized: "You haven't logged a restaurant yet"))
                Text(line(String(localized: "Every spot you log unlocks a page. Here's what's waiting."), String(localized: "Every restaurant you log unlocks a page. Here's what's waiting."), String(localized: "Every café you log unlocks a page. Here's what's waiting."), String(localized: "Every bar you log unlocks a page. Here's what's waiting.")))
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                EmberButton(title: line(String(localized: "Log your first spot"), String(localized: "Log your first restaurant"), String(localized: "Log your first café"), String(localized: "Log your first bar")), action: onSearch).padding(.top, 8)
            }
            .padding(.bottom, 8)

            LockedBlock(fill: Theme.card, ink: Ember.ink, title: String(localized: "Critic type"), unlock: String(localized: "Unlocks after 5")) {
                Text("You're a would go back kind of person.").typo(.section)
                FakeBars(count: 5, color: Theme.primary, height: 70)
            }
            
            LockedBlock(fill: Theme.card, ink: Ember.ink, title: filter == .coffee ? String(localized: "Peak caffeine") : filter == .bar ? String(localized: "Peak thirst") : String(localized: "Peak hunger"), unlock: String(localized: "Unlocks after 3")) {
                Text(Facts.dayName(4)).typo(.title)
                FakeBars(count: 7, color: accent, height: 60)
            }
            
            LockedBlock(fill: Theme.card, ink: Ember.ink, title: filter == .coffee ? String(localized: "How much of each city you've sipped") : filter == .bar ? String(localized: "How much of each city you've drunk") : String(localized: "How much of each city you've eaten"), unlock: firstUnlock) {
                Text("Your city  0.4%").typo(.section)
                Capsule().fill(Theme.ink.opacity(0.08)).frame(height: 8)
                    .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 60, height: 8) }
            }
            
        }
    }
}

/// The first few visits: the pages still to come, each with what brings it.
struct ComingPages: View {
    let d: PassportData
    let filter: Experience?
    let accent: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Still to come").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            if d.spots < 5 {
                LockedBlock(fill: Theme.card, ink: Ember.ink, title: String(localized: "Critic type"), unlock: String(localized: "Spots so far: \(d.spots) of 5")) {
                    Text("You're a would go back kind of person.").typo(.section)
                    FakeBars(count: 5, color: Theme.primary, height: 70)
                }
            }
            if (d.days.max() ?? 0) < 3 {
                LockedBlock(fill: Theme.card, ink: Ember.ink, title: filter == .coffee ? String(localized: "Peak caffeine") : filter == .bar ? String(localized: "Peak thirst") : String(localized: "Peak hunger"),
                            unlock: String(localized: "When one day takes the lead")) {
                    Text(Facts.dayName(4)).typo(.title)
                    FakeBars(count: 7, color: accent, height: 60)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("passport.coming")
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
            VStack(alignment: .leading, spacing: 16) { content }
                .blur(radius: 5)
                .opacity(0.55)
                .overlay {
                    Label(unlock, systemImage: "lock.fill")
                        .scaledFont(15, .semibold)
                        .foregroundStyle(ink)
                        .padding(.horizontal, 16).padding(.vertical, 8)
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
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(i == count / 2 ? color : color.opacity(0.35))
                    .frame(height: height * a)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height, alignment: .bottom)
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
    /// As often somewhere else: then it isn't "mostly" anywhere.
    var tied = false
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
            let most = places.values.max() ?? 0
            out[k]?.tied = places.values.count { $0 == most } > 1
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
                        VStack(alignment: .leading, spacing: 4) {
                            Text(d.name).font(Typo.headline)
                            Text(d.places > 1 && d.tied ? "\(d.places) spots" : d.places > 1 ? "At \(d.places) spots, mostly \(d.topPlace.isEmpty ? d.lastPlace : d.topPlace)" : "At \(d.lastPlace)").font(Typo.secondary).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(d.count)×").typo(.group).foregroundStyle(Theme.primaryText)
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
                        VStack(alignment: .leading, spacing: 4) {
                            Text(st.area).font(Typo.headline)
                            Text([st.city, st.date].filter { !$0.isEmpty }.joined(separator: ", ")).font(Typo.secondary).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(st.spots) spots").font(Typo.secondary).foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(emberRow)
            }
            .scrollContentBackground(.hidden).background(Theme.ground)
            .groundBar()
            .navigationTitle("Your areas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .appDestinations()
        }
    }
}

#if DEBUG
/// Opens a page part-way down, for pictures.
struct ScrolledTo: ViewModifier {
    let y: Double?
    @State private var at = ScrollPosition(edge: .top)
    func body(content: Content) -> some View {
        if let y {
            content.scrollPosition($at).task { try? await Task.sleep(for: .seconds(1.5)); at.scrollTo(y: y) }
        } else { content }
    }
}
#endif
