import Foundation
import CoreLocation
import MapKit
import Contacts

/// Reads the place out of a copied Google Maps or Apple Maps link. Google's Share button copies a short link
/// (maps.app.goo.gl/…) that says nothing until it's opened, and on an iPhone it often opens to the name and address with
/// no pin (maps.google.com/?q=Burnt+Ends,+7+Dempsey+Rd), so a link is opened first and its address looked up.
enum MapsLink {
    struct Found {
        var name: String?
        var address: String?
        var coord: CLLocationCoordinate2D?
        /// The spot came from looking the address up, not from a pin in the link. `street`: right to the street, not just the city.
        var lookedUp = false, street = false
        var city: String?
        /// A plus code in front of the name ("R9Q4+PR"): where in its square degree the spot is, right to a few metres.
        var plus: (lat: Double, lng: Double)?
        /// The whole line an iPhone link carries, to look for the names of real spots in.
        var line: String?
        /// Only a street address: the page of a spot is never called that.
        var isAddress: Bool { name?.prefixMatch(of: /(?i)((blk|block)\s+)?\d+[A-Z]?(-\w+)?\s.*\b(st|street|rd|road|ave|avenue|dr|drive|ln|lane|cres|cl|close|walk|way|blvd|pl|place|quay|sq|link|loop|ter|hwy)\b\.?(\s\d+)?$/) != nil }
        var isEmpty: Bool { (name ?? "").isEmpty && coord == nil }
    }

    /// Anything copied: a link, a link with words around it ("Burnt Ends\nhttps://maps.app.goo.gl/…"), or just a name.
    static func read(_ text: String) async -> Found {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = firstLink(in: text) else { return Found(name: !text.isEmpty && text.count < 80 ? text : nil) }
        var found = parse(url)
        if found.name == nil || found.coord == nil, isMaps(url), let opened = await open(url) {
            let more = parse(opened.url)
            found = Found(name: found.name ?? more.name, address: found.address ?? more.address, coord: found.coord ?? more.coord, plus: found.plus ?? more.plus, line: found.line ?? more.line)
            if found.name == nil, let title = opened.title { (found.name, found.address) = split(title, at: " · ") }
        }
        // The words that came with the link are the last resort: often the name, on the line above.
        if found.isEmpty, isMaps(url), let line = text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty && $0.count < 80 && !$0.lowercased().contains("http") }) { found.name = line }
        if found.coord == nil, let a = found.address, !a.isEmpty {
            var at = try? await CLGeocoder().geocodeAddressString(a).first
            if at == nil, let l = found.line { at = try? await CLGeocoder().geocodeAddressString(l).first }
            found.coord = at?.location?.coordinate
            found.lookedUp = found.coord != nil
            found.street = at?.thoroughfare != nil
            found.city = at?.locality ?? at?.administrativeArea
            if let p = found.plus, let c = found.coord { (found.coord, found.lookedUp) = (near(c, p), false) }
        }
        return found
    }

    static func firstLink(in text: String) -> URL? {
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return d.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .first { $0.scheme?.lowercased().hasPrefix("http") == true }
    }

    static func isShortGoogle(_ url: URL) -> Bool {
        let h = url.host()?.lowercased() ?? ""
        return h == "maps.app.goo.gl" || h == "goo.gl" || h == "g.co"
    }

    static func isGoogle(_ url: URL) -> Bool {
        let h = url.host()?.lowercased() ?? ""
        return isShortGoogle(url) || h.hasPrefix("maps.google.") || (h.contains("google.") && url.path.hasPrefix("/maps"))
    }

    static func isMaps(_ url: URL) -> Bool {
        let h = url.host()?.lowercased() ?? ""
        return isGoogle(url) || h == "maps.apple.com" || h == "maps.apple"
    }

    // MARK: What the link itself says

    static func parse(_ url: URL) -> Found {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return Found() }
        // A "+" is a space in these links; URLComponents leaves it as it is.
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        let q = Dictionary((comps.queryItems ?? []).compactMap { i in i.value.map { (i.name, $0) } }, uniquingKeysWith: { a, _ in a })
        // Google's cookie page in Europe carries the real link inside it.
        if url.host()?.hasPrefix("consent.google") == true, let inner = q["continue"].flatMap(URL.init(string:)) { return parse(inner) }

        var out = Found()
        let whole = url.absoluteString.removingPercentEncoding ?? url.absoluteString
        // !3d1.30!4d103.81 is the pin itself; @1.30,103.81 is only the middle of the map.
        if let m = whole.firstMatch(of: /!3d(-?\d+\.?\d*)!4d(-?\d+\.?\d*)/) { out.coord = pair("\(m.1),\(m.2)") }
        for key in ["ll", "coordinate", "sll", "center"] where out.coord == nil { out.coord = q[key].flatMap(pair) }

        let parts = comps.percentEncodedPath.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(where: { $0 == "place" || $0 == "search" }), i + 1 < parts.count {
            let p = parts[i + 1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? parts[i + 1]
            if let c = pair(p) { out.coord = out.coord ?? c } else if !p.hasPrefix("@"), !p.hasPrefix("data=") { (out.name, out.address) = split(p, at: ", ") }
        }
        if out.coord == nil, let at = parts.first(where: { $0.hasPrefix("@") }) { out.coord = pair(String(at.dropFirst())) }

        if out.name == nil, let n = q["name"] ?? q["q"] ?? q["query"], !n.isEmpty {
            if let c = pair(n) { out.coord = out.coord ?? c } else { (out.name, out.address) = nameAndAddress(n); out.line = n; out.plus = plusCode(n) }
        }
        if out.address == nil { out.address = q["address"] }
        return out
    }

    /// The one line of text an iPhone's Google Maps puts in a shared link: a name, then an address. Written differently in
    /// some countries: Singapore can start with the street ("88 Market St, #17-01 Sol & Luna, CapitaSpring, Singapore 048948"),
    /// the Emirates use dashes ("Saravanaa Bhavan - Al Fahidi - Dubai"), and some start with a plus code ("R9Q4 PR The Uncommon").
    static func nameAndAddress(_ line: String) -> (String?, String?) {
        // Google leaves invisible direction marks after Arabic names.
        var t = String(String.UnicodeScalarView(line.unicodeScalars.filter { $0.properties.generalCategory != .format }))
            .replacingOccurrences(of: "، ", with: ", ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = t.prefixMatch(of: /[2-9CFGHJMPQRVWX]{4}[+ ][2-9CFGHJMPQRVWX]{2,3}[ ,]+/), m.0.contains(where: \.isNumber), m.range.upperBound < t.endIndex {
            t = String(t[m.range.upperBound...])
        } else if let r = codeInAddress(t) {
            // "شاي مخمخة, 6743+4QP - Al Wasl - Dubai": where there's no street, the code stands in for it. Looked up as an
            // address it lands kilometres away, so it's read on its own (plusCode) and left out here.
            t.replaceSubrange(r, with: "")
        }
        let dashes = t.components(separatedBy: " - ")
        let emirates: Set<String> = ["dubai", "abu dhabi", "sharjah", "ajman", "al ain", "ras al khaimah", "fujairah", "umm al quwain", "united arab emirates",
                                     "دبي", "أبوظبي", "أبو ظبي", "الشارقة", "عجمان", "العين", "رأس الخيمة", "الفجيرة", "أم القيوين", "الإمارات العربية المتحدة"]
        if dashes.count > 1, emirates.contains(dashes[dashes.count - 1].lowercased()) {
            let parts = dashes.flatMap { $0.components(separatedBy: ", ") }
            return (parts[0], parts.dropFirst().joined(separator: ", "))
        }
        let parts = t.components(separatedBy: ", ")
        if parts.count > 2, let last = parts.last, last.hasPrefix("Singapore"), startsWithNumber(parts[0]), !startsWithNumber(parts[1]) {
            let rest = parts.dropFirst().dropLast()
            let address = parts[0] + ", " + last
            guard let i = rest.firstIndex(where: { $0.hasPrefix("#") }) else { return (parts[1], address) }
            let named = rest[i].replacing(/^#\s*[A-Za-z]?\d+[A-Za-z]?(\s*[-–\/]\s*[A-Za-z]?\d+[A-Za-z]?)*\s*/, with: "")
            if named.contains(where: \.isLetter) { return (named, address) }
            return (i + 1 < rest.endIndex ? rest[i + 1] : i > rest.startIndex ? rest[i - 1] : parts[0], address)
        }
        return split(t, at: ", ")
    }

    /// A plus code further along the line, with the separator before it: ", 6743+4QP". The "+" can arrive as a space;
    /// then it needs both a letter and a number, so a house number and a postcode aren't taken for one.
    private static func codeInAddress(_ line: String) -> Range<String.Index>? {
        line.matches(of: /(?:, | - |، )([2-9CFGHJMPQRVWX]{4}([+ ])[2-9CFGHJMPQRVWX]{2,3})(?=$|,|،| )/).first { m in
            m.2 == "+" || (m.1.contains(where: \.isNumber) && m.1.contains(where: \.isLetter))
        }?.range
    }

    /// A short plus code (six or seven characters) as an offset inside a one-degree square.
    private static func plusCode(_ line: String) -> (lat: Double, lng: Double)? {
        let code = codeInAddress(line).map { line[$0].drop { ", -،".contains($0) } + " " } ?? line[...]
        guard let m = code.prefixMatch(of: /([2-9CFGHJMPQRVWX]{4})[+ ]([2-9CFGHJMPQRVWX]{2})[2-9CFGHJMPQRVWX]?[ ,]/), m.0.contains(where: \.isNumber) else { return nil }
        let d = (m.1 + m.2).compactMap { c in Array("23456789CFGHJMPQRVWX").firstIndex(of: c).map(Double.init) }
        guard d.count == 6 else { return nil }
        func offset(_ i: Int) -> Double { d[i] / 20 + d[i + 2] / 400 + (d[i + 4] + 0.5) / 8000 }
        return (offset(0), offset(1))
    }

    /// The spot with that offset closest to a point we know roughly.
    private static func near(_ c: CLLocationCoordinate2D, _ p: (lat: Double, lng: Double)) -> CLLocationCoordinate2D {
        func pick(_ at: Double, _ off: Double) -> Double { ((at - off).rounded() + off) }
        return CLLocationCoordinate2D(latitude: pick(c.latitude, p.lat), longitude: pick(c.longitude, p.lng))
    }

    /// "88 Market St", "Blk 410 Ang Mo Kio Ave 10".
    private static func startsWithNumber(_ s: String) -> Bool { s.prefixMatch(of: /(?i)((blk|block)\s+)?\d/) != nil }

    /// "Burnt Ends, 7 Dempsey Rd, Singapore" is a name, then an address.
    private static func split(_ s: String, at sep: String) -> (String?, String?) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return (nil, nil) }
        guard let r = t.range(of: sep) else { return (t, nil) }
        return (String(t[..<r.lowerBound]), String(t[r.upperBound...]))
    }

    private static func pair(_ s: String) -> CLLocationCoordinate2D? {
        let n = s.split(separator: ",").prefix(2).compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard n.count == 2, abs(n[0]) <= 90, abs(n[1]) <= 180, n[0] != 0 || n[1] != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: n[0], longitude: n[1])
    }

    // MARK: Opening it

    /// Stops at each redirect, so we read where a link points without loading the map.
    private final class OneHop: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// Follows a link until it names a place. The page's own title comes back when the link never does.
    private static func open(_ url: URL) async -> (url: URL, title: String?)? {
        var at = url
        for _ in 0..<5 {
            guard let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: at, timeoutInterval: 8), delegate: OneHop()),
                  let http = resp as? HTTPURLResponse else { return at == url ? nil : (at, nil) }
            if (300..<400).contains(http.statusCode), let to = http.value(forHTTPHeaderField: "Location"),
               let next = URL(string: to, relativeTo: at)?.absoluteURL {
                at = next
                if parse(at).name != nil { return (at, nil) }
                continue
            }
            let html = String(decoding: data.prefix(400_000), as: UTF8.self)
            // A short link that answers with a page instead of a redirect has the full link in that page.
            if isShortGoogle(at), let m = html.firstMatch(of: /https:\/\/(?:www|maps)\.google\.[a-z.]+\/maps[^"'<>\\ ]+/),
               let inner = URL(string: String(m.0).replacingOccurrences(of: "&amp;", with: "&")), parse(inner).name != nil { return (inner, nil) }
            var title: String?
            if let m = html.firstMatch(of: /<meta[^>]+content="([^"]+)"[^>]+property="og:title"/) { title = String(m.1) }
            else if let m = html.firstMatch(of: /<meta[^>]+property="og:title"[^>]+content="([^"]+)"/) { title = String(m.1) }
            title = title?.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
            if let t = title?.lowercased(), t == "google maps" || t == "apple maps" { title = nil }
            return (at, title)
        }
        return (at, nil)
    }
}

extension PlaceSearch {
    /// The spot a link points to: Apple's entry for it, else Google's, else the link's own name on the link's own pin,
    /// so a link that says where a place is always opens it.
    /// A link with no pin: the address gives a rough point (often just the city in Dubai), then the names of real spots
    /// around it are looked for in the link's line. Nothing comes back when no spot fits: better a search than a wrong page.
    func spot(_ found: MapsLink.Found) async -> MKMapItem? {
        guard let name = found.name, let c = found.coord else { return nil }
        guard found.lookedUp else { return await spot(named: name, at: c) }
        let pin = CLLocation(latitude: c.latitude, longitude: c.longitude), reach: Double = found.street ? 3000 : 40_000
        func metres(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: pin) ?? .infinity }
        let line = Self.fold(found.line ?? name)
        // With the address: it tells a chain's branches apart.
        async let full = search([name, found.address].compactMap { $0 }.joined(separator: ", "), near: c)
        async let short = search(name, near: c)
        async let close = found.street ? foodAround(c) : []
        let pool = await (full + short + close).filter { metres($0) < reach }
        if let hit = pool.filter({ Self.sameName($0.name, name) }).min(by: { metres($0) < metres($1) }) { return hit }
        // "Sol & Luna" anywhere in the line; the longest name wins, then the nearest.
        let inLine = pool.filter { let n = Self.fold($0.name); return n.count > 3 && line.contains(n) }
        if let hit = inLine.min(by: { (-Self.fold($0.name).count, metres($0)) < (-Self.fold($1.name).count, metres($1)) }) { return hit }
        if !found.isAddress, let hit = pool.filter({ SearchWords.nameMatches($0.name ?? "", name) }).min(by: { metres($0) < metres($1) }) { return hit }
        if !found.isAddress, let hit = await inArabic(name, near: c).filter({ metres($0) < reach }).min(by: { metres($0) < metres($1) }) { return hit }
        if !found.isAddress, let hit = await Self.google(String((found.line ?? name).prefix(120)), near: c).first(where: { metres($0) < reach }) { return hit }
        return found.street && !found.isAddress ? await spot(named: name, at: c) : nil
    }

    private func foodAround(_ c: CLLocationCoordinate2D) async -> [MKMapItem] {
        let r = MKLocalPointsOfInterestRequest(center: c, radius: 300)
        r.pointOfInterestFilter = Self.nearFilter
        return (try? await MKLocalSearch(request: r).start().mapItems) ?? []
    }

    func spot(named name: String, at c: CLLocationCoordinate2D) async -> MKMapItem {
        let pin = CLLocation(latitude: c.latitude, longitude: c.longitude)
        func metres(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: pin) ?? .infinity }
        func best(_ items: [MKMapItem]) -> MKMapItem? {
            items.filter { i in
                let n = i.name ?? "", d = metres(i)
                return (d < 3000 && (Self.sameName(n, name) || SearchWords.nameMatches(n, name))) || (d < 300 && SearchWords.nameMatches(name, n))
            }.min { metres($0) < metres($1) }
        }
        if let hit = best(await search(name, near: c)) { return hit }
        // Google can have the name in English where Apple has it only in Arabic: the same sound on the same corner.
        if let hit = best(await foodAround(c)) { return hit }
        if let hit = best(await inArabic(name, near: c)) { return hit }
        if let hit = best(await Self.google(name, near: c)) { return hit }
        let around = try? await CLGeocoder().reverseGeocodeLocation(pin).first
        let item = MKMapItem(placemark: around.map { MKPlacemark(coordinate: c, postalAddress: $0.postalAddress ?? CNPostalAddress()) } ?? MKPlacemark(coordinate: c))
        item.name = name
        return item
    }
}
