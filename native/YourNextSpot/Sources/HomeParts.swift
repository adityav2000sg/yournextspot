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
    @ObservedObject private var router = AppRouter.shared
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
    /// Tonight's pick is up over the foot of the map. It can come late, or not at all.
    @State private var picked = false
    /// What the map is showing, by name. Not observed here: a new name must never draw the map again.
    @State private var named = MapName()
    /// Between the heading, the search bar and the filters: one gap for all three.
    static var gap: CGFloat { short ? 8 : 12 }
    /// The heading over the search bar, and the room it takes with the gap under it. `foot` is what its font keeps free under the
    /// letters: taken off, so the gap is from the letters to the bar.
    static let nameHeight: CGFloat = 28, foot: CGFloat = 6
    static var nameLine: CGFloat { nameHeight - foot + gap }
    /// Shorter on a small phone, so Log it and its neighbours clear the tab bar.
    static var height: CGFloat { min(560, max(360, UIScreen.main.bounds.height - 300)) + (short ? 24 : nameLine) }

    static var short: Bool { UIScreen.main.bounds.height < 700 }

    private func locate() async { await Whereabouts.shared.update(store: store) }

    private func kindChips(_ kinds: [Experience], spacing: CGFloat, inset: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Button { withAnimation(Weight.settle) { kind = nil } } label: {
                Chip(text: store.spotCount == 0 ? String(localized: "All") : String(localized: "All \(store.spotCount)"), selected: kind == nil, overImagery: true, inset: inset)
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

    @MapContentBuilder
    private func pinned(wants: [Place], visited: [Place], crowds: [PinBunch], stars: [Place], fitted: Bool) -> some MapContent {
        ForEach(wants) { p in
            Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { StandingPin(face: .want(p.experience), size: Self.width(fitted)) }
                .annotationTitles(fitted ? .automatic : .hidden)
        }
        ForEach(visited) { p in
            // A few spots: a size larger, with their names. Once there are many, the map would be all names.
            let new = p.id == router.justLogged
            Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { StandingPin(face: .been(p.experience), size: Self.width(fitted || new)) }
                .annotationTitles(new ? .visible : fitted ? .automatic : .hidden)
        }
        ForEach(crowds) { b in
            Annotation("", coordinate: b.centre, anchor: .bottom) { StandingPin(face: .count(b.places.count)) }.annotationTitles(.hidden)
        }
        ForEach(stars) { p in
            Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { PlacePin(place: p, size: Self.star, photo: true) }
                .annotationTitles(.automatic)
        }
    }

    /// How wide the pins are: the best few, and the rest.
    private static let star: CGFloat = 44
    private static func width(_ fitted: Bool) -> CGFloat { fitted ? 30 : 24 }
    /// The rounded top of the page, which lies over the foot of the map.
    private static let lip: CGFloat = 28

    /// What the camera was last set for, as one word to compare.
    private func seen(_ few: [Place], _ city: String, _ fitted: Bool, _ width: CGFloat, _ top: CGFloat) -> String {
        let on = fitted ? few.map(\.id).joined(separator: "|") : city + "|" + String(where_.nearby == true) + "|" + String(few.count)
        // Moved about half a kilometre: the map comes along.
        let me = where_.nearby == true ? where_.here.map { "\(Int(($0.latitude * 200).rounded()))," + "\(Int(($0.longitude * 200).rounded()))" } ?? "" : ""
        return me + "|" + on + "|" + String(Int(width)) + "|" + String(Int(top))
    }

    /// Where the map is going, as one word to compare: about a tenth of a kilometre, and whether we've looked for you.
    private func aim(_ r: MKMapRect) -> String { "\(where_.looked)|\(Int(r.midX / 1000))|\(Int(r.midY / 1000))|\(Int(r.width / 1000))|\(store.city.id)" }

    /// Many spots, all in one part of a city: framed on them (and on you, when you're there), or they'd sit in a corner
    /// under the buttons. Spread wider than the city's own frame, it's the city.
    private static func many(_ spots: [CLLocationCoordinate2D], _ city: MKCoordinateRegion, _ size: CGSize, _ clear: CGRect) -> MKMapRect {
        // The city's frame in the map's own shape, its middle in the middle of the clear part and not under the filters.
        let r = PinFrame.rect(city), scale = max(r.width / max(1, size.width), r.height / max(1, size.height))
        let whole = MKMapRect(x: r.midX - clear.midX * scale, y: r.midY - clear.midY * scale, width: size.width * scale, height: size.height * scale)
        let close = PinFrame.rect(spots, in: size, clear: clear)
        return close.width < whole.width ? close : whole
    }

    private static func spoken(_ p: Place, _ r: Rating?) -> String { r.map { p.name + ", " + $0.word } ?? p.name }

    var body: some View {
        let city = store.city
        let pins = store.allPins
        let visited = pins.visited.filter { kind == nil || $0.experience == kind }
        let wants = pins.wants.filter { kind == nil || $0.experience == kind }
        // The best few here show their photo: obsessed, in your ranking's order.
        let stars: [Place] = Array(Experience.allCases.flatMap { store.ranked($0) }
            .filter { store.verdict($0) == .obsessed && ($0.cityKey == city.id || city.id.isEmpty) && (kind == nil || $0.experience == kind) }
            .prefix(3))
        let starIDs = Set(stars.map(\.id))
        let kinds = Experience.allCases.filter { e in pins.visited.contains { $0.experience == e } }
        // A few spots: the map frames exactly those, clear of the search bar, and re-frames as you add more.
        let few = (pins.visited + pins.wants).filter { $0.cityKey == city.id }
        let fitted = few.count <= 12 && !few.isEmpty
        let region = MKCoordinateRegion(center: city.center,
                                        span: .init(latitudeDelta: city.span * 1.25, longitudeDelta: city.span))
        GeometryReader { g in
        let clear = PinFrame.home(g.size, top: top, card: picked)
        // The map runs on under the page's edge, and frames what's in sight above it.
        let open = CGSize(width: g.size.width, height: g.size.height - 12)
        // In this city: the streets around you, with the nearest of your spots, never all of the city at once.
        let me: CLLocationCoordinate2D? = where_.nearby == true ? where_.here : nil
        // The place you've just logged, in the middle of its own streets: it was one of a "2" somewhere on the map.
        let new: Place? = router.justLogged.flatMap { id in visited.first { $0.id == id && $0.cityKey == city.id } }
        let rect: MKMapRect = new.map { PinFrame.rect([$0.coordinate], in: open, clear: clear) } ?? me.map { PinFrame.around($0, few.map(\.coordinate), in: open, clear: clear) } ?? (fitted ? PinFrame.rect(few.map(\.coordinate), in: open, clear: clear)
            : Self.many(few.map(\.coordinate), region, open, clear))
        let across: Double = rect.width / Double(max(1, g.size.width)), down: Double = rect.height / Double(max(1, g.size.height))
        let others: [Place] = (visited + wants).filter { !starIDs.contains($0.id) }
        let bunches: [PinBunch] = PinBunch.make(stars + others, scale: max(across, down)) { (p: Place) -> CGFloat in
            if starIDs.contains(p.id) { return Self.star }
            return Self.width(fitted)
        }
        let alone: Set<String> = Set(bunches.compactMap { $0.only?.id })
        let crowds: [PinBunch] = bunches.filter { $0.only == nil }
        let soloWants: [Place] = wants.filter { alone.contains($0.id) && !starIDs.contains($0.id) }
        let soloVisited: [Place] = visited.filter { !starIDs.contains($0.id) && alone.contains($0.id) }
        let soloStars: [Place] = stars.filter { alone.contains($0.id) }
        MapReader { proxy in
        ZStack(alignment: .top) {
            // The map opens the full map (with its heat mode).
            ZoomLink(value: Route.map) {
                Map(position: $camera) { if me != nil { UserAnnotation() }; pinned(wants: soloWants, visited: soloVisited, crowds: crowds, stars: soloStars, fitted: fitted) }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .safeAreaPadding(.bottom, Self.lip)   // Apple's mark stays in sight above the page
                .allowsHitTesting(false)
                .onMapCameraChange(frequency: .onEnd) { ctx in named.rest(ctx, lower: Double((clear.midY - g.size.height / 2) / max(1, g.size.height))); place(bunches, proxy, g.size) }
                // Another kind picked, or a spot logged: the camera may not move, but the pins do.
                .onChange(of: bunches.map(\.id)) { place(bunches, proxy, g.size) }
                // The size is part of it: the first pass can come before there is one.
                .onChange(of: (new?.id ?? "") + seen(few, city.id, fitted, g.size.width, top), initial: true) {
                    guard g.size.width > 0 else { return }
                    if new != nil { withAnimation(.smooth(duration: 0.7)) { camera = .rect(rect) } } else { camera = .rect(rect) }
                }
                // The name waits for the map to get there.
                .onChange(of: aim(rect), initial: true) { named.aim(where_.looked && g.size.width > 0 ? rect : nil, city: city.id) }
                // The pick arrived: the pins make room for it.
                .onChange(of: picked) { withAnimation(.smooth(duration: 0.7)) { camera = .rect(rect) } }
                .frame(height: Self.height + Self.lip - 12)
                // The page lies over the map: its rounded top edge, and the soft shadow it throws.
                .overlay(alignment: .bottom) {
                    UnevenRoundedRectangle(topLeadingRadius: Self.lip, topTrailingRadius: Self.lip, style: .continuous).fill(Theme.ground)
                        .frame(height: Self.lip)
                        .shadow(color: Ember.shadow.opacity(0.2), radius: 12, y: -4)
                }
                .clipped()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Your map")
            .accessibilityHint("Opens the full map")

            // The pins themselves: the map underneath takes no touches, so each spot gets its own.
            ForEach(crowds) { b in
                if let at = spots[b.id] {
                    ZoomLink(value: Route.mapAt(lat: b.centre.latitude, lng: b.centre.longitude, span: b.region.span.latitudeDelta)) {
                        Color.clear.frame(width: 46, height: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(b.places.count) spots here. Zooms in.")
                    .accessibilityIdentifier("crowd")
                    .position(at)
                }
            }
            ForEach(bunches.compactMap { $0.only }) { (p: Place) in
                if let at = spots[p.id] {
                    ZoomLink(value: Route.place(p)) {
                        Color.clear.frame(width: 46, height: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.spoken(p, store.verdict(p)))
                    .accessibilityIdentifier("pin")
                    .position(at)
                }
            }

            VStack(spacing: Self.gap) {
                // A heading, on the same left edge as the bar and the filters. Nothing to tap: a touch goes through to the map.
                MapTitle(named: named, id: "home.place", step: .section)
                    .frame(maxWidth: .infinity, minHeight: Self.nameHeight, alignment: .leading)
                    .padding(.bottom, -Self.foot)
                    .allowsHitTesting(false)
                HStack(spacing: 12) {
                    Button { showSearch = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass").scaledFont(16, .semibold, cap: 1.35)
                            // All of it, a size smaller, or one word: never cut off.
                            ViewThatFits(in: .horizontal) {
                                Text("Search spots, areas, dishes").font(.system(.body)).fixedSize()
                                Text("Search spots, areas, dishes").font(.system(.subheadline)).fixedSize()
                                Text("Search").font(.system(.body))
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Ember.ink2)
                        .padding(.horizontal, 20).frame(minHeight: Self.short ? 44 : 52)
                        .glass(Capsule(), dark: false)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.impact(weight: .light), trigger: showSearch) { _, new in new }
                    .accessibilityLabel("Search and add")
                    ProfileCircle(showProfile: $showProfile)
                }
                // All of them in view if there's any way to: tighter first, and only then something to swipe.
                ViewThatFits(in: .horizontal) {
                    kindChips(kinds, spacing: 8, inset: 16)
                    kindChips(kinds, spacing: 8, inset: 12)
                    kindChips(kinds, spacing: 4, inset: 10)
                    kindChips(kinds, spacing: 4, inset: 8)
                    ScrollView(.horizontal, showsIndicators: false) { kindChips(kinds, spacing: 8, inset: 16) }.scrollClipDisabled()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, top + 6)
            .padding(.horizontal, Theme.margin)

            // Not yet when it could only hand back one of the few you've just named.
            if !store.justStarted {
                TonightCard(glass: true)
                    .onGeometryChange(for: Bool.self) { $0.size.height > 40 } action: { picked = $0 }
                    .padding(.horizontal, Theme.margin)
                    .frame(height: Self.height - 36, alignment: .bottom)
            }
        }
        .coordinateSpace(.named(Self.space))
        }
        }
        .frame(height: Self.height)
        .onAppear { named.opens(city: store.city.id, fallback: store.city.id.isEmpty ? "" : locCity(store.city.name)) }
        .task { await locate() }
        // Spots that came from another phone, or with a first sign-in: Home goes to where you are, as it does on opening.
        .onChange(of: store.visits.count + store.wantToGo.count) { Task { await Whereabouts.shared.update(store: store, arrived: true) } }
        .onChange(of: phase) { _, p in if p == .active { Task { await locate() } } }
        // Seen where it is: the next time, the map is the map again.
        .onDisappear { router.justLogged = nil }
        .onChange(of: store.city.id) { kind = nil }
    }
}

extension HomeHero {
    private static let space = "homeHero"

    /// Finds the pins on screen. In a crowd, one that would sit under another's finger is left to the full map.
    private func place(_ bunches: [PinBunch], _ proxy: MapProxy, _ size: CGSize) {
        var out: [String: CGPoint] = [:]
        let crowded = bunches.count > 12
        let bounds = CGRect(origin: .zero, size: size)
        for p in bunches where out[p.id] == nil {
            guard out.count < 40, let at = proxy.convert(p.centre, to: .named(Self.space)), bounds.contains(at) else { continue }
            if crowded, out.values.contains(where: { hypot($0.x - at.x, $0.y - at.y) < 44 }) { continue }
            out[p.id] = CGPoint(x: at.x, y: at.y - (p.only == nil ? 20 : 16))   // on its head, not its foot
        }
        spots = out
    }
}

/// Frames a handful of spots so every one sits in a given part of the screen, clear of whatever lies over the map.
enum PinFrame {
    static func rect(_ r: MKCoordinateRegion) -> MKMapRect {
        let a = MKMapPoint(.init(latitude: r.center.latitude + r.span.latitudeDelta / 2, longitude: r.center.longitude - r.span.longitudeDelta / 2))
        let b = MKMapPoint(.init(latitude: r.center.latitude - r.span.latitudeDelta / 2, longitude: r.center.longitude + r.span.longitudeDelta / 2))
        return MKMapRect(x: a.x, y: a.y, width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
    /// The part of Home's map with nothing over it.
    /// Counted for the foot of a pin: its head needs room above, its name below. `card`: tonight's pick is up.
    static func home(_ size: CGSize, top: CGFloat, card: Bool) -> CGRect {
        let start = top + (HomeHero.short ? 164 : 180) + HomeHero.nameLine
        // On a small iPhone the lowest pin may stand behind the pick's glass: any less room and the whole country is in view.
        let end = max(start + 90, HomeHero.height - (card ? 154 : 72))   // 72: a name on two lines stays clear of Apple's mark
        return CGRect(x: 48, y: start, width: max(80, size.width - 96), height: end - start)
    }

    /// The streets around you, with you in the middle of the clear part: 2.5 km from side to side, or up to 4.6 to have three of your
    /// spots in sight. Under 5 the map is a neighbourhood and says so (MapSense.nearTo). Never wider, not even for the nearest spot:
    /// at home in Tampines, with every spot in town, it says "Tampines, Singapore" and not the whole island.
    static func around(_ me: CLLocationCoordinate2D, _ spots: [CLLocationCoordinate2D], in size: CGSize, clear: CGRect) -> MKMapRect {
        let at = MKMapPoint(me), metre = MKMapPointsPerMeterAtLatitude(me.latitude)
        /// Map points to a point of screen that just bring this one in.
        let needs = spots.map { s -> Double in
            let p = MKMapPoint(s)
            return max(abs(p.x - at.x) / Double(clear.width / 2), abs(p.y - at.y) / Double(clear.height / 2))
        }.sorted()
        let wide = metre / Double(max(1, size.width)), least = 2_500 * wide, most = 4_600 * wide
        var scale = least
        if let third = needs.prefix(3).last { scale = min(most, max(least, third * 1.08)) }
        return MKMapRect(x: at.x - Double(clear.midX) * scale, y: at.y - Double(clear.midY) * scale, width: Double(size.width) * scale, height: Double(size.height) * scale)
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
                        .padding(4)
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
        .accessibilityLabel("Settings")
    }
}

/// Whether a place is open now, opens later today, or is done for the day. Unknown when OpenStreetMap has no hours.
enum OpenToday: Equatable, Sendable { case open, unknown, opensAt(Int), shut }

/// Where "right now" is: you, when Home is showing the city you're in, else the city you're browsing.
@MainActor
enum CityClock {
    /// A zone we've looked up, and where: anywhere within an hour's drive is on the same clock.
    private struct Known: Codable { let lat: Double, lng: Double, zone: String }
    private static var zones: [String: Known] = UserDefaults.standard.data(forKey: "cityClocks").flatMap { try? JSONDecoder().decode([String: Known].self, from: $0) } ?? [:]
    private static var asking: [String: Task<TimeZone?, Never>] = [:]

    /// You, if you're in or near the city; otherwise its centre (picks near you are no use for a city you're browsing).
    static func focus(_ c: City, ask: Bool = false) async -> CLLocationCoordinate2D {
        guard !c.id.isEmpty else { return await Here.shared.coordinate(ask: ask) ?? c.center }
        if let me = await Here.shared.coordinate(ask: ask),
           CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: c.lat, longitude: c.lng)) < 60_000 {
            return me
        }
        return c.center
    }

    /// The city's own time zone (your phone's when it can't be found).
    static func zone(_ c: City) async -> TimeZone { await known(c) ?? .current }

    /// The city's own time zone, looked up once and kept; the phone's when you're there. Nil when it can't be found: opening
    /// hours are then left out rather than read on the wrong clock.
    static func known(_ c: City) async -> TimeZone? {
        c.id.isEmpty ? .current : await known(c.id, c.lat, c.lng)
    }
    /// The same for a spot, wherever it is.
    static func known(_ p: Place) async -> TimeZone? {
        await known(p.cityKey == Facts.nowhere ? String(format: "%.1f,%.1f", p.lat, p.lng) : p.cityKey, p.lat, p.lng)
    }
    private static func known(_ id: String, _ lat: Double, _ lng: Double) async -> TimeZone? {
        if let z = ready(id, lat, lng) { return z }
        if let t = asking[id] { return await t.value }
        let t = Task { (try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lng)).first?.timeZone) ?? nil }
        asking[id] = t
        let z = await t.value
        asking[id] = nil
        guard let z else { return nil }
        zones[id] = Known(lat: lat, lng: lng, zone: z.identifier)
        UserDefaults.standard.set(try? JSONEncoder().encode(zones), forKey: "cityClocks")
        return z
    }

    /// The clock where a spot is, if it's already known: the phone's when you're near it.
    static func ready(_ p: Place) -> TimeZone? { ready(p.cityKey, p.lat, p.lng) }
    private static func ready(_ id: String, _ lat: Double, _ lng: Double) -> TimeZone? {
        let at = CLLocation(latitude: lat, longitude: lng)
        func near(_ a: Double, _ b: Double) -> Bool { CLLocation(latitude: a, longitude: b).distance(from: at) < 60_000 }
        if let me = Here.shared.last, near(me.latitude, me.longitude) { return .current }
        let k = zones[id].flatMap { near($0.lat, $0.lng) ? $0 : nil } ?? zones.values.first { near($0.lat, $0.lng) }
        return k.flatMap { TimeZone(identifier: $0.zone) }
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
        guard let raw = PlaceInfoStore.shared.cached(p)?.hours, let oh = OpeningHours(raw), let zone = CityClock.ready(p) else { return .unknown }
        return oh.today(now: now, in: zone)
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
            case .coffee: return String(localized: "A café that opens at \(at)")
            case .bar: return String(localized: "A bar that opens at \(at)")
            case .restaurant: return m < 15 * 60 ? String(localized: "Opens at \(at) for lunch") : String(localized: "Opens at \(at) for dinner")
            }
        }
        if w?.raining == true { return String(localized: "Somewhere to go while it's raining") }
        if w?.cold == true, p.experience != .bar { return String(localized: "Somewhere to go on a cold day") }
        switch (slot(h), p.experience) {
        case (.morning, .coffee): return String(localized: "A café for this morning")
        case (.morning, .restaurant): return t == .open ? String(localized: "A place for breakfast") : String(localized: "A place for lunch today")
        case (.lunch, .coffee): return String(localized: "A café for after lunch")
        case (.lunch, _): return String(localized: "A place for lunch today")
        case (.afternoon, .coffee): return String(localized: "A café for this afternoon")
        case (.afternoon, .bar): return String(localized: "A bar for this afternoon")
        case (.afternoon, _): return String(localized: "A place for dinner tonight")
        case (.evening, .bar): return String(localized: "A bar for tonight")
        case (.evening, .restaurant): return String(localized: "Where's dinner tonight?")
        case (.late, .bar): return String(localized: "A bar that's still open")
        case (.late, .restaurant): return t == .open ? String(localized: "Still open now") : String(localized: "A place for lunch tomorrow")
        case (_, .coffee): return String(localized: "A café for tomorrow morning")
        case (_, .bar): return String(localized: "A bar for tonight")
        }
    }
}

extension OpeningHours {
    /// Open now, opening later today, or done for the day, on the clock where the spot is.
    func today(now: Date = .now, in zone: TimeZone) -> OpenToday {
        if everyDay24 { return .open }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute, .weekday], from: now)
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

    /// Everything that suits right now, best first. A place with a photo comes before one without,
    /// but never above a better kind of place for the hour.
    private func ranked(photos: Bool) -> [Place] {
        let h = hour
        return pool.enumerated().compactMap { i, p -> (Place, Int, Int)? in
            guard var r = RightNow.rank(p, hour: h) else { return nil }
            if photos {
                if PlaceImages.shared.source(p) == nil { r += 4 }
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
        await warmPictures(ranked(photos: false).prefix(3).filter { PlaceImages.shared.source($0) == nil })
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
        return VStack(alignment: .leading, spacing: 12) {
            Text("Right now").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
            Text(next == nil ? "Nothing on your list fits right now" : "Nothing on your list is open right now").font(Typo.headline)
            if let next {
                Text("\(next.0.name) opens at \(OpeningHours.clock(next.1))").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            Button { Task { await shuffle() } } label: {
                HStack(spacing: 8) {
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
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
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
                HStack(spacing: 16) {
                    PlaceThumb(place: place, size: CGSize(width: 200, height: 200), corner: 18)
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Label(swapped?.place == place ? "Something new" : (RightNow.hour >= 17 || RightNow.hour < 3 ? "Tonight's pick" : "Today's pick"), systemImage: "flame.fill")
                            .scaledFont(13, .semibold, cap: 1.8).foregroundStyle(Ember.kicker)
                            .labelStyle(TightLabel())
                        Text(place.name).typo(.section).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                        Text(line).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).lineLimit(2)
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
                MenuItems {
                    Button { Task { await shuffle() } } label: { Label("Show somewhere else", systemImage: "arrow.triangle.2.circlepath") }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let w = weather.now, let legal = w.legal {
                    // Apple requires its Weather mark and a link to the data sources wherever WeatherKit data shows.
                    Link(destination: legal) {
                        AsyncImage(url: w.markDark) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").scaledFont(11, cap: 1.5) }
                            .frame(height: 9)
                    }
                    .foregroundStyle(Ember.ink2).padding(.trailing, 20).padding(.bottom, 8)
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
                        Color.clear.overlay(PlaceThumb(place: place, size: Self.size, corner: 0, hero: true, words: 0.5))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line).font(Typo.secondary.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                            Text(place.name).typo(.title).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.8)
                            Text(swapped?.place == place && !store.visited(place) ? "New to you, \(place.area.ifEmpty(place.city))" : store.visited(place) ? "One of your favourites, \(place.area.ifEmpty(place.city))" : "On your hit list, \(place.area.ifEmpty(place.city))")
                                .font(Typo.secondary).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                        .padding(16)
                    }
                    .frame(height: 230)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 8) {
                            if let w = weather.now {
                                Image(systemName: w.symbol).symbolRenderingMode(.multicolor)
                                Text("\(w.temp)\(w.unit)")
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("Right now")
                        }
                        .scaledFont(15, .semibold).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .glass(Capsule(), shadow: false)
                        .padding(16)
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
                    .padding(8)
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
                    .foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 8)
                }
            } else if !pool.isEmpty {
                closedCard
            } else if chosen {
                // Nothing of yours suits the hour here: offer somewhere new instead of showing nothing.
                Button { Task { await shuffle() } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(.white)
                            .frame(width: 38, height: 38).emberFill(Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Find somewhere for right now").font(Typo.headline).foregroundStyle(Theme.ink)
                            Text(outOfIdeas ? "That's everywhere new nearby for now." : "Open now, near you, picked for your taste")
                                .font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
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
        HStack(spacing: 4) { configuration.icon.scaledFont(11, cap: 1.35); configuration.title }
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
                    ZoomLink(value: Route.visit(v.id)) {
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

/// Number one: tall over its photo or its street, low on the kind's light alone.
private struct BestPicture: View {
    let place: Place
    let caption: String
    @State private var pictured: Bool
    init(place: Place, caption: String) {
        self.place = place; self.caption = caption
        _pictured = State(initialValue: PlaceImages.shared.source(place, credited: true) != nil)
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay(PlaceThumb(place: place, size: CGSize(width: 780, height: 600), corner: 0, hero: true, words: pictured ? 0.55 : place.hasStreet ? 0.5 : 0.3, credited: true))
            HStack(alignment: .bottom, spacing: 12) {
                Text("1").typo(.poster).foregroundStyle(Ember.paper).accessibilityLabel("Number 1")
                    .padding(.bottom, -16)
                VStack(alignment: .leading, spacing: 4) {
                    FullName(place.name, step: .large).foregroundStyle(Ember.paper)
                    Text(caption).scaledFont(15, cap: 1.5).foregroundStyle(.white.opacity(0.8)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .frame(height: pictured ? 300 : place.hasStreet ? 260 : 180)
        .onReceive(PlaceImages.shared.changed) { id in
            if id == place.id { withAnimation(Weight.settle) { pictured = PlaceImages.shared.source(place, credited: true) != nil } }
        }
    }
}

/// Your top three, per kind of spot.
struct BestOfCard: View {
    @EnvironmentObject var store: Store
    /// nil is Overall: restaurants, coffee and bars in one list.
    @State private var kind: Experience? = nil
    private func here(_ e: Experience) -> [Place] { store.ranked(e).filter { $0.cityKey == store.city.id || store.city.id.isEmpty } }
    /// Everything in one list, best first (Facts).
    private var overall: [Place] { store.rankedOverall.map(\.place).filter { $0.cityKey == store.city.id || store.city.id.isEmpty } }
    var body: some View {
        let kinds = Experience.allCases.filter { !here($0).isEmpty }
        if !kinds.isEmpty {
            let current: Experience? = kinds.count == 1 ? kinds[0] : kind.flatMap { kinds.contains($0) ? $0 : nil }
            let top = current.map { Array(here($0).prefix(3)) } ?? Array(overall.prefix(3))
            let caption: (Place) -> String = { p in [loc(p.experience.single), p.area, store.verdict(p)?.word].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
            let title = store.city.id.isEmpty ? String(localized: "Your best") : String(localized: "Your best in \(locCity(store.city.name))")
            // Every spot, not just the top three: the full list, sortable and searchable.
            let full = NavigationLink(value: Route.ranking(current)) {
                LinkLabel(title: String(localized: "Full ranking")).padding(.vertical, -12)
            }
            .buttonStyle(.textLink)
            VStack(alignment: .leading, spacing: 16) {
                // The city whole: with a long name or large text, "Full ranking" goes underneath.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        EmberTitle(title: title).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        if store.spotCount > top.count { full }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: title)
                        if store.spotCount > top.count { full }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                        BestPicture(place: first, caption: caption(first)).id(first.id)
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
                                Text("\(i + 2)").accessibilityLabel("Number \(i + 2)").typo(.large).foregroundStyle(Ember.ink.opacity(0.3)).lineLimit(1).fixedSize().frame(minWidth: 30)
                                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.name).typo(.group).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                                    Text(caption(p)).scaledFont(15, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.row)
                    }
                    // Every spot you've been to, everywhere: one tap, always here. The last row of the same list, so it sits as close.
                    ZoomLink(value: Route.spots) {
                        HStack(spacing: 8) {
                            Text("All your spots").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            Spacer(minLength: 8)
                            Text("\(store.spotCount)").font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink2)
                            Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.row)
                }
                .padding(.horizontal, Theme.margin)
            }
        }
    }
}

