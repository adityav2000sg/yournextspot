import Foundation
import MapKit

/// Apple files plenty of tea shops, dessert bars and pubs as plain "restaurant" (or nothing at all). When it
/// does, the name breaks the tie, so a bubble tea shop is ranked with cafés, not against dumplings.
enum KindHints {
    static let cafeWords = ["tea", "boba", "bubble", "matcha", "juice", "smoothie", "gelato", "ice cream", "dessert", "desserts",
                            "patisserie", "pâtisserie", "bakery", "boulangerie", "donut", "donuts", "doughnut", "waffle", "waffles",
                            "crêpe", "crepe", "crêpes", "crepes", "chocolate", "kopi", "teahouse", "cafe", "café", "coffee", "espresso", "roastery"]
    static let teaChains = ["heytea", "hey tea", "chagee", "liho", "koi thé", "koi the", "koi café", "gong cha", "tiger sugar", "each a cup",
                            "playmade", "chicha san chen", "mr coconut", "machi machi", "yi fang", "sharetea", "xing fu tang"]
    static let barWords = ["bar", "pub", "taproom", "brewery", "wine", "cocktail", "cocktails", "speakeasy"]

    private static func has(_ name: String, _ words: [String]) -> Bool {
        let n = name.lowercased()
        return words.contains { w in
            n.range(of: "(^|[^\\p{L}])" + NSRegularExpression.escapedPattern(for: w) + "($|[^\\p{L}])", options: .regularExpression) != nil
        }
    }
    private static func chain(_ name: String) -> Bool {
        let n = name.lowercased()
        return teaChains.contains { n.contains($0) }
    }

    /// "Teahouse" and "Tea Bar" are cafés; "Steak House" isn't.
    static func looksLikeCafe(_ name: String) -> Bool {
        chain(name) || has(name, cafeWords) || name.lowercased().range(of: "tea(house|room|s)?\\b", options: .regularExpression) != nil && !has(name, ["steak"])
    }
    static func looksLikeBar(_ name: String) -> Bool { has(name, barWords) }

    /// The kind for a place Apple calls a restaurant, or doesn't categorise.
    static func experience(name: String, category: MKPointOfInterestCategory?) -> Experience {
        switch category {
        case .some(.cafe), .some(.bakery): return .coffee
        case .some(.nightlife), .some(.brewery), .some(.winery): return .bar
        default:
            if looksLikeCafe(name) && !looksLikeBar(name) { return .coffee }
            if looksLikeBar(name) && !has(name, ["bar & grill", "bar and grill", "sushi bar", "salad bar", "noodle bar", "oyster bar", "bar & kitchen"]) {
                return .bar
            }
            return .restaurant
        }
    }

    /// Within cafés: tea, dessert and bakery spots are a different thing from a coffee shop.
    enum CafeKind { case coffee, tea, sweet }
    static func cafeKind(_ name: String) -> CafeKind {
        if chain(name) || has(name, ["tea", "teahouse", "boba", "bubble", "matcha", "kopi", "juice", "smoothie"]) { return .tea }
        if has(name, ["gelato", "ice cream", "dessert", "desserts", "patisserie", "pâtisserie", "bakery", "boulangerie", "donut", "donuts",
                      "doughnut", "waffle", "waffles", "crêpe", "crepe", "crêpes", "crepes", "chocolate"]) { return .sweet }
        return .coffee
    }
}

/// Saved spots filed as restaurants whose name says café (bubble tea, gelato, a bakery) move to cafés once,
/// keeping their relative order at the end of the café ranking.
@MainActor
enum KindRepair {
    private static let doneKey = "kind-repair-1"
    static func run(_ store: Store) {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        UserDefaults.standard.set(true, forKey: doneKey)
        let wrong = store.places.filter { $0.experience == .restaurant && KindHints.looksLikeCafe($0.name) && !KindHints.looksLikeBar($0.name) }
        guard !wrong.isEmpty else { return }
        let order = store.ranked(.restaurant).map(\.id)
        for p in wrong.sorted(by: { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }) {
            store.setExperience(.coffee, forPlace: p.id)
        }
    }
}
