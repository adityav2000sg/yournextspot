import Foundation
import MapKit

/// Is this place on Apple Maps the one on the list? A wrong place is worse than none, so sharing a word isn't enough:
/// with the city, the area, the kind of place and the food set aside, what's left has to be the same on both sides.
/// "Hachi" isn't "Ken Hachi", and "Ah Boy Koay Teow Th'ng" isn't "Ah Boy Fruit Rojak". Pure: scripts/listed-name-test.swift.
enum ListedName {
    /// `areas`: the city asked about, and the neighbourhood, city and country Apple files it under.
    static func same(_ listed: String, _ found: String, areas: [String] = []) -> Bool {
        let a = words(cut(listed)), b = words(cut(found))
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.joined() == b.joined() { return true }
        // Both name a dish, and not the same one: two places.
        let foodA = Set(a).intersection(food), foodB = Set(b).intersection(food)
        if !foodA.isEmpty, !foodB.isEmpty, foodA.isDisjoint(with: foodB) { return false }
        let near = areas.flatMap(words)
        let x = core(a, near), y = core(b, near)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return close(x.joined(), y.joined()) || Set(x) == Set(y)
    }

    /// The one it is among Apple's first few answers, the plainest match first. Nil when none of them is.
    static func pick(_ items: [MKMapItem], name: String, city: String, near: CLLocationCoordinate2D? = nil) -> MKMapItem? {
        // A place Apple hasn't filed counts, and so does a hotel: many a listed table is an inn's.
        let served: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket, .hotel]
        let here = near.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let fit = items.filter { $0.pointOfInterestCategory.map(served.contains) ?? true }.prefix(8).filter { m in
            let p = m.placemark
            // Only this far: the same name in another city is another place.
            if let here, let at = p.location, at.distance(from: here) > 40_000 { return false }
            return same(name, m.name ?? "", areas: [city, p.locality, p.subLocality, p.subAdministrativeArea, p.administrativeArea, p.country].compactMap { $0 })
        }
        let plain = words(name).joined()
        return fit.first { words($0.name ?? "").joined() == plain } ?? fit.first
    }

    /// "FZN by Björn Frantzén", "Ali Ocakbaşı (Karaköy)": the name is the part before.
    private static func cut(_ s: String) -> String {
        var n = s
        for sep in [" by ", " (", " | ", " @ "] { if let r = n.range(of: sep, options: .caseInsensitive), r.lowerBound > n.startIndex { n = String(n[..<r.lowerBound]) } }
        return n
    }
    static func words(_ s: String) -> [String] {
        var n = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        // Letters of their own, which folding leaves alone.
        for (from, to) in [("ı", "i"), ("ł", "l"), ("ø", "o"), ("đ", "d"), ("ß", "ss"), ("æ", "ae"), ("œ", "oe"), ("'", ""), ("’", ""), ("`", "")] { n = n.replacingOccurrences(of: from, with: to) }
        return n.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    /// What makes the name this place's own. A name that's all kind and area ("Bar Sathorn") keeps every word.
    private static func core(_ w: [String], _ areas: [String]) -> [String] {
        let own = w.filter { x in !kind.contains(x) && !food.contains(x) && !areas.contains { $0 == x || x.count >= 5 && $0.hasPrefix(x) } }
        return own.isEmpty ? w : own
    }
    /// The same, or one letter apart in a long name: "Miyamaso", "Miyamasou".
    private static func close(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let x = Array(a), y = Array(b)
        guard min(x.count, y.count) >= 8, abs(x.count - y.count) <= 1 else { return false }
        var i = 0
        while i < min(x.count, y.count), x[i] == y[i] { i += 1 }
        let restA = x.count > y.count ? x[(i + 1)...] : x.count == y.count ? x[(i + 1)...] : x[i...]
        let restB = y.count > x.count ? y[(i + 1)...] : x.count == y.count ? y[(i + 1)...] : y[i...]
        return restA.elementsEqual(restB)
    }

    private static let kind: Set<String> = [
        "the", "and", "n", "restaurant", "restaurante", "ristorante", "restaurace", "restauracja", "restoran", "lokanta", "lokantasi", "mutfagi",
        "cafe", "caffe", "kafe", "kawiarnia", "coffee", "roasters", "roastery", "bar", "pub", "bistro", "brasserie", "bakery", "eatery", "kitchen", "dining",
        "shop", "store", "cuisine", "exclusive", "cocktail", "cocktails", "wine",
    ]
    private static let food: Set<String> = [
        "sushi", "ramen", "soba", "teuchisoba", "udon", "noodle", "noodles", "mee", "mian", "pizza", "pizzeria", "pasta", "roti", "koay", "kway", "teow", "thng",
        "rojak", "laksa", "curry", "satay", "prawn", "seafood", "steakhouse", "burger", "burgers", "taco", "tacos", "kebab", "tempura", "yakitori", "hand", "roll",
        "japanese", "thai", "chinese", "italian", "french", "indian", "turkish", "swiss", "nyonya", "korean", "vietnamese", "mexican",
    ]
}
