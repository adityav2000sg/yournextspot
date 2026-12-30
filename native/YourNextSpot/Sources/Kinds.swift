import Foundation
import MapKit

/// Apple files plenty of tea shops, dessert bars and pubs as plain "restaurant" (or nothing at all). When it
/// does, the name breaks the tie, so a bubble tea shop is ranked with cafés, not against dumplings.
enum KindHints {
    static let cafeWords = ["tea", "boba", "bubble", "matcha", "juice", "smoothie", "gelato", "ice cream", "dessert", "desserts",
                            "patisserie", "pâtisserie", "bakery", "boulangerie", "donut", "donuts", "doughnut", "waffle", "waffles",
                            "crêpe", "crepe", "crêpes", "crepes", "chocolate", "kopi", "teahouse", "cafe", "café", "coffee", "espresso", "roastery",
                            "kombucha", "coconut", "teh", "chai", "karak",
                            "شاي", "الشاي", "قهوة", "القهوة", "كافيه", "كافي", "كوفي", "مقهى", "كرك", "عصير", "عصائر", "حلويات", "مخبز", "مخابز", "محمصة"]
    /// Places to eat, by name: what tells a kitchen from a grocer when Apple files both under "food market".
    private static let eatWords = ["restaurant", "grill", "kitchen", "diner", "bistro", "eatery", "shawarma", "biryani", "pizza", "burger", "burgers",
                                   "مطعم", "مطبخ", "مشاوي", "شاورما", "برياني", "بيتزا", "برجر", "فلافل"]
    static let teaChains = ["heytea", "hey tea", "chagee", "liho", "koi thé", "koi the", "koi café", "gong cha", "tiger sugar", "each a cup",
                            "playmade", "chicha san chen", "mr coconut", "machi machi", "yi fang", "sharetea", "xing fu tang"]
    /// Anything alcohol-based is a bar (izakayas included).
    static let barWords = ["bar", "pub", "taproom", "brewery", "wine", "cocktail", "cocktails", "speakeasy", "beer", "beers", "sake",
                           "whisky", "whiskey", "gin", "distillery", "izakaya", "brewpub", "tavern", "bodega"]

    private static func has(_ name: String, _ words: [String]) -> Bool {
        let n = name.lowercased()
        return words.contains { w in
            // The whole word, with no letter on either side. Looked for by hand: a pattern for each of a hundred words, for
            // each of fifty places at once, held the map up.
            var from = n.startIndex
            while let r = n.range(of: w, options: .literal, range: from..<n.endIndex) {
                if r.lowerBound == n.startIndex || !n[n.index(before: r.lowerBound)].isLetter, r.upperBound == n.endIndex || !n[r.upperBound].isLetter { return true }
                from = n.index(after: r.lowerBound)
            }
            return false
        }
    }
    private static func chain(_ name: String) -> Bool {
        let n = name.lowercased()
        return teaChains.contains { n.contains($0) }
    }

    /// "Teahouse" and "Tea Bar" are cafés; "Steak House" isn't.
    static func looksLikeCafe(_ name: String) -> Bool {
        chain(name) || has(name, cafeWords) || name.lowercased().contains("tea") && name.lowercased().range(of: "tea(house|room|s)?\\b", options: .regularExpression) != nil && !has(name, ["steak"])
    }
    /// Apple files some cafés as a "food market", next to the grocers: شاي مخمخة in Dubai is one. Its name says it serves.
    static func serves(_ name: String) -> Bool { looksLikeCafe(name) || isBar(name) || has(name, eatWords) }
    static func looksLikeBar(_ name: String) -> Bool { has(name, barWords) }
    /// A bar by name, not a restaurant that happens to say "bar" (a sushi bar, a bar & grill).
    static func isBar(_ name: String) -> Bool {
        looksLikeBar(name) && !has(name, ["bar & grill", "bar and grill", "sushi bar", "salad bar", "noodle bar", "oyster bar", "bar & kitchen",
                                          "juice bar", "snack bar", "dessert bar", "chocolate bar", "espresso bar", "coffee bar", "tea bar", "milk bar"])
    }

    /// The kind for a place Apple calls a restaurant, or doesn't categorise.
    static func experience(name: String, category: MKPointOfInterestCategory?) -> Experience {
        switch category {
        case .some(.cafe), .some(.bakery): return .coffee
        case .some(.nightlife), .some(.brewery), .some(.winery), .some(.distillery): return .bar
        default:
            if isBar(name) { return .bar }
            if looksLikeCafe(name) { return .coffee }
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
    private static let doneKey = "kind-repair-2", pickedKey = "kind-picked"
    /// You said what a place is: it's never re-filed after that.
    static func picked(_ id: String) {
        let d = UserDefaults.standard
        d.set(Array(Set(d.stringArray(forKey: pickedKey) ?? []).union([id])), forKey: pickedKey)
    }
    /// A fresh install has nothing filed the old way. What comes down from the account may be a kind you chose yourself, so
    /// it's left alone.
    static func nothingToRepair() { UserDefaults.standard.set(true, forKey: doneKey) }
    static func run(_ store: Store) {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        UserDefaults.standard.set(true, forKey: doneKey)
        let picked = Set(UserDefaults.standard.stringArray(forKey: pickedKey) ?? [])
        let order = store.ranked(.restaurant).map(\.id)
        let wrong = store.places.filter { $0.experience == .restaurant && !picked.contains($0.id) }
            .map { ($0, KindHints.experience(name: $0.name, category: nil)) }
            .filter { $0.1 != .restaurant }
            .sorted { (order.firstIndex(of: $0.0.id) ?? .max) < (order.firstIndex(of: $1.0.id) ?? .max) }
        for (p, kind) in wrong { store.setExperience(kind, forPlace: p.id) }
    }
}
