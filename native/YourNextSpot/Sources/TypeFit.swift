import Foundation

/// How close someone is to each eating type, from their own visits. The same sums as the server's
/// (server/src/lib/archetype.ts), which has the last word on which one they are. Four types depend on what the server
/// knows about a place (how it looks, its price, whether it's a hawker stall or a hidden gem), so they aren't here.
enum TypeFit {
    struct Went: Equatable {
        var kind: String, moment: String, verdict: Int, city: String, area: String, place: String
    }
    /// What a type counts, so the figure can be said in words.
    enum Unit { case percent, areas, cities, perPlace, rating }
    struct Fit: Equatable {
        let key: String
        /// Their own number, in the type's unit.
        let figure: Double
        let unit: Unit
        /// 1 is where the type starts.
        let strength: Double
    }

    private static let mornings: Set<String> = ["Breakfast", "Brunch", "Early morning", "Morning"]
    private static func late(_ v: Went) -> Bool { v.moment == "Late night" || (v.kind == "bar" && v.moment == "Evening") }

    /// Closest first. Nothing before four visits, as on the server.
    static func all(_ vs: [Went]) -> [Fit] {
        guard vs.count >= 4 else { return [] }
        let n = Double(vs.count), places = Set(vs.map(\.place)).count
        func share(_ f: (Went) -> Bool) -> Double { Double(vs.filter(f).count) / n }
        var out: [Fit] = []
        func percent(_ key: String, _ s: Double, _ need: Double) { out.append(Fit(key: key, figure: s * 100, unit: .percent, strength: s / need)) }
        percent("night", share(late), 0.4)
        let am = vs.filter { mornings.contains($0.moment) }, coffee = am.filter { $0.kind == "coffee" }.count
        percent(coffee * 2 > am.count ? "ritual" : "brunch", Double(am.count) / n, 0.4)
        if Set(vs.filter { $0.kind == "coffee" }.map(\.place)).count >= 3 { percent("cafe", share { $0.kind == "coffee" }, 0.5) }
        percent("cocktail", share { $0.kind == "bar" }, 0.4)
        if places >= 8, Double(places) / n >= 0.85 {
            let areas = Set(vs.filter { !$0.area.isEmpty }.map { $0.city + "|" + $0.area }).count
            out.append(Fit(key: "explorer", figure: Double(areas), unit: .areas, strength: Double(areas) / 8))
        }
        let cities = Set(vs.map(\.city)).subtracting([""]).count
        out.append(Fit(key: "globetrotter", figure: Double(cities), unit: .cities, strength: Double(cities) / 4))
        if places >= 2 { out.append(Fit(key: "loyalist", figure: n / Double(places), unit: .perPlace, strength: n / Double(places) / 1.7)) }
        let rated = vs.map(\.verdict).filter { $0 > 0 }
        if rated.count >= 8 {
            let avg = Double(rated.reduce(0, +)) / Double(rated.count)
            out.append(Fit(key: "critic", figure: avg, unit: .rating, strength: max(0, (3.6 - avg) / 0.6)))
            percent("enthusiast", Double(rated.filter { $0 == 5 }.count) / Double(rated.count), 0.5)
        }
        return out.enumerated().sorted { $0.element.strength != $1.element.strength ? $0.element.strength > $1.element.strength : $0.offset < $1.offset }.map(\.element)
    }

    /// How many of the visits (or ratings) make them this type, out of how many. Nil where it isn't a count.
    static func count(_ key: String, _ vs: [Went]) -> (n: Int, of: Int)? {
        let rated = vs.filter { $0.verdict > 0 }, places = Set(vs.map(\.place)).count
        let out: (Int, Int)? = switch key {
        case "night": (vs.filter(late).count, vs.count)
        case "brunch", "ritual": (vs.filter { mornings.contains($0.moment) }.count, vs.count)
        case "cafe": (vs.filter { $0.kind == "coffee" }.count, vs.count)
        case "cocktail": (vs.filter { $0.kind == "bar" }.count, vs.count)
        case "explorer": (places, vs.count)
        case "loyalist": (vs.count - places, vs.count)
        case "critic": (rated.filter { $0.verdict <= 3 }.count, rated.count)
        case "enthusiast": (rated.filter { $0.verdict == 5 }.count, rated.count)
        default: nil
        }
        return out.flatMap { $0.0 > 0 ? (n: $0.0, of: $0.1) : nil }
    }
}
