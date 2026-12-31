import Foundation

// MARK: - Weeks, months, years and dates of your own
// Part of Facts (one rule for every fact): which days a period holds, what it's compared with and how it's split into
// bars is worked out here and nowhere else. Days are the ones on the visit, never an instant, so nothing moves when you
// change time zone. scripts/periods-test.sh checks it.

struct Period: Equatable {
    enum By: String, CaseIterable { case week, month, year, dates }
    let by: By
    /// Both included.
    let first: TripDay, last: TripDay
    var count: Int { first.days(to: last) + 1 }
    func holds(_ d: TripDay) -> Bool { d >= first && d <= last }

    /// The one a day falls in. Weeks run Monday to Sunday, as everywhere in Chili.
    static func week(_ d: TripDay) -> Period {
        let monday = d.adding(-((d.weekday + 5) % 7))
        return Period(by: .week, first: monday, last: monday.adding(6))
    }
    static func month(_ d: TripDay) -> Period {
        Period(by: .month, first: TripDay(d.y, d.m, 1), last: monthEnd(d.y, d.m))
    }
    static func year(_ y: Int) -> Period { Period(by: .year, first: TripDay(y, 1, 1), last: TripDay(y, 12, 31)) }
    /// Tapped in either order.
    static func dates(_ a: TripDay, _ b: TripDay) -> Period { Period(by: .dates, first: min(a, b), last: max(a, b)) }
    static func of(_ by: By, _ d: TripDay) -> Period {
        switch by { case .week: week(d); case .month: month(d); case .year: year(d.y); case .dates: dates(d, d) }
    }

    static func monthEnd(_ y: Int, _ m: Int) -> TripDay { (m == 12 ? TripDay(y + 1, 1, 1) : TripDay(y, m + 1, 1)).adding(-1) }

    /// The next one or the one before. Your own dates don't step.
    func stepped(_ n: Int) -> Period {
        switch by {
        case .week: return .week(first.adding(7 * n))
        case .month:
            let i = first.y * 12 + first.m - 1 + n
            return .month(TripDay(i / 12, i % 12 + 1, 1))
        case .year: return .year(first.y + n)
        case .dates: return self
        }
    }

    /// What it's fair to hold it against: the whole one before or, while this one is still running, the same number of
    /// days of it. 31 March against February is all of February.
    func before(today: TripDay) -> (days: Period, running: Bool)? {
        guard by != .dates, today >= first else { return nil }
        let old = stepped(-1)
        guard today < last else { return (old, false) }
        // A year is held against the same date, so a leap day doesn't push it along by one.
        let end = by == .year ? min(TripDay(old.first.y, today.m, 1).adding(today.d - 1), Period.monthEnd(old.first.y, today.m)) : min(old.first.adding(first.days(to: today)), old.last)
        return (Period(by: by, first: old.first, last: end), true)
    }

    struct Part: Equatable, Identifiable {
        enum Size { case day, week, month }
        let size: Size
        let days: Period
        var id: String { days.first.description }
    }
    /// Its bars: days up to a fortnight, then weeks up to three months, then months.
    var parts: [Part] {
        var out: [Part] = []
        if by != .year, count <= 14 {
            return (0..<count).map { let d = first.adding($0); return Part(size: .day, days: .dates(d, d)) }
        }
        let weekly = by != .year && count <= 92
        var from = first
        while from <= last {
            let whole = weekly ? Period.week(from) : Period.month(from)
            let to = min(whole.last, last)
            // Whole months stay months, so a bar in a year can open its month.
            out.append(Part(size: weekly ? .week : .month, days: from == whole.first && to == whole.last ? whole : .dates(from, to)))
            from = to.adding(1)
        }
        return out
    }
}
