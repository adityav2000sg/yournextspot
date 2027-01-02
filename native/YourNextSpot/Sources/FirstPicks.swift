#if !APPCLIP
import SwiftUI
import CoreLocation

// MARK: - Something good back on day one
//
// No friends and no visits yet: one restaurant, one café and one bar near you, each with who vouches for it. The names
// come from GET /starter; each has to be a real place on Apple Maps. One nobody vouches for is never shown.
//
// No list names Gurugram or Jersey City, so there they come from the city beside it, and each says which and how far.

@MainActor
final class FirstPicks: ObservableObject {
    static let shared = FirstPicks()
    struct Pick: Codable, Identifiable, Equatable {
        let place: Place, why: String
        /// The next city, when it isn't in the one you're in, and how far that is from the middle of yours.
        var beside: String? = nil, metres: Double? = nil
        var id: String { place.id }
        static func == (a: Pick, b: Pick) -> Bool { a.place.id == b.place.id && a.why == b.why }
    }
    private struct Kept: Codable { let day: String, city: String, lang: String, picks: [Pick] }

    @Published private(set) var city = ""
    @Published private(set) var picks: [Pick] = []
    /// The load that counts. Signing out ends one still going.
    private var run = 0
    private static let saved = "firstPicks"

    /// Sign-out: the next person gets their own.
    func reset() { run += 1; city = ""; picks = []; UserDefaults.standard.removeObject(forKey: Self.saved) }

    /// Still worth offering: not been to, not saved.
    func open(_ s: Store) -> [Pick] {
        let mine = Set((s.visits.map(\.place) + s.wantToGo).map(Outlet.key))
        return picks.filter { !mine.contains(Outlet.key($0.place)) && !ClosedPlaces.shared.isClosed($0.place) }
    }

    private struct Out: Decodable {
        struct Item: Decodable { let name: String; let kind: String?; let why: String?; let by: String?; var city: String? = nil }
        let places: [Item]
    }

    /// What to offer in setup: none of the places just named.
    func toTry(besides named: [Place]) -> [Pick] {
        let had = Set(named.map(Outlet.key))
        return picks.filter { !had.contains(Outlet.key($0.place)) && !ClosedPlaces.shared.isClosed($0.place) }
    }

    /// `setup`: there's no account yet, and the city is the one that screen shows.
    func load(_ s: Store, setup: (name: String, centre: CLLocationCoordinate2D?)? = nil) async {
        guard API.token != nil || AppConfig.demo || setup != nil else { return }
        run += 1
        let me = run
        #if DEBUG
        if AppConfig.demo {
            guard Launch.has("-besideCity") else { city = DemoSpots.homeCity; picks = Self.demo; return }
            let found = await Self.choose(Self.gurugram, in: "Gurugram", middle: CLLocation(latitude: 28.459, longitude: 77.027), without: [])
            if me == run { city = "Gurugram"; picks = found }
            return
        }
        #endif
        let today = Visit.dayKey(.now), lang = Locale.preferredLanguages.first ?? ""
        let kept = UserDefaults.standard.data(forKey: Self.saved).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }.flatMap { $0.day == today && $0.lang == lang ? $0 : nil }
        func show(_ k: Kept) { if picks != k.picks { city = k.city; picks = k.picks } }
        // Offline the city can't be named from where they are: today's are still today's.
        guard Connectivity.shared.online else { if let kept { show(kept) }; return }
        var spot: (name: String, centre: CLLocationCoordinate2D?) = ("", nil)
        if let setup { spot = setup } else { spot = await StarterModel.whereabouts(s) }
        let (name, at) = spot
        guard me == run, !name.isEmpty else { return }
        if let kept, kept.city == name { show(kept); return }
        var centre = at
        if centre == nil { centre = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate }
        // Without knowing where the city is, a place of the same name on the other side of the world would do.
        guard me == run, let centre else { return }
        let middle = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        let who = s.owner
        // With the country it may answer from the next city, which is never the one across a border.
        var ask = ["city": name]
        if let country = try? await CLGeocoder().reverseGeocodeLocation(middle).first?.isoCountryCode {
            ask["country"] = country
            ask["lat"] = String(format: "%.2f", centre.latitude); ask["lng"] = String(format: "%.2f", centre.longitude)
        }
        guard me == run, let out: Out = try? await API.call("GET", "/starter", query: ask, timeout: 12) else { return }
        let found = await Self.choose(out.places, in: name, middle: middle, without: Set((s.visits.map(\.place) + s.wantToGo).map(Outlet.key)))
        guard me == run, s.owner == who, !found.isEmpty else { return }
        withAnimation(Weight.fade) { city = name; picks = found }
        UserDefaults.standard.set(try? JSONEncoder().encode(Kept(day: today, city: name, lang: lang, picks: found)), forKey: Self.saved)
    }

    /// One of each kind. Yours first: a published list before "Popular on Chili", which is thin in a young city. Then the
    /// next city's, where the nearest of its best is worth more than the very best, half an hour further on.
    private static func choose(_ items: [Out.Item], in name: String, middle: CLLocation, without mine: Set<String>) async -> [Pick] {
        let vouched = items.filter { !($0.why ?? "").isEmpty }, own = vouched.filter { $0.city == nil }
        let order = own.filter { $0.by == "guide" } + own.filter { $0.by != "guide" }
        func look(_ it: Out.Item, _ kind: Experience) async -> Pick? {
            guard let p = await GuideProgress.find(.init(it.name, it.city ?? name, nil, kind.rawValue)), !mine.contains(Outlet.key(p)) else { return nil }
            let m = middle.distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
            return m < 40_000 ? Pick(place: p, why: it.why ?? "", beside: it.city, metres: it.city == nil ? nil : m) : nil
        }
        func first(_ kind: Experience) async -> Pick? {
            func of(_ list: [Out.Item], _ n: Int) -> ArraySlice<Out.Item> { list.filter { ($0.kind ?? "restaurant") == kind.rawValue }.prefix(n) }
            for it in of(order, 4) { if let p = await look(it, kind) { return p } }
            var near: [Pick] = []
            for it in of(vouched.filter { $0.city != nil }, 6) { if let p = await look(it, kind) { near.append(p) } }
            return near.min { ($0.metres ?? 0) < ($1.metres ?? 0) }
        }
        async let r = first(.restaurant), c = first(.coffee), b = first(.bar)
        var seen = Set<String>()
        return [await r, await c, await b].compactMap { $0 }.filter { seen.insert($0.place.id).inserted }
    }

    /// "New Delhi · 27 km away", or from the middle of your city when the phone doesn't know where you are.
    func whereIs(_ p: Pick) -> String? {
        guard let next = p.beside, var m = p.metres else { return nil }
        let here = Here.shared.last
        if let here { m = CLLocation(latitude: here.latitude, longitude: here.longitude).distance(from: CLLocation(latitude: p.place.lat, longitude: p.place.lng)) }
        let far = Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        return locCity(next) + " · " + (here == nil ? String(localized: "\(far) from \(locCity(city))") : String(localized: "\(far) away"))
    }

    #if DEBUG
    /// What the server answers for Gurugram, shortened.
    private static let gurugram: [Out.Item] = [("Karim's", "restaurant"), ("Gulati", "restaurant"), ("Bukhara", "restaurant"), ("Devan's", "coffee"), ("Quick Brown Fox Coffee Roasters", "coffee"), ("Sidecar", "bar"), ("The Library Bar", "bar")]
        .map { Out.Item(name: $0.0, kind: $0.1, why: "On a best-of list", by: "guide", city: "New Delhi") }
    /// Made up for the demo.
    private static var demo: [Pick] {
        [("odette", "Asia's 50 Best Restaurants 2026"), ("chye-seng", "Singapore's best coffee 2026"), ("tippling", "Asia's 50 Best Bars 2026")]
            .map { Pick(place: DemoSpots.place($0.0), why: $0.1) }
    }
    #endif
}

/// Home, for someone just starting with nobody on Chili yet.
struct FirstPicksShelf: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var first = FirstPicks.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var net = Connectivity.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let open = first.open(store)
        // Never an empty Group: with nothing in it, it wouldn't load.
        VStack(alignment: .leading, spacing: 0) {
            if store.friends.isEmpty, !open.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    (open.contains { $0.beside != nil } ? Text("Good places to start near you") : Text("Good places to start in \(locCity(first.city))")).typo(.section).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    ForEach(Array(open.enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Hairline() }
                        ZoomLink(value: .place(p.place)) {
                            HStack(spacing: 16) {
                                PlaceThumb(place: p.place, size: CGSize(width: 160, height: 160), corner: 16).frame(width: 64, height: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                    Text(p.why).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                    if let w = first.whereIs(p) { Text(w).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                                }
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                EmberChevron()
                            }
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.row)
                        .accessibilityIdentifier("first.pick.\(i)")
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
        }
        // Again after signing in, back online, or back from allowing location in Settings.
        .task(id: "\(store.city.id)|\(session.user?.id ?? "")|\(net.online)|\(phase == .active)") { if phase == .active, store.friends.isEmpty { await first.load(store) } }
    }
}
#endif
