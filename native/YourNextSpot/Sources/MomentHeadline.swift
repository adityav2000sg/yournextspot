import Foundation

/// The big line on the "Logged" screen: the best news this log made, not a running count (Boss: "Spot 14" as the
/// headline was "bland and not sexy"). Biggest first: a milestone, a new favourite, a new city, a new area, a
/// straight-in top three, a regular. A night with no news gets a line about the night itself ("A late one with
/// Anousha."). A bad night isn't celebrated. The count is one of the three numbers under the card.
struct MomentHeadline: Equatable {
    enum Kind { case low, milestone, favourite, city, area, topThree, regular, night }
    let kind: Kind
    let title: String
    let sub: String

    struct Facts {
        var rating: Rating
        var firstTime: Bool
        var newOutlet: Bool
        var spotNumber: Int
        var newArea: Bool
        var area: String
        var city: String
        var spotsInCity: Int
        var experience: Experience
        /// 0-based place among your ranked spots of this kind in this country, and how many there are.
        var rankPos: Int?
        var rankedCount: Int
        /// The country, once you've ranked this kind in more than one.
        var rankedIn: String?
        /// Visits at this place, this one included.
        var here: Int
        var moment: String
        var with: [String]
        var vibes: [String]
    }

    static func make(_ f: Facts) -> MomentHeadline {
        if f.rating == .never { return .init(kind: .low, title: String(localized: "Logged."), sub: f.rating.line) }
        if f.rating == .meh { return .init(kind: .low, title: String(localized: "Logged."), sub: f.rating.line) }

        if f.firstTime, let m = milestone(f.spotNumber) { return .init(kind: .milestone, title: m.0, sub: m.1) }

        // Your favourite only if that's everywhere you've ranked; the best of one country is a straight-in No. 1 (below).
        if f.firstTime, f.rankPos == 0, f.rankedCount > 1, f.rankedIn == nil {
            return .init(kind: .favourite, title: favourite(f.experience), sub: top(f.rankedCount, f.experience))
        }
        if f.firstTime, !f.newOutlet, f.spotsInCity == 1, !f.city.isEmpty {
            return .init(kind: .city, title: String(localized: "Your first spot in \(locCity(f.city))."), sub: String(localized: "It's on your map now."))
        }
        if f.newArea, !f.area.isEmpty {
            return .init(kind: .area, title: String(localized: "Your first spot in \(f.area)."), sub: String(localized: "It's on your map now."))
        }
        if f.firstTime, let p = f.rankPos, p > 0 || f.rankedIn != nil, p < 3, f.rankedCount >= 4 {
            return .init(kind: .topThree, title: String(localized: "It's number \(p + 1) on your list."), sub: outOf(f.rankedCount, f.experience).sentenceInCountry(f.rankedIn))
        }
        if f.here >= 3 {
            return .init(kind: .regular, title: round(f.here), sub: String(localized: "You come here a lot."))
        }
        return .init(kind: .night, title: night(f), sub: f.rating.line)
    }

    private static func milestone(_ n: Int) -> (String, String)? {
        switch n {
        case 10: (String(localized: "That's 10 spots."), String(localized: "They're all on your map."))
        case 25: (String(localized: "That's 25 spots."), String(localized: "They're all on your map."))
        case 50: (String(localized: "That's 50 spots."), String(localized: "They're all on your map."))
        case 100: (String(localized: "That's 100 spots."), String(localized: "They're all on your map."))
        case 250: (String(localized: "That's 250 spots."), String(localized: "They're all on your map."))
        default: nil
        }
    }

    // Whole sentences, one per kind, so each can be translated.
    private static func favourite(_ e: Experience) -> String {
        switch e {
        case .restaurant: String(localized: "Your new favourite restaurant.")
        case .coffee: String(localized: "Your new favourite café.")
        case .bar: String(localized: "Your new favourite bar.")
        }
    }
    private static func top(_ n: Int, _ e: Experience) -> String {
        switch e {
        case .restaurant: String(localized: "Straight to the top of your \(n) restaurants.")
        case .coffee: String(localized: "Straight to the top of your \(n) cafés.")
        case .bar: String(localized: "Straight to the top of your \(n) bars.")
        }
    }
    private static func outOf(_ n: Int, _ e: Experience) -> String {
        switch e {
        case .restaurant: String(localized: "Out of your \(n) restaurants.")
        case .coffee: String(localized: "Out of your \(n) cafés.")
        case .bar: String(localized: "Out of your \(n) bars.")
        }
    }
    /// "Round three." From the third visit on.
    static func round(_ n: Int) -> String {
        switch n {
        case 3: String(localized: "Your third visit.")
        case 4: String(localized: "Your fourth visit.")
        case 5: String(localized: "Your fifth visit.")
        case 6: String(localized: "Your sixth visit.")
        case 7: String(localized: "Your seventh visit.")
        case 8: String(localized: "Your eighth visit.")
        case 9: String(localized: "Your ninth visit.")
        case 10: String(localized: "Your tenth visit.")
        default: String(localized: "Visit number \(n).")
        }
    }

    /// "A late one", "Dinner", "Coffee": the time of day in the words for this kind of place.
    private static func phrase(_ f: Facts) -> String {
            switch (f.moment, f.experience) {
            case ("Late night", _): return String(localized: "A late one")
            case ("Evening", .bar): return String(localized: "Evening drinks")
            case ("Evening", _): return String(localized: "An evening coffee")
            case ("Afternoon", .restaurant): return String(localized: "A late lunch")
            case ("Afternoon", .coffee): return String(localized: "Afternoon coffee")
            case ("Afternoon", .bar): return String(localized: "Afternoon drinks")
            case ("Midday", .bar): return String(localized: "Midday drinks")
            case ("Midday", _): return String(localized: "A midday coffee")
            case ("Morning", .bar): return String(localized: "A morning one")
            case ("Morning", _): return String(localized: "Morning coffee")
            case ("Early morning", .bar): return String(localized: "An early one")
            case ("Early morning", _): return String(localized: "An early coffee")
            case (let m, _) where !m.isEmpty: return loc(m)
            default: return f.experience == .bar ? String(localized: "Drinks") : f.experience == .coffee ? String(localized: "Coffee") : String(localized: "A good feed")
            }
    }

    /// "A late one with Anousha", "Dinner with Maya and Dev", or "Dinner" on your own.
    static func occasion(_ f: Facts) -> String {
        let line = night(f)
        return f.with.isEmpty ? phrase(f) : line.hasSuffix(".") ? String(line.dropLast()) : line
    }

    /// "A late one with Anousha.", "Dinner with Maya and Dev.", or "Your visit is logged."
    static func night(_ f: Facts) -> String {
        let phrase = phrase(f)
        let names = f.with.map { FirstName.of($0) }.filter { !$0.isEmpty }
        switch names.count {
        case 0:
            if f.vibes.contains("Date night") { return String(localized: "Your date night is logged.") }
            if f.vibes.contains("Celebration") { return String(localized: "Your visit is logged.") }
            return String(localized: "Your visit is logged.")
        case 1: return String(localized: "\(phrase) with \(names[0]).")
        case 2: return String(localized: "\(phrase) with \(names[0]) and \(names[1]).")
        default: return String(localized: "\(phrase) with \(names[0]) and \(names.count - 1) others.")
        }
    }
}
