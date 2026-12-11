import Foundation

/// The big line on the "Logged" screen: the best news this log made, not a running count (Boss: "Spot 14" as the
/// headline was "bland and not sexy"). Biggest first: a milestone, a new favourite, a new city, a new area, a
/// straight-in top three, a regular. A night with no news gets a line about the night itself ("A late one with
/// Anousha."). A bad night isn't celebrated. The count moves into the Logged pill.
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
        /// 0-based place among your ranked spots of this kind, and how many there are.
        var rankPos: Int?
        var rankedCount: Int
        /// Visits at this place, this one included.
        var here: Int
        var moment: String
        var with: [String]
        var vibes: [String]
    }

    static func make(_ f: Facts) -> MomentHeadline {
        let kind = f.experience.single.lowercased()
        let kinds = f.experience.name.lowercased()

        if f.rating == .never { return .init(kind: .low, title: "One and done.", sub: f.rating.line) }
        if f.rating == .meh { return .init(kind: .low, title: "Can't win them all.", sub: f.rating.line) }

        if f.firstTime, let m = milestone(f.spotNumber) { return .init(kind: .milestone, title: m.0, sub: m.1) }

        if f.firstTime, f.rankPos == 0, f.rankedCount > 1 {
            return .init(kind: .favourite, title: "Your new favourite \(kind).", sub: "Straight to the top of your \(f.rankedCount) \(kinds).")
        }
        if f.firstTime, !f.newOutlet, f.spotsInCity == 1, !f.city.isEmpty {
            return .init(kind: .city, title: "Hello, \(f.city).", sub: "Your first spot here. Plenty more where that came from.")
        }
        if f.newArea, !f.area.isEmpty {
            return .init(kind: .area, title: "\(f.area), unlocked.", sub: "Your first spot in the area.")
        }
        if f.firstTime, let p = f.rankPos, p > 0, p < 3, f.rankedCount >= 4 {
            return .init(kind: .topThree, title: "Straight in at #\(p + 1).", sub: "Out of your \(f.rankedCount) \(kinds).")
        }
        if f.here >= 3 {
            return .init(kind: .regular, title: "Round \(ordinalWord(f.here)).", sub: "Officially a regular.")
        }
        return .init(kind: .night, title: night(f), sub: f.rating.line)
    }

    private static func milestone(_ n: Int) -> (String, String)? {
        switch n {
        case 10: ("Double digits.", "You're getting good at this.")
        case 25: ("25 spots deep.", "Friends should be asking you by now.")
        case 50: ("Fifty spots.", "You're officially the friend people ask.")
        case 100: ("A hundred spots.", "Certified local legend.")
        case 250: ("250 spots.", "Should we be paying you?")
        default: nil
        }
    }

    private static func ordinalWord(_ n: Int) -> String {
        let words = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return n < words.count ? words[n] : "\(n)"
    }

    /// "A late one with Anousha.", "Dinner with Maya and Dev.", "Morning coffee, well spent."
    static func night(_ f: Facts) -> String {
        let phrase: String = {
            switch (f.moment, f.experience) {
            case ("Late night", _): return "A late one"
            case ("Evening", .bar): return "Evening drinks"
            case ("Evening", _): return "An evening coffee"
            case ("Afternoon", .restaurant): return "A late lunch"
            case ("Afternoon", .coffee): return "Afternoon coffee"
            case ("Afternoon", .bar): return "Afternoon drinks"
            case ("Midday", .bar): return "Midday drinks"
            case ("Midday", _): return "A midday coffee"
            case ("Morning", .bar): return "A morning one"
            case ("Morning", _): return "Morning coffee"
            case ("Early morning", .bar): return "An early one"
            case ("Early morning", _): return "An early coffee"
            case (let m, _) where !m.isEmpty: return m
            default: return f.experience == .bar ? "Drinks" : f.experience == .coffee ? "Coffee" : "A good feed"
            }
        }()
        let names = f.with.map { $0.split(separator: " ").first.map(String.init) ?? $0 }.filter { !$0.isEmpty }
        switch names.count {
        case 0:
            if f.vibes.contains("Date night") { return "Date night, sorted." }
            if f.vibes.contains("Celebration") { return "\(phrase), celebrated." }
            return "\(phrase), well spent."
        case 1: return "\(phrase) with \(names[0])."
        case 2: return "\(phrase) with \(names[0]) and \(names[1])."
        default: return "\(phrase) with \(names[0]) and \(names.count - 1) others."
        }
    }
}
