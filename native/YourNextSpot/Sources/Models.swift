import SwiftUI
import CoreLocation

// MARK: - Three experiences

enum Experience: String, CaseIterable, Identifiable, Hashable, Codable {
    case restaurant, coffee, bar
    var id: String { rawValue }

    var name: String {
        switch self { case .restaurant: "Restaurants"; case .coffee: "Coffee"; case .bar: "Bars" }
    }
    var single: String {
        switch self { case .restaurant: "Restaurant"; case .coffee: "Café"; case .bar: "Bar" }
    }
    var icon: String {
        switch self { case .restaurant: "fork.knife"; case .coffee: "cup.and.saucer.fill"; case .bar: "wineglass.fill" }
    }
    var color: Color {
        switch self { case .restaurant: Theme.restaurant; case .coffee: Theme.coffee; case .bar: Theme.bar }
    }
    /// Tags that make sense anywhere in the world, at any hour, for any kind of spot (drive-thrus and kiosks included).
    var vibes: [String] {
        switch self {
        case .restaurant: ["Date night", "With family", "With friends", "Solo", "Work meal", "Celebration", "Hidden gem", "Worth the wait", "Great service", "Great value", "Splurge", "Takeaway"]
        case .coffee: ["Great coffee", "Good food", "Quiet", "Buzzy", "Good for working", "Grab and go", "Drive-thru", "Outdoor seats", "Open late", "Great value"]
        case .bar: ["Cocktails", "Wine", "Beer", "Alcohol-free options", "Good food", "Rooftop", "Live music", "Buzzy", "Quiet", "Open late", "Great value"]
        }
    }

    struct Question: Hashable {
        let key: String          // stored with the visit
        let label: String
        let placeholder: String
        var legacy: [String] = [] // keys older builds saved this answer under
    }

    /// The two questions every visit asks. Same shape everywhere, so they hold up in any country and any kind of spot.
    var questions: [Question] {
        let cost = Question(key: "cost", label: "What did it cost?", placeholder: "Roughly, in whatever you paid in", legacy: ["The damage"])
        switch self {
        case .restaurant: return [Question(key: "order", label: "What did you order?", placeholder: "The dish you'd fight someone for", legacy: ["The dish"]), cost]
        case .coffee: return [Question(key: "order", label: "What did you order?", placeholder: "Flat white, iced latte, karak, a croissant…", legacy: ["Your order"]), cost]
        case .bar: return [Question(key: "order", label: "What were you drinking?", placeholder: "Negroni, a pint, something alcohol-free…", legacy: ["Your poison"]), cost]
        }
    }

    /// A readable label for an answer key, including ones saved by older builds.
    static func answerLabel(_ key: String) -> String {
        switch key {
        case "order": "Ordered"
        case "cost": "Cost"
        case "costTable": "Whole table"
        case "The dish", "Your order", "Your poison": "Ordered"
        case "The damage": "Cost"
        default: key.hasSuffix("?") ? String(key.dropLast()) : key
        }
    }

    /// Six slots that cover the whole day, 3am included. Restaurants name them by meal.
    var moments: [String] {
        switch self {
        case .restaurant: ["Breakfast", "Brunch", "Lunch", "Afternoon", "Dinner", "Late night"]
        case .coffee, .bar: ["Early morning", "Morning", "Midday", "Afternoon", "Evening", "Late night"]
        }
    }

    /// The moment that matches a time of day: 5–9, 9–12, 12–3, 3–6, 6–10, then late night until 5am.
    func moment(at date: Date) -> String {
        let h = Calendar.current.component(.hour, from: date)
        let slot = h >= 5 && h < 9 ? 0 : h >= 9 && h < 12 ? 1 : h >= 12 && h < 15 ? 2 : h >= 15 && h < 18 ? 3 : h >= 18 && h < 22 ? 4 : 5
        return moments[slot]
    }

    /// The moment to preselect, based on the time now.
    var defaultMoment: String { moment(at: .now) }
}

// MARK: - Places and visits

struct Place: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var experience: Experience
    var cuisine: String
    var area: String
    var price: String = ""
    var lat: Double
    var lng: Double
    /// City name as Apple Maps gives it, e.g. "London". Cities group by this.
    var city: String = ""
    /// ISO country code, for the flag.
    var country: String = ""
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
    static func == (a: Place, b: Place) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
    /// A cuisine worth showing (Apple's generic category isn't one).
    var realCuisine: String? {
        let c = cuisine.trimmingCharacters(in: .whitespaces)
        return c.isEmpty || Experience.allCases.contains { $0.single == c } ? nil : c
    }
    var subtitle: String { [realCuisine, area.isEmpty ? nil : area].compactMap { $0 }.joined(separator: " · ").ifEmpty(city) }
}

struct Visit: Identifiable, Hashable, Codable {
    var id: String              // our client key, stable across devices
    var place: Place
    var visitDate: Date
    var moment: String
    var rating: Rating
    var rank: Int?
    var vibes: [String]
    var answers: [String: String]
    var note: String
    var with: [String]
    var photoFiles: [String] = []

    var date: String { visitDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    /// The answer to one of the experience's questions, wherever an older build may have saved it.
    func answer(_ key: String) -> String? {
        let q = place.experience.questions.first { $0.key == key }
        for k in [key] + (q?.legacy ?? []) {
            if let a = answers[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty { return a }
        }
        return nil
    }
    var order: String? { answer("order") }
    var photos: Int { photoFiles.count }
    static func == (a: Visit, b: Visit) -> Bool { a.id == b.id && a.rating == b.rating && a.photoFiles == b.photoFiles && a.note == b.note }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Friend: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    /// Set when they've added a profile photo; changes whenever they change it.
    var avatarVersion: Int64? = nil
    var initials: String { String(name.prefix(1)).uppercased() }
    var hue: Double { Double(abs(id.hashValue % 1000)) / 1000 }
}

struct FriendVisit: Identifiable, Codable {
    let id: String
    let friend: Friend
    let place: Place
    let visitDate: Date
    let createdAt: Date
    let rating: Rating
    let note: String
    var when: String {
        let days = Calendar.current.dateComponents([.day], from: createdAt, to: .now).day ?? 0
        if days < 1 { return createdAt.formatted(.relative(presentation: .named, unitsStyle: .wide)) }
        if days < 7 { return createdAt.formatted(.dateTime.weekday(.abbreviated)) }
        return createdAt.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// Your own collections, like saved folders on Instagram.
struct SpotList: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var emoji: String
    var places: [Place]
    var placeIDs: [String] { places.map(\.id) }
}

struct AreaStamp: Identifiable {
    var id: String { city + area }
    let area: String
    let city: String
    let date: String
    let earned: Date
    let spots: Int
    let experience: Experience
}

/// Food and drink spots in a city, from our index (OpenStreetMap counts, cached on the server).
struct CityIndex: Codable, Hashable {
    var restaurant: Int, coffee: Int, bar: Int
    var total: Int { restaurant + coffee + bar }
    func count(_ e: Experience?) -> Int {
        switch e { case nil: total; case .restaurant: restaurant; case .coffee: coffee; case .bar: bar }
    }
}

/// A city you eat in. Cities come from where you've logged spots; search works anywhere Apple Maps does.
struct City: Identifiable, Hashable {
    let id: String
    let name: String
    let flag: String
    let lat: Double, lng: Double
    let span: Double
    var center: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
    static func == (a: City, b: City) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static let anywhere = City(id: "", name: "Anywhere", flag: "", lat: 25, lng: 10, span: 90)

    static func flag(_ code: String) -> String {
        guard code.count == 2 else { return "" }
        return code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}

extension Place {
    /// Which city a spot belongs to. Apple sometimes gives no city for a place (a highway service stop, a
    /// private address), and a spot with no city used to belong to no city at all, so it showed up nowhere.
    var cityKey: String { city.ifEmpty(area.ifEmpty("Elsewhere")) }
}

// MARK: - The store: local first, synced to the server when signed in

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var visits: [Visit] = []      // newest first
    @Published private(set) var wantToGo: [Place] = []
    @Published private(set) var lists: [SpotList] = []
    @Published private(set) var friends: [Friend] = []
    @Published private(set) var incoming: [Friend] = []
    @Published private(set) var friendVisits: [FriendVisit] = []
    @Published private(set) var blocked: [Friend] = []
    @Published private(set) var indexes: [String: CityIndex] = [:]
    @Published private(set) var rankings: [String: [String]] = [:]   // experience → place ids, best first
    @Published var cityID: String = Launch.value("-city") ?? UserDefaults.standard.string(forKey: "city") ?? "" {
        didSet { UserDefaults.standard.set(cityID, forKey: "city") }
    }
    @Published private(set) var syncing = false
    @Published var banner: String?

    private var pending: [PendingOp] = []
    private let demo = AppConfig.demo

    static let hitListKey = "hit-list"

    private init() {
        if demo { Sample.load(into: self) } else { load() }
    }

    // MARK: Reading

    var places: [Place] {
        var seen = Set<String>(), out: [Place] = []
        for p in visits.map(\.place) + wantToGo + lists.flatMap(\.places) where seen.insert(p.id).inserted { out.append(p) }
        return out
    }
    func place(_ id: String) -> Place? { places.first { $0.id == id } }
    func visits(at p: Place) -> [Visit] { visits.filter { $0.place.id == p.id } }
    func visited(_ p: Place) -> Bool { visits.contains { $0.place.id == p.id } }
    func isSaved(_ p: Place) -> Bool { wantToGo.contains(p) || lists.contains { $0.placeIDs.contains(p.id) } }
    /// Spots you've been, counting a brand with several outlets once.
    var spotCount: Int { Set(visits.map { Outlet.key($0.place) }).count }

    /// Cities you've logged or saved spots in, busiest first.
    var cities: [City] {
        let all = visits.map(\.place) + wantToGo
        let groups = Dictionary(grouping: all, by: \.cityKey)
        let made = groups.map { name, ps -> (City, Int) in
            let lats = ps.map(\.lat), lngs = ps.map(\.lng)
            let span = max(0.05, min(0.6, max((lats.max()! - lats.min()!), (lngs.max()! - lngs.min()!)) * 1.3))
            let c = City(id: name, name: name, flag: City.flag(ps.first { !$0.country.isEmpty }?.country ?? ""),
                         lat: (lats.max()! + lats.min()!) / 2, lng: (lngs.max()! + lngs.min()!) / 2, span: span)
            return (c, visits.filter { $0.place.cityKey == name }.count)
        }
        let sorted = made.sorted { $0.1 > $1.1 }.map(\.0)
        return sorted.isEmpty ? [.anywhere] : sorted
    }
    var city: City { cities.first { $0.id == cityID } ?? cities[0] }
    var cityVisits: [Visit] { visits.filter { $0.place.cityKey == city.id } }
    var cityWants: [Place] { wantToGo.filter { $0.cityKey == city.id || city.id.isEmpty } }
    func city(for p: Place) -> City { cities.first { $0.id == p.cityKey } ?? City(id: p.cityKey, name: p.cityKey, flag: City.flag(p.country), lat: p.lat, lng: p.lng, span: 0.1) }
    func spots(in c: City) -> Int { Set(visits.filter { $0.place.cityKey == c.id }.map { Outlet.key($0.place) }).count }

    /// Visits this month, wherever they were.
    var monthCount: Int { visits.filter { Calendar.current.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.count }
    /// The cities Home isn't framed on, busiest first: what the strip under the map offers.
    var otherCities: [City] { cities.filter { $0.id != city.id } }
    /// One pin per place, everywhere you've been or want to go: what the maps draw.
    var allPins: (visited: [Place], wants: [Place]) {
        var seen = Set<String>()
        let visited = visits.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
        return (visited, wantToGo.filter { !seen.contains($0.id) })
    }
    /// A frame that holds every spot you have, for the whole-world view.
    var worldFrame: (centre: CLLocationCoordinate2D, span: Double) {
        let ps = visits.map(\.place) + wantToGo
        guard let latMin = ps.map(\.lat).min(), let latMax = ps.map(\.lat).max(),
              let lngMin = ps.map(\.lng).min(), let lngMax = ps.map(\.lng).max() else { return (City.anywhere.center, City.anywhere.span) }
        let span = max(0.08, min(140, max(latMax - latMin, lngMax - lngMin) * 1.4))
        return (.init(latitude: (latMax + latMin) / 2, longitude: (lngMax + lngMin) / 2), span)
    }

    /// Area stamps: earned with your first spot in a neighbourhood.
    var stamps: [AreaStamp] {
        let named = visits.compactMap { v in v.place.areaName.map { (visit: v, area: $0) } }
        let groups = Dictionary(grouping: named, by: { $0.visit.place.city + "|" + $0.area })
        return groups.values.compactMap { rows -> AreaStamp? in
            let vs = rows.map(\.visit)
            guard let first = vs.min(by: { $0.visitDate < $1.visitDate }), let area = rows.first?.area else { return nil }
            return AreaStamp(area: area, city: first.place.city,
                             date: first.visitDate.formatted(.dateTime.month(.abbreviated).year()), earned: first.visitDate,
                             spots: Set(vs.map(\.place.id)).count, experience: first.place.experience)
        }
        .sorted { $0.earned > $1.earned }
    }

    /// Your places of one kind, best first (Beli-style ranking, falling back to verdicts).
    func ranked(_ e: Experience) -> [Place] {
        // One entry per brand: several outlets of the same place rank once, shown as the one you went to last.
        let mine = visits.filter { $0.place.experience == e }.sorted { $0.visitDate > $1.visitDate }
        var best: [String: (Place, Rating)] = [:]
        for v in mine {
            let k = Outlet.key(v.place)
            if let b = best[k] { if b.1.rawValue < v.rating.rawValue { best[k] = (b.0, v.rating) } } else { best[k] = (v.place, v.rating) }
        }
        let order = rankings[e.rawValue] ?? []
        var placed = Set<String>(), ranked: [Place] = []
        for id in order {
            guard let p = mine.first(where: { $0.place.id == id })?.place else { continue }
            let k = Outlet.key(p)
            if placed.insert(k).inserted, let b = best[k] { ranked.append(b.0) }
        }
        // Same verdict? Then by name, so the order is the same every time (a dictionary has no order of its own).
        let rest = best.filter { !placed.contains($0.key) }.values
            .sorted { $0.1.rawValue != $1.1.rawValue ? $0.1.rawValue > $1.1.rawValue : $0.0.name < $1.0.name }.map(\.0)
        return ranked + rest
    }

    // MARK: Writing (always local first, then queued for sync)

    /// Saves a visit. Returns facts for the celebration screen.
    @discardableResult
    func log(_ visit: Visit, rankPosition: Int?) -> LogResult {
        let area = visit.place.areaName
        let newArea = area != nil && !visits.contains { $0.place.cityKey == visit.place.cityKey && $0.place.areaName == area && $0.id != visit.id }
        // Another outlet of a place you've been is "back again", at a new location, not a new spot.
        let firstTime = !visits.contains { Outlet.same($0.place, visit.place) && $0.id != visit.id }
        let newOutlet = !firstTime && !visits.contains { $0.place.id == visit.place.id && $0.id != visit.id }
        visits.removeAll { $0.id == visit.id }
        visits.append(visit)
        visits.sort { $0.visitDate > $1.visitDate }
        if let rankPosition {
            var order = ranked(visit.place.experience).filter { !Outlet.same($0, visit.place) }.map(\.id)
            order.insert(visit.place.id, at: min(rankPosition, order.count))
            rankings[visit.place.experience.rawValue] = order
        }
        if wantToGo.contains(visit.place) { setHitList(visit.place, on: false) }
        if cityID.isEmpty || !cities.contains(where: { $0.id == cityID }) { cityID = visit.place.cityKey }
        enqueue(.putVisit(visit.id))
        Trips.shared.logged(visit.place)
        let month = Calendar.current.dateComponents([.year, .month], from: .now)
        let thisMonth = visits.filter { Calendar.current.dateComponents([.year, .month], from: $0.visitDate) == month }.count
        return LogResult(spotNumber: spotCount, newArea: newArea, firstTime: firstTime, visitsThisMonth: thisMonth, newOutlet: newOutlet)
    }

    /// Makes one of a visit's photos its cover (the first), the one on its card and its poster.
    func setCover(_ file: String, of visitID: String) {
        guard let i = visits.firstIndex(where: { $0.id == visitID }),
              let j = visits[i].photoFiles.firstIndex(of: file), j > 0 else { return }
        visits[i].photoFiles.remove(at: j)
        visits[i].photoFiles.insert(file, at: 0)
        save()
    }

    func deleteVisit(_ v: Visit) {
        visits.removeAll { $0.id == v.id }
        Photos.delete(v.photoFiles)
        enqueue(.deleteVisit(v.id))
    }

    /// Gives a place a better neighbourhood name everywhere it's saved, and syncs what changed.
    func setArea(_ area: String, forPlace id: String) {
        for i in visits.indices where visits[i].place.id == id && visits[i].place.area != area {
            visits[i].place.area = area
            enqueue(.putVisit(visits[i].id))
        }
        if let i = wantToGo.firstIndex(where: { $0.id == id }), wantToGo[i].area != area {
            wantToGo[i].area = area
            enqueue(.putList(Self.hitListKey))
        }
        for i in lists.indices {
            guard let j = lists[i].places.firstIndex(where: { $0.id == id }), lists[i].places[j].area != area else { continue }
            lists[i].places[j].area = area
            enqueue(.putList(lists[i].id))
        }
    }

    func setHitList(_ p: Place, on: Bool) {
        if on { if !wantToGo.contains(p) { wantToGo.insert(p, at: 0) } } else { wantToGo.removeAll { $0 == p } }
        enqueue(.putList(Self.hitListKey))
    }

    func toggle(_ p: Place, in list: SpotList) {
        guard let i = lists.firstIndex(where: { $0.id == list.id }) else { return }
        if let j = lists[i].places.firstIndex(of: p) { lists[i].places.remove(at: j) } else { lists[i].places.append(p) }
        enqueue(.putList(list.id))
    }

    func addList(_ name: String, emoji: String, with p: Place) {
        let l = SpotList(id: "list-" + UUID().uuidString.prefix(12).lowercased(), name: name, emoji: emoji, places: [p])
        lists.insert(l, at: 0)
        enqueue(.putList(l.id))
    }

    func deleteList(_ l: SpotList) {
        lists.removeAll { $0.id == l.id }
        enqueue(.deleteList(l.id))
    }

    // MARK: Friends and safety

    func acceptInvite(_ code: String) async -> String? {
        struct Body: Encodable { let code: String }
        struct R: Decodable { let friend: Friend }
        do {
            let r: R = try await API.call("POST", "/friends/invite", body: Body(code: code))
            await pullFriends()
            return "You and \(r.friend.name) are now friends."
        } catch { return error.localizedDescription }
    }

    func acceptRequest(_ f: Friend) async {
        _ = try? await API.call("POST", "/friends/\(f.id)/accept", as: API.Empty.self)
        await pullFriends()
    }

    func removeFriend(_ f: Friend) async {
        friends.removeAll { $0.id == f.id }
        friendVisits.removeAll { $0.friend.id == f.id }
        _ = try? await API.call("DELETE", "/friends/\(f.id)", as: API.Empty.self)
        save()
    }

    func block(_ f: Friend) async {
        friends.removeAll { $0.id == f.id }
        friendVisits.removeAll { $0.friend.id == f.id }
        if !blocked.contains(f) { blocked.append(f) }
        save()
        _ = try? await API.call("POST", "/blocks/\(f.id)", as: API.Empty.self)
        banner = "Blocked \(f.name). They can't see your visits and you won't see theirs."
    }

    func unblock(_ f: Friend) async {
        blocked.removeAll { $0.id == f.id }
        save()
        _ = try? await API.call("DELETE", "/blocks/\(f.id)", as: API.Empty.self)
    }

    func report(visit: FriendVisit?, user: Friend?, reason: String) async {
        struct Body: Encodable { let visitId: String?; let userId: String?; let reason: String }
        do {
            let _: API.Empty = try await API.call("POST", "/reports", body: Body(visitId: visit?.id, userId: user?.id, reason: reason))
            if let visit { friendVisits.removeAll { $0.id == visit.id } }
            banner = "Thanks. We'll look at it within 24 hours."
        } catch { banner = error.localizedDescription }
    }

    // MARK: City index (how much of a city you've covered)

    func loadIndex(for c: City) async {
        guard !demo, !c.id.isEmpty, indexes[c.id] == nil else { return }
        struct R: Decodable { let index: CityIndex }
        if let r: R = try? await API.call("GET", "/index", query: ["name": c.name, "lat": "\(c.lat)", "lng": "\(c.lng)"]) {
            indexes[c.id] = r.index
            save()
        }
    }

    // MARK: Sync

    private enum PendingOp: Codable, Equatable {
        case putVisit(String), deleteVisit(String), putList(String), deleteList(String)
        var target: String {
            switch self { case .putVisit(let id), .deleteVisit(let id): "v:" + id; case .putList(let id), .deleteList(let id): "l:" + id }
        }
    }

    private func enqueue(_ op: PendingOp) {
        pending.removeAll { $0.target == op.target }
        pending.append(op)
        save()
        Task { await flush() }
    }

    /// Pushes queued changes. Safe to call any time; does nothing offline or signed out.
    func flush() async {
        guard !demo, API.token != nil, !syncing else { return }
        syncing = true
        defer { syncing = false; save() }
        while let op = pending.first {
            do {
                switch op {
                case .putVisit(let id):
                    if let v = visits.first(where: { $0.id == id }) { let _: API.Empty = try await API.call("PUT", "/visits/\(id)", body: VisitDTO(v)) }
                case .deleteVisit(let id):
                    let _: API.Empty = try await API.call("DELETE", "/visits/\(id)")
                case .putList(let id):
                    if let body = listBody(id) { let _: API.Empty = try await API.call("PUT", "/lists/\(id)", body: body) }
                case .deleteList(let id):
                    let _: API.Empty = try await API.call("DELETE", "/lists/\(id)")
                }
                pending.removeFirst()
            } catch APIError.server {
                pending.removeFirst()     // the server refused this one; don't block the rest
            } catch {
                return                    // offline or signed out: try again later
            }
        }
        Task { await PhotoSync.shared.run() }
    }

    /// Photos that came back from the account backup (a new phone or a reinstall).
    func attachPhotos(_ byVisit: [String: [String]]) {
        for (id, files) in byVisit {
            guard let i = visits.firstIndex(where: { $0.id == id }) else { continue }
            visits[i].photoFiles += files.filter { !visits[i].photoFiles.contains($0) }
        }
        save()
    }

    private func listBody(_ id: String) -> ListDTO? {
        if id == Self.hitListKey { return ListDTO(name: "Hit list", emoji: "📌", items: wantToGo.map { .init(placeKey: $0.id, place: .init($0)) }) }
        guard let l = lists.first(where: { $0.id == id }) else { return nil }
        return ListDTO(name: l.name, emoji: l.emoji, items: l.places.map { .init(placeKey: $0.id, place: .init($0)) })
    }

    /// After sign-in and on launch: push local changes, then take the server's copy.
    func pullEverything() async {
        guard !demo, API.token != nil else { return }
        await flush()
        let waiting = Set(pending.map(\.target))
        do {
            struct VR: Decodable { let visits: [VisitDTO.Out] }
            let vr: VR = try await API.call("GET", "/visits")
            let photoIndex = Dictionary(visits.map { ($0.id, $0.photoFiles) }, uniquingKeysWith: { a, _ in a })
            var merged = vr.visits.map { $0.visit(photos: photoIndex[$0.clientKey] ?? PhotoIndex.files(for: $0.clientKey)) }
            merged += visits.filter { waiting.contains("v:" + $0.id) && !merged.map(\.id).contains($0.id) }
            visits = merged.sorted { $0.visitDate > $1.visitDate }

            struct LR: Decodable { let lists: [ListDTO.Out] }
            let lr: LR = try await API.call("GET", "/lists")
            if !waiting.contains("l:" + Self.hitListKey) {
                wantToGo = lr.lists.first { $0.clientKey == Self.hitListKey }?.items.map { $0.place.place } ?? wantToGo
            }
            let local = lists.filter { waiting.contains("l:" + $0.id) }
            lists = lr.lists.filter { $0.clientKey != Self.hitListKey && !waiting.contains("l:" + $0.clientKey) }
                .map { SpotList(id: $0.clientKey, name: $0.name, emoji: $0.emoji ?? "✨", places: $0.items.map { $0.place.place }) } + local
            await pullFriends()
            rebuildRankings()
            save()
            await PhotoSync.shared.run(download: true)
        } catch APIError.unauthorized {
            Session.shared.signOut()
        } catch {}
    }

    func pullFriends() async {
        guard !demo, API.token != nil else { return }
        struct FR: Decodable { let friends: [Friend]; let incoming: [Friend] }
        struct Feed: Decodable { let items: [FeedItem] }
        struct BR: Decodable { let blocked: [Friend] }
        if let fr: FR = try? await API.call("GET", "/friends") { friends = fr.friends; incoming = fr.incoming }
        if let feed: Feed = try? await API.call("GET", "/feed") { friendVisits = feed.items.map(\.friendVisit) }
        if let br: BR = try? await API.call("GET", "/blocks") { blocked = br.blocked }
        save()
    }

    /// Rankings come back as numbers on each visit; turn them into an order.
    private func rebuildRankings() {
        for e in Experience.allCases where rankings[e.rawValue]?.isEmpty ?? true {
            let ranked = visits.filter { $0.place.experience == e && $0.rank != nil }.sorted { $0.rank! < $1.rank! }
            var seen = Set<String>()
            rankings[e.rawValue] = ranked.map(\.place.id).filter { seen.insert($0).inserted }
        }
    }

    /// Sign-out: forget this account's data on this phone (photos stay, in case you sign back in).
    func wipeLocal() {
        visits = []; wantToGo = []; lists = []; friends = []; incoming = []; friendVisits = []; blocked = []
        rankings = [:]; pending = []; cityID = ""
        try? FileManager.default.removeItem(at: Self.file)
    }

    // MARK: Persistence (a JSON file, protected by iOS file encryption)

    private struct Saved: Codable {
        var visits: [Visit], wantToGo: [Place], lists: [SpotList], friends: [Friend], incoming: [Friend]
        var friendVisits: [FriendVisit], blocked: [Friend], indexes: [String: CityIndex], rankings: [String: [String]]
        var pending: [PendingOp]
    }

    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("store.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.file), let s = try? JSONDecoder.api.decode(Saved.self, from: data) else { return }
        visits = s.visits; wantToGo = s.wantToGo; lists = s.lists; friends = s.friends; incoming = s.incoming
        friendVisits = s.friendVisits; blocked = s.blocked; indexes = s.indexes; rankings = s.rankings; pending = s.pending
    }

    func save() {
        guard !demo else { return }
        let s = Saved(visits: visits, wantToGo: wantToGo, lists: lists, friends: friends, incoming: incoming,
                      friendVisits: friendVisits, blocked: blocked, indexes: indexes, rankings: rankings, pending: pending)
        if let data = try? JSONEncoder.api.encode(s) {
            try? data.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        PhotoIndex.save(visits)
    }

    /// For demo mode only.
    func seedDemo(visits: [Visit], wants: [Place], lists: [SpotList], friends: [Friend], feed: [FriendVisit], indexes: [String: CityIndex]) {
        self.visits = visits.sorted { $0.visitDate > $1.visitDate }; wantToGo = wants; self.lists = lists
        self.friends = friends; friendVisits = feed; self.indexes = indexes
        if cityID.isEmpty { cityID = "Singapore" }
    }

    /// A summary of everything you've logged, for "Export everything".
    func exportFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Chili export.json")
        let e = JSONEncoder.api
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        struct Export: Encodable { let visits: [Visit]; let hitList: [Place]; let lists: [SpotList] }
        guard let data = try? e.encode(Export(visits: visits, hitList: wantToGo, lists: lists)) else { return nil }
        try? data.write(to: url)
        return url
    }
}

struct LogResult {
    let spotNumber: Int
    let newArea: Bool
    let firstTime: Bool
    let visitsThisMonth: Int
    /// Back at a brand you know, at one of its other locations.
    var newOutlet = false
}

/// Which photo files belong to which visit. Kept apart from the synced data so sign-out doesn't orphan them.
enum PhotoIndex {
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("photo-index.json")
    }
    private static var cache: [String: [String]]? = nil
    static func files(for visitID: String) -> [String] {
        if cache == nil { cache = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:] }
        return cache?[visitID] ?? []
    }
    static func save(_ visits: [Visit]) {
        var all = cache ?? (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        for v in visits { all[v.id] = v.photoFiles.isEmpty ? nil : v.photoFiles }
        cache = all
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    static func wipe() { cache = [:]; try? FileManager.default.removeItem(at: file) }
}

// MARK: - Wire formats

struct PlaceDTO: Codable {
    var key: String, name: String, experience: Experience
    var cuisine: String?, area: String?, city: String?, country: String?
    var lat: Double?, lng: Double?, applePlaceId: String?
    init(_ p: Place) {
        key = p.id; name = p.name; experience = p.experience; cuisine = p.cuisine; area = p.area
        city = p.city; country = p.country; lat = p.lat; lng = p.lng; applePlaceId = p.id
    }
    var place: Place {
        Place(id: applePlaceId ?? key, name: name, experience: experience, cuisine: cuisine ?? experience.single, area: area ?? "",
              lat: lat ?? 0, lng: lng ?? 0, city: city ?? "", country: country ?? "")
    }
}

struct VisitDTO: Encodable {
    let place: PlaceDTO
    let visitDate: Date
    let verdict: Int
    let rank: Int?
    let moment: String?
    let vibes: [String]
    let answers: [String: String]
    let withNames: [String]
    let note: String?
    init(_ v: Visit) {
        place = .init(v.place); visitDate = v.visitDate; verdict = v.rating.rawValue; rank = v.rank
        moment = v.moment; vibes = v.vibes; answers = v.answers; withNames = v.with; note = v.note.isEmpty ? nil : v.note
    }

    struct Out: Decodable {
        let clientKey: String
        let place: PlaceDTO
        let visitDate: Date
        let verdict: Int
        let rank: Int?
        let moment: String?
        let vibes: [String]
        let answers: [String: String]?
        let withNames: [String]
        let note: String?
        func visit(photos: [String]) -> Visit {
            Visit(id: clientKey, place: place.place, visitDate: visitDate, moment: moment ?? "", rating: Rating(rawValue: verdict) ?? .solid,
                  rank: rank, vibes: vibes, answers: answers ?? [:], note: note ?? "", with: withNames, photoFiles: photos)
        }
    }
}

struct ListDTO: Encodable {
    struct Item: Codable { let placeKey: String; let place: PlaceDTO }
    let name: String
    let emoji: String?
    let items: [Item]
    struct Out: Decodable { let clientKey: String; let name: String; let emoji: String?; let items: [Item] }
}

struct FeedItem: Decodable {
    let visitId: String
    let friend: Friend
    let place: PlaceDTO
    let verdict: Int
    let note: String?
    let visitDate: Date
    let createdAt: Date
    var friendVisit: FriendVisit {
        FriendVisit(id: visitId, friend: friend, place: place.place, visitDate: visitDate, createdAt: createdAt,
                    rating: Rating(rawValue: verdict) ?? .solid, note: note ?? "")
    }
}

// MARK: - Your usual: what you order and spend somewhere, from your own visits

enum Money {
    /// "S$45", "£12.50", "45 sgd", "about 30" → the symbol (or code) and the number.
    static func parse(_ s: String) -> (symbol: String, value: Double)? {
        let t = s.replacingOccurrences(of: ",", with: "")
        guard let r = t.range(of: #"\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[r]) else { return nil }
        let before = t[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        let after = t[r.upperBound...].trimmingCharacters(in: .whitespaces)
        let sym = before.split(separator: " ").last.map(String.init) ?? after.split(separator: " ").first.map { String($0).uppercased() } ?? ""
        return (sym.lowercased() == "about" || sym.lowercased() == "roughly" ? "" : sym, v)
    }

    static func format(_ symbol: String, _ v: Double) -> String {
        let n = v >= 100 ? String(Int(v.rounded())) : (v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v))
        if symbol.isEmpty { return n }
        return symbol.count == 3 && symbol == symbol.uppercased() && symbol.allSatisfy(\.isLetter) ? "\(n) \(symbol)" : "\(symbol)\(n)"
    }
}

struct Usual {
    let topOrder: String?
    let orderCount: Int
    let spend: String?

    init(_ visits: [Visit]) {
        var counts: [String: (name: String, n: Int)] = [:]
        for v in visits {
            for item in (v.answer("order") ?? "").split(whereSeparator: { ",;\n".contains($0) || $0 == "&" }) {
                let name = item.trimmingCharacters(in: .whitespaces)
                guard name.count > 1 else { continue }
                counts[name.lowercased(), default: (name, 0)].n += 1
            }
        }
        let top = counts.values.max { $0.n < $1.n }
        topOrder = top?.name
        orderCount = top?.n ?? 0
        let costs = visits.compactMap { v in v.answer("cost").flatMap(Money.parse) }
        if let sym = costs.first?.symbol, !costs.isEmpty {
            spend = Money.format(sym, costs.map(\.value).reduce(0, +) / Double(costs.count))
        } else { spend = nil }
    }
    var isEmpty: Bool { topOrder == nil && spend == nil }
}
