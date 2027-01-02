import MapKit
import CoreLocation
import Contacts
import SwiftUI

/// Free, on-device place search through Apple Maps. No per-search cost.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            completer.queryFragment = query
            scheduleLive()
        }
    }
    /// Spots around a point (near me, a photo, a link). Kept apart from typed results.
    @Published var nearbyItems: [MKMapItem] = []
    private var liveTask: Task<Void, Never>?
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var locationDenied = false

    /// Before location or a city is known: the main city of the phone's region (Settings > General > Language &
    /// Region), else London.
    static var fallback: MKCoordinateRegion {
        let c = Locale.current.region.flatMap { regionCities[$0.identifier] } ?? regionCities["GB"]!
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng),
                                  span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
    }

    /// Each country's capital, or its biggest city where that's where people eat out.
    static let regionCities: [String: (lat: Double, lng: Double)] = [
        "SG": (1.3521, 103.8198), "GB": (51.5072, -0.1276), "US": (40.7128, -74.0060), "CA": (43.6532, -79.3832),
        "MX": (19.4326, -99.1332), "BR": (-23.5505, -46.6333), "AR": (-34.6037, -58.3816), "CL": (-33.4489, -70.6693),
        "CO": (4.7110, -74.0721), "PE": (-12.0464, -77.0428), "IE": (53.3498, -6.2603), "FR": (48.8566, 2.3522),
        "DE": (52.5200, 13.4050), "ES": (40.4168, -3.7038), "PT": (38.7223, -9.1393), "IT": (41.9028, 12.4964),
        "NL": (52.3676, 4.9041), "BE": (50.8503, 4.3517), "LU": (49.6116, 6.1319), "CH": (47.3769, 8.5417),
        "AT": (48.2082, 16.3738), "DK": (55.6761, 12.5683), "SE": (59.3293, 18.0686), "NO": (59.9139, 10.7522),
        "FI": (60.1699, 24.9384), "IS": (64.1466, -21.9426), "PL": (52.2297, 21.0122), "CZ": (50.0755, 14.4378),
        "HU": (47.4979, 19.0402), "GR": (37.9838, 23.7275), "TR": (41.0082, 28.9784), "RO": (44.4268, 26.1025),
        "HR": (45.8150, 15.9819), "UA": (50.4501, 30.5234), "RU": (55.7558, 37.6173), "IL": (32.0853, 34.7818),
        "AE": (25.2048, 55.2708), "SA": (24.7136, 46.6753), "QA": (25.2854, 51.5310), "EG": (30.0444, 31.2357),
        "MA": (31.6295, -7.9811), "ZA": (-33.9249, 18.4241), "NG": (6.5244, 3.3792), "KE": (-1.2921, 36.8219),
        "IN": (19.0760, 72.8777), "PK": (24.8607, 67.0011), "LK": (6.9271, 79.8612), "BD": (23.8103, 90.4125),
        "NP": (27.7172, 85.3240), "CN": (31.2304, 121.4737), "HK": (22.3193, 114.1694), "MO": (22.1987, 113.5439),
        "TW": (25.0330, 121.5654), "JP": (35.6762, 139.6503), "KR": (37.5665, 126.9780), "TH": (13.7563, 100.5018),
        "MY": (3.1390, 101.6869), "ID": (-6.2088, 106.8456), "PH": (14.5995, 120.9842), "VN": (10.8231, 106.6297),
        "KH": (11.5564, 104.9282), "AU": (-33.8688, 151.2093), "NZ": (-36.8485, 174.7633),
    ]

    static var start: MKCoordinateRegion {
        guard let c = CLLocationManager().location?.coordinate else { return fallback }
        return MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
    }

    static let foodFilter = MKPointOfInterestFilter(including: [
        .restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife, .foodMarket,
    ])

    /// For "near me" lists. Food markets are asked for because Apple files some cafés there; `unsureLast` puts the grocers at the end.
    static let nearFilter = foodFilter

    /// Boss's rule: whatever Apple Maps offers, Chili shows. So a list never drops a place; grocers and things Apple
    /// can't say are food go to the end of it.
    static func unsure(_ i: MKMapItem) -> Bool { isGrocer(i) || !eats(i) }
    /// The map's answers first, a few at a time with a breath between, so nothing waits when they're put together: the
    /// same places come back in one answer after another, and each is worked out once.
    private static func readied(_ items: [MKMapItem]) async {
        var new = 0
        for i in items {
            guard let id = i.identifier?.rawValue, looks[id] == nil else { continue }
            if looks.count > 5000 { looks = [:] }
            looks[id] = Look(i)
            new += 1
            if new % 5 == 0 { try? await Task.sleep(for: .milliseconds(4)) }
        }
    }
    private static var looks: [String: Look] = [:]
    private static func look(_ i: MKMapItem) -> Look { i.identifier.flatMap { looks[$0.rawValue] } ?? Look(i) }
    /// `unsure`, already worked out for the map.
    static func doubtful(_ i: MKMapItem) -> Bool { look(i).unsure }
    static func grocer(_ i: MKMapItem) -> Bool { look(i).grocer }
    static func unsureLast(_ items: [MKMapItem]) -> [MKMapItem] {
        let doubtful = items.map { look($0).unsure }
        return zip(items, doubtful).filter { !$0.1 }.map(\.0) + zip(items, doubtful).filter { $0.1 }.map(\.0)
    }

    /// Never somewhere to eat or drink. Everything else Apple has can turn up, whatever it's filed under.
    static let neverFood: [MKPointOfInterestCategory] = [
        .airport, .atm, .bank, .carRental, .evCharger, .fireStation, .fitnessCenter, .gasStation, .hospital, .laundry, .library,
        .parking, .pharmacy, .police, .postOffice, .publicTransport, .restroom, .school, .university,
    ]

    /// For things Chili says first (a "how was it?", Siri's Log it): only when we're sure it serves.
    static func sure(_ items: [MKMapItem]) -> [MKMapItem] {
        items.filter { i in
            let name = i.name ?? ""
            return !Surprise.isJunk(name) && (i.pointOfInterestCategory != .foodMarket || KindHints.serves(name))
        }
    }

    /// Apple says it's somewhere to eat or drink, or its name does. A games shop filed under something else isn't what you'd log.
    static func serves(_ i: MKMapItem) -> Bool {
        let food: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife, .foodMarket]
        return i.pointOfInterestCategory.map(food.contains) ?? false || KindHints.serves(i.name ?? "")
    }

    private static let grocers = ["mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "groceries",
                                  "foodstuff", "foodstuffs", "butcher", "butchers", "butchery", "meat", "meats", "fishmonger", "convenience", "trading",
                                  "7-eleven", "gs25", "cu", "emart24", "ministop", "familymart", "lawson", "\u{C138}\u{BE10}\u{C77C}\u{B808}\u{BE10}", "\u{C774}\u{B9C8}\u{D2B8}24", "\u{BBF8}\u{B2C8}\u{C2A4}\u{D1B1}", "fairprice", "cold storage", "sheng siong", "carrefour", "spinneys", "waitrose", "tesco", "sainsburys",
                                  "co-op", "spar", "family mart", "circle k", "lidl", "aldi",
                                  "mini market", "minimarket", "s\u{00FC}permarket", "bakkal", "kasap", "et \u{00FC}r\u{00FC}nleri", "a101", "bim", "migros", "macrocenter",
                                  "بقالة", "سوبرماركت", "سوبر ماركت", "هايبرماركت", "هايبر ماركت", "ملحمة", "لحوم", "تموينات"]
    /// Apple files grocers and some cafés together, as food markets. A name that serves food or drink wins.
    static func isGrocer(_ i: MKMapItem) -> Bool {
        guard i.pointOfInterestCategory == .foodMarket, let name = i.name else { return false }
        return has(name, grocers) && !KindHints.serves(name)
    }

    /// Whole words only.
    nonisolated static func has(_ name: String, _ words: [String]) -> Bool {
        func plain(_ s: String) -> String {
            " " + s.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
                .split { !($0.isLetter || $0.isNumber) }.joined(separator: " ") + " "
        }
        // The words are the same few lists every time, so each is made plain once.
        func word(_ w: String) -> String {
            if let k = plainWords.object(forKey: w as NSString) { return k as String }
            let p = plain(w)
            plainWords.setObject(p as NSString, forKey: w as NSString)
            return p
        }
        let n = plain(name)
        return words.contains { n.contains(word($0)) }
    }
    nonisolated(unsafe) private static let plainWords = NSCache<NSString, NSString>()

    func setRegion(center: CLLocationCoordinate2D, span: Double) {
        // "Anywhere" is a whole-world span; MapKit wants a real one (latitude under 180, longitude under 360).
        let lat = min(span * 4, 60.0), lng = min(span * 5, 80.0)
        region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: lat, longitudeDelta: lng))
        completer.region = region
    }
    /// Where the phone is when it already knows, else the phone's region until a city is set.
    private(set) var region = PlaceSearch.start

    private let completer = MKLocalSearchCompleter()
    private let location = CLLocationManager()

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.start
        completer.resultTypes = .pointOfInterest
        completer.pointOfInterestFilter = Self.foodFilter
        location.delegate = self
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.completions = Array(results.prefix(12)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    @Published var items: [MKMapItem] = []
    @Published var loading = false
    /// Still looking after a good few seconds: time to offer another way on.
    @Published var slow = false
    /// Nothing came back because nothing got through, not because there's no such place. iOS can call a dead line online.
    @Published var unheard = false
    private static var gotThrough = Date.distantPast, failed = Date.distantPast
    private var slowTask: Task<Void, Never>?

    /// Search as you type: wait for a pause, then ask Apple Maps.
    private func scheduleLive() {
        liveTask?.cancel(); slowTask?.cancel()
        slow = false; unheard = false
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { items = []; somewhere = nil; loading = false; return }
        loading = true
        slowTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, self.loading else { return }
            self.slow = true
        }
        liveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.search(q)
        }
    }

    /// Where you are right now, if location is on. Used for distances.
    var here: CLLocation? { location.location }

    /// Searches twice at once: around the city you're browsing, and wherever Apple thinks you mean
    /// (your location, or a city named in the query). So "saddle" finds every outlet, wherever you are.
    func search(_ text: String) async {
        loading = true
        let began = Date.now
        let expanded = SearchWords.expand(text)
        let found = SearchWords.area(in: expanded)
        async let near = run(expanded, region: region)
        async let wide = run(expanded, region: nil)
        // "baker and cook dempsey": search "baker and cook" in and around Dempsey too, since Apple's address says Tanglin.
        async let zoned: [MKMapItem] = inArea(found)
        // The streets around you, on their own: a small place next door gets lost in a search of the whole city.
        async let local: [MKMapItem] = nextDoor(expanded)
        let (a, b, z, n) = await (near, wide, zoned, local)
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }   // the query moved on
        var inZone: [MKMapItem] = []
        if let f = found {
            let c = CLLocation(latitude: f.area.center.latitude, longitude: f.area.center.longitude)
            inZone = z.filter { ($0.placemark.location?.distance(from: c) ?? .infinity) <= f.area.radius * 1.5 }
        }
        var all = Self.merged(inZone + n + a + b + z)
        zone = found.map { ($0.area.center, $0.area.radius * 1.5) }
        // Anywhere else: "dishoom shoreditch", "holland v dtf", "din tai fung jewel". People search by the area
        // they know, not the address line, so whenever a query has two or more words, try its last or first one
        // to three words as a neighbourhood, street, mall or landmark, and search the rest around it. The first
        // place where the rest really turns up wins, and its outlets go first.
        // A place nearby already called that needs no guessing (and Apple limits how often a phone can ask).
        let point = here?.coordinate ?? region.center
        let origin = CLLocation(latitude: point.latitude, longitude: point.longitude)
        func away(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: origin) ?? .infinity }
        func close(_ i: MKMapItem) -> Bool { away(i) < 50_000 }
        func named(_ i: MKMapItem) -> Bool { SearchWords.nameMatches(i.name ?? "", expanded) }
        var spoken: Somewhere?
        if let f = found, inZone.contains(where: { SearchWords.nameMatches($0.name ?? "", f.rest) }) {
            spoken = Somewhere(name: f.area.name, rest: f.rest, center: f.area.center, radius: f.area.radius * 1.5)
        }
        // "din tai fung ion orchard" isn't a "din tai fung ion" in Orchard: an area from our own list that came to nothing is a guess like any other.
        if spoken == nil, !all.contains(where: { named($0) && close($0) }) {
            // "Odette Singapore" is Odette, in Singapore: the town the results are in is never the name of the place.
            let towns = Set(all.flatMap { [$0.placemark.locality, $0.placemark.administrativeArea, $0.placemark.country] }.compactMap { $0.map(Self.plain) })
            let there = await around(expanded, near: point, towns: towns)
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            if let there {
                // Found: a place by another name in another country is no help any more.
                all = Self.merged(there.hits + all.filter { close($0) || SearchWords.nameMatches($0.name ?? "", there.place.rest) })
                spoken = there.place
                zone = (there.place.center, there.place.radius)
            }
        }
        // Apple's suggestions know branches its search leaves out: "Din Tai Fung @ ION Orchard" was only ever a suggestion. One
        // that carries the name and the somewhere typed is the place meant.
        func inMall(_ i: MKMapItem) -> Bool {
            guard let w = spoken, w.holds(i) else { return false }
            Self.settle(i, asked: false)
            return Self.mall(of: Place(item: i).id).map { SearchWhere.match(w.name, name: $0) > 1 } == true
        }
        if spoken?.wish != true, !all.contains(where: { inMall($0) || (named($0) && close($0)) }),
           let c = completions.first(where: { c in
               SearchWords.nameMatches(c.title, expanded)
                   || spoken.map { SearchWords.nameMatches(c.title, $0.rest) && SearchWhere.match($0.name, name: c.title, address: [c.title, c.subtitle]) > 0 } == true
           }), let hit = await resolve(c) {
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            if close(hit) || spoken?.holds(hit) == true { all = Self.merged([hit] + all) }
        }
        // New spots reach Google weeks or months before Apple Maps (Beans & Brews in Dubai, two months open, wasn't on
        // Apple at all). When nothing Apple found carries the name typed, ask Google through our server, and put its
        // matches first. Apple stays the free first try; this costs nothing while it's inside Google's free tier.
        // "Nearby" is 50 km: a Beans N Brews in India doesn't count when you're searching in Dubai.
        // "Nala, Mall of Emirates" is found once there's a Nala at the mall, though no name has all those words in it.
        var namedNearby = spoken != nil || all.contains { named($0) && close($0) }
        // The same name across town isn't the one on your street: 鱼汤•板面 is 298 m away, another one is 10 km away.
        // (And a namesake 1 km off isn't the Kemuri 10 m away.)
        let onYourStreets = found != nil || spoken != nil || here == nil || all.contains { named($0) && away($0) < 300 }
        // Not yet: show what there is, and look harder once the typing stops (Apple limits how often a phone can ask, and
        // Google's day is capped per person, so half a name shouldn't use either up).
        if !namedNearby || !onYourStreets {
            somewhere = spoken
            if let spoken { for i in all where spoken.holds(i) { Self.settle(i, asked: false) } }
            items = ordered(all, for: expanded, from: origin)
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, text == query.trimmingCharacters(in: .whitespaces) else { return }
            // Your own streets first: everything Apple has there, by this name, a shorter one or one that sounds the same.
            let beside = await onMyStreets(expanded)
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            if namedNearby {
                all = Self.merged(beside.found + all)
            } else {
                // The same name written another way ("Rio's Coffee Lounge" is "Rio's Coffee" on Apple Maps), or one Apple
                // files as a shop or a hotel.
                async let other = looser(expanded, near: point)
                async let misfiled = outsideFood(expanded, near: point)
                let (o, m) = await (other, misfiled)
                guard text == query.trimmingCharacters(in: .whitespaces) else { return }
                // "Nova Cafe" finding "Nova Pizza", or two sounds alike next door, isn't proof: show it, and still ask Google.
                namedNearby = beside.exact || o.exact || m.contains(where: close)
                all = Self.merged(beside.found + (o.same + m).filter(close) + all + o.maybe.filter(close))
            }
        }
        // Some spots are on Apple Maps only in Arabic, and Apple finds nothing for an English spelling of them. Ask it
        // again with the likely Arabic ones, and keep what sounds like the name typed.
        if text.count >= 4, !namedNearby, SpotNames.arabicSpoken(lat: point.latitude, lng: point.longitude) {
            let hits = await inArabic(expanded, near: point).filter(close)
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            if !hits.isEmpty {
                all = Self.merged(hits + all)
                namedNearby = true
            }
        }
        // Two letters are a whole name in Chinese or Japanese.
        if text.count >= (SpotNames.hasOther(text) ? 2 : 3), !namedNearby {
            let extra = await Self.google(expanded, near: point)
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            let byName = extra.filter(named)
            // Google reads names across alphabets better than we can (kanji most of all): its top answers nearby in
            // another alphabet go ahead of Apple's, which don't carry the name at all.
            let other = extra.prefix(2).filter { SpotNames.otherScript($0.name ?? "", than: expanded) && close($0) }
            all = Self.merged(byName + other + all + extra)
        }
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }
        // Apple leaves branches out of a short name: "Nala" gave two of the four in Dubai and not the one in the mall, and
        // "Nala cafe" gave them all.
        if spoken == nil, text.count >= 3 {
            let mine = all.filter { named($0) && close($0) }
            if (1...8).contains(mine.count), let word = Self.kindWord(mine[0]), !SearchWhere.tokens(expanded).contains(word) {
                let more = await run(expanded + " " + word, region: MKCoordinateRegion(center: point, latitudinalMeters: 45_000, longitudinalMeters: 45_000))
                guard text == query.trimmingCharacters(in: .whitespaces) else { return }
                all = Self.merged(all + more.filter { named($0) && close($0) })
            }
        }
        somewhere = spoken
        // The mall just looked up is known, so its places say so at once.
        if let spoken { for i in all where spoken.holds(i) { Self.settle(i, asked: false) } }
        items = ordered(all, for: expanded, from: origin)
        unheard = all.isEmpty && Self.failed >= began && Self.gotThrough < began
        loading = false; slow = false
        await nameMalls(Array(items.prefix(8)), for: text)
    }

    private static func kindWord(_ i: MKMapItem) -> String? {
        switch i.pointOfInterestCategory {
        case .cafe: "cafe"
        case .restaurant: "restaurant"
        case .bakery: "bakery"
        case .nightlife: "bar"
        default: nil
        }
    }

    /// The places called what was typed go first: on your own streets, then the exact name, then the nearest. Everything
    /// else keeps Apple's order, and what may not be food at all goes last. When the query named an area, its places already lead.
    private func ordered(_ all: [MKMapItem], for q: String, from origin: CLLocation) -> [MKMapItem] {
        let real = all.filter { Self.eats($0, named: q) }, doubtful = all.filter { !Self.eats($0, named: q) }
        guard zone == nil else { return real + doubtful }
        let names = [q] + SearchWords.looser(q).same
        var first: [(rank: Int, metres: Double, item: MKMapItem)] = [], rest: [MKMapItem] = []
        for i in real {
            let d = i.placemark.location?.distance(from: origin) ?? .infinity
            let exact = names.contains { Self.sameName(i.name, $0) }
            if d < 50_000, exact || SearchWords.nameMatches(i.name ?? "", q) {
                first.append((d < 3000 ? (exact ? 0 : 1) : (exact ? 2 : 3), d, i))
            } else { rest.append(i) }
        }
        return first.sorted { ($0.rank, $0.metres) < ($1.rank, $1.metres) }.map(\.item) + rest.filter { !Self.isGrocer($0) } + rest.filter(Self.isGrocer) + doubtful
    }

    private static let services = ["bank", "banks", "atm", "pharmacy", "chemist", "hospital", "clinic", "school", "university", "insurance",
                                   "trust", "banking", "salon", "laundry", "dentist", "dental", "mosque", "church", "petrol", "صيدلية", "بنك", "مستشفى", "مدرسة"]
    /// Apple's filter lets through anything it has no category for, banks and pharmacies included. Those count as food when
    /// the name says they serve, or when it's the name typed and not plainly something else. False sorts it last, never out.
    private static func eats(_ i: MKMapItem, named q: String? = nil) -> Bool {
        guard i.pointOfInterestCategory == nil else { return true }
        let name = i.name ?? ""
        if KindHints.serves(name) { return true }
        guard let q else { return false }
        return SearchWords.nameMatches(name, q) && !has(name, services)
    }

    private struct GoogleSpot: Decodable {
        let id: String, name: String, lat: Double, lng: Double
        let street: String?, area: String?, city: String?, country: String?, kind: String?
    }
    private struct GoogleFound: Decodable { let places: [GoogleSpot] }

    /// Google's listings for a name, near a point, as map items the rest of search already knows how to show.
    /// Signed out, offline or over the day's cap, this is just empty.
    static func google(_ text: String, near c: CLLocationCoordinate2D) async -> [MKMapItem] {
        guard API.token != nil else { return [] }
        let q = ["q": text, "lat": String(format: "%.2f", c.latitude), "lng": String(format: "%.2f", c.longitude)]
        guard let found: GoogleFound = try? await API.call("GET", "/places/find", query: q, timeout: 8) else { return [] }
        return found.places.map { s in
            let a = CNMutablePostalAddress()
            // Only what Google gave: an empty field would read as a blank area or city instead of none.
            if let v = s.street, !v.isEmpty { a.street = v }
            if let v = s.area, !v.isEmpty { a.subLocality = v }
            if let v = s.city, !v.isEmpty { a.city = v }
            if let v = s.country, !v.isEmpty { a.isoCountryCode = v }
            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng), postalAddress: a))
            item.name = s.name
            switch s.kind {
            case "cafe": item.pointOfInterestCategory = .cafe
            case "bar": item.pointOfInterestCategory = .nightlife
            case "bakery": item.pointOfInterestCategory = .bakery
            default: item.pointOfInterestCategory = .restaurant
            }
            return item
        }
    }

    private static func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }

    private func inArea(_ f: (area: SearchWords.Area, rest: String)?) async -> [MKMapItem] {
        guard let f, !f.rest.isEmpty else { return [] }
        return await run(f.rest, region: MKCoordinateRegion(center: f.area.center, latitudinalMeters: f.area.radius * 2, longitudinalMeters: f.area.radius * 2))
    }

    /// The area being searched in, when the query named one: its outlets go first.
    private(set) var zone: (center: CLLocationCoordinate2D, radius: Double)?

    /// The somewhere in "Nala, Mall of Emirates", once the place really turned up there.
    @MainActor struct Somewhere {
        let name: String, rest: String
        let center: CLLocationCoordinate2D, radius: Double
        /// Nothing by that name was there: this is the closest one.
        var closest = false
        /// "coffee near Burj Khalifa": anything that serves, whatever it's called.
        var wish = false

        func holds(_ c: CLLocationCoordinate2D) -> Bool {
            CLLocation(latitude: c.latitude, longitude: c.longitude).distance(from: CLLocation(latitude: center.latitude, longitude: center.longitude)) <= radius
        }
        func holds(_ i: MKMapItem) -> Bool { holds(i.placemark.coordinate) && (wish ? PlaceSearch.serves(i) : SearchWords.nameMatches(i.name ?? "", rest)) }
    }
    @Published private(set) var somewhere: Somewhere?

    private struct Anchor { let at: CLLocationCoordinate2D, name: String, sure: Int }

    /// People search by what's around a place, not by its address line. Reads the query as a place and somewhere, looks the
    /// somewhere up, and searches around it. The first one where the place really turns up wins.
    private func around(_ q: String, near centre: CLLocationCoordinate2D, towns: Set<String>) async -> (place: Somewhere, hits: [MKMapItem])? {
        let read = SearchWhere.readings(q)
        var closest: (place: Somewhere, hits: [MKMapItem])?
        var asked = 0
        // What was said outright first, then the last words as the somewhere, then the first ones. Apple limits how often a
        // phone can ask, so a later group is only tried when the one before it came to nothing.
        for group in [read.said, Array(read.ends.prefix(4)), Array(read.starts.prefix(3))] {
            let group = group.filter { !towns.contains(Self.plain($0.area)) && !towns.contains(Self.plain($0.rest)) }
            guard !group.isEmpty else { continue }
            let found = await withTaskGroup(of: (Int, [Anchor]).self) { g in
                for (i, r) in group.enumerated() { g.addTask { @MainActor in (i, await Self.anchors(r, near: centre)) } }
                return await g.reduce(into: [Int: [Anchor]]()) { $0[$1.0] = $1.1 }
            }
            guard !Task.isCancelled else { return nil }
            let tries = group.indices.flatMap { i in (found[i] ?? []).map { (group[i], $0) } }
            // The ones whose name is what was typed, before the ones only their address fits.
            for (r, a) in tries.filter({ $0.1.sure > 1 }) + tries.filter({ $0.1.sure <= 1 }) where asked < 4 {
                asked += 1
                let c = CLLocation(latitude: a.at.latitude, longitude: a.at.longitude), wish = SearchWhere.isWish(r.rest)
                func off(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: c) ?? .infinity }
                // Asked about 3 km around the mall, Apple gave the Nala across town and left out the one in the mall; asked about
                // 800 m, it gave both.
                async let wider = run(r.rest, region: MKCoordinateRegion(center: a.at, latitudinalMeters: 3000, longitudinalMeters: 3000))
                async let closer = run(r.rest, region: MKCoordinateRegion(center: a.at, latitudinalMeters: 800, longitudinalMeters: 800))
                let (w, n) = await (wider, closer)
                let there = Self.merged(n + w)
                    .filter { wish ? Self.serves($0) : SearchWords.nameMatches($0.name ?? "", r.rest) }.sorted { off($0) < off($1) }
                guard !Task.isCancelled else { return nil }
                let hits = there.filter { off($0) <= (wish ? 1200 : 2000) }
                if !hits.isEmpty { return (Somewhere(name: a.name, rest: r.rest, center: a.at, radius: wish ? 1200 : 2000, wish: wish), hits) }
                if closest == nil, r.said ? a.sure > 1 : (a.sure == 3 && SearchWhere.tokens(r.area).count > 1), !wish, let first = there.first, off(first) < 15_000 {
                    closest = (Somewhere(name: a.name, rest: r.rest, center: a.at, radius: off(first) + 30, closest: true), there)
                }
            }
            if asked >= 4 { break }
        }
        return closest
    }

    private static var anchored: [String: [Anchor]] = [:]
    /// Where an area word points: a neighbourhood or street, or a mall or landmark (Jewel, ION Orchard). What's near you first;
    /// further away only when it's called exactly that. Never another restaurant, café or bar, unless it's "next to" one.
    private static func anchors(_ r: SearchWhere.Reading, near centre: CLLocationCoordinate2D) async -> [Anchor] {
        let area = SearchWhere.spelled(r.area, lat: centre.latitude, lng: centre.longitude)
        let key = String(format: "%.1f,%.1f,", centre.latitude, centre.longitude) + "\(r.beside),\(area.lowercased())"
        if let k = anchored[key] { return k }
        let ask = MKLocalSearch.Request()
        ask.naturalLanguageQuery = SpotNames.typed(area)
        ask.resultTypes = [.address, .pointOfInterest]
        if !r.beside { ask.pointOfInterestFilter = MKPointOfInterestFilter(excluding: [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket]) }
        ask.region = MKCoordinateRegion(center: centre, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        guard let items = await answer({ MKLocalSearch(request: ask) }) else { return [] }
        let origin = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        var out: [(anchor: Anchor, far: Bool)] = []
        for i in items.prefix(10) {
            guard let loc = i.placemark.location else { continue }
            let pm = i.placemark, name = i.name ?? ""
            // A whole city or country is no landmark.
            guard i.pointOfInterestCategory != nil || pm.subLocality != nil || pm.thoroughfare != nil || pm.areasOfInterest?.isEmpty == false else { continue }
            let address = [pm.subLocality, pm.thoroughfare, pm.locality].compactMap { $0 } + (pm.areasOfInterest ?? [])
            let sure = SearchWhere.match(area, name: name, address: address), far = loc.distance(from: origin) > 50_000
            // Apple's only answer is worth a look even when it's called something else.
            guard sure > 0 || (items.count == 1 && !far), !far || (sure == 3 && SearchWhere.tokens(area).count > 1) else { continue }
            out.append((Anchor(at: loc.coordinate, name: SearchWhere.shown(area, name: name, sure: sure), sure: sure), far))
            if sure > 1, i.pointOfInterestCategory == .store { keep(mall: i) }
        }
        let best = out.enumerated().sorted { ($0.element.far ? 1 : 0, -$0.element.anchor.sure, $0.offset) < ($1.element.far ? 1 : 0, -$1.element.anchor.sure, $1.offset) }.map(\.element.anchor)
        // Two at most, and not two doors of the same mall.
        var two: [Anchor] = []
        for a in best where two.count < 2 {
            if let f = two.first, CLLocation(latitude: f.at.latitude, longitude: f.at.longitude).distance(from: CLLocation(latitude: a.at.latitude, longitude: a.at.longitude)) < 1500 { continue }
            two.append(a)
        }
        if anchored.count > 80 { anchored = [:] }
        anchored[key] = two
        return two
    }

    // MARK: Which mall it's in

    /// Apple's address for a shop in a mall is the mall's street ("783 Sheikh Zayed Rd"), which nobody knows it by. Each place's
    /// mall, by the place's ID; empty when it isn't in one.
    private static var mallOf: [String: String] = [:]
    static func mall(of id: String) -> String? { mallOf[id].flatMap { $0.isEmpty ? nil : $0 } }
    private static var malls: [(spot: SearchWhere.Spot, at: CLLocation)] = []
    private static var mallsAsked: [CLLocation] = []

    private static func spot(_ i: MKMapItem) -> SearchWhere.Spot {
        SearchWhere.Spot(name: i.name ?? "", street: i.placemark.thoroughfare, number: i.placemark.subThoroughfare, address: i.placemark.title)
    }
    private static func keep(mall i: MKMapItem) {
        guard let at = i.placemark.location, let name = i.name, SearchWhere.isMall(name), !malls.contains(where: { $0.spot.name == name && $0.at.distance(from: at) < 300 }) else { return }
        if malls.count > 400 { malls = []; mallsAsked = [] }
        malls.append((spot(i), at))
    }

    /// Works out a place's mall from the malls known so far. `asked`: Apple was asked about the malls here, so none means none.
    @discardableResult private static func settle(_ i: MKMapItem, asked: Bool) -> (done: Bool, new: Bool) {
        guard let at = i.placemark.location else { return (true, false) }
        let id = Place(item: i).id
        if mallOf[id] != nil { return (true, false) }
        let me = spot(i)
        let best = malls.map { ($0.spot, $0.at.distance(from: at)) }.filter { SearchWhere.inside(me, $0.0, metres: $0.1) }.min { $0.1 < $1.1 }
        guard best != nil || asked else { return (false, false) }
        if mallOf.count > 3000 { mallOf = [:] }
        // "First Avenue Mall - Jumeira" is First Avenue Mall.
        mallOf[id] = best.map { $0.0.name.components(separatedBy: " - ")[0] } ?? ""
        return (true, best != nil)
    }

    /// Finds the malls these places are in, with a question or two to Apple, and then says so on their rows.
    private func nameMalls(_ items: [MKMapItem], for text: String) async {
        var changed = false
        var questions = 0
        for i in items {
            guard let at = i.placemark.location else { continue }
            let known = Self.mallsAsked.contains { $0.distance(from: at) < 1500 }
            let one = Self.settle(i, asked: known)
            changed = changed || one.new
            // Six: "Nala" has four branches in Dubai, and the one in the mall was the fourth.
            if one.done || questions >= 6 { continue }
            questions += 1
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = "shopping mall"
            r.region = MKCoordinateRegion(center: at.coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000)
            r.resultTypes = .pointOfInterest
            r.pointOfInterestFilter = MKPointOfInterestFilter(excluding: [.restaurant, .cafe, .bakery, .nightlife, .foodMarket])
            guard let found = await Self.answer({ MKLocalSearch(request: r) }) else { return }
            Self.mallsAsked.append(at)
            found.forEach(Self.keep(mall:))
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            changed = Self.settle(i, asked: true).new || changed
        }
        if changed { objectWillChange.send() }
    }

    /// Apple sometimes lists one venue twice (two map entries, or once from each search), one with a full
    /// address and one without. The same Apple ID, or the same name within 200 m, is one place: keep the fuller entry.
    /// The map looks much closer (`within`): two branches down one street are two places there.
    static func merged(_ items: [MKMapItem], within near: Double = 200) -> [MKMapItem] {
        var out: [(look: Look, item: MKMapItem)] = []
        for i in items {
            let look = Self.look(i)
            if let j = out.firstIndex(where: { same($0.look, look, near) }) {
                if look.detail > out[j].look.detail { out[j] = (look, i) }
            } else {
                out.append((look, i))
            }
        }
        return out.map(\.item)
    }

    /// What two entries are compared by, worked out once each: comparing every pair from scratch held the screen up.
    private struct Look {
        let id: String?, at: CLLocationCoordinate2D, phone: String?, name: String, folded: String, core: String, detail: Int, grocer: Bool, unsure: Bool
        @MainActor init(_ i: MKMapItem) {
            id = i.identifier?.rawValue; at = i.placemark.coordinate
            phone = PlaceSearch.digits(i.phoneNumber); name = i.name ?? ""
            folded = PlaceSearch.fold(name); core = PlaceSearch.core(name); detail = PlaceSearch.detail(i)
            grocer = PlaceSearch.isGrocer(i); unsure = grocer || !PlaceSearch.eats(i)
        }
    }

    /// "PS.Cafe", "PS Cafe" and "ps café" read the same.
    nonisolated static func fold(_ s: String?) -> String {
        SpotNames.plain(s ?? "").filter { $0.isLetter || $0.isNumber }
    }

    /// Its ID is Apple's own ("I63802885C8189B2B"), not made up from a name or from Google.
    nonisolated static func fromApple(_ id: String) -> Bool { id.count > 10 && id.first == "I" && id.dropFirst().allSatisfy(\.isHexDigit) }

    static func sameVenue(_ a: MKMapItem, _ b: MKMapItem) -> Bool { same(look(a), look(b)) }
    private static func same(_ a: Look, _ b: Look, _ near: Double = 200) -> Bool {
        if let x = a.id, x == b.id { return true }
        // On the map, two that Apple tells apart are two, whatever their name or phone.
        if near < 200, a.id != nil, b.id != nil { return false }
        // The names first: measuring every pair takes far longer.
        // One phone number, one venue, even when Apple names the two entries differently.
        // (Not a hotel's three restaurants, which share the front desk's number.)
        var phone = false
        if let p = a.phone, p.count >= 7, p == b.phone {
            let x = a.folded, y = b.folded
            phone = !x.isEmpty && !y.isEmpty && (x.contains(y) || y.contains(x) || near >= 200 && SpotNames.otherScript(a.name, than: b.name))
        }
        // Apple often has a venue twice: once with an address, once pinned to the building or street.
        // The map goes by the whole name: "Food hall - Noodles" and "Food hall - Rice" are two.
        guard phone || (near < 200 ? !a.folded.isEmpty && a.folded == b.folded : !a.core.isEmpty && a.core == b.core) else { return false }
        let d = CLLocation(latitude: a.at.latitude, longitude: a.at.longitude).distance(from: CLLocation(latitude: b.at.latitude, longitude: b.at.longitude))
        return d < (phone ? near * 1.5 : near)
    }

    /// "Baker & Cook", "Baker and Cook" and "Baker & Cook - Dempsey" are one name; the branch suffix doesn't count.
    nonisolated static func sameName(_ a: String?, _ b: String?) -> Bool {
        let x = core(a), y = core(b)
        return !x.isEmpty && x == y
    }
    nonisolated static func core(_ s: String?) -> String {
        var n = (s ?? "").replacingOccurrences(of: " and ", with: " & ", options: .caseInsensitive)
        for sep in [" - ", " – ", " — ", " | ", " (", " @ "] { if let r = n.range(of: sep) { n = String(n[..<r.lowerBound]) } }
        return fold(n)
    }

    private static func digits(_ s: String?) -> String? {
        let d = (s ?? "").filter(\.isNumber)
        return d.isEmpty ? nil : String(d.suffix(8))
    }

    /// How much Apple knows about an entry: its ID, street, district and phone.
    private static func detail(_ i: MKMapItem) -> Int {
        (i.identifier != nil ? 4 : 0) + (i.placemark.thoroughfare != nil ? 2 : 0) + (i.placemark.subLocality != nil ? 1 : 0) + (i.phoneNumber != nil ? 1 : 0)
    }

    private func run(_ text: String, region: MKCoordinateRegion?, filter: MKPointOfInterestFilter = PlaceSearch.foodFilter) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        // A bullet or bar between words throws Apple off: "鱼汤•板面" finds only a namesake across town, "鱼汤 板面" the one next door.
        // And it finds "Pod Aniolami" from across town, not "Pod Aniołami".
        request.naturalLanguageQuery = SpotNames.typed(text.replacingOccurrences(of: "[\u{2022}\u{00B7}\u{30FB}\u{FF5C}|]", with: " ", options: .regularExpression))
        if let region { request.region = region }
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = filter
        // Apple counts every ask: the same one within ten minutes gets the same answer.
        let key = "\(text)|\(region.map { String(format: "%.3f,%.3f,%.2f", $0.center.latitude, $0.center.longitude, $0.span.latitudeDelta) } ?? "")|\(filter == Self.foodFilter)"
        if let k = Self.asked[key], k.at.timeIntervalSinceNow > -600 { return k.items }
        let found = await Self.ask { MKLocalSearch(request: request) }
        if !found.isEmpty {
            if Self.asked.count > 80 { Self.asked = [:] }
            Self.asked[key] = (.now, found)
        }
        return found
    }
    private static var asked: [String: (at: Date, items: [MKMapItem])] = [:]

    /// Apple turns a phone away when it asks too often. That isn't "nothing there": wait a moment and ask again.
    private static func ask(_ search: () -> MKLocalSearch) async -> [MKMapItem] { await answer(search) ?? [] }

    /// When Apple was last asked. It takes about 50 questions a minute from a phone, then refuses.
    private static var questions: [Date] = []
    /// The map up close can ask a lot by itself, so it waits for its turn: it never takes the last of the minute, and it
    /// stands back while you search. False when the map has moved on meanwhile.
    private static func mapsTurn() async -> Bool {
        while !Task.isCancelled {
            questions.removeAll { $0.timeIntervalSinceNow < -60 }
            if questions.count < 36, personAsked.timeIntervalSinceNow < -3 { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return false
    }
    private static var personAsked = Date.distantPast

    /// Nil when Apple gave no answer, which isn't the same as nothing being there.
    private static func answer(forMap: Bool = false, _ search: () -> MKLocalSearch) async -> [MKMapItem]? {
        // -deadLine: bars, and nothing gets through.
        if Launch.has("-deadLine") { try? await Task.sleep(for: .seconds(3)); failed = .now; return nil }
        for wait in [1.5, 4, 0] {
            if forMap { guard await mapsTurn() else { return nil } } else { personAsked = .now }
            questions.append(.now)
            do { let found = try await search().start().mapItems; gotThrough = .now; return found } catch {
                let code = (error as? MKError)?.code
                if code == .placemarkNotFound { gotThrough = .now; return [] }
                if code != .loadingThrottled, !Task.isCancelled { failed = .now }
                // No network: Apple never heard it.
                if code != .loadingThrottled, !Task.isCancelled, !questions.isEmpty { questions.removeLast() }
                guard code == .loadingThrottled, wait > 0, !Task.isCancelled else { return nil }
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return nil }
            }
        }
        return nil
    }

    /// Food and drink spots right around a point (a photo's location, a calendar booking).
    func nearby(_ c: CLLocationCoordinate2D, radius: Double = 150) async {
        loading = true
        nearbyItems = await Self.around(c, radius: radius)
        loading = false
    }

    private static var aroundCache: (c: CLLocation, forMap: Bool, radius: Double, at: Date, items: [MKMapItem])?

    /// Everything to eat or drink around a point, nearest first. Apple's own "what's around here" leaves places out
    /// (Saddle, 190 m from شاي مخمخة), so it's asked for each kind by word as well.
    static func around(_ c: CLLocationCoordinate2D, radius: Double) async -> [MKMapItem] { await everything(around: c, radius: radius).items }

    /// `whole`: Apple answered every question, so there's no need to ask again.
    static func everything(around c: CLLocationCoordinate2D, radius: Double, forMap: Bool = false) async -> (items: [MKMapItem], whole: Bool) {
        let centre = CLLocation(latitude: c.latitude, longitude: c.longitude)
        if let k = aroundCache, k.forMap == forMap, k.radius == radius, k.c.distance(from: centre) < radius / 10, k.at.timeIntervalSinceNow > -600 { return (k.items, true) }
        let region = MKCoordinateRegion(center: c, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
        let (found, whole) = await withTaskGroup(of: [MKMapItem]?.self) { group in
            // The closest streets on their own as well: the wide answer is cut short where there's a lot.
            for metres in radius > 600 ? [radius, 300] : [radius] {
                group.addTask { @MainActor in
                    let r = MKLocalPointsOfInterestRequest(center: c, radius: metres)
                    r.pointOfInterestFilter = nearFilter
                    return await answer(forMap: forMap) { MKLocalSearch(request: r) }
                }
            }
            for word in ["restaurant", "cafe", "bar", "bakery", "food"] {
                group.addTask { @MainActor in
                    let r = MKLocalSearch.Request()
                    r.naturalLanguageQuery = word
                    r.region = region
                    r.resultTypes = .pointOfInterest
                    r.pointOfInterestFilter = foodFilter
                    return await answer(forMap: forMap) { MKLocalSearch(request: r) }
                }
            }
            return await group.reduce(into: ([MKMapItem](), true)) { if let some = $1 { $0.0 += some } else { $0.1 = false } }
        }
        if forMap { await readied(found) }
        let far = found.map { i in let c = look(i).at; return CLLocation(latitude: c.latitude, longitude: c.longitude).distance(from: centre) }
        let away = Dictionary(zip(found.map(ObjectIdentifier.init), far)) { a, _ in a }
        func metres(_ i: MKMapItem) -> Double { away[ObjectIdentifier(i)] ?? .infinity }
        let items = unsureLast(merged(found.filter { metres($0) <= radius }, within: forMap ? 40 : 200).sorted { metres($0) < metres($1) })
        if !items.isEmpty, whole { aroundCache = (centre, forMap, radius, .now, items) }
        return (items, whole)
    }

    private static var heard: [String: [MKMapItem]] = [:]
    /// One question to Apple: what's listed around here. The sure ones first. Fast, but cut short in busy places: `around` asks more.
    static func listed(_ c: CLLocationCoordinate2D, radius: Double, last: Bool = false) async -> (items: [MKMapItem], full: Bool)? {
        let r = MKLocalPointsOfInterestRequest(center: c, radius: radius)
        r.pointOfInterestFilter = nearFilter
        guard var found = await answer(forMap: true, { MKLocalSearch(request: r) }) else { return nil }
        // About 50 is all it gives, however many there are, and it has stopped at 42 (Shibuya).
        let full = found.count >= 36
        // Too small to cut up any further (a tower with everything on one spot): a question for each kind.
        if full, last {
            func ask(_ kind: MKPointOfInterestCategory, _ at: CLLocationCoordinate2D) async -> [MKMapItem]? {
                // Kept, so moving the map halfway through loses nothing.
                let key = String(format: "%.6f,%.6f,%.0f,", at.latitude, at.longitude, radius) + kind.rawValue
                if let k = heard[key] { return k }
                let r = MKLocalPointsOfInterestRequest(center: at, radius: radius)
                r.pointOfInterestFilter = MKPointOfInterestFilter(including: [kind])
                let items = await answer(forMap: true) { MKLocalSearch(request: r) }
                if heard.count > 200 { heard = [:] }
                heard[key] = items
                return items
            }
            // From the spot most of them share. And where one kind alone fills the answer (over 50 restaurants on one spot
            // in Orchard), from a few steps around it: Apple picks a different 50 each time. Until a round brings nothing new.
            let spot = Dictionary(grouping: found) { String(format: "%.5f,%.5f", $0.placemark.coordinate.latitude, $0.placemark.coordinate.longitude) }
                .max { $0.value.count < $1.value.count }?.value.first?.placemark.coordinate ?? c
            for kind in [MKPointOfInterestCategory.restaurant, .cafe, .bakery, .nightlife, .foodMarket, .brewery, .winery, .distillery] {
                guard let more = await ask(kind, spot) else { return nil }
                found += more
                guard more.count >= 36 else { continue }
                var known = Set(found.compactMap { $0.identifier?.rawValue })
                for metres in [6.0, 10, 15] {
                    var new = 0
                    for turn in 0..<4 {
                        let a = (Double(turn) + (metres == 10 ? 0.5 : 0)) * .pi / 2
                        let at = CLLocationCoordinate2D(latitude: spot.latitude + sin(a) * metres / 111_000, longitude: spot.longitude + cos(a) * metres / (111_000 * max(0.2, cos(spot.latitude * .pi / 180))))
                        guard let more = await ask(kind, at) else { return nil }
                        for i in more { if let id = i.identifier?.rawValue, known.insert(id).inserted { new += 1 } }
                        found += more
                    }
                    if new == 0 { break }
                }
            }
        }
        await readied(found)
        return (unsureLast(merged(found, within: 40)), full)
    }

    /// The name typed, looked for within a couple of kilometres of where you stand.
    private func nextDoor(_ text: String, across: Double = 3000, filter: MKPointOfInterestFilter = PlaceSearch.foodFilter) async -> [MKMapItem] {
        guard let here else { return [] }
        let found = await run(text, region: MKCoordinateRegion(center: here.coordinate, latitudinalMeters: across, longitudinalMeters: across), filter: filter)
        return found.filter { SearchWords.nameMatches($0.name ?? "", text) && ($0.placemark.location?.distance(from: here) ?? .infinity) < 3000 }
    }

    /// Your own streets: every place Apple has around you that carries this name, a shorter form of it, or one that sounds
    /// the same in another alphabet. This close, two sounds are enough to go on ("saleh"); across a city they'd match too much.
    /// `exact`: one really is called that.
    private func onMyStreets(_ text: String) async -> (found: [MKMapItem], exact: Bool) {
        guard let here else { return ([], false) }
        let names = [text] + SearchWords.looser(text).same
        var pool = await Self.around(here.coordinate, radius: 1500)
        // Some places Apple gives up only when asked about a few hundred metres: 鱼汤•板面, 298 m away, wasn't in the answer for 2 km.
        // Whatever it's filed under: a bar can be a shop to Apple.
        pool += await nextDoor(text, across: 800, filter: MKPointOfInterestFilter(excluding: Self.neverFood))
        // Apple gives at most a few dozen at a time, so in a busy street ask for the shorter names as well.
        for t in names.dropFirst() where !pool.contains(where: { Self.sameName($0.name, t) }) { pool += await nextDoor(t) }
        let found = Self.merged(pool.filter { i in
            let n = i.name ?? ""
            return names.contains { SearchWords.nameMatches(n, $0) } || (!SpotNames.hasOther(text) && SpotNames.sounds(n, like: text, atLeast: 2))
        })
        return (found, found.contains { i in SearchWords.nameMatches(i.name ?? "", text) || names.contains { Self.sameName(i.name, $0) } })
    }

    /// The name with less in it. `same`: only what Google adds, or a "The" or "Lounge", is gone. `maybe`: a word is missing.
    private func looser(_ text: String, near c: CLLocationCoordinate2D) async -> (same: [MKMapItem], exact: Bool, maybe: [MKMapItem]) {
        let around = MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
        let less = SearchWords.looser(text)
        var same: [MKMapItem] = [], exact = false, maybe: [MKMapItem] = []
        for t in less.same {
            let found = await run(t, region: around).filter { SearchWords.nameMatches($0.name ?? "", t) }
            exact = exact || found.contains { i in Self.sameName(i.name, t) && (i.placemark.location?.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) ?? .infinity) < 50_000 }
            same += found
        }
        if same.isEmpty, let t = less.maybe { maybe = await run(t, region: around).filter { SearchWords.nameMatches($0.name ?? "", t) } }
        return (same, exact, maybe)
    }

    /// A café Apple files as a shop, a hotel or nothing at all, by its full name. Banks, schools and the like stay out.
    private func outsideFood(_ text: String, near c: CLLocationCoordinate2D) async -> [MKMapItem] {
        let around = MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
        return await run(text, region: around, filter: MKPointOfInterestFilter(excluding: Self.neverFood)).filter { SearchWords.nameMatches($0.name ?? "", text) }
    }

    /// Spots Apple lists only in Arabic, by an English spelling of the name. Nothing where signs aren't in Arabic.
    func inArabic(_ name: String, near c: CLLocationCoordinate2D) async -> [MKMapItem] {
        guard SpotNames.arabicSpoken(lat: c.latitude, lng: c.longitude) else { return [] }
        let around = MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
        let spellings = SpotNames.arabicSpellings(name)
        let found = await withTaskGroup(of: (Int, [MKMapItem]).self) { group in
            for (i, s) in spellings.enumerated() { group.addTask { (i, await self.run(s, region: around)) } }
            var out: [Int: [MKMapItem]] = [:]
            for await (i, items) in group { out[i] = items }
            return spellings.indices.flatMap { out[$0] ?? [] }
        }
        return found.filter { SpotNames.sounds($0.name ?? "", like: name) }
    }

    /// Free-text search around a point.
    func search(_ text: String, near c: CLLocationCoordinate2D) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: c, latitudinalMeters: 2000, longitudinalMeters: 2000)
        request.resultTypes = .pointOfInterest
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = region
        return try? await MKLocalSearch(request: request).start().mapItems.first
    }

    // MARK: Near me

    func findNearby() {
        switch location.authorizationStatus {
        case .notDetermined: loading = true; location.requestWhenInUseAuthorization()
        case .denied, .restricted: locationDenied = true
        default: loading = true; location.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .authorizedWhenInUse || status == .authorizedAlways { self.location.requestLocation() }
            if status == .denied || status == .restricted { self.locationDenied = true; self.loading = false }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.nearbyItems = await Self.around(here, radius: 800)
            self.loading = false
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.loading = false }
    }
}

extension Place {
    /// For a row among search results: the mall it's in, when it's in one, tells two branches apart better than the district.
    @MainActor var searchLine: String { PlaceSearch.mall(of: id).map { "\(loc(experience.single)), \($0)" } ?? kindLine }
}
