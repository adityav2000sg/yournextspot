import Foundation
import MapKit

// MARK: - Guide picks: places someone trustworthy vouches for (the 50 Best lists, MICHELIN, the best coffee lists,
// Chili's own picks). The server sends names; the phone finds each on Apple Maps and keeps them for a day per city,
// so Recommend me starts from vouched places instead of whatever happens to be nearby.

@MainActor
final class GuidePicks {
    static let shared = GuidePicks()

    struct Item: Decodable { let name: String; let kind: String?; let line: String?; let source: String?; let url: String?; let lists: [String]? }
    private struct Out: Decodable { let city: String?; let covered: Bool?; let places: [Item] }

    /// One resolved place, and who vouched for it.
    struct Found: Codable {
        let place: Place
        let line: String
        let source: String?
        let url: String?
        let website: Bool
    }
    private struct Cache: Codable { var at: Date; var found: [Found]; var tried: [String] }

    private var cache: [String: Cache] = [:]
    private var loading = Set<String>()
    private static let ttl: TimeInterval = 24 * 3600

    private init() {
        if let d = UserDefaults.standard.data(forKey: "guide.cache"), let c = try? JSONDecoder().decode([String: Cache].self, from: d) { cache = c }
    }
    private func save() { if let d = try? JSONEncoder().encode(cache) { UserDefaults.standard.set(d, forKey: "guide.cache") } }

    private static func key(_ city: City, _ kind: Experience) -> String { "\(city.id)|\(kind.rawValue)" }

    /// What's resolved so far for a city and kind (fresh within a day).
    func places(in city: City, kind: Experience) -> [Found] {
        guard let c = cache[Self.key(city, kind)], Date.now.timeIntervalSince(c.at) < Self.ttl else { return [] }
        return c.found
    }

    /// Fetch the guide list and resolve the names on Apple Maps, strongest first, a few at a time. What's found
    /// is usable straight away, so the first pick doesn't wait for all sixty.
    func load(city: City, kinds: [Experience]) async {
        guard !city.id.isEmpty, API.token != nil, !AppConfig.demo else { return }
        for kind in kinds {
            let key = Self.key(city, kind)
            if let c = cache[key], Date.now.timeIntervalSince(c.at) < Self.ttl, c.tried.count >= 60 || c.found.count >= 40 { continue }
            guard !loading.contains(key) else { continue }
            loading.insert(key); defer { loading.remove(key) }
            let k = kind == .coffee ? "coffee" : kind == .bar ? "bar" : "restaurant"
            guard let out: Out = try? await API.call("GET", "/recs/guide", query: ["city": city.name, "kind": k, "limit": "60"]) else { continue }
            if out.covered == false { cache[key] = Cache(at: .now, found: [], tried: []); save(); continue }
            var c = cache[key].flatMap { Date.now.timeIntervalSince($0.at) < Self.ttl ? $0 : nil } ?? Cache(at: .now, found: [], tried: [])
            let region = MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: max(city.span * 3, 0.3), longitudeDelta: max(city.span * 3, 0.3)))
            let todo = out.places.filter { !c.tried.contains($0.name) }
            for start in stride(from: 0, to: todo.count, by: 4) {
                let chunk = Array(todo[start..<min(start + 4, todo.count)])
                let found = await withTaskGroup(of: (Item, MKMapItem?).self) { g in
                    for it in chunk { g.addTask { (it, await Self.resolve(it.name, in: region)) } }
                    var r: [(Item, MKMapItem?)] = []
                    for await x in g { r.append(x) }
                    return r
                }
                for (it, m) in found {
                    c.tried.append(it.name)
                    guard let m else { continue }
                    var p = Place(item: m)
                    guard p.cityKey == city.id, !c.found.contains(where: { $0.place.id == p.id }) else { continue }
                    p.experience = kind
                    c.found.append(Found(place: p, line: it.line ?? it.source ?? String(localized: "On \(locCity(city.name))'s best lists"), source: it.source, url: it.url, website: m.url != nil))
                }
                cache[key] = c
                save()
            }
        }
    }

    private nonisolated static func resolve(_ name: String, in region: MKCoordinateRegion) async -> MKMapItem? {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = name
        req.resultTypes = .pointOfInterest
        req.region = region
        for attempt in 0..<3 {
            do {
                let items = try await MKLocalSearch(request: req).start().mapItems
                let named = items.prefix(8).filter { m in
                    guard let n = m.name else { return false }
                    return HistoryImport.similarity(name, n) >= 0.6 || HistoryImport.similarity(n, name) >= 0.6
                }
                // The one in this city, when Apple also knows the name somewhere else.
                return named.first { m in
                    let c = m.placemark.coordinate
                    return abs(c.latitude - region.center.latitude) <= region.span.latitudeDelta / 2
                        && abs(c.longitude - region.center.longitude) <= region.span.longitudeDelta / 2
                } ?? named.first
            } catch let e as MKError where e.code == .loadingThrottled {
                try? await Task.sleep(for: .seconds(3 * (attempt + 1)))
            } catch { return nil }
        }
        return nil
    }
}
