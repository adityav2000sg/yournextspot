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
        .restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket,
    ])

    /// For "near me" lists. Food markets are asked for because Apple files some cafés there; `clean` drops the grocers.
    static let nearFilter = foodFilter

    /// No mini marts: junk names out, and a food market only when its name says it serves food or drink.
    static func clean(_ items: [MKMapItem]) -> [MKMapItem] {
        items.filter { i in
            let name = i.name ?? ""
            return !Surprise.isJunk(name) && (i.pointOfInterestCategory != .foodMarket || KindHints.serves(name))
        }
    }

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

    /// Search as you type: wait for a pause, then ask Apple Maps.
    private func scheduleLive() {
        liveTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { items = []; loading = false; return }
        loading = true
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
        let expanded = SearchWords.expand(text)
        let found = SearchWords.area(in: expanded)
        async let near = run(expanded, region: region)
        async let wide = run(expanded, region: nil)
        // "baker and cook dempsey": search "baker and cook" in and around Dempsey too, since Apple's address says Tanglin.
        async let zoned: [MKMapItem] = inArea(found)
        let (a, b, z) = await (near, wide, zoned)
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }   // the query moved on
        var inZone: [MKMapItem] = []
        if let f = found {
            let c = CLLocation(latitude: f.area.center.latitude, longitude: f.area.center.longitude)
            inZone = z.filter { ($0.placemark.location?.distance(from: c) ?? .infinity) <= f.area.radius * 1.5 }
        }
        var all = Self.merged(inZone + a + b + z)
        zone = found.map { ($0.area.center, $0.area.radius * 1.5) }
        // Anywhere else: "dishoom shoreditch", "holland v dtf", "din tai fung jewel". People search by the area
        // they know, not the address line, so whenever a query has two or more words, try its last or first one
        // to three words as a neighbourhood, street, mall or landmark, and search the rest around it. The first
        // place where the rest really turns up wins, and its outlets go first.
        if found == nil {
            for (spot, rest) in await anchors(expanded).prefix(3) {
                let there = await run(rest, region: MKCoordinateRegion(center: spot, latitudinalMeters: 3000, longitudinalMeters: 3000))
                guard text == query.trimmingCharacters(in: .whitespaces) else { return }
                let c = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
                let hits = there.filter { SearchWords.nameMatches($0.name ?? "", rest) && ($0.placemark.location?.distance(from: c) ?? .infinity) <= 2000 }
                guard !hits.isEmpty else { continue }
                all = Self.merged(hits + there + all)
                zone = (spot, 1500)
                break
            }
        }
        // New spots reach Google weeks or months before Apple Maps (Beans & Brews in Dubai, two months open, wasn't on
        // Apple at all). When nothing Apple found carries the name typed, ask Google through our server, and put its
        // matches first. Apple stays the free first try; this costs nothing while it's inside Google's free tier.
        // "Nearby" is 50 km: a Beans N Brews in India doesn't count when you're searching in Dubai.
        let point = here?.coordinate ?? region.center
        let origin = CLLocation(latitude: point.latitude, longitude: point.longitude)
        func close(_ i: MKMapItem) -> Bool { (i.placemark.location?.distance(from: origin) ?? .infinity) < 50_000 }
        var namedNearby = all.contains { SearchWords.nameMatches($0.name ?? "", expanded) && close($0) }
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
        if text.count >= 3, !namedNearby {
            // Google's day is capped per person: wait until the typing stops, so half a name doesn't use it up.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, text == query.trimmingCharacters(in: .whitespaces) else { return }
            let extra = await Self.google(expanded, near: point)
            guard text == query.trimmingCharacters(in: .whitespaces) else { return }
            let named = extra.filter { SearchWords.nameMatches($0.name ?? "", expanded) }
            // Google reads names across alphabets better than we can (kanji most of all): its top answers nearby in
            // another alphabet go ahead of Apple's, which don't carry the name at all.
            let other = extra.prefix(2).filter { SpotNames.otherScript($0.name ?? "", than: expanded) && close($0) }
            all = Self.merged(named + other + all + extra)
        }
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }
        items = all
        loading = false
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

    private func inArea(_ f: (area: SearchWords.Area, rest: String)?) async -> [MKMapItem] {
        guard let f, !f.rest.isEmpty else { return [] }
        return await run(f.rest, region: MKCoordinateRegion(center: f.area.center, latitudinalMeters: f.area.radius * 2, longitudinalMeters: f.area.radius * 2))
    }

    /// The area being searched in, when the query named one: its outlets go first.
    private(set) var zone: (center: CLLocationCoordinate2D, radius: Double)?

    /// Every way to read the query as "a place, in an area": the last 1-3 words as the area, then the first
    /// 1-3, longest first. Each area is looked up at once; the ones found within 50 km come back in that order.
    private func anchors(_ q: String) async -> [(CLLocationCoordinate2D, String)] {
        let words = q.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return [] }
        var splits: [(area: String, rest: String)] = []
        for n in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            splits.append((words.suffix(n).joined(separator: " "), words.dropLast(n).joined(separator: " ")))
        }
        for n in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            splits.append((words.prefix(n).joined(separator: " "), words.dropFirst(n).joined(separator: " ")))
        }
        splits = splits.filter { $0.area.count >= 2 && $0.rest.count >= 2 }
        let centre = here?.coordinate ?? region.center
        let found = await withTaskGroup(of: (Int, CLLocationCoordinate2D?).self) { group in
            for (i, s) in splits.enumerated() { group.addTask { (i, await Self.anchor(s.area, near: centre)) } }
            var out: [Int: CLLocationCoordinate2D] = [:]
            for await (i, c) in group { if let c { out[i] = c } }
            return out
        }
        return splits.indices.compactMap { i in found[i].map { ($0, splits[i].rest) } }
    }

    /// Where an area word points: a neighbourhood or street, or a mall or landmark (Jewel, ION Orchard), within
    /// 50 km. Never a whole city or country, and never another restaurant, café or bar.
    private nonisolated static func anchor(_ area: String, near centre: CLLocationCoordinate2D) async -> CLLocationCoordinate2D? {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = area
        r.resultTypes = [.address, .pointOfInterest]
        r.pointOfInterestFilter = MKPointOfInterestFilter(excluding: [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket])
        r.region = MKCoordinateRegion(center: centre, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
        let origin = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        guard let items = try? await MKLocalSearch(request: r).start().mapItems else { return nil }
        for hit in items.prefix(3) {
            guard let loc = hit.placemark.location, loc.distance(from: origin) < 50_000 else { continue }
            if hit.pointOfInterestCategory != nil { return loc.coordinate }
            let pm = hit.placemark
            if pm.subLocality != nil || pm.thoroughfare != nil || pm.areasOfInterest?.isEmpty == false { return loc.coordinate }
        }
        return nil
    }

    /// Apple sometimes lists one venue twice (two map entries, or once from each search), one with a full
    /// address and one without. The same Apple ID, or the same name within 80 m, is one place: keep the fuller entry.
    static func merged(_ items: [MKMapItem]) -> [MKMapItem] {
        var out: [MKMapItem] = []
        for i in items {
            if let j = out.firstIndex(where: { sameVenue($0, i) }) {
                if detail(i) > detail(out[j]) { out[j] = i }
            } else {
                out.append(i)
            }
        }
        return out
    }

    /// "PS.Cafe", "PS Cafe" and "ps café" read the same.
    nonisolated static func fold(_ s: String?) -> String {
        (s ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    static func sameVenue(_ a: MKMapItem, _ b: MKMapItem) -> Bool {
        if let x = a.identifier?.rawValue, let y = b.identifier?.rawValue, x == y { return true }
        let ca = a.placemark.coordinate, cb = b.placemark.coordinate
        let d = CLLocation(latitude: ca.latitude, longitude: ca.longitude).distance(from: CLLocation(latitude: cb.latitude, longitude: cb.longitude))
        // One phone number, one venue, even when Apple names the two entries differently.
        if let p = digits(a.phoneNumber), p.count >= 7, p == digits(b.phoneNumber), d < 300 { return true }
        // Apple often has a venue twice: once with an address, once pinned to the building or street.
        return sameName(a.name, b.name) && d < 200
    }

    /// "Baker & Cook", "Baker and Cook" and "Baker & Cook - Dempsey" are one name; the branch suffix doesn't count.
    nonisolated static func sameName(_ a: String?, _ b: String?) -> Bool {
        func core(_ s: String?) -> String {
            var n = (s ?? "").replacingOccurrences(of: " and ", with: " & ", options: .caseInsensitive)
            for sep in [" - ", " – ", " — ", " | ", " (", " @ "] { if let r = n.range(of: sep) { n = String(n[..<r.lowerBound]) } }
            return fold(n)
        }
        let x = core(a), y = core(b)
        return !x.isEmpty && x == y
    }

    private static func digits(_ s: String?) -> String? {
        let d = (s ?? "").filter(\.isNumber)
        return d.isEmpty ? nil : String(d.suffix(8))
    }

    /// How much Apple knows about an entry: its ID, street, district and phone.
    private static func detail(_ i: MKMapItem) -> Int {
        (i.identifier != nil ? 4 : 0) + (i.placemark.thoroughfare != nil ? 2 : 0) + (i.placemark.subLocality != nil ? 1 : 0) + (i.phoneNumber != nil ? 1 : 0)
    }

    private func run(_ text: String, region: MKCoordinateRegion?) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let region { request.region = region }
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = Self.foodFilter
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    /// Food and drink spots right around a point (a photo's location, a calendar booking).
    func nearby(_ c: CLLocationCoordinate2D, radius: Double = 150) async {
        loading = true
        let request = MKLocalPointsOfInterestRequest(center: c, radius: radius)
        request.pointOfInterestFilter = Self.nearFilter
        nearbyItems = Self.merged(Self.clean((try? await MKLocalSearch(request: request).start().mapItems) ?? []))
        loading = false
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
            let request = MKLocalPointsOfInterestRequest(center: here, radius: 800)
            request.pointOfInterestFilter = Self.nearFilter
            self.nearbyItems = Self.clean((try? await MKLocalSearch(request: request).start().mapItems) ?? [])
            self.loading = false
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.loading = false }
    }
}

