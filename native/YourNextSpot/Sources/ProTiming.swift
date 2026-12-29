import Foundation

// MARK: - When Chili may ask for something by itself: Pro, or a rating on the App Store
//
// At most one a day, taking turns, on the first opening that will do. Everything nobody tapped for asks here first (opening
// Chili, a good answer in Ask, a visit they loved). Pure: scripts/pro-timing-test.swift.

enum ProTiming {
    /// What this phone remembers. `third`: when it first knew of three logged places. `last`: the price screen was last up, by
    /// itself or not. `asked`: the last day either had its turn. `rating`: it's the rating's turn. `nos`: how often a price
    /// screen that came by itself was closed without buying.
    struct Seen: Codable, Equatable { var third: Date?; var last: Date?; var asked: Date?; var rating: Bool?; var nos = 0 }
    /// `pass`: the rating's turn, but it isn't due. The day goes by without either.
    enum Turn { case offer, rate, pass }

    static let places = 3

    /// Days between two offers. For two weeks after the third place every other day, the rating's turn between them; then weekly.
    /// Three times "Not now": monthly.
    static func gap(_ s: Seen, now: Date, calendar: Calendar = .current) -> Int {
        if s.nos >= 3 { return 30 }
        guard let third = s.third else { return 7 }
        return days(third, now, calendar) < 14 ? 2 : 7
    }

    /// Neither has come up today, and they've logged enough to be asked anything.
    static func free(_ s: Seen, places n: Int, now: Date, calendar: Calendar = .current) -> Bool {
        n >= places && s.third != nil && ![s.last, s.asked].contains { $0.map { calendar.isDate($0, inSameDayAs: now) } ?? false }
    }

    static func offers(_ s: Seen, places n: Int, now: Date, calendar: Calendar = .current) -> Bool {
        guard free(s, places: n, now: now, calendar: calendar) else { return false }
        guard let last = s.last else { return true }
        // Either way round: a clock that was once wrong mustn't silence it for years.
        return abs(days(last, now, calendar)) >= gap(s, now: now, calendar: calendar)
    }

    /// Whose turn this opening is, if anyone's. With Pro, or nothing to sell them, only the rating has turns.
    static func turn(_ s: Seen, places n: Int, sells: Bool, ratingDue: Bool, now: Date, calendar: Calendar = .current) -> Turn? {
        guard free(s, places: n, now: now, calendar: calendar) else { return nil }
        if !sells { return ratingDue ? .rate : nil }
        if s.rating == true { return ratingDue ? .rate : .pass }
        return offers(s, places: n, now: now, calendar: calendar) ? .offer : nil
    }

    /// Days on the calendar, so someone who opens Chili a little earlier each day isn't pushed to the day after.
    private static func days(_ a: Date, _ b: Date, _ c: Calendar) -> Int {
        c.dateComponents([.day], from: c.startOfDay(for: a), to: c.startOfDay(for: b)).day ?? 0
    }

    // MARK: The free week's end

    /// Which reminder a free week is due inside Chili: 1 on its fifth day, 2 on its sixth. Leaving has to be done a day before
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
