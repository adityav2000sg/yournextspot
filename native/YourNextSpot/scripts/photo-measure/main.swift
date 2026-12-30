// How many real spots get a real, free photo? Runs the app's own finder (Sources/SitePhotos.swift) on the Mac against
// spots Apple Maps lists, and the finder it replaced beside it. scripts/photo-measure.sh [per kind per city, default 6]
import AppKit
import MapKit

SitePhotos.agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

/// The finder as it was up to 1.3.6: the home page only, its first five pictures.
enum Before {
    static func websiteImage(_ url: URL) async -> CGImage? {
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
                  let image = NSBitmapImageRep(data: bytes) else { continue }
            let w = Double(image.pixelsWide), h = Double(image.pixelsHigh)
            // A real photo: at least 600 px wide, landscape or close to square, not a logo.
            guard w >= 600, h >= 300, (0.8...2.4).contains(w / h), let cg = image.cgImage, SitePhotos.looksLikePhoto(cg) else { continue }
            return cg
        }
        return nil
    }

    static func imageCandidates(in html: String, base: URL) -> [URL] {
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

}

struct Spot { let city: String, kind: String, name: String, lat: Double, lng: Double, apple: URL? }

func spots(_ city: String, _ lat: Double, _ lng: Double, _ kind: String, _ n: Int) async -> [Spot] {
    var out: [Spot] = []
    // Around a few neighbourhoods, not one street.
    for (dy, dx) in [(0.0, 0.0), (0.018, 0.012), (-0.014, 0.02), (0.01, -0.022)] where out.count < n {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = kind; r.resultTypes = .pointOfInterest
        r.region = MKCoordinateRegion(center: .init(latitude: lat + dy, longitude: lng + dx), latitudinalMeters: 1500, longitudinalMeters: 1500)
        let got = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
        for i in got.prefix(max(2, n / 3 + 1)) where out.count < n && !out.contains(where: { $0.name == i.name }) {
            let c = i.placemark.coordinate
            out.append(Spot(city: city, kind: kind, name: i.name ?? "", lat: c.latitude, lng: c.longitude, apple: i.url))
        }
        try? await Task.sleep(for: .seconds(1))
    }
    return out
}

/// OpenStreetMap's address for the spot, as the app asks when Apple has none.
func osm(_ s: Spot) async -> URL? {
    let around = "(around:110,\(s.lat),\(s.lng))"
    let q = "[out:json][timeout:12];nwr\(around)[\"name\"][~\"^(website|contact:website)$\"~\".\"];out tags 80;"
    struct R: Decodable { struct E: Decodable { let tags: [String: String]? }; let elements: [E] }
    for host in ["https://overpass-api.de/api/interpreter", "https://overpass.openstreetmap.fr/api/interpreter", "https://overpass.private.coffee/api/interpreter"] {
        var r = URLRequest(url: URL(string: host)!, timeoutInterval: 10); r.httpMethod = "POST"
        var c = URLComponents(); c.queryItems = [.init(name: "data", value: q)]; r.httpBody = c.percentEncodedQuery?.data(using: .utf8)
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        guard let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONDecoder().decode(R.self, from: d) else { continue }
        func words(_ t: String) -> Set<String> { Set(t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 }).subtracting(["the", "cafe", "coffee", "restaurant", "bar", "and"]) }
        let ours = words(s.name)
        let best = j.elements.compactMap(\.tags).max { ours.intersection(words($0["name"] ?? "")).count < ours.intersection(words($1["name"] ?? "")).count }
        guard let t = best, !ours.isEmpty, Double(ours.intersection(words(t["name"] ?? "")).count) / Double(ours.count) >= 0.5 else { return nil }
        return (t["website"] ?? t["contact:website"]).flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
    }
    return nil
}

func save(_ img: CGImage, _ name: String) {
    let k = min(1, 500 / Double(img.width)), rep = NSBitmapImageRep(cgImage: img)
    let out = NSImage(size: .init(width: Double(img.width) * k, height: Double(img.height) * k), flipped: false) { rep.draw(in: $0); return true }
    if let t = out.tiffRepresentation, let j = NSBitmapImageRep(data: t)?.representation(using: .jpeg, properties: [.compressionFactor: 0.7]) {
        try? j.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".jpg"))
    }
}

let n = Int(CommandLine.arguments.dropFirst().first ?? "6") ?? 6
let outDir = CommandLine.arguments.dropFirst(2).first ?? NSTemporaryDirectory()
var all: [Spot] = []
for (city, lat, lng) in [("Singapore", 1.2808, 103.8436), ("Dubai", 25.2048, 55.2708), ("London", 51.5136, -0.1320), ("New York", 40.7265, -73.9900)] {
    for kind in ["restaurant", "cafe", "bar"] { all += await spots(city, lat, lng, kind, n) }
}
// Where a wrong picture is likeliest: the address Apple gives is the hotel's, or a closed place's old one.
for (city, lat, lng) in [("Singapore", 1.3049, 103.8242), ("Dubai", 25.1972, 55.2744)] { all += await spots(city, lat, lng, "hotel restaurant", n) }
all += await spots("Singapore", 1.3049, 103.8242, "Cafebiz", 1)
print("\(all.count) spots")
var before = 0, beforeSlow = 0, after = 0, noSite = 0, notTheirs = 0, fromOSM = 0, pages: [String: Int] = [:], byKind: [String: (Int, Int, Int)] = [:], secs: [Double] = []
for (i, s) in all.enumerated() {
    var site = s.apple, src = "apple"
    // Before: Apple's address, or OpenStreetMap's only if it had already been read, which on a first look it hadn't. 3 seconds.
    var b: CGImage?, slow = false
    if let u = s.apple, SitePhotos.isTheirs(u) {
        b = await withTaskGroup(of: CGImage?.self) { g in
            g.addTask { await Before.websiteImage(u) }; g.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let f = await g.next() ?? nil; g.cancelAll(); return f
        }
    }
    if b != nil { slow = true } else if let u = s.apple, SitePhotos.isTheirs(u) { slow = await Before.websiteImage(u) != nil }
    if slow { beforeSlow += 1 }
    if site == nil || !SitePhotos.isTheirs(site!) { if let o = await osm(s), SitePhotos.isTheirs(o) { site = o; src = "osm"; fromOSM += 1 } }
    let t0 = Date()
    var f: SitePhotos.Found?
    if let u = site { if SitePhotos.isTheirs(u) { if case .found(let x) = await SitePhotos.find(u, for: SpotSite(name: s.name, city: s.city)) { f = x } } else { notTheirs += 1 } } else { noSite += 1 }
    let took = Date().timeIntervalSince(t0)
    if b != nil { before += 1 }
    if let f { after += 1; pages["\(f.page.rawValue)", default: 0] += 1; secs.append(took); save(f.image, String(format: "%02d", i)) }
    var k = byKind[s.city] ?? (0, 0, 0); k.0 += 1; k.1 += b == nil ? 0 : 1; k.2 += f == nil ? 0 : 1; byKind[s.city] = k
    var kk = byKind[s.kind] ?? (0, 0, 0); kk.0 += 1; kk.1 += b == nil ? 0 : 1; kk.2 += f == nil ? 0 : 1; byKind[s.kind] = kk
    print("\(i)\t\(s.city)\t\(s.kind)\t\(s.name)\t\(site?.host() ?? "-") (\(src))\tbefore \(b == nil ? "no" : "yes")\tnow \(f.map { "\($0.page.rawValue), page \($0.pageNumber)" } ?? "no")\t\(String(format: "%.1f", took))s")
    fflush(stdout)
}
secs.sort()
print("\nReal photo from the spot's own site: before \(before) of \(all.count) (\(beforeSlow) if it had been given longer than its 3 seconds), now \(after) of \(all.count)")
print("found on: " + pages.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
print("no website known: \(noSite), only a social or booking page: \(notTheirs), address from OpenStreetMap: \(fromOSM)")
if !secs.isEmpty { print("seconds to find one: median \(String(format: "%.1f", secs[secs.count / 2])), slowest \(String(format: "%.1f", secs.last!))") }
for (k, v) in byKind.sorted(by: { $0.key < $1.key }) { print("  \(k): \(v.0) spots, before \(v.1), now \(v.2)") }
