import Foundation

// MARK: - When Chili may bring up Pro by itself
//
// Every offer nobody tapped for asks here first (opening Chili, a good answer in Ask), so nobody sees two in a day.
// Pure: scripts/pro-timing-test.swift.

enum ProTiming {
    /// What this phone remembers. `third`: when it first knew of three logged places. `last`: the price screen was last up, by
    /// itself or not. `nos`: how often one that came by itself was closed without buying.
    struct Seen: Codable, Equatable { var third: Date?; var last: Date?; var nos = 0 }

    static let places = 3

    /// Every third day for the first two weeks after the third place, then weekly. Three times "Not now": monthly.
    static func gap(_ s: Seen, now: Date, calendar: Calendar = .current) -> Int {
        if s.nos >= 3 { return 30 }
        guard let third = s.third else { return 7 }
        return days(third, now, calendar) < 14 ? 3 : 7
    }

    static func offers(_ s: Seen, places n: Int, now: Date, calendar: Calendar = .current) -> Bool {
        guard n >= places, s.third != nil else { return false }
        guard let last = s.last else { return true }
        // Either way round: a clock that was once wrong mustn't silence it for years.
        return abs(days(last, now, calendar)) >= gap(s, now: now, calendar: calendar)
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
