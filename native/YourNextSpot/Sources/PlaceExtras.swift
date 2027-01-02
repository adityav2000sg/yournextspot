import SwiftUI
import Combine
import MapKit
import CryptoKit
import Network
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
        // "Mo-Fr 09:00-17:00, Sa 10:00-14:00": a comma before a day starts a rule that adds to the ones before it, where a
        // semicolon's replaces them. Words in quotes, and what comes after "||", are notes.
        let plain = (s.components(separatedBy: "||").first ?? s)
            .replacingOccurrences(of: #""[^"]*""#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[\d+]),\s*(?=(?i:mo|tu|we|th|fr|sa|su|ph|sh)\b)"#, with: ";&", options: .regularExpression)
        for part in plain.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) where !part.isEmpty {
            let adds = part.hasPrefix("&")
            // "PH,Mo-Su": public holidays, and every day as well.
            let rule = (adds ? String(part.dropFirst()) : part).trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(?i:(ph|sh)\s*,\s*)+(?=[a-zA-Z])"#, with: "", options: .regularExpression)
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
            for d in days { week[d] = adds ? (week[d] + ranges).sorted { $0.lowerBound < $1.lowerBound } : ranges }
            any = true
        }
        if !any { return nil }
    }

    private static func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0...48).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        return p[0] * 60 + p[1]
    }

    /// "Open until 11:00 PM" or "Closed until Tue 9:00 AM", in the place's own time zone.
    func status(now: Date = .now, in tz: TimeZone?) -> (open: Bool, text: String)? {
        if everyDay24 { return (true, String(localized: "Open 24 hours")) }
        var cal = Calendar.current
        if let tz { cal.timeZone = tz }
        let comps = cal.dateComponents([.hour, .minute, .weekday], from: now)
        let m = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let d = ((comps.weekday ?? 2) + 5) % 7
        if let r = week[d].first(where: { $0.contains(m) && m < $0.upperBound }) { return (true, String(localized: "Open until \(Self.clock(r.upperBound))")) }
        let y = (d + 6) % 7
        if let r = week[y].first(where: { $0.upperBound > 1440 && m < $0.upperBound - 1440 }) { return (true, String(localized: "Open until \(Self.clock(r.upperBound))")) }
        if let r = week[d].first(where: { $0.lowerBound > m }) { return (false, String(localized: "Closed until \(Self.clock(r.lowerBound))")) }
        for step in 1...7 {
            let nd = (d + step) % 7
            if let r = week[nd].first {
                let at = Self.clock(r.lowerBound)
                return (false, step == 1 ? String(localized: "Closed until tomorrow \(at)") : String(localized: "Closed until \(Self.dayName(nd)) \(at)"))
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
        // "6 PM" says it; on a 24-hour clock the hour alone is just a number, so "18" is written 18:00.
        let hour = date.formatted(.dateTime.hour())
        return m % 60 == 0 && !hour.allSatisfy(\.isNumber) ? hour : date.formatted(.dateTime.hour().minute())
    }
}

// MARK: - A picture for any place
//
// Free pictures only, so everyone sees the same thing, in this order: your own photo, the spot's own website
// (SitePhotos: the picture it publishes for link previews, with whose it is; only while the server says on), Wikimedia Commons (only where its
// photographer and licence are written beside it). With none, a spot wears its kind's colour and its name (KindLight). Never a street
// view and never a map: those help you find the door, they don't show you the place.

@MainActor
final class PlaceImages {
    static let shared = PlaceImages()
    private let memory = NSCache<NSString, UIImage>()
    /// Photos from places' websites, whole, while Chili is open. They're never written to the phone.
    private let theirs: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 12; return c }()
    private let net = Net()
    /// A place's photo turned up, or changed: every picture of it on screen follows, so no two screens disagree.
    let changed = PassthroughSubject<String, Never>()

    enum Source: String { case own, website, wikimedia }
    /// Added to a place's ID to keep its own photo beside yours: under the place itself there's one, and yours comes first.
    static let beside = "|theirs"

    private static let dir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        // Up to 1.3.6 this folder also held street views, maps and Google's photos. None of those are pictures of a spot any more.
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("place-images"))
        // And v5 could hold a photo from a hotel's or a mall's site, of somewhere else entirely.
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("place-photos-v5"))
        // v6 took any picture on a site; now only the one it publishes for previews, kept with whose it is.
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("place-photos-v6"))
        let d = caches.appendingPathComponent("place-photos-v7")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
    private func key(_ p: Place, _ size: CGSize) -> String { Self.hash("v7|\(p.id)|\(Int(size.width))x\(Int(size.height))") }
    /// The one photo we keep for a place, at full width; every size is cut from it.
    private static func cover(_ p: Place) -> URL { dir.appendingPathComponent("c-" + hash("c|" + p.id) + ".jpg") }

    /// Already in memory: safe to ask while a view is being drawn.
    func ready(_ p: Place, size: CGSize, credited: Bool = false) -> UIImage? {
        guard let m = memory.object(forKey: key(p, size) as NSString), source(p, credited: credited) != nil else { return nil }
        return m
    }

    /// On the phone already, at this size.
    func cached(_ p: Place, size: CGSize, credited: Bool = false) -> UIImage? {
        guard source(p, credited: credited) != nil else { return nil }
        let k = key(p, size)
        if let m = memory.object(forKey: k as NSString) { return m }
        // Your own photo may be newer than the cut we kept.
        if source(p) == .own, UserDefaults.standard.string(forKey: "img-own-" + p.id) != ownPhotoFile(p) { return nil }
        guard let img = UIImage(contentsOfFile: Self.dir.appendingPathComponent(k + ".jpg").path) else { return nil }
        memory.setObject(img, forKey: k as NSString)
        return img
    }

    /// Off since 30 Dec 2026: taken near a place and named after it isn't the same as a picture of it. Dishoom Shoreditch got
    /// a street with a van and a bin.
    static let commons = false
    /// Photos from places' own websites are shown. Off unless the server says on (SITE_PHOTOS), so also signed out and with
    /// a server that doesn't say. -sitePhotos: as if it had said on.
    static var sites: Bool { UserDefaults.standard.bool(forKey: sitesKey) || Launch.has("-sitePhotos") }
    nonisolated static let sitesKey = "site-photos"
    /// Countries the server keeps them out of: for the spots there, and for phones set to that region.
    nonisolated static let sitesNotIn = "site-photos-not-in"
    private static func sites(_ p: Place) -> Bool {
        guard sites else { return false }
        let out = UserDefaults.standard.stringArray(forKey: sitesNotIn) ?? []
        return !out.contains(p.country.uppercased()) && !out.contains(Locale.current.region?.identifier ?? "")
    }

    /// Where the photo we may show for a place came from. Nil: there is none, or not one for here: a website's while those
    /// are off, or a website's or Wikimedia's on a screen that doesn't write whose it is (`credited`: this one does).
    func source(_ p: Place, credited: Bool = false) -> Source? {
        switch stored(p) {
        case .own?: .own
        case .website?: credited && Self.sites(p) && credit(p) != nil ? .website : nil
        case .wikimedia?: Self.commons && credited && credit(p) != nil ? .wikimedia : nil
        case nil: nil
        }
    }

    /// Who took a Wikimedia photo, under which licence, and its page there (most of those licences ask for it beside the
    /// photo). For a website's: its name, no licence, and the page the photo is on.
    struct Credit: Codable {
        let by: String, licence: String, page: URL
        /// A website's photo stays on their server: this is where, and it's fetched from there each time.
        var picture: URL? = nil
    }
    func credit(_ p: Place) -> Credit? {
        (try? Data(contentsOf: Self.cover(p).appendingPathExtension("credit"))).flatMap { try? JSONDecoder().decode(Credit.self, from: $0) }
    }

    /// Where the photo on the phone came from, whether or not it may be shown.
    private func stored(_ p: Place) -> Source? { UserDefaults.standard.string(forKey: "img7-src-" + p.id).flatMap(Source.init(rawValue:)) ?? Self.kept(p) }

    /// Where the full photo we keep came from, written beside it: a photo that's on the phone is never lost to a missing
    /// setting, which left one screen with the photo and the next, at another size, without.
    private static func kept(_ p: Place) -> Source? {
        let c = cover(p)
        if (try? String(contentsOf: c.appendingPathExtension("from"), encoding: .utf8)) == Source.website.rawValue { return .website }
        guard FileManager.default.fileExists(atPath: c.path) else { return nil }
        return (try? String(contentsOf: c.appendingPathExtension("from"), encoding: .utf8)).flatMap(Source.init(rawValue:)) ?? .website
    }

    /// Your own photo of the place, from your latest visit with one. Always first: it's yours.
    private func ownPhotoFile(_ p: Place) -> String? {
        CoverPrefs.shared.usesVenue(p.id) ? nil : Store.shared.visits.first { $0.place.id == p.id && !$0.photoFiles.isEmpty }?.photoFiles.first
    }

    /// How long "nothing here" is believed: 30 days for a site we read; an hour the first time one doesn't answer (a weak
    /// signal looks the same as a dead site) and 3 days when it still doesn't; an hour when Apple didn't say which site it
    /// is (it stops answering when it's asked a lot at once). A small picture looks in fewer places than a big one, so what
    /// it didn't find never stops the spot's own page from looking.
    private static func noneKey(_ p: Place, big: Bool) -> String { (sites ? "" : "nosites-") + (big ? "img7-none-" : "img7-none-small-") + p.id }
    private static func gaveUp(_ p: Place, big: Bool) -> Bool {
        (big ? [true] : [true, false]).contains { b in (UserDefaults.standard.object(forKey: noneKey(p, big: b)) as? Date).map { $0 > .now } ?? false }
    }
    private static func triedBefore(_ p: Place, big: Bool) -> Bool { UserDefaults.standard.object(forKey: noneKey(p, big: big)) != nil }
    private static func giveUp(_ p: Place, big: Bool, days: Double) { UserDefaults.standard.set(Date.now.addingTimeInterval(days * 86_400), forKey: noneKey(p, big: big)) }

    /// A real photo of the place, or nil, and then the caller shows its name on its colour.
    /// `open`: this spot is on screen, big, so its website is read now, on any connection. A small picture in a list only
    /// looks further than the phone on wifi, and waits its turn: one website at a time.
    func image(for p: Place, item: MKMapItem? = nil, size: CGSize, open: Bool? = nil, credited: Bool = false) async -> UIImage? {
        // 0. Your own photo of it beats anything we could find.
        if let file = ownPhotoFile(p) {
            if let c = cached(p, size: size), source(p) == .own, UserDefaults.standard.string(forKey: "img-own-" + p.id) == file { return c }
            if let raw = Photos.load(file) {
                if UserDefaults.standard.string(forKey: "img-own-" + p.id) != file { forget(p) }
                UserDefaults.standard.set(file, forKey: "img-own-" + p.id)
                return keep(raw, p, size, .own)
            }
        } else if stored(p) == .own { forget(p) }
        if let c = cached(p, size: size, credited: credited) { return c }
        // The same photo, cut for this size.
        if let src = source(p, credited: credited), let full = UIImage(contentsOfFile: Self.cover(p).path) { return keep(full, p, size, src) }
        // Nothing we could find would be shown here.
        if !credited { return nil }
        let big = open ?? (size.width >= 600)
        guard !Self.gaveUp(p, big: big) else { return nil }
        guard big || net.wifi else { return nil }
        // A website's photo we know of: straight from their server, or as it came a moment ago.
        if Self.sites(p), stored(p) == .website, let c = credit(p), let at = c.picture {
            if let full = theirs.object(forKey: p.id as NSString) { return keep(full, p, size, .website) }
            switch await SitePhotos.again(at) {
            case .got(let img):
                let full = UIImage(cgImage: img)
                theirs.setObject(full, forKey: p.id as NSString)
                return keep(full, p, size, .website)
            case .unreachable: return nil
            case .gone: forget(p); drop(p)
            }
            if Task.isCancelled { return nil }
        }
        if big { await Turn.shared.front() } else { await Turn.shared.wait() }
        defer { Turn.shared.done(front: big) }
        // A row that scrolled away gives its turn straight back.
        if Task.isCancelled { return nil }
        if let src = source(p, credited: credited), let full = UIImage(contentsOfFile: Self.cover(p).path) { return keep(full, p, size, src) }

        // 1. The spot's own website: Apple's address for it, then OpenStreetMap's, because Apple's can be missing or long gone.
        var answered = true, told = true
        if Self.sites(p) {
            let (found, a, t) = await sitePhoto(p, item: item, big: big)
            if let found { return save(UIImage(cgImage: found.image), p, size, .website, Credit(by: Self.name(of: found.site), licence: "", page: found.site, picture: found.url)) }
            answered = a; told = t
            if Task.isCancelled { return nil }
        }
        // 2. Wikimedia Commons: openly licensed, taken right there, and named after the place.
        if Self.commons, let (w, by) = await Self.commonsImage(p) {
            let img = save(w, p, size, .wikimedia, by)
            return credited ? img : nil
        }
        // Offline tells us nothing about the place.
        if !Task.isCancelled, net.online { Self.giveUp(p, big: big, days: answered ? 30 : told && Self.triedBefore(p, big: big) ? 3 : 1.0 / 24) }
        return nil
    }

    /// The photo on the spot's own website; whether everyone we asked answered, and whether Apple did.
    private func sitePhoto(_ p: Place, item: MKMapItem?, big: Bool) async -> (SitePhotos.Found?, answered: Bool, told: Bool) {
        var p = p
        // Apple and OpenStreetMap know it by its real ID.
        if p.id.hasSuffix(Self.beside) { p.id.removeLast(Self.beside.count) }
        let (apple, told) = await address(p, item: item)
        var answered = told
        let whose = SpotSite(name: p.name, area: p.area, city: p.city)
        SitePhotos.trace("\(p.name): Apple answered \(told), site \(apple?.absoluteString ?? "none"), big \(big)")
        if let apple, SitePhotos.isTheirs(apple) {
            switch await SitePhotos.find(apple, for: whose) {
            case .found(let f): return (f, true, told)
            case .nothing: break
            case .unreachable: answered = false
            }
        }
        if Task.isCancelled { return (nil, answered, told) }
        let info = big ? await PlaceInfoStore.shared.info(for: p) : PlaceInfoStore.shared.cached(p)
        if big, info == nil { answered = false }
        if let site = info?.website.flatMap({ URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }), SitePhotos.isTheirs(site), site.host() != apple?.host() {
            SitePhotos.trace("\(p.name): OpenStreetMap's site \(site)")
            switch await SitePhotos.find(site, for: whose) {
            case .found(let f): return (f, true, told)
            case .nothing: break
            case .unreachable: answered = false
            }
        }
        return (nil, answered, told)
    }

    /// The spot's website as Apple has it, and whether Apple answered at all.
    private func address(_ p: Place, item: MKMapItem?) async -> (URL?, told: Bool) {
        // Never a picture of somewhere else: an Apple place that isn't where this one is, is another place.
        let here = CLLocation(latitude: p.lat, longitude: p.lng)
        if let item, item.placemark.location.map({ $0.distance(from: here) < 300 }) == true { return (item.url, true) }
        do {
            if let id = MKMapItem.Identifier(rawValue: p.id) { return (try await MKMapItemRequest(mapItemIdentifier: id).mapItem.url, true) }
            // Places saved before we kept Apple's ID: the same name right there.
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = p.name
            req.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)
            req.resultTypes = .pointOfInterest
            return (try await MKLocalSearch(request: req).start().mapItems
                .filter { $0.placemark.location.map { $0.distance(from: here) < 250 } ?? false }
                .min { ($0.placemark.location?.distance(from: here) ?? 1e9) < ($1.placemark.location?.distance(from: here) ?? 1e9) }?.url, true)
        } catch { return (nil, (error as? MKError)?.code == .placemarkNotFound) }
    }

    private func save(_ full: UIImage, _ p: Place, _ size: CGSize, _ src: Source, _ by: Credit? = nil) -> UIImage {
        // Cuts of a photo from somewhere else (a website's, now off) go: they'd carry the wrong credit.
        forget(p); drop(p)
        if let by, let d = try? JSONEncoder().encode(by) { try? d.write(to: Self.cover(p).appendingPathExtension("credit"), options: .atomic) }
        if src == .website {
            // Theirs: only where it is and whose, never the picture.
            theirs.setObject(full, forKey: p.id as NSString)
            try? src.rawValue.write(to: Self.cover(p).appendingPathExtension("from"), atomically: true, encoding: .utf8)
        } else if let d = full.jpegData(compressionQuality: 0.88) {
            try? d.write(to: Self.cover(p))
            try? src.rawValue.write(to: Self.cover(p).appendingPathExtension("from"), atomically: true, encoding: .utf8)
        }
        for b in [true, false] { UserDefaults.standard.removeObject(forKey: Self.noneKey(p, big: b)) }
        return keep(full, p, size, src)
    }
    private func keep(_ full: UIImage, _ p: Place, _ size: CGSize, _ src: Source) -> UIImage {
        // Somebody else's photo is never cut here: the screen shows as much of it as fits (NameOnLight).
        let img = src == .own ? Self.fill(full, size) : full, k = key(p, size), new = stored(p) != src
        memory.setObject(img, forKey: k as NSString)
        defer { if new { changed.send(p.id) } }
        UserDefaults.standard.set(src.rawValue, forKey: "img7-src-" + p.id)
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "img7-cuts-" + p.id) ?? []).filter { $0 != k } + [k], forKey: "img7-cuts-" + p.id)
        if src != .website, let data = img.jpegData(compressionQuality: 0.82) { try? data.write(to: Self.dir.appendingPathComponent(k + ".jpg")) }
        return img
    }
    /// Your photo of it changed or went: every cut made from the old one goes too.
    private func forget(_ p: Place) { forget(p.id) }
    /// Signing out: pictures made from your own photos don't stay behind for whoever signs in next.
    func forgetOwn() {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("img-own-") { forget(String(k.dropFirst("img-own-".count))) }
    }
    private func forget(_ id: String) {
        for k in UserDefaults.standard.stringArray(forKey: "img7-cuts-" + id) ?? [] {
            memory.removeObject(forKey: k as NSString)
            try? FileManager.default.removeItem(at: Self.dir.appendingPathComponent(k + ".jpg"))
        }
        for k in ["img7-cuts-", "img7-src-", "img-own-"] { UserDefaults.standard.removeObject(forKey: k + id) }
        // The photo we found before yours, if we ever did, is still good: `source` reads it from the phone.
    }

    /// What we found for a place before goes, the picture and whose it was.
    private func drop(_ p: Place) {
        theirs.removeObject(forKey: p.id as NSString)
        for f in [Self.cover(p), Self.cover(p).appendingPathExtension("from"), Self.cover(p).appendingPathExtension("credit")] { try? FileManager.default.removeItem(at: f) }
    }
    /// Fetches photos ahead of time, so a card has its picture the moment it shows.
    func prefetch(_ places: [Place], size: CGSize) async { for p in places { _ = await image(for: p, size: size, open: true) } }

    /// A photo on Wikimedia Commons taken within 60 m whose title mentions the place, and who took it. One that doesn't say
    /// who, or under which licence, is no photo to us.
    private static func commonsImage(_ p: Place) async -> (UIImage, Credit)? {
        var comps = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        comps.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "generator", value: "geosearch"), .init(name: "ggsnamespace", value: "6"),
            .init(name: "ggscoord", value: "\(p.lat)|\(p.lng)"), .init(name: "ggsradius", value: "60"), .init(name: "ggslimit", value: "20"),
            .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url|extmetadata"), .init(name: "iiextmetadatafilter", value: "Artist|LicenseShortName"), .init(name: "iiurlwidth", value: "1600"),
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Chili-iOS/1.0 (place photos)", forHTTPHeaderField: "User-Agent")
        struct R: Decodable {
            struct Q: Decodable { let pages: [String: Page]? }
            struct Page: Decodable { let title: String; let imageinfo: [Info]? }
            struct Info: Decodable { let thumburl: String?; let descriptionurl: String?; let extmetadata: Meta? }
            /// An empty list, not an object, when the file says nothing.
            struct Meta: Decodable {
                struct Value: Decodable { let value: String }
                var artist = "", licence = ""
                enum K: String, CodingKey { case Artist, LicenseShortName }
                init(from d: Decoder) throws {
                    guard let c = try? d.container(keyedBy: K.self) else { return }
                    artist = PlaceImages.plain((try? c.decode(Value.self, forKey: .Artist))?.value ?? "")
                    licence = PlaceImages.plain((try? c.decode(Value.self, forKey: .LicenseShortName))?.value ?? "")
                }
                func credit(_ page: String?) -> Credit? {
                    guard !artist.isEmpty, artist.count <= 60, ["CC", "PUBLIC DOMAIN"].contains(where: { licence.uppercased().hasPrefix($0) }),
                          let page, let u = URL(string: page), u.scheme == "https" else { return nil }
                    return Credit(by: artist, licence: licence, page: u)
                }
            }
            let query: Q?
        }
        guard let (data, _) = try? await URLSession.shared.data(for: req), let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        let name = p.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let words = name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 }
        guard !words.isEmpty else { return nil }
        let hit = r.query?.pages?.values.first { page in
            let t = page.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.filter { t.contains($0) }.count * 2 >= words.count && !t.hasSuffix(".svg") && !t.hasSuffix(".pdf")
                && page.imageinfo?.first.flatMap { $0.extmetadata?.credit($0.descriptionurl) } != nil
        }
        guard let info = hit?.imageinfo?.first, let by = info.extmetadata?.credit(info.descriptionurl), let s = info.thumburl, let u = URL(string: s),
              let (data, _) = try? await URLSession.shared.data(from: u), let img = UIImage(data: data), img.size.width >= img.size.height else { return nil }
        return (img, by)
    }

    /// "pastadini.com", the way you'd say it.
    private static func name(of site: URL) -> String {
        let h = site.host()?.lowercased() ?? ""
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// Wikimedia writes the photographer as a scrap of web page: the words alone.
    nonisolated static func plain(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (a, b) in ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&#039;": "'", "&lt;": "<", "&gt;": ">", "&amp;": "&"].sorted(by: { $0.key > $1.key }) where a != "&amp;" { s = s.replacingOccurrences(of: a, with: b) }
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Crops to fill the requested size, so every thumbnail is the same shape.
    private static func fill(_ img: UIImage, _ size: CGSize) -> UIImage {
        let scale = max(size.width / img.size.width, size.height / img.size.height)
        let drawn = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let origin = CGPoint(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: origin, size: drawn)) }
    }
}

/// Whose turn it is to read a website. A spot you've opened goes straight ahead; pictures in lists go one at a time and hold
/// back while it does.
@MainActor private final class Turn {
    static let shared = Turn()
    private var ahead = 0, busy = false
    private var line: [CheckedContinuation<Void, Never>] = []
    func front() async { ahead += 1 }
    func wait() async {
        if !busy, ahead == 0 { busy = true; return }
        await withCheckedContinuation { line.append($0) }
    }
    func done(front: Bool) {
        if front { ahead -= 1 } else { busy = false }
        guard !busy, ahead == 0, !line.isEmpty else { return }
        busy = true
        line.removeFirst().resume()
    }
}

/// On wifi (or a cable), and not on Low Data.
private final class Net: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    var wifi: Bool { let p = monitor.currentPath; return p.status == .satisfied && !p.isExpensive && !p.isConstrained }
    var online: Bool { monitor.currentPath.status == .satisfied }
    init() { monitor.start(queue: .global(qos: .utility)) }
}

/// A place's picture: its photo, or where it is. Small ones carry its pin; big ones (`hero`) the street it's on, or its kind's
/// light when the words leave too little room for a map, for a card that writes the name itself. A picture that carries the name too is a SpotHero.
struct PlaceThumb: View {
    let place: Place
    var item: MKMapItem? = nil
    var size = CGSize(width: 160, height: 160)
    var corner: CGFloat = 14
    var hero = false
    /// Words sit on this picture from here down (0 is the top, 1 the foot): a photo is shaded for them, and the light keeps clear.
    var words: CGFloat? = nil
    /// Where the words really begin, when the caller has measured them: with no photo, the map of its street goes down to there.
    var street: CGFloat? = nil
    /// The kind in a small badge on the corner of a photo. Without a photo the picture already says it.
    var badge = false
    /// A big card: the photo on the spot's own website may show here, because this writes whose it is in its top corner.
    var credited = false
    /// The words over this follow the look when there's no photo, so the street under them does too.
    var bothLooks = false
    @State private var image: UIImage?
    /// We've looked on the phone. Until then the square is a breath of ink, so no colour flashes before a photo we already have.
    @State private var looked = false
    @Environment(\.noStreet) private var noStreet
    @Environment(\.colorScheme) private var scheme

    init(place: Place, item: MKMapItem? = nil, size: CGSize = CGSize(width: 160, height: 160), corner: CGFloat = 14, hero: Bool = false, words: CGFloat? = nil, street: CGFloat? = nil, badge: Bool = false, credited: Bool = false, bothLooks: Bool = false) {
        self.bothLooks = bothLooks; self.place = place; self.item = item; self.size = size; self.corner = corner; self.hero = hero; self.words = words; self.street = street; self.badge = badge; self.credited = credited
        let c = PlaceImages.shared.ready(place, size: size, credited: credited)
        _image = State(initialValue: c); _looked = State(initialValue: c != nil)
    }

    /// "Photo from pastadini.com", when the picture here is the spot's own.
    private var whose: String? {
        guard credited, image != nil else { return nil }
        #if DEBUG
        if Launch.has("-heroTheirs") { return String(localized: "Photo from \("example.com")") }
        #endif
        guard PlaceImages.shared.source(place, credited: true) == .website, let c = PlaceImages.shared.credit(place) else { return nil }
        return String(localized: "Photo from \(c.by)")
    }

    var body: some View {
        ZStack {
            if let image {
                Color.clear.overlay(Image(uiImage: image).resizable().scaledToFill())
                    .overlay { if let words { PhotoShade(from: words) } }
                    .overlay(alignment: .top) {
                        if let whose {
                            Text(whose).scaledFont(13, .medium, cap: 1.35).foregroundStyle(Ember.paper).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 24)
                                .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom))
                        }
                    }
                    .transition(.opacity)
            } else if hero {
                GeometryReader { g in
                    let end = (g.size.height * (street ?? words ?? 1)).rounded()
                    if !noStreet, place.hasStreet, g.size.width >= 160, end >= 68 {   // on a narrow tile the pin, Apple's name and friends' faces would be on top of each other
                        // Words in cream sit under it, so it's the street at night, whatever the mode.
                        VStack(spacing: 0) {
                            StreetMap(place: place).frame(height: end)
                            // On a plate (bothLooks) the plate itself shows: any colour of its own leaves a seam halfway down the card.
                            // Elsewhere a card's own ground, since the page's would leave it without edges.
                            if words != nil { bothLooks ? Color.clear : Theme.card }
                        }
                        .environment(\.colorScheme, words == nil || bothLooks ? scheme : .dark)
                    } else {
                    KindLight(kind: place.experience, words: words.map { CGRect(x: 0, y: g.size.height * $0, width: g.size.width * 0.9, height: g.size.height * (1 - $0)) })
                    }
                }
            } else if looked {
                PinTile(kind: place.experience)
            } else {
                Ember.wash
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        // Clipping hides the part of a photo that hangs over the edge, but it would still take taps meant for what's beside it.
        .contentShape(Rectangle())
        .overlay(alignment: .bottomTrailing) {
            if badge, image != nil {
                ExperienceIcon(experience: place.experience, color: Ember.ink).frame(width: 10, height: 10)
                    .frame(width: 20, height: 20).background(Theme.ground, in: Circle())
                    .offset(x: 5, y: 5)
            }
        }
        .task(id: place.id) {
            #if DEBUG
            // -heroTheirs: a made-up photo stands in for the spot's own; no website is asked.
            if credited, Launch.has("-heroTheirs"), PlaceImages.shared.source(place) != .own { image = HeroAlbum.madeUp(0); looked = true; return }
            #endif
            image = PlaceImages.shared.cached(place, size: size, credited: credited)
            looked = true
            let img = await PlaceImages.shared.image(for: place, item: item, size: size, credited: credited)
            guard img != nil, !Task.isCancelled else { return }
            withAnimation(Weight.fade) { image = img }
        }
        // Another screen, or another size, found its photo (or you picked a different cover).
        .onReceive(PlaceImages.shared.changed) { id in
            guard id == place.id else { return }
            Task {
                let img = await PlaceImages.shared.image(for: place, item: item, size: size, credited: credited)
                if img !== image { withAnimation(Weight.fade) { image = img } }
            }
        }
    }
}

/// A photo darkened for the words over it.
struct PhotoShade: View {
    var from: CGFloat = 0.5
    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0), location: max(0, from - 0.28)), .init(color: .black.opacity(0.5), location: min(0.96, from + 0.08)),
                               .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }
}

/// A spot's big picture with its name at the foot: the name shows at once under the street it's on, and if there's a real photo
/// it fades in with the name over it. The name is here, so it isn't written again under the picture.
struct SpotHero: View {
    let place: Place
    var item: MKMapItem? = nil
    var size = CGSize(width: 900, height: 1000)
    var detail: String? = nil
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    /// Your own photo of it, when the caller has it at full size.
    var own: UIImage? = nil
    var credited = false
    /// All your photos of it, by file, to swipe through: yours first, then the spot's own (or the other way round, when its
    /// photo is the cover you chose).
    var photos: [String] = []
    /// Told whether there's a real photo behind the words.
    var hasPhoto: Binding<Bool>? = nil
    /// The name's size, when the caller has a say, and room at its right.
    struct Steps { let photo: TypoStep, plain: TypoStep }
    var step: Steps? = nil
    var clearing: CGFloat = 0
    @State private var image: UIImage?
    /// The spot's own photo, looked for as well when yours comes first.
    @State private var second: UIImage?
    @State private var at = 0
    /// Any of the spot's own photo is in sight, so the line that says whose it is shows too.
    @State private var theirsInSight = false

    init(place: Place, item: MKMapItem? = nil, size: CGSize = CGSize(width: 900, height: 1000), detail: String? = nil, topInset: CGFloat = 0, bottomInset: CGFloat = 0,
         own: UIImage? = nil, credited: Bool = false, photos: [String] = [], hasPhoto: Binding<Bool>? = nil, step: Steps? = nil, clearing: CGFloat = 0) {
        self.place = place; self.item = item; self.size = size; self.detail = detail; self.topInset = topInset; self.bottomInset = bottomInset
        self.own = own; self.credited = credited; self.photos = photos; self.hasPhoto = hasPhoto; self.step = step; self.clearing = clearing
        _image = State(initialValue: PlaceImages.shared.ready(place, size: size, credited: credited))
    }

    /// The spot's photo under a name of its own, so that yours and theirs are both kept (PlaceImages keeps one for each place).
    private var beside: Place { var p = place; p.id += PlaceImages.beside; return p }
    private var pages: [HeroPage] {
        guard !photos.isEmpty else { return [] }
        let mine = photos.map { HeroPage(id: $0, theirs: nil) }
        if own != nil { return mine + (second.map { [HeroPage(id: "theirs", theirs: $0)] } ?? []) }
        let found = PlaceImages.shared.source(place, credited: credited) == .own ? nil : image
        return (found.map { [HeroPage(id: "theirs", theirs: $0)] } ?? []) + mine
    }

    var body: some View {
        let pages = self.pages
        ZStack {
            if !pages.isEmpty {
                let whose = theirsInSight ? credit : nil
                KindLightArt(place: place, detail: detail, topInset: topInset, bottomInset: bottomInset, album: HeroAlbum(pages: pages, first: own, at: $at, theirsInSight: $theirsInSight),
                             credit: whose, creditPage: whose == nil ? nil : page, step: step?.photo, clearing: clearing)
                    .transition(.opacity)
            } else if let shown = own ?? image {
                KindLightArt(place: place, detail: detail, topInset: topInset, bottomInset: bottomInset, photo: shown, credit: own == nil && credited ? credit : nil, creditPage: own == nil && credited ? page : nil, step: step?.photo, clearing: clearing)
                    .transition(.opacity)
            } else {
                KindLightArt(place: place, detail: detail, topInset: topInset, bottomInset: bottomInset, step: step?.plain, clearing: clearing).transition(.opacity)
            }
        }
        .onChange(of: own != nil || image != nil || !photos.isEmpty, initial: true) { _, on in withAnimation(Weight.fade) { hasPhoto?.wrappedValue = on } }
        .task(id: place.id + (item == nil ? "" : "+") + (own == nil ? "" : "own")) {
            guard own == nil else { return }
            // You just chose the spot's photo as the cover: what's here may still be cut from yours.
            if PlaceImages.shared.source(place) == .own { image = nil }
            if image == nil { image = PlaceImages.shared.cached(place, size: size, credited: credited) }
            let img = await PlaceImages.shared.image(for: place, item: item, size: size, open: true, credited: credited)
            guard img != nil, !Task.isCancelled else { return }
            withAnimation(Weight.fade) { image = img }
        }
        .task(id: "\(place.id)\(item != nil)\(own != nil)\(photos.isEmpty)") {
            #if DEBUG
            // -heroTheirs: a made-up photo stands in for the spot's own; no website is asked.
            if own != nil, !photos.isEmpty, Launch.has("-heroTheirs") { second = HeroAlbum.madeUp(0); return }
            #endif
            guard credited, own != nil, !photos.isEmpty else { second = nil; return }
            let img = await PlaceImages.shared.image(for: beside, item: item, size: size, open: true, credited: true)
            guard !Task.isCancelled, let img else { return }
            withAnimation(Weight.fade) { second = img }
        }
    }
    /// The place whose photo from elsewhere we're showing.
    private var lent: Place { own == nil ? place : beside }
    /// Whose photo it is, on the page itself: "Photo from pastadini.com", or who took it and the licence.
    private var credit: String? {
        #if DEBUG
        if own != nil, Launch.has("-heroTheirs") { return String(localized: "Photo from \("example.com")") }
        #endif
        guard let c = PlaceImages.shared.credit(lent) else { return nil }
        switch PlaceImages.shared.source(lent, credited: true) {
        case .website?: return String(localized: "Photo from \(c.by)")
        case .wikimedia?: return String(localized: "Photo: \(c.by), \(c.licence), cropped")
        default: return nil
        }
    }
    /// Where a tap on that goes: the place's site, or the photo's page on Wikimedia with the whole picture.
    private var page: URL? { credit == nil ? nil : PlaceImages.shared.credit(lent)?.page }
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
