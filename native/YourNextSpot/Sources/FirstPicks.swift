#if !APPCLIP
import SwiftUI
import CoreLocation

// MARK: - Something good back on day one
//
// No friends and no visits yet: one restaurant, one café and one bar near you, each with who vouches for it. The names
// come from GET /starter; each has to be a real place on Apple Maps. One nobody vouches for is never shown.

@MainActor
final class FirstPicks: ObservableObject {
    static let shared = FirstPicks()
    struct Pick: Codable, Identifiable, Equatable {
        let place: Place, why: String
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
        struct Item: Decodable { let name: String; let kind: String?; let why: String?; let by: String? }
        let places: [Item]
    }

    func load(_ s: Store) async {
        guard API.token != nil || AppConfig.demo else { return }
        run += 1
        let me = run
        #if DEBUG
        if AppConfig.demo { city = DemoSpots.homeCity; picks = Self.demo; return }
        #endif
        let today = Visit.dayKey(.now), lang = Locale.preferredLanguages.first ?? ""
        let kept = UserDefaults.standard.data(forKey: Self.saved).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }.flatMap { $0.day == today && $0.lang == lang ? $0 : nil }
        func show(_ k: Kept) { if picks != k.picks { city = k.city; picks = k.picks } }
        // Offline the city can't be named from where they are: today's are still today's.
        guard Connectivity.shared.online else { if let kept { show(kept) }; return }
        let (name, at) = await StarterModel.whereabouts(s)
        guard me == run, !name.isEmpty else { return }
        if let kept, kept.city == name { show(kept); return }
        var centre = at
        if centre == nil { centre = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate }
        // Without knowing where the city is, a place of the same name on the other side of the world would do.
        guard me == run, let centre else { return }
        let middle = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        let who = s.owner
        guard let out: Out = try? await API.call("GET", "/starter", query: ["city": name], timeout: 12) else { return }
        let mine = Set((s.visits.map(\.place) + s.wantToGo).map(Outlet.key))
        // A published list before "Popular on Chili", which is thin in a young city.
        let vouched = out.places.filter { !($0.why ?? "").isEmpty }
        let order = vouched.filter { $0.by == "guide" } + vouched.filter { $0.by != "guide" }
        func first(_ kind: Experience) async -> Pick? {
            for it in order.filter({ ($0.kind ?? "restaurant") == kind.rawValue }).prefix(4) {
                guard let p = await GuideProgress.find(.init(it.name, name, nil, kind.rawValue)), !mine.contains(Outlet.key(p)),
                      middle.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < 40_000 else { continue }
                return Pick(place: p, why: it.why ?? "")
            }
            return nil
        }
        async let r = first(.restaurant), c = first(.coffee), b = first(.bar)
        let found = [await r, await c, await b].compactMap { $0 }
        guard me == run, s.owner == who, !found.isEmpty else { return }
        withAnimation(Weight.fade) { city = name; picks = found }
        UserDefaults.standard.set(try? JSONEncoder().encode(Kept(day: today, city: name, lang: lang, picks: found)), forKey: Self.saved)
    }

    #if DEBUG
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
                    Text("Good places to start in \(locCity(first.city))").typo(.section).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                    ForEach(Array(open.enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Hairline() }
                        ZoomLink(value: .place(p.place)) {
                            HStack(spacing: 16) {
                                PlaceThumb(place: p.place, size: CGSize(width: 160, height: 160), corner: 16).frame(width: 64, height: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                    Text(p.why).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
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
