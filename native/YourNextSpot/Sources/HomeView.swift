import SwiftUI
import MapKit
import CoreLocation

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var namingList = false
    @State private var ask: ProAsk?
    @State private var path: [Route] = Launch.has("-place") ? (Store.shared.place(Launch.value("-place").flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "cicheti").map { [.place($0)] } ?? []) : (Launch.has("-map") ? [.map] : Self.debugPath)
    @State private var showSearch = Launch.has("-search")
    @State private var showProfile = Launch.has("-profile")
    @State private var showAll = false
    @State private var searchFilter: Experience? = nil
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var where_ = Whereabouts.shared
    @State private var showSurprise = Launch.has("-surprise")
    /// Explore: spots around you or any area (Recommend opens it). `-explore` opens it on launch (screenshots).
    @State private var showNow = ExploreView.launchOpen
    @State private var showImport = Launch.has("-import")
    @State private var showWaiting = false
    @State private var showRate = false
    @State private var pull: CGFloat = 0
    @State private var refreshing = false
    @State private var refreshes = 0
    /// The map has scrolled up under the status bar.
    @State private var scrolled = false

    /// Pull far enough and let the chili spin: your own visits and lists from the server, fresh weather, what's being
    /// talked about, friends' latest and what's waiting on you.
    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        refreshes += 1
        let started = Date.now
        await store.refresh()
        await OutingStore.shared.load()
        await CalendarWatch.shared.scan(store: store)
        await WeatherPicks.shared.refresh(city: store.city, force: true)
        await TalkedAbout.shared.load(city: store.city, store: store, force: true)
        await HotRightNow.shared.load(store.city, force: true)
        let left = 0.9 - Date.now.timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        withAnimation(Weight.settle) { refreshing = false }
    }

    /// Your lists as decks: the Hit list first, then yours. "New list" sits in the heading, so making one is obvious.
    private var listsShelf: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                EmberTitle(title: String(localized: "Your lists"))
                Spacer()
                Button { if FreeRules.canMakeList(store.lists) { namingList = true } else { ask = .list(nil) } } label: {
                    Label("New list", systemImage: "plus").labelStyle(TightLabel()).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.textLink)
                .padding(.vertical, -8)
            }
            .padding(.horizontal, Theme.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ZoomLink(value: Route.list(Store.hitListKey)) {
                        // This city first, then everywhere else.
                        let hit = store.progress(Store.hitListKey)
                        ListDeck(name: String(localized: "Hit list"), places: store.cityWants + store.wantToGo.filter { $0.cityKey != store.city.id } + hit.done,
                                 progress: hit, icon: "bookmark.fill")
                    }
                    .buttonStyle(.pressable)
                    ForEach(store.lists) { l in
                        ZoomLink(value: Route.list(l.id)) {
                            ListDeck(name: l.name, places: l.places, progress: store.progress(l.id), icon: l.isEditor ? "person.2.fill" : "folder.fill",
                                     byline: l.withLine(except: Session.shared.user?.id ?? (AppConfig.demo ? "demo" : nil)))
                        }.buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .scrollClipDisabled()
        }
        .gapAbove(Self.section)
        .proAsk($ask, then: { namingList = true })
        .sheet(isPresented: $namingList) {
            ListNameSheet(title: String(localized: "New list"), action: String(localized: "Create")) { name in
                let id = store.newList(name)
                // Land in the new, empty list, where Add spots fills it.
                Task { try? await Task.sleep(for: .milliseconds(450)); path.append(.list(id)) }
            }
        }
    }

    private func withoutSlide(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }

    /// Room between Ember sections.
    static let section = Theme.section

    /// Screenshots: `-visits` opens Your visits, `-spotsList` Your spots, `-hitlist` the Hit list, `-listOpen <id>` a list.
    private static var debugPath: [Route] {
        #if DEBUG
        if Launch.has("-visits") { return [.visits] }
        // -spotAt "At.mosphere|25.1972|55.2744|Dubai|AE": the page of any real spot, to see what Apple knows about it.
        if let v = Launch.value("-spotAt")?.split(separator: "|").map(String.init), v.count == 5, let lat = Double(v[1]), let lng = Double(v[2]) {
            return [.place(Place(id: "at-" + v[0], name: v[0], experience: .restaurant, cuisine: "Restaurant", area: "", lat: lat, lng: lng, city: v[3], country: v[4]))]
        }
        if Launch.has("-spotsList") { return [.spots] }
        if Launch.has("-hitlist") { return [.list(Store.hitListKey)] }
        if let id = Launch.value("-listOpen") { return [.list(id)] }
        if Launch.has("-whereNow") { return [.whereNow] }
        // -demo -goal 27 -goalPage (add -goalSet for the number picker, -goalShare for the story card).
        if Launch.has("-goalPage") { return [.yearGoal(YearGoal.shared.showing ?? YearGoal.firstYear)] }
        #endif
        return []
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let empty = store.visits.isEmpty && store.wantToGo.isEmpty
            ScrollView {
                // A section with nothing to show leaves no gap (TidyStack).
                TidyStack {
                    if empty {
                        TopBar(title: String(localized: "Your spots"), subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)), locates: true, showSearch: $showSearch, showProfile: $showProfile)
                            .padding(.horizontal, Theme.margin)
                            .padding(.top, top + 8)
                        // A newer Chili on the App Store.
                        AppNewsCards().padding(.horizontal, Theme.margin)
                        // A friend tagged you before you'd logged anything: it waits here too, above the invitation to start.
                        OnYourPlate(onRate: { showRate = true }, onAll: { showWaiting = true }).padding(.horizontal, Theme.margin).gapAbove(24)
                        HomeEmpty(onSearch: { e in searchFilter = e; showSearch = true }, onImport: { showImport = true }).padding(.horizontal, Theme.margin)
                        #if !APPCLIP
                        FirstPicksShelf().gapAbove(32)
                        #endif
                        NextUpCard(onImport: { showImport = true }, onSignIn: { showProfile = true }, listsAsked: true).padding(.horizontal, Theme.margin)
                        listsShelf
                    } else {
                    // Home, top to bottom (Ember): the map with search, filters and tonight's pick on glass; four
                    // round actions; then each section its own shape. One with nothing in it isn't there at all.
                    HomeHero(top: top, showSearch: $showSearch, showProfile: $showProfile)

                    // A newer Chili on the App Store.
                    AppNewsCards().padding(.horizontal, Theme.margin).gapAbove(24)
                    // Somewhere none of your spots are: say so, rather than quietly showing another city.
                    AwayCard(onSearch: { showSearch = true }).padding(.horizontal, Theme.margin).gapAbove(24)

                    HomeActions(onLog: { router.logNearest() }, onRecommend: { withoutSlide { showNow = true } }, onSurprise: { withoutSlide { showSurprise = true } })
                        .padding(.horizontal, 12).staggerIn(1).gapAbove(24)

                    #if !APPCLIP
                    ProBanner().padding(.horizontal, Theme.margin).gapAbove(24)
                    #endif

                    // "40 in 2027": how the year's new places are going, or the ask (hides itself once waved away).
                    if !store.justStarted { YearGoalCard { path.append(.yearGoal($0)) }.padding(.horizontal, Theme.margin).gapAbove(24) }

                    // Spots near you that friends have logged and you haven't: one tap on a verdict.
                    BeenThereCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)

                    // One thing at a time after the first open (your list, a friend, what you don't eat); once those are
                    // answered or waved away, a new account's first restaurant, café and bar.
                    NextOrFirstThree(onImport: { showImport = true }, onSignIn: { showProfile = true }, onSearch: { e in searchFilter = e; showSearch = true })
                        .padding(.horizontal, Theme.margin).gapAbove(24)

                    // Where you've been lately, as photos, then every visit as a strip of days.
                    if !store.visits.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            NavigationLink(value: Route.visits) {
                                if store.justStarted { EmberTitle(title: String(localized: "Your spots")).frame(maxWidth: .infinity, alignment: .leading) } else {
                                EmberTitle(title: store.cityVisits.isEmpty || store.cityVisits.count == store.visits.count ? String(localized: "Lately") : String(localized: "Lately in \(locCity(store.city.name))"),
                                           // The number goes with the title: this city's visits beside "Lately in Dubai", all of them beside "Lately".
                                           count: String(localized: "\((store.cityVisits.isEmpty ? store.visits : store.cityVisits).count) visits"))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, Theme.margin)
                            LatelyCarousel()
                            if !store.justStarted { VisitStrip().padding(.horizontal, Theme.margin).padding(.top, 16) }
                        }
                        .gapAbove(Self.section)
                    }

                    #if !APPCLIP
                    // Just starting, with nobody here yet: three vouched places near you, and your verdicts beside the critics'.
                    if store.justStarted, store.friends.isEmpty {
                        FirstPicksShelf().gapAbove(Self.section)
                        CriticsRow().padding(.horizontal, Theme.margin).gapAbove(24)
                    }
                    #endif

                    // Waiting on you: bookings to log, spots to rate, a trip, a friend match.
                    OnYourPlate(onRate: { showRate = true }, onAll: { showWaiting = true }).padding(.horizontal, Theme.margin).gapAbove(Self.section)

                    // Your best here: number one full-bleed, then two and three.
                    if !store.visits.isEmpty, !store.justStarted {
                        BestOfCard()
                            .scrollReveal()
                            .gapAbove(Self.section)
                    }

                    if !store.justStarted || !store.lists.isEmpty || !store.wantToGo.isEmpty { listsShelf }

                    // What people on Chili have logged most here in the last two weeks (hides itself when there's nothing).
                    HotRightNowShelf().scrollReveal().gapAbove(Self.section)

                    // What the city's food press is writing about (hides itself when we have nothing for this city).
                    TalkedAboutShelf().scrollReveal().gapAbove(Self.section)

                    // Suggestions last: bring your history in, find bookings, get walk-past nudges.
                    if !store.justStarted { MakeItYoursPills(onImport: { showImport = true }).padding(.horizontal, Theme.margin).scrollReveal().gapAbove(Self.section) }
                    }
                }
                .padding(.bottom, 32)   // the tab view already lifts content above the tab bar
                .readableColumn()
            }
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: CGFloat.self) { g in g.contentOffset.y + g.contentInsets.top } action: { _, y in
                pull = min(1, max(0, -y / 90))
                if -y > 90, !refreshing { Task { await refresh() } }
                let under = y > HomeHero.height - top - 60
                if under != scrolled { withAnimation(Weight.fade) { scrolled = under } }
            }
            .overlay(alignment: .top) {
                ChiliRefresh(pull: pull, refreshing: refreshing).offset(y: refreshing ? 6 : max(0, pull * 90 - 44) / 2)
                    .padding(.top, top)
                    .allowsHitTesting(false)
            }
            // Once the map has scrolled away, the clock gets a char backdrop so nothing reads under it.
            .overlay(alignment: .top) {
                Theme.ground.frame(height: top).ignoresSafeArea(edges: .top).opacity(scrolled || empty ? 1 : 0).allowsHitTesting(false)
            }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: refreshes)
            .background(Theme.ground)
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            // A tab's root always shows the tab bar, even after a cancelled swipe back from a page that hides it.
            // With a page open, that page decides: forcing it here kept the bar over pages that hide it.
            .toolbar(path.isEmpty ? .visible : .automatic, for: .tabBar)
            .fullScreenCover(isPresented: $showSearch, onDismiss: { searchFilter = nil }) { [searchFilter] in SearchAddView(startFilter: searchFilter) }   // read here, or "Last café" opened on All
            .sheet(isPresented: $showProfile) { ProfileView() }
            // Here, not on the section: rating your first one swaps Home's layout, and the list must stay open through it.
            .sheet(isPresented: $showWaiting) { WaitingAllView(onRate: { showRate = true }) }
            .task { await CalendarWatch.shared.scan(store: store) }
            // Here, not on the card: a card with nothing to show isn't there to load anything.
            .task(id: store.friends.count) { await BeenThere.shared.load(store) }
            #if DEBUG
            // -trip: the demo trip to Singapore.
            .task {
                guard AppConfig.demo, Launch.once("-trip") else { return }
                try? await Task.sleep(for: .seconds(1))
                path.append(.trip(TripPlans.shared.add(HereCity(name: "Singapore", country: "SG", lat: 1.29, lng: 103.85))))
            }
            #endif
            // Explore fades in and out over Home, no slide.
            .fullScreenCover(isPresented: $showNow) {
                ExploreView { withoutSlide { showNow = false } }.presentationBackground(.clear)
            }
            // Surprise me: one tap, no questions, a reveal, then the spot.
            .fullScreenCover(isPresented: $showSurprise) {
                SurpriseReveal(onOpen: { p in path.append(.place(p)) }, onSearch: { showSearch = true })
            }
            // Screenshots: -surpriseReveal opens it the way a tap does, over a settled Home (so the pull-in shows).
            .task {
                guard SurpriseReveal.launchFlag else { return }
                try? await Task.sleep(for: .seconds(Launch.has("-surpriseResult") ? 0.5 : 3))
                withoutSlide { showSurprise = true }
            }
            .sheet(isPresented: $showImport) { ImportHistoryView() }
            .fullScreenCover(isPresented: $showRate) { QuickRateView() }
            .onChange(of: router.openSearch) { _, open in if open { showSearch = true; router.openSearch = false } }
        }
    }
}

/// Pins that would overlap by more than a third, or hide the spot another stands on, gathered into one. A count never covers any part of another pin.
struct PinBunch: Identifiable {
    let places: [Place]
    let id: String
    let centre: CLLocationCoordinate2D
    var only: Place? { places.count == 1 ? places[0] : nil }
    /// Tapped: closer in, or the list of them when they share one spot and no zoom pulls them apart.
    var pick: MapPick {
        let la = places.map(\.lat), lo = places.map(\.lng)
        return max((la.max() ?? 0) - (la.min() ?? 0), (lo.max() ?? 0) - (lo.min() ?? 0)) < 0.0004 ? .several(places) : .zoom(region)
    }
    var voice: String { if case .several = pick { String(localized: "\(places.count) places") } else { String(localized: "\(places.count) spots here. Zooms in.") } }
    /// Close enough in to pull them apart.
    var region: MKCoordinateRegion {
        let la = places.map(\.coordinate.latitude), lo = places.map(\.coordinate.longitude)
        let span = max((la.max() ?? 0) - (la.min() ?? 0), (lo.max() ?? 0) - (lo.min() ?? 0), 0.002)
        return .init(center: centre, span: .init(latitudeDelta: span * 2.4, longitudeDelta: span * 2.4))
    }

    /// `scale` is map points per point on screen, `width` how wide each spot's pin is drawn. The maps ask on every
    /// redraw, so the last few answers are kept.
    @MainActor static func make(_ places: [Place], scale: Double, width: (Place) -> CGFloat) -> [PinBunch] {
        // Three figures are plenty: a map settling by a hair is the same picture.
        let step = scale > 0 ? pow(10, (log10(scale)).rounded(.down) - 2) : 1
        let scale = scale > 0 ? (scale / step).rounded() * step : 0
        let widths = places.map { Double(width($0)) }
        var h = Hasher()
        h.combine(scale)
        for (p, w) in zip(places, widths) { h.combine(p.id); h.combine(p.lat); h.combine(p.lng); h.combine(p.experience); h.combine(p.name); h.combine(w) }
        let key = h.finalize()
        if let hit = kept.first(where: { $0.key == key }) { return hit.made }
        let made = work(places, widths, scale)
        kept.append((key, made))
        if kept.count > 6 { kept.removeFirst() }
        return made
    }
    @MainActor private static var kept: [(key: Int, made: [PinBunch])] = []

    /// Each spot is only held against the ones in the squares around it, a square being as wide as the furthest two
    /// pins can be and still touch. A count can land on a neighbour, so it goes round until nothing touches.
    static func work(_ places: [Place], _ widths: [Double], _ scale: Double) -> [PinBunch] {
        struct Cell: Hashable { let x: Int, y: Int }
        struct Group { var x: Double, y: Double; var width: Double; var at: [Int] }
        let count = 30.0
        var groups = zip(places, widths).enumerated().map { i, e in
            let m = MKMapPoint(e.0.coordinate), k = scale > 0 ? scale : 1
            return Group(x: m.x / k, y: m.y / k, width: e.1, at: [i])
        }
        let reach = max(count, widths.max() ?? 0)
        // The lower one on the screen stands in front, and its head would be over the other's foot.
        func hides(_ a: Group, _ b: Group) -> Bool {
            let front = a.y > b.y ? a : b
            let w = min(front.width, 34)   // Home's one big photo may lean over a neighbour a little: it is worth more than a number
            return abs(a.x - b.x) < w * 0.56 && abs(a.y - b.y) < w * 1.28
        }
        var merged = scale > 0
        while merged {
            merged = false
            var out: [Group] = []
            out.reserveCapacity(groups.count)
            var cells: [Cell: [Int]] = [:]
            for g in groups {
                let cx = Int((g.x / reach).rounded(.down)), cy = Int((g.y / reach).rounded(.down))
                var into: Int?
                search: for dx in -1...1 {
                    for dy in -1...1 {
                        for j in cells[Cell(x: cx + dx, y: cy + dy)] ?? [] where hypot(out[j].x - g.x, out[j].y - g.y) < (out[j].width + g.width) / (out[j].at.count + g.at.count > 2 ? 2 : 3) || hides(out[j], g) {
                            into = j
                            break search
                        }
                    }
                }
                if let j = into {
                    let a = Double(out[j].at.count), b = Double(g.at.count)
                    out[j].x = (out[j].x * a + g.x * b) / (a + b)
                    out[j].y = (out[j].y * a + g.y * b) / (a + b)
                    out[j].width = count
                    out[j].at += g.at
                    merged = true
                } else {
                    cells[Cell(x: cx, y: cy), default: []].append(out.count)
                    out.append(g)
                }
            }
            groups = out
        }
        return groups.map { g in
            let ps = g.at.map { places[$0] }
            if ps.count == 1 { return PinBunch(places: ps, id: ps[0].id, centre: ps[0].coordinate) }
            return PinBunch(places: ps, id: "bunch-\(ps.map(\.id).min() ?? "")-\(ps.count)-\(Int(g.x))-\(Int(g.y))",
                            centre: MKMapPoint(x: g.x * scale, y: g.y * scale).coordinate)
        }
    }

    #if DEBUG
    /// -bunchCheck: how long the grouping takes, for made-up spots spread over three cities, seen from across a city
    /// and from across the world.
    @MainActor static func timeCheck() {
        let cities = [(1.30, 103.83), (51.51, -0.12), (40.73, -73.99)]
        for n in [100, 500, 1000] {
            let places = (0..<n).map { i in
                let c = cities[i % 3], a = Double((i * 7919) % 1000) / 1000 - 0.5, b = Double((i * 6101) % 997) / 997 - 0.5
                return Place(id: "t\(i)", name: "Spot \(i)", experience: .restaurant, cuisine: "", area: "", lat: c.0 + a * 0.16, lng: c.1 + b * 0.16, city: "", country: "")
            }
            for (view, scale) in [("street", 40.0), ("city", 400.0), ("world", 400_000.0)] {
                let widths = places.map { _ in 26.0 }
                var times: [Double] = [], out: [PinBunch] = []
                for _ in 0..<9 { let t = CFAbsoluteTimeGetCurrent(); out = work(places, widths, scale); times.append((CFAbsoluteTimeGetCurrent() - t) * 1000) }
                _ = make(places, scale: scale) { _ in 26 }
                let t = CFAbsoluteTimeGetCurrent(); _ = make(places, scale: scale) { _ in 26 }
                let again = (CFAbsoluteTimeGetCurrent() - t) * 1000
                let whole = out.reduce(0) { $0 + $1.places.count } == n
                var touching = 0
                for i in out.indices { for j in out.indices where j > i {
                    let a = MKMapPoint(out[i].centre), b = MKMapPoint(out[j].centre)
                    if hypot(a.x - b.x, a.y - b.y) / scale < ((out[i].only == nil ? 30 : 26) + (out[j].only == nil ? 30.0 : 26)) / 3 - 0.01 { touching += 1 }
                } }
                print(String(format: "bunchCheck: %d spots, %@: %.2f ms, kept %.2f ms, %d pins, %@", n, view, times.sorted()[4], again, out.count, whole && touching == 0 ? "ok" : "WRONG"))
            }
        }
    }
    #endif
}

/// The words that go with a number drawn on its own ("spots" beside a big 12): the whole phrase is translated, so each
/// language picks its plural, then the number comes out of it.
func countWord(_ n: Int, _ phrase: String) -> String {
    var s = phrase
    for number in [n.formatted(), String(n)] { if let r = s.range(of: number) { s.removeSubrange(r); break } }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Sentences about a kind of spot, each whole so it can be translated.
extension Experience {
    /// "12 restaurants".
    func counted(_ n: Int) -> String {
        switch self {
        case .restaurant: String(localized: "\(n) restaurants")
        case .coffee: String(localized: "\(n) cafés")
        case .bar: String(localized: "\(n) bars")
        }
    }
    /// "of your 12 restaurants", after a rank.
    func ofYours(_ n: Int) -> String {
        switch self {
        case .restaurant: String(localized: "of your \(n) restaurants")
        case .coffee: String(localized: "of your \(n) cafés")
        case .bar: String(localized: "of your \(n) bars")
        }
    }
    /// "of your restaurants", when how many isn't known.
    var amongYours: String {
        switch self {
        case .restaurant: String(localized: "of your restaurants")
        case .coffee: String(localized: "of your cafés")
        case .bar: String(localized: "of your bars")
        }
    }
    /// "your first restaurant".
    var yourFirst: String {
        switch self {
        case .restaurant: String(localized: "your first restaurant")
        case .coffee: String(localized: "your first café")
        case .bar: String(localized: "your first bar")
        }
    }
    /// "#3 of 12 restaurants", on the share poster.
    func rankLine(_ rank: Int, of n: Int) -> String {
        switch self {
        case .restaurant: String(localized: "#\(String(rank)) of \(n) restaurants")
        case .coffee: String(localized: "#\(String(rank)) of \(n) cafés")
        case .bar: String(localized: "#\(String(rank)) of \(n) bars")
        }
    }
    /// Over search results of the other kinds.
    var notThese: String {
        switch self {
        case .restaurant: String(localized: "Not restaurants, but did you mean")
        case .coffee: String(localized: "Not cafés, but did you mean")
        case .bar: String(localized: "Not bars, but did you mean")
        }
    }
}

/// First launch: nothing logged, nothing saved. A map waiting for its first pins.
struct HomeEmpty: View {
    var onSearch: (Experience?) -> Void
    var onImport: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            EmptyMapHero().staggerIn(0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your map's looking hungry.").typo(.title).fixedSize(horizontal: false, vertical: true)
                Text("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds.")
                    .font(Typo.body).foregroundStyle(Ember.ink2)
            }
            .staggerIn(1)
            // All three titles on one line, or all three on two: "Ostatnia kawiarnia" pushed the card past the edge of the screen.
            ViewThatFits(in: .horizontal) { tiles(twoLines: false); tiles(twoLines: true) }
                .fixedSize(horizontal: false, vertical: true)
                .staggerIn(2)
            PrimaryButton(title: String(localized: "Search any spot"), icon: "magnifyingglass") { onSearch(nil) }.staggerIn(3)
            Button(action: onImport) {
                Label("Or bring your list from Notes, Google or Apple Maps", systemImage: "square.and.arrow.down.on.square")
                    .font(Typo.headline).frame(maxWidth: .infinity, minHeight: 40)
            }
            .tint(Ember.link)
            .staggerIn(4)
        }
        .padding(16)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
    }
    private func tiles(twoLines: Bool) -> some View {
        HStack(spacing: 12) {
            QuickStart(experience: .restaurant, title: String(localized: "Last meal"), sub: String(localized: "Restaurants"), twoLines: twoLines) { onSearch(.restaurant) }
            QuickStart(experience: .coffee, title: String(localized: "Last café"), sub: String(localized: "Cafés"), twoLines: twoLines) { onSearch(.coffee) }
            QuickStart(experience: .bar, title: String(localized: "Last drink"), sub: String(localized: "Bars"), twoLines: twoLines) { onSearch(.bar) }
        }
    }
}

/// Three identical tiles: same size, same rhythm, whatever the label length.
struct QuickStart: View {
    let experience: Experience
    let title: String
    let sub: String
    var twoLines = false
    var action: () -> Void
    /// On a small iPhone the button under the tiles has to clear the tab bar.
    private var short: Bool { UIScreen.main.bounds.height < 700 }
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                experience.glyph(color: Ember.ink).frame(width: 18, height: 18)
                    .frame(width: 38, height: 38).quiet(Circle())
                Spacer(minLength: short ? 12 : 16)
                Group {
                    if twoLines { Text(title.replacingOccurrences(of: " ", with: "\n")).lineLimit(2).minimumScaleFactor(0.5) } else { Text(title).lineLimit(1).fixedSize() }
                }
                .font(.system(.subheadline, weight: .semibold)).foregroundStyle(.primary)
                Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: short ? 88 : 118)
            .padding(.vertical, short ? 12 : 16).padding(.horizontal, short ? 8 : 12)
            .quiet(Corner.shape(Corner.card))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(title), \(sub)")
    }
}

/// A little city of blocks; pins drop in one by one and the first one keeps pulsing.
/// First launch: the planet, spinning slowly, then a flight down to wherever you are right now, landing on a
/// glowing pin. Apple's own standard map, the same style as the rest of the app.
struct EmptyMapHero: View {
    /// Shorter on a small iPhone, or what to tap is hidden behind the tab bar.
    var body: some View { GlobeHero(height: UIScreen.main.bounds.height < 700 ? 72 : 220) }
}

struct GlobeHero: View {
    var height: CGFloat = 220
    @State private var camera: MapCameraPosition = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 10, longitude: 60), distance: 28_000_000))
    @State private var landed = false
    @State private var pulse = false

    /// Where you are now; if location is off, the city your phone's time zone points at, else your phone's country.
    private func here() async -> CLLocationCoordinate2D {
        // A phone that hasn't placed itself yet is asked for a fix first (never the question itself): the map once flew to the
        // time zone's city while the title above it said where you really are.
        if let l = Here.shared.last { return l }
        if let l = await Here.shared.coordinate(ask: false) { return l }
        if let z = Self.zoneCentres[TimeZone.current.identifier] { return z }
        if let region = Locale.current.region?.identifier, let name = Locale.current.localizedString(forRegionCode: region),
           let c = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate { return c }
        return CLLocationCoordinate2D(latitude: 20, longitude: 0)
    }
    @State private var target: CLLocationCoordinate2D?
    @Environment(\.accessibilityReduceMotion) private var still
    private static let zoneCentres: [String: CLLocationCoordinate2D] = [
        "Asia/Singapore": .init(latitude: 1.2903, longitude: 103.8519), "Europe/London": .init(latitude: 51.5072, longitude: -0.1276),
        "America/New_York": .init(latitude: 40.7128, longitude: -74.0060), "America/Los_Angeles": .init(latitude: 34.0522, longitude: -118.2437),
        "Asia/Tokyo": .init(latitude: 35.6762, longitude: 139.6503), "Australia/Sydney": .init(latitude: -33.8688, longitude: 151.2093),
        "Asia/Kolkata": .init(latitude: 19.0760, longitude: 72.8777), "Asia/Dubai": .init(latitude: 25.2048, longitude: 55.2708),
        "Asia/Hong_Kong": .init(latitude: 22.3193, longitude: 114.1694), "Europe/Paris": .init(latitude: 48.8566, longitude: 2.3522),
    ]

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            if landed, let target {
                Annotation("", coordinate: target, anchor: .center) {
                    ZStack {
                        Circle().stroke(Theme.primary.opacity(0.6), lineWidth: 2).frame(width: 26, height: 26)
                            .scaleEffect(pulse ? 3 : 1).opacity(pulse ? 0 : 1)
                        Circle().fill(Theme.primary).frame(width: 16, height: 16).overlay(Circle().stroke(.white, lineWidth: 3))
                    }
                    .transition(.opacity)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .allowsHitTesting(false)
        .task {
            let target = await here()
            self.target = target
            if still {
                camera = .camera(MapCamera(centerCoordinate: target, distance: 2_600, heading: 28, pitch: 58))
                landed = true
                return
            }
            // A slow turn of the globe towards you, then the dive.
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeInOut(duration: 2.2)) {
                camera = .camera(MapCamera(centerCoordinate: target, distance: 18_000_000))
            }
            try? await Task.sleep(for: .seconds(2.3))
            withAnimation(.easeInOut(duration: 3.2)) {
                camera = .camera(MapCamera(centerCoordinate: target, distance: 2_600, heading: 28, pitch: 58))
            }
            try? await Task.sleep(for: .seconds(3.2))
            withAnimation(Weight.settle) { landed = true }
            withAnimation(.easeOut(duration: 1.8)) { pulse = true }
            // Then one gentle turn around you, and it settles.
            var heading = 28.0
            for _ in 0..<9 where !Task.isCancelled {
                heading += 40
                withAnimation(.linear(duration: 20)) {
                    camera = .camera(MapCamera(centerCoordinate: target, distance: 2_600, heading: heading, pitch: 58))
                }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }
}

/// Full-screen map with experience filters. Its own Ember header (back, title, kind pills), so nothing the system
/// does to a navigation bar over a map can hide it.
struct FullMapView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var filter: Experience? = nil
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: Place?
    /// Held a pin: its verdicts are up at the foot of the map.
    @State private var rating: Place?
    /// Worked out when the visits or the filter change, not on every frame the camera moves.
    @State private var placesVisited: [Place] = []
    /// Yours whatever the filter: a spot of yours is never offered as one you haven't been to.
    @State private var everyOne: [Place] = []
    @State private var framed = false
    @State private var lean = MapLean()
    @Namespace private var scope
    /// Your own places in sight close up: they show their photo.
    @State private var photos: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var still
    /// Opened on the streets around you, not the whole city.
    @State private var aroundYou = false
    @State private var taps = 0
    /// Zoomed in far enough for Apple's own spots to show, and the one you tapped.
    @State private var level = MapSpots.Level.far
    @StateObject private var street = StreetPins()
    @State private var tapped: MapSelection<MapPick>?
    /// A finger held on a pin, and just after: its lift isn't a tap as well.
    @State private var held = Date.distantPast
    @State private var press = PinHold.Press()
    @State private var several: StreetList?
    @State private var searching = false
    /// Near me was tapped with location refused.
    @State private var locationOff = false
    /// Opened on a crowd of pins from Home: frames those. Otherwise the whole city.
    var opening: MKCoordinateRegion? = nil
    /// Map points per point on screen, as the map last came to rest: how close together pins are.
    @State private var scale: Double = 0
    /// World, a country, a city, a neighbourhood: named as you zoom.
    /// Not observed here: a new name must never draw the map again.
    @State private var named = MapName()
    private var title: String { (opening == nil ? Whereabouts.shared.city?.name : nil) ?? (store.city.id.isEmpty || opening != nil ? String(localized: "Your spots") : locCity(store.city.name)) }

    /// With hundreds of spots, only the ones a few screens around are on the map: all of them froze it up close.
    /// Nil from far out: every one.
    @State private var near: MKMapRect?
    private static func around(_ r: MKMapRect) -> MKMapRect? { r.width > MKMapSize.world.width / 8 ? nil : r.insetBy(dx: -r.width * 1.5, dy: -r.height * 1.5) }
    private func close(_ all: [Place]) -> [Place] {
        guard let near, all.count > 60 else { return all }
        return all.filter { near.contains(MKMapPoint($0.coordinate)) || $0.id == selected?.id }
    }

    private func recompute() {
        var seen = Set<String>()
        var all = Set<String>()
        everyOne = (store.visits.map(\.place) + store.wantToGo).filter { all.insert($0.id).inserted }
        placesVisited = visits.sorted { $0.visitDate > $1.visitDate }.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
    }

    /// Every spot you have, wherever it is: the map is the one place that never hides a city.
    private var visits: [Visit] { store.visits.filter { filter == nil || $0.place.experience == filter } }
    private var wants: [Place] { store.wantToGo.filter { filter == nil || $0.experience == filter } }
    private var kinds: [Experience] { Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e } || store.wantToGo.contains { $0.experience == e } } }

    var body: some View {
        map
        // Where you are, top right, on the same glass as the rest: Apple's own button lets the names under it show through.
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 8) { hereButton; MapCompass(scope: scope) }   // the compass only comes once the map is turned
                .padding(.trailing, Theme.margin).padding(.top, 8)
        }
        // Everywhere floats on the map, top left.
        .overlay(alignment: .topLeading) {
            if store.cities.count > 1 || (aroundYou && !store.cities.isEmpty) {
                fitButton
                    .shadow(color: Ember.shadow.opacity(0.12), radius: 6, y: 2)
                    .padding(.leading, Theme.margin)
                    .padding(.top, 8)
            }
        }
        .task(id: "\(store.visits.count)-\(store.visits.first?.id ?? "")-\(store.wantToGo.count)-\(filter?.rawValue ?? "all")") { recompute() }
        .onAppear {
            // Frame once; coming back from a place page keeps where you were.
            guard !framed else { return }
            framed = true
            #if DEBUG
            // Tests: `-mapAt 39.5,-98.3,17000` opens there, the camera 17,000 km off.
            if let v = Launch.value("-mapAt")?.split(separator: ",").compactMap({ Double($0) }), v.count == 3 {
                position = .camera(MapCamera(centerCoordinate: .init(latitude: v[0], longitude: v[1]), distance: v[2] * 1000)); return
            }
            #endif
            // The crowd of pins you opened it on. Otherwise on you, when the phone knows where you are, close enough that the
            // cafés on your street have their names. Everywhere pulls back to all your spots.
            if let opening {
                position = .region(opening)
            } else if !AppConfig.demo, let here = Whereabouts.shared.here {
                aroundYou = true
                position = .region(MKCoordinateRegion(center: here, latitudinalMeters: 1100, longitudinalMeters: 1100))
            } else {
                position = .region(MKCoordinateRegion(center: store.city.center, span: .init(latitudeDelta: store.city.span * 1.6, longitudeDelta: store.city.span * 1.6)))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        // Laid over the map, never beside it: a map that changes size jumps and shows a blank strip. High enough that Apple's name stays in sight.
        .overlay(alignment: .bottom) {
            Group {
                if let p = rating {
                    PinVerdictBar(place: p) { withAnimation(Weight.fade) { rating = nil } }
                        .id(p.id)
                        .transition(.opacity)
                } else if let p = selected { card(p).transition(.opacity) }
            }
            .padding(.bottom, 24)
        }
        .mapScope(scope)
        .animation(Weight.fade, value: rating?.id)
        .animation(Weight.fade, value: selected?.id)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(isPresented: $searching) { SearchAddView() }
        .alert("Location is off for Chili. Turn it on in Settings to find spots near you.", isPresented: $locationOff) {
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            Button("Not now", role: .cancel) {}
        }
        .sheet(item: $several) { StreetListSheet(list: $0) { selected = $0 } }
        .onChange(of: tapped) { _, t in
            guard let t else { return }
            guard held.timeIntervalSinceNow < -0.4 else { tapped = nil; return }
            if let pick = t.value {
                tapped = nil   // so the same pin can be tapped again
                if press.down { press.waiting = pick } else { act(pick) }
                return
            }
            guard let f = t.feature else { return }
            taps += 1
            rating = nil
            Task {
                let p = await MapSpots.place(f, store: store)
                if tapped == t { selected = p }
            }
        }
        // Closing the card, or picking one of your own pins, lets go of Apple's.
        .onChange(of: selected?.id) { _, id in if id == nil { tapped = nil } }
        // Logged from its card: Chili's pin takes over from Apple's marker.
        .onChange(of: store.visits.count) { _, _ in tapped = nil }
        .onChange(of: store.wantToGo.count) { _, _ in tapped = nil }
        .sensoryFeedback(.selection, trigger: taps)
    }

    /// Back, the title and the kind pills, each on its own glass over the map, always there.
    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                MapTitle(named: named, before: title)
                    .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 44)
                    .glass(Capsule(), dark: false)
                    .padding(.horizontal, 56)   // design-ok: clear of the round buttons
                HStack {
                    Button { taps += 1; dismiss() } label: {
                        Image(systemName: "chevron.left").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                            .frame(width: 44, height: 44).glass(Circle(), dark: false)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Back")
                    Spacer()
                    Button { taps += 1; searching = true } label: {
                        Image(systemName: "magnifyingglass").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                            .frame(width: 44, height: 44).glass(Circle(), dark: false)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Find a spot")
                }
            }
            .padding(.horizontal, Theme.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { taps += 1; withAnimation(Weight.settle) { filter = nil; selected = nil } } label: { Chip(text: String(localized: "All"), selected: filter == nil, overImagery: true) }
                        .accessibilityAddTraits(filter == nil ? .isSelected : [])
                    ForEach(kinds.count > 1 ? kinds : []) { e in
                        Button { taps += 1; withAnimation(Weight.settle) { filter = filter == e ? nil : e; selected = nil } } label: { Chip(text: e.name, selected: filter == e, overImagery: true) }
                            .accessibilityAddTraits(filter == e ? .isSelected : [])
                    }
                }
                .buttonStyle(.pressable)
                .padding(.horizontal, Theme.margin)
            }
            .scrollClipDisabled()
        }
        .padding(.top, 4).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }

    private var map: some View {
        // The one you've picked always stands alone.
        let picked = selected?.id
        let placesVisited = close(self.placesVisited), wants = close(self.wants)
        let beenIDs = Set(placesVisited.map(\.id))
        // Photos are for up close. Across a city they'd only cover each other.
        let pictured: Set<String> = level == .far ? [] : photos
        let bunches = PinBunch.make((placesVisited + wants.filter { !beenIDs.contains($0.id) }).filter { $0.id != picked }, scale: scale) { pictured.contains($0.id) ? 40 : 30 }
        let alone = Set(bunches.compactMap { $0.only?.id } + [picked].compactMap { $0 })
        let names = alone.count <= (level == .far ? 24 : 40)   // more than that and the names only fight each other
        let drawn = bunches.map(\.centre) + (placesVisited + wants).filter { $0.id == picked }.map(\.coordinate)
        return MapReader { proxy in
          Map(position: $position, selection: $tapped, scope: scope) {
            UserAnnotation()
            ForEach(street.marks(beside: close(everyOne), pins: drawn, filter)) { mark in
                Annotation(mark.name, coordinate: mark.at, anchor: mark.anchor) {
                    StreetMark(mark: mark, picked: selected.map { s in mark.places.contains { $0.id == s.id } } == true)
                        .pinVoice(mark.voice, mark.more) { act(mark.pick) }
                }
                .annotationTitles(.hidden)
                .tag(MapSelection(mark.pick))
            }
            ForEach(bunches.filter { $0.only == nil }) { b in
                Annotation("", coordinate: b.centre, anchor: .bottom) {
                    StandingPin(face: .count(b.places.count))
                        .pinVoice(b.voice) { act(b.pick) }
                }
                .annotationTitles(.hidden)
                .tag(MapSelection(b.pick))
            }
            ForEach(Array(placesVisited.enumerated()).filter { alone.contains($0.element.id) }, id: \.element.id) { i, p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) {
                    DropPin(delay: min(Double(i) * 0.025, 0.6)) {
                        PlacePin(place: p, photo: pictured.contains(p.id), picked: picked == p.id)
                    }
                    .pinVoice(p.name) { act(.place(p)) }
                    .accessibilityAction(named: Text("How was it?")) { rating = p; selected = nil }
                }
                .annotationTitles(picked == p.id ? .visible : names ? .automatic : .hidden)
                .tag(MapSelection(MapPick.place(p)))
            }
            ForEach(wants.filter { alone.contains($0.id) && !beenIDs.contains($0.id) }) { p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) {
                    PlacePin(place: p, want: true, picked: picked == p.id)
                        .pinVoice(p.name) { act(.place(p)) }
                        .accessibilityAction(named: Text("How was it?")) { rating = p; selected = nil }
                }
                .annotationTitles(picked == p.id ? .visible : names ? .automatic : .hidden)
                .tag(MapSelection(MapPick.place(p)))
            }
        }
        // Apple's own map in full colour, light by day and dark at night, the same as Home's, and a globe once you're far enough out. Up close, its food and drink spots show
        // too, and tapping one brings up its card.
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: MapSpots.points(level, filter)))
        .mapFeatureSelectionDisabled { $0.kind != .pointOfInterest }
        .onMapCameraChange(frequency: .onEnd) { ctx in
            let v = lean.view(ctx)
            level = MapSpots.level(v.flat)
            street.look(at: v.seen)
            // Only when it's really different: each of these draws the whole map again.
            let wide = Self.around(ctx.rect)
            if near.map({ !$0.contains(ctx.rect) || $0.width > ctx.rect.width * 8 }) ?? (wide != nil) { near = wide }
            named.rest(ctx.camera)
            if abs(v.scale - scale) > scale * 0.005 { withAnimation(Weight.fade) { scale = v.scale } }
            let faces = level == .far ? [] : Set(placesVisited.filter { v.seen.holds($0.coordinate) }.prefix(12).map(\.id))
            // Only ever more of them: a pan back and forth makes none.
            if !faces.isSubset(of: photos) { photos = photos.count > 60 ? faces : photos.union(faces) }
            if !still, !press.down, let to = lean.next(ctx.camera) { withAnimation(.smooth(duration: 0.7)) { position = .camera(to) } }
        }
        .onMapCameraChange(frequency: .continuous) { ctx in
            named.moving(ctx.camera)
            street.moving(lean.view(ctx).seen)
            if near.map({ !$0.contains(ctx.rect) }) ?? (Self.around(ctx.rect) != nil) { self.near = Self.around(ctx.rect) }
        }
        .mapControls {}   // ours, on our glass, sit in the overlay
        .safeAreaPadding(.horizontal, 8)   // Apple sets its controls 12 in: this puts them on the margin
          .gesture(PinHold(press: press, lifted: { if let pick = press.waiting { press.waiting = nil; act(pick) } }, ended: { if held == .distantFuture { held = .now } }) { finger in
              // The nearest of your own pins under the finger. Its head is above the place it stands on.
              func off(_ p: Place) -> CGFloat {
                  proxy.convert(p.coordinate, to: .global).map { hypot($0.x - finger.x, $0.y - 20 - finger.y) } ?? .infinity
              }
              let mine = (placesVisited + wants).filter { alone.contains($0.id) }
              guard let p = mine.min(by: { off($0) < off($1) }), off(p) < 28 else { return }
              held = .distantFuture
              rating = p; selected = nil
          })
        }
    }

    /// A pin was tapped, by a finger or by VoiceOver.
    private func act(_ pick: MapPick) {
        taps += 1
        switch pick {
        case .place(let p): rating = nil; focus(p)
        case .street(let p): rating = nil; selected = p
        case .several(let all): rating = nil; several = StreetList(places: all)
        case .zoom: if let r = pick.region { withAnimation(.smooth(duration: 0.6)) { position = .region(r) } }
        }
    }

    /// To where you are, close enough for the names on your street. Asks for your location if it never has.
    private var hereButton: some View {
        Button {
            taps += 1
            // Refused before: iOS won't ask again, so the way there is Settings.
            if [.denied, .restricted].contains(CLLocationManager().authorizationStatus) { locationOff = true; return }
            Task {
                guard let here = await Here.shared.coordinate(ask: true) else {
                    // A no to the question just now needs no answer back.
                    if CLLocationManager().authorizationStatus != .denied { store.fail(String(localized: "Your phone can't tell where you are right now. Try again in a moment.")) }
                    return
                }
                selected = nil
                withAnimation(.smooth(duration: 0.9)) { position = .region(MKCoordinateRegion(center: here, latitudinalMeters: 1100, longitudinalMeters: 1100)) }
            }
        } label: {
            Image(systemName: "location.fill").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.link)
                .frame(width: 44, height: 44).glass(Circle(), dark: false)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Near me")
    }

    /// Pull back until every city you've eaten in is on screen at once.
    private var fitButton: some View {
        Button {
            let w = store.worldFrame
            withAnimation(.smooth(duration: 0.9)) {
                selected = nil
                position = .region(MKCoordinateRegion(center: w.centre, span: .init(latitudeDelta: w.span, longitudeDelta: w.span)))
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe.europe.africa.fill").scaledFont(12, .bold, cap: 1.35)
                Text("Everywhere").font(.system(.subheadline, weight: .semibold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).frame(minHeight: 32)
            .glass(Capsule(), shadow: false)
            .padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Fit every city")
    }

    /// Like Apple Maps: fly in to the pin you tapped and show what it is.
    private func focus(_ p: Place) {
        tapped = nil
        withAnimation(.smooth(duration: 0.8)) {
            selected = p
            position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: 1200, pitch: still ? 0 : MapLean.angle))
        }
    }

    private func card(_ p: Place) -> some View {
        let last = store.visits(at: p).first   // newest first
        return ZStack(alignment: .topTrailing) {
          ZoomLink(value: Route.place(p)) {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    Text(p.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                    if let last {
                        HStack(spacing: 4) {
                            RatingMark(rating: last.rating, size: 15)
                            Text("\(last.rating.word), \(last.date)").font(Typo.caption).foregroundStyle(Ember.ink2)
                        }
                    } else if store.wantToGo.contains(p) {
                        Text("On your hit list").font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
            }
            .padding(12).padding(.trailing, 24)
            .plate(Corner.shape(Corner.card))
            .shadow(color: Ember.shadow.opacity(0.18), radius: 16, y: 6)
          }
          .buttonStyle(.plain)
          Button { taps += 1; withAnimation { selected = nil } } label: {
              Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                  .frame(width: 26, height: 26).background(Ember.ink.opacity(0.08), in: Circle())
                  .frame(width: 44, height: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}

/// Your own photo for a visit if you added one, otherwise the experience tile.
struct VisitPhoto: View {
    let visit: Visit
    var corner: CGFloat = 16
    /// A tile with words at its foot: from how far down (see PlaceThumb.words).
    var words: CGFloat? = nil
    @ObservedObject private var cover = CoverPrefs.shared
    var body: some View {
        if !cover.usesVenue(visit.place.id), let f = visit.photoFiles.first, let img = PhotoCache.thumb(f) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill())
                .overlay { if let words { PhotoShade(from: words) } }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else if let words {
            PlaceThumb(place: visit.place, size: CGSize(width: 336, height: 440), corner: corner, hero: true, words: words)
        } else {
            PlaceThumb(place: visit.place, size: CGSize(width: 200, height: 200), corner: corner)
        }
    }

}
