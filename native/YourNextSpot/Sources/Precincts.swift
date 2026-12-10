import CoreLocation

/// Dining precincts people know better than the planning district Apple Maps gives: a café on Harding Road is
/// "Dempsey", not "Tanglin". A spot belongs to one when its street is one of the precinct's streets, or when it sits
/// within the precinct's radius (nearest centre wins). Singapore for now; add other cities the same way.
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
}
