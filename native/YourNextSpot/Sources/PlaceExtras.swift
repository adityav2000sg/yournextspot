import SwiftUI
import MapKit
import CryptoKit
import Vision

// MARK: - Opening hours, cuisine and contact details from OpenStreetMap
//
// Apple Maps doesn't hand apps a place's hours, so we read them from OpenStreetMap (free, worldwide,
// community-maintained) and cache them on the phone. When OSM has nothing, the page falls back to Apple's place card.

struct PlaceInfo: Codable, Equatable {
    var hours: String?
    var cuisine: String?
    var website: String?
    var phone: String?
    var fetched: Date
    /// Everything else OpenStreetMap knows (outdoor seating, Wi-Fi, payment, diets…). Older caches don't have it.
    var tags: [String: String]? = nil

    struct Fact: Hashable { let icon: String; let text: String }   // how to pay stays in English (it's matched by name): show it through loc()

    /// "Good to know", in our words. Only facts someone has actually mapped; nothing guessed.
    var facts: [Fact] {
        guard let t = tags else { return [] }
        func yes(_ k: String) -> Bool { ["yes", "only", "limited", "designated"].contains(t[k] ?? "") }
        var out: [Fact] = []
        if yes("outdoor_seating") { out.append(.init(icon: "sun.max", text: String(localized: "Outdoor seating"))) }
        if let w = t["internet_access"], ["wlan", "yes", "wifi"].contains(w) {
            out.append(.init(icon: "wifi", text: t["internet_access:fee"] == "yes" ? String(localized: "Paid Wi-Fi") : String(localized: "Free Wi-Fi")))
        }
        if t["drive_through"] == "yes" { out.append(.init(icon: "car", text: String(localized: "Drive-thru"))) }
        if t["takeaway"] == "only" { out.append(.init(icon: "bag", text: String(localized: "Takeaway only"))) }
        else if yes("takeaway") { out.append(.init(icon: "bag", text: String(localized: "Takeaway"))) }
        if yes("delivery") { out.append(.init(icon: "scooter", text: String(localized: "Delivery"))) }
        switch t["reservation"] {
        case "required": out.append(.init(icon: "calendar.badge.exclamationmark", text: String(localized: "Booking required")))
        case "yes", "recommended": out.append(.init(icon: "calendar", text: String(localized: "Takes bookings")))
        case "no": out.append(.init(icon: "figure.walk", text: String(localized: "Walk-ins only")))
        default: break
        }
        if t["diet:vegan"] == "only" { out.append(.init(icon: "leaf", text: String(localized: "All vegan"))) }
        else if t["diet:vegetarian"] == "only" { out.append(.init(icon: "leaf", text: String(localized: "All vegetarian"))) }
        else {
            if yes("diet:vegetarian") { out.append(.init(icon: "leaf", text: String(localized: "Vegetarian options"))) }
            if yes("diet:vegan") { out.append(.init(icon: "leaf.fill", text: String(localized: "Vegan options"))) }
        }
        if yes("diet:halal") { out.append(.init(icon: "checkmark.seal", text: String(localized: "Halal"))) }
        if yes("diet:kosher") { out.append(.init(icon: "checkmark.seal", text: String(localized: "Kosher"))) }
        if yes("diet:gluten_free") { out.append(.init(icon: "checkmark.seal", text: String(localized: "Gluten-free options"))) }
        if t["wheelchair"] == "yes" { out.append(.init(icon: "figure.roll", text: String(localized: "Step-free access"))) }
        if t["air_conditioning"] == "yes" { out.append(.init(icon: "snowflake", text: String(localized: "Air-conditioned"))) }
        if t["smoking"] == "no" { out.append(.init(icon: "nosign", text: String(localized: "Smoke-free"))) }
        else if t["smoking"] == "outside" { out.append(.init(icon: "smoke", text: String(localized: "Smoking outside"))) }
        if t["dog"] == "yes" { out.append(.init(icon: "pawprint", text: String(localized: "Dogs welcome"))) }
        if t["payment:cash"] == "no" { out.append(.init(icon: "creditcard", text: "Card only")) }
        else if t["payment:cards"] == "no" && t["payment:credit_cards"] == "no" { out.append(.init(icon: "banknote", text: "Cash only")) }
        if t["payment:apple_pay"] == "yes" { out.append(.init(icon: "applelogo", text: "Apple Pay")) }
        else if t["payment:contactless"] == "yes" { out.append(.init(icon: "wave.3.right", text: "Contactless")) }
        return out
    }

    var instagram: URL? {
        guard var h = tags?["contact:instagram"] ?? tags?["instagram"] else { return nil }
        if h.hasPrefix("http") { return URL(string: h) }
        h = h.replacingOccurrences(of: "@", with: "")
        return URL(string: "https://instagram.com/\(h)")
    }

    /// OSM cuisine tags look like "indian;vegetarian" or "coffee_shop". Make the first one readable.
    var cuisineName: String? {
        guard let first = cuisine?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces), !first.isEmpty else { return nil }
        let skip: Set<String> = ["coffee_shop", "coffee", "cafe", "regional", "international", "bar", "pub"]
        if skip.contains(first.lowercased()) { return nil }
        return first.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

@MainActor
final class PlaceInfoStore {
    static let shared = PlaceInfoStore()
    private var cache: [String: PlaceInfo]
    private var inflight: [String: Task<PlaceInfo?, Never>] = [:]

    private static var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("place-info-v3.json")
    }

    private init() {
        cache = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: PlaceInfo].self, from: $0) } ?? [:]
    }

    func cached(_ p: Place) -> PlaceInfo? { cache[p.id] }

    func info(for p: Place) async -> PlaceInfo? {
        if let c = cache[p.id] {
            let age = Date.now.timeIntervalSince(c.fetched)
            let empty = c.hours == nil && c.cuisine == nil && c.tags?.isEmpty != false
            if age < (empty ? 3 : 14) * 86_400 { return empty ? nil : c }
        }
        if let t = inflight[p.id] { let v = await t.value; return v?.hours == nil && v?.cuisine == nil && v?.tags?.isEmpty != false ? nil : v }
        let t = Task { () -> PlaceInfo? in
            guard let r = await Self.fetch(p) else { return nil }
            return r ?? PlaceInfo(fetched: .now)            // reached OSM, no match: remember that for a few days
        }
        inflight[p.id] = t
        let got = await t.value
        inflight[p.id] = nil
        let found = (got?.hours == nil && got?.cuisine == nil && got?.tags?.isEmpty != false) ? nil : got
        // No server answered: don't cache anything, so the next visit tries again.
        guard !Task.isCancelled, let got else { return found }
        cache[p.id] = got
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: Self.file, options: .atomic) }
        return found
    }

    private struct Response: Decodable {
        struct Element: Decodable {
            let lat: Double?, lon: Double?
            let center: Center?
            let tags: [String: String]?
            struct Center: Decodable { let lat: Double, lon: Double }
        }
        let elements: [Element]
    }

    /// Public Overpass servers, most reliable first (checked Dec 2026: overpass-api.de often answers 406 or hangs,
    /// kumi and private.coffee were returning database errors). Each gets 7 s.
    private nonisolated static let servers = [
        "https://overpass.openstreetmap.fr/api/interpreter",
        "https://overpass-api.de/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
    ]

    /// nil when no server answered; .some(nil) when OSM answered but has no matching place.
    private nonisolated static func fetch(_ p: Place) async -> PlaceInfo?? {
        let around = "(around:110,\(p.lat),\(p.lng))"
        let query = """
        [out:json][timeout:12];
        (nwr\(around)["name"]["amenity"~"^(restaurant|cafe|bar|pub|fast_food|food_court|biergarten|ice_cream|nightclub)$"];
         nwr\(around)["name"]["shop"~"^(bakery|coffee|pastry|confectionery)$"];);
        out tags center 80;
        """
        for host in servers {
            guard let url = URL(string: host) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 7)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("Chili-iOS/1.0 (+https://server-production-86e3bd3e.up.railway.app)", forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            var comps = URLComponents()
            comps.queryItems = [URLQueryItem(name: "data", value: query)]
            req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
            // Overpass reports its own failures as a 200 HTML page, so only trust a body that is JSON.
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  data.first(where: { !($0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09) }) == UInt8(ascii: "{"),
                  let r = try? JSONDecoder().decode(Response.self, from: data) else { continue }
            return .some(best(r.elements, for: p))
        }
        return nil
    }

    /// The OSM entry whose name best matches ours, nearest first on a tie.
    private nonisolated static func best(_ els: [Response.Element], for p: Place) -> PlaceInfo? {
        let ours = tokens(p.name)
        guard !ours.isEmpty else { return nil }
        var pick: (score: Double, dist: Double, tags: [String: String])?
        for e in els {
            guard let tags = e.tags, let name = tags["name"] else { continue }
            let theirs = tokens(name).union(tokens(tags["name:en"] ?? ""))
            let shared = Double(ours.intersection(theirs).count)
            guard shared > 0 else { continue }
            let score = shared / Double(max(ours.count, 1))
            let lat = e.lat ?? e.center?.lat ?? p.lat, lon = e.lon ?? e.center?.lon ?? p.lng
            let dist = hypot(lat - p.lat, (lon - p.lng) * cos(p.lat * .pi / 180))
            if pick == nil || score > pick!.score || (score == pick!.score && dist < pick!.dist) { pick = (score, dist, tags) }
        }
        guard let t = pick?.tags, pick!.score >= 0.5 else { return nil }
        return PlaceInfo(hours: t["opening_hours"], cuisine: t["cuisine"], website: t["website"] ?? t["contact:website"],
                         phone: t["phone"] ?? t["contact:phone"], fetched: .now, tags: t)
    }

    private nonisolated static func tokens(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "cafe", "café", "coffee", "restaurant", "bar", "and", "&", "co", "by", "de", "la", "le", "el"]
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 }
        let kept = Set(words.filter { !stop.contains($0) })
        return kept.isEmpty ? Set(words) : kept
    }
}

// MARK: - Reading OSM opening_hours ("Mo-Fr 08:00-22:00; Sa,Su 09:00-01:00")

struct OpeningHours {
    /// Monday = 0. Minutes from midnight; an end past 1440 runs into the next day.
    var week: [[ClosedRange<Int>]] = Array(repeating: [], count: 7)
    var everyDay24 = false

    init?(_ raw: String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s == "24/7" { everyDay24 = true; week = Array(repeating: [0...1440], count: 7); return }
        let names = ["mo", "tu", "we", "th", "fr", "sa", "su"]
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        var any = false
        for rule in s.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) where !rule.isEmpty {
            let lower = rule.lowercased()
            if lower.hasPrefix("ph") || lower.hasPrefix("sh") || months.contains(where: { lower.hasPrefix($0) }) { continue }
            // Split into the day part and the time part at the first digit or "off"/"closed".
            let cut = rule.firstIndex(where: { $0.isNumber })
                ?? lower.range(of: "off")?.lowerBound ?? lower.range(of: "closed")?.lowerBound ?? rule.endIndex
            let dayPart = rule[..<cut].trimmingCharacters(in: .whitespaces)
            let timePart = rule[cut...].trimmingCharacters(in: .whitespaces).lowercased()
            var days: [Int] = []
            if dayPart.isEmpty { days = Array(0..<7) } else {
                for piece in dayPart.lowercased().split(separator: ",") {
                    let bits = piece.split(separator: "-").map { String($0.trimmingCharacters(in: .whitespaces).prefix(2)) }
                    if bits.first == "ph" { continue }
                    guard let first = bits.first, let a = names.firstIndex(of: first) else { days = []; break }
                    if bits.count == 2, let b = names.firstIndex(of: bits[1]) {
                        var d = a
                        while true { days.append(d); if d == b { break }; d = (d + 1) % 7 }
                    } else { days.append(a) }
                }
                if days.isEmpty { continue }
            }
            if timePart.hasPrefix("off") || timePart.hasPrefix("closed") {
                for d in days { week[d] = [] }
                any = true
                continue
            }
            var ranges: [ClosedRange<Int>] = []
            for span in timePart.split(separator: ",") {
                let ends = span.replacingOccurrences(of: "+", with: "").split(separator: "-").map { String($0).trimmingCharacters(in: .whitespaces) }
                guard let a = ends.first.flatMap(Self.minutes) else { continue }
                var b = ends.count > 1 ? (Self.minutes(ends[1]) ?? 1440) : 1440
                if b <= a { b += 1440 }
                ranges.append(a...b)
            }
            guard !ranges.isEmpty else { continue }
            for d in days { week[d] = ranges }
            any = true
        }
        if !any { return nil }
    }

    private static func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0...48).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        return p[0] * 60 + p[1]
    }

    /// "Open · closes 11:00 PM" or "Closed · opens Tue 9:00 AM", in the place's own time zone.
    func status(now: Date = .now, in tz: TimeZone?) -> (open: Bool, text: String)? {
        if everyDay24 { return (true, String(localized: "Open 24 hours")) }
        var cal = Calendar.current
        if let tz { cal.timeZone = tz }
        let comps = cal.dateComponents([.hour, .minute, .weekday], from: now)
        let m = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let d = ((comps.weekday ?? 2) + 5) % 7
        if let r = week[d].first(where: { $0.contains(m) && m < $0.upperBound }) { return (true, String(localized: "Open · closes \(Self.clock(r.upperBound))")) }
        let y = (d + 6) % 7
        if let r = week[y].first(where: { $0.upperBound > 1440 && m < $0.upperBound - 1440 }) { return (true, String(localized: "Open · closes \(Self.clock(r.upperBound))")) }
        if let r = week[d].first(where: { $0.lowerBound > m }) { return (false, String(localized: "Closed · opens \(Self.clock(r.lowerBound))")) }
        for step in 1...7 {
            let nd = (d + step) % 7
            if let r = week[nd].first {
                let at = Self.clock(r.lowerBound)
                return (false, step == 1 ? String(localized: "Closed · opens tomorrow \(at)") : String(localized: "Closed · opens \(Self.dayName(nd)) \(at)"))
            }
        }
        return nil
    }

    /// Mon … Sun rows for the full week.
    var rows: [(day: String, hours: String)] {
        (0..<7).map { d in
            let text = week[d].isEmpty ? String(localized: "Closed") : week[d].map { r in
                r.lowerBound == 0 && r.upperBound >= 1440 ? String(localized: "Open 24 hours") : "\(Self.clock(r.lowerBound)) – \(Self.clock(r.upperBound))"
            }.joined(separator: ", ")
            return (Self.dayName(d), text)
        }
    }

    static func dayName(_ d: Int) -> String {
        let syms = Calendar.current.shortStandaloneWeekdaySymbols   // Sun first
        return syms[(d + 1) % 7]
    }

    static func clock(_ minutes: Int) -> String {
        let m = minutes % 1440
        var c = DateComponents(); c.hour = m / 60; c.minute = m % 60
        let date = Calendar.current.date(from: c) ?? .now
        return m % 60 == 0 ? date.formatted(.dateTime.hour()) : date.formatted(.dateTime.hour().minute())
    }
}

// MARK: - A picture for any place: Apple's Look Around street view, or a styled map when there isn't one

@MainActor
final class PlaceImages {
    static let shared = PlaceImages()
    private let memory = NSCache<NSString, UIImage>()
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("place-images")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Maps are drawn to match the app: dark unless you picked Light (or System while your phone is in light mode).
    static var darkUI: Bool {
        switch UserDefaults.standard.object(forKey: "appearance") == nil ? 2 : UserDefaults.standard.integer(forKey: "appearance") {
        case 1: false
        case 2: true
        default: UIScreen.main.traitCollection.userInterfaceStyle == .dark
        }
    }

    /// The Google cover file for a place, shared by every size.
    private static func gKey(_ p: Place) -> String {
        SHA256.hash(data: Data("g|\(p.id)".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private func key(_ p: Place, _ size: CGSize) -> String {
        let ver = UserDefaults.standard.integer(forKey: "img-ver-" + p.id)   // bumped when the cover changes
        let raw = "v4|\(p.id)|\(Int(size.width))x\(Int(size.height))" + (ver > 0 ? "|\(ver)" : "") + (Self.darkUI ? "|d" : "")
        return SHA256.hash(data: Data(raw.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    func cached(_ p: Place, size: CGSize) -> UIImage? {
        let k = key(p, size)
        if let m = memory.object(forKey: k as NSString) { return m }
        if let img = UIImage(contentsOfFile: Self.dir.appendingPathComponent(k + ".jpg").path) {
            memory.setObject(img, forKey: k as NSString)
            return img
        }
        return nil
    }

    /// Street view if Apple has it there, otherwise a map. Never more than three requests at once.
    enum Source: String { case own, google, website, wikimedia, street, map }
    /// Real photos of the venue (as opposed to a street view or a map).
    static func isReal(_ s: Source?) -> Bool { s == .own || s == .google || s == .website || s == .wikimedia }

    /// Your own photo of the place, from your latest visit with one. Always first: it's yours and it's free.
    private func ownPhotoFile(_ p: Place) -> String? {
        Store.shared.visits.first { $0.place.id == p.id && !$0.photoFiles.isEmpty }?.photoFiles.first
    }

    /// The venue's website preview image, capped at 3 s. "Nothing usable" is remembered on the phone for 30 days,
    /// so a site without a good photo isn't fetched again and again.
    private nonisolated static func websiteImageCapped(_ url: URL, placeID: String) async -> UIImage? {
        let k = "img-web-none-" + placeID
        if let d = UserDefaults.standard.object(forKey: k) as? Date, d > Date.now.addingTimeInterval(-30 * 86_400) { return nil }
        let img: UIImage? = await withTaskGroup(of: UIImage?.self) { g in
            g.addTask { await websiteImage(url) }
            g.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
        if img == nil { UserDefaults.standard.set(Date.now, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) }
        return img
    }

    /// Where the cached picture for a place came from, for the little credit line.
    func source(_ p: Place, size: CGSize) -> Source? {
        UserDefaults.standard.string(forKey: "img-src-" + key(p, size)).flatMap(Source.init(rawValue:))
    }

    /// The best free picture we can find, in order:
    /// 1. the venue's own website preview image (what iMessage shows for a link; fetched on the phone, free),
    /// 2. a matching photo on Wikimedia Commons (free, openly licensed),
    /// 3. Apple's Look Around street view, 4. a styled map.
    /// Never more than three lookups at once; results are cached on the phone.
    /// `real`: a spot where only a real photo will do (a poster, a Showdown card). Even at small sizes it asks for the
    /// Google cover first, never settles for street view or a map, and upgrades an older street-view cache once a run.
    func image(for p: Place, item: MKMapItem? = nil, size: CGSize, real: Bool = false) async -> UIImage? {
        // 0. Your own photo of it beats anything we could find.
        if let file = ownPhotoFile(p) {
            if let c = cached(p, size: size), source(p, size: size) == .own, UserDefaults.standard.string(forKey: "img-own-" + p.id) == file { return c }
            if let raw = Photos.load(file) {
                let img = Self.fill(raw, size)
                UserDefaults.standard.set(file, forKey: "img-own-" + p.id)
                store(img, p, size, .own, credit: nil)
                return img
            }
        }
        if let c = cached(p, size: size) {
            guard real, !Self.isReal(source(p, size: size)), !upgradeTried.contains(p.id) else { return c }
            upgradeTried.insert(p.id)
            guard let g = await googleCover(p) else { return c }
            let img = Self.fill(g.image, size)
            store(img, p, size, .google, credit: g.credit)
            return img
        }
        // The big picture on a place page you just opened goes to the front of the queue: it used to wait behind
        // every search thumbnail and Home prefetch, and sat on the placeholder for ages.
        await acquire(first: size.width >= 600)
        defer { release() }
        // A row that scrolled away (or a search that moved on) gives its turn straight back.
        if Task.isCancelled { return nil }
        if let c = cached(p, size: size) { return c }
        // Never a picture of somewhere else: an Apple place that isn't where this one is, is another place.
        var mapItem = item.flatMap { i in i.placemark.location.map { $0.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < 300 } == true ? i : nil }
        if mapItem == nil, let id = MKMapItem.Identifier(rawValue: p.id) {
            mapItem = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem
        }
        if mapItem == nil {
            // Places saved before we kept Apple's ID (and the demo data): find the same name right there.
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = p.name
            req.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)
            req.resultTypes = .pointOfInterest
            let here = CLLocation(latitude: p.lat, longitude: p.lng)
            mapItem = (try? await MKLocalSearch(request: req).start().mapItems)?
                .filter { $0.placemark.location.map { $0.distance(from: here) < 250 } ?? false }
                .min { ($0.placemark.location?.distance(from: here) ?? 1e9) < ($1.placemark.location?.distance(from: here) ?? 1e9) }
        }
        var img: UIImage?
        var src: Source = .map
        let site = mapItem?.url ?? PlaceInfoStore.shared.cached(p)?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
        // Social profiles and ordering/booking platforms show their own branding, not the venue.
        let social = ["instagram.", "facebook.", "linktr.ee", "tiktok.", "wa.me", "x.com", "twitter.", "oddle.me", "ubereats.", "deliveroo.",
                      "talabat.", "grab.com", "zomato.", "swiggy.", "doordash.", "opentable.", "sevenrooms.", "resy.", "exploretock.",
                      "quandoo.", "thefork.", "chope.", "google.", "bit.ly", "square.site", "toasttab."]
        // Free first: the venue's own website photo, when it's a real, big photo (not a logo).
        let hero = size.width >= 600
        // A small spot that must be a real photo: the shared Google cover goes first (one download per place per phone).
        if real, !hero, let g = await googleCover(p) {
            img = Self.fill(g.image, size); src = .google
            UserDefaults.standard.set(g.credit, forKey: "img-attr-" + key(p, size))
        }
        // An editor's hand-picked cover beats the website photo (a free check against our own server).
        var picked = false
        if hero { picked = UserDefaults.standard.bool(forKey: "img-gfirst-" + p.id) }
        if hero, !picked { picked = await Self.editorPicked(p) }
        if img == nil, !picked, size.width >= 400, let site, !social.contains(where: { site.host()?.contains($0) == true }), let w = await Self.websiteImageCapped(site, placeID: p.id) {
            img = Self.fill(w, size); src = .website
        }
        // Big hero spots then get a real Google photo (paid per photo, capped per day on our server). One download
        // per place per phone, shared by every size, so the place page, Right now, poster and celebration cost 1, not 4.
        if img == nil, hero, let g = await googleCover(p) {
            img = Self.fill(g.image, size); src = .google
            UserDefaults.standard.set(g.credit, forKey: "img-attr-" + key(p, size))
        }
        // A small website image is still better than nothing when Google had none.
        if img == nil, let w = await Self.commonsImage(p, width: Int(size.width)) { img = Self.fill(w, size); src = .wikimedia }
        // A spot that must be a real photo shows designed art instead of a street view or a map.
        if img == nil, real, !hero { return nil }
        if img == nil {
            let scene: MKLookAroundScene?
            if let mapItem { scene = try? await MKLookAroundSceneRequest(mapItem: mapItem).scene }
            else { scene = try? await MKLookAroundSceneRequest(coordinate: p.coordinate).scene }
            if let scene {
                let opts = MKLookAroundSnapshotter.Options()
                opts.size = size
                opts.pointOfInterestFilter = .excludingAll
                img = try? await MKLookAroundSnapshotter(scene: scene, options: opts).snapshot.image
                // Look Around sometimes leaves big black holes where imagery is missing: skip those.
                if let i = img, Self.blackShare(i) > 0.06 { img = nil }
                if img != nil { src = .street }
            }
        }
        if img == nil { img = await mapSnapshot(p, size: size); src = .map }
        guard let img else { return nil }
        store(img, p, size, src, credit: nil)
        return img
    }

    /// Places whose old street-view picture we've already tried to swap for a real photo this run.
    private var upgradeTried: Set<String> = []

    private func store(_ img: UIImage, _ p: Place, _ size: CGSize, _ src: Source, credit: String?) {
        let k = key(p, size)
        memory.setObject(img, forKey: k as NSString)
        UserDefaults.standard.set(src.rawValue, forKey: "img-src-" + k)
        if let credit { UserDefaults.standard.set(credit, forKey: "img-attr-" + k) }
        if let data = img.jpegData(compressionQuality: 0.82) { try? data.write(to: Self.dir.appendingPathComponent(k + ".jpg")) }
    }

    struct CoverCandidate: Decodable, Identifiable { let rank: Int; let url: URL; let attribution: String?; var id: Int { rank } }
    struct CoverCandidates: Decodable { let candidates: [CoverCandidate]; let current: Int }

    /// Editors only: Google's best few photos for a place, to choose a cover from.
    func coverCandidates(_ p: Place) async throws -> CoverCandidates {
        try await API.call("GET", "/place-photo/candidates", query: ["key": p.id, "name": p.name, "lat": "\(p.lat)", "lng": "\(p.lng)"])
    }

    /// Editors only: make this the cover for everyone, and show it here straight away.
    func setCover(_ p: Place, to c: CoverCandidate, image: UIImage) async throws {
        struct Pick: Encodable { let key: String; let rank: Int; let reason = "pick" }
        struct Saved: Decodable { let rank: Int }
        let _: Saved = try await API.call("POST", "/place-photo/cover", body: Pick(key: p.id, rank: c.rank))
        let k = Self.gKey(p)
        if let data = image.jpegData(compressionQuality: 0.9) { try? data.write(to: Self.dir.appendingPathComponent("g-" + k + ".jpg")) }
        UserDefaults.standard.set(c.attribution.map { "Google · \($0)" } ?? "Google", forKey: "img-gcredit-" + k)
        UserDefaults.standard.removeObject(forKey: "img-gnone-" + k)
        // Every size is cut again from the new cover; the website photo no longer gets first go for this place.
        UserDefaults.standard.set(true, forKey: "img-gfirst-" + p.id)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "img-ver-" + p.id) + 1, forKey: "img-ver-" + p.id)
    }

    /// Who took a Google photo, which Google asks us to show with it.
    func credit(_ p: Place, size: CGSize) -> String? { UserDefaults.standard.string(forKey: "img-attr-" + key(p, size)) }

    /// The Google cover for a place: downloaded once at full width and kept on the phone, then cropped for each size.
    /// The server picks a big landscape shot from Google's list for free; if it still turns out to be a logo, a menu
    /// or a screenshot, we ask once for the runner-up. A place with no Google photo isn't asked again for a week.
    /// Fetches (or finds on disk) the shared Google cover ahead of time, so a card has its photo the moment it shows.
    func prefetchCovers(_ places: [Place]) async {
        await withTaskGroup(of: Void.self) { g in
            for p in places { g.addTask { @MainActor in _ = await self.googleCover(p) } }
        }
    }

    private func googleCover(_ p: Place) async -> (image: UIImage, credit: String)? {
        guard !AppConfig.demo || Launch.has("-google"), API.token != nil || Launch.has("-google") else { return nil }
        let k = Self.gKey(p)
        let file = Self.dir.appendingPathComponent("g-" + k + ".jpg")
        let creditKey = "img-gcredit-" + k, noneKey = "img-gnone-" + k
        if let img = UIImage(contentsOfFile: file.path) { return (img, UserDefaults.standard.string(forKey: creditKey) ?? "Google") }
        if let t = UserDefaults.standard.object(forKey: noneKey) as? Date, t.timeIntervalSinceNow > -7 * 86_400 { return nil }
        struct R: Decodable { let url: URL; let attribution: String?; let rank: Int? }
        struct Skip: Encodable { let key: String; let rank: Int; let reason = "skip" }
        struct Saved: Decodable { let rank: Int }
        // The server hands out the cover it remembers for this place. If this phone finds it's a logo or a menu,
        // we tell the server (so nobody else pays for it again) and try the next one, once.
        for attempt in 0...1 {
            let r: R
            do {
                r = try await API.call("GET", "/place-photo", query: ["key": p.id, "name": p.name, "lat": "\(p.lat)", "lng": "\(p.lng)", "w": "1600"])
            } catch {
                // "No photo": Google has nothing usable here. Anything else (cap reached, offline) is worth trying again later.
                if case APIError.server(let m) = error, m.hasPrefix("No photo") { UserDefaults.standard.set(Date(), forKey: noneKey) }
                return nil
            }
            guard let (data, resp) = try? await URLSession.shared.data(from: r.url), (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { return nil }
            if attempt == 0, !(await Self.goodCover(img)) {
                let _: Saved? = try? await API.call("POST", "/place-photo/cover", body: Skip(key: p.id, rank: r.rank ?? 0))
                continue
            }
            let credit = r.attribution.map { "Google · \($0)" } ?? "Google"
            try? data.write(to: file)
            UserDefaults.standard.set(credit, forKey: creditKey)
            return (img, credit)
        }
        UserDefaults.standard.set(Date(), forKey: noneKey)
        return nil
    }

    private static func editorPicked(_ p: Place) async -> Bool {
        guard API.token != nil, !AppConfig.demo else { return false }
        struct R: Decodable { let locked: Bool }
        let r: R? = try? await API.call("GET", "/place-photo/status", query: ["key": p.id])
        return r?.locked ?? false
    }

    /// A photo worth putting on a banner: not a logo or flat graphic, and not what Apple's on-device aesthetics model
    /// calls a "utility" image (menus, receipts, screenshots, signs). Nothing leaves the phone.
    private nonisolated static func goodCover(_ img: UIImage) async -> Bool {
        guard looksLikePhoto(img) else { return false }
        guard let cg = img.cgImage, let obs = try? await CalculateImageAestheticsScoresRequest().perform(on: cg) else { return true }
        return !obs.isUtility && obs.overallScore > -0.3
    }

    /// The venue's own picture from its website: the preview image it declares (og:image / twitter:image), or failing
    /// that, the first big photo on the page. Skips logos, icons and anything small. We read the HTML ourselves:
    /// LinkPresentation often returned no image at all, and many restaurant sites use their logo as the preview.
    private nonisolated static func websiteImage(_ url: URL) async -> UIImage? {
        let safari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        var req = URLRequest(url: url, timeoutInterval: 7)
        req.setValue(safari, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let base = resp.url ?? url
        let html = String(decoding: data.prefix(1_500_000), as: UTF8.self)
        for candidate in imageCandidates(in: html, base: base).prefix(5) {
            var ireq = URLRequest(url: candidate, timeoutInterval: 6)
            ireq.setValue(safari, forHTTPHeaderField: "User-Agent")
            ireq.setValue("image/jpeg,image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
            ireq.setValue(base.absoluteString, forHTTPHeaderField: "Referer")
            guard let (bytes, r) = try? await URLSession.shared.data(for: ireq), (r as? HTTPURLResponse)?.statusCode == 200,
                  let image = UIImage(data: bytes) else { continue }
            let w = image.size.width * image.scale, h = image.size.height * image.scale
            // A real photo: at least 600 px wide, landscape or close to square, not a logo.
            guard w >= 600, h >= 300, (0.8...2.4).contains(w / h), looksLikePhoto(image) else { continue }
            return image
        }
        return nil
    }

    /// Sites love to use their logo as the preview image. A logo is mostly one flat background colour with few
    /// distinct colours; a photo of food or a room isn't. Judged on a tiny 24×24 copy, so it's instant.
    nonisolated static func blackShare(_ image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let n = 32
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var black = 0
        for i in stride(from: 0, to: px.count, by: 4) where px[i] < 12 && px[i + 1] < 12 && px[i + 2] < 12 { black += 1 }
        return Double(black) / Double(n * n)
    }

    nonisolated static func looksLikePhoto(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins: [Int: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) {
            let key = (Int(px[i]) >> 4) << 8 | (Int(px[i + 1]) >> 4) << 4 | Int(px[i + 2]) >> 4
            bins[key, default: 0] += 1
        }
        let top = bins.values.max() ?? 0
        let dominant = Double(top) / Double(n * n)
        return dominant < 0.35 && bins.count >= 60
    }

    /// Image URLs worth trying, best first: declared preview images, then big-looking <img> photos. Logos and icons left out.
    private nonisolated static func imageCandidates(in html: String, base: URL) -> [URL] {
        func attr(_ name: String, in tag: String) -> String? {
            let pattern = "\\b\(name)\\s*=\\s*([\"'])(.*?)\\1"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
                  let m = re.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
                  let r = Range(m.range(at: 2), in: tag) else { return nil }
            return String(tag[r]).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func tags(_ name: String) -> [String] {
            guard let re = try? NSRegularExpression(pattern: "<\(name)\\b[^>]*>", options: [.caseInsensitive]) else { return [] }
            return re.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { Range($0.range, in: html).map { String(html[$0]) } }
        }
        let junk = ["logo", "icon", "favicon", "sprite", "avatar", "badge", "placeholder", "loader", "spinner", "flag", "payment",
                    "visa", "mastercard", "appstore", "app-store", "google-play", "tripadvisor", "pixel", "blank", "1x1", ".svg", ".gif", "data:"]
        func ok(_ s: String) -> URL? {
            let l = s.lowercased()
            guard !s.isEmpty, !junk.contains(where: { l.contains($0) }) else { return nil }
            return URL(string: s, relativeTo: base)?.absoluteURL
        }
        var declared: [URL] = []
        for t in tags("meta") {
            let key = (attr("property", in: t) ?? attr("name", in: t) ?? "").lowercased()
            if ["og:image", "og:image:url", "og:image:secure_url", "twitter:image", "twitter:image:src"].contains(key),
               let c = attr("content", in: t), let u = ok(c) { declared.append(u) }
        }
        for t in tags("link") where (attr("rel", in: t) ?? "").lowercased() == "image_src" {
            if let h = attr("href", in: t), let u = ok(h) { declared.append(u) }
        }
        var photos: [URL] = []
        for t in tags("img") {
            // Prefer the largest srcset entry, then lazy-load attributes, then src.
            var src: String?
            if let set = attr("srcset", in: t) ?? attr("data-srcset", in: t) {
                src = set.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).split(separator: " ") }
                    .max { (Int($0.last?.dropLast() ?? "") ?? 0) < (Int($1.last?.dropLast() ?? "") ?? 0) }?.first.map(String.init)
            }
            src = src ?? attr("data-src", in: t) ?? attr("data-lazy-src", in: t) ?? attr("src", in: t)
            guard let s = src else { continue }
            let alt = (attr("alt", in: t) ?? "").lowercased() + " " + (attr("class", in: t) ?? "").lowercased()
            if junk.contains(where: { alt.contains($0) }) { continue }
            if let w = attr("width", in: t).flatMap({ Int($0) }), w < 300 { continue }
            let l = s.lowercased()
            guard [".jpg", ".jpeg", ".webp", ".png", ".avif", "format=", "/images/", "/uploads/"].contains(where: { l.contains($0) }) else { continue }
            if let u = ok(s) { photos.append(u) }
        }
        var seen = Set<String>()
        return (declared + photos.prefix(6)).filter { seen.insert($0.absoluteString).inserted }
    }

    /// A photo on Wikimedia Commons taken within 60 m whose title mentions the place.
    private static func commonsImage(_ p: Place, width: Int) async -> UIImage? {
        var comps = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        comps.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "generator", value: "geosearch"), .init(name: "ggsnamespace", value: "6"),
            .init(name: "ggscoord", value: "\(p.lat)|\(p.lng)"), .init(name: "ggsradius", value: "60"), .init(name: "ggslimit", value: "20"),
            .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url"), .init(name: "iiurlwidth", value: "\(max(width, 400))"),
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Chili-iOS/1.0 (place photos)", forHTTPHeaderField: "User-Agent")
        struct R: Decodable {
            struct Q: Decodable { let pages: [String: Page]? }
            struct Page: Decodable { let title: String; let imageinfo: [Info]? }
            struct Info: Decodable { let thumburl: String? }
            let query: Q?
        }
        guard let (data, _) = try? await URLSession.shared.data(for: req), let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        let name = p.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 }
        guard !words.isEmpty else { return nil }
        let hit = r.query?.pages?.values.first { page in
            let t = page.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.filter { t.contains($0) }.count * 2 >= words.count && !t.hasSuffix(".svg") && !t.hasSuffix(".pdf")
        }
        guard let s = hit?.imageinfo?.first?.thumburl, let u = URL(string: s),
              let (img, _) = try? await URLSession.shared.data(from: u) else { return nil }
        return UIImage(data: img)
    }

    /// Crops to fill the requested size, so every thumbnail is the same shape.
    private static func fill(_ img: UIImage, _ size: CGSize) -> UIImage {
        let scale = max(size.width / img.size.width, size.height / img.size.height)
        let drawn = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let origin = CGPoint(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: origin, size: drawn)) }
    }

    private func mapSnapshot(_ p: Place, size: CGSize) async -> UIImage? {
        let opts = MKMapSnapshotter.Options()
        opts.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 500, longitudinalMeters: 500)
        opts.size = size
        opts.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        opts.pointOfInterestFilter = .excludingAll
        opts.traitCollection = UITraitCollection(userInterfaceStyle: Self.darkUI ? .dark : .light)
        guard let shot = try? await MKMapSnapshotter(options: opts).start() else { return nil }
        let pt = shot.point(for: p.coordinate)
        let color = UIColor(hex: p.experience.hex)
        return UIGraphicsImageRenderer(size: size).image { _ in
            shot.image.draw(at: .zero)
            let r: CGFloat = 9
            let ring = UIBezierPath(ovalIn: CGRect(x: pt.x - r - 1.5, y: pt.y - r - 1.5, width: (r + 1.5) * 2, height: (r + 1.5) * 2))
            UIColor.white.setFill(); ring.fill()
            let dot = UIBezierPath(ovalIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            color.setFill(); dot.fill()
            if let icon = UIImage(named: "exp-\(p.experience.rawValue)")?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                icon.draw(in: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10))
            }
        }
    }

    private func acquire(first: Bool = false) async {
        if running < 3 { running += 1; return }
        await withCheckedContinuation { c in
            if first { waiting.insert(c, at: 0) } else { waiting.append(c) }
        }
    }

    private func release() {
        if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
    }
}

/// A place's picture, loading in with a soft shimmer.
struct PlaceThumb: View {
    let place: Place
    var item: MKMapItem? = nil
    var size = CGSize(width: 160, height: 160)
    var corner: CGFloat = 14
    /// For big hero spots: a street view of parked cars or a map never leads. Show designed art instead.
    var hero = false
    /// Show a small "Google" credit when the picture is Google's (Google asks for one).
    var googleMark = false
    /// Room kept clear above a hero's drawing, for controls that sit over it. A photo still fills the frame.
    var artTop: CGFloat = 0
    var artBottom: CGFloat = 0
    /// Only a real photo: no street view or little map where it would say nothing.
    var photosOnly = false
    /// The kind in a small badge on the corner of a photo. Without a photo the picture already says it.
    var badge = false
    @State private var image: UIImage?
    @State private var fromGoogle = false
    /// After a moment, stop shimmering (it reads as "still loading") and show the calm category tile instead.
    @State private var settled = false
    /// Whether the picture we have is a real photo, worked out once when it arrives rather than on every render.
    @State private var real = true
    /// The picture is Apple's Look Around street view: on a hero it's shown, darkened, with Apple's credit.
    @State private var street = false

    var body: some View {
        ZStack {
            if hero, let image, street {
                Color.clear.overlay(Image(uiImage: image).resizable().scaledToFill())
                    .overlay(LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                    // On the right: names and dates sit bottom left on these photos.
                    .overlay(alignment: .bottomTrailing) {
                        Text("Apple Maps").scaledFont(11, .medium, cap: 1.5).foregroundStyle(.white.opacity(0.75))
                            .padding(.trailing, 12).padding(.bottom, 8)
                    }
                    .transition(.opacity)
            } else if hero, image == nil || !real {
                // A hero waits on its own art, so nothing moves when the picture lands: a photo fades in over it.
                HeroArt(experience: place.experience, topInset: artTop, bottomInset: artBottom)
            } else if let image, real || !photosOnly {
                Color.clear.overlay(Image(uiImage: image).resizable().scaledToFill()).transition(.opacity)
            } else {
                // No picture (yet): the kind's small mark. A photo fades in over it when one arrives.
                PlaceTile(place: place, corner: corner)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if googleMark, fromGoogle, image != nil {
                Text("Google").scaledFont(11, .medium, cap: 1.5).foregroundStyle(.white.opacity(0.7))
                    .padding(.trailing, 8).padding(.bottom, 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        // Clipping hides the part of a photo that hangs over the edge, but it would still take taps meant for what's beside it.
        .contentShape(Rectangle())
        .overlay(alignment: .bottomTrailing) {
            if badge, image != nil {
                ExperienceIcon(experience: place.experience, color: Ember.ink, solid: true).frame(width: 10, height: 10)
                    .frame(width: 20, height: 20).background(Theme.ground, in: Circle())
                    .offset(x: 5, y: 5)
            }
        }
        .task(id: place.id) {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(Weight.fade) { settled = true }
        }
        .task(id: place.id) {
            @MainActor func isReal() -> Bool {
                let s = PlaceImages.shared.source(place, size: size)
                fromGoogle = s == .google
                street = s == .street
                // A picture from an older build that never noted where it came from: a hero assumes the worst (it
                // may be a street view) and asks for the Google photo.
                return s.map(PlaceImages.isReal) ?? !(hero || photosOnly)
            }
            if let c = PlaceImages.shared.cached(place, size: size) {
                real = isReal(); image = c
                // A hero still on an old street view gets one go at a real photo.
                guard hero || photosOnly, !real else { return }
            }
            let img = await PlaceImages.shared.image(for: place, item: item, size: size, real: hero || photosOnly)
            guard img != nil || image == nil else { return }
            real = isReal()
            withAnimation(Weight.fade) { image = img }
        }
    }
}

/// What a hero shows when the only picture we have is a street view or a map: the spot's colour, its icon
/// large and quiet, and a soft light. Calm and on-brand, never a car park.
struct HeroArt: View {
    let experience: Experience
    /// Pictures rendered once (share cards, notifications) pass false: a still frame.
    var animates = true
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            if animates, g.size.height < 260 {
                // A card has a name to carry: the kind's small mark, up out of its way, not a drawing behind the words.
                ZStack {
                    PlaceTile(experience: experience, corner: 0, icon: false)
                    ExperienceIcon(experience: experience, color: Ember.ink2).frame(width: 30, height: 30).position(x: g.size.width / 2, y: g.size.height * 0.34)
                }
            } else {
                PlaceholderScene(kind: experience, animates: animates, topInset: topInset, bottomInset: bottomInset)
            }
        }
    }
}

/// A gentle moving highlight, for anything still loading.
struct Shimmer: View {
    var tint: Color = Theme.primary
    @State private var phase: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        GeometryReader { g in
            ZStack {
                tint.opacity(0.10)
                // A warm sweep in the brand's colours, not a grey one.
                LinearGradient(colors: [.clear, tint.opacity(0.10), Ember.cream.opacity(0.5), tint.opacity(0.10), .clear],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 0.6)
                    .offset(x: phase * g.size.width)
                    .opacity(still ? 0 : 1)
            }
        }
        .clipped()
        .onAppear { guard !still else { return }; withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1.4 } }   // design-ok: shown only while something loads
    }
}
