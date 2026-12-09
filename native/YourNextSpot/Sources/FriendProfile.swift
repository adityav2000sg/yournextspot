import SwiftUI
import MapKit

// MARK: - A friend's profile: who they are as an eater, their numbers, their cities, favourites and recent spots.
// From GET /friends/:id/profile. Until that answers (or if it can't), we build what we can from the feed on this phone.

struct FriendProfile: Decodable {
    struct Stats: Decodable { let spots: Int; let visits: Int; let cities: Int; let thisMonthSpots: Int; let since: Date? }
    struct CityRow: Decodable, Hashable { let name: String; let country: String?; let spots: Int }
    struct TypeInfo: Decodable { let key: String; let name: String; let card: ArchetypeStore.Archetype.Card? }
    struct Item: Decodable {
        let visitId: String
        let place: PlaceDTO
        let verdict: Int
        let note: String?
        let visitDate: Date
        let createdAt: Date
    }
    let friend: Friend
    let sharing: Bool
    let stats: Stats?
    let cities: [CityRow]?
    let type: TypeInfo?
    let favourites: [PlaceDTO]?
    let visits: [Item]?

    /// The visits as the app's own type.
    func friendVisits() -> [FriendVisit] {
        (visits ?? []).map {
            FriendVisit(id: $0.visitId, friend: friend, place: $0.place.place, visitDate: $0.visitDate, createdAt: $0.createdAt,
                        rating: Rating(rawValue: $0.verdict) ?? .solid, note: $0.note ?? "")
        }
    }
}

/// What a profile screen shows, from the server or, failing that, from the feed already on the phone.
struct FriendSummary {
    let friend: Friend
    let sharing: Bool
    let spots: Int, cities: Int, monthSpots: Int
    let since: Date?
    let cityRows: [FriendProfile.CityRow]
    let type: FriendProfile.TypeInfo?
    let favourites: [Place]
    let visits: [FriendVisit]
    /// True when this came from the feed on the phone, which only holds their latest few.
    let partial: Bool

    init(_ p: FriendProfile) {
        friend = p.friend; sharing = p.sharing
        spots = p.stats?.spots ?? 0; cities = p.stats?.cities ?? 0; monthSpots = p.stats?.thisMonthSpots ?? 0
        since = p.stats?.since
        cityRows = (p.cities ?? []).sorted { $0.spots > $1.spots }
        type = p.type
        favourites = (p.favourites ?? []).map(\.place)
        visits = p.friendVisits().sorted { $0.visitDate > $1.visitDate }
        partial = false
    }

    @MainActor
    init(local friend: Friend, store: Store) {
        self.friend = friend
        sharing = true
        let vs = store.friendVisits.filter { $0.friend.id == friend.id }.sorted { $0.visitDate > $1.visitDate }
        visits = vs
        spots = Set(vs.map { Outlet.key($0.place) }).count
        let groups = Dictionary(grouping: vs.filter { $0.place.cityKey != "Elsewhere" }, by: \.place.cityKey)
        cityRows = groups.map { FriendProfile.CityRow(name: $0.key, country: $0.value.first?.place.country, spots: Set($0.value.map { Outlet.key($0.place) }).count) }
            .sorted { $0.spots > $1.spots }
        cities = cityRows.count
        monthSpots = Set(vs.filter { Calendar.current.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.map { Outlet.key($0.place) }).count
        since = vs.last?.visitDate
        type = nil
        var seen = Set<String>()
        favourites = vs.filter { $0.rating == .obsessed }.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
        partial = true
    }
}

@MainActor
final class FriendProfiles: ObservableObject {
    static let shared = FriendProfiles()
    @Published private(set) var loaded: [String: FriendSummary] = [:]
    private var fetchedAt: [String: Date] = [:]

    func summary(_ f: Friend, store: Store) -> FriendSummary { loaded[f.id] ?? FriendSummary(local: f, store: store) }

    /// Sign-out: these were the last person's friends.
    func reset() { loaded = [:]; fetchedAt = [:] }

    func load(_ f: Friend, force: Bool = false) async {
        guard API.token != nil, !AppConfig.demo else { return }
        if !force, let t = fetchedAt[f.id], Date.now.timeIntervalSince(t) < 300 { return }
        do {
            let p: FriendProfile = try await API.call("GET", "/friends/\(f.id)/profile", query: ["tz": TimeZone.current.identifier])
            loaded[f.id] = FriendSummary(p)
            fetchedAt[f.id] = .now
        } catch {
            // Offline, not friends any more, or a server without profiles yet: the screen shows what the feed has.
        }
    }

    /// Everyone at once, for the league's all-time numbers.
    func loadAll(_ friends: [Friend]) async {
        await withTaskGroup(of: Void.self) { g in
            for f in friends { g.addTask { await self.load(f) } }
        }
    }
}

struct FriendProfileView: View {
    let friend: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var profiles = FriendProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    @State private var reporting = false
    @State private var blocking = false
    /// The city pill that's on: nil is Everywhere. Filters the map, Obsessed with and Recent spots.
    @State private var city: String?

    /// Is this place in the chosen city? The server names cities as they were logged; the phone's own copy uses cityKey.
    private func inCity(_ p: Place) -> Bool {
        guard let city else { return true }
        let k = city.trimmingCharacters(in: .whitespaces).lowercased()
        return p.city.trimmingCharacters(in: .whitespaces).lowercased() == k || p.cityKey.lowercased() == k
    }

    var body: some View {
        let s = profiles.summary(friend, store: store)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(s)
                if !store.friends.contains(where: { $0.id == friend.id }) && !store.friends.isEmpty {
                    note("You're not friends any more, so their spots are hidden.")
                } else if !s.sharing {
                    note("Keeps their visits to themselves.")
                } else {
                    stats(s)
                    if !s.visits.isEmpty { mapCard(s) }
                    if s.cityRows.count > 1 { citiesRow(s) }
                    if s.favourites.contains(where: inCity) { favourites(s) }
                    recent(s)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 32)
        }
        .background(Theme.ground)
        .navigationTitle(friend.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if store.friends.contains(where: { $0.id == friend.id }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Report", systemImage: "flag") { reporting = true }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Report or block \(friend.name)")
                }
            }
        }
        .confirmationDialog("What's wrong with \(friend.name)'s account?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                Button(label) { Task { await store.report(visit: nil, user: friend, reason: reason) } }
            }
        }
        .confirmationDialog("Block \(friend.name)? You'll stop being friends and won't see each other's visits.", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await store.block(friend); dismiss() } }
        }
        .task { await profiles.load(friend) }
        .refreshable { await profiles.load(friend, force: true) }
    }

    private func header(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Avatar(friend: friend, size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(friend.name).font(Typo.display(28)).lineLimit(2).minimumScaleFactor(0.7)
                    if let since = s.since, !s.partial {
                        Text("On Chili since \(since.formatted(.dateTime.month(.wide).year()))").font(Typo.secondary).foregroundStyle(.secondary)
                    }
                }
            }
            if let t = s.type {
                let f = CardFinish.of(t.key, card: t.card)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(height: 12)
                        Text("Eating type").font(.system(.caption, weight: .semibold))
                    }
                    .foregroundStyle(f.sub)
                    Text(t.name).font(Typo.display(24)).foregroundStyle(f.ink)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { f.background(endRadius: 180) }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .padding(.top, 8)
    }

    private func stats(_ s: FriendSummary) -> some View {
        HStack(spacing: 0) {
            stat(s.spots, s.spots == 1 ? "spot" : "spots")
            Divider().frame(height: 34)
            stat(s.cities, s.cities == 1 ? "city" : "cities")
            Divider().frame(height: 34)
            stat(s.monthSpots, "this month")
        }
        .padding(.vertical, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if s.partial {
                Text("From their latest posts").font(.caption2).foregroundStyle(.tertiary).padding(.leading, 14).offset(y: 18)
            }
        }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(n.formatted()).font(Typo.display(26)).foregroundStyle(Theme.ink)
            Text(label).font(Typo.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func mapCard(_ s: FriendSummary) -> some View {
        var seen = Set<String>()
        let pins = s.visits.filter { inCity($0.place) }.compactMap { seen.insert($0.place.id).inserted ? $0 : nil }
        // Framed on their busiest city, so one trip abroad doesn't zoom out to the planet.
        let main = Dictionary(grouping: pins, by: \.place.cityKey).max { $0.value.count < $1.value.count }?.value ?? pins
        let lats = main.map(\.place.lat), lngs = main.map(\.place.lng)
        let span = max(0.04, min(40, max((lats.max() ?? 0) - (lats.min() ?? 0), (lngs.max() ?? 0) - (lngs.min() ?? 0)) * 1.5))
        let centre = CLLocationCoordinate2D(latitude: ((lats.max() ?? 0) + (lats.min() ?? 0)) / 2, longitude: ((lngs.max() ?? 0) + (lngs.min() ?? 0)) / 2)
        return Map(initialPosition: .region(MKCoordinateRegion(center: centre, span: .init(latitudeDelta: span, longitudeDelta: span)))) {
            ForEach(pins) { v in
                Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .center) { Pin(experience: v.place.experience) }
                    .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
        // A new city frames the map afresh.
        .id(city ?? "")
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    /// Their cities as a filter: Everywhere first, then each city. The one that's on is filled in burgundy.
    private func citiesRow(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Cities")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    cityPill("Everywhere", flag: "", spots: s.spots, on: city == nil) { city = nil }
                    ForEach(s.cityRows, id: \.self) { c in
                        cityPill(c.name, flag: City.flag(c.country ?? ""), spots: c.spots, on: city == c.name) {
                            city = city == c.name ? nil : c.name
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
        .sensoryFeedback(.selection, trigger: city)
    }

    private func cityPill(_ name: String, flag: String, spots: Int, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            HStack(spacing: 5) {
                if !flag.isEmpty { Text(flag) }
                Text(name).font(.system(.subheadline, weight: .semibold))
                Text(spots.formatted()).font(.system(.footnote, weight: .medium)).opacity(on ? 0.85 : 0.6)
            }
            .foregroundStyle(on ? Theme.onPrimary : Theme.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .background(on ? Theme.primary : Theme.card, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(name), \(spots) \(spots == 1 ? "spot" : "spots")")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func favourites(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Obsessed with")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(s.favourites.filter(inCity).prefix(12)) { p in
                        NavigationLink(value: Route.place(p)) { WantCard(place: p) }.buttonStyle(.pressable)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func recent(_ s: FriendSummary) -> some View {
        let visits = s.visits.filter { inCity($0.place) }
        return VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: city.map { "Recent in \($0)" } ?? "Recent spots")
            if visits.isEmpty {
                Text("Nothing logged yet.").font(Typo.secondary).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    let shown = showAll ? visits : Array(visits.prefix(8))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, v in
                        if i > 0 { Divider().padding(.leading, 60) }
                        NavigationLink(value: Route.place(v.place)) { CompactVisitRow(visit: v) }.buttonStyle(.plain)
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                if visits.count > 8 && !showAll {
                    Button("Show all \(visits.count)") { withAnimation(.snappy) { showAll = true } }
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText).frame(minHeight: 44)
                }
            }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(Typo.body).foregroundStyle(.secondary)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// One friend visit as a single line: thumbnail, place, verdict badge, when. Tap for the place.
struct CompactVisitRow: View {
    let visit: FriendVisit
    var showName = false
    var body: some View {
        HStack(spacing: 12) {
            PlaceThumb(place: visit.place, size: CGSize(width: 96, height: 96), corner: 10).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(showName ? "\(visit.friend.name.split(separator: " ").first.map(String.init) ?? visit.friend.name) · \(visit.place.name)" : visit.place.name)
                    .font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 5) {
                    RatingMark(rating: visit.rating, size: 14)
                    Text(visit.rating.word).font(Typo.caption.weight(.medium)).foregroundStyle(Theme.ink)
                    Text("· \(visit.place.city.ifEmpty(visit.place.area))").font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text(visit.when).font(Typo.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
