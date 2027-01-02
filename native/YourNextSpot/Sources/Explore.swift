import SwiftUI
import MapKit
import CoreLocation

// MARK: - Explore
// Spots around you, or around any area in the world: search "Orchard", "Shoreditch" or "SoHo", keep it as a chip,
// then tap Restaurants, Cafés or Bars. One pick with a vote behind it leads; every spot found follows, vouched first.
// Replaces the old Recommend me sheet (its pick is the top pick; its "Pick another" is Another).

/// Who vouches for a spot: you, a friend, a guide, the press, Chili's own picks, the crowd, people with your taste.
/// Your hit list shows as a line too, but on its own it isn't a vote.
struct ExploreVouch: Hashable {
    enum Kind: Int { case mine, friend, guide, hitList, press, people, chili, crowd, taste }
    let kind: Kind
    var line: String
    var friends: [Friend] = []
    var source: String? = nil
    var url: String? = nil
    /// The verdict behind it, when it's someone's: its symbol goes beside the words.
    var rating: Rating? = nil

    /// "Mei, obsessed": who, then their verdict. One form wherever a person vouches.
    static func says(_ who: String, _ r: Rating) -> String { "\(who), \(r.word.lowercased())" }

    var strength: Double {
        switch kind {
        case .mine: 5
        case .friend: 4 + 0.3 * Double(min(3, max(0, friends.count - 1)))
        case .guide: 3.5
        case .hitList: 2.5
        case .chili: 3
        case .press: 2
        case .crowd: 1.8
        case .people: 1.5
        case .taste: 1.2
        }
    }
    var icon: String {
        switch kind {
        case .mine: "heart.fill"
        case .friend: "person.2.fill"
        case .guide: "book.closed.fill"
        case .hitList: "bookmark.fill"
        case .press: "newspaper.fill"
        case .people: "person.3.fill"
        case .chili: "flame.fill"
        case .crowd: "chart.line.uptrend.xyaxis"
        case .taste: "fork.knife"
        }
    }
}

struct ExploreSpot: Identifiable {
    var place: Place
    var item: MKMapItem? = nil
    var vouches: [ExploreVouch] = []
    /// Where the server's ranking put it (0 is its favourite).
    var rank: Int? = nil
    var ranked: SmartPicks.Ranked? = nil
    var website = false
    /// Your own latest verdict, when you've been.
    var mine: Rating? = nil
    var id: String { place.id }
    /// A vote behind it. Your hit list alone doesn't count: you saved it, nobody's been yet.
    var vouched: Bool { vouches.contains { $0.kind != .hitList && $0.kind != .taste } }
    /// How well it suits you and the friends you've picked (0 with nobody picked).
    var group: Double = 0
    /// 1 to 4, when Google or our own tags know it.
    var price: Int? {
        switch ranked?.google?.priceLevel {
        case "PRICE_LEVEL_INEXPENSIVE": 1
        case "PRICE_LEVEL_MODERATE": 2
        case "PRICE_LEVEL_EXPENSIVE": 3
        case "PRICE_LEVEL_VERY_EXPENSIVE": 4
        default: ranked?.tags.flatMap { (1...4).contains($0.priceTier) ? $0.priceTier : nil }
        }
    }
    var strength: Double { vouches.map(\.strength).max() ?? 0 }
    var friends: [Friend] { vouches.flatMap(\.friends) }
}

@MainActor
final class ExploreModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    // What you typed, and what Apple Maps suggests for it: areas, addresses and spots, worldwide.
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            if query.trimmingCharacters(in: .whitespaces).isEmpty { completions = [] } else { completer.queryFragment = query }
        }
    }
    @Published private(set) var completions: [MKLocalSearchCompletion] = []

    // What's being explored.
    @Published var kind: Experience = RightNow.order(RightNow.hour).first ?? .restaurant
    /// A typed search ("ramen") in place of a kind.
    @Published private(set) var text: String?
    /// No location to go by (it's off, or never came): this is around your spots, so nothing says "near you".
    @Published private(set) var unplaced = false
    /// The area chip ("Orchard"). Nil is Near me.
    @Published private(set) var areaName: String?
    @Published private(set) var center = CLLocationCoordinate2D(latitude: 1.2903, longitude: 103.8519)
    @Published private(set) var radius: Double = 1500
    /// Bumped whenever the map should move to `center` and `radius`.
    @Published private(set) var framing = 0

    // Filters.
    @Published var openNow = false
    @Published var hitListOnly = false
    @Published var friendsOnly = false
    /// The dearest you'll go, 1 to 4. Nil is any price.
    @Published var maxPrice: Int?
    /// "Japanese": Apple is asked for it, and everyone's spots are narrowed to it.
    @Published private(set) var cuisine: String?
    /// Friends picked to come along: their spots and what they like go into the picks.
    @Published private(set) var withFriends: [Friend] = []
    private var groupCuisines: [String: Double] = [:]
    private var groupLoved: [Place] = []
    private var lastTogether: [Together.Pick] = []

    @Published private(set) var spots: [ExploreSpot] = []
    @Published private(set) var loading = false
    /// The server is still ranking: the top pick waits for it.
    @Published private(set) var ranking = false
    @Published private(set) var skipped: Set<String> = []
    @Published var note: String?
    /// Nothing here has a vote: the closest place someone does vouch for, past the edge of the area.
    @Published private(set) var nearest: Surprise.Nearest?

    /// Where you are, when the phone knows.
    private(set) var here: CLLocation?
    private(set) var cityName = ""
    private var cityKey = "", country = ""
    private var generation = 0
    private var task: Task<Void, Never>?
    private let completer = MKLocalSearchCompleter()
    private let store = Store.shared

    // The last answers, so a guide list arriving late or a reshuffle can rebuild without asking Apple again.
    private var lastItems: [MKMapItem] = []
    private var lastFriends: [Social.CityPlace] = []
    private var lastRanked: [SmartPicks.Ranked] = []

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        let results = Array(c.results.prefix(10))
        Task { @MainActor in self.completions = self.query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : results }
    }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    static let foodCategories: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife]

    /// Somewhere to eat or drink. Apple files some cafés as a "food market": those count, plain grocers don't.
    static func isFood(_ i: MKMapItem) -> Bool {
        guard let cat = i.pointOfInterestCategory else { return false }
        return foodCategories.contains(cat) || (cat == .foodMarket && !PlaceSearch.isGrocer(i))
    }

    private func categories(_ k: Experience) -> [MKPointOfInterestCategory] {
        switch k {
        case .restaurant: [.restaurant]
        case .coffee: [.cafe, .bakery]
        case .bar: [.nightlife, .brewery, .winery, .distillery]
        }
    }

    private func queries(_ k: Experience) -> [String] {
        switch k {
        case .restaurant: ["restaurant", "best restaurants", "popular restaurant"]
        case .coffee: ["specialty coffee", "cafe", "brunch cafe"]
        case .bar: ["cocktail bar", "wine bar", "bar"]
        }
    }

    // MARK: Where

    /// Near me: your location, or in demo builds (no GPS) the city they were launched for.
    func start() async {
        unplaced = false
        // Demo screenshots name their city: start there even when the simulator sits somewhere else.
        if AppConfig.demo, let raw = Launch.value("-city"), !raw.hasPrefix("-") {
            center = await fallbackCentre()
        } else if let c = await Here.shared.coordinate() {
            here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            center = c
        } else {
            center = await fallbackCentre()
            if !AppConfig.demo { unplaced = true; note = String(localized: "Turn on location for spots near you, or search an area.") }
        }
        completer.region = MKCoordinateRegion(center: center, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        #if DEBUG
        if let k = Launch.value("-exploreKind") {
            switch k.lowercased() {
            case "bar", "bars": kind = .bar
            case "cafe", "cafes", "café", "coffee": kind = .coffee
            case "restaurant", "restaurants": kind = .restaurant
            default: break
            }
        }
        if let a = Launch.value("-exploreArea"), !a.hasPrefix("-"), await preselect(area: a) { return }
        #endif
        framing += 1
        reload()
    }

    /// Without a location: the city in `-city` (demo screenshots), else the city Home shows.
    private func fallbackCentre() async -> CLLocationCoordinate2D {
        if let raw = Launch.value("-city"), !raw.hasPrefix("-") {
            let want = raw.lowercased().replacingOccurrences(of: "-", with: " ")
            if let c = store.cities.first(where: { $0.id.lowercased() == want || $0.name.lowercased() == want }) { return c.center }
            if let mark = try? await CLGeocoder().geocodeAddressString(want).first, let l = mark.location { return l.coordinate }
        }
        let c = store.city
        return c.id.isEmpty ? center : c.center
    }

    /// `-exploreArea "Orchard"`: through the completer like a typed search, else geocoded in the launch city.
    func preselect(area: String) async -> Bool {
        let origin = CLLocation(latitude: center.latitude, longitude: center.longitude)
        query = area
        for _ in 0..<30 where completions.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        for c in completions.prefix(5) {
            guard let resp = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: c)).start(), let first = resp.mapItems.first,
                  let l = first.placemark.location, l.distance(from: origin) < 60_000 else { continue }
            if Self.isFood(first) { continue }
            query = ""
            setArea(area, item: first)
            return true
        }
        query = ""
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = area
        req.resultTypes = .address
        req.region = MKCoordinateRegion(center: center, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        if let item = try? await MKLocalSearch(request: req).start().mapItems.first,
           (item.placemark.location?.distance(from: origin) ?? .infinity) < 60_000 {
            setArea(area, item: item)
            return true
        }
        return false
    }

    enum Choice { case spot(Place), done, nothing }

    /// A suggestion was tapped: a food spot opens its page; an area, address or landmark becomes the area chip;
    /// a plain search ("ramen") looks for that around the current area.
    func choose(_ c: MKLocalSearchCompletion) async -> Choice {
        guard let resp = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: c)).start(), let first = resp.mapItems.first else {
            return .nothing
        }
        let plain = c.subtitle.isEmpty || c.subtitle.localizedCaseInsensitiveContains("search")
        if resp.mapItems.count > 1, plain {
            query = ""
            text = c.title
            reload()
            return .done
        }
        // You named it, so a food market opens too: some cafés are filed as one.
        if Self.isFood(first) || first.pointOfInterestCategory == .foodMarket { return .spot(Place(item: first)) }
        query = ""
        setArea(c.title, item: first)
        return .done
    }

    private func setArea(_ name: String, item: MKMapItem) {
        areaName = name
        center = item.placemark.coordinate
        let r = (item.placemark.region as? CLCircularRegion)?.radius ?? (item.pointOfInterestCategory == nil ? 1000 : 900)
        radius = min(4000, max(700, r))
        completer.region = MKCoordinateRegion(center: center, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        framing += 1
        reload()
    }

    /// Back to Near me.
    func nearMe() async {
        areaName = nil
        if let c = await Here.shared.coordinate() {
            here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            center = c
            unplaced = false
        } else {
            center = await fallbackCentre()
            unplaced = !AppConfig.demo
        }
        radius = 1500
        framing += 1
        reload()
    }

    /// "Search this area": wherever the map has been panned to.
    func searchMap(_ r: MKCoordinateRegion) {
        center = r.center
        let metres = min(r.span.latitudeDelta, r.span.longitudeDelta) * 111_000 / 2
        radius = min(40_000, max(400, metres))
        areaName = "This area"
        reload()
    }

    func setKind(_ k: Experience) {
        guard k != kind || text != nil else { return }
        kind = k
        text = nil
        if k != .restaurant { cuisine = nil }
        reload()
    }
    func setCuisine(_ c: String?) {
        guard c != cuisine else { return }
        cuisine = c
        if c != nil { text = nil; kind = .restaurant }
        reload()
    }
    func setRadius(_ r: Double) {
        guard r != radius else { return }
        radius = r
        framing += 1
        reload()
    }

    // MARK: With friends

    /// Tap a friend in or out. Their logged spots say what they like; the picks are worked out again for all of you.
    func toggle(_ f: Friend) {
        if let i = withFriends.firstIndex(where: { $0.id == f.id }) { withFriends.remove(at: i) }
        else if withFriends.count < 8 { withFriends.append(f) } else { return }
        lastTogether = []
        lastRanked = []
        skipped = []
        blend()
        assemble()
        generation += 1
        let gen = generation
        ranking = true
        task?.cancel()
        loading = false
        task = Task {
            for f in withFriends { await FriendProfiles.shared.load(f) }
            guard gen == generation else { return }
            blend()
            if lastItems.isEmpty { await run(gen); return }
            assemble()
            await rank(gen)
        }
    }

    /// What you and the friends you've picked go back for: a weight per cuisine, and the spots they loved.
    private func blend() {
        groupCuisines = [:]; groupLoved = []
        guard !withFriends.isEmpty else { return }
        func tally(_ vs: [(Place, Rating)]) -> [String: Double] {
            var w: [String: Double] = [:]
            for (p, r) in vs {
                guard let c = p.realCuisine?.lowercased() else { continue }
                w[c, default: 0] += r == .obsessed ? 1.5 : r == .goBack ? 1 : r.rawValue <= Rating.meh.rawValue ? -1 : 0.25
            }
            // Each person counts the same, however much they log.
            let top = max(1, w.values.max() ?? 1)
            return w.mapValues { max(-1, $0 / top) }
        }
        var people = [tally(store.visits.map { ($0.place, $0.rating) })]
        for f in withFriends {
            let s = FriendProfiles.shared.summary(f, store: store)
            people.append(tally(s.visits.map { ($0.place, $0.rating) }))
            groupLoved += s.favourites + FriendVisit.stillLoved(s.visits).map(\.place)
        }
        for w in people { for (c, v) in w { groupCuisines[c, default: 0] += v / Double(people.count) } }
        var seen = Set<String>()
        groupLoved = groupLoved.filter { seen.insert($0.id).inserted }
    }

    /// Who it's for, as whole sentences: "Thai for you and Priya", "Thai suits you, Priya and Arjun", "Picking for all 4 of you".
    enum GroupLine { case title(String), suits(String), picking }
    func groupLine(_ line: GroupLine) -> String {
        let n = withFriends.map { FirstName.of($0.name) }
        switch (line, n.count) {
        case (.title(let what), 0): return String(localized: "\(what) for you")
        case (.title(let what), 1): return String(localized: "\(what) for you and \(n[0])")
        case (.title(let what), 2): return String(localized: "\(what) for you, \(n[0]) and \(n[1])")
        case (.title(let what), _): return String(localized: "\(what) for all \(n.count + 1) of you")
        case (.suits(let what), 0): return String(localized: "\(what) suits you")
        case (.suits(let what), 1): return String(localized: "\(what) suits you and \(n[0])")
        case (.suits(let what), 2): return String(localized: "\(what) suits you, \(n[0]) and \(n[1])")
        case (.suits(let what), _): return String(localized: "\(what) suits all \(n.count + 1) of you")
        case (.picking, 0): return String(localized: "Picking for you")
        case (.picking, 1): return String(localized: "Picking for you and \(n[0])")
        case (.picking, 2): return String(localized: "Picking for you, \(n[0]) and \(n[1])")
        case (.picking, _): return String(localized: "Picking for all \(n.count + 1) of you")
        }
    }
    func clearText() { text = nil; reload() }
    func widen() { radius = min(40_000, radius * 2); framing += 1; reload() }

    // MARK: Loading

    func reload() {
        task?.cancel()
        generation += 1
        let gen = generation
        loading = true
        ranking = true
        skipped = []
        spots = []
        nearest = nil
        lastRanked = []
        lastTogether = []
        task = Task { await run(gen) }
    }

    /// Opening this is one look, and Another (or Not for me) is the next. Each uses one pick at most: changing the kind,
    /// the area, a filter or who's coming is still the same look.
    @Published private(set) var look = 0
    @Published var counted = -1

    private func run(_ gen: Int) async {
        let c = center, r = radius, k = kind, t = text
        async let items = apple(kind: k, text: t, center: c, radius: r)
        async let mark = try? CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude), preferredLocale: .theirs).first
        let (found, pm) = await (items, mark)
        guard gen == generation, !Task.isCancelled else { return }
        if let pm {
            country = pm.isoCountryCode ?? ""
            cityName = Place.cityState(country: country, lat: c.latitude, lng: c.longitude)
                ?? pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? ""
            cityKey = cityName
        }
        lastItems = found
        lastFriends = []
        assemble()
        loading = false

        // Friends' favourites in this city, from the server (signed in only).
        if !AppConfig.demo, API.token != nil, !cityName.isEmpty {
            var q = ["city": cityName]
            if !country.isEmpty { q["country"] = country }
            if let trip: Social.Trip = try? await API.call("GET", "/friends/city", query: q), gen == generation {
                lastFriends = trip.places
                assemble()
            }
        }
        // The guide lists for this city and kind: whatever's resolved counts now, the rest when it lands.
        let city = guideCity
        if t == nil, !AppConfig.demo, !city.id.isEmpty {
            Task {
                await GuidePicks.shared.load(city: city, kinds: [k])
                guard gen == self.generation else { return }
                self.assemble()
            }
        }
        await rank(gen)
        guard gen == generation, !Task.isCancelled, !spots.contains(where: \.vouched) else { return }
        let n = await Surprise.nearestVouched(from: CLLocation(latitude: c.latitude, longitude: c.longitude), store: store,
                                              filter: t == nil ? k : nil, beyond: r, skipping: skipped)
        if gen == generation, !spots.contains(where: \.vouched) { nearest = n }
    }

    private var guideCity: City { City(id: cityKey, name: cityName, flag: "", lat: center.latitude, lng: center.longitude, span: 0.1) }

    private var asked: [String: (at: Date, items: [MKMapItem])] = [:]
    /// What Apple found, whether it answered at all ("nothing here" is an answer), and whether it turned us away for asking too often.
    private nonisolated static func ask(_ search: MKLocalSearch) async -> (items: [MKMapItem], failed: Bool, away: Bool) {
        do { return (try await search.start().mapItems, false, false) } catch {
            let code = (error as? MKError)?.code
            return ([], code != .placemarkNotFound, code == .loadingThrottled)
        }
    }

    /// Apple Maps: points of interest of the kind in the area, and a few searches that find the places people seek out.
    private func apple(kind k: Experience, text t: String?, center c: CLLocationCoordinate2D, radius r: Double) async -> [MKMapItem] {
        let region = MKCoordinateRegion(center: c, latitudinalMeters: r * 2, longitudinalMeters: r * 2)
        let cats = categories(k), style = t == nil ? cuisine : nil
        let qs = t.map { [$0] } ?? style.map { ["\($0) restaurant", "best \($0) restaurant"] } ?? queries(k)
        // Apple counts every ask: back to a kind just seen gets the same answer.
        let key = String(format: "%.4f,%.4f,%.0f|", c.latitude, c.longitude, r) + "\(k)|\(t ?? "")|\(style ?? "")"
        var items: [MKMapItem] = [], busy = false, whole = true
        if let a = asked[key], a.at.timeIntervalSinceNow > -600 { items = a.items }
        // Apple turns a phone away when it asks too often, as when somebody goes back and forth between kinds. That isn't
        // "nothing here": with nothing at all to show, wait a little and ask again.
        for wait in [0.0, 3, 8] where items.isEmpty && (wait == 0 || busy) {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return [] }
            busy = false; whole = true
            await withTaskGroup(of: (items: [MKMapItem], failed: Bool, away: Bool).self) { g in
                if t == nil, style == nil {
                    g.addTask {
                        let req = MKLocalPointsOfInterestRequest(center: c, radius: min(r, 8000))
                        req.pointOfInterestFilter = MKPointOfInterestFilter(including: k == .bar ? cats : cats + [.foodMarket])
                        return await Self.ask(MKLocalSearch(request: req))
                    }
                }
                for q in qs {
                    g.addTask {
                        let req = MKLocalSearch.Request()
                        req.naturalLanguageQuery = q
                        req.resultTypes = .pointOfInterest
                        req.region = region
                        return await Self.ask(MKLocalSearch(request: req))
                    }
                }
                for await a in g { items += a.items; busy = busy || a.away; whole = whole && !a.failed }
            }
        }
        if whole, !Task.isCancelled, !items.isEmpty, (asked[key].map { $0.at.timeIntervalSinceNow <= -600 } ?? true) { asked[key] = (.now, items) }
        let origin = CLLocation(latitude: c.latitude, longitude: c.longitude)
        var seen = Set<String>()
        return items.filter { i in
            guard let name = i.name, (i.placemark.location?.distance(from: origin) ?? .infinity) <= r * 1.15 else { return false }
            let cat = i.pointOfInterestCategory
            // Apple files some real spots as a shop, a hotel or nothing at all (Saddle Cafe in Dubai, Straf Bar in Milan):
            // the name you typed, or a name that says it serves, is enough.
            guard Self.isFood(i) || (cat.map { !PlaceSearch.neverFood.contains($0) } ?? true)
                    && (KindHints.serves(name) || t.map { SearchWords.nameMatches(name, $0) } ?? false) else { return false }
            if t == nil, !(cat.map { cats.contains($0) } ?? false) && KindHints.experience(name: name, category: cat) != k { return false }
            return seen.insert(i.identifier?.rawValue ?? name).inserted
        }
    }

    private func within(_ p: Place) -> Bool {
        CLLocation(latitude: p.lat, longitude: p.lng).distance(from: CLLocation(latitude: center.latitude, longitude: center.longitude)) <= radius * 1.15
    }
    private func suits(_ p: Place) -> Bool {
        if let t = text { return p.name.localizedCaseInsensitiveContains(t) || SpotNames.sounds(p.name, like: t) || p.cuisine.localizedCaseInsensitiveContains(t) }
        guard p.experience == kind else { return false }
        guard let c = cuisine else { return true }
        return p.cuisine.localizedCaseInsensitiveContains(c) || p.name.localizedCaseInsensitiveContains(c)
    }

    /// Everything found, merged by place: Apple's results, your visits and hit list, friends, guides, the ranking.
    private func assemble() {
        var byID: [String: ExploreSpot] = [:]
        var order: [String] = []
        let rejected = TastePrefs.shared.rejected

        func key(for p: Place) -> String? {
            if byID[p.id] != nil { return p.id }
            let n = p.name.lowercased()
            let loc = CLLocation(latitude: p.lat, longitude: p.lng)
            return order.first { id in
                guard let s = byID[id] else { return false }
                return s.place.name.lowercased() == n && CLLocation(latitude: s.place.lat, longitude: s.place.lng).distance(from: loc) < 200
            }
        }
        func add(_ p: Place, item: MKMapItem? = nil, website: Bool = false, vouch: ExploreVouch? = nil, mine: Rating? = nil) {
            guard !rejected.contains(p.id) else { return }
            let id = key(for: p) ?? p.id
            var s = byID[id] ?? ExploreSpot(place: p)
            if byID[id] == nil { order.append(id) }
            if s.item == nil, let item { s.item = item }
            s.website = s.website || website
            if let mine { s.mine = mine }
            if let v = vouch {
                if v.kind == .friend, let i = s.vouches.firstIndex(where: { $0.kind == .friend }) {
                    let names = Set(s.vouches[i].friends.map(\.id))
                    s.vouches[i].friends += v.friends.filter { !names.contains($0.id) }
                    // Together they say what all of them would: the lower of the two.
                    let both = [s.vouches[i].rating, v.rating].compactMap { $0 }.min { $0.rawValue < $1.rawValue } ?? .goBack
                    if s.vouches[i].friends.count > 1 { s.vouches[i].rating = both }
                    s.vouches[i].line = Self.friendLine(s.vouches[i].friends, s.vouches[i].rating ?? both)
                } else if !s.vouches.contains(where: { $0.kind == v.kind }) {
                    s.vouches.append(v)
                }
            }
            byID[id] = s
        }

        let k = kind
        for i in lastItems {
            var p = Place(item: i)
            if text == nil { p.experience = k }
            // Found by asking for the cuisine: say so when Apple doesn't.
            if text == nil, let c = cuisine, p.realCuisine == nil { p.cuisine = c }
            add(p, item: i, website: i.url != nil)
        }
        // Yours: the latest verdict on each place, a vote when you'd go back.
        var latest: [String: Visit] = [:]
        for v in store.visits where latest[v.place.id] == nil { latest[v.place.id] = v }
        for v in latest.values where within(v.place) && suits(v.place) {
            let now = store.verdict(v.place) ?? v.rating, loved = now.rawValue >= Rating.goBack.rawValue
            add(v.place, vouch: loved ? ExploreVouch(kind: .mine, line: ExploreVouch.says(String(localized: "You"), now), rating: now) : nil, mine: now)
        }
        for p in store.wantToGo where within(p) && suits(p) {
            add(p, vouch: ExploreVouch(kind: .hitList, line: String(localized: "On your hit list")))
        }
        // Friends: their latest from the feed, and every favourite of theirs in this city from the server.
        for fv in FriendVisit.stillLoved(store.friendVisits) where within(fv.place) && suits(fv.place) {
            add(fv.place, vouch: ExploreVouch(kind: .friend, line: Self.friendLine([fv.friend], fv.rating), friends: [fv.friend], rating: fv.rating))
        }
        for cp in lastFriends {
            let p = cp.place.place
            guard p.lat != 0, within(p), suits(p) else { continue }
            let fs = cp.friends.map(\.friend)
            let best = Rating(rawValue: cp.best) ?? .goBack
            add(p, vouch: ExploreVouch(kind: .friend, line: Self.friendLine(fs, best), friends: fs, rating: best))
        }
        // Guides: the city's best lists, matched to this area.
        if text == nil {
            for f in GuidePicks.shared.places(in: guideCity, kind: k) where within(f.place) && suits(f.place) {
                add(f.place, website: f.website, vouch: ExploreVouch(kind: .guide, line: f.line, source: f.source, url: f.url))
            }
        }
        // The friends you've picked: their favourites here, what the server would pick for you all, and the cuisines you share.
        if !withFriends.isEmpty {
            for f in withFriends {
                for v in FriendVisit.stillLoved(FriendProfiles.shared.summary(f, store: store).visits) where within(v.place) && suits(v.place) {
                    add(v.place, vouch: ExploreVouch(kind: .friend, line: Self.friendLine([f], v.rating), friends: [f], rating: v.rating))
                }
            }
            for (n, t) in lastTogether.enumerated() where within(t.place) && suits(t.place) {
                let ids = Set(t.loved.map(\.id))
                let fans = withFriends.filter { ids.contains($0.id) }
                add(t.place, vouch: fans.isEmpty ? nil : ExploreVouch(kind: .friend, line: Self.friendLine(fans, .goBack), friends: fans, rating: .goBack))
                let id = key(for: t.place) ?? t.place.id
                byID[id]?.group += max(0.5, 3 - 0.4 * Double(n))
                if !t.why.isEmpty { byID[id]?.vouches.append(ExploreVouch(kind: .taste, line: t.why)) }
            }
            let picked = Set(withFriends.map(\.id))
            for id in order {
                guard var s = byID[id] else { continue }
                let w = s.place.realCuisine.flatMap { groupCuisines[$0.lowercased()] } ?? 0
                s.group += 2 * w + (s.friends.contains { picked.contains($0.id) } ? 1.5 : 0)
                if w >= 0.4, let c = s.place.realCuisine, !s.vouches.contains(where: { $0.kind == .taste }) {
                    s.vouches.append(ExploreVouch(kind: .taste, line: groupLine(.suits(loc(c)))))
                }
                byID[id] = s
            }
        }
        if AppConfig.demo { demoVouches(&byID, order: order) }
        // The server's ranking: its order, its vote, and places its area search found.
        for (n, r) in lastRanked.enumerated() {
            if var s = byID[r.key] {
                s.rank = n; s.ranked = r
                if let v = r.vouch.flatMap(Self.vouch), !s.vouches.contains(where: { $0.kind == v.kind }) { s.vouches.append(v) }
                byID[s.id] = s
            } else if let f = r.place {
                let exp: Experience = f.kind == "coffee" ? .coffee : f.kind == "bar" ? .bar : .restaurant
                let p = Place(id: r.key, name: f.name, experience: exp, cuisine: exp.single, area: areaName ?? "", lat: f.lat, lng: f.lng, city: cityName, country: country)
                var s = ExploreSpot(place: p, rank: n, ranked: r)
                if let v = r.vouch.flatMap(Self.vouch) { s.vouches = [v] }
                byID[p.id] = s; order.append(p.id)
            }
        }
        spots = sorted(order.compactMap { byID[$0] })
    }

    static func friendLine(_ fs: [Friend], _ r: Rating) -> String {
        guard let first = fs.first.map({ FirstName.of($0.name) }) else { return ExploreVouch.says(String(localized: "A friend"), r) }
        // Two friends are both named: "Priya and 1 more" left you guessing who.
        let who = fs.count == 1 ? first : fs.count == 2 ? String(localized: "\(first) and \(FirstName.of(fs[1].name))") : String(localized: "\(first) and \(fs.count - 1) more")
        return ExploreVouch.says(who, r)
    }

    private static func vouch(_ v: SmartPicks.Vouch) -> ExploreVouch? {
        // Google's rating may not stand beside Apple's map, and Explore is one.
        guard v.kind != "crowd" else { return nil }
        let k: ExploreVouch.Kind = switch v.kind {
        case "favourite": .mine
        case "friend": .friend
        case "guide": .guide
        case "press", "instagram": .press
        case "chili": .chili
        default: .people   // a kind this build doesn't know yet is still a vote
        }
        return ExploreVouch(kind: k, line: v.line, source: v.source, url: v.url)
    }

    /// Vouched first (strongest vote, then the ranking, then nearer); the rest by the ranking, a site of their own, distance.
    private func sorted(_ all: [ExploreSpot]) -> [ExploreSpot] {
        let o = distanceOrigin
        func d(_ s: ExploreSpot) -> Double { CLLocation(latitude: s.place.lat, longitude: s.place.lng).distance(from: o) }
        // What you eat: the same nudge the server gives (a bar when you don't drink steps well back).
        let diet = Dietary.shared
        func score(_ s: ExploreSpot) -> Double {
            s.strength + 0.4 * Double(max(0, s.vouches.count - 1)) + (s.rank.map { 3 - 0.4 * Double($0) } ?? 0) + s.group
                - d(s) / max(1500, radius / 2) + diet.fit(s.place)
        }
        let vouched = all.filter(\.vouched).sorted { score($0) > score($1) }
        // Chains go, and so does anywhere you said never again.
        let rest = all.filter { !$0.vouched && !Surprise.isChain($0.place.name) && $0.mine != .never }.sorted { a, b in
            if diet.clashes(a.place) != diet.clashes(b.place) { return !diet.clashes(a.place) }
            if a.group != b.group { return a.group > b.group }
            if (a.rank ?? 99) != (b.rank ?? 99) { return (a.rank ?? 99) < (b.rank ?? 99) }
            if a.website != b.website { return a.website }
            return d(a) < d(b)
        }
        return vouched + Array(rest.prefix(40))
    }

    /// Distances are from you when you're in the area, else from the middle of the area.
    var distanceOrigin: CLLocation {
        let c = CLLocation(latitude: center.latitude, longitude: center.longitude)
        if let here, here.distance(from: c) < 30_000 { return here }
        return c
    }

    private func rank(_ gen: Int) async {
        defer { if gen == generation { ranking = false } }
        guard !AppConfig.demo, API.token != nil, !spots.isEmpty else { return }
        // With friends picked, the server's own answer for all of you comes in beside the ranking.
        if !withFriends.isEmpty, lastTogether.isEmpty,
           let p = await Together.picks(friends: withFriends.map(\.id), kind: text == nil ? kind : nil, at: center), gen == generation {
            lastTogether = p
            assemble()
        }
        let vouched = spots.filter(\.vouched).prefix(25)
        let rest = spots.filter { !$0.vouched }.prefix(40 - vouched.count)
        let cands = (Array(vouched) + Array(rest)).filter { !$0.place.id.hasPrefix("g:") }.map { ($0.place, $0.website) }
        let want = text == nil ? (kind == .coffee ? "coffee" : kind == .bar ? "bar" : "restaurant") : ""
        let picks = await SmartPicks.rank(cands, store: store, want: want, openNow: openNow, alsoSkip: Array(skipped),
                                          here: CLLocation(latitude: center.latitude, longitude: center.longitude),
                                          radius: min(40_000, max(100, radius)), includeFound: false, strict: true, alsoLoved: groupLoved)
        guard gen == generation, let picks else { return }
        lastRanked = picks
        assemble()
    }

    // MARK: Pick for me

    /// Pick for me, out of what this page shows: any of its best five you haven't been to, with a vote or on your hit list.
    /// Mostly somewhere nobody you know has been, like Surprise me: a friend's place or one off your hit list is never first,
    /// and comes about one time in five, or when the page has nothing else.
    func pick(skipping: Set<String>, from shown: () -> [ExploreSpot]) async -> TotalSurprise.Outcome {
        let by = Date.now + 6
        while loading || ranking, Date.now < by, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        let all = shown()
        let voted = Set(candidates(all).map(\.id))
        var open = all.filter { s in
            let saved = s.vouches.contains { $0.kind == .hitList } && !skipped.contains(s.id) && !ClosedPlaces.shared.isClosed(s.place)
            return (saved || voted.contains(s.id)) && !s.vouches.isEmpty && !skipping.contains(s.id) && !store.visited(s.place)
        }
        if withFriends.isEmpty { open.sort { ($0.rank ?? 99) < ($1.rank ?? 99) } } else { open.sort { $0.group + $0.strength > $1.group + $1.strength } }
        let known = TotalSurprise.circle(store)
        func has(_ s: ExploreSpot) -> Bool { !s.friends.isEmpty || s.vouches.contains { $0.kind == .hitList } || store.wantToGo.contains(s.place) || known(s.place) }
        let theirs = open.filter(has), finds = open.filter { !has($0) }
        let turn = SurpriseMix.familiar(history: SurpriseMix.history, roll: .random(in: 0..<1))
        var chosen = turn ? theirs.prefix(5).randomElement() : nil, been: Bool?
        if chosen == nil {
            // The server knows more of what your friends have logged than this page does.
            for (n, s) in finds.prefix(5).shuffled().enumerated() {
                been = n < 2 ? await TotalSurprise.capped(1.2) { await TotalSurprise.friendsBeen(s.place, self.store) } : nil
                if been != true { chosen = s; break }
            }
        }
        if chosen == nil { been = nil; chosen = theirs.prefix(5).randomElement() ?? finds.first }
        guard let s = chosen, let v = s.vouches.max(by: { $0.strength < $1.strength }) else {
            return .nothing(nearest.flatMap { skipping.contains($0.pick.place.id) ? nil : $0 })
        }
        let kind: String
        switch v.kind {
        case .friend: kind = "friend"
        case .mine, .hitList: kind = "favourite"
        case .guide: kind = "guide"
        case .press: kind = "press"
        default: kind = "chili"
        }
        let r = s.ranked
        var pick = Surprise.Pick(place: s.place, reason: v.line, rating: r?.rating, ratingCount: r?.ratingCount, tags: r?.tags, signature: r?.signature,
                                 buzz: r?.buzz, mapsUri: r?.google?.mapsUri, priceLevel: r?.google?.priceLevel,
                                 vouch: SmartPicks.Vouch(kind: kind, line: v.line, source: v.source, url: v.url))
        pick.familiar = has(s)
        // Said only when the server was asked and knows of nobody.
        pick.unseen = been == false && !pick.familiar
        return .found(pick, [])
    }

    // MARK: The top pick

    /// The pick: the ranking's favourite that has a vote behind it, else the strongest vote. Never one without a vote.
    func top(in shown: [ExploreSpot]) -> ExploreSpot? {
        let open = candidates(shown)
        // With friends in, what suits all of you leads, not the ranking made for one.
        if !withFriends.isEmpty { return open.max { $0.group + $0.strength < $1.group + $1.strength } }
        return open.filter { $0.rank != nil }.min { $0.rank! < $1.rank! } ?? open.first
    }

    /// What can lead: somewhere with a vote, or with friends picked, somewhere that fits everyone's taste.
    private func candidates(_ shown: [ExploreSpot]) -> [ExploreSpot] {
        shown.filter { ($0.vouched || (!withFriends.isEmpty && $0.group > 0.5)) && !skipped.contains($0.id) && !ClosedPlaces.shared.isClosed($0.place) }
    }

    /// Another: the next one with a vote. Out of those, ask the ranking again for more, then start over.
    func another(after s: ExploreSpot, in shown: [ExploreSpot]) {
        look += 1
        skipped.insert(s.id)
        let left = candidates(shown)
        if left.count < 2, !AppConfig.demo, API.token != nil {
            let gen = generation
            Task { await rank(gen) }
        }
        if left.isEmpty {
            skipped = []
            note = String(localized: "That's every recommended place here. Starting again.")
        }
    }

    func notForMe(_ s: ExploreSpot, because why: TastePrefs.NotForMe, in shown: [ExploreSpot]) {
        TastePrefs.shared.notForMe(s.place, because: why)
        store.banner = String(localized: "\(s.place.name) won't be suggested again. Your next picks take this into account.")
        another(after: s, in: shown)
        spots.removeAll { $0.id == s.id }
    }

    // MARK: Demo

    /// Demo builds have no account: a few of Apple's real results get votes from the demo friends and guides,
    /// the same ones every launch, so screenshots look like the real thing.
    private func demoVouches(_ byID: inout [String: ExploreSpot], order: [String]) {
        let friends = store.friends.isEmpty ? [Friend(id: "f-priya", name: "Priya"), Friend(id: "f-arjun", name: "Arjun"), Friend(id: "f-mei", name: "Mei")] : store.friends
        let o = distanceOrigin
        let byDistance = order.compactMap { byID[$0] }.sorted {
            CLLocation(latitude: $0.place.lat, longitude: $0.place.lng).distance(from: o) < CLLocation(latitude: $1.place.lat, longitude: $1.place.lng).distance(from: o)
        }
        let city = cityName.isEmpty ? "the city" : locCity(cityName)
        for (n, s) in byDistance.prefix(24).enumerated() where !s.vouched && !Surprise.isChain(s.place.name) {
            let h = Self.stableHash(s.id)
            var v = s
            if n < 2 || h % 4 == 0 {
                let fs = h % 3 == 0 ? Array(friends.prefix(2)) : [friends[h % friends.count]]
                let r: Rating = h % 2 == 0 ? .obsessed : .goBack
                v.vouches = [ExploreVouch(kind: .friend, line: Self.friendLine(fs, r), friends: fs, rating: r)]
            } else if n == 2 || h % 5 == 1 {
                v.vouches = [ExploreVouch(kind: .guide, line: "On \(city)'s best \(kind == .coffee ? "coffee" : kind == .bar ? "bar" : "restaurant") lists", source: "Chili guides")]
            }
            byID[s.id] = v
        }
    }

    private static func stableHash(_ s: String) -> Int { Int(s.unicodeScalars.reduce(UInt32(5381)) { $0 &* 33 &+ $1.value } % 10_000) }
}

// MARK: - The screen

struct ExploreView: View {
    @ObservedObject private var net = Connectivity.shared
    /// Closes Explore (the caller removes it without a slide).
    var close: () -> Void
    @EnvironmentObject var store: Store
    @StateObject private var m = ExploreModel()
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var picks = PickCount.shared
    @State private var camera: MapCameraPosition = .automatic
    @State private var detent: Detent = .mid
    @State private var filtering = false
    @State private var turns = 0
    /// The map was panned by hand: offer "Search this area".
    @State private var moved = false
    @State private var programmatic = false
    @State private var mapRegion: MKCoordinateRegion?
    @State private var selected: String?
    @State private var offering = false
    /// Surprise me, over this page: closing it comes back here.
    @State private var surprising = false
    /// The free pick this page has just counted, while nothing has been done with it.
    @State private var passing: Place?
    /// The top pick whose name has been on the screen: until then it hasn't been given, and doesn't count.
    @State private var seen: String?
    @EnvironmentObject private var sd: Showdown
    @State private var opened: Place?
    @State private var article: WebPage?
    @State private var taps = 0
    @State private var shown = false
    @State private var resolving = false
    @FocusState private var typing: Bool
    /// Finds a spot by name, in any alphabet, when Apple's suggestions don't have it. Runs only when asked.
    @StateObject private var finder = PlaceSearch()
    /// Up close, Apple's own food and drink spots show on the map; the one tapped opens.
    @State private var level = MapSpots.Level.far
    @StateObject private var street = StreetPins()
    @State private var tapped: MapSelection<MapPick>?
    @State private var several: StreetList?
    @State private var fromList: Place?
    @State private var adding: PlaceToAdd?

    enum Detent { case low, mid, high }

    #if DEBUG
    /// `-explore`: open Explore on launch (screenshots).
    static var launchOpen: Bool { Launch.has("-explore") }
    #else
    static var launchOpen: Bool { false }
    #endif

    private var shownSpots: [ExploreSpot] {
        m.spots.filter { s in
            if m.hitListOnly, !store.wantToGo.contains(s.place) { return false }
            // A price nobody knows stays out only once you've asked for one.
            if let top = m.maxPrice, (s.price ?? 5) > top { return false }
            if m.friendsOnly, !s.vouches.contains(where: { $0.kind == .friend }) { return false }
            if m.openNow {
                if s.ranked?.google?.openNow == false { return false }
                switch RightNow.today(s.place) { case .shut, .opensAt: return false; default: break }
            }
            return true
        }
    }

    var body: some View {
        let list = shownSpots
        let lead = m.ranking ? nil : m.top(in: list)
        // Out of free picks: the pick's card gives way to one row, and the place takes its turn in the list.
        // A look that's been paid for stays open, whatever you change in it.
        let locked = lead.map { m.counted != m.look && !pro.canPick($0.place) } ?? false
        let top = locked ? nil : lead
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                map(list, height: h)
                    // Fixed, so dragging the sheet never moves or redraws the map under it.
                    .safeAreaPadding(.bottom, h * ExploreSheet<EmptyView, EmptyView>.middle + geo.safeAreaInsets.bottom + 8)   // the pins and Apple's mark stay above the sheet
                    .safeAreaPadding(.top, 20)   // a pin stands taller than its place
                    .ignoresSafeArea(edges: .bottom)
                if moved, let r = mapRegion {
                    Button {
                        taps += 1
                        moved = false
                        m.searchMap(r)
                    } label: {
                        Label("Search this area", systemImage: "arrow.clockwise").font(.system(.subheadline, weight: .semibold))
                    }
                    .buttonStyle(.glass(height: 44, dark: false))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 12)
                    .transition(.opacity)
                }
                // iPad: the map fills the window; the panel, search and suggestions keep to one centred column.
                resultsPanel(list: list, top: top, locked: locked, full: h, bottom: geo.frame(in: .global).maxY).readableColumn()
                if typing { suggestions.readableColumn().transition(.opacity) }
            }
            .animation(Weight.fade, value: moved)
            .animation(Weight.fade, value: typing)
        }
        .safeAreaInset(edge: .top, spacing: 0) { bar.readableColumn() }
        .background(Theme.ground)
        .opacity(shown ? 1 : 0)
        .sensoryFeedback(.selection, trigger: taps)
        .onAppear { withAnimation(Weight.fade) { shown = true } }
        .task { await m.start() }
        // Settled on one, with its vote: that's a pick. A better one landing a moment later in the same look isn't another.
        .task(id: pickSeen(top)) {
            // On a small iPhone the card starts below the screen.
            guard let top, !m.loading, top.vouched, seen == top.id else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            // Today's again, with none left: that one place shows, but it doesn't open the rest.
            guard !Task.isCancelled, !surprising, m.counted != m.look, pro.canPick else { return }
            m.counted = m.look
            let before = picks.used
            pro.usedPick(top.place)
            passing = picks.used > before ? top.place : nil
        }
        .onChange(of: m.framing) { _, _ in frame() }
        // The spots are in: close enough to tell them apart, not all of them under one dot.
        .onChange(of: m.loading) { _, on in if !on, !moved { frame() } }
        .onChange(of: m.query) { _, _ in if !finder.query.isEmpty { finder.query = "" } }
        .onChange(of: tapped) { _, t in
            guard let t else { return }
            if let pick = t.value {
                tapped = nil   // so the same pin can be tapped again
                act(pick, list)
                return
            }
            guard let f = t.feature else { return }
            Task {
                let p = await MapSpots.place(f, store: store)
                guard tapped == t else { return }
                tapped = nil
                if let p { open(p) }
            }
        }
        #if !APPCLIP
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .picks) }
        #endif
        .fullScreenCover(isPresented: $surprising) {
            SurpriseReveal(onOpen: { p in open(p) }, onSearch: { typing = true },
                           among: among)
        }
        .fullScreenCover(item: $opened) { p in
            ExploreFade(close: { plain { opened = nil } }) { done in
                NavigationStack {
                    PlacePage(place: p).appDestinations()
                        .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton(label: String(localized: "Back to Explore"), action: done) } }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .sheet(isPresented: $filtering) {
            ExploreFilters(m: m).presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
        }
        .sheet(item: $adding) { a in
            AddPlaceSheet(start: a) { p in
                m.query = ""
                Task { try? await Task.sleep(for: .milliseconds(450)); open(p) }
            }
            .environmentObject(store)
        }
        // Its page opens once the list is out of the way.
        .sheet(item: $several, onDismiss: { if let p = fromList { fromList = nil; open(p) } }) { l in
            StreetListSheet(list: l) { fromList = $0 }
        }
        .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // it opens over the app, where the app's own cap doesn't reach
    }

    /// Fades out, then goes.
    private func leave() {
        withAnimation(Weight.fade) { shown = false }
        Task { try? await Task.sleep(for: .milliseconds(200)); close() }
    }

    private func open(_ p: Place) {
        taps += 1
        if passing?.id == p.id { passing = nil }
        typing = false
        plain { opened = p }
    }

    private func frame() {
        programmatic = true
        moved = false
        // As far out as nine in ten of them, never wider than what was asked for.
        let here = CLLocation(latitude: m.center.latitude, longitude: m.center.longitude)
        let far = m.loading ? [] : shownSpots.map { CLLocation(latitude: $0.place.lat, longitude: $0.place.lng).distance(from: here) }.sorted()
        let reach = far.count < 3 ? m.radius : min(m.radius, max(200, far[min(far.count - 1, far.count * 9 / 10)]))
        let span = reach * 2.4
        withAnimation(.easeOut(duration: 0.4)) {
            camera = .region(MKCoordinateRegion(center: m.center, latitudinalMeters: span, longitudinalMeters: span))
        }
    }

    // MARK: Bar: search, area and kind, filters

    private var bar: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !typing {
                HStack(spacing: 12) {
                    IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { leave() }
                    Text("Find a spot").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                }
            }
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink2)
                    TextField("", text: $m.query)
                        .hint("Search an area or a spot", empty: m.query.isEmpty)
                        .focused($typing)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .foregroundStyle(Ember.ink)
                        .onSubmit { if let c = m.completions.first { pick(c) } else { find() } }
                    if !m.query.isEmpty {
                        Button { taps += 1; m.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear the search")
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .quiet(Capsule())
                if typing {
                    Button("Cancel") { taps += 1; m.query = ""; typing = false }.buttonStyle(.textLink)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    areaChip
                    if let t = m.text {
                        Button { taps += 1; m.clearText() } label: { removable("\u{201C}\(t)\u{201D}", icon: "magnifyingglass") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear \(t)")
                    }
                    ForEach(Experience.allCases) { e in
                        Button { taps += 1; m.setKind(e) } label: { Chip(text: e.name, selected: m.text == nil && m.kind == e) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .padding(.horizontal, -Theme.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip
                    toggle(String(localized: "Open now"), on: $m.openNow)
                    // Not offered while they could only ever give an empty page.
                    if m.hitListOnly || !store.wantToGo.isEmpty { toggle(String(localized: "Hit list"), on: $m.hitListOnly) }
                    if m.friendsOnly || !store.friends.isEmpty { toggle(String(localized: "Friends loved"), on: $m.friendsOnly) }
                }
                .padding(.horizontal, Theme.margin)
            }
            .padding(.horizontal, -Theme.margin)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 8).padding(.bottom, 12)
        .background(Theme.ground.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// One door to how far, what cuisine and what price. Once something is set, it says what.
    private var filterChip: some View {
        let price = m.maxPrice.map { $0 == 1 ? String(localized: "Budget") : String(localized: "Up to \(ExploreFilters.prices[$0 - 1])") }
        let set = [m.cuisine.map(loc), price].compactMap(\.self), on = !set.isEmpty
        return Button { taps += 1; filtering = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease").font(.system(.caption, weight: .bold))
                Text(on ? set.joined(separator: ", ") : String(localized: "Filters")).lineLimit(1)
            }
            .font(.system(.subheadline, weight: .semibold))
            .padding(.horizontal, 16).frame(minHeight: 34)
            .foregroundStyle(on ? Ember.selectedText : Ember.ink)
            .background { if on { Capsule().fill(Ember.selectedFill) } else { GlassFill(shape: Capsule(), dark: true, shadow: false) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the filters")
        .accessibilityIdentifier("explore.filters")
    }

    private var areaChip: some View {
        Button {
            taps += 1
            Task { await m.nearMe() }
        } label: {
            if let a = m.areaName {
                removable(loc(a), icon: "mappin")
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "location.fill").font(.system(.caption, weight: .bold))
                    Text("Near me")
                }
                .font(.system(.subheadline, weight: .semibold))
                .padding(.horizontal, 16).frame(minHeight: 34)
                // Without a location it isn't on: a tap tries again.
                .foregroundStyle(m.unplaced ? Ember.ink : Ember.selectedText)
                .background { if m.unplaced { GlassFill(shape: Capsule(), dark: true, shadow: false) } else { Capsule().fill(Ember.selectedFill) } }
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.areaName.map { "\(loc($0)). Clear, back to near me" } ?? "Near me. Look again around you")
    }

    /// A selected chip with a cross: the area, or a typed search.
    private func removable(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(.caption, weight: .bold))
            Text(title).lineLimit(1)
            Image(systemName: "xmark").font(.system(.caption2, weight: .bold))
        }
        .font(.system(.subheadline, weight: .semibold))
        .padding(.horizontal, 16).frame(minHeight: 34)
        .foregroundStyle(Ember.selectedText)
        .background(Capsule().fill(Ember.selectedFill))
        .contentShape(Capsule())
    }

    private func toggle(_ title: String, on: Binding<Bool>) -> some View {
        Button { taps += 1; on.wrappedValue.toggle() } label: { Chip(text: title, selected: on.wrappedValue) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    // MARK: Suggestions while typing

    private var suggestions: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Button {
                    typing = false
                    m.query = ""
                    taps += 1
                    Task { await m.nearMe() }
                } label: { suggestionRow(icon: "location.fill", title: String(localized: "Near me"), subtitle: String(localized: "Spots around you")) }
                .buttonStyle(.row)
                Hairline()
                ForEach(Array(m.completions.enumerated()), id: \.offset) { _, c in
                    Button { pick(c) } label: {
                        let plain = c.subtitle.isEmpty || c.subtitle.localizedCaseInsensitiveContains("search")
                        suggestionRow(icon: plain ? "magnifyingglass" : "mappin.and.ellipse", title: c.title, subtitle: c.subtitle)
                    }
                    .buttonStyle(.row)
                    Hairline()
                }
                if !m.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    if finder.query.isEmpty {
                        Button { find() } label: { suggestionRow(icon: "fork.knife", title: String(localized: "Search"), subtitle: "\u{201C}\(m.query)\u{201D}") }
                            .buttonStyle(.row)
                    } else if finder.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 20)
                    } else if finder.items.isEmpty {
                        suggestionRow(icon: "fork.knife", title: String(localized: "We couldn't find a place with that name."), subtitle: "")
                    } else {
                        ForEach(finder.items.prefix(8), id: \.self) { i in
                            let p = Place(item: i)
                            Button { m.query = ""; open(p) } label: { suggestionRow(icon: "fork.knife", title: p.name, subtitle: p.subtitle) }
                                .buttonStyle(.row)
                            Hairline()
                        }
                    }
                    if !finder.query.isEmpty && !finder.loading {
                        Button {
                            typing = false
                            adding = PlaceToAdd(name: m.query.trimmingCharacters(in: .whitespaces), near: m.center)
                        } label: { suggestionRow(icon: "mappin.and.ellipse", title: String(localized: "Can't find it?"), subtitle: String(localized: "Put it on the map yourself.")) }
                            .buttonStyle(.row)
                    }
                }
                if resolving { suggestionRow(icon: "mappin.and.ellipse", title: String(localized: "Finding the area"), subtitle: String(localized: "One moment")).redacted(reason: .placeholder) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.ground)
    }

    private func suggestionRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
                if !subtitle.isEmpty { Text(subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Looks for a spot by the name typed, around the area being explored.
    private func find() {
        let q = m.query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        taps += 1
        finder.setRegion(center: m.center, span: 0.1)
        finder.query = q
    }

    private func pick(_ c: MKLocalSearchCompletion) {
        taps += 1
        resolving = true
        Task {
            let r = await m.choose(c)
            resolving = false
            switch r {
            case .spot(let p): typing = false; m.query = ""; open(p)
            case .done: typing = false
            case .nothing: break
            }
        }
    }

    // MARK: Map

    private func map(_ list: [ExploreSpot], height: CGFloat) -> some View {
        let groups = PinCluster.make(list, in: mapRegion, keep: selected)
        return Map(position: $camera, selection: $tapped) {
            UserAnnotation()
            ForEach(street.marks(beside: list.map(\.place), pins: groups.map(\.center))) { mark in
                Annotation(mark.name, coordinate: mark.at, anchor: mark.anchor) {
                    StreetMark(mark: mark).pinVoice(mark.voice, mark.more) { act(mark.pick, list) }
                }
                .annotationTitles(.hidden)
                .tag(MapSelection(mark.pick))
            }
            ForEach(groups) { g in
                if let s = g.only {
                Annotation(s.place.name, coordinate: s.place.coordinate, anchor: .bottom) {
                    pin(s)
                        .pinVoice(s.place.name) { act(.place(s.place), list) }
                }
                .annotationTitles(selected == s.id ? .visible : s.vouched ? .automatic : .hidden)
                .tag(MapSelection(MapPick.place(s.place)))
                } else {
                Annotation("", coordinate: g.center, anchor: .bottom) {
                    StandingPin(face: .count(g.spots.count), size: 34)
                        .pinVoice(g.voice) { act(g.pick, list) }
                }
                .annotationTitles(.hidden)
                .tag(MapSelection(g.pick))
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: MapSpots.points(level, nil)))
        .mapFeatureSelectionDisabled { $0.kind != .pointOfInterest }
        .onMapCameraChange(frequency: .continuous) { street.moving($0.region) }
        .onMapCameraChange(frequency: .onEnd) { ctx in
            level = MapSpots.level(ctx.region)
            street.look(at: ctx.region, height: detent == .low ? height : nil)
            mapRegion = ctx.region
            if programmatic { programmatic = false; return }
            let c = CLLocation(latitude: m.center.latitude, longitude: m.center.longitude)
            let now = CLLocation(latitude: ctx.region.center.latitude, longitude: ctx.region.center.longitude)
            let spanNow = ctx.region.span.latitudeDelta * 111_000 / 2
            moved = now.distance(from: c) > max(300, m.radius * 0.4) || spanNow > m.radius * 2.5 || spanNow < m.radius * 0.35
        }
        // The sheet went down: there are streets under it to fill in.
        .onChange(of: detent) { _, d in if let r = mapRegion { street.look(at: r, height: d == .low ? height : nil) } }
    }

    /// A pin was tapped, by a finger or by VoiceOver.
    private func act(_ pick: MapPick, _ list: [ExploreSpot]) {
        switch pick {
        case .place(let p):
            taps += 1
            selected = list.first { $0.place == p }?.id
            if detent == .low { withAnimation(Weight.fade) { detent = .mid } }
        case .street(let p): open(p)
        case .several(let all): several = StreetList(places: all)
        case .zoom:
            // Always a real step closer, however far apart the places in the circle are.
            if var r = pick.region {
                if let now = mapRegion { r.span.latitudeDelta = min(r.span.latitudeDelta, now.span.latitudeDelta * 0.4); r.span.longitudeDelta = min(r.span.longitudeDelta, now.span.longitudeDelta * 0.4) }
                taps += 1; withAnimation(Weight.settle) { camera = .region(r) } }
        }
    }

    /// Someone vouches for it: a size larger, and named.
    private func pin(_ s: ExploreSpot) -> some View {
        PlacePin(place: s.place, size: s.vouched ? 30 : 22, picked: selected == s.id)
    }

    // MARK: The sheet

    private var title: String {
        let what = m.text.map { "\u{201C}\($0)\u{201D}" } ?? m.cuisine.map(loc) ?? m.kind.name
        if let a = m.areaName { return a == "This area" ? String(localized: "\(what) in this area") : String(localized: "\(what) in \(locCity(a))") }
        if m.unplaced, m.withFriends.isEmpty { return String(localized: "\(what) in this area") }
        return m.withFriends.isEmpty ? String(localized: "\(what) near you") : m.groupLine(.title(what))
    }

    private struct PickSeen: Equatable { let id: String?; let look: Int; let seen: Bool }
    private func pickSeen(_ top: ExploreSpot?) -> PickSeen { PickSeen(id: m.loading ? nil : top?.id, look: m.look, seen: seen == top?.id) }
    /// Pick for me, out of what this page says it's showing, whether you chose it or it opened that way: "Restaurants,
    /// within 1.5 km" never gives a bar across town.
    private var among: @MainActor (Set<String>) async -> TotalSurprise.Outcome {
        { @MainActor (out: Set<String>) async -> TotalSurprise.Outcome in await m.pick(skipping: out, from: { shownSpots }) }
    }

    private func resultsPanel(list: [ExploreSpot], top: ExploreSpot?, locked: Bool, full: CGFloat, bottom: CGFloat) -> some View {
        let vouched = list.filter { $0.vouched && $0.id != top?.id }
        let rest = list.filter { !$0.vouched }, voted = list.count - rest.count
        return ExploreSheet(detent: $detent, full: full, onMove: { taps += 1 }) {
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Ember.ghost).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.top, 8)
                HStack(alignment: .firstTextBaseline) {
                    Text(title).typo(.section).foregroundStyle(Ember.ink).lineLimit(2)
                    Spacer(minLength: 8)
                }
                Text(m.loading ? String(localized: "Looking around…")
                     : [String(localized: "\(list.count) spots"), voted == 0 ? nil : String(localized: "\(voted) recommended"),
                        String(localized: "within \(ExploreFilters.label(m.radius))")].compactMap(\.self).joined(separator: ", "))
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
        } content: {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("results.top")
                        ways(locked: locked).padding(.top, 16)
                        if !store.friends.isEmpty { withFriends.padding(.top, 16) }
                        if let n = m.note {
                            Text(n).font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 16)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let top {
                            ExploreTopPick(spot: top, origin: m.distanceOrigin, working: m.ranking, lastFree: !pro.canPick, article: $article, turns: $turns,
                                           bottom: bottom,
                                           onSeen: { if $0 { seen = top.id } else if seen == top.id { seen = nil } },
                                           onOpen: { open(top.place) },
                                           onAnother: { taps += 1; passing = nil; m.note = nil; m.another(after: top, in: list) },
                                           onNotForMe: { why in taps += 1; m.notForMe(top, because: why, in: list) })
                                .padding(.top, 16)
                                // Not the bare id: its row in the list has that, and the list kept showing the old card for it.
                                .id("top." + top.id)
                        } else if locked {
                            #if !APPCLIP
                            MorePicksRow(offering: $offering).padding(.top, 16)
                            #endif
                        } else if m.loading || (m.ranking && list.contains(where: \.vouched)) {
                            ExplorePlaceholder.card.padding(.top, 16)
                        } else if let n = m.nearest {
                            Button { taps += 1; open(n.pick.place) } label: {
                                Text("Nothing recommended here yet. Nearest: \(n.pick.place.name)")
                                    .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 16)
                        }
                        if m.loading && list.isEmpty {
                            ForEach(0..<4, id: \.self) { _ in ExplorePlaceholder.row; Hairline() }
                                .padding(.top, 8)
                        }
                        if !m.loading && list.isEmpty { empty }
                        if !vouched.isEmpty {
                            Text(top == nil ? "Recommended" : "More recommended places").typo(.group).foregroundStyle(Ember.ink)
                                .padding(.top, 24).padding(.bottom, 4)
                            ForEach(vouched) { s in row(s) }
                        }
                        if !rest.isEmpty {
                            Text("Other places").font(Typo.secondary).foregroundStyle(Ember.ink2)
                                .padding(.top, 24).padding(.bottom, 4)
                            ForEach(rest) { s in row(s) }
                        }
                        Color.clear.frame(height: 40)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.margin)
                }
                .scrollIndicators(.hidden)
                // Bought from the row: up to the pick that takes its place.
                .onChange(of: pro.active) { _, on in if on { Task { try? await Task.sleep(for: .milliseconds(500)); withAnimation(Weight.fade) { proxy.scrollTo("results.top", anchor: .top) } } } }
                .onChange(of: selected) { _, id in
                    guard let id else { return }
                    withAnimation(Weight.fade) { proxy.scrollTo(id == top?.id ? "top." + id : id, anchor: .top) }
                }
            }
        }
    }

    /// The two other ways to settle it: Chili picks one, or everybody swipes.
    private func ways(locked: Bool) -> some View {
        // Side by side they share the width, so the longer one keeps to its words: half of it broke "Pick with friends" in two.
        func surprise(_ snug: Bool) -> some View { Button {
            taps += 1
            // One look at this page and one surprise are one pick, whichever came first.
            if let p = passing { passing = nil; picks.giveBack(p) }
            if !locked { m.counted = m.look }
            plain { surprising = true }
        } label: { Label("Pick for me", systemImage: "dice").fixedSize(horizontal: snug, vertical: false) }
        .buttonStyle(QuietButtonStyle(height: 44))
        .accessibilityHint("Chili picks one place for you") }
        func showdown(_ snug: Bool, short: Bool = false) -> some View { Button {
            taps += 1
            leave()
            // It opens over the whole app, so this page has to be gone first.
            Task { try? await Task.sleep(for: .milliseconds(700)); sd.open() }
        } label: { Label(short ? "With friends" : "Pick with friends", systemImage: "person.2").fixedSize(horizontal: snug, vertical: false) }
        .buttonStyle(QuietButtonStyle(height: 44))
        .accessibilityLabel("Pick with friends")
        .accessibilityHint("Everyone swipes and one spot wins") }
        let door = Switches.pickForMe.isOn
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { if door { surprise(true) }; showdown(true) }
            // The small iPhone: the longer one says it shorter, so the two still sit side by side.
            HStack(spacing: 8) { if door { surprise(true) }; showdown(true, short: true) }
            VStack(spacing: 8) { if door { surprise(false) }; showdown(false) }
        }
    }

    /// Tap who's coming: their spots and tastes go into the picks.
    private var withFriends: some View {
        let sharing = store.friends.filter { FriendProfiles.shared.summary($0, store: store).sharing }
        return VStack(alignment: .leading, spacing: 8) {
            if !sharing.isEmpty {
                Text(m.withFriends.isEmpty ? String(localized: "Who's coming?") : m.groupLine(.picking)).typo(.group).foregroundStyle(Ember.ink)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(sharing) { f in
                            FriendPickFace(friend: f, on: m.withFriends.contains { $0.id == f.id }, size: 46) { taps += 1; m.toggle(f) }
                        }
                    }
                    // The faces sit in the middle of wider columns: drawn in by that much, so the first starts on the margin.
                    .padding(.leading, Theme.margin - 6).padding(.trailing, Theme.margin)   // design-ok: as above
                }
                .padding(.horizontal, -Theme.margin)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(net.online ? "Nothing here yet. Try a wider area or another kind." : "You're offline, and picks need a signal.")
                .typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if m.openNow || m.hitListOnly || m.friendsOnly || m.maxPrice != nil || m.cuisine != nil {
                    GlassButton(title: String(localized: "Clear filters"), icon: "line.3.horizontal.decrease") {
                        taps += 1; m.openNow = false; m.hitListOnly = false; m.friendsOnly = false; m.maxPrice = nil; m.setCuisine(nil)
                    }
                } else if m.radius < 40_000 {
                    GlassButton(title: String(localized: "Wider area"), icon: "arrow.up.left.and.arrow.down.right") { taps += 1; m.widen() }
                }
            }
        }
        .padding(.top, 24)
    }

    private func row(_ s: ExploreSpot) -> some View {
        VStack(spacing: 0) {
            ExploreRow(spot: s, origin: m.distanceOrigin, saved: store.wantToGo.contains(s.place), onOpen: { open(s.place) }) {
                taps += 1
                let on = !store.wantToGo.contains(s.place)
                store.undoable(on ? String(localized: "Added \(s.place.name) to your Hit list") : String(localized: "Took \(s.place.name) off your Hit list")) { store.setHitList(s.place, on: on) }
            }
            .background(Ember.wash.opacity(selected == s.id ? 1 : 0).padding(.horizontal, -Theme.margin))
            Hairline()
        }
        .id(s.id)
    }

    private func plain(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }
}

// MARK: - The top pick card

struct ExploreTopPick: View {
    let spot: ExploreSpot
    let origin: CLLocation
    var working = false
    /// Nothing left after this one.
    var lastFree = false
    @Binding var article: WebPage?
    /// Each tap on refresh is one full turn of its arrow.
    @Binding var turns: Int
    /// Where the screen ends, and told whether the photo with its name is above that.
    var bottom: CGFloat = .infinity
    var onSeen: (Bool) -> Void = { _ in }
    var onOpen: () -> Void
    var onAnother: () -> Void
    var onNotForMe: (TastePrefs.NotForMe) -> Void
    @EnvironmentObject var store: Store
    @State private var taps = 0

    private var place: Place { spot.place }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Top pick").kicker()
                Spacer(minLength: 8)
                Button { turns += 1; onAnother() } label: {
                    Image(systemName: "arrow.clockwise").scaledFont(16, .bold, cap: 1.3).foregroundStyle(Ember.ink)
                        .rotationEffect(.degrees(Double(turns) * 360))
                        .animation(.spring(response: 0.55, dampingFraction: 0.7), value: turns)
                        .frame(width: 44, height: 44)
                        .quiet(Circle())
                        .opacity(working ? 0.5 : 1)
                }
                .buttonStyle(.circle)
                .disabled(working)
                .accessibilityLabel(working ? "Picking" : "Another pick")
            }
            if lastFree {
                Text("That was your last free pick this month.").font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 12) {
                    SpotHero(place: place, item: spot.item, size: CGSize(width: 900, height: 560))
                        .frame(height: 200)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        .onGeometryChange(for: Bool.self) { [bottom] in $0.frame(in: .global).maxY <= bottom + 1 } action: { onSeen($0) }
                    Text(ExploreRow.meta(spot, origin: origin)).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Opens the spot's page")
            ForEach(spot.vouches.sorted { $0.strength > $1.strength }, id: \.self) { v in vouchLine(v) }
            if let mine = spot.mine, !spot.vouches.contains(where: { $0.kind == .mine }) {
                Label(ExploreVouch.says(String(localized: "You"), mine), systemImage: mine.symbol).font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            HStack(spacing: 12) {
                EmberButton(title: String(localized: "Go"), icon: "arrow.triangle.turn.up.right.diamond.fill", height: 44) {
                    let m = spot.item ?? { let i = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate)); i.name = place.name; return i }()
                    m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                }
                let saved = store.wantToGo.contains(place)
                GlassButton(title: String(localized: "Hit list"), icon: saved ? "bookmark.fill" : "bookmark", height: 44) {
                    store.undoable(saved ? String(localized: "Took \(place.name) off your Hit list") : String(localized: "Added \(place.name) to your Hit list")) { store.setHitList(place, on: !saved) }
                }
                Menu {
                    MenuItems {
                        ForEach(TastePrefs.NotForMe.allCases) { why in
                            Button(why.title) { onNotForMe(why) }
                        }
                    }
                } label: {
                    IconCircleLabel(icon: "hand.thumbsdown", size: 46)
                }
                .accessibilityLabel("Not for me")
                .simultaneousGesture(TapGesture().onEnded { taps += 1 })
                .disabled(working)
            }
        }
        .padding(16)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .sensoryFeedback(.selection, trigger: taps)
        .transition(.opacity)
    }

    private func vouchLine(_ v: ExploreVouch) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if !v.friends.isEmpty {
                HStack(spacing: -8) {
                    ForEach(v.friends.prefix(3), id: \.id) { f in
                        Avatar(friend: f, size: 26).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
                    }
                }
            } else {
                Image(systemName: v.icon).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link).frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(v.line).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                    if !v.friends.isEmpty, let r = v.rating { Image(systemName: r.symbol).scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true) }
                }
                if let u = v.url.flatMap(URL.init(string:)) {
                    Button { taps += 1; article = WebPage(url: u) } label: {
                        HStack(spacing: 4) {
                            Text(v.source ?? u.host() ?? String(localized: "Source"))
                            Image(systemName: "arrow.up.right").font(.system(.caption2, weight: .bold))
                        }
                    }
                    .buttonStyle(.textLink)
                } else if let src = v.source {
                    Text(src).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
        }
    }
}

// MARK: - A row

struct ExploreRow: View {
    let spot: ExploreSpot
    let origin: CLLocation
    let saved: Bool
    var onOpen: () -> Void
    var onSave: () -> Void
    @State private var open: OpenToday = .unknown
    @ObservedObject private var closedPlaces = ClosedPlaces.shared

    static func distance(_ p: Place, from o: CLLocation) -> String {
        let m = CLLocation(latitude: p.lat, longitude: p.lng).distance(from: o)
        return m >= 1000 ? String(format: "%.1f km", m / 1000) : "\(max(10, Int(m / 10) * 10)) m"
    }
    static func meta(_ s: ExploreSpot, origin: CLLocation) -> String {
        let area = s.place.areaName ?? s.place.area
        return [loc(s.place.realCuisine ?? s.place.experience.single), area.isEmpty ? nil : area, distance(s.place, from: origin)]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var openText: (String, Bool)? {
        if let g = spot.ranked?.google?.openNow { return g ? (String(localized: "Open now"), true) : (String(localized: "Closed now"), false) }
        switch open {
        case .open: return (String(localized: "Open now"), true)
        case .opensAt(let m): return (String(localized: "Opens \(OpeningHours.clock(m))"), false)
        case .shut: return (String(localized: "Closed today"), false)
        case .unknown: return nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 12) {
                    PlaceThumb(place: spot.place, item: spot.item, size: CGSize(width: 140, height: 140), corner: 12)
                        .frame(width: 60, height: 60)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(spot.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        Text(Self.meta(spot, origin: origin)).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
                        if closedPlaces.isClosed(spot.place) {
                            ClosedForGoodLabel()
                        } else if let o = openText {
                            Text(o.0).font(Typo.caption.weight(.semibold)).foregroundStyle(o.1 ? Theme.green : Ember.ink2)
                        }
                        ForEach(spot.vouches.sorted { $0.strength > $1.strength }, id: \.self) { v in badge(v) }
                        if let mine = spot.mine, !spot.vouches.contains(where: { $0.kind == .mine }) {
                            Label(ExploreVouch.says(String(localized: "You"), mine), systemImage: mine.symbol).font(Typo.caption).foregroundStyle(Ember.ink2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .opacity(closedPlaces.isClosed(spot.place) ? 0.5 : 1)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            Button(action: onSave) {
                Image(systemName: saved ? "bookmark.fill" : "bookmark")
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(saved ? Ember.ink : Ember.ink2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityLabel(saved ? "Take off your hit list" : "Save to your hit list")
        }
        .task(id: spot.id) {
            _ = await CityClock.known(spot.place)
            open = RightNow.today(spot.place)
            // Hours for the spots with a vote, which are the ones you'll most likely open.
            guard spot.vouched, open == .unknown, !AppConfig.demo else { return }
            _ = await PlaceInfoStore.shared.info(for: spot.place)
            open = RightNow.today(spot.place)
        }
    }

    /// Who vouched: friends' faces, or the kind of vote, in a line. Not a pill: nothing to tap.
    private func badge(_ v: ExploreVouch) -> some View {
        HStack(spacing: 8) {
            if !v.friends.isEmpty {
                HStack(spacing: -8) {
                    ForEach(v.friends.prefix(3), id: \.id) { f in
                        Avatar(friend: f, size: 18).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 1.5))
                    }
                }
            } else {
                Image(systemName: v.rating?.symbol ?? v.icon).font(.system(.caption2, weight: .bold))
            }
            Text(v.line).lineLimit(2)
            if !v.friends.isEmpty, let r = v.rating { Image(systemName: r.symbol).font(.system(.caption2, weight: .bold)).accessibilityHidden(true) }
        }
        .font(Typo.caption)
        .foregroundStyle(Ember.ink2)
    }
}

// MARK: - A page that fades in and out (no slide)

struct ExploreFade<Content: View>: View {
    var close: () -> Void
    @ViewBuilder var content: (_ done: @escaping () -> Void) -> Content
    @State private var shown = false
    var body: some View {
        content(fadeOut)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(Weight.fade) { shown = true } }
            .presentationBackground(.clear)
    }
    private func fadeOut() {
        withAnimation(Weight.fade) { shown = false }
        Task { try? await Task.sleep(for: .milliseconds(200)); close() }
    }
}


/// Steady stand-ins while Apple and the server answer: the same size as what replaces them, so nothing jumps.
enum ExplorePlaceholder {
    static var card: some View {
        RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
            .fill(Ember.wash)
            .frame(height: 210)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Finding the pick")
    }
    static var row: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ember.wash).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Ember.wash).frame(width: 160, height: 12)
                Capsule().fill(Ember.wash).frame(width: 100, height: 10)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 72)
        .accessibilityHidden(true)
    }
}

/// Pins that would sit on top of each other at this zoom, as one counted pin. It splits as you zoom in.
struct PinCluster: Identifiable {
    let spots: [ExploreSpot]
    var id: String { only?.id ?? "group-" + spots.map(\.id).sorted().joined(separator: "+") }
    var only: ExploreSpot? { spots.count == 1 ? spots[0] : nil }
    var center: CLLocationCoordinate2D {
        let n = Double(spots.count)
        return CLLocationCoordinate2D(latitude: spots.reduce(0) { $0 + $1.place.coordinate.latitude } / n,
                                      longitude: spots.reduce(0) { $0 + $1.place.coordinate.longitude } / n)
    }
    /// Tapped: closer in, or the list of them when they share one spot and no zoom pulls them apart.
    var pick: MapPick {
        let la = spots.map(\.place.lat), lo = spots.map(\.place.lng)
        return max((la.max() ?? 0) - (la.min() ?? 0), (lo.max() ?? 0) - (lo.min() ?? 0)) < 0.00015 ? .several(spots.map(\.place)) : .zoom(region)
    }
    var voice: String { if case .several = pick { String(localized: "\(spots.count) places") } else { String(localized: "\(spots.count) spots here. Zooms in.") } }
    /// Close enough in to pull them apart.
    var region: MKCoordinateRegion {
        let la = spots.map(\.place.coordinate.latitude), lo = spots.map(\.place.coordinate.longitude)
        let span = max((la.max() ?? 0) - (la.min() ?? 0), (lo.max() ?? 0) - (lo.min() ?? 0), 0.0006)
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: span * 2.4, longitudeDelta: span * 2.4))
    }

    /// Best first, so a cluster forms around the better spot. The one you've picked always stands alone.
    static func make(_ list: [ExploreSpot], in region: MKCoordinateRegion?, keep: String?) -> [PinCluster] {
        guard let region, region.span.longitudeDelta > 0 else { return list.map { PinCluster(spots: [$0]) } }
        let perDegree = UIScreen.main.bounds.width / region.span.longitudeDelta
        let squash = cos(region.center.latitude * .pi / 180)
        // About a pin's width apart on screen, and further up and down: pins stand, and the front one's head hides the
        // foot of the one behind it.
        func near(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, _ w: Double) -> Bool {
            let x = abs(a.longitude - b.longitude) * perDegree, y = abs(a.latitude - b.latitude) * perDegree / max(squash, 0.1)
            return hypot(x, y) < w || (x < w * 0.42 && y < w * 1.2)
        }
        var groups: [[ExploreSpot]] = [], alone: [PinCluster] = []
        for s in list {
            if s.id == keep { alone.append(PinCluster(spots: [s])); continue }
            let c = s.place.coordinate
            if let i = groups.firstIndex(where: { near($0[0].place.coordinate, c, 30) }) { groups[i].append(s) } else { groups.append([s]) }
        }
        // A circle sits in the middle of its spots, which can be on top of the next one: those become one, until none touch.
        var out = groups.map { PinCluster(spots: $0) }
        var at = out.map(\.center)
        var i = 0
        while i < out.count {
            if let j = out.indices.first(where: { j in
                j != i && near(at[i], at[j], out[i].only == nil || out[j].only == nil ? 34 : 30)
            }) {
                let (first, second) = (min(i, j), max(i, j))
                out[first] = PinCluster(spots: out[first].spots + out[second].spots)
                at[first] = out[first].center
                out.remove(at: second); at.remove(at: second)
                i = 0
            } else { i += 1 }
        }
        return out + alone
    }
}
