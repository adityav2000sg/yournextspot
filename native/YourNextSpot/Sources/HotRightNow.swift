import SwiftUI

// MARK: - Hot right now (R5): what people on Chili have logged most in this city over the last two weeks
// (at least three different people each, so nobody's visit stands out), and which of your friends went.

@MainActor
final class HotRightNow: ObservableObject {
    static let shared = HotRightNow()

    struct Spot: Decodable, Identifiable {
        let key: String?
        let place: PlaceDTO
        /// Different people who logged it (the server calls it `people`; `logs` in the first contract).
        let people: Int?
        let logs: Int?
        /// First names of friends who went.
        let friends: [String]?
        var id: String { key ?? place.key }
        var count: Int { people ?? logs ?? 0 }
    }

    @Published private(set) var byCity: [String: [Spot]] = [:]
    private var loadedAt: [String: Date] = [:]
    private var loading: Set<String> = []

    /// Sign-out: these rows name your friends.
    func reset() { byCity = [:]; loadedAt = [:] }

    func spots(in city: City) -> [Spot] { byCity[city.id] ?? [] }

    /// Quiet on purpose: an error, a 404 (not live yet) or nothing hot leaves the section hidden.
    func load(_ city: City, force: Bool = false) async {
        guard !city.id.isEmpty, !loading.contains(city.id) else { return }
        if !force, let at = loadedAt[city.id], Date.now.timeIntervalSince(at) < 1800 { return }
        if AppConfig.demo { byCity[city.id] = Self.demo; loadedAt[city.id] = .now; return }
        guard API.token != nil else { return }
        loading.insert(city.id)
        defer { loading.remove(city.id) }
        struct R: Decodable { let places: Lossy<Spot> }
        let q = ["city": city.name, "lat": "\(city.lat)", "lng": "\(city.lng)"], who = Store.shared.owner
        if let r: R = try? await API.call("GET", "/hot", query: q), Store.shared.owner == who {
            byCity[city.id] = r.places.items.filter { $0.count > 0 }
            loadedAt[city.id] = .now
        }
    }

    private static var demo: [Spot] {
        let d = DemoSpots.self
        func s(_ id: String, _ n: Int, _ f: [String]) -> Spot { Spot(key: id, place: PlaceDTO(d.place(id)), people: n, logs: nil, friends: f) }
        return [s("burnt-ends", 14, ["Priya", "Arjun"]), s("candlenut", 9, ["Mei"]), s("jigger", 6, []), s("level33", 4, [])]
    }
}

/// One section on Home: a title, then a row per place (up to five), hairlines between. Hidden when there's nothing.
struct HotRightNowShelf: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var hot = HotRightNow.shared
    @ObservedObject private var closedPlaces = ClosedPlaces.shared

    var body: some View {
        let spots = hot.spots(in: store.city).filter { !closedPlaces.isClosed($0.place.place) }.prefix(5)
        // A stack, not a Group: an empty Group isn't there, so its task never ran and this never loaded by itself.
        VStack(alignment: .leading, spacing: 0) {
            if !spots.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    EmberTitle(title: String(localized: "Hot right now"), count: String(localized: "last two weeks")).padding(.bottom, 8)
                    ForEach(Array(spots.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Hairline() }
                        row(s)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: spots.map(\.id))
        .task(id: store.city.id) { await hot.load(store.city) }
    }

    private func line(_ s: HotRightNow.Spot) -> String {
        let who = String(localized: "\(s.count) people logged it")
        let f = (s.friends ?? []).map { FirstName.of($0) }
        guard !f.isEmpty else { return who }
        let names = f.count == 1 ? f[0] : f.count == 2 ? String(localized: "\(f[0]) and \(f[1])") : String(localized: "\(f[0]), \(f[1]) and \(f.count - 2) more")
        return String(localized: "\(who), \(names) went")
    }

    private func row(_ s: HotRightNow.Spot) -> some View {
        let p = s.place.place
        return ZoomLink(value: Route.place(p)) {
            HStack(alignment: .center, spacing: 16) {
                PlaceThumb(place: p, size: CGSize(width: 160, height: 160), corner: 14).frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).typo(.group).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                    Text(p.kindLine)
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 4) {
                        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(width: 12, height: 12)
                            .foregroundStyle(Ember.ember).accessibilityHidden(true)
                        Text(line(s)).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                EmberChevron()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
    }
}
