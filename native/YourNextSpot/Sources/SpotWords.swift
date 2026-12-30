#if !APPCLIP
import Foundation
import Vision
import ImageIO

// What the app and the share card inside other apps both read out of a link, a caption or a screenshot. The share
// extension compiles this file too, so nothing here may use the Store or a screen.

/// POST /links/read: the server reads a TikTok, Instagram or web page and pulls out what look like place names.
struct LinkRead: Decodable {
    var kind: String?
    var caption: String
    var author: String?
    var thumbnail: String?
    var names: [String]
    var city: String?
}

enum SpotFinder {
    /// "From TikTok", "From Instagram", "From eater.com", "From a screenshot".
    static func source(url: URL?, kind: String? = nil, image: Bool = false) -> String {
        if let kind { if kind == "tiktok" { return "From TikTok" }; if kind == "instagram" { return "From Instagram" } }
        guard let host = url?.host()?.lowercased() else { return image ? "From a screenshot" : "From a note" }
        if host.contains("tiktok") { return "From TikTok" }
        if host.contains("instagram") || host == "instagr.am" { return "From Instagram" }
        if host.contains("google") || host.contains("goo.gl") { return "From Google Maps" }
        if host.contains("maps.apple") { return "From Apple Maps" }
        let bare = host.replacingOccurrences(of: "www.", with: "").replacingOccurrences(of: "m.", with: "", options: .anchored)
        return "From \(bare)"
    }

    /// Instagram, Facebook and Threads don't let apps read their pages, so Chili never opens one: from there, it goes by the
    /// words that came with the link, a screenshot, or the name you type.
    static func isMeta(_ url: URL) -> Bool {
        let h = url.host()?.lowercased() ?? ""
        return ["instagram.com", "instagr.am", "ig.me", "facebook.com", "fb.com", "fb.watch", "fb.me", "threads.net", "threads.com"]
            .contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Words a caption uses that are never a place's name.
    private static let stop: Set<String> = ["the", "a", "best", "top", "my", "new", "this", "food", "foodie", "eats", "date night", "must try",
        "hidden gem", "brunch", "coffee", "cafe", "café", "bar", "bars", "restaurant", "restaurants", "spot", "spots", "fyp", "foryou",
        "viral", "tiktok", "reels", "instagram", "menu", "open", "hours", "follow", "like", "share", "comment", "save", "link in bio",
        "delivery", "order", "book", "reservations", "today", "tonight", "welcome", "thank you", "thanks"]

    private static func tidy(_ s: some StringProtocol) -> String? {
        var t = String(s)
        t = t.unicodeScalars.filter { !($0.properties.isEmoji && $0.value > 0x2000) }.map(String.init).joined()
        t = t.replacingOccurrences(of: "#", with: " ").replacingOccurrences(of: "_", with: " ")
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        t = t.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces).subtracting(CharacterSet(charactersIn: "&'")))
        guard (2...48).contains(t.count), t.rangeOfCharacter(from: .letters) != nil, !stop.contains(t.lowercased()) else { return nil }
        // A sentence isn't a name.
        guard t.split(separator: " ").count <= 6 else { return nil }
        return t
    }

    /// Likely place names in a caption or a page title, best first: after a pin, after "at", @handles, then short lines.
    static func names(in raw: String) -> [String] {
        var out: [String] = []
        func add(_ s: some StringProtocol) {
            guard let t = tidy(s), !out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
            out.append(t)
        }
        let breaks = CharacterSet(charactersIn: "\n|•·,;!?()[]")
        // "📍 Burnt Ends, Dempsey"
        for part in raw.components(separatedBy: "📍").dropFirst() {
            if let first = part.components(separatedBy: breaks).first { add(first) }
        }
        // "dinner at Candlenut in Dempsey": the capitalised words after "at" or "@ ".
        if let re = try? NSRegularExpression(pattern: "(?:\\bat|@)\\s+((?:[A-Z0-9][\\w'&.-]*\\s?){1,5})") {
            for m in re.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
                if let r = Range(m.range(at: 1), in: raw) { add(raw[r]) }
            }
        }
        // @burntends.sg
        if let re = try? NSRegularExpression(pattern: "@([A-Za-z0-9_.]{3,30})") {
            for m in re.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
                if let r = Range(m.range(at: 1), in: raw) {
                    var h = String(raw[r]).replacingOccurrences(of: ".", with: " ")
                    for tail in [" sg", " ldn", " nyc", " official", " restaurant", " bar", " cafe"] where h.lowercased().hasSuffix(tail) { h = String(h.dropLast(tail.count)) }
                    add(h)
                }
            }
        }
        // Short lines (a page title, a screenshot's lines), each on its own.
        for line in raw.components(separatedBy: breaks) { add(line) }
        return Array(out.prefix(6))
    }

    /// The lines in a screenshot, biggest text first: a shopfront's or a post's name is usually the largest thing on it.
    static func read(image url: URL) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            let lines = (req.results ?? []).compactMap { o -> (String, CGFloat)? in
                guard let t = o.topCandidates(1).first, t.confidence > 0.4 else { return nil }
                return (t.string, o.boundingBox.height)
            }
            return lines.sorted { $0.1 > $1.1 }.map(\.0)
        }.value
    }

    /// When the server's reader can't help: the page's own title (og:title, then <title>).
    static func pageTitle(_ url: URL) async -> String? {
        guard !isMeta(url) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req), let html = String(data: data.prefix(300_000), encoding: .utf8) else { return nil }
        func grab(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)), let r = Range(m.range(at: 1), in: html) else { return nil }
            return String(html[r])
        }
        var t = grab("<meta[^>]+property=\"og:title\"[^>]+content=\"([^\"]+)\"") ?? grab("<title>([^<]+)</title>")
        for cut in [" • Instagram", " | TikTok", " on Instagram", " - Google Maps", " | "] {
            if let r = t?.range(of: cut) { t = String(t![..<r.lowerBound]) }
        }
        return t.map { $0.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"") }
    }
}
#endif
