import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var namingList = false
    @State private var path: [Route] = Launch.has("-place") ? (Store.shared.place(Launch.value("-place").flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "cicheti").map { [.place($0)] } ?? []) : (Launch.has("-map") ? [.map] : [])
    @State private var showSearch = Launch.has("-search")
    @State private var showProfile = Launch.has("-profile")
    @State private var showAll = false
    @State private var searchFilter: Experience? = nil
    @ObservedObject private var router = AppRouter.shared
    @State private var showSurprise = Launch.has("-surprise")
    @State private var showNow = false
    @State private var showImport = Launch.has("-import")
    @State private var showRate = false
    @State private var pull: CGFloat = 0
    @State private var refreshing = false
    @State private var refreshes = 0

    /// Pull far enough and let the chili spin: fresh weather, what's being talked about, friends' latest.
    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        refreshes += 1
        let started = Date.now
        await store.pullFriends()
        await WeatherPicks.shared.refresh(city: store.city, force: true)
        await TalkedAbout.shared.load(city: store.city, store: store, force: true)
        let left = 0.9 - Date.now.timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        withAnimation(.snappy) { refreshing = false }
    }

    /// Your lists as folders: the Hit list first, then yours, then a New list. Always there, so making one is obvious.
    private var listsShelf: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Your lists", action: nil).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    // Every spot you've been to, as the first folder.
                    if !store.visits.isEmpty {
                        ZoomLink(value: Route.spots) {
                            ListCard(name: "All your spots", places: Array(store.visits.sorted { $0.visitDate > $1.visitDate }.map(\.place)
                                .reduce(into: [Place]()) { out, p in if !out.contains(where: { Outlet.key($0) == Outlet.key(p) }) && out.count < 4 { out.append(p) } }),
                                     count: store.spotCount, icon: "list.bullet")
                        }
                        .buttonStyle(.pressable)
                    }
                    ZoomLink(value: Route.list(Store.hitListKey)) {
                        // This city first, then everywhere else.
                        ListCard(name: "Hit list", places: store.cityWants + store.wantToGo.filter { $0.cityKey != store.city.id }, icon: "bookmark.fill")
                    }
                    .buttonStyle(.pressable)
                    ForEach(store.lists) { l in
                        ZoomLink(value: Route.list(l.id)) { ListCard(name: l.name, places: l.places) }.buttonStyle(.pressable)
                    }
                    Button { namingList = true } label: { NewListCard() }.buttonStyle(.pressable)
                }
                .padding(.horizontal, 16)
            }
        }
        .gapAbove(Theme.homeSection)
        .sheet(isPresented: $namingList) {
            ListNameSheet(title: "New list", action: "Create") { name in
                let id = store.newList(name)
                // Land in the new, empty list, where Add spots fills it.
                Task { try? await Task.sleep(for: .milliseconds(450)); path.append(.list(id)) }
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                // Cards sit close together; a card with nothing to show leaves no gap (TidyStack).
                TidyStack {
                    TopBar(title: store.city.id.isEmpty ? "Your spots" : store.city.name, subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)), cityMenu: true, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, 16)

                    // A newer Chili on the App Store, or what's new in this one.
                    AppNewsCards().padding(.horizontal, 16)

                    if store.visits.isEmpty && store.wantToGo.isEmpty {
                        HomeEmpty(onSearch: { e in searchFilter = e; showSearch = true }, onImport: { showImport = true }).padding(.horizontal, 16)
                        SetupCard(onImport: { showImport = true }, onSignIn: { showProfile = true }).padding(.horizontal, 16)
                        listsShelf
                    } else {
                    // Home, top to bottom: your map, a pick for right now, what's waiting on you, your spots,
                    // deciding together, then the extras. Every section has a title, and one with nothing
                    // in it isn't there at all.

                    // Your map and your numbers.
                    HomeHero()
                        .padding(.horizontal, 16)
                        .staggerIn(0)
                        .gapAbove(16)
                    // Somewhere none of your spots are: say so, rather than quietly showing another city.
                    AwayCard(onSearch: { showSearch = true }).padding(.horizontal, 16)

                    // Two ways to be told where to go: a pick for the time of day, or the full Surprise me.
                    PickRow(onNow: { showNow = true }, onSurprise: { showSurprise = true })
                        .padding(.horizontal, 16).staggerIn(1)

                    // A new account's first restaurant, café and bar.
                    FirstThreeCard(onSearch: { e in searchFilter = e; showSearch = true })
                        .padding(.horizontal, 16).gapAbove(Theme.homeSection)

                    // New accounts only: its own section, gone for good once done or closed (it stays in Profile).
                    SetupCard(onImport: { showImport = true }, onSignIn: { showProfile = true }, titled: true)
                        .padding(.horizontal, 16).gapAbove(Theme.homeSection)

                    // Waiting on you: bookings to log, spots to rate, a trip, a friend match.
                    OnYourPlate(onRate: { showRate = true }).padding(.horizontal, 16).gapAbove(Theme.homeSection)

                    // Where you've been lately, as pictures.
                    if !store.visits.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.inside) {
                            // Always a way into every visit, day by day: ten logs in one day are all there.
                            NavigationLink(value: Route.visits) {
                                SectionHeader(title: store.cityVisits.isEmpty || store.cityVisits.count == store.visits.count ? "Lately" : "Lately in \(store.city.name)",
                                              action: "See all")
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                            LatelyCarousel()
                            NavigationLink(value: Route.visits) {
                                HStack(spacing: 10) {
                                    Image(systemName: "calendar").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Theme.primaryText)
                                    Text("Every visit, day by day").font(Typo.headline).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text("\(store.visits.count)").font(Typo.headline).monospacedDigit().foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16).frame(minHeight: 52)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                            }
                            .buttonStyle(.pressable)
                            .padding(.horizontal, 16)
                        }
                        .gapAbove(Theme.homeSection)
                    }

                    // Your best here.
                    // The title lives inside the card, so a city with none of your spots shows no empty "Your best".
                    if !store.visits.isEmpty {
                        BestOfCard()
                        .padding(.horizontal, 16)
                        .scrollReveal()
                        .gapAbove(Theme.homeSection)
                    }

                    // Deciding where to go: a Showdown with friends, and Surprise me once we know your taste.
                    DecideSection(onSurprise: { showSurprise = true })
                        .padding(.horizontal, 16).scrollReveal().gapAbove(Theme.homeSection)

                    listsShelf

                    // What the city's food press is writing about (hides itself when we have nothing for this city).
                    TalkedAboutShelf().scrollReveal().gapAbove(Theme.homeSection)

                    // Suggestions last: bring your history in, get walk-past nudges.
                    MakeItYours(onImport: { showImport = true }).padding(.horizontal, 16).scrollReveal().gapAbove(Theme.homeSection)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)   // the tab view already lifts content above the tab bar
            }
            .onScrollGeometryChange(for: CGFloat.self) { g in -(g.contentOffset.y + g.contentInsets.top) } action: { _, over in
                pull = min(1, max(0, over / 90))
                if over > 90, !refreshing { Task { await refresh() } }
            }
            .overlay(alignment: .top) {
                ChiliRefresh(pull: pull, refreshing: refreshing).offset(y: refreshing ? 6 : max(0, pull * 90 - 44) / 2)
                    .allowsHitTesting(false)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: refreshes)
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            // A tab's root always shows the tab bar, even after a cancelled swipe back from a page that hides it.
            .toolbar(.visible, for: .tabBar)
            .fullScreenCover(isPresented: $showSearch, onDismiss: { searchFilter = nil }) { SearchAddView(startFilter: searchFilter) }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .task { await CalendarWatch.shared.scan(store: store) }
            .sheet(isPresented: $showNow) {
                SurpriseSheet(instant: true) { p in path.append(.place(p)) }.presentationDetents([.large]).presentationCornerRadius(28).zoomFrom("recommend")
            }
            .sheet(isPresented: $showSurprise) {
                SurpriseSheet { p in path.append(.place(p)) }.presentationDetents([.large]).presentationCornerRadius(28).zoomFrom("surprise")
            }
            .sheet(isPresented: $showImport) { ImportHistoryView() }
            .fullScreenCover(isPresented: $showRate) { QuickRateView() }
            .onChange(of: router.openSearch) { _, open in if open { showSearch = true; router.openSearch = false } }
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
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// A map marker: the category icon in a solid colour disc with a white rim. Hollow = on your hit list.
struct Pin: View {
    let experience: Experience
    var hollow = false
    var body: some View {
        ExperienceIcon(experience: experience, color: hollow ? experience.color : .white)
            .frame(width: 14, height: 14)
            .frame(width: 30, height: 30)
            .background(hollow ? Theme.card : experience.color, in: Circle())
            .overlay(Circle().strokeBorder(hollow ? experience.color : .white, lineWidth: 2))
            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
    }
}

struct MonthLine: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let cal = Calendar.current
        let month = store.visits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }
        let firsts = Set(month.map(\.place.id)).filter { id in !store.visits.contains { $0.place.id == id && !cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) } }
        let stamps = store.stamps.filter { cal.isDate($0.earned, equalTo: .now, toGranularity: .month) }.count
        VStack(alignment: .leading, spacing: 8) {
            Text("This \(Date.now.formatted(.dateTime.month(.wide)))").font(Typo.caption).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                MonthStat(value: month.count, label: month.count == 1 ? "visit" : "visits")
                MonthStat(value: firsts.count, label: firsts.count == 1 ? "first-timer" : "first-timers")
                MonthStat(value: stamps, label: stamps == 1 ? "new area" : "new areas")
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct MonthStat: View {
    let value: Int, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            CountUp(value: value, font: Typo.stat)
            Text(label).font(Typo.secondary).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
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
                Text(place.subtitle).font(Typo.secondary).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            place.experience.glyph(color: .white, paper: place.experience.color)
                .frame(width: 22, height: 22)
                .frame(width: 38, height: 38).background(place.experience.color, in: Circle())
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
            EmptyMapHero().frame(height: 220).staggerIn(0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your map's looking hungry.").font(Typo.display(32)).fixedSize(horizontal: false, vertical: true)
                Text("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds.")
                    .font(Typo.body).foregroundStyle(.secondary)
            }
            .staggerIn(1)
            HStack(spacing: 10) {
                QuickStart(experience: .restaurant, title: "Last meal", sub: "Restaurants") { onSearch(.restaurant) }
                QuickStart(experience: .coffee, title: "Last café", sub: "Cafés") { onSearch(.coffee) }
                QuickStart(experience: .bar, title: "Last drink", sub: "Bars") { onSearch(.bar) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .staggerIn(2)
            PrimaryButton(title: "Search any spot", icon: "magnifyingglass") { onSearch(nil) }.staggerIn(3)
            Button(action: onImport) {
                Label("Or bring your list from Notes, Google or Apple Maps", systemImage: "square.and.arrow.down.on.square")
                    .font(Typo.headline).frame(maxWidth: .infinity, minHeight: 40)
            }
            .tint(Theme.primaryText)
            .staggerIn(4)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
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
                experience.glyph(color: .white).frame(width: 18, height: 18)
                    .frame(width: 40, height: 40).background(experience.color, in: Circle())
                Spacer(minLength: 14)
                // One fixed size for all three so their baselines line up (no per-tile shrinking).
                Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.primary)
                    .lineLimit(1).fixedSize()
                Text(sub).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 118)
            .padding(14)
            .background(experience.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(experience.color.opacity(0.15), lineWidth: 1))
        }
        .buttonStyle(.pressable)
    }
}

/// A little city of blocks; pins drop in one by one and the first one keeps pulsing.
/// First launch: the planet, spinning slowly, then a flight down to wherever you are right now, landing on a
/// glowing pin. Apple's satellite globe (free, no assets to ship), so it's real imagery of your own city.
struct EmptyMapHero: View {
    var body: some View { GlobeHero(height: 220) }
}

struct GlobeHero: View {
    var height: CGFloat = 220
    @State private var camera: MapCameraPosition = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 10, longitude: 60), distance: 28_000_000))
    @State private var landed = false
    @State private var pulse = false

    /// Where you are now; if location is off, the city your phone's time zone points at, else your phone's country.
    private func here() async -> CLLocationCoordinate2D {
        if let l = Here.shared.last { return l }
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
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControlVisibility(.hidden)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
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
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) { landed = true }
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
                Text(visit.place.name).font(Typo.headline).lineLimit(1)
                Text([visit.date, visit.moment, visit.place.area].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                ScoreBadge(rating: visit.rating)
                if let v = visit.vibes.first {
                    Text(visit.vibes.joined(separator: " · ")).font(Typo.caption).foregroundStyle(visit.place.experience.color).lineLimit(1)
                        .accessibilityLabel("Vibe: \(v)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct WantCard: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaceThumb(place: place, size: CGSize(width: 300, height: 200), corner: 14).frame(width: 150, height: 100)
            Text(place.name).font(Typo.headline).lineLimit(1)
            Text(place.area.ifEmpty(place.city)).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        // Every card the same size, top-aligned, whatever the name or area.
        .frame(width: 150, alignment: .topLeading)
    }
}

/// Full-screen map with experience filters.
struct FullMapView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var filter: Experience? = nil
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: Place?
    @AppStorage("map.heat") private var heat = false
    @State private var camera = 0
    /// Pins new to the map since you last opened it (they pulse), fixed when the screen opens.
    @State private var fresh: Set<String> = []
    /// Worked out when the visits or the filter change, not on every frame the camera moves.
    @State private var placesVisited: [Place] = []
    @State private var samples: [Heat.Sample] = []
    @State private var grid: Heat.Grid?
    @State private var region: MKCoordinateRegion?
    @AppStorage("map.heatMetric") private var metricRaw = Heat.Metric.visits.rawValue
    @State private var hotArea: Heat.Grid.Hot?
    @State private var framed = false

    private var metric: Binding<Heat.Metric> {
        Binding(get: { Heat.Metric(rawValue: metricRaw) ?? .visits }, set: { metricRaw = $0.rawValue })
    }

    private func recompute() {
        var seen = Set<String>()
        placesVisited = visits.sorted { $0.visitDate > $1.visitDate }.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
        samples = Heat.samples(visits, metric: metric.wrappedValue)
        regrid()
    }

    /// The density grid for what's on screen, worked out off the main thread once the camera settles.
    private func regrid() {
        guard heat, let region else { return }
        let s = samples
        Task {
            let g = await Task.detached(priority: .userInitiated) { Heat.grid(s, region: region) }.value
            withAnimation(.easeOut(duration: 0.3)) { grid = g }
        }
    }

    /// Every spot you have, wherever it is: the map is the one place that never hides a city.
    private var visits: [Visit] { store.visits.filter { filter == nil || $0.place.experience == filter } }
    private var wants: [Place] { store.wantToGo.filter { filter == nil || $0.experience == filter } }

    var body: some View {
        MapReader { proxy in
            map.overlay {
                if heat {
                    let _ = camera
                    ZStack {
                        Color.black.opacity(0.22).allowsHitTesting(false)
                        if let grid { HeatOverlay(grid: grid, proxy: proxy, metric: metric.wrappedValue) { hotArea = $0 } }
                    }
                    .transition(.opacity)
                }
            }
        }
        // Everywhere and Heat float on the map, top left (Apple's own controls sit top right), so the filter
        // row above never gets squeezed and cut off.
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                if store.cities.count > 1 { fitButton }
                HeatToggle(on: $heat, metric: metric)
            }
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .padding(.leading, 12)
            .padding(.top, 6)
        }
        .overlay(alignment: .bottomLeading) {
            if heat, let grid, grid.top > 0, selected == nil {
                HeatLegend(top: grid.top, metric: metric.wrappedValue).padding(12).transition(.opacity)
            }
        }
        .onMapCameraChange(frequency: .continuous) { if heat { camera &+= 1 } }
        .onMapCameraChange(frequency: .onEnd) { ctx in region = ctx.region; regrid() }
        .onChange(of: heat) { _, on in if on { regrid() } else { grid = nil } }
        .onChange(of: metricRaw) { _, _ in recompute() }
        .sheet(item: $hotArea) { HeatAreaSheet(hot: $0).presentationDetents([.medium, .large]) }
        .task(id: "\(store.visits.count)-\(store.visits.first?.id ?? "")-\(filter?.rawValue ?? "all")") { recompute() }
        .onAppear {
            // Frame once; coming back from a place page keeps where you were.
            guard !framed else { return }
            framed = true
            position = .region(MKCoordinateRegion(center: store.city.center, span: .init(latitudeDelta: store.city.span * 1.6, longitudeDelta: store.city.span * 1.6)))
            let seen = Heat.seenPins
            let all = Set(store.visits.map(\.place.id))
            // The very first time it's all new, so nothing pulses; pins just drop in.
            fresh = seen.isEmpty ? [] : all.subtracting(seen)
            Heat.seenPins = seen.union(all)
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { filter = nil } label: { TagChip(text: "All", selected: filter == nil) }
                        ForEach(Experience.allCases) { e in
                            Button { filter = e } label: { TagChip(text: e.name, color: e.color, selected: filter == e) }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 8)
            .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            if let p = selected { card(p).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.spring(duration: 0.35), value: selected?.id)
        .animation(.easeInOut(duration: 0.4), value: heat)
        .navigationTitle(store.cities.count > 1 ? "Your spots" : store.city.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var map: some View {
        Map(position: $position) {
            ForEach(Array(placesVisited.enumerated()), id: \.element.id) { i, p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                    DropPin(delay: min(Double(i) * 0.025, 0.6), pulse: fresh.contains(p.id)) {
                        Pin(experience: p.experience)
                            .scaleEffect(selected?.id == p.id ? 1.5 : 1)
                            .opacity(heat ? 0.6 : 1)
                    }
                    .onTapGesture { focus(p) }
                }
                .annotationTitles(selected?.id == p.id ? .visible : .hidden)
            }
            if !heat {
                ForEach(wants) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                        Pin(experience: p.experience, hollow: true)
                            .scaleEffect(selected?.id == p.id ? 1.5 : 1)
                            .onTapGesture { focus(p) }
                    }
                    .annotationTitles(selected?.id == p.id ? .visible : .hidden)
                }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, heat ? .dark : scheme)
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
            .padding(.horizontal, 12).frame(height: 32)
            .background(Theme.card, in: Capsule())
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Fit every city")
    }

    /// Like Apple Maps: fly in to the pin you tapped and show what it is.
    private func focus(_ p: Place) {
        withAnimation(.smooth(duration: 0.8)) {
            selected = p
            position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: 1200))
        }
    }

    private func card(_ p: Place) -> some View {
        let last = store.visits.filter { $0.place.id == p.id }.max { $0.visitDate < $1.visitDate }
        return ZStack(alignment: .topTrailing) {
          ZoomLink(value: Route.place(p)) {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(p.subtitle).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let last {
                        HStack(spacing: 5) {
                            RatingMark(rating: last.rating, size: 15)
                            Text("\(last.rating.word) · \(last.date)").font(Typo.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("On your hit list").font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(.secondary)
            }
            .padding(12).padding(.trailing, 24)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
          }
          .buttonStyle(.plain)
          Button { withAnimation { selected = nil } } label: {
              Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(.secondary)
                  .frame(width: 26, height: 26).background(Theme.fill, in: Circle())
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
