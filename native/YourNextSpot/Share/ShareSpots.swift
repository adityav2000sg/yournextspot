import Foundation
import MapKit

/// The app's kinds, without the app: KindHints files a place here exactly as it does there.
enum Experience: String {
    case restaurant, coffee, bar
    var single: String { switch self { case .restaurant: "Restaurant"; case .coffee: "Café"; case .bar: "Bar" } }
}

extension SharedPlace {
    /// The same place, under the same id, as the app makes of the same find on Apple Maps (Place(item:)).
    init(item: MKMapItem) {
        let pm = item.placemark, c = pm.coordinate, name = item.name ?? "", cc = pm.isoCountryCode ?? ""
        let state = ["SG": "Singapore", "HK": "Hong Kong", "MO": "Macau", "MC": "Monaco", "VA": "Vatican City", "GI": "Gibraltar"][cc.uppercased()]
        func readable(_ s: String?) -> String {
            guard let s, !(Locale.current.language.script == .latin && s.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value >= 0x370 && !(0x1E00...0x1EFF).contains($0.value) }) else { return "" }
            return s
        }
        let city = [state, pm.locality, pm.subAdministrativeArea, pm.administrativeArea].map(readable).first { !$0.isEmpty } ?? ""
        // "Sector 15" or "3" is no name to show.
        let town = state.map { (pm.subLocality ?? "").isEmpty && !(pm.locality ?? "").hasPrefix($0) } ?? false   // "Wan Chai", in Hong Kong
        let district = Precinct.isSuburb(pm.locality, country: cc) ? "" : Precinct.plain(readable(town ? pm.locality : pm.subLocality), country: cc)
        let area = Precinct.name(at: c, street: pm.thoroughfare) ?? (district.contains(where: \.isNumber) || district == city || Precinct.tooWide(district, at: c) ? "" : district)
        self.init(id: item.identifier?.rawValue ?? "\(name.isEmpty ? "place" : name)@\(String(format: "%.4f,%.4f", c.latitude, c.longitude))",
                  name: name.isEmpty ? "Place" : name, kind: KindHints.experience(name: name, category: item.pointOfInterestCategory).rawValue,
                  area: area, city: city, country: cc, lat: c.latitude, lng: c.longitude)
    }

    /// "Café in Dempsey".
    var line: String {
        let at = area.isEmpty ? city : area
        switch kind {
        case "coffee": return at.isEmpty ? String(localized: "Café") : String(localized: "Café in \(at)")
        case "bar": return at.isEmpty ? String(localized: "Bar") : String(localized: "Bar in \(at)")
        default: return at.isEmpty ? String(localized: "Restaurant") : String(localized: "Restaurant in \(at)")
        }
    }
}

/// Apple Maps, asked from the card.
enum ShareSpots {
    private static let kinds = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery, .foodMarket])

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    static func search(_ query: String, near: CLLocationCoordinate2D?) async -> [SharedPlace] {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = String(query.prefix(80))
        r.resultTypes = .pointOfInterest
        r.pointOfInterestFilter = kinds
        if let near { r.region = MKCoordinateRegion(center: near, latitudinalMeters: 30_000, longitudinalMeters: 30_000) }
        let items = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
        var out: [SharedPlace] = []
        for p in items.map(SharedPlace.init(item:)) where !out.contains(where: { $0.id == p.id }) { out.append(p) }
        return out
    }

    /// Up to three for the names read out of what was shared. `sure`: just one, and it carries the name.
    static func find(_ names: [String], near: CLLocationCoordinate2D?) async -> (places: [SharedPlace], sure: Bool) {
        var good: [SharedPlace] = [], maybe: [SharedPlace] = []
        for name in names.prefix(4) {
            let n = fold(name)
            for (i, p) in await search(name, near: near).enumerated() where !(good + maybe).contains(where: { $0.id == p.id }) {
                let f = fold(p.name)
                if f == n || n.count >= 4 && f.hasPrefix(n) { good.append(p) } else if i == 0 { maybe.append(p) }
            }
            if good.count >= 3 { break }
        }
        return (Array((good + maybe).prefix(3)), good.count == 1)
    }
}

/// The two things the card asks Chili's server.
enum ShareServer {
    enum Sent { case yes, no, later }

    private static func base(_ feed: ShareCardFeed) -> URL {
        #if DEBUG
        if let s = feed.local, let u = URL(string: s), ["localhost", "127.0.0.1"].contains(u.host() ?? "") { return u }
        #endif
        return URL(string: "https://server-production-86e3bd3e.up.railway.app")!
    }

    private static func post(_ path: String, _ body: some Encodable, _ feed: ShareCardFeed) async -> (Int, Data)? {
        guard let token = ShareAccess.get(), let data = try? JSONEncoder().encode(body) else { return nil }
        let home = base(feed)
        var req = URLRequest(url: home.appendingPathComponent("api/native" + path), timeoutInterval: 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Bundle.main.preferredLocalizations.first ?? "en", forHTTPHeaderField: "Accept-Language")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let s = feed.store { req.setValue(s, forHTTPHeaderField: "X-Store-Country") }
        req.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Time-Zone")
        req.httpBody = data
        guard let (d, r) = try? await URLSession.shared.data(for: req), let h = r as? HTTPURLResponse, h.url?.host == home.host else { return nil }
        return (h.statusCode, d)
    }

    /// What the server read off a TikTok or a web page. It never opens Instagram's.
    static func read(_ url: URL, _ feed: ShareCardFeed) async -> LinkRead? {
        struct Ask: Encodable { let url: String }
        guard let (status, d) = await post("/links/read", Ask(url: url.absoluteString), feed), (200..<300).contains(status) else { return nil }
        return try? JSONDecoder().decode(LinkRead.self, from: d)
    }

    /// The place somebody already said this post is about. Apple Maps says what it's called; the server's words aren't shown.
    static func known(_ url: URL, _ feed: ShareCardFeed) async -> SharedPlace? {
        struct Ask: Encodable { let url: String }
        struct Found: Decodable { struct Spot: Decodable { let key: String }; let place: Spot? }
        guard let (status, d) = await post("/links/place/find", Ask(url: url.absoluteString), feed), status == 200,
              let key = (try? JSONDecoder().decode(Found.self, from: d))?.place?.key, let id = MKMapItem.Identifier(rawValue: key),
              let item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem else { return nil }
        return SharedPlace(item: item)
    }

    /// The same message the app sends. No answer: the app sends it when it next opens, under the same id.
    static func send(_ p: SharedPlace, link: String?, id: String, to friend: String, want: Bool, _ feed: ShareCardFeed) async -> Sent {
        struct Spot: Encodable { let key: String, name: String, experience: String, cuisine: String, area: String, city: String, country: String, lat: Double, lng: Double, applePlaceId: String }
        struct Body: Encodable { let id: String, placeKey: String, place: Spot, link: String?, want: Bool }
        let spot = Spot(key: p.id, name: p.name, experience: p.kind, cuisine: (Experience(rawValue: p.kind) ?? .restaurant).single, area: p.area, city: p.city,
                        country: p.country, lat: p.lat, lng: p.lng, applePlaceId: p.id)
        guard let (status, d) = await post("/chats/with/\(friend)/places", Body(id: id, placeKey: p.id, place: spot, link: link, want: want), feed) else { return .later }
        // Our server always answers in JSON; a hotel's wifi page doesn't, and saves nothing.
        guard (try? JSONSerialization.jsonObject(with: d)) != nil else { return .later }
        if (200..<300).contains(status) { return .yes }
        return status >= 500 || [401, 408, 429].contains(status) ? .later : .no
    }
}
