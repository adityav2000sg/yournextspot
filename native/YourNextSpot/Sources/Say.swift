import Foundation

// MARK: - Every word of Chili's own notifications, in one file (docs/brand/VOICE.md)
//
// Each line is a true thing about one real place, useful even if nobody taps it. Facts go in, words come out; a fact
// Chili doesn't have leaves the line shorter, and when there's nothing left there's no line (nil) and nothing is sent.
// Pure, so it's read and tested on its own: scripts/nudge-test.swift.

enum Say {
    struct Line: Equatable { var title: String, body: String }

    /// A friend's own words about a place. `who` is nil when it isn't certain whose they are.
    struct Quote: Equatable {
        let who: String?, text: String
        /// Short enough to read at a glance, or its first sentence if that is. A long note isn't cut off half way.
        init?(_ who: String?, _ note: String?) {
            func tidy(_ s: String) -> String {
                s.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:\"“”\n\t"))
            }
            let flat = (note ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let whole = tidy(flat)
            let first = tidy(String(flat.prefix { !".!?".contains($0) }))
            let pick = whole.count <= Self.longest ? whole : first
            guard pick.count >= 8, pick.count <= Self.longest else { return nil }
            self.who = who; text = pick
        }
        static let longest = 90
        fileprivate var line: String {
            let said = "“\(text)”" + (text.hasSuffix("!") || text.hasSuffix("?") ? "" : ".")
            return who.map { String(localized: "\($0)'s note says \(said)") } ?? said
        }
    }

    /// The last time you were there.
    struct Last: Equatable {
        /// "March", or "March 2025" when it wasn't this year. Empty when nobody said: a place named in setup.
        let when: String
        var who: String? = nil, dish: String? = nil
        let verdict: String
        fileprivate var line: String {
            let been = who.map { String(localized: "You were there in \(when) with \($0).") } ?? String(localized: "You were there in \(when).")
            return (when.isEmpty ? "" : been + " ") + (dish.map { String(localized: "Your favourite was the \($0).") } ?? String(localized: "You said \(verdict)."))
        }
    }

    enum Kind { case restaurant, cafe, bar }

    private static func say(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " ") }

    private static func sort(_ k: Kind, _ area: String?) -> String? {
        guard let area, !area.isEmpty else { return nil }
        return switch k {
        case .restaurant: String(localized: "A restaurant in \(area).")
        case .cafe: String(localized: "A café in \(area).")
        case .bar: String(localized: "A bar in \(area).")
        }
    }

    private static func away(_ name: String, _ minutes: Int?) -> String {
        guard let minutes, minutes > 1 else { return String(localized: "\(name) is a minute's walk away") }
        return String(localized: "\(name) is \(minutes) minutes' walk away")
    }

    // MARK: Near you

    /// Somewhere on your hit list, a few minutes on foot. `saved` is the month you saved it, when it's known and not this one.
    static func nearby(_ name: String, minutes: Int?, saved: String?, note: Quote?) -> Line {
        Line(title: away(name, minutes),
             body: say(saved.map { String(localized: "On your hit list since \($0).") } ?? String(localized: "It's on your hit list."), note?.line))
    }

    /// Somewhere you loved in another city, when you're near it again.
    static func favourite(_ name: String, minutes: Int?, last: Last) -> Line { Line(title: away(name, minutes), body: last.line) }

    // MARK: Before a table in your calendar

    /// Two hours before. Nothing worth adding to your own calendar: no line.
    static func table(_ name: String, at time: String, evening: Bool, last: Last?, note: Quote?) -> Line? {
        guard last != nil || note != nil else { return nil }
        return Line(title: evening ? String(localized: "\(name) tonight at \(time)") : String(localized: "\(name) today at \(time)"),
                    body: say(last?.line, last == nil ? note?.line : nil))
    }

    // MARK: Another city

    static func backIn(_ city: String, loved name: String, last: Last, more: Int) -> Line {
        Line(title: String(localized: "Back in \(city), where you loved \(name)"),
             body: say(last.line, more > 0 ? String(localized: "Your friends loved \(more) places here too.") : nil))
    }

    /// The place most of your friends loved there. `names` are the ones who did.
    static func friendsIn(_ city: String, place: String, names: [String], obsessed: Bool, kind: Kind, area: String?, note: Quote?, more: Int) -> Line? {
        guard let who = people(names) else { return nil }
        let title = names.count > 1
            ? (obsessed ? String(localized: "\(who) love \(place) in \(city)") : String(localized: "\(who) would go back to \(place) in \(city)"))
            : (obsessed ? String(localized: "\(who) loves \(place) in \(city)") : String(localized: "\(who) would go back to \(place) in \(city)"))
        // One friend: the title has said who, so their words stand alone.
        let words = note.flatMap { Quote(names.count == 1 ? nil : $0.who, $0.text) }
        return Line(title: title, body: say(sort(kind, area), words?.line,
                                            more > 0 ? String(localized: "Your list has \(more) more from friends.") : nil))
    }

    private static func people(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: names[0]
        case 2: String(localized: "\(names[0]) and \(names[1])")
        default: String(localized: "\(names[0]) and \(names.count - 1) friends")
        }
    }

    // MARK: Friends

    /// A friend went to somewhere on your hit list.
    static func friendWent(_ who: String, to name: String, yesterday: Bool, verdict: String, note: Quote?) -> Line {
        Line(title: yesterday ? String(localized: "\(who) went to \(name) yesterday") : String(localized: "\(who) went to \(name)"),
             body: say(String(localized: "It's on your hit list, and the verdict was \(verdict)."), note.flatMap { Quote(nil, $0.text) }?.line))
    }

    /// A friend loved somewhere near you that you haven't been.
    static func friendLoved(_ who: String, _ name: String, obsessed: Bool, kind: Kind, area: String?, note: Quote?) -> Line {
        let words = say(sort(kind, area), note.flatMap { Quote(nil, $0.text) }?.line)
        return Line(title: obsessed ? String(localized: "\(who) is obsessed with \(name)") : String(localized: "\(who) would go back to \(name)"),
                    body: words.isEmpty ? String(localized: "You haven't been yet.") : words)
    }

    static func bothWant(_ who: String?, _ name: String, kind: Kind, area: String?) -> Line {
        Line(title: who.map { String(localized: "You and \($0) both want to try \(name)") } ?? String(localized: "You and a friend both want to try \(name)"),
             body: say(sort(kind, area), String(localized: "Neither of you has been yet.")))
    }

    // MARK: After a place

    enum Ago { case now, lastNight, yesterday, yesterdayMorning }

    /// Several places around, so none is named: it asks, and the tap opens the list. `area`: "Dubai Mall", when the map names it.
    static func wereYouOut(_ area: String?) -> Line {
        Line(title: area.map { String(localized: "Did you eat or drink at \($0)?") } ?? String(localized: "Did you eat or drink somewhere just now?"),
             body: String(localized: "Tap to pick the place."))
    }

    /// Friends are named, never what they thought: nobody's verdict is shown before yours is in.
    static func howWas(_ name: String, _ ago: Ago = .now, friends: [String] = []) -> Line {
        let title = switch ago {
        case .now: String(localized: "How was \(name)?")
        case .lastNight: String(localized: "How was \(name) last night?")
        case .yesterday: String(localized: "How was \(name) yesterday?")
        case .yesterdayMorning: String(localized: "How was \(name) yesterday morning?")
        }
        let body = switch friends.count {
        case 0: String(localized: "Hold this to give your verdict.")
        case 1: String(localized: "\(friends[0]) has been too. Hold this to rate it, then see what \(friends[0]) said.")
        case 2: String(localized: "\(friends[0]) and \(friends[1]) have both been. Hold this to rate it, then see what they said.")
        default: String(localized: "\(friends[0]) and \(friends.count - 1) friends have been. Hold this to rate it, then see what they said.")
        }
        return Line(title: title, body: body)
    }

    // MARK: Once a week, once a month

    /// Somewhere you loved this week, its card ready to send.
    static func share(_ name: String, day: String, verdict: String, dish: String?) -> Line {
        Line(title: String(localized: "\(name), \(day)"),
             body: say(String(localized: "You said \(verdict)."), dish.map { String(localized: "Your favourite was the \($0).") },
                       String(localized: "The card is ready to send.")))
    }

    /// The 1st: last month's best place. A month without one you loved gets no line.
    static func month(_ month: String, best name: String, day: String, who: String?, spots: Int) -> Line {
        Line(title: String(localized: "Your best of \(month) was \(name)"),
             body: say(who.map { String(localized: "You went on \(day) with \($0).") } ?? String(localized: "You went on \(day)."),
                       spots > 1 ? String(localized: "You logged \(spots) spots that month.") : nil))
    }
}
