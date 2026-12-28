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
        var isEmpty: Bool { (name ?? "").isEmpty && coord == nil }
    }

    /// Anything copied: a link, a link with words around it ("Burnt Ends\nhttps://maps.app.goo.gl/…"), or just a name.
    static func read(_ text: String) async -> Found {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = firstLink(in: text) else { return Found(name: !text.isEmpty && text.count < 80 ? text : nil) }
        var found = parse(url)
        if found.name == nil || found.coord == nil, isMaps(url), let opened = await open(url) {
            let more = parse(opened.url)
            found = Found(name: found.name ?? more.name, address: found.address ?? more.address, coord: found.coord ?? more.coord)
            if found.name == nil, let title = opened.title { (found.name, found.address) = split(title, at: " · ") }
        }
        // The words that came with the link are the last resort: often the name, on the line above.
        if found.isEmpty, isMaps(url), let line = text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty && $0.count < 80 && !$0.lowercased().contains("http") }) { found.name = line }
        if found.coord == nil, let a = found.address, !a.isEmpty {
            found.coord = try? await CLGeocoder().geocodeAddressString(a).first?.location?.coordinate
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
            if let c = pair(n) { out.coord = out.coord ?? c } else { (out.name, out.address) = split(n, at: ", ") }
        }
        if out.address == nil { out.address = q["address"] }
        return out
    }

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
        if let hit = best(await Self.google(name, near: c)) { return hit }
        let around = try? await CLGeocoder().reverseGeocodeLocation(pin).first
        let item = MKMapItem(placemark: around.map { MKPlacemark(coordinate: c, postalAddress: $0.postalAddress ?? CNPostalAddress()) } ?? MKPlacemark(coordinate: c))
        item.name = name
        return item
    }
}
