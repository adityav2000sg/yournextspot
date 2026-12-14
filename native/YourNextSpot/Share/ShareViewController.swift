import UIKit
import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// Share a Google Maps, Apple Maps, Instagram, TikTok or Safari link into Chili: we find the place, show it,
/// and one tap puts it on your Hit list (the app picks it up next time it opens).
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel(context: extensionContext)
        let host = UIHostingController(rootView: ShareSheet(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await model.load() }
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase { case looking, found([MKMapItem]), nothing, added(String) }
    @Published var phase: Phase = .looking
    @Published var picked = 0
    private let context: NSExtensionContext?
    private var source = "a link"
    init(context: NSExtensionContext?) { self.context = context }

    func close() { context?.completeRequest(returningItems: nil) }

    func load() async {
        let (url, text) = await shared()
        let hint = await LinkReader.hint(url: url, text: text)
        source = hint.source
        let items = await LinkReader.search(hint)
        phase = items.isEmpty ? .nothing : .found(items)
    }

    func add() {
        guard case .found(let items) = phase, items.indices.contains(picked) else { return }
        let item = items[picked]
        let c = item.placemark.coordinate
        ShareInbox.append(SharedSpot(name: item.name ?? "", lat: c.latitude, lng: c.longitude,
                                     mapItemID: item.identifier?.rawValue, source: source, addedAt: .now))
        phase = .added(item.name ?? "It")
        Task { try? await Task.sleep(for: .seconds(1.2)); close() }
    }

    /// The first URL (or text) the other app shared.
    private func shared() async -> (URL?, String?) {
        let providers = (context?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        var text: String?
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                return (u, text)
            }
            if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let t = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                text = t
                if let u = t.firstURL { return (u, t) }
            }
        }
        return (nil, text)
    }
}

extension String {
    var firstURL: URL? {
        let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return d?.firstMatch(in: self, range: NSRange(startIndex..., in: self))?.url
    }
}

/// Turns a link into something Apple Maps can search for.
enum LinkReader {
    struct Hint { var query: String; var near: CLLocationCoordinate2D?; var source: String; var mapItemID: String? }

    static func hint(url: URL?, text: String?) async -> Hint {
        guard var url else { return Hint(query: text ?? "", near: nil, source: "Text") }
        // Short links (maps.app.goo.gl, goo.gl, vm.tiktok.com…) go through redirects first.
        if let expanded = await expand(url) { url = expanded }
        let host = url.host()?.lowercased() ?? ""
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ n: String) -> String? { q.first { $0.name == n }?.value }

        if host.contains("maps.apple") {
            let near = item("ll").flatMap(coord) ?? item("coordinate").flatMap(coord)
            let name = item("q") ?? item("name") ?? item("address") ?? ""
            return Hint(query: name, near: near, source: "Apple Maps", mapItemID: item("place-id") ?? item("auid"))
        }
        if host.contains("google") || host.contains("goo.gl") {
            // /maps/place/Name+Here/@1.28,103.84,17z/…
            let parts = url.pathComponents
            var name = ""
            if let i = parts.firstIndex(of: "place"), parts.count > i + 1 { name = parts[i + 1].replacingOccurrences(of: "+", with: " ") }
            if name.isEmpty { name = item("q") ?? item("query") ?? "" }
            let at = parts.first { $0.hasPrefix("@") }.map { String($0.dropFirst()) }
            let near = at.flatMap(coord) ?? item("ll").flatMap(coord)
            return Hint(query: name.removingPercentEncoding ?? name, near: near, source: "Google Maps")
        }
        // Instagram, TikTok, a restaurant's website, an article: read the page's title.
        let source = host.contains("instagram") ? "Instagram" : host.contains("tiktok") ? "TikTok" : "Safari"
        let title = await pageTitle(url) ?? text ?? ""
        return Hint(query: title, near: nil, source: source)
    }

    static func search(_ h: Hint) async -> [MKMapItem] {
        if let id = h.mapItemID.flatMap(MKMapItem.Identifier.init(rawValue:)),
           let item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem { return [item] }
        let query = h.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = String(query.prefix(120))
        r.resultTypes = .pointOfInterest
        r.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery, .foodMarket])
        if let near = h.near { r.region = MKCoordinateRegion(center: near, latitudinalMeters: 1500, longitudinalMeters: 1500) }
        return Array(((try? await MKLocalSearch(request: r).start().mapItems) ?? []).prefix(4))
    }

    private static func coord(_ s: String) -> CLLocationCoordinate2D? {
        let n = s.split(separator: ",").prefix(2).compactMap { Double($0) }
        guard n.count == 2, abs(n[0]) <= 90, abs(n[1]) <= 180 else { return nil }
        return .init(latitude: n[0], longitude: n[1])
    }

    private static func expand(_ url: URL) async -> URL? {
        let short = ["maps.app.goo.gl", "goo.gl", "vm.tiktok.com", "vt.tiktok.com", "maps.apple"]
        guard let host = url.host(), short.contains(where: { host.contains($0) }) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "GET"
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        return resp.url == url ? nil : resp.url
    }

    /// og:title, then <title>, trimmed of " • Instagram" and the like.
    private static func pageTitle(_ url: URL) async -> String? {
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data.prefix(300_000), encoding: .utf8) else { return nil }
        func grab(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let r = Range(m.range(at: 1), in: html) else { return nil }
            return String(html[r])
        }
        var t = grab("<meta[^>]+property=\"og:title\"[^>]+content=\"([^\"]+)\"") ?? grab("<title>([^<]+)</title>")
        for cut in [" • Instagram", " | TikTok", " on Instagram", " - Google Maps", " | "] {
            if let r = t?.range(of: cut) { t = String(t![..<r.lowerBound]) }
        }
        return t.map { $0.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"") }
    }
}
