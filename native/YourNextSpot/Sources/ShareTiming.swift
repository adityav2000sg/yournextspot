import Foundation

// MARK: - The weekly "worth sharing" note: which Saturday, which place, and when to stop asking
//
// Once a week at most, on a Saturday at 11, about one place you loved that week, and only when you haven't shared anything
// (Boss, 29 December 2026). Pure: scripts/share-timing-test.swift.

enum ShareTiming {
    static let hour = 11
    /// Three notes in a row left untouched, and it stays quiet until you next share something by yourself.
    static let patience = 3

    struct Spot: Equatable {
        let id: String, place: String
        /// 1 (never again) to 5 (obsessed).
        let verdict: Int
        let day: Date, photo: Bool
    }

    /// The next Saturday at 11, unless the day already has its own note (the 1st's month, 30 December's last call).
    static func next(after now: Date, calendar cal: Calendar) -> Date? {
        guard let day = cal.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0, weekday: 7), matchingPolicy: .nextTime) else { return nil }
        let c = cal.dateComponents([.month, .day], from: day)
        return c.day == 1 || (c.month == 12 && c.day == 30) ? nil : day
    }

    /// The one to share: from the seven days before, somewhere you'd go back to or love. The best verdict, then one with a
    /// photo, then the newest. None if you've shared something since, and never the same place twice in a row.
    static func pick(_ spots: [Spot], on day: Date, shared: Date?, lastPlace: String?, ignored: Int, calendar cal: Calendar) -> Spot? {
        guard ignored < patience, let from = cal.date(byAdding: .day, value: -7, to: day) else { return nil }
        if let shared, shared >= from { return nil }
        return spots.filter { $0.day >= cal.startOfDay(for: from) && $0.day < day && $0.verdict >= 4 && $0.place != lastPlace }
            .max { a, b in
                if a.verdict != b.verdict { return a.verdict < b.verdict }
                if a.photo != b.photo { return !a.photo }
                return a.day < b.day
            }
    }
}
