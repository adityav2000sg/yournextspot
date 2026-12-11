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
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    /// The status bar's height: the map runs up under it, the controls sit below it.
    var top: CGFloat
    @Binding var showSearch: Bool
    @Binding var showProfile: Bool
    @State private var flying = false
    @State private var flight = 0
    /// The filter chips: they filter the pins on the map.
    @State private var kind: Experience? = nil
    /// When the globe last played. Coming back to Home plays it again, but not on every quick hop to a spot and back.
    private static var lastFlight = Date.distantPast
    static let height: CGFloat = 560

    private func flyIfDue(force: Bool = false) {
        guard !still, !AppConfig.demo else { return }
        guard force || Date.now.timeIntervalSince(Self.lastFlight) > 30 else { return }
        Self.lastFlight = .now
        flight += 1
        flying = true
    }

    private func locate() async { await Whereabouts.shared.update(store: store) }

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
        ZStack(alignment: .top) {
            // The map opens the full map (with its heat mode).
            ZoomLink(value: Route.map) {
                Map(initialPosition: .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: centre.latitude - city.span * 0.12, longitude: centre.longitude),
                                                                span: .init(latitudeDelta: city.span * 1.25, longitudeDelta: city.span)))) {
                    ForEach(wants) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .center) { EmberPin(experience: p.experience, hollow: true) }
                            .annotationTitles(.hidden)
                    }
                    ForEach(visited.filter { !starIDs.contains($0.id) }) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                            EmberPin(experience: p.experience, rating: best[p.id], breathe: visited.count <= 60)
                        }
                        .annotationTitles(.hidden)
                    }
                    ForEach(stars) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { PhotoBubble(place: p) }
                            .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .allowsHitTesting(false)
                .id("\(city.id)|\(where_.nearby == true)")
                // The world turns to your city and dives in, then fades to your map with its pins.
                .overlay {
                    if flying {
                        GlobeFlight(target: city.center, span: city.span) {
                            withAnimation(.easeOut(duration: 0.7)) { flying = false }
                        }
                        .id(flight)
                        .transition(.opacity)
                    }
                }
                // Darker under the status bar at night (a cream veil by day), fading into the ground at the bottom.
                .overlay {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Ember.mapTop, .clear], startPoint: .top, endPoint: .bottom).frame(height: top + 120)
                        Spacer()
                        // A short fade, so the map runs on behind Tonight's pick and right down to the round actions.
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Theme.ground.opacity(0.7), location: 0.6),
                                               .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 96)
                    }
                    .allowsHitTesting(false)
                }
                .frame(height: Self.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your map")
            .accessibilityHint("Opens the full map")

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Button { showSearch = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold))
                            Text("Search spots, areas, dishes").font(.system(.body)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Ember.ink2)
                        .padding(.horizontal, 16).frame(height: 44)
                        .glass(Capsule(), dark: false)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.impact(weight: .light), trigger: showSearch) { _, new in new }
                    .accessibilityLabel("Search and add")
                    ProfileCircle(showProfile: $showProfile)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { withAnimation(.snappy) { kind = nil } } label: {
                            Chip(text: "All \(store.spotCount)", selected: kind == nil, overImagery: true)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(kind == nil ? .isSelected : [])
                        if kinds.count > 1 {
                            ForEach(kinds) { e in
                                Button { withAnimation(.snappy) { kind = kind == e ? nil : e } } label: {
                                    Chip(text: e.name, selected: kind == e, overImagery: true)
                                }
                                .buttonStyle(.pressable)
                                .accessibilityAddTraits(kind == e ? .isSelected : [])
                            }
                        }
                    }
                }
                .scrollClipDisabled()
            }
            .padding(.top, top + 6)
            .padding(.horizontal, 14)

            TonightCard(glass: true)
                .padding(.horizontal, 14)
                .frame(height: Self.height, alignment: .bottom)
        }
        .frame(height: Self.height)
        .task { await locate() }
        .onAppear { flyIfDue() }
        .onDisappear { flying = false }   // a flight cut short never leaves the globe stuck over the map
        .onChange(of: phase) { _, p in if p == .active { flyIfDue(); Task { await locate() } } }
        .onChange(of: store.city.id) { kind = nil; flyIfDue() }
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
                    .font(.system(size: 17, weight: .semibold))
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

/// The satellite globe, turning towards a city and diving down to the same view as the Home map underneath.
/// It ends exactly where that map sits, so the fade between them doesn't jump.
private struct GlobeFlight: View {
    let target: CLLocationCoordinate2D
    let span: Double
    var landed: () -> Void
    @State private var camera: MapCameraPosition

    init(target: CLLocationCoordinate2D, span: Double, landed: @escaping () -> Void) {
        self.target = target
        self.span = span
        self.landed = landed
        // Start with the world turned a little away, so it visibly rotates towards you.
        let start = CLLocationCoordinate2D(latitude: max(-50, min(50, target.latitude * 0.5 + 8)), longitude: target.longitude - 75)
        _camera = State(initialValue: .camera(MapCamera(centerCoordinate: start, distance: 26_000_000)))
    }

    var body: some View {
        Map(position: $camera, interactionModes: [])
            .mapStyle(.imagery(elevation: .realistic))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            .task {
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.easeInOut(duration: 1.8)) {
                    camera = .camera(MapCamera(centerCoordinate: target, distance: 17_000_000))
                }
                try? await Task.sleep(for: .seconds(1.85))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 2.4)) {
                    camera = .region(MKCoordinateRegion(center: target, span: .init(latitudeDelta: span, longitudeDelta: span)))
                }
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled else { return }
                landed()
            }
    }
}

private struct HeroText: View {
    let value: String, label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(Typo.display(26)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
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
            Text(label).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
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
    static func focus(_ c: City) async -> CLLocationCoordinate2D {
        guard !c.id.isEmpty else { return await Here.shared.coordinate() ?? c.center }
        if let me = await Here.shared.coordinate(),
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
        case 420..<630: return "Breakfast"
        case 690..<870: return "Lunch"
        case 1080..<1290: return "Dinner"
        case 1020..<1410: return "Drinks"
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
            case .coffee: return "Opens at \(at). Café run, sorted."
            case .bar: return "Opens at \(at). First round, sorted."
            case .restaurant: return m < 15 * 60 ? "Opens at \(at). Lunch, sorted." : "Opens at \(at). Dinner, sorted."
            }
        }
        if w?.raining == true { return "Raining out. Stay dry somewhere good." }
        if w?.cold == true, p.experience != .bar { return "Cold out. Something warm, then." }
        switch (slot(h), p.experience) {
        case (.morning, .coffee): return "Good morning. Café first."
        case (.morning, .restaurant): return t == .open ? "Morning. Breakfast's on." : "Lunch plans, sorted early."
        case (.lunch, .coffee): return "Café after lunch?"
        case (.lunch, _): return "Lunch plans?"
        case (.afternoon, .coffee): return "Afternoon slump? Fix it."
        case (.afternoon, .bar): return "Early drinks? Go on."
        case (.afternoon, _): return "Dinner, sorted early."
        case (.evening, .bar): return "One drink. Maybe two."
        case (.evening, .restaurant): return "Where's dinner tonight?"
        case (.late, .bar): return "Still up? So are they."
        case (.late, .restaurant): return t == .open ? "Still open. Late bite?" : "Tomorrow's lunch, sorted."
        case (_, .coffee): return "Tomorrow's café run, sorted."
        case (_, .bar): return "Tonight, sorted early."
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
            withAnimation(.snappy) { outOfIdeas = true }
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
            Text("Right now").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.secondary)
            Text(next == nil ? "Nothing on your list fits right now" : "Nothing on your list is open right now").font(Typo.headline)
            if let next {
                Text("\(next.0.name) opens at \(OpeningHours.clock(next.1))").font(Typo.secondary).foregroundStyle(.secondary)
            }
            Button { Task { await shuffle() } } label: {
                HStack(spacing: 6) {
                    if shuffling { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.triangle.2.circlepath") }
                    Text("Find somewhere open")
                }
                .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 16).frame(height: 44).emberFill(Capsule())
            }
            .buttonStyle(.pressable).disabled(shuffling)
            if outOfIdeas {
                Text("Couldn't find anywhere open nearby.").font(Typo.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Label(swapped?.place == place ? "Something new" : (RightNow.hour >= 17 || RightNow.hour < 3 ? "Tonight's pick" : "Today's pick"), systemImage: "flame.fill")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Ember.kicker)
                            .labelStyle(TightLabel())
                        Text(place.name).font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.75)
                        Text(line).font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    IconCircleLabel(icon: "arrow.right", size: 48, ember: true)
                }
                .padding(12)
                .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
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
                        AsyncImage(url: w.markDark) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").font(.system(size: 10)) }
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
        .animation(.snappy, value: shown)
        .onChange(of: store.city.id) { swapped = nil }
        .animation(.spring(duration: 0.45), value: swapped)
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
                            LinearGradient(colors: [place.experience.color, place.experience.color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .overlay(alignment: .topTrailing) {
                                    ExperienceIcon(experience: place.experience, color: .white.opacity(0.18)).frame(width: 150, height: 150).offset(x: 24, y: -10)
                                }
                        } else {
                            Color.clear.overlay(PlaceThumb(place: place, size: Self.size, corner: 0, hero: true))
                        }
                        // A solid scrim from the middle down, so the name reads even over a logo or a busy photo.
                        LinearGradient(stops: [.init(color: .black.opacity(0.05), location: 0), .init(color: .black.opacity(0.25), location: 0.4),
                                               .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line).font(Typo.secondary.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                            Text(place.name).font(Typo.display(28)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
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
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.pressable)
                .id(place.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)), removal: .opacity))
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
                        .font(Typo.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        .transition(.opacity)
                }
                if let w = weather.now, let legal = w.legal {
                    // Apple requires its Weather mark and a link to the data sources wherever WeatherKit data shows.
                    Link(destination: legal) {
                        AsyncImage(url: scheme == .dark ? w.markDark : w.markLight) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").font(Typo.caption) }
                            .frame(height: 11)
                    }
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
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
                                .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if shuffling { ProgressView().controlSize(.small) }
                        else { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary) }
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
        HStack(spacing: 5) { configuration.icon.font(.system(size: 11)); configuration.title }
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
        if let o = visit.order, !o.isEmpty { bits.append(o.count > 22 ? String(o.prefix(21)) + "…" : o) }
        else if !visit.with.isEmpty { bits.append("With " + (visit.with.first?.components(separatedBy: " ").first ?? "") + (visit.with.count > 1 ? " +\(visit.with.count - 1)" : "")) }
        else if let c = visit.place.realCuisine { bits.append(c) }
        bits.append(visit.visitDate.formatted(.dateTime.day().month(.abbreviated)))
        return bits.joined(separator: " · ")
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay(VisitPhoto(visit: visit, corner: 0, poster: true)).frame(width: 168, height: 220).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(visit.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                Text(subline).font(Typo.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 18)
        }
        .frame(width: 168, height: 220)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 5) {
                RatingMark(rating: visit.rating, size: 15)
                Text(visit.rating.word).font(.system(.caption, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .glass(Capsule(), shadow: false)
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
            let caption: (Place) -> String = { p in [p.experience.single, p.area, best[p.id]?.word].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    EmberTitle(title: store.city.id.isEmpty ? "Your best" : "Your best in \(store.city.name)")
                    Spacer(minLength: 8)
                    if store.spotCount > top.count {
                        // Every spot, not just the top three: the full list, sortable and searchable.
                        NavigationLink(value: Route.ranking(current)) {
                            HStack(spacing: 3) { Text("Full ranking"); Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)) }
                        }
                        .buttonStyle(.textLink)
                    }
                }
                .padding(.horizontal, Theme.margin)
                if kinds.count > 1 {
                    // Scrolls sideways on a small phone or with large text, rather than squashing the pills.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { withAnimation(.snappy) { kind = nil } } label: { Chip(text: "Overall", selected: current == nil) }
                                .buttonStyle(.pressable)
                                .accessibilityAddTraits(current == nil ? .isSelected : [])
                            ForEach(kinds) { e in
                                Button { withAnimation(.snappy) { kind = e } } label: { Chip(text: e.name, selected: e == current) }
                                    .buttonStyle(.pressable)
                                    .accessibilityAddTraits(e == current ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, Theme.margin)
                    }
                    .scrollClipDisabled()
                }
                if let first = top.first {
                    // Number one, full-bleed: the photo, a giant hot "1", and the name on the fade.
                    ZoomLink(value: Route.place(first)) {
                        ZStack(alignment: .bottomLeading) {
                            Color.clear.overlay(PlaceThumb(place: first, size: CGSize(width: 780, height: 560), corner: 0, hero: true))
                                .frame(height: 280).clipped()
                            LinearGradient(stops: [.init(color: Ember.dayFade, location: 0), .init(color: .clear, location: 0.22),
                                                   .init(color: .clear, location: 0.35), .init(color: Theme.ground.opacity(0.7), location: 0.75),
                                                   .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                            HStack(alignment: .bottom, spacing: 10) {
                                Text("1").font(Typo.display(96)).tracking(-3).hotText()
                                    .shadow(color: Ember.glow.opacity(0.5), radius: 16)
                                    .padding(.bottom, -14)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(first.name).font(Typo.display(36)).tracking(-1.1).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.7)
                                    Text(caption(first)).font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(1)
                                }
                                .padding(.bottom, 4)
                            }
                            .padding(.horizontal, Theme.margin)
                        }
                        .frame(height: 280)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
                VStack(spacing: 0) {
                    ForEach(Array(top.dropFirst().enumerated()), id: \.element.id) { i, p in
                        ZoomLink(value: Route.place(p)) {
                            HStack(spacing: 16) {
                                Text("\(i + 2)").font(Typo.display(40)).tracking(-1.2).foregroundStyle(Ember.ink.opacity(0.3)).frame(width: 30)
                                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(Typo.display(21)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                                    Text(caption(p)).font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(1)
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
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                    }
                }
                .buttonStyle(.glass)
                .padding(.horizontal, Theme.margin)
            }
        }
    }
}

/// A friend request on Home: one tap to say yes.
struct FriendRequestRow: View {
    let friend: Friend
    @ObservedObject private var store = Store.shared
    var body: some View {
        HStack(spacing: 12) {
            Avatar(friend: friend, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(friend.name) wants to be friends").font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(2)
                Text("Say yes and you see each other's spots.").font(Typo.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button { withAnimation(.easeOut(duration: 0.25)) { store.dropRequest(friend) } } label: {
                Image(systemName: "xmark").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.secondary)
                    .frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Not now")
            Button { Task { await store.acceptRequest(friend) } } label: {
                Text("Yes").scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, 16).frame(minHeight: 36).emberFill(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .transition(.opacity)
    }
}

/// Home: things waiting on you, under one title. The section isn't there at all when nothing is.
struct OnYourPlate: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var social = Social.shared
    @ObservedObject private var store = Store.shared
    var onRate: () -> Void
    var body: some View {
        // The same tests each card makes for itself, so the title never sits over an empty section.
        if !store.incoming.isEmpty || !watch.unlogged.isEmpty || !queue.places.isEmpty || social.trip != nil || !social.bothWant.isEmpty {
            TidyStack(spacing: 12) {
                EmberTitle(title: "Waiting on you").padding(.bottom, 4)
                // Someone added your code: say yes right here.
                ForEach(store.incoming) { f in FriendRequestRow(friend: f) }
                // Landed somewhere new, or you and a friend both want the same spot.
                SocialHomeCards()
                // Bookings your calendar remembers and you haven't logged.
                CalendarHomeRow()
                // Spots you brought in, still to rate.
                RateImportsRow(onRate: onRate)
            }
            .transition(.opacity)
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
            SectionHeader(title: "Can't decide?")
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
            .background(Theme.green, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Start a Showdown")
    }
}

/// Home's suggestions, last: bring your history in, get walk-past nudges. Titled, and only there
/// when there's a suggestion to make.
struct MakeItYours: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var walk = WalkPast.shared
    @AppStorage("walkPastPrimerDismissed") private var walkDismissed = false
    @AppStorage("walletPromo.closed") private var walletClosed = false
    @EnvironmentObject var session: Session
    @ObservedObject private var card = WalletCard.shared
    var onImport: () -> Void
    var body: some View {
        let importing = ImportSuggestion.shows(store: store, queue: queue)
        let walking = !walk.enabled && !walkDismissed && (store.spotCount >= 1 || store.wantToGo.count >= 3) && !AppConfig.demo
        let wallet = !walletClosed && WalletPromo.showsOnHome(card, signedIn: session.user != nil)
        Group {
            if importing || walking || wallet {
                TidyStack {
                    SectionHeader(title: "Make it yours")
                    WalletPromo(onHome: true)
                    ImportSuggestion(onImport: onImport)
                    WalkPastPrimer()
                }
            }
        }
        .task(id: session.user?.id) { if card.pass == nil, session.user != nil { await card.load() } }
    }
}

struct ToolTile: View {
    let icon: String, title: String, sub: String, color: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(color, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(sub).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
            }
            .padding(12)
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}


/// Home's Surprise me, in the brand red: unlocked at 10 spots.
/// Home's two "tell me where" buttons, side by side: one pick for the time of day, or the full Surprise me.
struct PickRow: View {
    var onNow: () -> Void
    var onSurprise: () -> Void
    /// Follows the hour where you are: breakfast, lunch, coffee, dinner, then drinks.
    private var nowSub: String {
        switch RightNow.hour {
        case 5..<11: "Breakfast near you"
        case 11..<15: "Lunch near you"
        case 15..<18: "Cafés near you"
        case 18..<22: "Dinner near you"
        default: "Drinks near you"
        }
    }
    var body: some View {
        HStack(spacing: 12) {
            tile("Recommend me", nowSub, "clock.fill", fill: Ember.solidGlass, ink: Ember.ink, accent: Theme.primaryText, action: onNow)
                .zoomTile("recommend")
                .accessibilityHint("Picks one spot near you that suits the time of day")
            tile("Surprise me", "Say how far, we pick", "dice.fill", fill: Theme.primary, ink: .white, accent: .white, action: onSurprise)
                .zoomTile("surprise")
                .accessibilityHint("Choose how far you'll go and what you're after, then we pick")
        }
    }
    private func tile(_ title: String, _ sub: String, _ icon: String, fill: Color, ink: Color, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).scaledFont(18, .semibold, cap: 1.35).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Typo.headline).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.8)
                    Text(sub).font(Typo.caption).foregroundStyle(ink.opacity(0.75)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct SurpriseBanner: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "dice.fill").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(Theme.primaryOnWhite)
                    .frame(width: 46, height: 46).background(.white, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Surprise me").font(Typo.display(22)).foregroundStyle(.white)
                    Text("Say how far you'll go. We'll pick where.").font(Typo.secondary).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").scaledFont(17, .bold, cap: 1.35).foregroundStyle(.white)
            }
            .padding(16)
            .emberFill(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}
