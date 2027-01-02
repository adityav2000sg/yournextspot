import Foundation

// MARK: - What Chili asks for when it opens: Pro, or a rating on the App Store
//
// Every opening, taking turns (Boss, 29 December 2026: no daily limit), but Pro only once they've logged on two different
// days (Boss, 2 January 2027). The server can thin it out for everyone
// (`proAskEvery` on /me), so it never takes a new version to calm it down. Pure: scripts/pro-timing-test.swift.

enum ProTiming {
    /// What this phone remembers: how many openings could have asked, and whether the rating is next.
    struct Seen: Codable, Equatable { var openings = 0; var rating = false }
    enum Turn { case offer, rate }

    /// Nobody is asked for anything before they've logged this many places.
    static let places = 3
    /// Pro doesn't come up by itself before they've logged on this many different days.
    static let days = 2
    /// The days somebody logged on, from when each visit was put in, not when it happened: three old dinners added in one
    /// evening are one day.
    static func days(_ logged: [Date], calendar c: Calendar = .current) -> Int { Set(logged.map { c.startOfDay(for: $0) }).count }
    /// Away for less than this, it's still the same visit.
    static let away: TimeInterval = 5 * 60

    /// Whose turn this opening is, if anyone's. `every`: 1 is every opening, 5 every fifth, 0 none. Apple allows three rating
    /// requests a year, so when the rating isn't due its turn goes to Pro. With Pro there's only the rating.
    static func turn(_ s: Seen, places n: Int, days: Int, sells: Bool, ratingDue: Bool, every: Int) -> Turn? {
        guard n >= places, every > 0, s.openings % every == 0 else { return nil }
        if ratingDue, s.rating || !sells { return .rate }
        return sells && days >= Self.days ? .offer : nil
    }
    /// After an opening that could have asked. `did`: what it asked for, if it was its turn.
    static func next(_ s: Seen, did: Turn?) -> Seen {
        Seen(openings: s.openings + 1, rating: did == nil ? s.rating : did == .offer)
    }

    // MARK: The free week's end

    /// Which reminder free time is due inside Chili: 1 with three days left, 2 with two. Leaving has to be done a day before
    /// it ends, so on the last day there's nothing to say to someone it carries on for.
    static func reminder(ends: Date, renews: Bool, now: Date) -> Int? {
        let left = ends.timeIntervalSince(now) / 3600
        if left <= 0 || left > 72 { return nil }
        if left > 48 { return 1 }
        return left > 24 || !renews ? 2 : nil
    }

    /// The two alerts, a day apart: two days before the end and one, with an hour to spare for leaving, and moved back to the
    /// evening when that's in the night.
    static func alerts(ends: Date, calendar c: Calendar = .current) -> [Date] {
        [49, 25].map { h in
            let at = ends.addingTimeInterval(TimeInterval(-h * 3600)), hour = c.component(.hour, from: at)
            if hour >= 9 && hour < 21 { return at }
            let day = hour < 9 ? c.date(byAdding: .day, value: -1, to: at) ?? at : at
            return c.date(bySettingHour: 20, minute: 0, second: 0, of: day) ?? at
        }
    }
}
