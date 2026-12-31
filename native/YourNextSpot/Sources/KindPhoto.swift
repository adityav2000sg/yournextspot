import SwiftUI

// MARK: - A spot with no photo: one of Chili's own pictures for its kind
//
// Real photos of things, never of a room or a plated dish, so nobody takes one for a picture of that very place
// (docs/brand/IMAGES.md lists them, with where they come from). A spot always gets the same one. Your own photo, or the
// spot's, takes over as soon as there is one. The App Clip has no room for them and shows the street instead (StreetMap),
// and so does the app with `on` set to false.

enum KindPhoto {
    #if APPCLIP
    static let on = false
    #elseif DEBUG
    static let on = !Launch.has("-streetSeen")   // the street's own test, and to compare the two
    #else
    static let on = true
    #endif

    /// How many there are for any spot of a kind.
    static func count(_ e: Experience) -> Int { e == .coffee ? 4 : 3 }
    /// Kitchens that cook over fire get the coals. Whole words, so "Asador" does and "Bbqueen Cakes" doesn't.
    private static let fire: Set<String> = ["barbecue", "barbeque", "bbq", "grill", "steakhouse", "steak", "yakitori", "robata", "robatayaki", "churrascaria", "asador", "kebab", "smokehouse"]

    static func name(_ p: Place) -> String {
        let kind: String = switch p.experience { case .restaurant: "restaurant"; case .coffee: "coffee"; case .bar: "bar" }
        if p.experience == .restaurant, p.cuisine.lowercased().split(whereSeparator: { !$0.isLetter }).contains(where: { fire.contains(String($0)) }) { return "photo-restaurant-grill" }
        // By name, not ID: the same spot can come with Apple's ID on one screen and ours on the next. Swift's own hash
        // changes at every launch, so not that one either.
        let h = p.name.lowercased().unicodeScalars.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1.value)) &* 1_099_511_628_211 }
        return "photo-\(kind)-\((h >> 32) % UInt64(count(p.experience)) + 1)"
    }

    /// Nil where they aren't in the bundle. `small`: for a square in a list.
    static func image(_ p: Place, small: Bool = false) -> UIImage? {
        guard on else { return nil }
        let n = name(p)
        guard small else { return UIImage(named: n) }
        if let c = cuts.object(forKey: n as NSString) { return c }
        guard let c = UIImage(named: n)?.preparingThumbnail(of: CGSize(width: 240, height: 300)) else { return nil }
        cuts.setObject(c, forKey: n as NSString)
        return c
    }
    nonisolated(unsafe) private static let cuts = NSCache<NSString, UIImage>()
}
