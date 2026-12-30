import SwiftUI
import MapKit
import PhotosUI
import Vision
import UniformTypeIdentifiers

// MARK: - Bring your history: paste a Notes list or Google/Apple Maps links, drop in screenshots, or a Google Takeout file, and every
// place is matched on Apple Maps. All on the phone, free: Vision reads screenshots, MapKit does the matching.

/// One line someone gave us, before it's matched to a real place.
struct ImportCandidate: Identifiable, Hashable {
    let id = UUID()
    var query: String
    var near: CLLocationCoordinate2D?
    /// From a spreadsheet: the address as written, the kind of place (its sheet), your tier, the price, and whether you've been.
    var address: String?
    var kind: Experience?
    var tier: ListTier?
    var price: String?
    var been: Bool?
    /// From Beli: the score's verdict, and where it sat in the Beli list (best first).
    var verdict: Rating?
    var order: Int?
    /// Beli's own score, shown next to the verdict it becomes.
    var score: Double?
    /// From Google Maps Timeline or Swarm: the days you were there (date and hour only), and only a restaurant, café or bar
    /// counts as a match.
    var stamps: [ImportStamp] = []
    var foodOnly = false
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum HistoryImport {
    static let maxLines = 200

    // MARK: Reading text

    /// Words from app screens (Notes, Google Maps, Apple Maps, Instagram) that are never a place.
    private static let noise: Set<String> = [
        "saved", "share", "directions", "open", "closed", "opens", "closes", "open now", "add note", "note", "notes",
        "reviews", "edit", "follow", "following", "places", "place", "search", "list", "lists", "want to go", "favourites",
        "favorites", "starred places", "labeled", "visited", "done", "back", "more", "menu", "call", "website", "start",
        "save", "today", "yesterday", "restaurants", "cafes", "cafés", "bars", "food", "coffee", "drinks", "to try",
        "been", "map", "maps", "google maps", "explore", "go", "you", "contribute", "updates", "new list", "sort",
        // Apple Maps: Library, Places and Guides.
        "library", "guides", "guide", "my guides", "new guide", "edit guide", "share guide", "add places", "add a place",
        "pinned", "recents", "recently viewed", "see all", "apple maps", "routes", "saved places", "my places", "home", "work",
        "collections", "add", "cancel", "share place", "add to guide", "report an issue",
    ]

    /// Turns pasted text or text read off screenshots into place names: one per line, without bullets, ticks,
    /// numbering, ratings, prices and opening hours.
    static func candidates(fromText text: String) -> [ImportCandidate] {
        var out: [ImportCandidate] = [], seen = Set<String>()
        for raw in text.components(separatedBy: .newlines) {
            for piece in raw.components(separatedBy: CharacterSet(charactersIn: ";|")) {
                guard let c = clean(piece) else { continue }
                let key = c.lowercased()
                // A map link also says exactly where the place is, which makes the match far surer.
                let near = piece.contains("google.") ? coordinate(inMapsURL: piece) : coordinate(inAppleMapsURL: piece)
                if seen.insert(key).inserted { out.append(ImportCandidate(query: c, near: near)) }
                if out.count >= maxLines { return out }
            }
        }
        return out
    }

    static func clean(_ line: String) -> String? {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // A Google Maps or Apple Maps link carries the name.
        if let name = nameFromMapsURL(s) ?? nameFromAppleMapsURL(s) { return name }
        if s.lowercased().hasPrefix("http") || s.contains("www.") { return nil }
        // Emoji and symbols out.
        s = String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
            !(u.properties.isEmojiPresentation || (u.properties.isEmoji && u.value > 0x2000)) && u.value != 0xFE0F
        }))
        // Bullets, ticks, checkboxes and numbering at the start: "- ", "• ", "1. ", "12) ", "[x] ".
        s = s.replacingOccurrences(of: #"^\s*(\[[ xX✓]?\]|[-–—*•·▪◦○●☐☑✓✔>]+|\d{1,3}[.)\]:]|\(\d{1,3}\))\s*"#, with: "", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // A section header ("Cafés in London:") isn't a place.
        if s.hasSuffix(":") { return nil }
        // Keep the name, drop what follows a dash or bracket when that's a note ("Burnt Ends - get the sanger").
        for sep in [" - ", " – ", " — ", " (", ": ", " // ", " | "] {
            if let r = s.range(of: sep) {
                let head = String(s[..<r.lowerBound]), tail = String(s[r.upperBound...])
                let tailWords = tail.split(separator: " ").count
                // A short tail is usually an area ("Burnt Ends - Dempsey"), which helps the match.
                s = tailWords <= 2 && !tail.contains(where: \.isNumber) ? head + " " + tail.trimmingCharacters(in: CharacterSet(charactersIn: ")")) : head
                break
            }
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).subtracting(CharacterSet(charactersIn: "&'")))
        let lower = s.lowercased()
        guard s.count >= 3, s.count <= 60, s.contains(where: \.isLetter) else { return nil }
        if noise.contains(lower) { return nil }
        // Google Maps list rows: ratings, review counts, price, hours, distance, "Restaurant · Tiong Bahru".
        // A name can start with a number too ("3 Fils", "11 Madison Park"): only a bare number, a count or a street address goes.
        if lower.range(of: #"^\d[\d.,:/+-]*$|^\d[\d.,]*\+?\s*(k|reviews?|places?|spots?|saved|photos?|people|friends?|followers?|items?|results?|lists?|stars?|hours?|hrs?|mins?|minutes?|days?|weeks?|months?|years?)\b|^\d+[a-z]?([-/]\d+)?,?\s.*\b(st|street|rd|road|ave|avenue|blvd|boulevard|dr|drive|ln|lane|way|sq|square|crescent|terrace|marg|nagar)\b\.?$"#, options: .regularExpression) != nil { return nil }
        if lower.range(of: #"★|\(\d[\d,.]*\)|\$\$|·|\d+\s?(km|mi|m|min)\b|\b\d{1,2}(:\d{2})?\s?(am|pm)\b|^(open|closed|opens|closes)\b"#, options: .regularExpression) != nil { return nil }
        // Phone status bar, times, percentages.
        if lower.range(of: #"^\d{1,2}:\d{2}$|%$"#, options: .regularExpression) != nil { return nil }
        // Sentences are notes, not names.
        if s.split(separator: " ").count > 7 { return nil }
        return s
    }

    /// google.com/maps/place/Burnt+Ends/... → "Burnt Ends"
    static func nameFromMapsURL(_ s: String) -> String? {
        guard s.contains("google."), s.contains("/maps/"),
              let r = s.range(of: #"/maps/(place|search)/([^/@?]+)"#, options: .regularExpression) else { return nil }
        let part = String(s[r]).components(separatedBy: "/").last ?? ""
        let name = part.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? part
        return name.count >= 2 ? name : nil
    }

    /// "@1.2834,103.8607" or "!3d1.2834!4d103.8607" in a Google Maps link.
    static func coordinate(inMapsURL s: String) -> CLLocationCoordinate2D? {
        for pattern in [#"!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)"#, #"@(-?\d+\.\d+),(-?\d+\.\d+)"#] {
            guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let a = Range(m.range(at: 1), in: s).flatMap({ Double(s[$0]) }), let b = Range(m.range(at: 2), in: s).flatMap({ Double(s[$0]) }) else { continue }
            return .init(latitude: a, longitude: b)
        }
        return nil
    }

    // MARK: Apple Maps links

    private static let appleLink = try! NSRegularExpression(pattern: #"https?://(www\.)?maps\.apple(\.com)?/[^\s<>"]*"#, options: .caseInsensitive)

    /// Every Apple Maps link in some text: maps.apple.com/… and the short maps.apple/p/… ones.
    static func appleMapsLinks(in text: String) -> [String] {
        let ns = text as NSString
        return appleLink.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}'\""))
        }
    }

    private static func appleMapsComponents(_ s: String) -> URLComponents? {
        guard let link = appleMapsLinks(in: s).first, let u = URL(string: link),
              u.host?.lowercased().hasSuffix("maps.apple.com") == true else { return nil }
        return URLComponents(url: u, resolvingAgainstBaseURL: false)
    }

    /// maps.apple.com/place?name=Burnt%20Ends&coordinate=… (or the older ?q=Burnt+Ends&ll=…) → "Burnt Ends"
    static func nameFromAppleMapsURL(_ s: String) -> String? {
        guard let items = appleMapsComponents(s)?.queryItems else { return nil }
        for key in ["name", "q", "query"] {
            guard let v = items.first(where: { $0.name == key })?.value?
                .replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
            // A bare "1.28,103.84" isn't a name.
            if v.count >= 2, v.contains(where: \.isLetter) { return v }
        }
        return nil
    }

    /// "coordinate=1.2834,103.8607" (or ll, center, sll) in an Apple Maps link.
    static func coordinate(inAppleMapsURL s: String) -> CLLocationCoordinate2D? {
        guard let items = appleMapsComponents(s)?.queryItems else { return nil }
        for key in ["coordinate", "ll", "center", "sll"] {
            guard let v = items.first(where: { $0.name == key })?.value else { continue }
            let n = v.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if n.count >= 2, abs(n[0]) <= 90, abs(n[1]) <= 180, n[0] != 0 || n[1] != 0 { return .init(latitude: n[0], longitude: n[1]) }
        }
        return nil
    }

    /// Apple Maps links that need a trip to Apple before they say which place they are: short links
    /// (maps.apple/p/…), and full links that carry only a place ID.
    static func appleMapsLinksToOpen(in text: String) -> [String] {
        Array(Set(appleMapsLinks(in: text).filter { nameFromAppleMapsURL($0) == nil } + googleLinksToOpen(in: text))).sorted { $0.count > $1.count }
    }

    private static let googleLink = try! NSRegularExpression(pattern: #"https?://(maps\.app\.goo\.gl|goo\.gl/maps|maps\.google\.[a-z.]+|(www\.)?google\.[a-z.]+/maps)[^\s<>"]*"#, options: .caseInsensitive)

    /// Google Maps links that don't say their place's name until they're opened: the short ones its Share button copies.
    private static func googleLinksToOpen(in text: String) -> [String] {
        let ns = text as NSString
        return googleLink.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
            .filter { nameFromMapsURL($0) == nil }
    }

    /// Turns each of those links into a full one with the place's name and spot in it, so it reads like any other line.
    /// Only the link's own maker is asked: the short link's redirect, then Apple Maps for an Apple place's name.
    static func openAppleMapsLinks(_ links: [String]) async -> [String: String] {
        var out: [String: String] = [:]
        for link in links.prefix(maxLines) {
            var full = link
            if let u = URL(string: link), MapsLink.isGoogle(u) {
                let found = await MapsLink.read(link)
                if let name = found.name?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                    out[link] = "https://www.google.com/maps/place/" + name + (found.coord.map { "/@\($0.latitude),\($0.longitude)" } ?? "")
                }
                continue
            }
            if let u = URL(string: link), u.host?.lowercased() == "maps.apple", let long = await redirectTarget(of: u) {
                full = long.absoluteString
            }
            if nameFromAppleMapsURL(full) == nil, let named = await namedLink(forPlaceIn: full) { full = named }
            if full != link { out[link] = full }
        }
        return out
    }

    /// Stops at the first redirect, so we read where a short link points without loading the page.
    private final class FirstHop: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static func redirectTarget(of url: URL) async -> URL? {
        let req = URLRequest(url: url, timeoutInterval: 8)
        guard let (_, resp) = try? await URLSession.shared.data(for: req, delegate: FirstHop()),
              let http = resp as? HTTPURLResponse, (300..<400).contains(http.statusCode),
              let loc = http.value(forHTTPHeaderField: "Location") else { return nil }
        return URL(string: loc, relativeTo: url)?.absoluteURL
    }

    /// A link with only "place-id=I…" → the same place as maps.apple.com/place?name=…&coordinate=…
    private static func namedLink(forPlaceIn link: String) async -> String? {
        guard let raw = appleMapsComponents(link)?.queryItems?.first(where: { $0.name == "place-id" })?.value,
              let id = MKMapItem.Identifier(rawValue: raw),
              let item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem,
              let name = item.name else { return nil }
        let p = item.placemark.coordinate
        var c = URLComponents()
        c.scheme = "https"; c.host = "maps.apple.com"; c.path = "/place"
        c.queryItems = [.init(name: "name", value: name), .init(name: "coordinate", value: "\(p.latitude),\(p.longitude)"),
                        .init(name: "place-id", value: raw)]
        return c.string
    }

    // MARK: Google Takeout

    /// A Google Takeout export: a saved list (CSV: Title, Note, URL…) or starred places (GeoJSON).
    static func candidates(fromFile data: Data, name: String) -> [ImportCandidate] {
        if name.lowercased().hasSuffix(".json") || name.lowercased().hasSuffix(".geojson"),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let features = obj["features"] as? [[String: Any]] {
            return features.prefix(maxLines).compactMap { f in
                let props = f["properties"] as? [String: Any] ?? [:]
                let loc = props["location"] as? [String: Any] ?? [:]
                let title = (loc["name"] as? String) ?? (props["Title"] as? String) ?? (props["name"] as? String)
                    ?? (props["google_maps_url"] as? String).flatMap(nameFromMapsURL)
                guard let title, !title.isEmpty else { return nil }
                var near: CLLocationCoordinate2D?
                if let c = (f["geometry"] as? [String: Any])?["coordinates"] as? [Double], c.count >= 2, c[0] != 0 || c[1] != 0 {
                    near = .init(latitude: c[1], longitude: c[0])
                }
                return ImportCandidate(query: title, near: near)
            }
        }
        let text = String(decoding: data, as: UTF8.self)
        let rows = csvRows(text)
        guard let header = rows.first?.map({ $0.lowercased() }), header.contains("title") || header.contains("url") else {
            return candidates(fromText: text)
        }
        let ti = header.firstIndex(of: "title"), ui = header.firstIndex(of: "url")
        var out: [ImportCandidate] = [], seen = Set<String>()
        for r in rows.dropFirst() {
            let url = ui.flatMap { $0 < r.count ? r[$0] : nil } ?? ""
            let title = ti.flatMap { $0 < r.count ? r[$0] : nil }?.trimmingCharacters(in: .whitespaces)
            guard let name = (title?.isEmpty == false ? title : nil) ?? nameFromMapsURL(url) else { continue }
            if seen.insert(name.lowercased()).inserted { out.append(ImportCandidate(query: name, near: coordinate(inMapsURL: url))) }
            if out.count >= maxLines { break }
        }
        return out
    }

    static func csvRows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var it = Array(text).makeIterator(), pending: Character? = nil
        while let ch = pending ?? it.next() {
            pending = nil
            if quoted {
                if ch == "\"" {
                    if let n = it.next() { if n == "\"" { field.append("\"") } else { quoted = false; pending = n } } else { quoted = false }
                } else { field.append(ch) }
            } else if ch == "\"" { quoted = true }
            else if ch == "," { row.append(field); field = "" }
            else if ch == "\n" || ch == "\r\n" || ch == "\r" { row.append(field); field = ""; if row.contains(where: { !$0.isEmpty }) { rows.append(row) }; row = [] }
            else { field.append(ch) }
        }
        row.append(field)
        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
        return rows
    }

    // MARK: Screenshots

    /// Reads every screenshot on the phone with Vision, top to bottom.
    static func read(_ images: [UIImage]) async -> String {
        await Task.detached(priority: .userInitiated) {
            var lines: [String] = []
            for img in images {
                guard let cg = img.cgImage else { continue }
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = true
                try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([req])
                let obs = (req.results ?? []).sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
                // Small grey text (addresses, ratings) is usually under the name; keep the bigger lines.
                let heights = obs.map(\.boundingBox.height).sorted()
                let median = heights.isEmpty ? 0 : heights[heights.count / 2]
                for o in obs where o.boundingBox.height >= median * 0.8 {
                    if let s = o.topCandidates(1).first?.string { lines.append(s) }
                }
            }
            return lines.joined(separator: "\n")
        }.value
    }

    // MARK: Beli

    /// Beli's own screen words: tabs, filters and headers, never a place.
    private static let beliNoise: Set<String> = [
        "been", "want to try", "recs", "recommendations", "lists", "list", "feed", "search", "profile", "leaderboard", "your lists",
        "reservations", "reserve", "map", "filter", "filters", "sort", "city", "cuisine", "price", "score", "share", "restaurants",
        "bars", "bakeries", "coffee & tea", "coffee and tea", "dessert", "members", "member", "followers", "following", "add",
        "see all", "rank", "ranked", "beli", "edit", "done", "cancel", "trending", "nearby", "notifications", "activity",
        "your rankings", "my lists", "all", "open now", "friends", "you", "home",
    ]

    /// Beli's 0 to 10 score as a Chili verdict.
    static func verdict(beliScore s: Double) -> Rating {
        switch s {
        case 9.0...: .obsessed
        case 8.0..<9.0: .goBack
        case 6.7..<8.0: .solid
        case 3.4..<6.7: .meh
        default: .never
        }
    }

    /// "8.7", "10.0", "8,7": a Beli score.
    static func beliScore(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard t.range(of: #"^(10(\.0)?|\d\.\d)$"#, options: .regularExpression) != nil, let v = Double(t), v >= 0, v <= 10 else { return nil }
        return v
    }

    /// Screenshots of Beli's Been or Want to try list, in the order picked: each row's name, and the score on its right.
    /// The small "cuisine · area" line under a name and Beli's own tabs are left out; a row seen on two overlapping
    /// screenshots comes in once.
    static func readBeli(_ images: [UIImage]) async -> [ImportCandidate] {
        await Task.detached(priority: .userInitiated) {
            var out: [ImportCandidate] = [], seen = Set<String>()
            for img in images {
                guard let cg = img.cgImage else { continue }
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = false
                try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([req])
                let obs = (req.results ?? []).compactMap { o -> (String, CGRect)? in
                    o.topCandidates(1).first.map { ($0.string, o.boundingBox) }
                }
                .sorted { $0.1.midY > $1.1.midY }
                let scores = obs.compactMap { t, b in b.minX > 0.55 ? beliScore(t).map { ($0, b.midY) } : nil }
                let heights = obs.map(\.1.height).sorted()
                let median = heights.isEmpty ? 0 : heights[heights.count / 2]
                // The status bar and Beli's header sit in the top tenth; tabs in the bottom tenth.
                let names = obs.filter { t, b in
                    guard b.midY < 0.92, b.midY > 0.08, b.minX < 0.6, b.height >= median * 0.85 else { return false }
                    if t.contains("·") || t.contains("|") || t.contains("•") || t.contains("$") { return false }
                    return !beliNoise.contains(t.lowercased().trimmingCharacters(in: .whitespaces))
                }
                for (t, b) in names {
                    guard let name = clean(t), !beliNoise.contains(name.lowercased()) else { continue }
                    guard seen.insert(name.lowercased()).inserted else { continue }
                    // The score is level with the name, give or take a line.
                    let score = scores.min { abs($0.1 - b.midY) < abs($1.1 - b.midY) }.flatMap { abs($0.1 - b.midY) < 0.05 ? $0.0 : nil }
                    var c = ImportCandidate(query: name)
                    c.verdict = score.map(verdict(beliScore:))
                    c.score = score
                    c.order = out.count
                    out.append(c)
                    if out.count >= maxLines * 2 { return out }
                }
            }
            return out
        }.value
    }

    /// A CSV from Beli or a sheet copied from it: name, score and city columns, in rank order.
    static func beliRows(_ rows: [[String]]) -> [ImportCandidate]? {
        guard let head = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }),
              let n = head.firstIndex(where: { ["name", "restaurant", "place", "title"].contains($0) }),
              let s = head.firstIndex(where: { ["score", "rating", "beli score", "your score"].contains($0) }) else { return nil }
        let city = head.firstIndex(where: { ["city", "location", "area", "neighborhood", "neighbourhood"].contains($0) })
        var out: [ImportCandidate] = []
        for r in rows.dropFirst() where r.indices.contains(n) {
            let name = r[n].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let where_ = city.flatMap { r.indices.contains($0) ? r[$0].trimmingCharacters(in: .whitespaces) : nil } ?? ""
            var c = ImportCandidate(query: where_.isEmpty ? name : "\(name) \(where_)")
            c.score = r.indices.contains(s) ? beliScore(r[s]) : nil
            c.verdict = c.score.map(verdict(beliScore:))
            // A row with no score is on the Want to try list.
            c.been = c.verdict != nil
            c.order = out.count
            out.append(c)
        }
        return out.isEmpty ? nil : out
    }

    // MARK: Matching

    /// The best Apple Maps match for a line, and a few others to pick from.
    static func match(_ c: ImportCandidate, around region: MKCoordinateRegion?) async -> [MKMapItem] {
        var items = await search(c.query, near: c.near, region: region)
        // An address makes it surer: when none of the matches is at the postcode (or on the street) you wrote,
        // search again with it and put the one that is there first.
        if let address = c.address, !address.isEmpty, !items.contains(where: { at(address, $0) }) {
            let hint = postcode(in: address) ?? street(in: address)
            if let hint {
                let more = await search("\(c.query) \(hint)", near: c.near, region: region)
                items = more.filter { at(address, $0) } + items + more.filter { !at(address, $0) }
            }
        }
        var seen = Set<String>()
        items = items.filter { seen.insert("\($0.name ?? "")|\($0.placemark.coordinate.latitude)|\($0.placemark.coordinate.longitude)").inserted }
        return rank(items, for: c)
    }

    private static func search(_ q: String, near: CLLocationCoordinate2D?, region: MKCoordinateRegion?) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.resultTypes = .pointOfInterest
        if let near { request.region = MKCoordinateRegion(center: near, latitudinalMeters: 600, longitudinalMeters: 600) }
        else if let region { request.region = region }
        for attempt in 0..<4 {
            do {
                return try await MKLocalSearch(request: request).start().mapItems
            } catch let e as MKError where e.code == .loadingThrottled {
                try? await Task.sleep(for: .seconds(3 * (attempt + 1)))
            } catch { return [] }
        }
        return []
    }

    /// A six-digit (or five-digit) postcode, the surest part of an address.
    static func postcode(in address: String) -> String? {
        address.range(of: #"\b\d{5,6}\b"#, options: .regularExpression).map { String(address[$0]) }
    }

    /// "7 Dempsey Rd, #01-02, Singapore 249671" → "7 Dempsey Rd".
    static func street(in address: String) -> String? {
        let first = address.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return first.count >= 4 && first.rangeOfCharacter(from: .letters) != nil ? first : nil
    }

    /// Is this match at the address written down? By postcode, or failing that the street.
    static func at(_ address: String, _ item: MKMapItem) -> Bool {
        let there = (item.placemark.title ?? "").lowercased()
        if let pc = postcode(in: address) { return there.contains(pc) }
        guard let st = street(in: address)?.lowercased() else { return false }
        let words = st.split(separator: " ").filter { $0.count > 2 && Int($0) == nil }
        return !words.isEmpty && words.allSatisfy { there.contains($0) }
    }

    private static func rank(_ items: [MKMapItem], for c: ImportCandidate) -> [MKMapItem] {
        let food: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket]
        let kindCats: Set<MKPointOfInterestCategory> = switch c.kind {
        case .coffee: [.cafe, .bakery]
        case .bar: [.nightlife, .brewery, .winery]
        case .restaurant: [.restaurant]
        case nil: []
        }
        func score(_ i: MKMapItem) -> Double {
            var s = similarity(c.query, i.name ?? "")
            if let cat = i.pointOfInterestCategory { s += food.contains(cat) ? 0.15 : 0; s += kindCats.contains(cat) ? 0.1 : 0 }
            if let a = c.address, at(a, i) { s += 0.6 }
            return s
        }
        return items.map { ($0, score($0)) }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
    }

    /// The whole name is the same: sure enough to tick for you. "Marina" isn't "Marina Social".
    static func sameName(_ typed: String, _ i: MKMapItem) -> Bool {
        NameMatch.same(typed, i.name ?? "", area: [i.placemark.locality, i.placemark.subLocality, i.placemark.administrativeArea].compactMap(\.self))
    }

    /// 0…1: how much of the typed name the match covers.
    static func similarity(_ q: String, _ name: String) -> Double {
        func words(_ s: String) -> Set<String> {
            Set(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 && !["the", "and", "cafe", "bar", "restaurant"].contains($0) })
        }
        let a = words(q), b = words(name)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(min(a.count, b.count))
    }
}

// MARK: - Spots you've been to and haven't rated yet

@MainActor
final class RateQueue: ObservableObject {
    static let shared = RateQueue()
    @Published private(set) var places: [Place] = [] { didSet { save() } }
    /// From Timeline or Swarm: the days you were at a place, so one verdict logs each of them on its own day.
    @Published private(set) var stamps: [String: [ImportStamp]] = [:] { didSet { saveStamps() } }
    private static let key = "rateQueue.v1"
    private static let stampsKey = "rateQueue.stamps.v1"

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let p = try? JSONDecoder().decode([Place].self, from: d) { places = p }
        if let d = UserDefaults.standard.data(forKey: Self.stampsKey), let s = try? JSONDecoder().decode([String: [ImportStamp]].self, from: d) { stamps = s }
    }
    private func save() { if let d = try? JSONEncoder().encode(places) { UserDefaults.standard.set(d, forKey: Self.key) } }
    private func saveStamps() { if let d = try? JSONEncoder().encode(stamps) { UserDefaults.standard.set(d, forKey: Self.stampsKey) } }

    func add(_ ps: [Place]) {
        let have = Set(places.map(\.id))
        places += ps.filter { !have.contains($0.id) }
    }
    func add(_ p: Place, days: [ImportStamp]) {
        add([p])
        if !days.isEmpty { stamps[p.id] = TimelineImport.merge(stamps[p.id] ?? [], days) }
    }
    func remove(_ p: Place) { places.removeAll { $0.id == p.id }; stamps[p.id] = nil }
    /// Logged from its photos: that day is done, and the place goes once none are left.
    func answered(_ p: Place, on day: Date) {
        guard var days = stamps[p.id] else { return }
        days.removeAll { Calendar.current.isDate($0.day, inSameDayAs: day) }
        if days.isEmpty { remove(p) } else { stamps[p.id] = days }
    }
    /// Sign-out: these were the last person's imports.
    func wipe(parkFor id: String? = nil) {
        if !places.isEmpty { Parked.putBit(places, "rate", for: id); Parked.putBit(stamps, "rate.stamps", for: id) }
        places = []; stamps = [:]
    }
    func back(for id: String) {
        guard let p = Parked.takeBit([Place].self, "rate", for: id) else { return }
        add(p)
        let s = Parked.takeBit([String: [ImportStamp]].self, "rate.stamps", for: id) ?? [:]
        stamps = stamps.merging(s) { TimelineImport.merge($0, $1) }
    }
}

// MARK: - The import screen

struct ImportHistoryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var queue = RateQueue.shared
    /// Opened from "Coming from Beli?": Beli first, its how-to open.
    var startWithBeli = false
    /// A Timeline, Swarm or list file shared to Chili or opened in it: straight into matching.
    var file: URL? = nil
    @State private var beliHelp = false
    #if !APPCLIP
    @ObservedObject private var past = PastFinds.shared
    @State private var pastPhotos = false
    #endif

    enum Step { case source, matching, review, done }
    enum Kind: String, CaseIterable { case been = "Been", want = "Want to try" }

    struct Row: Identifiable {
        let id = UUID()
        var candidate: ImportCandidate
        var options: [MKMapItem]
        var pick: Int
        var on: Bool
        var kind: Kind
        /// A Timeline stop with several places around it: we ask which, and nothing is added until you say.
        var asking = false
        var place: Place? {
            guard options.indices.contains(pick) else { return nil }
            var p = Place(item: options[pick])
            // Your sheet knows better than Apple's category: a bar on the Bars tab is a bar.
            if let k = candidate.kind { p.experience = k }
            if p.price.isEmpty, let pr = candidate.price { p.price = pr }
            return p
        }
    }

    @State private var step: Step = .source
    @State private var text = ""
    /// Parsed once per change to the text, not three times every render.
    @State private var parsed: [ImportCandidate] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    /// The screenshots are of Beli: read rows and scores, not just names.
    @State private var fromBeli = false
    @State private var beliItems: [PhotosPickerItem] = []
    @State private var importingFile = false
    @State private var reading = false
    @State private var kind: Kind = .been
    /// The list has both: you sort each place in the review.
    @State private var mixed = false
    @State private var rows: [Row] = []
    @State private var missed: [String] = []
    @State private var progress = 0
    @State private var total = 0
    @State private var added = (been: 0, want: 0)
    /// Came with a verdict (a Beli score) and went straight onto the map.
    @State private var ranked = 0
    /// The first few that landed, for the done screen: the place, and what it became.
    @State private var landed: [(place: Place, note: String)] = []
    /// This list came from Beli (screenshots or its CSV): the title says so.
    @State private var beli = false
    @State private var seeRanking = false
    @State private var taps = 0
    @State private var rating = false
    /// Apple Maps short links being opened, and the ones already tried (so a dead link isn't retried on every keystroke).
    @State private var openingLinks = false
    @State private var triedLinks = Set<String>()
    /// Why a file couldn't be read.
    @State private var fileNote: String?
    /// The app a file came from ("Google Maps", "Swarm"), for the title; and a big file being read.
    @State private var fromApp: String?
    @State private var readingFile = false
    /// Timeline or Swarm stops with no restaurant, café or bar there: home, work, the gym.
    @State private var notFood = 0
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .source: source
                case .matching: matching
                case .review: review
                case .done: done
                }
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle(step == .source ? "Bring your history" : beli ? "From Beli" : fromApp.map { "From \($0)" } ?? "Bring your history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(step == .done ? "Done" : "Cancel") { taps += 1; dismiss() } }
                if step == .review { ToolbarItem(placement: .primaryAction) { reviewMenu } }
            }
            .navigationDestination(isPresented: $seeRanking) { MySpotsView(order: .ranked, kind: nil) }
            .appDestinations()
            .sensoryFeedback(.selection, trigger: taps)
            .fileImporter(isPresented: $importingFile, allowedContentTypes: [.commaSeparatedText, .json, .plainText, UTType(filenameExtension: "geojson") ?? .json,
                                                                         UTType(filenameExtension: "xlsx") ?? .spreadsheet, .spreadsheet]) { r in
                guard case .success(let url) = r else { return }
                load(url)
            }
            // Shared from Files, Mail or Google Maps, or opened in Chili.
            .task { if let file { load(file) } }
            .onChange(of: beliItems) { _, items in
                guard !items.isEmpty else { return }
                fromBeli = true
                pickerItems = items
                beliItems = []
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                reading = true
                Task {
                    var imgs: [UIImage] = []
                    for i in items { if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d) { imgs.append(img) } }
                    if fromBeli {
                        let c = await HistoryImport.readBeli(imgs)
                        beli = !c.isEmpty
                        reading = false
                        pickerItems = []
                        // Scores mean Been; no scores is the Want to try list.
                        if !c.isEmpty { kind = c.contains { $0.verdict != nil } ? .been : .want; mixed = false }
                        fromBeli = false
                        if c.isEmpty { fileNote = String(localized: "Couldn't read a Beli list in those. Pick screenshots of Been or Want to try.") }
                        start(c)
                        return
                    }
                    let t = await HistoryImport.read(imgs)
                    reading = false
                    pickerItems = []
                    start(HistoryImport.candidates(fromText: t))
                }
            }
            .fullScreenCover(isPresented: $rating, onDismiss: { dismiss() }) { QuickRateView() }
            #if !APPCLIP
            .sheet(isPresented: $pastPhotos) { PastPhotosView().environmentObject(store) }
            #endif
            .onChange(of: text) { _, t in openAppleLinks(t) }
            #if DEBUG
            // Screenshots and testing: -import -importFile /path/to/list.xlsx opens straight into the review.
            .task {
                if Launch.once("-importFile"), let path = Launch.value("-importFile"),
                   let d = try? Data(contentsOf: URL(fileURLWithPath: path)) { openFile(d, name: path) }
                #if !APPCLIP
                // -import -pastDemo: three made-up nights waiting for an answer. -import -pastPhotos: the start of it.
                if Launch.once("-pastDemo") { past.seedDemo(store.wantToGo.count >= 5 ? store.wantToGo : store.places); pastPhotos = true }
                if Launch.once("-pastFolder"), let path = Launch.value("-pastFolder") { await past.check(folder: URL(fileURLWithPath: path)); pastPhotos = true }
                if Launch.once("-pastPhotos") { past.wipe(); pastPhotos = true }
                #endif
            }
            #endif
        }
        .sessionErrors()
    }

    private func load(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { fileNote = String(localized: "Couldn't open that file. Try saving it to Files first."); return }
        // A copy iOS made for us when the file was shared in: ours to tidy away.
        if url.path.contains("/Documents/Inbox/") || url.path.contains("/tmp/") { try? FileManager.default.removeItem(at: url) }
        openFile(data, name: url.lastPathComponent)
    }

    /// A spreadsheet (Excel, or a CSV with columns like Price and Classification) comes in with its tiers; a Timeline or Swarm
    /// export with its days; anything else as before.
    private func openFile(_ data: Data, name: String) {
        let lower = name.lowercased()
        fromApp = nil
        if lower.hasSuffix(".json") {
            // Timeline files run to tens of megabytes: read off the main thread.
            readingFile = true
            Task {
                let read = await Task.detached(priority: .userInitiated) { () -> (TimelineImport.Source, [ImportCandidate], Int)? in
                    guard let (src, stops) = TimelineImport.stops(json: data) else { return nil }
                    return (src, TimelineImport.candidates(stops), stops.count)
                }.value
                readingFile = false
                guard let (src, list, n) = read else { start(HistoryImport.candidates(fromFile: data, name: name)); return }
                guard !list.isEmpty else {
                    fileNote = n == 0 ? String(localized: "No visits in that file. Check it's the Timeline export, not your saved places.") : nil
                    return
                }
                startTimeline(list, from: src)
            }
            return
        }
        if lower.hasSuffix(".xlsx") {
            let c = SheetImport.candidates(sheets: SheetImport.sheets(xlsx: data))
            guard !c.isEmpty else { fileNote = String(localized: "Couldn't read that spreadsheet. Try File, Download as, CSV, then pick that."); return }
            mixed = true; fileNote = nil
            start(c); return
        }
        if lower.hasSuffix(".csv") {
            let rows = HistoryImport.csvRows(String(decoding: data, as: UTF8.self))
            // Name and score columns: a Beli list, scores and order kept.
            if let list = HistoryImport.beliRows(rows) {
                mixed = list.contains { $0.been == false }; fileNote = nil; beli = true
                start(list); return
            }
            // Swarm's checkins: a venue, where it is and when.
            if let stops = TimelineImport.stops(csv: rows) {
                startTimeline(TimelineImport.candidates(stops), from: .swarm); return
            }
            if SheetImport.looksLikeSheet(rows) {
                mixed = true; fileNote = nil
                start(SheetImport.candidates(rows: rows, sheet: name)); return
            }
        }
        start(HistoryImport.candidates(fromFile: data, name: name))
    }

    private func startTimeline(_ list: [ImportCandidate], from src: TimelineImport.Source) {
        guard !list.isEmpty else { return }
        fromApp = src == .timeline ? "Google Maps" : "Swarm"
        beli = false; mixed = false; kind = .been; fileNote = nil
        start(list)
    }

    /// Pasted Apple Maps links (short ones especially) are swapped for links that carry the place's name.
    private func openAppleLinks(_ t: String) {
        let todo = HistoryImport.appleMapsLinksToOpen(in: t).filter { !triedLinks.contains($0) }
        guard !openingLinks, !todo.isEmpty else { return }
        openingLinks = true
        triedLinks.formUnion(todo)
        Task {
            let swaps = await HistoryImport.openAppleMapsLinks(todo)
            for (from, to) in swaps.sorted(by: { $0.key.count > $1.key.count }) { text = text.replacingOccurrences(of: from, with: to) }
            openingLinks = false
            openAppleLinks(text)   // anything pasted while we were busy
        }
    }

    // MARK: 1. Where from

    private var source: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(startWithBeli ? "Your Beli list, ranked." : "Your whole map, on day one.").typo(.title).foregroundStyle(Theme.ink)
                    Text(startWithBeli ? "Screenshot your Been list in Beli as you scroll, then pick the screenshots. Your scores and order come with them."
                                       : "Paste the list you keep in Notes or links from Apple Maps, or screenshot your Google or Apple Maps lists. We find every place on the map, you tick the right ones.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                }
                if startWithBeli { beliTile; beliHowTo }

                // Ask once, up front, what the list is. A mixed list gets sorted place by place in the review.
                VStack(alignment: .leading, spacing: 8) {
                    Text("What's on this list?").typo(.group).foregroundStyle(Theme.ink)
                    HStack(spacing: 8) {
                        kindChoice(String(localized: "Been there"), "fork.knife", on: !mixed && kind == .been) { kind = .been; mixed = false }
                        kindChoice(String(localized: "Want to try"), "bookmark.fill", on: !mixed && kind == .want) { kind = .want; mixed = false }
                        kindChoice(String(localized: "A mix"), "arrow.left.arrow.right", on: mixed) { kind = .been; mixed = true }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Text(mixed ? "You'll mark each place Been or To try before adding."
                               : kind == .been ? "They'll go on your map, ready for a quick verdict each."
                                               : "They'll go on your hit list. You can still switch any of them.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2)
                }

                VStack(alignment: .leading, spacing: 12) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .focused($typing)
                            .frame(minHeight: 150)
                            .scrollContentBackground(.hidden)
                            .font(Typo.body)
                        if text.isEmpty {
                            Text("Dishoom\nPrufrock Coffee, get the flat white\nAttaboy, Lower East Side")
                                .font(Typo.body).foregroundStyle(Ember.ink2).padding(.top, 8).padding(.leading, 4).allowsHitTesting(false)
                        }
                    }
                    // Room under the words for Paste, in the corner of the box it fills.
                    .padding(.bottom, 48)
                    .overlay(alignment: .bottom) {
                        HStack {
                            if openingLinks {
                                ProgressView().controlSize(.mini)
                                Text("Opening Apple Maps links").font(Typo.caption).foregroundStyle(Ember.ink2)
                            } else if !text.isEmpty {
                                let n = parsed.count
                                Text("\(n) places").font(Typo.caption).foregroundStyle(Ember.ink2)
                            }
                            Spacer()
                            PasteButton(payloadType: String.self) { s in text = (text.isEmpty ? "" : text + "\n") + s.joined(separator: "\n") }
                                .buttonBorderShape(.capsule).labelStyle(.titleAndIcon).tint(Ember.ink)
                        }
                    }
                    .padding(12)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    PrimaryButton(title: String(localized: "Find these places"), icon: "sparkle.magnifyingglass") {
                        typing = false
                        start(parsed)
                    }
                    .disabled(openingLinks || parsed.isEmpty)
                    .task(id: text) { parsed = HistoryImport.candidates(fromText: text) }
                }

                Text("Or").font(Typo.secondary).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity)

                sourceRows
                if let fileNote { Text(fileNote).font(Typo.caption).foregroundStyle(Theme.primaryText) }

                VStack(spacing: 0) {
                    help(String(localized: "How do I get my Google Maps lists?"), $googleHelp,
                         String(localized: "Easiest: open the list in Google Maps and take screenshots as you scroll, then pick them above.\n\nFor everything at once: go to takeout.google.com on any browser, untick everything except \"Saved\" (your lists) and \"Maps (your places)\" (starred places), and export. Open the download in Files and pick the CSV or Saved Places.json here."))
                    if !startWithBeli { Hairline(); beliHowTo }
                    Hairline()
                    help(String(localized: "How do I bring my Apple Maps places?"), $appleHelp,
                         String(localized: "Saved places and guides: in Apple Maps, open Library, then Places or one of your Guides. Take screenshots as you scroll, then pick them above.\n\nA few favourites: tap a place, then Share and Copy Link, and paste the links in the box. Paste as many as you like; each one comes in at its exact spot."))
                }
                .padding(.horizontal, 16)
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

                Label("Everything is read and matched on your phone. Nothing is uploaded.", systemImage: "lock.fill")
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.margin)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Every other app, as rows in one card: what to pick, and one line on how to get it out of that app.
    private var sourceRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From another app").typo(.group).foregroundStyle(Theme.ink)
            EmberRowGroup {
                if !startWithBeli {
                    PhotosPicker(selection: $beliItems, maxSelectionCount: 30, matching: .screenshots) {
                        SourceRow(icon: "list.number", title: reading && fromBeli ? String(localized: "Reading your Beli list…") : "Beli",
                                  sub: String(localized: "Screenshot Been or Want to try as you scroll. Scores and order come too."), busy: reading && fromBeli)
                    }
                    .buttonStyle(.pressable).disabled(reading)
                }
                #if !APPCLIP
                if PastFinds.on {
                    Button { taps += 1; pastPhotos = true } label: {
                        SourceRow(icon: "photo.on.rectangle.angled", title: String(localized: "Your photos"),
                                  sub: past.finds.isEmpty ? String(localized: "The plate, the menu, the sign outside. Chili works out where it was and asks you.")
                                      : String(localized: "Some are still waiting for your answer."))
                    }
                    .buttonStyle(.pressable)
                }
                #endif
                Button { taps += 1; importingFile = true } label: {
                    SourceRow(icon: "clock.arrow.circlepath", title: readingFile ? String(localized: "Reading your Timeline…") : "Google Maps Timeline",
                              sub: String(localized: "In Google Maps, open Settings, then Location, then Export Timeline data. Pick the file."), busy: readingFile)
                }
                .buttonStyle(.pressable).disabled(readingFile)
                Button { taps += 1; importingFile = true } label: {
                    SourceRow(icon: "checkmark.seal", title: "Swarm",
                              sub: String(localized: "Ask Foursquare for your data in its privacy settings, then pick the check-ins file."))
                }
                .buttonStyle(.pressable)
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 20, matching: .screenshots) {
                    SourceRow(icon: "camera.viewfinder", title: reading && !fromBeli ? String(localized: "Reading your screenshots…") : String(localized: "Screenshots"),
                              sub: String(localized: "Of a Notes list, a Google or Apple Maps list, an Instagram save."), busy: reading && !fromBeli)
                }
                .buttonStyle(.pressable).disabled(reading)
                Button { taps += 1; importingFile = true } label: {
                    SourceRow(icon: "doc.badge.arrow.up", title: String(localized: "Google Maps lists"),
                              sub: String(localized: "Saved lists or starred places from takeout.google.com. Pick the CSV or JSON."))
                }
                .buttonStyle(.pressable)
                Button { taps += 1; importingFile = true } label: {
                    SourceRow(icon: "tablecells", title: String(localized: "A spreadsheet"), sub: String(localized: "Excel or CSV, one place a row. Tiers, prices and tabs come too."))
                }
                .buttonStyle(.pressable)
            }
            .padding(.horizontal, 16)
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    private var beliTile: some View {
        PhotosPicker(selection: $beliItems, maxSelectionCount: 30, matching: .screenshots) {
            SourceTile(icon: "list.number", title: reading && fromBeli ? String(localized: "Reading your Beli list…") : String(localized: "From Beli"),
                       sub: String(localized: "Screenshots of Been or Want to try. Your scores and order come too."), busy: reading && fromBeli)
        }
        .buttonStyle(.pressable)
        .disabled(reading)
    }

    @State private var googleHelp = false
    @State private var appleHelp = false
    /// A quiet row that opens to its answer.
    private func help(_ title: String, _ open: Binding<Bool>, _ words: String) -> some View {
        DisclosureGroup(isExpanded: open) {
            Text(words).font(.system(.subheadline)).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true).padding(.bottom, 16)
        } label: {
            Text(title).font(.system(.body)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).padding(.vertical, 12).frame(minHeight: 52)
        }
        .disclosureGroupStyle(HelpRowStyle())
    }

    private var beliHowTo: some View {
        help(String(localized: "How do I bring my Beli list?"), $beliHelp,
             String(localized: "In Beli, open your Profile, then Been. Take screenshots as you scroll to the bottom, then pick them all with From Beli above. Do the same for Want to try.\n\nYour scores become verdicts (9 and up is Obsessed, 8s are Would go back, 7s Solid), and your Beli order becomes your starting ranking. You can change any of it after.\n\nGot a CSV with name and score columns? Pick it with A spreadsheet."))
        .onAppear { if startWithBeli { beliHelp = true } }
    }

    private func kindChoice(_ title: String, _ icon: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button { withAnimation(Weight.settle) { pick() } } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35)
                Text(title).font(.system(.subheadline, weight: .semibold)).multilineTextAlignment(.center)
            }
            .foregroundStyle(on ? Ember.selectedText : Theme.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 12)
            .background { if on { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Ember.selectedFill) } else { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Ember.solidGlass) } }
            .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Theme.ink.opacity(on ? 0 : 0.1)))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: on)
    }

    // MARK: 2. Matching

    private var matching: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView(value: Double(progress), total: Double(max(total, 1))).tint(Ember.ember).frame(maxWidth: 260)
            Text("Finding \(progress) of \(total)").font(Typo.headline).foregroundStyle(Theme.ink).contentTransition(.numericText())
            Text(total > 40 ? "Matching each one on Apple Maps. A long list takes a few minutes; keep the app open."
                            : "Matching each one on Apple Maps")
                .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center).padding(.horizontal, 48)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func start(_ candidates: [ImportCandidate]) {
        guard !candidates.isEmpty else { return }
        total = candidates.count; progress = 0; rows = []; missed = []; notFood = 0
        withAnimation { step = .matching }
        let city = store.city
        let region: MKCoordinateRegion? = city.id.isEmpty ? nil
            : MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: max(city.span * 6, 0.4), longitudeDelta: max(city.span * 6, 0.4)))
        let known = Set(store.visits.map(\.place.id) + store.wantToGo.map(\.id))
        let defaultKind = kind
        Task {
            var found: [(Int, Row)] = [], misses: [(Int, String)] = []
            // A few at a time: fast, and kind to Apple's rate limit.
            for chunkStart in stride(from: 0, to: candidates.count, by: 4) {
                let chunk = Array(candidates[chunkStart..<min(chunkStart + 4, candidates.count)].enumerated())
                await withTaskGroup(of: (Int, ImportCandidate, [MKMapItem]).self) { g in
                    for (i, c) in chunk {
                        g.addTask { (chunkStart + i, c, c.foodOnly ? await TimelineImport.match(c) : await HistoryImport.match(c, around: region)) }
                    }
                    for await (i, c, items) in g {
                        progress += 1
                        // A Timeline stop with nothing to eat or drink there was somewhere else: not a miss, just not ours.
                        guard let best = items.first else { if c.foodOnly { notFood += 1 } else { misses.append((i, c.query)) }; continue }
                        // A stop with no name is sure when only one place is there; a named one when the name matches.
                        let nameless = c.foodOnly && c.query.isEmpty
                        let sure = nameless ? TimelineImport.onlyOne(c, items) : HistoryImport.sameName(c.query, best)
                        let row = Row(candidate: c, options: items, pick: 0, on: (sure || c.address.map { HistoryImport.at($0, best) } == true) && !known.contains(Place(item: best).id),
                                      kind: c.been.map { $0 ? .been : .want } ?? defaultKind, asking: nameless && !sure)
                        found.append((i, row))
                    }
                }
            }
            // One row per real place, in the order they were given. Two Timeline stops at one place: their days together.
            var at: [String: Int] = [:], merged: [Row] = []
            for r in found.sorted(by: { $0.0 < $1.0 }).map(\.1) {
                guard let id = r.place?.id else { continue }
                // Not known yet, so its days can't join anyone else's.
                if r.asking { merged.append(r); continue }
                if let j = at[id] {
                    if !r.candidate.stamps.isEmpty { merged[j].candidate.stamps = TimelineImport.merge(merged[j].candidate.stamps, r.candidate.stamps) }
                } else { at[id] = merged.count; merged.append(r) }
            }
            rows = merged.filter { !$0.asking } + merged.filter(\.asking)
            missed = misses.sorted { $0.0 < $1.0 }.map(\.1)
            withAnimation { step = .review }
        }
    }

    // MARK: 3. Are these the places?

    /// How many were found, how to fix one, and what was left out.
    private func reviewLine(_ found: Int) -> String {
        guard fromApp != nil else {
            return mixed ? String(localized: "\(found) places found. Tap a row to fix the match, swipe to move it.")
                : String(localized: "\(found) places found. Tap a row to fix the match.")
        }
        let line = fromApp == "Swarm" ? String(localized: "\(found) restaurants, cafés and bars in your check-ins. Tap a row to fix the match.")
            : String(localized: "\(found) restaurants, cafés and bars in your Timeline. Tap a row to fix the match.")
            + (rows.contains(where: \.asking) ? " " + String(localized: "Some stops had a few places around. Tap those to say which.") : "")
        return notFood > 0 ? line + " " + String(localized: "\(notFood) other stops left out.") : line
    }

    private var review: some View {
        let chosen = rows.filter(\.on)
        let known = Set(store.visits.map(\.place.id) + store.wantToGo.map(\.id))
        let found = rows.count
        return List {
            Section {
                EmptyView()
            } header: {
                Text(reviewLine(found))
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).textCase(nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach([Kind.been, .want], id: \.self) { k in
                let n = rows.filter { $0.kind == k }.count
                if n > 0 {
                    Section {
                        ForEach($rows) { $row in
                            if row.kind == k {
                                ImportRowView(row: $row, already: !row.asking && row.place.map { known.contains($0.id) } ?? false)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { moveButton($row) }
                                    .contextMenu { MenuItems { moveButton($row) } }
                            }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Text(loc(k.rawValue)).font(Typo.headline).foregroundStyle(Theme.ink)
                            Text("\(n)").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        }
                        .textCase(nil)
                    }
                }
            }
            if !missed.isEmpty {
                Section {
                    ForEach(missed, id: \.self) { m in Text(m).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                } header: {
                    HStack(spacing: 8) {
                        Text("Not found").font(Typo.headline).foregroundStyle(Theme.ink)
                        Text("\(missed.count)").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .textCase(nil)
                } footer: {
                    Text("Add these from Search with the name as it shows on Maps.").font(Typo.caption)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(20)
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .solidTopEdge()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                EmberButton(title: chosen.isEmpty ? String(localized: "Tick the places to add") : String(localized: "Add \(chosen.count) places"), icon: "checkmark") { commit() }
                    .disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.5 : 1)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .bottomGround()
        }
        .sensoryFeedback(.selection, trigger: rows.map(\.kind))
    }

    private func moveButton(_ row: Binding<Row>) -> some View {
        let to: Kind = row.wrappedValue.kind == .been ? .want : .been
        return Button { withAnimation { row.wrappedValue.kind = to } } label: {
            Label(to == .been ? "Move to Been" : "Move to Want to try", systemImage: to == .been ? "fork.knife" : "bookmark")
        }
        .tint(Ember.emberLo)
    }

    /// Everything that isn't the main action lives here, not in a row of loose links under the button.
    private var reviewMenu: some View {
        Menu {
            MenuItems {
                Button("Tick all", systemImage: "checkmark.circle") { taps += 1; for i in rows.indices where !rows[i].asking { rows[i].on = true } }
                Button("Untick all", systemImage: "circle") { taps += 1; for i in rows.indices { rows[i].on = false } }
                if mixed {
                    Divider()
                    Button("All to Been", systemImage: "fork.knife") { taps += 1; for i in rows.indices { rows[i].kind = .been } }
                    Button("All to Want to try", systemImage: "bookmark") { taps += 1; for i in rows.indices { rows[i].kind = .want } }
                }
                Divider()
                Button("Start again", systemImage: "arrow.counterclockwise") { taps += 1; withAnimation { step = .source } }
            }
        } label: {
            Image(systemName: "ellipsis").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Theme.ink)
                .frame(width: 32, height: 32).contentShape(Rectangle()).tapTarget()
        }
        .accessibilityLabel("More")
    }

    private func commit() {
        var been: [Place] = [], want: [Place] = []
        for r in rows where r.on {
            guard let p = r.place else { continue }
            // Two stops can turn out to be one place once you've said which.
            if r.kind == .been { if !been.contains(where: { $0.id == p.id }) { been.append(p) } }
            else if !want.contains(where: { $0.id == p.id }) { want.append(p) }
            if let t = r.candidate.tier { ListTiers.shared.set(t, for: p.id) }
        }
        for p in want.reversed() where !store.visited(p) { store.setHitList(p, on: true) }
        // Beli scores are verdicts already: straight onto the map, ranked in Beli's order after anything ranked before.
        var scored = Set<String>()
        var next: [String: Int] = [:]   // each kind in each country has its own ranking
        for r in rows.filter({ $0.on && $0.kind == .been && $0.candidate.verdict != nil }).sorted(by: { ($0.candidate.order ?? 0) < ($1.candidate.order ?? 0) }) {
            guard let p = r.place, let verdict = r.candidate.verdict, !store.visited(p) else { continue }
            let country = store.countryKey(p), shelf = p.experience.rawValue + country
            let at = next[shelf] ?? store.ranked(p.experience, country: country).count
            let v = Visit(id: UUID().uuidString.lowercased(), place: p, visitDate: Calendar.current.startOfDay(for: .now), moment: "",
                          rating: verdict, rank: nil, vibes: [], answers: [:], note: "", with: [])
            _ = store.log(v, rankPosition: at)
            next[shelf] = at + 1
            scored.insert(p.id)
        }
        let newBeen = been.filter { !store.visited($0) && !scored.contains($0.id) }
        // Timeline and Swarm days ride along, so the verdict lands on each day you were there.
        var days: [String: [ImportStamp]] = [:]
        for r in rows where r.on && r.kind == .been { if let id = r.place?.id { days[id] = TimelineImport.merge(days[id] ?? [], r.candidate.stamps) } }
        for p in newBeen { queue.add(p, days: days[p.id] ?? []) }
        if let busiest = Dictionary(grouping: (been + want).filter { !$0.city.isEmpty }, by: \.city).max(by: { $0.value.count < $1.value.count })?.key,
           store.visits.isEmpty { store.cityID = busiest }
        added = (newBeen.count, want.count)
        ranked = scored.count
        var shown = Set<String>()
        landed = rows.filter(\.on).compactMap { r -> (place: Place, note: String)? in
            guard let p = r.place, shown.insert(p.id).inserted else { return nil }
            if scored.contains(p.id), let v = r.candidate.verdict { return (p, v.word) }
            if r.kind == .want { return want.contains(where: { $0.id == p.id }) ? (p, String(localized: "Hit list")) : nil }
            return newBeen.contains(where: { $0.id == p.id }) ? (p, String(localized: "To rate")) : nil
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { step = .done }
    }

    // MARK: 4. Rate now or later

    private var done: some View {
        let all = added.been + added.want + ranked
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(all == 0 ? "All already on your map." : "\(all) places in")
                        .typo(.title).foregroundStyle(Theme.ink)
                    VStack(alignment: .leading, spacing: 8) {
                        if ranked > 0 { doneLine("list.number", String(localized: "\(ranked) on your map, ranked by your scores")) }
                        if added.want > 0 { doneLine("bookmark.fill", String(localized: "\(added.want) on your hit list")) }
                        if added.been > 0 { doneLine("hand.tap", String(localized: "\(added.been) to rate, one tap each")) }
                    }
                }
                if !landed.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(landed.prefix(5).enumerated()), id: \.offset) { i, l in
                            HStack(spacing: 12) {
                                PlaceThumb(place: l.place, size: CGSize(width: 96, height: 96), corner: 10).frame(width: 44, height: 44).clipped()
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(l.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                                    Text([l.place.area, l.place.city].filter { !$0.isEmpty }.joined(separator: ", "))
                                        .font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                                }
                                .words()
                                Spacer(minLength: 8)
                                Text(l.note).font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                            }
                            .padding(.horizontal, 16).frame(minHeight: 64)
                            .lineAbove(i > 0)
                        }
                        if landed.count > 5 {
                            Hairline().padding(.leading, 16)
                            Text("and \(landed.count - 5) more").font(Typo.secondary).foregroundStyle(Ember.ink2)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16).frame(minHeight: 48)
                        }
                    }
                    .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if added.been > 0 {
                    EmberButton(title: String(localized: "Rate the \(added.been) you've been to"), icon: "hand.tap") { rating = true }
                        .padding(.horizontal, 16).padding(.top, 4)
                    if ranked > 0 {
                        Button("See your ranking") { taps += 1; seeRanking = true }.buttonStyle(CreamButtonStyle())
                            .padding(.horizontal, 16)
                    }
                } else {
                    EmberButton(title: ranked > 0 ? String(localized: "See your ranking") : String(localized: "Done"), icon: ranked > 0 ? "list.number" : "checkmark") {
                        if ranked > 0 { seeRanking = true } else { dismiss() }
                    }
                    .padding(.horizontal, 16).padding(.top, 4)
                }
            }
            .padding(.top, 8).padding(.bottom, 12)
            .bottomGround()
        }
    }

    private func doneLine(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(Ember.ember) }
            .font(Typo.body).foregroundStyle(Theme.ink)
    }
}

private struct SourceTile: View {
    let icon: String, title: String, sub: String
    var busy = false
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if busy { ProgressView().tint(.white) } else { Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35) }
            }
            .foregroundStyle(Theme.onPrimary).frame(width: 42, height: 42).emberFill(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                Text(sub).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
        }
        .padding(12)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// A question that opens to its answer, with the chevron every other row has, turned down once it's open.
private struct HelpRowStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Weight.settle) { configuration.isExpanded.toggle() } } label: {
                HStack(spacing: 12) {
                    configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                    EmberChevron().rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint(configuration.isExpanded ? "Closes the answer" : "Opens the answer")
            if configuration.isExpanded { configuration.content.transition(.opacity) }
        }
    }
}

private struct SourceRow: View {
    let icon: String, title: String, sub: String
    var busy = false
    var body: some View {
        HStack(spacing: 12) {
            if busy { ProgressView().frame(width: 38, height: 38) } else { IconTile(icon: icon) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                Text(sub).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            EmberChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ImportRowView: View {
    @Binding var row: ImportHistoryView.Row
    let already: Bool
    var body: some View {
        HStack(spacing: 12) {
            Button { row.on.toggle() } label: {
                Image(systemName: row.asking ? "questionmark.circle" : row.on ? "checkmark.circle.fill" : "circle")
                    .scaledFont(22).foregroundStyle(row.on ? Ember.ember : Ember.ink3)
                    .frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: row.on)
            .accessibilityLabel(row.on ? "Included" : "Left out")
            .accessibilityHint("Tap to include or leave out this place")
            // Nothing to tick until you've said which place it was: the row asks.
            .disabled(row.asking).accessibilityHidden(row.asking)
            if let p = row.place {
                Menu {
                    MenuItems {
                        ForEach(row.options.indices, id: \.self) { i in
                            let o = row.options[i]
                            Button { row.pick = i; row.asking = false; row.on = true } label: {
                                Label("\(o.name ?? String(localized: "Place")), \(Place.area(from: o.placemark, name: o.name).ifEmpty(o.placemark.locality ?? ""))",
                                      systemImage: i == row.pick && !row.asking ? "checkmark" : "mappin")
                            }
                        }
                        // Still a question: leaving it unanswered leaves it out.
                        if !row.asking {
                            Divider()
                            Button("Not this place", role: .destructive) { row.on = false }
                        }
                    }
                } label: {
                    if row.asking { question(p) } else { found(p) }
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .opacity(row.on || row.asking ? 1 : 0.5)
        .listRowBackground(Ember.wash)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 44 }
    }

    private func found(_ p: Place) -> some View {
        HStack(spacing: 12) {
            PlaceThumb(place: p, size: CGSize(width: 96, height: 96), corner: 10).frame(width: 44, height: 44).clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Text([p.area, p.city].filter { !$0.isEmpty }.joined(separator: ", ")).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                if already {
                    Text("Already on your map").font(Typo.caption).foregroundStyle(Ember.ink2)
                } else if let last = row.candidate.stamps.first {
                    Text(ImportStamp.summary(row.candidate.stamps, last: last, kind: p.experience))
                        .font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.kicker).lineLimit(1)
                } else if !row.candidate.query.isEmpty, !NameMatch.same(row.candidate.query, p.name, area: [p.city, p.area]) {
                    Text("Check this one: you had “\(row.candidate.query)”").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.saffronText).lineLimit(1)
                } else if let t = row.candidate.tier {
                    Text([t.label, row.candidate.price].compactMap { $0 }.joined(separator: ", "))
                        .font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.kicker).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// Several places around a stop: when it was, and what it could have been. Never one name as if we knew.
    private func question(_ nearest: Place) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Where was this?").font(Typo.headline).foregroundStyle(Theme.ink)
                if let last = row.candidate.stamps.first {
                    Text(ImportStamp.summary(row.candidate.stamps, last: last, kind: nearest.experience))
                        .font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.kicker)
                }
                Text(row.options.compactMap(\.name).formatted(.list(type: .or)))
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// What the place becomes: a Beli score's verdict, with the score beside it.
    @ViewBuilder private var trailing: some View {
        if row.kind == .been, let v = row.candidate.verdict {
            HStack(spacing: 8) {
                // The chip is a choice: a score that landed on the wrong side of a line can be moved.
                Menu {
                    MenuItems {
                        ForEach(Rating.allCases.reversed()) { r in
                            Button { row.candidate.verdict = r } label: { Label(r.word, systemImage: r == v ? "checkmark" : r.symbol) }
                        }
                    }
                } label: {
                    Text(v.short).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ember).accessibilityLabel(v.word)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Ember.ember.opacity(0.12), in: Capsule())
                        .lineLimit(1).fixedSize()
                }
                .sensoryFeedback(.selection, trigger: row.candidate.verdict)
                .accessibilityLabel("Verdict: \(v.word)")
                if let s = row.candidate.score {
                    Text(String(format: "%.1f", s)).font(.system(.footnote, weight: .medium).monospacedDigit()).foregroundStyle(Ember.ink2)
                        .lineLimit(1).fixedSize()
                }
            }
        }
    }
}

// MARK: - One tap per spot

/// Rate the places you brought in, one card at a time: tap a verdict and the next one slides in.
struct QuickRateView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var queue = RateQueue.shared
    @State private var doneCount = 0
    @State private var startCount = RateQueue.shared.places.count
    /// Skipped this session: they stay in the queue for later but don't come round again now.
    @State private var skipped = Set<String>()
    @State private var picked: Rating?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let p = queue.places.first(where: { !skipped.contains($0.id) }) {
                    Text("\(doneCount + 1) of \(max(startCount, doneCount + queue.places.count))")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).contentTransition(.numericText())
                    // Tap the photo to check it's the right place before rating.
                    QuestionCard(place: p, title: p.name, subtitle: line(p), behind: queue.places.count - skipped.count - 1, photoHeight: 320) {
                    } answer: {
                        QuestionLine(decline: String(localized: "Never been"), hidden: picked != nil) { withAnimation(Weight.settle) { queue.remove(p) } }
                        VerdictButtons(picked: picked) { r in answer(p, r) }
                    }
                    .id(p.id)
                    .transition(.nextCard)
                    Spacer(minLength: 0)
                    TextLink(title: String(localized: "Skip for now"), chevron: false) { withAnimation(Weight.settle) { _ = skipped.insert(p.id) } }
                        .frame(minHeight: 44)
                        .disabled(picked != nil)
                } else {
                    Spacer()
                    Image(systemName: "checkmark.seal.fill").scaledFont(52, cap: 1.35).foregroundStyle(Theme.primary)
                    Text(doneCount == 0 ? (skipped.isEmpty ? "Nothing to rate." : "Saved for later.") : "\(doneCount) spots on your map.")
                        .typo(.title).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                    if !skipped.isEmpty {
                        Text("\(skipped.count) skipped. They'll be here when you're ready.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    Spacer()
                    PrimaryButton(title: String(localized: "See your map"), icon: "map") { dismiss() }
                }
            }
            .padding(Theme.margin)
            .background(Theme.ground.ignoresSafeArea())
            .appDestinations()
            // Logged from the place page instead: it's done, so it leaves the queue.
            .onChange(of: store.visits.count) { _, _ in
                for p in queue.places where store.visits.contains(where: { $0.place.id == p.id }) { withAnimation(Weight.settle) { queue.remove(p); doneCount += 1 } }
            }
            .navigationTitle("Rate your spots")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } } }
        }
        .plainPushes()
        .sessionErrors()
    }

    /// What it is, and the days you were there when the import knew them.
    private func line(_ p: Place) -> String {
        guard let days = queue.stamps[p.id], let last = days.first else { return p.subtitle }
        return ImportStamp.summary(days, last: last, kind: p.experience)
    }

    /// The pick shows for a moment, lands with a thud, and the next spot comes up.
    private func answer(_ p: Place, _ r: Rating) {
        guard picked == nil else { return }
        picked = r
        Haptics.verdictSaved()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            rate(p, r)
            picked = nil
        }
    }

    private func rate(_ p: Place, _ r: Rating) {
        // From Timeline or Swarm: one visit for each day you were there, on that day and at that meal. Otherwise today.
        let days = queue.stamps[p.id] ?? []
        if days.isEmpty {
            let v = Visit(id: UUID().uuidString.lowercased(), place: p, visitDate: Calendar.current.startOfDay(for: .now), moment: "",
                          rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
            store.log(v, rankPosition: nil)
        } else {
            for d in days {
                let v = Visit(id: UUID().uuidString.lowercased(), place: p, visitDate: d.day, moment: p.experience.moment(hour: d.hour),
                              rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
                store.log(v, rankPosition: nil)
            }
        }
        withAnimation(Weight.settle) { queue.remove(p); doneCount += 1 }
    }
}

/// Home, "Make it yours": bring your history in. Newer accounts get this as a step in "Get set up"
/// instead, and it waits while there are imported spots still to rate.
struct ImportSuggestion: View {
    @ObservedObject private var queue = RateQueue.shared
    @EnvironmentObject var store: Store
    var onImport: () -> Void

    @MainActor static func shows(store: Store, queue: RateQueue) -> Bool {
        queue.places.isEmpty && store.visits.count + store.wantToGo.count >= 5
    }

    var body: some View {
        if Self.shows(store: store, queue: queue) {
            Button(action: onImport) {
                HStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down.on.square").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                        .frame(width: 38, height: 38).emberFill(Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bring your history in 30 seconds").font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.85)
                        Text("Paste a Notes list, or screenshot your Google or Apple Maps lists").font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                }
                .padding(12)
                .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
            .buttonStyle(.pressable)
        }
    }
}
