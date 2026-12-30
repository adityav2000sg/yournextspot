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
    private var loading = false
    private static let saved = "firstPicks"

    /// Sign-out: the next person gets their own.
    func reset() { city = ""; picks = []; UserDefaults.standard.removeObject(forKey: Self.saved) }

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
        guard !loading, API.token != nil || AppConfig.demo else { return }
        loading = true; defer { loading = false }
        #if DEBUG
        if AppConfig.demo { city = DemoSpots.homeCity; picks = Self.demo; return }
        #endif
        let today = Visit.dayKey(.now), lang = Locale.preferredLanguages.first ?? ""
        let (name, _) = await StarterModel.whereabouts(s)
        guard !name.isEmpty else { return }
        if let d = UserDefaults.standard.data(forKey: Self.saved), let k = try? JSONDecoder().decode(Kept.self, from: d), k.day == today, k.city == name, k.lang == lang {
            if picks != k.picks { city = name; picks = k.picks }
            return
        }
        let who = s.owner
        guard let out: Out = try? await API.call("GET", "/starter", query: ["city": name], timeout: 12) else { return }
        let mine = Set((s.visits.map(\.place) + s.wantToGo).map(Outlet.key))
        // A published list before "Popular on Chili", which is thin in a young city.
        let vouched = out.places.filter { !($0.why ?? "").isEmpty }
        let order = vouched.filter { $0.by == "guide" } + vouched.filter { $0.by != "guide" }
        func first(_ kind: Experience) async -> Pick? {
            for it in order.filter({ ($0.kind ?? "restaurant") == kind.rawValue }).prefix(4) {
                guard let p = await GuideProgress.find(.init(it.name, name, nil, kind.rawValue)), !mine.contains(Outlet.key(p)) else { continue }
                return Pick(place: p, why: it.why ?? "")
            }
            return nil
        }
        async let r = first(.restaurant), c = first(.coffee), b = first(.bar)
        let found = [await r, await c, await b].compactMap { $0 }
        guard s.owner == who, !found.isEmpty else { return }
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

    var body: some View {
        let open = first.open(store)
        Group {
            if store.friends.isEmpty, !open.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    EmberTitle(title: String(localized: "Good places to start in \(loc(first.city))")).padding(.bottom, 8)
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
        .task(id: store.city.id) { if store.friends.isEmpty { await first.load(store) } }
    }
}
#endif
