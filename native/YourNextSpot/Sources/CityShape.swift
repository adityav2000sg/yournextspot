#if !APPCLIP
import Foundation

// MARK: - A city's own outline, for the map a trip is made on
//
// About 300 cities' real shapes, kept on the phone: nothing is asked of a server. Each one was chosen and looked at by hand
// (scripts/city-outlines). A city that isn't here, or whose places turn out to lie elsewhere, has its plain street map and
// never anything bigger, such as its country.
//
// The shapes are from Overture Maps: © OpenStreetMap contributors, Esri and geoBoundaries. Their licences ask for the credit
// wherever an outline shows, and for this data to stay open (Resources/city-outlines.json, ODbL).

struct CityShape: Equatable, Sendable {
    struct Point: Equatable, Sendable { var lat: Double, lng: Double }
    /// The largest piece first; islands and parts across the water after it.
    let rings: [[Point]]
    let south: Double, west: Double, north: Double, east: Double

    init?(rings: [[Point]]) {
        let all = rings.flatMap { $0 }
        guard let s = all.map(\.lat).min(), let n = all.map(\.lat).max(), let w = all.map(\.lng).min(), let e = all.map(\.lng).max() else { return nil }
        self.rings = rings; south = s; west = w; north = n; east = e
    }

    func holds(_ p: Point) -> Bool {
        guard p.lat >= south, p.lat <= north, p.lng >= west, p.lng <= east else { return false }
        return rings.contains { r in
            var inside = false, j = r.count - 1
            for i in r.indices {
                let a = r[i], b = r[j]
                if (a.lat > p.lat) != (b.lat > p.lat), p.lng < (b.lng - a.lng) * (p.lat - a.lat) / (b.lat - a.lat) + a.lng { inside.toggle() }
                j = i
            }
            return inside
        }
    }

    /// Whether these places belong inside it. A few always lie just over the edge; when it's many, the shape is the wrong one to show.
    func fits(_ places: [Point]) -> Bool {
        places.count < 4 || places.filter(holds).count * 10 >= places.count * 7
    }

    /// The file: "delhi|IN" to its rings, each one a first point and then the steps from it, in ten-thousandths of a degree (about 11 m), east then north.
    static func read(_ data: Data) -> [String: CityShape] {
        guard let raw = try? JSONDecoder().decode([String: [[Int]]].self, from: data) else { return [:] }
        return raw.compactMapValues { rings in
            CityShape(rings: rings.compactMap { r in
                guard r.count >= 6, r.count.isMultiple(of: 2) else { return nil }
                var x = 0, y = 0
                return stride(from: 0, to: r.count, by: 2).map { i in x += r[i]; y += r[i + 1]; return Point(lat: Double(y) / 10_000, lng: Double(x) / 10_000) }
            })
        }
    }

    private static let all = Task.detached(priority: .userInitiated) {
        read(Bundle.main.url(forResource: "city-outlines", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data())
    }
    /// The one for a city, by TripCity.key ("delhi|IN"). `at` is where the city was found: another place of the same name has no outline.
    static func of(_ key: String, at: Point?) async -> CityShape? {
        guard let s = await all.value[key] else { return nil }
        guard let p = at else { return s }
        return p.lat > s.south - 0.3 && p.lat < s.north + 0.3 && p.lng > s.west - 0.3 && p.lng < s.east + 0.3 ? s : nil
    }
}
#endif
