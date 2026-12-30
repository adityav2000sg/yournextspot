import CoreGraphics
import Foundation
import ImageIO
import Vision

// MARK: - A photo from a spot's own website
//
// Only the picture a page publishes for link previews, the one a message or a post shows when somebody shares its address,
// and always with a line that says whose site it's from. We read the home page, then up to three more pages of the same
// site. The first good one wins and we stop there; a site without one has no photo for us.
//
// Manners: only the spot's own site (never a social profile, a booking platform or a magazine), its robots.txt is
// respected, pages are fetched one at a time and never two sites' worth at once, and a site with nothing isn't asked
// again for 30 days (PlaceImages keeps that memory). Foundation and Vision only, so scripts/photo-measure.sh runs this
// same file on the Mac.

enum SitePhotos {
    static let maxPages = 4
    /// How many pictures one page may cost us before we move on.
    static let picturesPerPage = 6

    /// `unreachable`: the site didn't answer, which says nothing about its photos.
    enum Answer { case found(Found), nothing, unreachable }
    /// `site`: the page it was on.
    struct Found { let image: CGImage; let url: URL; let page: PageKind; let pageNumber: Int; let site: URL }
    enum PageKind: String, CaseIterable { case home, gallery, menu, food, about, other }

    /// Pages that show a brand's own picture, not the venue's: social profiles, ordering and booking platforms, link lists.
    private static let notTheirs = ["instagram.", "facebook.", "fb.com", "linktr.ee", "tiktok.", "wa.me", "whatsapp.", "x.com", "twitter.", "youtube.",
                                    "oddle.me", "ubereats.", "deliveroo.", "foodpanda.", "just-eat.", "talabat.", "grab.com", "zomato.", "swiggy.", "doordash.",
                                    "grubhub.", "opentable.", "sevenrooms.", "resy.", "exploretock.", "quandoo.", "thefork.", "chope.", "google.", "goo.gl",
                                    "bit.ly", "toasttab.", "tripadvisor.", "yelp.", "beacons.ai", "lnk.bio", "taplink."]
    static func isTheirs(_ url: URL) -> Bool {
        guard let h = url.host()?.lowercased(), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        return !notTheirs.contains { n in n.hasSuffix(".") ? h.hasPrefix(n) || h.contains("." + n) : h == n || h.hasSuffix("." + n) }
    }

    /// -photoTrace: says in the console why a site gave a photo or didn't.
    static func trace(_ s: @autoclosure () -> String) {
        #if DEBUG
        if Launch.has("-photoTrace") { print("photo:", s()) }
        #endif
    }

    /// The first good photo on the site. Cancelling the task stops it between two requests.
    /// `spot` decides whose site it is (SpotSite): on a hotel's or a mall's, only pages that name the spot count.
    static func find(_ start: URL, for spot: SpotSite, pages limit: Int = maxPages, within seconds: Double = 40) async -> Answer {
        guard isTheirs(start) else { return .nothing }
        let end = Date().addingTimeInterval(seconds)
        let robots = await Robots.load(for: start)
        var queue: [(URL, PageKind)] = [(start, .home)], seen: Set<String> = [key(start)], tried: Set<String> = [], read = 0
        // On somebody else's site, what's on its front page too is a picture of the hotel, not of the restaurant.
        var shared: Set<String>?
        // Once a site is the spot's own, so is every page of it: "Gallery" doesn't say the name again.
        var ours: String?
        while !queue.isEmpty, read < limit, Date() < end, !Task.isCancelled {
            let (url, kind) = queue.removeFirst()
            guard robots.allows(url), let page = await html(url) else { trace("no page \(url)"); continue }
            read += 1
            let whose = ours != nil && ours == page.url.host() ? .own : spot.judge(page.url, html: page.text)
            if whose == .own { ours = page.url.host() }
            trace("read \(page.url), \(whose), \(pictures(in: page.text, base: page.url).count) pictures")
            var found = whose == .elsewhere || refusesPictures(page.text) ? [] : pictures(in: page.text, base: page.url, previews: true)
            if whose == .about, !found.isEmpty {
                if shared == nil, let front = URL(string: "/", relativeTo: page.url)?.absoluteURL {
                    let f = robots.allows(front) ? await html(front) : nil
                    shared = Set(f.map { pictures(in: $0.text, base: $0.url).map(stem) } ?? [])
                }
                found = found.filter { !(shared ?? []).contains(stem($0)) }
            }
            for u in found where !tried.contains(u.absoluteString) {
                guard tried.count < read * picturesPerPage, Date() < end, !Task.isCancelled else { break }
                tried.insert(u.absoluteString)
                if u.host() == page.url.host(), !robots.allows(u) { continue }
                let got = await picture(u)
                if got == nil { trace("  no picture, or the wrong shape: \(u)") }
                if let img = got, await isGood(img) { return .found(Found(image: img, url: u, page: kind, pageNumber: read, site: page.url)) }
            }
            if read < limit {
                // From a hotel's page, only to the pages whose address or link names the spot.
                var more = links(in: page.text, base: page.url, site: page.url).filter { whose == .own || spot.isNamed(in: $0.2 + " " + $0.0.path()) }
                    .filter { seen.insert(key($0.0)).inserted }
                more.sort { rank($0.1) < rank($1.1) }
                queue = (queue + more.map { ($0.0, $0.1) }).enumerated().sorted { (rank($0.element.1), $0.offset) < (rank($1.element.1), $1.offset) }.map(\.element)
            }
        }
        return read == 0 && robots.allows(start) ? .unreachable : .nothing
    }

    enum Again { case got(CGImage), gone, unreachable }
    /// The same picture once more, straight from their server. `gone`: it isn't there any more, so look again.
    static func again(_ picture: URL) async -> Again {
        var r = URLRequest(url: secure(picture))
        r.setValue("image/webp,image/jpeg,image/png,image/*;q=0.8", forHTTPHeaderField: "Accept")
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: r), let http = resp as? HTTPURLResponse else { return .unreachable }
        let code = http.statusCode
        if refuses(http) { return .gone }
        guard code == 200, data.count <= 20_000_000, let img = image(data) else { return [200, 401, 403, 404, 410, 451].contains(code) ? .gone : .unreachable }
        return .got(img)
    }

    // MARK: Fetching

    /// Named honestly, so a site that doesn't want us can say so.
    nonisolated(unsafe) static var agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1 ChiliApp/1.0"
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 7; c.timeoutIntervalForResource = 12
        return URLSession(configuration: c)
    }()

    /// iOS refuses plain http, and plenty of sites (and Apple's own listings) still give their address that way.
    private static func secure(_ u: URL) -> URL {
        guard u.scheme?.lowercased() == "http", var c = URLComponents(url: u, resolvingAgainstBaseURL: true) else { return u }
        c.scheme = "https"; if c.port == 80 { c.port = nil }
        return c.url ?? u
    }

    /// Also how MenuReader fetches, so both keep the same manners. `modified` is the server's Last-Modified, as it wrote it.
    static func get(_ url: URL, accept: String, picture: Bool = false, limit: Int) async -> (data: Data, url: URL, type: String, modified: String?)? {
        var r = URLRequest(url: secure(url))
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        // No Referer: a site that keeps its pictures from other apps should see that we're one.
        guard let (data, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200, data.count <= limit else { return nil }
        let http = resp as? HTTPURLResponse
        if picture, http.map(refuses) == true { trace("  they keep it to themselves: \(url)"); return nil }
        return (data, resp.url ?? url, http?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? "", http?.value(forHTTPHeaderField: "Last-Modified"))
    }

    /// The site says its pictures aren't for others: kept to its own pages, or out of picture searches.
    private static func refuses(_ r: HTTPURLResponse) -> Bool {
        ["same-origin", "same-site"].contains((r.value(forHTTPHeaderField: "Cross-Origin-Resource-Policy") ?? "").trimmingCharacters(in: .whitespaces).lowercased())
            || refuses(r.value(forHTTPHeaderField: "X-Robots-Tag") ?? "")
    }
    private static func refuses(_ robots: String) -> Bool {
        let l = robots.lowercased().filter { !$0.isWhitespace }
        return l.contains("noimageindex") || l.contains("max-image-preview:none")
    }
    /// The same, said in the page itself.
    static func refusesPictures(_ html: String) -> Bool {
        matches("<meta\\b([^>]*)>", in: html).contains { g in
            ["robots", "chiliapp"].contains((attr("name", in: g[0]) ?? "").lowercased()) && refuses(attr("content", in: g[0]) ?? "")
        }
    }

    enum Loaded { case got(Data, url: URL, type: String, modified: String?), tooBig, failed }
    /// The same, stopping as soon as it's more than `limit`, so a huge file is never loaded only to be thrown away.
    static func load(_ url: URL, accept: String, limit: Int) async -> Loaded {
        var r = URLRequest(url: secure(url))
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue(agent, forHTTPHeaderField: "User-Agent")
        guard let (bytes, resp) = try? await session.bytes(for: r), let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return .failed }
        guard resp.expectedContentLength <= Int64(limit) else { bytes.task.cancel(); return .tooBig }
        var data = Data(), chunk: [UInt8] = []
        chunk.reserveCapacity(65_536)
        do {
            for try await b in bytes {
                chunk.append(b)
                if chunk.count == 65_536 {
                    data.append(contentsOf: chunk); chunk.removeAll(keepingCapacity: true)
                    if data.count > limit { bytes.task.cancel(); return .tooBig }
                }
            }
        } catch { return .failed }
        data.append(contentsOf: chunk)
        return data.count > limit ? .tooBig : .got(data, url: resp.url ?? url, type: http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? "", modified: http.value(forHTTPHeaderField: "Last-Modified"))
    }

    private static func html(_ url: URL) async -> (text: String, url: URL)? {
        guard let r = await get(url, accept: "text/html,application/xhtml+xml", picture: true, limit: 12_000_000), isTheirs(r.url) else { return nil }
        return (String(decoding: r.data.prefix(2_000_000), as: UTF8.self), r.url)
    }

    private static func picture(_ url: URL) async -> CGImage? {
        guard let r = await get(url, accept: "image/webp,image/jpeg,image/png,image/*;q=0.8", picture: true, limit: 20_000_000) else { return nil }
        return image(r.data)
    }
    private static func image(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double else { return nil }
        // Big enough for the top of a page on a phone, not a banner strip, and wide enough that no more than a third is cut off.
        guard max(w, h) >= 640, min(w, h) >= 360, (1.0...2.6).contains(w / h) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                           kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary)
    }

    // MARK: Judging

    /// A photo worth a page: not a logo or flat graphic, not a menu, a flyer or a screenshot. Judged on the phone.
    static func isGood(_ img: CGImage) async -> Bool {
        guard looksLikePhoto(img) else { trace("  flat graphic"); return false }
        if let obs = try? await CalculateImageAestheticsScoresRequest().perform(on: img), obs.isUtility || obs.overallScore < -0.3 { trace("  not a good picture: \(obs.overallScore)"); return false }
        // A poster or a menu is mostly words.
        if let text = try? await DetectTextRectanglesRequest().perform(on: img) {
            let area = text.reduce(0.0) { $0 + Double($1.boundingBox.width * $1.boundingBox.height) }
            if area > 0.045 || text.count > 12 { trace("  words: \(area), \(text.count)"); return false }
        }
        // A portrait of the chef or of guests isn't a picture of the place. People in a room are.
        if let faces = try? await DetectFaceRectanglesRequest().perform(on: img), faces.contains(where: { $0.boundingBox.height > 0.16 }) { trace("  a portrait"); return false }
        return true
    }

    /// A logo is mostly one flat colour with few others; a photo of food or a room isn't. Judged on a tiny copy.
    static func looksLikePhoto(_ cg: CGImage) -> Bool {
        let n = 24
        var px = [UInt8](repeating: 255, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins: [Int: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) { bins[(Int(px[i]) >> 4) << 8 | (Int(px[i + 1]) >> 4) << 4 | Int(px[i + 2]) >> 4, default: 0] += 1 }
        return Double(bins.values.max() ?? 0) / Double(n * n) < 0.35 && bins.count >= 60
    }

    // MARK: Reading a page

    private static func key(_ u: URL) -> String { (u.host() ?? "").replacingOccurrences(of: "www.", with: "") + "/" + u.path().trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() }

    /// The same picture whatever size it's asked for in.
    private static func stem(_ u: URL) -> String { (u.host() ?? "") + u.path() }

    private static func rank(_ k: PageKind) -> Int { PageKind.allCases.firstIndex(of: k) ?? 9 }

    static func kind(_ words: String) -> PageKind {
        let w = words.lowercased()
        func has(_ l: [String]) -> Bool { l.contains { w.contains($0) } }
        if has(["gallery", "photo", "galerie", "galeria", "gallerie", "lookbook", "/images", "pictures"]) { return .gallery }
        if has(["menu", "carta", "speisekarte", "karte", "cardapio"]) { return .menu }
        if has(["food", "drink", "eat", "dish", "cocktail", "kitchen", "coffee", "wine", "dining", "brunch", "lunch", "dinner"]) { return .food }
        if has(["about", "story", "our-", "space", "venue", "restaurant", "visit", "uber-uns", "a-propos", "nosotros", "location"]) { return .about }
        return .other
    }

    private static func links(in html: String, base: URL, site: URL) -> [(URL, PageKind, String)] {
        let host = (site.host() ?? "").replacingOccurrences(of: "www.", with: "").lowercased()
        let skip = ["privacy", "terms", "cookie", "login", "account", "cart", "checkout", "basket", "career", "jobs", "press", "gift", "voucher", "policy", "sitemap",
                    "legal", "impressum", "wp-json", "feed", "tel:", "mailto:", "javascript:"]
        return matches("<a\\b([^>]*)>(.{0,200}?)</a>", in: html).compactMap { g in
            guard let h = attr("href", in: g[0]), !h.hasPrefix("#"), let u = URL(string: h, relativeTo: base)?.absoluteURL,
                  (u.host() ?? "").replacingOccurrences(of: "www.", with: "").lowercased() == host else { return nil }
            let l = u.absoluteString.lowercased()
            guard !skip.contains(where: l.contains), !["pdf", "jpg", "jpeg", "png", "webp", "zip", "ics", "xml"].contains(u.pathExtension.lowercased()) else { return nil }
            let said = g[1].replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            return (u, kind(u.path() + " " + said), said)
        }
    }

    /// Pictures worth trying, best first: what the page declares for a preview, then its big photos, then backgrounds.
    /// They may live on the site's own image host (Squarespace, Wix, Shopify and the like); that's still theirs.
    /// `previews`: only the ones it declares for a preview.
    static func pictures(in html: String, base: URL, previews: Bool = false) -> [URL] {
        let junk = ["logo", "icon", "favicon", "sprite", "avatar", "badge", "placeholder", "loader", "spinner", "flag", "payment", "visa", "mastercard", "appstore",
                    "app-store", "google-play", "tripadvisor", "michelin", "pixel", "blank", "1x1", ".svg", ".gif", "data:", "facebook.com/tr", "doubleclick", "gravatar"]
        func ok(_ raw: String) -> URL? {
            let s = raw.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
            let l = s.lowercased()
            guard !s.isEmpty, !junk.contains(where: { l.contains($0) }) else { return nil }
            return URL(string: s, relativeTo: base)?.absoluteURL
        }
        func largest(_ set: String) -> String? {
            // "a.jpg 640w, b.jpg 1600w": commas also live inside some addresses, so split on ", ".
            var best: (url: String, wide: Double)?
            for part in set.components(separatedBy: ", ") {
                let bits = part.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
                guard let u = bits.first else { continue }
                let wide = bits.count > 1 ? Double(bits[1].dropLast()) ?? 0 : 0
                if best == nil || wide > best!.wide { best = (String(u), wide) }
            }
            return best?.url
        }
        var out: [URL] = []
        for g in matches("<meta\\b([^>]*)>", in: html) {
            let k = (attr("property", in: g[0]) ?? attr("name", in: g[0]) ?? "").lowercased()
            if ["og:image", "og:image:url", "og:image:secure_url", "twitter:image", "twitter:image:src"].contains(k), let c = attr("content", in: g[0]), let u = ok(c) { out.append(u) }
        }
        // Two older ways of declaring the page's picture, and the one search engines read: what the business says it looks like.
        for g in matches("<link\\b([^>]*)>", in: html) where (attr("rel", in: g[0]) ?? "").lowercased() == "image_src" { if let h = attr("href", in: g[0]), let u = ok(h) { out.append(u) } }
        for g in matches("<meta\\b([^>]*)>", in: html) where (attr("itemprop", in: g[0]) ?? "").lowercased() == "image" { if let c = attr("content", in: g[0]), let u = ok(c) { out.append(u) } }
        out += business(html).compactMap(ok)
        var seen = Set<String>()
        func once(_ l: [URL]) -> [URL] { l.filter { seen.insert($0.absoluteString.components(separatedBy: "?")[0]).inserted } }
        if previews { return once(out) }
        for g in matches("<(?:img|source)\\b([^>]*)>", in: html) {
            let t = g[0]
            let said = ((attr("alt", in: t) ?? "") + " " + (attr("class", in: t) ?? "")).lowercased()
            if junk.contains(where: { said.contains($0) }) { continue }
            if let w = attr("width", in: t).flatMap({ Int($0) }), w < 300 { continue }
            let s = (attr("srcset", in: t) ?? attr("data-srcset", in: t)).flatMap(largest)
                ?? attr("data-src", in: t) ?? attr("data-lazy-src", in: t) ?? attr("data-image", in: t) ?? attr("src", in: t)
            if let s, let u = ok(s) { out.append(u) }
        }
        for g in matches("background(?:-image)?\\s*:[^;\"'}]{0,80}url\\((?:&quot;|[\"'])?([^)\"'&]+)", in: html) { if let u = ok(g[0]) { out.append(u) } }
        // Sites drawn by script keep their pictures in the page's data.
        for g in matches("(https?:(?:\\\\?/){2}[^\"'\\s<>()]+?\\.(?:jpe?g|webp|png))", in: html) { if let u = ok(g[0]) { out.append(u) } }
        return once(out)
    }

    /// The pictures a page gives for the business itself in its schema.org data, never its logo or its dishes'.
    static func business(_ html: String) -> [String] {
        let kinds = ["restaurant", "cafeorcoffeeshop", "barorpub", "foodestablishment", "localbusiness", "bakery", "winery", "brewery", "nightclub", "fastfoodrestaurant", "icecreamshop"]
        func addresses(_ v: Any?) -> [String] {
            switch v {
            case let s as String: [s]
            case let a as [Any]: a.flatMap(addresses)
            case let d as [String: Any]: addresses(d["contentUrl"] ?? d["url"])
            default: []
            }
        }
        func walk(_ v: Any, _ depth: Int) -> [String] {
            guard depth < 6 else { return [] }
            if let a = v as? [Any] { return a.flatMap { walk($0, depth + 1) } }
            guard let d = v as? [String: Any] else { return [] }
            let types = ((d["@type"] as? [String]) ?? (d["@type"] as? String).map { [$0] } ?? []).map { $0.lowercased() }
            return (types.contains(where: kinds.contains) ? addresses(d["image"]) + addresses(d["photo"]) : []) + (d["@graph"].map { walk($0, depth + 1) } ?? [])
        }
        return matches("<script\\b[^>]*application/ld\\+json[^>]*>(.*?)</script>", in: html).flatMap { g in
            (g[0].data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }).map { walk($0, 0) } ?? []
        }
    }

    private static func matches(_ pattern: String, in s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).prefix(400).map { m in
            (1..<max(2, m.numberOfRanges)).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        }
    }
    private static func attr(_ name: String, in tag: String) -> String? {
        matches("(?:^|\\s)\(name)\\s*=\\s*[\"']([^\"']*)[\"']", in: tag).first?.first
    }
}

/// A site's robots.txt, read for us or for everyone. No file means go ahead.
struct Robots {
    private var rules: [(allow: Bool, path: String)] = []

    static func load(for url: URL) async -> Robots {
        guard let u = URL(string: "/robots.txt", relativeTo: url), let r = await SitePhotos.get(u, accept: "text/plain", limit: 500_000) else { return Robots() }
        return Robots(String(decoding: r.data, as: UTF8.self))
    }
    init() {}
    init(_ text: String) {
        var agents: [String] = [], inRules = false, ours: [(Bool, String)]?, all: [(Bool, String)] = []
        for raw in text.components(separatedBy: .newlines) {
            let l = raw.components(separatedBy: "#")[0], p = l.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count == 2 else { continue }
            switch p[0].lowercased() {
            case "user-agent":
                if inRules { agents = []; inRules = false }
                agents.append(p[1].lowercased())
                if p[1].lowercased() == "chiliapp" { ours = ours ?? [] }
            case "allow", "disallow":
                inRules = true
                guard !p[1].isEmpty else { continue }
                let rule = (p[0].lowercased() == "allow", p[1])
                if agents.contains("chiliapp") { ours = (ours ?? []) + [rule] }
                if agents.contains("*") { all.append(rule) }
            default: continue
            }
        }
        rules = (ours ?? all).map { (allow: $0.0, path: $0.1) }
    }
    /// The longest matching rule decides, and Allow wins a tie.
    func allows(_ url: URL) -> Bool {
        let path = (url.path().isEmpty ? "/" : url.path()) + (url.query().map { "?" + $0 } ?? "")
        var best: (len: Int, allow: Bool) = (-1, true)
        for r in rules where Self.match(r.path, path) {
            if r.path.count > best.len || (r.path.count == best.len && r.allow) { best = (r.path.count, r.allow) }
        }
        return best.allow
    }
    private static func match(_ rule: String, _ path: String) -> Bool {
        let end = rule.hasSuffix("$")
        let p = NSRegularExpression.escapedPattern(for: end ? String(rule.dropLast()) : rule).replacingOccurrences(of: "\\*", with: ".*")
        return path.range(of: "^" + p + (end ? "$" : ""), options: .regularExpression) != nil
    }
}
