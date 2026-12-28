import SwiftUI
import MapKit

// MARK: - Home, structured: your city at a glance, one pick for right now, then your spots as pictures.

/// The map with a scoreboard across the bottom: every spot you've logged, wherever it was, this month, and the
/// cities you've eaten in. The map is framed on one city but draws all your pins, so a spot in another country
/// is always there when you pinch out; the strip under it jumps the frame between your cities.
struct HomeHero: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var where_ = Whereabouts.shared
    @Environment(\.scenePhase) private var phase
    /// The status bar's height: the map runs up under it, the controls sit below it.
    var top: CGFloat
    @Binding var showSearch: Bool
    @Binding var showProfile: Bool
    /// The filter chips: they filter the pins on the map.
    @State private var kind: Experience? = nil
    /// Where each pin landed on the map, so a tap on one opens that spot (anywhere else opens the full map).
    @State private var spots: [String: CGPoint] = [:]
    @State private var camera: MapCameraPosition = .automatic
    /// Shorter on a small phone, so Log it and its neighbours clear the tab bar.
    static var height: CGFloat { min(560, max(360, UIScreen.main.bounds.height - 300)) }

    private func locate() async { await Whereabouts.shared.update(store: store) }

    private func kindChips(_ kinds: [Experience], spacing: CGFloat, inset: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Button { withAnimation(Weight.settle) { kind = nil } } label: {
                Chip(text: String(localized: "All \(store.spotCount)"), selected: kind == nil, overImagery: true, inset: inset)
            }
            .buttonStyle(.pressable)
            .accessibilityAddTraits(kind == nil ? .isSelected : [])
            if kinds.count > 1 {
                ForEach(kinds) { e in
                    Button { withAnimation(Weight.settle) { kind = kind == e ? nil : e } } label: {
                        Chip(text: e.name, selected: kind == e, overImagery: true, inset: inset)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(kind == e ? .isSelected : [])
                }
            }
        }
        .fixedSize()
    }

    var body: some View {
        let city = store.city
        let pins = store.allPins
        let best = store.bestRatings
        let visited = pins.visited.filter { kind == nil || $0.experience == kind }
        let wants = pins.wants.filter { kind == nil || $0.experience == kind }
        // The best few here show their photo: obsessed, in your ranking's order.
        let stars: [Place] = Array(Experience.allCases.flatMap { store.ranked($0) }
            .filter { best[$0.id] == .obsessed && ($0.cityKey == city.id || city.id.isEmpty) && (kind == nil || $0.experience == kind) }
            .prefix(3))
        let starIDs = Set(stars.map(\.id))
        let kinds = Experience.allCases.filter { e in pins.visited.contains { $0.experience == e } }
        // Framed on you when you're in this city; on the city when you're not. Every pin is drawn either way.
        let centre = where_.nearby == true ? (where_.here ?? city.center) : city.center
        // A few spots: the map frames exactly those, clear of the search bar, and re-frames as you add more.
        let few = (pins.visited + pins.wants).filter { $0.cityKey == city.id }
        let fitted = few.count <= 12 && !few.isEmpty
        GeometryReader { g in
        MapReader { proxy in
        ZStack(alignment: .top) {
            // The map opens the full map (with its heat mode).
            ZoomLink(value: Route.map) {
                Map(position: $camera) {
                    ForEach(wants) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .center) { EmberPin(experience: p.experience, hollow: true) }
                            .annotationTitles(.hidden)
                    }
                    ForEach(visited.filter { !starIDs.contains($0.id) }) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                            // A few spots: each says what it is. Once there are many, dots, or the map is all icons.
                            if fitted { Pin(experience: p.experience) } else { EmberPin(experience: p.experience, rating: best[p.id], breathe: visited.count <= 60) }
                        }
                        .annotationTitles(.hidden)
                    }
                    ForEach(stars) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .center) { PhotoBubble(place: p) }
                            .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .allowsHitTesting(false)
                .onMapCameraChange(frequency: .onEnd) { _ in place(few: few, visited: visited, wants: wants, stars: stars, proxy, g.size) }
                // The size is part of it: the first pass can come before there is one.
                .onChange(of: "\(fitted ? few.map(\.id).joined(separator: "|") : "\(city.id)|\(where_.nearby == true)")|\(Int(g.size.width))|\(Int(top))", initial: true) {
                    guard g.size.width > 0 else { return }
                    camera = fitted ? .rect(PinFrame.rect(few.map(\.coordinate), in: g.size, clear: PinFrame.home(g.size, top: top)))
                        : .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: centre.latitude - city.span * 0.12, longitude: centre.longitude),
                                                     span: .init(latitudeDelta: city.span * 1.25, longitudeDelta: city.span)))
                }
                // Night only: a little darkness under the status bar. By day the map runs clean to the top.
                .overlay(alignment: .top) {
                    LinearGradient(colors: [Ember.mapTop, .clear], startPoint: .top, endPoint: .bottom).frame(height: top + 90)
                        .allowsHitTesting(false)
                }
                .frame(height: Self.height)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 34, bottomTrailingRadius: 34, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your map")
            .accessibilityHint("Opens the full map")

            // The pins themselves: the map underneath takes no touches, so each spot gets its own.
            ForEach(stars + (visited + wants).filter { !starIDs.contains($0.id) }) { p in
                if let at = spots[p.id] {
                    ZoomLink(value: Route.place(p)) {
                        Color.clear.frame(width: 46, height: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([p.name, best[p.id]?.word].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityIdentifier("pin")
                    .position(at)
                }
            }

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    NavigationLink(value: Route.trips) { CityLabel(opens: true) }.buttonStyle(.pressable).accessibilityHint("Plan a trip")
                    Spacer(minLength: 0)
                    ProfileCircle(showProfile: $showProfile)
                }
                HStack(spacing: 10) {
                    Button { showSearch = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").scaledFont(16, .semibold, cap: 1.35)
                            Text("Search spots, areas, dishes").font(.system(.body)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Ember.ink2)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .glass(Capsule(), dark: false)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.impact(weight: .light), trigger: showSearch) { _, new in new }
                    .accessibilityLabel("Search and add")
                }
                // All of them in view if there's any way to: tighter first, and only then something to swipe.
                ViewThatFits(in: .horizontal) {
                    kindChips(kinds, spacing: 8, inset: 14)
                    kindChips(kinds, spacing: 5, inset: 10)
                    kindChips(kinds, spacing: 3, inset: 7)
                    ScrollView(.horizontal, showsIndicators: false) { kindChips(kinds, spacing: 8, inset: 14) }.scrollClipDisabled()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, top + 6)
            .padding(.horizontal, 14)

            // Not yet when it could only hand back one of the few you've just named.
            if !store.justStarted {
                TonightCard(glass: true)
                    .padding(.horizontal, 14)
                    .frame(height: Self.height, alignment: .bottom)
            }
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: kind) { place(few: few, visited: visited, wants: wants, stars: stars, proxy, g.size) }
        .onChange(of: visited.count + wants.count) { place(few: few, visited: visited, wants: wants, stars: stars, proxy, g.size) }
        }
        }
        .frame(height: Self.height)
        .task { await locate() }
        .onChange(of: phase) { _, p in if p == .active { Task { await locate() } } }
        .onChange(of: store.city.id) { kind = nil }
    }
}

extension HomeHero {
    private static let space = "homeHero"

    /// Finds the pins on screen. In a crowd, one that would sit under another's finger is left to the full map.
    private func place(few: [Place], visited: [Place], wants: [Place], stars: [Place], _ proxy: MapProxy, _ size: CGSize) {
        var out: [String: CGPoint] = [:]
        let crowded = visited.count + wants.count > 12
        let bounds = CGRect(origin: .zero, size: size)
        for p in stars + visited + wants where out[p.id] == nil {
            guard out.count < 40, let at = proxy.convert(p.coordinate, to: .named(Self.space)), bounds.contains(at) else { continue }
            if crowded, out.values.contains(where: { hypot($0.x - at.x, $0.y - at.y) < 44 }) { continue }
            out[p.id] = at
        }
        spots = out
    }
}

/// Frames a handful of spots so every one sits in a given part of the screen, clear of whatever lies over the map.
enum PinFrame {
    /// The part of Home's map with nothing over it.
    static func home(_ size: CGSize, top: CGFloat) -> CGRect {
        CGRect(x: 48, y: top + 236, width: max(80, size.width - 96), height: max(80, HomeHero.height - top - 236 - 56))
    }

    static func rect(_ spots: [CLLocationCoordinate2D], in size: CGSize, clear: CGRect) -> MKMapRect {
        guard let first = spots.first, size.width > 0, size.height > 0 else { return .world }
        let box = spots.map { MKMapRect(origin: MKMapPoint($0), size: MKMapSize(width: 0, height: 0)) }.reduce(MKMapRect.null) { $0.union($1) }
        // Never closer than a neighbourhood: one spot alone still shows where it is.
        let closest = 2_400 * MKMapPointsPerMeterAtLatitude(first.latitude) / clear.width
        let scale = max(box.width / clear.width, box.height / clear.height, closest)
        return MKMapRect(x: box.midX - clear.midX * scale, y: box.midY - clear.midY * scale, width: size.width * scale, height: size.height * scale)
    }
}

/// Your photo or initial in a glass circle; opens Profile.
struct ProfileCircle: View {
    @EnvironmentObject var session: Session
    @Binding var showProfile: Bool
    var body: some View {
        Button { showProfile = true } label: {
            Group {
                if let u = session.user, u.avatarVersion != nil {
                    Avatar(friend: Friend(id: u.id, name: u.displayName ?? "", avatarVersion: u.avatarVersion), size: 40)
                        .padding(2)
                } else {
                    Group {
                        if let n = session.user?.displayName?.first { Text(String(n).uppercased()) } else { Image(systemName: "person.fill") }
                    }
                    .scaledFont(17, .semibold, cap: 1.2)
                    .foregroundStyle(Ember.ink)
                }
            }
            .frame(width: 44, height: 44)
            .glass(Circle(), dark: false)
            .contentShape(Circle())
        }
        .buttonStyle(.circle)
        .accessibilityLabel("Profile")
    }
}

private struct HeroText: View {
    let value: String, label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(Typo.display(26)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HeroStat: View {
    let value: Double, label: String
    var percent = false
    var body: some View {
        VStack(spacing: 2) {
            Text(percent ? value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : (value < 10 ? 1 : 0)))) + "%" : Int(value).formatted())
                .font(Typo.display(26)).foregroundStyle(Theme.ink).contentTransition(.numericText())
            Text(label).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Whether a place is open now, opens later today, or is done for the day. Unknown when OpenStreetMap has no hours.
enum OpenToday: Equatable, Sendable { case open, unknown, opensAt(Int), shut }

/// Where "right now" is: you, when Home is showing the city you're in, else the city you're browsing.
@MainActor
enum CityClock {
    private static var zones: [String: TimeZone] = [:]

    /// You, if you're in or near the city; otherwise its centre (picks near you are no use for a city you're browsing).
    static func focus(_ c: City, ask: Bool = false) async -> CLLocationCoordinate2D {
        guard !c.id.isEmpty else { return await Here.shared.coordinate(ask: ask) ?? c.center }
        if let me = await Here.shared.coordinate(ask: ask),
           CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: c.lat, longitude: c.lng)) < 60_000 {
            return me
        }
        return c.center
    }

    /// The city's own time zone, looked up once (your phone's zone when you're there or it can't be found).
    static func zone(_ c: City) async -> TimeZone {
        guard !c.id.isEmpty else { return .current }
        if let z = zones[c.id] { return z }
        if let me = Here.shared.last,
           CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: c.lat, longitude: c.lng)) < 60_000 {
            zones[c.id] = .current
            return .current
        }
        let z = (try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.lat, longitude: c.lng)).first?.timeZone) ?? nil
        zones[c.id] = z ?? .current
        return z ?? .current
    }
}

/// What suits right now: which kinds of place fit the hour, whether a place is open, and a line that matches the pick.
/// A café line never goes on a restaurant: the line follows the place, not just the clock.
@MainActor
enum RightNow {
    enum Slot { case morning, lunch, afternoon, evening, late }

    /// The time zone of the city Home is showing: browse London from Singapore and "right now" means London's now.
    nonisolated(unsafe) static var zone: TimeZone = .current
    nonisolated static var calendar: Calendar { var c = Calendar.current; c.timeZone = zone; return c }
    static var hour: Int { calendar.component(.hour, from: .now) }

    /// The meal or drink it's time for in the city Home shows, or nil between them, when the pick stays tucked away.
    static func window(_ now: Date = .now) -> String? {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        switch m {
        case 420..<630: return String(localized: "Breakfast")
        case 690..<870: return String(localized: "Lunch")
        case 1080..<1290: return String(localized: "Dinner")
        case 1020..<1410: return String(localized: "Drinks")
        default: return nil
        }
    }

    static func slot(_ h: Int) -> Slot {
        switch h {
        case 5..<11: .morning
        case 11..<15: .lunch
        case 15..<18: .afternoon
        case 18..<23: .evening
        default: .late
        }
    }

    /// Kinds of place that suit the hour, best first. Cafés only 6 am to 6 pm, bars only 5 pm to 3 am.
    static func order(_ h: Int) -> [Experience] {
        switch slot(h) {
        case .morning: h >= 6 ? [.coffee, .restaurant] : [.restaurant]
        case .lunch: [.restaurant, .coffee]
        case .afternoon: h >= 17 ? [.coffee, .bar, .restaurant] : [.coffee, .restaurant]
        case .evening: [.restaurant, .bar]
        case .late: h < 3 ? [.bar, .restaurant] : [.restaurant]
        }
    }

    /// From OpenStreetMap hours we already have on the phone; unknown when there aren't any.
    static func today(_ p: Place, now: Date = .now) -> OpenToday {
        // Closed for good is shut every day: every pick that skips shut places skips it too.
        if ClosedPlaces.shared.isClosed(p) { return .shut }
        guard let raw = PlaceInfoStore.shared.cached(p)?.hours, let oh = OpeningHours(raw) else { return .unknown }
        return oh.today(now: now)
    }

    /// Lower is better. Nil when it doesn't suit the hour or it's closed for the rest of today.
    /// The right kind of place always wins (steps of 20); open now, then unknown, then opening later (steps of 3).
    static func rank(_ p: Place, hour h: Int) -> Int? {
        guard let kind = order(h).firstIndex(of: p.experience) else { return nil }
        switch today(p) {
        case .shut: return nil
        case .open: return kind * 20
        case .unknown: return kind * 20 + 3
        case .opensAt: return kind * 20 + 6
        }
    }

    static func line(for p: Place, hour h: Int, weather w: WeatherNow?) -> String {
        let t = today(p)
        if case .opensAt(let m) = t {
            let at = OpeningHours.clock(m)
            switch p.experience {
            case .coffee: return String(localized: "Opens at \(at). Café run, sorted.")
            case .bar: return String(localized: "Opens at \(at). First round, sorted.")
            case .restaurant: return m < 15 * 60 ? String(localized: "Opens at \(at). Lunch, sorted.") : String(localized: "Opens at \(at). Dinner, sorted.")
            }
        }
        if w?.raining == true { return String(localized: "Raining out. Stay dry somewhere good.") }
        if w?.cold == true, p.experience != .bar { return String(localized: "Cold out. Something warm, then.") }
        switch (slot(h), p.experience) {
        case (.morning, .coffee): return String(localized: "Good morning. Café first.")
        case (.morning, .restaurant): return t == .open ? String(localized: "Morning. Breakfast's on.") : String(localized: "Lunch plans, sorted early.")
        case (.lunch, .coffee): return String(localized: "Café after lunch?")
        case (.lunch, _): return String(localized: "Lunch plans?")
        case (.afternoon, .coffee): return String(localized: "Afternoon slump? Fix it.")
        case (.afternoon, .bar): return String(localized: "Early drinks? Go on.")
        case (.afternoon, _): return String(localized: "Dinner, sorted early.")
        case (.evening, .bar): return String(localized: "One drink. Maybe two.")
        case (.evening, .restaurant): return String(localized: "Where's dinner tonight?")
        case (.late, .bar): return String(localized: "Still up? So are they.")
        case (.late, .restaurant): return t == .open ? String(localized: "Still open. Late bite?") : String(localized: "Tomorrow's lunch, sorted.")
        case (_, .coffee): return String(localized: "Tomorrow's café run, sorted.")
        case (_, .bar): return String(localized: "Tonight, sorted early.")
        }
    }
}

extension OpeningHours {
    /// Open now, opening later today, or done for the day, on the clock of the city Home is showing.
    func today(now: Date = .now) -> OpenToday {
        if everyDay24 { return .open }
        let c = RightNow.calendar.dateComponents([.hour, .minute, .weekday], from: now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let d = ((c.weekday ?? 2) + 5) % 7
        if week[d].contains(where: { $0.contains(m) && m < $0.upperBound }) { return .open }
        if week[(d + 6) % 7].contains(where: { $0.upperBound > 1440 && m < $0.upperBound - 1440 }) { return .open }
        if let next = week[d].map(\.lowerBound).filter({ $0 > m }).min() { return .opensAt(next) }
        return .shut
    }
}

/// One pick for right now, as a big picture. The pick suits the hour (a café in the morning, not a dumpling house),
/// skips anywhere closed for the rest of the day, and its line matches what it is.
struct TonightCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var weather = WeatherPicks.shared
    @Environment(\.colorScheme) private var scheme

    private struct Shown: Equatable { let place: Place; let line: String }
    @State private var shown: Shown?
    /// A fresh place from the shuffle button: somewhere new for right now, picked by the server against your taste.
    @State private var swapped: Shown?
    @State private var shuffling = false
    @State private var swaps = 0
    @State private var stuck = 0
    /// Everything the shuffle has shown this session, so each tap brings somewhere new.
    private static var seen = Set<String>()
    private static let size = CGSize(width: 720, height: 460)
    private var hour: Int { RightNow.hour }

    /// Worked out once per city, hour and visit count in choose(), not on every render.
    @State private var pool: [Place] = []
    /// Set when the shuffle has run out of new places nearby.
    @State private var outOfIdeas = false
    /// The first pick has been worked out, so an empty card means there's really nothing, not "still looking".
    @State private var chosen = false

    /// Your hit list here, then your favourites here, with the weather's own pick at the front.
    private func makePool() -> [Place] {
        var out: [Place] = []
        if let p = weather.pick(store: store)?.0 { out.append(p) }
        for p in store.cityWants.prefix(6) where !out.contains(p) { out.append(p) }
        for e in Experience.allCases { for p in store.ranked(e).prefix(2) where p.cityKey == store.city.id && !out.contains(p) { out.append(p) } }
        return out
    }

    /// Everything that suits right now, best first. A real photo can lift a place above one we only have a street view
    /// or map of, but never above a better kind of place for the hour.
    private func ranked(photos: Bool) -> [Place] {
        let h = hour
        return pool.enumerated().compactMap { i, p -> (Place, Int, Int)? in
            guard var r = RightNow.rank(p, hour: h) else { return nil }
            if photos {
                switch PlaceImages.shared.source(p, size: Self.size) {
                case .google?, .website?, .wikimedia?: break
                case .street?: r += 2
                default: r += 4
                }
            }
            return (p, r, i)
        }
        .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
        .map { $0.0 }
    }

    /// The weather's line when the weather picked it and it's open, otherwise a line for this kind of place at this hour.
    private func line(for p: Place) -> String {
        if let w = weather.pick(store: store), w.0 == p, [OpenToday.open, .unknown].contains(RightNow.today(p)) { return w.1 }
        return RightNow.line(for: p, hour: hour, weather: weather.now)
    }

    private var pick: (Place, String)? {
        if let swapped { return (swapped.place, swapped.line) }
        let fits = ranked(photos: false)
        if let shown, fits.contains(shown.place) { return (shown.place, shown.line) }
        return fits.first.map { ($0, line(for: $0)) }
    }

    /// Check opening hours for the front-runners (OpenStreetMap, cached for two weeks) while their pictures load,
    /// then settle on the best: right kind of place first, open second, photo third.
    private func choose() async {
        defer { chosen = true }
        pool = makePool()
        let front = ranked(photos: false)
        async let hours: Void = warmHours(Array(front.prefix(4)))
        async let pictures: Void = warmPictures(Array(front.prefix(6)))
        _ = await (hours, pictures)
        // Hours may have knocked a few out; make sure the new front-runners have their pictures too.
        await warmPictures(ranked(photos: false).prefix(3).filter { PlaceImages.shared.source($0, size: Self.size) == nil })
        guard let best = ranked(photos: true).first else { shown = nil; return }
        shown = Shown(place: best, line: line(for: best))
    }

    /// Somewhere new that suits the hour (coffee in the morning, dinner or a bar at night), open now, never one already shown.
    private func shuffle() async {
        guard !shuffling else { return }
        shuffling = true
        defer { shuffling = false }
        if let p = pick?.0 { Self.seen.insert(p.id) }
        let c = await CityClock.focus(store.city)
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        await TalkedAbout.shared.load(city: store.city, store: store)
        // Mostly the best kind for the hour, now and then the runner-up (a bar at 7 pm, not only dinner).
        let kinds = RightNow.order(hour)
        let kind = kinds.count > 1 && Int.random(in: 0..<3) == 0 ? kinds[1] : kinds.first
        // Now and then an old favourite that suits right now; otherwise somewhere new, ranked against your taste.
        var found: Surprise.Pick?
        if Int.random(in: 0..<3) == 0 {
            found = await Surprise.pick(near: here, store: store, filter: kind, radius: 4000, favourite: true, alsoSkip: Self.seen)
        }
        if found == nil {
            found = await Surprise.pick(near: here, store: store, filter: kind, radius: 3000, skipHitList: Int.random(in: 0..<2) == 0, alsoSkip: Self.seen)
        }
        guard let found else {
            // Shown everything nearby: say so, and start the round again next tap.
            stuck += 1
            Self.seen.removeAll()
            withAnimation(Weight.settle) { outOfIdeas = true }
            return
        }
        outOfIdeas = false
        Self.seen.insert(found.place.id)
        _ = await PlaceImages.shared.image(for: found.place, size: Self.size)
        swapped = Shown(place: found.place, line: found.reason)
        swaps += 1
    }

    /// Everything on your list is shut: say so, name the next one to open, and offer somewhere that is.
    private var closedCard: some View {
        let next = pool.compactMap { p -> (Place, Int)? in
            if case .opensAt(let m) = RightNow.today(p) { return (p, m) } else { return nil }
        }.min { $0.1 < $1.1 }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Right now").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
            Text(next == nil ? "Nothing on your list fits right now" : "Nothing on your list is open right now").font(Typo.headline)
            if let next {
                Text("\(next.0.name) opens at \(OpeningHours.clock(next.1))").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            Button { Task { await shuffle() } } label: {
                HStack(spacing: 6) {
                    if shuffling { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.triangle.2.circlepath") }
                    Text("Find somewhere open")
                }
                .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 16).frame(minHeight: 44).emberFill(Capsule())
            }
            .buttonStyle(.pressable).disabled(shuffling)
            if outOfIdeas {
                Text("Couldn't find anywhere open nearby.").font(Typo.caption).foregroundStyle(Ember.ink2)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    private func warmHours(_ ps: [Place]) async {
        for p in ps where PlaceInfoStore.shared.cached(p) == nil { _ = await PlaceInfoStore.shared.info(for: p) }
    }

    private func warmPictures(_ ps: [Place]) async {
        for p in ps { _ = await PlaceImages.shared.image(for: p, size: Self.size) }
    }

    /// Ember: the compact glass card that floats at the foot of Home's map.
    var glass = false

    /// Tonight's pick on glass: photo, a flame kicker, the name, the line, and an ember arrow.
    @ViewBuilder private var compact: some View {
        if let pick {
            let place = pick.0, line = pick.1
            ZoomLink(value: Route.place(place)) {
                HStack(spacing: 14) {
                    PlaceThumb(place: place, size: CGSize(width: 200, height: 200), corner: 18)
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Label(swapped?.place == place ? "Something new" : (RightNow.hour >= 17 || RightNow.hour < 3 ? "Tonight's pick" : "Today's pick"), systemImage: "flame.fill")
                            .scaledFont(13, .semibold, cap: 1.8).foregroundStyle(Ember.kicker)
                            .labelStyle(TightLabel())
                        Text(place.name).font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                        Text(line).scaledFont(13.5, cap: 1.8).foregroundStyle(Ember.ink2).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    IconCircleLabel(icon: "arrow.right", size: 48, ember: true)
                }
                .padding(12)
                .glass(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            }
            .buttonStyle(.pressable)
            .id(place.id)
            .transition(.opacity)
            .contextMenu {
                Button { Task { await shuffle() } } label: { Label("Show somewhere else", systemImage: "arrow.triangle.2.circlepath") }
            }
            .overlay(alignment: .bottomTrailing) {
                if let w = weather.now, let legal = w.legal {
                    // Apple requires its Weather mark and a link to the data sources wherever WeatherKit data shows.
                    Link(destination: legal) {
                        AsyncImage(url: w.markDark) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").scaledFont(10, cap: 1.5) }
                            .frame(height: 9)
                    }
                    .foregroundStyle(Ember.ink3).padding(.trailing, 22).padding(.bottom, 6)
                }
            }
        }
    }

    var body: some View {
        Group {
            if glass { compact } else { full }
        }
        .task(id: "\(store.city.id)|\(hour)|\(store.visits.count)|\(store.wantToGo.count)") {
            RightNow.zone = await CityClock.zone(store.city)
            await weather.refresh(city: store.city)
            await choose()
        }
        .animation(Weight.settle, value: shown)
        .onChange(of: store.city.id) { swapped = nil }
        .animation(Weight.settle, value: swapped)
        .sensoryFeedback(.impact(weight: .light), trigger: swaps)
        .sensoryFeedback(.warning, trigger: stuck)
    }

    private var full: some View {
        VStack(spacing: 0) {
            if let pick {
                let place = pick.0, line = pick.1
                ZoomLink(value: Route.place(place)) {
                    ZStack(alignment: .bottomLeading) {
                        if PlaceImages.shared.source(place, size: Self.size) == .map {
                            // No real photo anywhere: a branded card beats a pale map.
                            PlaceholderScene(kind: place.experience)
                        } else {
                            Color.clear.overlay(PlaceThumb(place: place, size: Self.size, corner: 0, hero: true))
                        }
                        // A solid scrim from the middle down, so the name reads even over a logo or a busy photo.
                        LinearGradient(stops: [.init(color: .black.opacity(0.05), location: 0), .init(color: .black.opacity(0.25), location: 0.4),
                                               .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line).font(Typo.secondary.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                            Text(place.name).font(Typo.display(28)).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.8)
                            Text(swapped?.place == place && !store.visited(place) ? "New to you · \(place.area.ifEmpty(place.city))" : store.visited(place) ? "One of your favourites · \(place.area.ifEmpty(place.city))" : "On your hit list · \(place.area.ifEmpty(place.city))")
                                .font(Typo.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                        .padding(18)
                    }
                    .frame(height: 230)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 6) {
                            if let w = weather.now {
                                Image(systemName: w.symbol).symbolRenderingMode(.multicolor)
                                Text("\(w.temp)\(w.unit)")
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("Right now")
                        }
                        .scaledFont(14, .semibold).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .glass(Capsule(), shadow: false)
                        .padding(14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                }
                .buttonStyle(.pressable)
                .id(place.id)
                .transition(.opacity)
                .overlay(alignment: .topTrailing) {
                    Button { Task { await shuffle() } } label: {
                        Group {
                            if shuffling { ProgressView().controlSize(.small) }
                            else { Image(systemName: "arrow.triangle.2.circlepath").scaledFont(15, .semibold, cap: 1.35) }
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 34)
                        .glass(Capsule(), shadow: false)
                        .padding(8).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .disabled(shuffling)
                    .accessibilityLabel("Shuffle: show somewhere else")
                    .padding(6)
                }
                if outOfIdeas {
                    Text("That's everywhere new nearby for now. Tap again to go round once more.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        .transition(.opacity)
                }
                if let w = weather.now, let legal = w.legal {
                    // Apple requires its Weather mark and a link to the data sources wherever WeatherKit data shows.
                    Link(destination: legal) {
                        AsyncImage(url: scheme == .dark ? w.markDark : w.markLight) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").font(Typo.caption) }
                            .frame(height: 11)
                    }
                    .foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
                }
            } else if !pool.isEmpty {
                closedCard
            } else if chosen {
                // Nothing of yours suits the hour here: offer somewhere new instead of showing nothing.
                Button { Task { await shuffle() } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(.white)
                            .frame(width: 38, height: 38).emberFill(Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Find somewhere for right now").font(Typo.headline).foregroundStyle(Theme.ink)
                            Text(outOfIdeas ? "That's everywhere new nearby for now." : "Open now, near you, picked for your taste")
                                .font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if shuffling { ProgressView().controlSize(.small) }
                        else { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3) }
                    }
                    .padding(12)
                    .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
                .buttonStyle(.pressable)
                .disabled(shuffling)
            }
        }
    }
}

/// A label with its icon close to its text.
struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.scaledFont(11, cap: 1.35); configuration.title }
    }
}

/// Recent visits as tall picture cards you swipe through, not a list of rows.
struct LatelyCarousel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array((store.cityVisits.isEmpty ? store.visits : store.cityVisits).prefix(12).enumerated()), id: \.element.id) { i, v in
                    // A visit in another city says so on the card, so Lately reads right when you travel.
                    ZoomLink(value: Route.place(v.place)) {
                        LatelyTile(visit: v, elsewhere: v.place.cityKey == store.city.id || v.place.cityKey == "Elsewhere" ? nil : store.city(for: v.place).name)
                    }
                        .buttonStyle(.pressable)
                        .staggerIn(i)
                }
            }
            .padding(.horizontal, Theme.margin)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }
}

struct PosterCard: View {
    let visit: Visit
    /// The city, when it isn't the one Home is showing.
    var elsewhere: String? = nil
    /// What's worth remembering: what you had, who with, then when. Never a generic tagline.
    private var subline: String {
        var bits: [String] = []
        if let elsewhere { bits.append(elsewhere) }
        if let o = OrderText.summary(visit.orderItems.isEmpty ? nil : OrderItem.text(visit.orderItems), show: 1), !o.isEmpty { bits.append(o.count > 22 ? String(o.prefix(21)) + "…" : o) }
        else if !visit.with.isEmpty { bits.append(String(localized: "With \(visit.with.first?.components(separatedBy: " ").first ?? "")") + (visit.with.count > 1 ? " +\(visit.with.count - 1)" : "")) }
        else if let c = visit.place.realCuisine { bits.append(loc(c)) }
        bits.append(visit.visitDate.formatted(.dateTime.day().month(.abbreviated)))
        return bits.joined(separator: " · ")
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay(VisitPhoto(visit: visit, corner: 0, poster: true)).frame(width: 168, height: 220).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(visit.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.75)
                Text(subline).font(Typo.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 18)
        }
        .frame(width: 168, height: 220)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // a fixed photo tile: the name still fits at the largest sizes
        .overlay(alignment: .topLeading) {
            HStack(spacing: 5) {
                RatingMark(rating: visit.rating, size: 15)
                Text(visit.rating.word).font(.system(.caption, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .glass(Capsule(), shadow: false)
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }
}

/// Your top three, per kind of spot.
struct BestOfCard: View {
    @EnvironmentObject var store: Store
    /// nil is Overall: restaurants, coffee and bars in one list.
    @State private var kind: Experience? = nil
    private func here(_ e: Experience) -> [Place] { store.ranked(e).filter { $0.cityKey == store.city.id || store.city.id.isEmpty } }
    /// Everything in one list: the best verdict first, and within a verdict each list's own order (your rankings).
    private func overall(_ kinds: [Experience]) -> [Place] {
        var best: [String: Int] = [:]
        for v in store.visits { best[Outlet.key(v.place)] = max(best[Outlet.key(v.place)] ?? 0, v.rating.rawValue) }
        let all = kinds.flatMap { e in here(e).enumerated().map { (place: $0.element, pos: $0.offset) } }
        return all.sorted {
            let a = best[Outlet.key($0.place)] ?? 0, b = best[Outlet.key($1.place)] ?? 0
            if a != b { return a > b }
            if $0.pos != $1.pos { return $0.pos < $1.pos }
            return $0.place.name < $1.place.name
        }.map(\.place)
    }
    var body: some View {
        let kinds = Experience.allCases.filter { !here($0).isEmpty }
        if !kinds.isEmpty {
            let current: Experience? = kinds.count == 1 ? kinds[0] : kind.flatMap { kinds.contains($0) ? $0 : nil }
            let top = current.map { Array(here($0).prefix(3)) } ?? Array(overall(kinds).prefix(3))
            let best = store.bestRatings
            let caption: (Place) -> String = { p in [loc(p.experience.single), p.area, best[p.id]?.word].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    EmberTitle(title: store.city.id.isEmpty ? String(localized: "Your best") : String(localized: "Your best in \(store.city.name)"))
                    Spacer(minLength: 8)
                    if store.spotCount > top.count {
                        // Every spot, not just the top three: the full list, sortable and searchable.
                        NavigationLink(value: Route.ranking(current)) {
                            HStack(spacing: 3) { Text("Full ranking"); Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35) }
                        }
                        .buttonStyle(.textLink)
                    }
                }
                .padding(.horizontal, Theme.margin)
                if kinds.count > 1 {
                    // Scrolls sideways on a small phone or with large text, rather than squashing the pills.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { withAnimation(Weight.settle) { kind = nil } } label: { Chip(text: String(localized: "Overall"), selected: current == nil) }
                                .buttonStyle(.pressable)
                                .accessibilityAddTraits(current == nil ? .isSelected : [])
                            ForEach(kinds) { e in
                                Button { withAnimation(Weight.settle) { kind = e } } label: { Chip(text: e.name, selected: e == current) }
                                    .buttonStyle(.pressable)
                                    .accessibilityAddTraits(e == current ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, Theme.margin)
                    }
                    .scrollClipDisabled()
                }
                if let first = top.first {
                    // Number one: its photo as a card with clean edges, a giant hot "1", and the name on the shade.
                    ZoomLink(value: Route.place(first)) {
                        ZStack(alignment: .bottomLeading) {
                            Color.clear.overlay(PlaceThumb(place: first, size: CGSize(width: 780, height: 600), corner: 0, hero: true))
                            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.45), location: 0.65),
                                                   .init(color: .black.opacity(0.8), location: 1)], startPoint: .top, endPoint: .bottom)
                            HStack(alignment: .bottom, spacing: 10) {
                                Text("1").font(Typo.display(96)).tracking(-3).hotText().accessibilityLabel("Number 1")
                                    .padding(.bottom, -14)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(first.name).font(Typo.display(34)).tracking(-1.1).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                                    Text(caption(first)).scaledFont(13.5, cap: 1.5).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                                }
                                .padding(.bottom, 6)
                            }
                            .padding(.horizontal, 20).padding(.bottom, 14)
                        }
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                        .padding(.horizontal, Theme.margin)
                    }
                    .buttonStyle(.pressable)
                }
                VStack(spacing: 0) {
                    ForEach(Array(top.dropFirst().enumerated()), id: \.element.id) { i, p in
                        ZoomLink(value: Route.place(p)) {
                            HStack(spacing: 16) {
                                Text("\(i + 2)").accessibilityLabel("Number \(i + 2)").font(Typo.display(40)).tracking(-1.2).foregroundStyle(Ember.ink.opacity(0.3)).lineLimit(1).fixedSize().frame(minWidth: 30)
                                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(Typo.display(21)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                                    Text(caption(p)).scaledFont(13.5, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.row)
                    }
                }
                .padding(.horizontal, Theme.margin)
                // Every spot you've been to, everywhere: one tap, always here.
                ZoomLink(value: Route.spots) {
                    HStack(spacing: 6) {
                        Text("All \(store.spotCount) of your spots")
                        Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.35)
                    }
                }
                .buttonStyle(.glass)
                .padding(.horizontal, Theme.margin)
            }
        }
    }
}

/// Home: deciding where to go, as a section of its own. A Showdown with friends, and Surprise me
/// once you've logged enough for us to know your taste.
struct DecideSection: View {
    @EnvironmentObject var sd: Showdown
    @EnvironmentObject var store: Store
    var onSurprise: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: String(localized: "Can't decide?"))
            ShowdownCard { sd.open() }.zoomTile("showdown", corner: 22)
        }
    }
}

/// The Showdown, as a proper card: what it is in one line, and one button.
struct ShowdownCard: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            // Title and flag share the top line, so the line under them gets the card's full width.
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center) {
                    Text("Showdown").font(Typo.display(24)).foregroundStyle(.white)
                    Spacer(minLength: 8)
                    Image(systemName: "flag.checkered").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(.white.opacity(0.9))
                        .frame(width: 40, height: 40).background(.white.opacity(0.14), in: Circle())
                }
                Text("Swap codes with friends, wherever they are. Everyone swipes. One spot wins.")
                    .font(Typo.secondary).foregroundStyle(.white.opacity(0.88))
                    .lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Start one")
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.green)
                    .padding(.horizontal, 16).frame(minHeight: 36)
                    .background(.white, in: Capsule())
                    .padding(.top, 6)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.green, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Start a Showdown")
    }
}
