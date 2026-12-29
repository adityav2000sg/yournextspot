import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var namingList = false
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
                EmberButton(title: String(localized: "New list"), icon: "plus", height: 36, wide: false) { namingList = true }
            }
            .padding(.horizontal, Theme.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        ZoomLink(value: Route.list(Store.hitListKey)) {
                            // This city first, then everywhere else.
                            let hit = store.progress(Store.hitListKey)
                            ListDeck(name: String(localized: "Hit list"), places: store.cityWants + store.wantToGo.filter { $0.cityKey != store.city.id } + hit.done,
                                     progress: hit, icon: "bookmark.fill")
                        }
                        .buttonStyle(.pressable)
                        // Where now?: one tap, the Hit list's open spots, nearest first.
                        if !store.wantToGo.isEmpty {
                            Button { path.append(.whereNow) } label: {
                                Label("Where now?", systemImage: "location.fill").labelStyle(TightLabel())
                            }
                            .buttonStyle(.glass(height: 36))
                            .accessibilityHint("Shows your Hit list spots that are open now, nearest first")
                        }
                    }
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
    static let section: CGFloat = 48

    /// Screenshots: `-visits` opens Your visits, `-spotsList` Your spots, `-hitlist` the Hit list, `-listOpen <id>` a list.
    private static var debugPath: [Route] {
        #if DEBUG
        if Launch.has("-visits") { return [.visits] }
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
                        TopBar(title: where_.city?.label ?? (store.city.id.isEmpty ? String(localized: "Your spots") : store.city.name), subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)), cityMenu: true, showSearch: $showSearch, showProfile: $showProfile)
                            .padding(.horizontal, Theme.margin)
                            .padding(.top, top + 8)
                        // A newer Chili on the App Store.
                        AppNewsCards().padding(.horizontal, Theme.margin)
                        // A friend tagged you before you'd logged anything: it waits here too, above the invitation to start.
                        OnYourPlate(onRate: { showRate = true }, onAll: { showWaiting = true }).padding(.horizontal, Theme.margin).gapAbove(28)
                        HomeEmpty(onSearch: { e in searchFilter = e; showSearch = true }, onImport: { showImport = true }).padding(.horizontal, Theme.margin)
                        NextUpCard(onImport: { showImport = true }, onSignIn: { showProfile = true }, listsAsked: true).padding(.horizontal, Theme.margin)
                        listsShelf
                    } else {
                    // Home, top to bottom (Ember): the map with search, filters and tonight's pick on glass; four
                    // round actions; then each section its own shape. One with nothing in it isn't there at all.
                    HomeHero(top: top, showSearch: $showSearch, showProfile: $showProfile)

                    // A newer Chili on the App Store.
                    AppNewsCards().padding(.horizontal, Theme.margin).gapAbove(20)
                    // Somewhere none of your spots are: say so, rather than quietly showing another city.
                    AwayCard(onSearch: { showSearch = true }).padding(.horizontal, Theme.margin).gapAbove(20)

                    HomeActions(onLog: { showSearch = true }, onRecommend: { withoutSlide { showNow = true } }, onSurprise: { withoutSlide { showSurprise = true } })
                        .padding(.horizontal, 12).staggerIn(1).gapAbove(22)

                    #if !APPCLIP
                    ProBanner().padding(.horizontal, Theme.margin).gapAbove(28)
                    #endif

                    // "27 in 2027": how the year's new places are going, or the ask (hides itself once waved away).
                    if !store.justStarted { YearGoalCard { path.append(.yearGoal($0)) }.padding(.horizontal, Theme.margin).gapAbove(28) }

                    // Spots near you that friends have logged and you haven't: one tap on a verdict.
                    BeenThereCard().padding(.horizontal, Theme.margin).gapAbove(Self.section)

                    // One thing at a time after the first open (your list, a friend, what you don't eat); once those are
                    // answered or waved away, a new account's first restaurant, café and bar.
                    NextOrFirstThree(onImport: { showImport = true }, onSignIn: { showProfile = true }, onSearch: { e in searchFilter = e; showSearch = true })
                        .padding(.horizontal, Theme.margin).gapAbove(28)

                    // Where you've been lately, as photos, then every visit as a strip of days.
                    if !store.visits.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            NavigationLink(value: Route.visits) {
                                if store.justStarted { EmberTitle(title: String(localized: "Your spots")).frame(maxWidth: .infinity, alignment: .leading) } else {
                                EmberTitle(title: store.cityVisits.isEmpty || store.cityVisits.count == store.visits.count ? String(localized: "Lately") : String(localized: "Lately in \(store.city.name)"),
                                           // The number goes with the title: this city's visits beside "Lately in Dubai", all of them beside "Lately".
                                           count: String(localized: "\((store.cityVisits.isEmpty ? store.visits : store.cityVisits).count) visits"))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, Theme.margin)
                            LatelyCarousel()
                            if !store.justStarted { VisitStrip().padding(.horizontal, Theme.margin).padding(.top, 14) }
                        }
                        .gapAbove(Self.section)
                    }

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
                if Launch.once("-openTrips") { path.append(.trips) }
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
            #if !APPCLIP
            .onChange(of: router.openTrips, initial: true) { _, open in if open { path = [.trips]; router.openTrips = false } }
            #endif
        }
    }
}

struct MiniMap: View {
    let city: City
    let visits: [Visit]
    let wants: [Place]
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Map(initialPosition: .region(MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: city.span, longitudeDelta: city.span)))) {
                ForEach(visits) { v in
                    Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .center) { Pin(experience: v.place.experience) }
                        .annotationTitles(.hidden)
                }
                ForEach(wants) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) { Pin(experience: p.experience, hollow: true) }
                        .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .id(city.id)

            HStack(spacing: 14) {
                ForEach(Experience.allCases) { e in
                    HStack(spacing: 5) {
                        Circle().fill(e.color).frame(width: 9, height: 9)
                        Text(e.name).font(Typo.caption)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right").scaledFont(13, .semibold, cap: 1.35)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.regularMaterial)
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }
}

/// A map marker: the category icon in a solid colour disc with a white rim. Hollow = on your hit list.
struct Pin: View {
    let experience: Experience
    var hollow = false
    var body: some View {
        ExperienceIcon(experience: experience, color: hollow ? experience.color : experience.onColor)
            .frame(width: 13, height: 13)
            .frame(width: 26, height: 26)
            .background(hollow ? Ember.solidGlass : experience.color, in: Circle())
            .overlay(Circle().strokeBorder(hollow ? experience.color : .white.opacity(0.9), lineWidth: 1.25))
            .shadow(color: Ember.shadow.opacity(0.22), radius: 4, y: 2)
    }
}

struct MonthLine: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let cal = Calendar.current
        let month = store.visits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }
        // Places you'd been to before this month, in one pass (not a scan of every visit for each place).
        let monthStart = cal.dateInterval(of: .month, for: .now)?.start ?? .now
        let before = Set(store.visits.lazy.filter { $0.visitDate < monthStart }.map(\.place.id))
        let firsts = Set(month.map(\.place.id)).subtracting(before)
        let stamps = store.stamps.filter { cal.isDate($0.earned, equalTo: .now, toGranularity: .month) }.count
        VStack(alignment: .leading, spacing: 8) {
            Text("This \(Date.now.formatted(.dateTime.month(.wide)))").font(Typo.caption).foregroundStyle(Ember.ink2)
            HStack(spacing: 0) {
                MonthStat(value: month.count, label: countWord(month.count, String(localized: "\(month.count) visits")))
                MonthStat(value: firsts.count, label: countWord(firsts.count, String(localized: "\(firsts.count) first-timers")))
                MonthStat(value: stamps, label: countWord(stamps, String(localized: "\(stamps) new areas")))
            }
        }
        .padding(16)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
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

struct MonthStat: View {
    let value: Int, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            CountUp(value: value, font: Typo.stat)
            Text(label).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UpNextCard: View {
    let place: Place
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark.fill").scaledFont(13, .semibold, cap: 1.35)
                    Text("Top of your hit list").font(Typo.caption)
                }
                .foregroundStyle(Theme.primaryText)
                Text(place.name).font(Typo.title)
                Text(place.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            place.experience.glyph(color: Ember.ink)
                .frame(width: 17, height: 17)
                .frame(width: 34, height: 34).quiet(Circle())
                .padding(16)
        }
    }
}

/// First launch: nothing logged, nothing saved. A map waiting for its first pins.
struct HomeEmpty: View {
    var onSearch: (Experience?) -> Void
    var onImport: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            EmptyMapHero().staggerIn(0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your map's looking hungry.").font(Typo.display(32)).fixedSize(horizontal: false, vertical: true)
                Text("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds.")
                    .font(Typo.body).foregroundStyle(Ember.ink2)
            }
            .staggerIn(1)
            HStack(spacing: 10) {
                QuickStart(experience: .restaurant, title: String(localized: "Last meal"), sub: String(localized: "Restaurants")) { onSearch(.restaurant) }
                QuickStart(experience: .coffee, title: String(localized: "Last café"), sub: String(localized: "Cafés")) { onSearch(.coffee) }
                QuickStart(experience: .bar, title: String(localized: "Last drink"), sub: String(localized: "Bars")) { onSearch(.bar) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .staggerIn(2)
            PrimaryButton(title: String(localized: "Search any spot"), icon: "magnifyingglass") { onSearch(nil) }.staggerIn(3)
            Button(action: onImport) {
                Label("Or bring your list from Notes, Google or Apple Maps", systemImage: "square.and.arrow.down.on.square")
                    .font(Typo.headline).frame(maxWidth: .infinity, minHeight: 40)
            }
            .tint(Theme.primaryText)
            .staggerIn(4)
        }
        .padding(18)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
    }
}

/// Three identical tiles: same size, same rhythm, whatever the label length.
struct QuickStart: View {
    let experience: Experience
    let title: String
    let sub: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                experience.glyph(color: Ember.ink).frame(width: 18, height: 18)
                    .frame(width: 38, height: 38).quiet(Circle())
                Spacer(minLength: 14)
                // One fixed size for all three so their baselines line up (no per-tile shrinking).
                Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.primary)
                    .lineLimit(1).fixedSize()
                Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 118)
            .padding(.vertical, 14).padding(.horizontal, 11)
            .quiet(Corner.shape(Corner.card))
        }
        .buttonStyle(.pressable)
    }
}

/// A little city of blocks; pins drop in one by one and the first one keeps pulsing.
/// First launch: the planet, spinning slowly, then a flight down to wherever you are right now, landing on a
/// glowing pin. Apple's own standard map, the same style as the rest of the app.
struct EmptyMapHero: View {
    /// Shorter on a small iPhone, or what to tap is hidden behind the tab bar.
    var body: some View { GlobeHero(height: UIScreen.main.bounds.height < 700 ? 96 : 220) }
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
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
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
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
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

struct VisitCard: View {
    let visit: Visit
    var body: some View {
        HStack(spacing: 14) {
            VisitPhoto(visit: visit)
                .frame(width: 76, height: 76)
                .overlay(alignment: .bottomTrailing) {
                    if visit.photos > 1 {
                        Text("\(visit.photos)").font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.35), in: Capsule()).padding(5)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.place.name).font(Typo.headline).lineLimit(4).minimumScaleFactor(0.75)
                Text([visit.date, loc(visit.moment), visit.place.area].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                ScoreBadge(rating: visit.rating)
                if let v = visit.vibes.first {
                    Text(visit.vibes.map(loc).joined(separator: " · ")).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                        .accessibilityLabel("Vibe: \(loc(v))")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct WantCard: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaceThumb(place: place, size: CGSize(width: 300, height: 200), corner: 14).frame(width: 150, height: 100)
            Text(place.name).font(Typo.headline).lineLimit(4).minimumScaleFactor(0.75)
            Text(place.area.ifEmpty(place.city)).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
        }
        // Every card the same size, top-aligned, whatever the name or area.
        .frame(width: 150, alignment: .topLeading)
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
    /// Pins new to the map since you last opened it (they pulse), fixed when the screen opens.
    @State private var fresh: Set<String> = []
    /// Worked out when the visits or the filter change, not on every frame the camera moves.
    @State private var placesVisited: [Place] = []
    @State private var framed = false
    /// Opened on the streets around you, not the whole city.
    @State private var aroundYou = false
    @State private var taps = 0
    /// Zoomed in far enough for Apple's own spots to show, and the one you tapped.
    @State private var close = false
    @State private var tapped: MapFeature?
    @State private var searching = false

    private func recompute() {
        var seen = Set<String>()
        placesVisited = visits.sorted { $0.visitDate > $1.visitDate }.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
    }

    /// Every spot you have, wherever it is: the map is the one place that never hides a city.
    private var visits: [Visit] { store.visits.filter { filter == nil || $0.place.experience == filter } }
    private var wants: [Place] { store.wantToGo.filter { filter == nil || $0.experience == filter } }
    private var kinds: [Experience] { Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e } || store.wantToGo.contains { $0.experience == e } } }

    var body: some View {
        map
        // Everywhere floats on the map, top left (Apple's own controls sit top right).
        .overlay(alignment: .topLeading) {
            if store.cities.count > 1 || (aroundYou && !store.cities.isEmpty) {
                fitButton
                    .shadow(color: Ember.shadow.opacity(0.12), radius: 6, y: 2)
                    .padding(.leading, 12)
                    .padding(.top, 6)
            }
        }
        .task(id: "\(store.visits.count)-\(store.visits.first?.id ?? "")-\(filter?.rawValue ?? "all")") { recompute() }
        .onAppear {
            // Frame once; coming back from a place page keeps where you were.
            guard !framed else { return }
            framed = true
            // On you when the phone knows where you are, close enough that the cafés on your street have their names.
            // Everywhere pulls back to all your spots.
            if !AppConfig.demo, let here = Whereabouts.shared.here {
                aroundYou = true
                position = .region(MKCoordinateRegion(center: here, latitudinalMeters: 1100, longitudinalMeters: 1100))
            } else {
                position = .region(MKCoordinateRegion(center: store.city.center, span: .init(latitudeDelta: store.city.span * 1.6, longitudeDelta: store.city.span * 1.6)))
            }
            let seen = MapPins.seen
            let all = Set(store.visits.map(\.place.id))
            // The very first time it's all new, so nothing pulses; pins just drop in.
            fresh = seen.isEmpty ? [] : all.subtracting(seen)
            MapPins.seen = seen.union(all)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom) {
            if let p = rating {
                PinVerdictBar(place: p) { withAnimation(Weight.fade) { rating = nil } }
                    .id(p.id)
                    .transition(.opacity)
            } else if let p = selected { card(p).transition(.opacity) }
        }
        .animation(Weight.fade, value: rating?.id)
        .animation(Weight.fade, value: selected?.id)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(isPresented: $searching) { SearchAddView() }
        .onChange(of: tapped) { _, f in
            guard let f else { return }
            taps += 1
            rating = nil
            Task {
                let p = await MapSpots.place(f, store: store)
                if tapped == f { selected = p }
            }
        }
        // Closing the card, or picking one of your own pins, lets go of Apple's.
        .onChange(of: selected?.id) { _, id in if id == nil { tapped = nil } }
        // Logged from its card: Chili's pin takes over from Apple's marker.
        .onChange(of: store.visits.count) { _, _ in tapped = nil }
        .onChange(of: store.wantToGo.count) { _, _ in tapped = nil }
        .sensoryFeedback(.selection, trigger: taps)
    }

    /// Back, the title, and the kind pills on the Ember ground, always there.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Text(store.cities.count > 1 ? String(localized: "Your spots") : store.city.name)
                    .font(Typo.display(20)).tracking(-0.5).foregroundStyle(Ember.ink).lineLimit(1)
                    .padding(.horizontal, 60)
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
            .padding(.horizontal, 14)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { taps += 1; withAnimation(Weight.settle) { filter = nil; selected = nil } } label: { Chip(text: String(localized: "All"), selected: filter == nil) }
                        .accessibilityAddTraits(filter == nil ? .isSelected : [])
                    ForEach(kinds.count > 1 ? kinds : []) { e in
                        Button { taps += 1; withAnimation(Weight.settle) { filter = filter == e ? nil : e; selected = nil } } label: { Chip(text: e.name, selected: filter == e) }
                            .accessibilityAddTraits(filter == e ? .isSelected : [])
                    }
                }
                .buttonStyle(.pressable)
                .padding(.horizontal, 14)
            }
            .scrollClipDisabled()
        }
        .padding(.top, 4).padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(Theme.ground.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Rectangle().fill(Ember.line).frame(height: 1) }
    }

    private var map: some View {
        Map(position: $position, selection: $tapped) {
            UserAnnotation()
            ForEach(Array(placesVisited.enumerated()), id: \.element.id) { i, p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                    DropPin(delay: min(Double(i) * 0.025, 0.6), pulse: fresh.contains(p.id)) {
                        Pin(experience: p.experience)
                            .scaleEffect(selected?.id == p.id ? 1.5 : 1)
                    }
                    .onTapGesture { taps += 1; focus(p) }
                    .pinHold(p) { rating = $0; selected = nil }
                }
                .annotationTitles(selected?.id == p.id ? .visible : .hidden)
            }
            ForEach(wants) { p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                    Pin(experience: p.experience, hollow: true)
                        .scaleEffect(selected?.id == p.id ? 1.5 : 1)
                        .onTapGesture { taps += 1; focus(p) }
                        .pinHold(p) { rating = $0; selected = nil }
                }
                .annotationTitles(selected?.id == p.id ? .visible : .hidden)
            }
        }
        // Apple's own map, light by day and dark at night, the same as Home's. Up close, its food and drink spots show
        // too, and tapping one brings up its card.
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: close ? MapSpots.shown(filter) : .excludingAll))
        .mapFeatureSelectionDisabled { $0.kind != .pointOfInterest }
        .onMapCameraChange(frequency: .onEnd) { ctx in close = MapSpots.close(ctx.region) }
        .mapControls { MapUserLocationButton(); MapCompass() }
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
            HStack(spacing: 5) {
                Image(systemName: "globe.europe.africa.fill").scaledFont(12, .bold, cap: 1.35)
                Text("Everywhere").font(.system(.subheadline, weight: .semibold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).frame(minHeight: 32)
            .glass(Capsule(), shadow: false)
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Fit every city")
    }

    /// Like Apple Maps: fly in to the pin you tapped and show what it is.
    private func focus(_ p: Place) {
        tapped = nil
        withAnimation(.smooth(duration: 0.8)) {
            selected = p
            position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: 1200))
        }
    }

    private func card(_ p: Place) -> some View {
        let last = store.visits(at: p).first   // newest first
        return ZStack(alignment: .topTrailing) {
          ZoomLink(value: Route.place(p)) {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).minimumScaleFactor(0.75)
                    Text(p.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                    if let last {
                        HStack(spacing: 5) {
                            RatingMark(rating: last.rating, size: 15)
                            Text("\(last.rating.word) · \(last.date)").font(Typo.caption).foregroundStyle(Ember.ink2)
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
    /// A Lately poster: the venue's real (Google) photo, never a street view. Your own photo still wins.
    var poster = false
    @ObservedObject private var cover = CoverPrefs.shared
    var body: some View {
        if !cover.usesVenue(visit.place.id), let f = visit.photoFiles.first, let img = PhotoCache.thumb(f) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill())
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else if poster {
            PlaceThumb(place: visit.place, size: CGSize(width: 336, height: 440), corner: corner, hero: true, googleMark: true)
        } else {
            PlaceThumb(place: visit.place, size: CGSize(width: 200, height: 200), corner: corner)
        }
    }

}
