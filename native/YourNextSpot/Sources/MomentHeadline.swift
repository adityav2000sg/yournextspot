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
        if f.rating == .never { return .init(kind: .low, title: String(localized: "One and done."), sub: f.rating.line) }
        if f.rating == .meh { return .init(kind: .low, title: String(localized: "Can't win them all."), sub: f.rating.line) }

        if f.firstTime, let m = milestone(f.spotNumber) { return .init(kind: .milestone, title: m.0, sub: m.1) }

        // Your favourite only if that's everywhere you've ranked; the best of one country is a straight-in No. 1 (below).
        if f.firstTime, f.rankPos == 0, f.rankedCount > 1, f.rankedIn == nil {
            return .init(kind: .favourite, title: favourite(f.experience), sub: top(f.rankedCount, f.experience))
        }
        if f.firstTime, !f.newOutlet, f.spotsInCity == 1, !f.city.isEmpty {
            return .init(kind: .city, title: String(localized: "Hello, \(f.city)."), sub: String(localized: "Your first spot here. Plenty more where that came from."))
        }
        if f.newArea, !f.area.isEmpty {
            return .init(kind: .area, title: String(localized: "\(f.area), unlocked."), sub: String(localized: "Your first spot in the area."))
        }
        if f.firstTime, let p = f.rankPos, p > 0 || f.rankedIn != nil, p < 3, f.rankedCount >= 4 {
            return .init(kind: .topThree, title: String(localized: "Straight in at #\(p + 1)."), sub: outOf(f.rankedCount, f.experience).sentenceInCountry(f.rankedIn))
        }
        if f.here >= 3 {
            return .init(kind: .regular, title: round(f.here), sub: String(localized: "Officially a regular."))
        }
        return .init(kind: .night, title: night(f), sub: f.rating.line)
    }

    private static func milestone(_ n: Int) -> (String, String)? {
        switch n {
        case 10: (String(localized: "Double digits."), String(localized: "You're getting good at this."))
        case 25: (String(localized: "25 spots deep."), String(localized: "Friends should be asking you by now."))
        case 50: (String(localized: "Fifty spots."), String(localized: "You're officially the friend people ask."))
        case 100: (String(localized: "A hundred spots."), String(localized: "Certified local legend."))
        case 250: (String(localized: "250 spots."), String(localized: "Should we be paying you?"))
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
    private static func round(_ n: Int) -> String {
        switch n {
        case 3: String(localized: "Round three.")
        case 4: String(localized: "Round four.")
        case 5: String(localized: "Round five.")
        case 6: String(localized: "Round six.")
        case 7: String(localized: "Round seven.")
        case 8: String(localized: "Round eight.")
        case 9: String(localized: "Round nine.")
        case 10: String(localized: "Round ten.")
        default: String(localized: "Round \(n).")
        }
    }

    /// "A late one with Anousha.", "Dinner with Maya and Dev.", "Morning coffee, well spent."
    static func night(_ f: Facts) -> String {
        let phrase: String = {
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
        }()
        let names = f.with.map { $0.split(separator: " ").first.map(String.init) ?? $0 }.filter { !$0.isEmpty }
        switch names.count {
        case 0:
            if f.vibes.contains("Date night") { return String(localized: "Date night, sorted.") }
            if f.vibes.contains("Celebration") { return String(localized: "\(phrase), celebrated.") }
            return String(localized: "\(phrase), well spent.")
        case 1: return String(localized: "\(phrase) with \(names[0]).")
        case 2: return String(localized: "\(phrase) with \(names[0]) and \(names[1]).")
        default: return String(localized: "\(phrase) with \(names[0]) and \(names.count - 1) others.")
        }
    }
}

/// Where a log left the spot, in one true sentence. Nil when there's nothing true to say about a ranking.
enum RankSentence {
    static func make(_ name: String, _ e: Experience, pos: Int, of n: Int, stood: Int?, country: String?) -> String? {
        let s: String
        if n < 2 { return nil }
        if pos == 0 {
            switch (e, stood == 0) {
            case (.restaurant, false): s = String(localized: "\(name) is now your number one restaurant.")
            case (.coffee, false): s = String(localized: "\(name) is now your number one café.")
            case (.bar, false): s = String(localized: "\(name) is now your number one bar.")
            case (.restaurant, true): s = String(localized: "\(name) is still your number one restaurant.")
            case (.coffee, true): s = String(localized: "\(name) is still your number one café.")
            case (.bar, true): s = String(localized: "\(name) is still your number one bar.")
            }
        } else {
            switch e {
            case .restaurant: s = String(localized: "\(name) is number \(pos + 1) of your \(n) restaurants.")
            case .coffee: s = String(localized: "\(name) is number \(pos + 1) of your \(n) cafés.")
            case .bar: s = String(localized: "\(name) is number \(pos + 1) of your \(n) bars.")
            }
        }
        guard let country else { return s }
        return String(localized: "rank.in", defaultValue: "\(s.hasSuffix(".") ? String(s.dropLast()) : s) in \(country).", comment: "Bar Cicheti is now your number one restaurant in Singapore.")
    }
}
