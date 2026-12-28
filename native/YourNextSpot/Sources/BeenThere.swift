import SwiftUI
import CoreLocation

// MARK: - "Been there?": spots near you that friends have logged and you haven't. One tap on a verdict logs it.

@MainActor
final class BeenThere: ObservableObject {
    static let shared = BeenThere()

    struct Spot: Decodable, Identifiable {
        let place: PlaceDTO
        let friends: [Social.Person]
        let best: Int
        let distanceM: Int
        var id: String { place.applePlaceId ?? place.key }
    }

    @Published private(set) var spots: [Spot] = []
    private var askedAt: CLLocationCoordinate2D?
    private var asked: Date = .distantPast
    private static let skippedKey = "beenThere.skipped"
    private var skipped: [String] = UserDefaults.standard.stringArray(forKey: BeenThere.skippedKey) ?? []

    /// Asks for what's around you, again only once you've moved 400 m or an hour has gone by.
    func load(_ store: Store) async {
        if AppConfig.demo {
            guard spots.isEmpty else { return }
            let mine = Set(store.visits.map { Outlet.key($0.place) })
            var seen = Set<String>()
            spots = store.friendVisits.filter { !mine.contains(Outlet.key($0.place)) && seen.insert($0.place.id).inserted }.prefix(4).enumerated().map { i, v in
                Spot(place: PlaceDTO(v.place), friends: [Social.Person(id: v.friend.id, name: v.friend.name, avatarVersion: v.friend.avatarVersion, verdict: v.rating.rawValue)],
                     best: v.rating.rawValue, distanceM: 180 + i * 240)
            }
            return
        }
        guard API.token != nil, !store.friends.isEmpty, let c = await Here.shared.coordinate(ask: false) else { return }
        if let a = askedAt, Date.now.timeIntervalSince(asked) < 3600,
           CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) < 400 { return }
        struct R: Decodable { let places: [Spot] }
        let who = store.owner
        // Two decimals is about a kilometre: the neighbourhood, never exactly where you are. Distances are worked out here.
        let q = ["lat": String(format: "%.2f", c.latitude), "lng": String(format: "%.2f", c.longitude), "km": "2.5"]
        guard let r: R = try? await API.call("GET", "/friends/nearby", query: q), store.owner == who, API.token != nil else { return }
        askedAt = c; asked = .now
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let near = r.places.map { s in
            Spot(place: s.place, friends: s.friends, best: s.best,
                 distanceM: Int(here.distance(from: CLLocation(latitude: s.place.lat ?? 0, longitude: s.place.lng ?? 0))))
        }
        .filter { $0.distanceM <= 1600 }.sorted { $0.distanceM < $1.distanceM }
        withAnimation(.easeOut(duration: 0.25)) { spots = near }
    }

    /// What's left to ask about: not logged since, not skipped, not shut for good.
    func open(_ store: Store) -> [Spot] {
        guard !spots.isEmpty else { return [] }
        let mine = Set(store.visits.map { Outlet.key($0.place) })
        return spots.filter { !skipped.contains($0.id) && !mine.contains(Outlet.key($0.place.place)) && !ClosedPlaces.shared.isClosed($0.place.place) }
    }

    func skip(_ s: Spot) {
        objectWillChange.send()
        skipped.append(s.id)
        if skipped.count > 400 { skipped.removeFirst(skipped.count - 400) }
        UserDefaults.standard.set(skipped, forKey: Self.skippedKey)
    }

    /// Sign-out: these were the last person's friends and answers.
    func reset() {
        spots = []; skipped = []; askedAt = nil; asked = .distantPast
        UserDefaults.standard.removeObject(forKey: Self.skippedKey)
    }
}

/// One spot at a time: where, who's been, the five verdicts, and "Not yet".
struct BeenThereCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var been = BeenThere.shared
    @State private var taps = 0

    var body: some View {
        let open = been.open(store)
        Group {
            if let s = open.first {
                VStack(alignment: .leading, spacing: 14) {
                    EmberTitle(title: String(localized: "Been there?"), count: open.count > 1 ? String(localized: "\(open.count) near you") : nil)
                    VStack(alignment: .leading, spacing: 14) {
                        NavigationLink(value: Route.place(s.place.place)) {
                            HStack(spacing: 14) {
                                PlaceThumb(place: s.place.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 64, height: 64)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(s.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
                                    Text([loc(s.place.place.realCuisine ?? s.place.experience.single), Self.distance(s.distanceM)].joined(separator: " · "))
                                        .font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                                    HStack(spacing: 6) {
                                        FaceStack(people: s.friends.map(\.friend), size: 22)
                                        Text(Self.who(s)).font(Typo.caption).foregroundStyle(Ember.kicker).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        HStack(alignment: .top, spacing: 4) {
                            ForEach(Rating.allCases.reversed()) { r in
                                Button { taps += 1; log(s, r) } label: {
                                    VStack(spacing: 6) {
                                        RatingMark(rating: r, size: 40)
                                        Text(r.short).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 60).contentShape(Rectangle())
                                }
                                .buttonStyle(.pressable)
                                .accessibilityLabel("\(s.place.name): \(r.word)")
                                .accessibilityHint("Logs it today")
                            }
                        }
                        Button { withAnimation(.easeOut(duration: 0.25)) { been.skip(s) } } label: { Text("Not yet") }
                            .buttonStyle(GlassButtonStyle(height: 40, wide: true))
                    }
                    .padding(16)
                    .emberSurface(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .id(s.id)
                    .transition(.opacity)
                }
                .sensoryFeedback(.success, trigger: taps)
            }
        }
    }

    private func log(_ s: BeenThere.Spot, _ r: Rating) {
        withAnimation(.easeOut(duration: 0.25)) {
            store.undoable(String(localized: "\(s.place.name) logged: \(r.word)")) { Trips.quickRate(s.place.place, r, on: .now, notify: false) }
        }
    }

    static func distance(_ m: Int) -> String { m < 1000 ? String(localized: "\(max(50, (m / 50) * 50)) m away") : String(localized: "\(String(format: "%.1f", Double(m) / 1000)) km away") }
    static func who(_ s: BeenThere.Spot) -> String {
        let n = s.friends.map(\.first)
        switch n.count {
        case 0: return String(localized: "A friend's been")
        case 1: return String(localized: "\(n[0])'s been")
        case 2: return String(localized: "\(n[0]) and \(n[1]) have been")
        default: return String(localized: "\(n[0]) and \(n.count - 1) others have been")
        }
    }
}
