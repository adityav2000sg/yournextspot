import CoreLocation

/// Dining precincts people know better than the planning district Apple Maps gives: a café on Harding Road is
/// "Dempsey", not "Tanglin". A spot belongs to one when its street is one of the precinct's streets, or when it sits
/// within the precinct's radius (nearest centre wins). New York has its neighbourhoods drawn (NewYorkEdges.swift), and Dubai has its neighbourhoods' real edges (DubaiEdges.swift), because
/// Apple's district there is "Sector", inside a "Bur Dubai" that runs to Downtown: a café on Al Wasl Road is "Al Wasl".
enum Precinct {
    private struct Zone {
        let name: String
        let lat: Double, lng: Double
        let radius: Double          // metres
        let streets: [String]       // lowercased street-name starts, matched only inside the city's box
    }

    /// Rough box around Singapore, so street names that exist elsewhere ("Club Street") never match there.
    private static func inSingapore(_ c: CLLocationCoordinate2D) -> Bool {
        (1.15...1.48).contains(c.latitude) && (103.6...104.1).contains(c.longitude)
    }

    private static let singapore: [Zone] = [
        // Dempsey Hill runs from Loewen Road to Harding Road: about 1.2 km end to end.
        Zone(name: "Dempsey", lat: 1.3045, lng: 103.8122, radius: 650, streets: ["dempsey r", "harding r", "loewen r", "minden r", "dempsey hill"]),
        Zone(name: "Tiong Bahru", lat: 1.2850, lng: 103.8312, radius: 400,
             streets: ["yong siak", "eng hoon", "seng poh", "eng watt", "moh guan", "chay yan", "guan chuan", "kim pong", "lim liak"]),
        Zone(name: "Keong Saik", lat: 1.2804, lng: 103.8417, radius: 150, streets: ["keong saik", "jiak chuan", "teck lim"]),
        Zone(name: "Duxton", lat: 1.2793, lng: 103.8430, radius: 150, streets: ["duxton"]),
        Zone(name: "Club Street", lat: 1.2818, lng: 103.8463, radius: 110, streets: ["club st", "ann siang", "gemmill"]),
        Zone(name: "Telok Ayer", lat: 1.2808, lng: 103.8484, radius: 190, streets: ["telok ayer", "amoy st", "boon tat", "mccallum"]),
        Zone(name: "Kampong Glam", lat: 1.3018, lng: 103.8590, radius: 300,
             streets: ["haji l", "arab st", "bali l", "kandahar", "baghdad st", "bussorah", "muscat st"]),
        Zone(name: "Holland Village", lat: 1.3113, lng: 103.7960, radius: 280,
             streets: ["lor mambong", "lorong mambong", "lor liput", "lorong liput", "jalan merah saga"]),
        Zone(name: "Robertson Quay", lat: 1.2908, lng: 103.8378, radius: 280, streets: ["robertson quay", "mohamed sultan"]),
        Zone(name: "Boat Quay", lat: 1.2866, lng: 103.8497, radius: 170, streets: ["boat quay", "circular r"]),
        Zone(name: "Joo Chiat", lat: 1.3120, lng: 103.9012, radius: 420, streets: ["joo chiat"]),
    ]

    /// The precinct for a spot, or nil when it isn't in one (then Apple's own area stands).
    static func name(at c: CLLocationCoordinate2D, street: String?) -> String? {
        if inDubai(c) { return dubai(at: c) }
        if inNewYork(c) { return drawn(at: c, in: newYork, north: 40.5, east: -74.1, slack: 5) }
        if inLondon(c) { return london(at: c) }
        guard inSingapore(c) else { return nil }
        if let s = street?.lowercased(), !s.isEmpty, let z = singapore.first(where: { $0.streets.contains { s.hasPrefix($0) } }) {
            return z.name
        }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        return singapore
            .map { ($0, here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng))) }
            .filter { $0.1 <= $0.0.radius }
            .min { $0.1 < $1.1 }?.0.name
    }

    /// The city of a spot that has a name here.
    static func city(at c: CLLocationCoordinate2D) -> String? {
        inDubai(c) ? "Dubai" : inNewYork(c) ? "New York" : inSingapore(c) ? "Singapore" : inLondon(c) ? "London" : nil
    }
    private static func inLondon(_ c: CLLocationCoordinate2D) -> Bool { (51.40...51.60).contains(c.latitude) && (-0.33...0.03).contains(c.longitude) }

    /// In an Australian city Apple's "city" is the suburb people say ("Surry Hills"), and its district is a council ward or a
    /// block of shops ("Crown & Baptist Streets").
    static func isSuburb(_ locality: String?, country: String) -> Bool {
        guard country.uppercased() == "AU", let l = locality, !l.isEmpty else { return false }
        return !["Sydney", "Melbourne", "Brisbane", "Perth", "Adelaide", "Hobart", "Canberra", "Darwin"].contains(l)
    }

    /// India's districts come as a trail, smallest first: "Trade World, Kamla Mills Compound, Lower Parel" is Lower Parel.
    /// Melbourne's council wards ("Nicholls Ward", which is Fitzroy) are nobody's neighbourhood: empty.
    static func plain(_ district: String, country: String) -> String {
        if country.uppercased() == "AU", district.hasSuffix(" Ward") { return "" }
        guard country.uppercased() == "IN", district.contains(",") else { return district }
        let parts = district.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.last { !$0.contains(where: \.isNumber) } ?? parts.last ?? district
    }

    private static func london(at c: CLLocationCoordinate2D) -> String? {
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        return LondonAreas.all.map { ($0.name, here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) / $0.reach) }
            .filter { $0.1 <= 1 }.min { $0.1 < $1.1 }?.0
    }

    // MARK: Dubai and New York, by their real edges

    private static func inDubai(_ c: CLLocationCoordinate2D) -> Bool {
        (24.95...25.35).contains(c.latitude) && (55.0...55.5).contains(c.longitude)
    }

    /// Apple has "Manhattan" or "Brooklyn" for all of it. What isn't drawn (NewYorkEdges.swift) stays that way.
    private static func inNewYork(_ c: CLLocationCoordinate2D) -> Bool {
        (40.60...40.88).contains(c.latitude) && (-74.03...(-73.88)).contains(c.longitude)
    }

    private struct Shape {
        let name: String
        let y: [Double], x: [Double]        // ten-thousandths of a degree from the city's own corner
        let north: ClosedRange<Double>, east: ClosedRange<Double>

        init(_ name: String, _ edge: String) {
            self.name = name
            let corners = edge.split(separator: " ").map { $0.split(separator: ",").compactMap { Double($0) } }.filter { $0.count == 2 }
            y = corners.map { $0[0] }; x = corners.map { $0[1] }
            north = (y.min() ?? 0)...(y.max() ?? 0); east = (x.min() ?? 0)...(x.max() ?? 0)
        }

        func holds(_ py: Double, _ px: Double) -> Bool {
            guard y.count > 2, north.contains(py), east.contains(px) else { return false }
            var inside = false, j = y.count - 1
            for i in y.indices {
                if (y[i] > py) != (y[j] > py), px < (x[j] - x[i]) * (py - y[i]) / (y[j] - y[i]) + x[i] { inside.toggle() }
                j = i
            }
            return inside
        }

        /// How far outside, in ten-thousandths of a degree north (about 11 m each).
        func off(_ py: Double, _ px: Double) -> Double {
            let k = 0.85        // a degree east is about that much of a degree north: 0.905 in Dubai, 0.76 in New York
            var best = Double.infinity, j = y.count - 1
            for i in y.indices {
                let ay = y[j] - py, ax = (x[j] - px) * k, dy = y[i] - y[j], dx = (x[i] - x[j]) * k
                let t = max(0, min(1, -(ay * dy + ax * dx) / max(dy * dy + dx * dx, 1e-9)))
                best = min(best, hypot(ay + t * dy, ax + t * dx))
                j = i
            }
            return best
        }
    }

    /// Smallest first: City Walk sits inside Al Wasl.
    private static let shapes = DubaiEdges.all.map { Shape($0.name, $0.edge) }

    /// No edges to be had for these, so well inside them.
    private static let circles: [(name: String, lat: Double, lng: Double, radius: Double)] = [
        ("Al Barsha", 25.1080, 55.2010, 1700), ("Dubai Sports City", 25.0400, 55.2190, 1100),
    ]

    private static let newYork = NewYorkEdges.all.map { Shape($0.name, $0.edge) }

    /// The shape a spot is in, or the nearest one within the slack (about 11 m each): a gap along a big road, a beach kiosk.
    private static func drawn(at c: CLLocationCoordinate2D, in shapes: [Shape], north: Double, east: Double, slack: Double) -> String? {
        let y = (c.latitude - north) * 10_000, x = (c.longitude - east) * 10_000
        if let s = shapes.first(where: { $0.holds(y, x) }) { return s.name }
        guard slack > 0, let near = shapes.map({ ($0.name, $0.off(y, x)) }).min(by: { $0.1 < $1.1 }), near.1 <= slack else { return nil }
        return near.0
    }

    private static func dubai(at c: CLLocationCoordinate2D) -> String? {
        if let s = drawn(at: c, in: shapes, north: 24.9, east: 55, slack: 0) { return s }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        if let round = circles.first(where: { here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) <= $0.radius }) { return round.name }
        return drawn(at: c, in: shapes, north: 24.9, east: 55, slack: 27)
    }

    /// Apple's halves of Dubai, given for a spot that is in neither Bur Dubai nor Deira proper, and the islands whole cities
    /// stand on: no name is better than those.
    static func tooWide(_ area: String, at c: CLLocationCoordinate2D) -> Bool {
        if ["singapore island", "long island", "hong kong island"].contains(area.lowercased()) { return true }
        guard inDubai(c), ["bur dubai", "bar dubai", "deira"].contains(area.trimmingCharacters(in: .whitespaces).lowercased()) else { return false }
        return dubai(at: c)?.caseInsensitiveCompare(area) != .orderedSame
    }
}
