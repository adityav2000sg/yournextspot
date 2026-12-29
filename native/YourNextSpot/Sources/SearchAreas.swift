import MapKit
import CoreLocation

/// What people type that Apple's search doesn't understand: nicknames for places, and the area a spot is in
/// ("Dempsey", "Holland V") when Apple's address says something else ("Tanglin", "Lorong Mambong").
enum SearchWords {
    /// Nicknames, folded to lowercase. Add new ones here.
    static let aliases: [String: String] = [
        "dtf": "Din Tai Fung",
        "ps": "PS.Cafe",
        "maccas": "McDonald's", "mcd": "McDonald's", "mcds": "McDonald's",
        "starbs": "Starbucks",
        "b&c": "Baker & Cook", "b and c": "Baker & Cook",
    ]

    struct Area {
        let name: String
        let center: CLLocationCoordinate2D
        let radius: Double
    }

    /// Areas people say, with what they call them. Singapore for now; anywhere else goes through Apple's own
    /// address lookup (see PlaceSearch).
    private static let areas: [(names: [String], area: Area)] = {
        func a(_ names: [String], _ lat: Double, _ lng: Double, _ r: Double = 1000) -> ([String], Area) {
            (names, Area(name: names[0].capitalized, center: .init(latitude: lat, longitude: lng), radius: r))
        }
        return [
            a(["dempsey", "dempsey hill", "dempsey road", "tanglin village"], 1.3045, 103.8122),
            a(["holland village", "holland v", "hv", "holland"], 1.3113, 103.7960),
            a(["tiong bahru"], 1.2850, 103.8312),
            a(["keong saik"], 1.2804, 103.8417, 600),
            a(["duxton", "duxton hill"], 1.2793, 103.8430, 600),
            a(["club street", "club st", "ann siang"], 1.2818, 103.8463, 600),
            a(["telok ayer"], 1.2808, 103.8484, 700),
            a(["kampong glam", "arab street", "haji lane"], 1.3018, 103.8590),
            a(["robertson quay"], 1.2908, 103.8378),
            a(["boat quay"], 1.2866, 103.8497, 700),
            a(["joo chiat"], 1.3120, 103.9012),
            a(["orchard", "orchard road"], 1.3040, 103.8318, 1300),
            a(["tanjong pagar", "tg pagar"], 1.2765, 103.8446),
            a(["chinatown"], 1.2836, 103.8443),
            a(["bugis"], 1.3005, 103.8558),
            a(["marina bay", "mbs", "marina bay sands"], 1.2834, 103.8607, 1200),
            a(["clarke quay"], 1.2906, 103.8465, 700),
            a(["katong"], 1.3050, 103.9050),
            a(["siglap"], 1.3130, 103.9260),
            a(["novena"], 1.3204, 103.8438),
            a(["bukit timah"], 1.3294, 103.8021, 1800),
            a(["river valley"], 1.2953, 103.8340),
            a(["serangoon gardens"], 1.3633, 103.8655),
            a(["upper thomson", "thomson"], 1.3540, 103.8340, 1300),
            a(["little india"], 1.3066, 103.8518),
            a(["raffles place", "cbd"], 1.2840, 103.8514),
            a(["sentosa"], 1.2494, 103.8303, 2000),
            a(["jewel", "jewel changi"], 1.3602, 103.9898, 500),
        ].map { ($0.0, $0.1) }
    }()

    /// Lowercase, "&" and "and" the same, extra spaces gone.
    static func normalise(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "&", with: " and ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// The query with any nickname spelled out (whole words only).
    static func expand(_ q: String) -> String {
        var words = q.split(separator: " ").map(String.init)
        // Two-word nicknames first ("b and c"), then single words.
        let n = normalise(q)
        for (k, v) in aliases where k.contains(" ") || k.contains("&") {
            let nk = normalise(k)
            if n == nk || n.hasPrefix(nk + " ") || n.hasSuffix(" " + nk) || n.contains(" " + nk + " ") {
                return n.replacingOccurrences(of: nk, with: v)
            }
        }
        for i in words.indices {
            guard let v = aliases[words[i].lowercased()] else { continue }
            // "ps cafe" already says it.
            if i + 1 < words.count, v.lowercased().contains(words[i + 1].lowercased().folding(options: .diacriticInsensitive, locale: nil)) { continue }
            words[i] = v
        }
        return words.joined(separator: " ")
    }

    /// An area named at the start or end of the query: the area, and the query without it.
    static func area(in q: String) -> (area: Area, rest: String)? {
        let words = normalise(q).split(separator: " ").map(String.init)
        guard words.count >= 2 else { return nil }
        for n in stride(from: min(3, words.count - 1), through: 1, by: -1) {
            let head = words.prefix(n).joined(separator: " "), tail = words.suffix(n).joined(separator: " ")
            if let hit = areas.first(where: { $0.names.contains(tail) }) { return (hit.area, words.dropLast(n).joined(separator: " ")) }
            if let hit = areas.first(where: { $0.names.contains(head) }) { return (hit.area, words.dropFirst(n).joined(separator: " ")) }
        }
        return nil
    }

    /// The same name with less in it, for when the whole thing finds nothing. `same`: without what Google adds after a dash
    /// or a bar ("Nayaab Haandi - Al Nahda 2 | Pakistani Restaurant"), a leading "The", or a last word like "Lounge".
    /// `maybe`: without its last word, whatever that is.
    static func looser(_ q: String) -> (same: [String], maybe: String?) {
        var core = q
        for sep in [" - ", " \u{2013} ", " \u{2014} ", " | ", "|", " @ ", " (", "\u{2022}", "\u{00B7}", "\u{30FB}", "\u{FF5C}", "\u{FF08}"] {
            if let r = core.range(of: sep), r.lowerBound > core.startIndex { core = String(core[..<r.lowerBound]) }
        }
        core = core.trimmingCharacters(in: .whitespaces)
        var same: [String] = []
        func add(_ s: String) { if PlaceSearch.fold(s).count >= 2, normalise(s) != normalise(q), !same.contains(s) { same.append(s) } }
        add(core)
        // Apple misses "Pod Aniołami" from across town, and finds "Pod Aniolami".
        var letters = core
        for (a, b) in [("ł", "l"), ("Ł", "L"), ("ø", "o"), ("Ø", "O"), ("đ", "d"), ("Đ", "D"), ("ı", "i")] { letters = letters.replacingOccurrences(of: a, with: b) }
        add(letters)
        var words = core.split(separator: " ").map(String.init)
        if words.count > 1, words[0].lowercased() == "the" { words.removeFirst(); add(words.joined(separator: " ")) }
        let kinds: Set<String> = ["lounge", "restaurant", "restaurants", "cafe", "cafeteria", "coffee", "bar", "bistro", "kitchen", "eatery", "house", "shop", "bakery", "llc"]
        if words.count > 1, let last = words.last, kinds.contains(PlaceSearch.fold(last)), !words.dropLast().allSatisfy({ kinds.contains(PlaceSearch.fold($0)) }) { words.removeLast(); add(words.joined(separator: " ")) }
        return (Array(same.prefix(3)), words.count > 2 ? words.dropLast().joined(separator: " ") : nil)
    }

    /// Every word of the query appears in the name (folded, "&" as "and"), or it sounds the same in another alphabet:
    /// "makhmakha" finds "شاي مخمخة".
    static func nameMatches(_ name: String, _ q: String) -> Bool {
        let n = PlaceSearch.fold(normalise(name))
        let words = normalise(q).split(separator: " ").map { PlaceSearch.fold(String($0)) }.filter { !$0.isEmpty && $0 != "and" }
        return (!words.isEmpty && words.allSatisfy { n.contains($0) }) || SpotNames.sounds(name, like: q)
    }
}
