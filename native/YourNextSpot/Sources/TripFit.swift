import Foundation

// MARK: - A day planned around what's already in it. Pure (UnitTests/TripFitTests.swift).
//
// Everything here comes off the calendar on this phone and stays on it. No event's name, time or position is sent to Chili,
// to Apple or to anyone: a place near an event is picked from places that were already found for the city.
// What a trip keeps of an event is taken out before it's saved to the account (BuiltTrip.forAccount) or shared.

struct TripPoint: Codable, Hashable { var lat: Double, lng: Double }

/// Something in the calendar that a day was planned around.
struct TripFixed: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var start: Date
    var end: Date
    /// Nil when the event doesn't say where it is in a way this phone can place.
    var at: TripPoint? = nil
    /// A table, so it takes a meal. Everything else only takes time.
    var table = false
    /// The days of something with no hours: a three-day conference, or the hotel. It takes no time, and says where they'll be.
    var days: [TripDay]? = nil
    /// Where they sleep. Only the morning starts from there.
    var stay = false
}

/// Why a place was picked where it was: it's close to something they're already going to.
struct TripNear: Codable, Hashable {
    /// The event's id. Its name is read from the day's `fixed`, so it's kept in one place.
    var event: String
    var km: Double
    /// Before the event, or after it.
    var before: Bool
    /// Minutes on foot, streets being longer than a straight line. Nil when it's too far to call it a walk.
    var walk: Int? { km <= TripFit.walkable ? max(1, Int((km * 1.3 / 4.8 * 60).rounded())) : nil }
}

enum TripFit {
    static let walkable = 1.5
    /// "Close to that": ten or fifteen minutes on foot. Looked for first.
    static let close = 1.0
    /// Past this, a place isn't "near" the event and nothing says it is.
    static let near = 4.0
    /// An event further than this from the city isn't in it: the office at home, on a trip.
    static let elsewhere = 60.0

    struct Window { var from: Double, to: Double, likes: Double, length: Double }
    /// The hours each one can start in, the one it likes best, and how long to sit down for.
    static func window(_ s: TripSlot) -> Window {
        switch s {
        case .morning: Window(from: 8, to: 11, likes: 9.5, length: 0.75)
        case .lunch: Window(from: 12, to: 14.5, likes: 13, length: 1.25)
        case .afternoon: Window(from: 14.5, to: 18, likes: 16, length: 0.75)
        case .evening: Window(from: 18.5, to: 21.5, likes: 19.5, length: 1.5)
        case .late: Window(from: 21, to: 22.5, likes: 21.5, length: 1)
        }
    }
    /// Dinner before a show: earlier, and quicker.
    static let early = Window(from: 17, to: 18.5, likes: 18, length: 1)

    /// The soonest they could be there. A phone still on another city's clock isn't in this one yet, and nothing in the calendar
    /// says when they land: about as long as the way takes, by the hours between the two.
    static func there(_ now: Date, home: TimeZone, city: TimeZone?, lands: Date?) -> Date {
        guard lands == nil, let city else { return now }
        let apart = abs(Double(city.secondsFromGMT(for: now) - home.secondsFromGMT(for: now))) / 3600
        return apart == 0 ? now : now.addingTimeInterval((3 + min(apart, 24 - apart)) * 3600)
    }

    /// Up to the next quarter of an hour: nobody plans to eat at 5:34.
    static func quarter(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 900).rounded(.up) * 900) }

    /// The best time to start in this window: as close as there is to the hour it likes, in a gap long enough for it.
    static func start(_ w: Window, _ d: TripDay, _ zone: TimeZone, after: Date, before: Date?, taken: [(Date, Date)]) -> Date? {
        let need = w.length * 3600, first = max(quarter(after), d.at(w.from, zone)), last = min(d.at(w.to, zone), before?.addingTimeInterval(-need) ?? .distantFuture)
        guard first <= last else { return nil }
        let likes = d.at(w.likes, zone)
        // The only times worth trying: the one it likes, the earliest, the latest, and the edges of whatever is in the way.
        let tries = [likes, first, last] + taken.flatMap { [quarter($0.1), Date(timeIntervalSince1970: (($0.0.timeIntervalSince1970 - need) / 900).rounded(.down) * 900)] }
        return tries.filter { t in t >= first && t <= last && !taken.contains { $0.0 < t.addingTimeInterval(need) && $0.1 > t } }
            .min { (abs($0.timeIntervalSince(likes)), $0) < (abs($1.timeIntervalSince(likes)), $1) }
    }

    /// What's on that day in that city. An event somewhere else isn't: nobody walks out of an office in Dubai into lunch in Delhi.
    static func on(_ t: TripFound, _ d: TripDay, _ zone: TimeZone, city: TripPoint?) -> [TripFixed] {
        t.fixed.filter { e in
            guard e.days?.contains(d) ?? (TripDay(e.start, zone) == d) else { return false }
            guard let a = e.at, let c = city else { return true }
            return TripCalendar.km(a.lat, a.lng, c.lat, c.lng) < elsewhere
        }.sorted { $0.start < $1.start }
    }
    /// The time an event takes, with the way there and back. A call takes none of that.
    static func takes(_ e: TripFixed) -> (Date, Date) {
        let way: Double = e.at != nil || e.table ? 1800 : 900
        return (e.start.addingTimeInterval(-way), e.end.addingTimeInterval(way))
    }
    /// The event a meal should be close to: the one nearest to it in time, two and a quarter hours away at most.
    /// With none, the conference they're at that day, for coffee and lunch. With none of those, the hotel, for the first coffee.
    static func anchor(_ start: Date, _ length: Double, _ all: [TripFixed], _ s: TripSlot) -> (TripFixed, before: Bool)? {
        if let a = timed(start, length, all) { return a }
        let whole = all.filter { $0.at != nil && $0.days != nil }
        if s == .morning || s == .lunch, let e = whole.first(where: { !$0.stay }) { return (e, true) }
        return s == .morning ? whole.first(where: \.stay).map { ($0, false) } : nil
    }
    private static func timed(_ start: Date, _ length: Double, _ all: [TripFixed]) -> (TripFixed, before: Bool)? {
        all.filter { $0.at != nil && $0.days == nil }.compactMap { e -> (TripFixed, Bool, Double)? in
            let to = e.start.timeIntervalSince(start.addingTimeInterval(length * 3600)), from = start.timeIntervalSince(e.end)
            let gap = to >= 0 ? to : from
            return gap >= 0 && gap <= 2.25 * 3600 ? (e, to >= 0, gap) : nil
        }.min { $0.2 < $1.2 }.map { ($0.0, $0.1) }
    }

    /// Half a day or more in one place, with a time: a conference, a workshop.
    static func long(_ e: TripFixed) -> Bool { !e.table && e.days == nil && e.end.timeIntervalSince(e.start) >= 3 * 3600 }

    /// Where to stop beside a table that's already booked: coffee before it, or after it when it's lunch.
    /// Beside a long event: coffee on the way in, or on the way out when that would be before half past seven.
    /// Nil when the day has no room for one.
    static func beside(_ e: TripFixed, _ d: TripDay, _ zone: TimeZone, after: Date, before: Date?, taken: [(Date, Date)]) -> (slot: TripSlot, at: Date)? {
        guard e.table || long(e), e.at != nil else { return nil }
        let need = 0.75 * 3600
        func open(_ s: TripSlot, _ t: Date) -> Bool {
            let w = TripFit.window(s)
            return t >= after && t >= d.at(w.from, zone) && t <= d.at(w.to, zone) && (before.map { t.addingTimeInterval(need) <= $0 } ?? true)
                && !taken.contains { $0.0 < t.addingTimeInterval(need) && $0.1 > t }
        }
        if long(e) {
            let t = Date(timeIntervalSince1970: (e.start.addingTimeInterval(-1.25 * 3600).timeIntervalSince1970 / 900).rounded(.down) * 900)
            if t >= max(after, d.at(7.5, zone)), t <= d.at(11, zone), before.map({ t.addingTimeInterval(need) <= $0 }) ?? true,
               !taken.contains(where: { $0.0 < t.addingTimeInterval(need) && $0.1 > t }) { return (.morning, t) }
        } else if TripDays.slot(e.start, zone) == .evening {
            // An hour and a quarter before, so there's time to sit and then to walk over. A late dinner: no later than six.
            let t = min(quarter(e.start.addingTimeInterval(-1.25 * 3600 - 899)), d.at(18, zone))
            return open(.afternoon, t) ? (.afternoon, t) : nil
        }
        let t = max(quarter(e.end.addingTimeInterval(1800)), d.at(14.5, zone))
        return open(.afternoon, t) ? (.afternoon, t) : nil
    }

    // MARK: A month of days

    /// 1 Sunday … 7 Saturday, from the day their week starts on.
    static func weekdays(_ first: Int) -> [Int] { (0..<7).map { (first - 1 + $0) % 7 + 1 } }
    /// The first of the month, some months on.
    static func month(_ d: TripDay, _ by: Int) -> TripDay { let n = d.y * 12 + d.m - 1 + by; return TripDay(n / 12, n % 12 + 1, 1) }
    /// The month in weeks of seven, with nothing where another month's days would be.
    static func weeks(_ d: TripDay, from first: Int) -> [[TripDay?]] {
        let a = TripDay(d.y, d.m, 1), n = a.days(to: month(a, 1)), lead = (a.weekday - first + 7) % 7
        let all: [TripDay?] = Array(repeating: nil, count: lead) + (0..<n).map { a.adding($0) }
        let full = all + Array(repeating: nil, count: (7 - all.count % 7) % 7)
        return stride(from: 0, to: full.count, by: 7).map { Array(full[$0..<($0 + 7)]) }
    }

    /// Where each of these stands when some are at the same time: side by side, in as many lanes as that needs. In order of their start.
    static func lanes(_ all: [(Double, Double)]) -> [(lane: Int, of: Int)] {
        var out = Array(repeating: (lane: 0, of: 1), count: all.count), ends: [Double] = [], run: [Int] = []
        func close() { for i in run { out[i].of = ends.count }; ends = []; run = [] }
        for (i, x) in all.enumerated() {
            if ends.allSatisfy({ $0 <= x.0 }) { close() }
            if let l = ends.firstIndex(where: { $0 <= x.0 }) { out[i].lane = l; ends[l] = x.1 } else { out[i].lane = ends.count; ends.append(x.1) }
            run.append(i)
        }
        close()
        return out
    }

    // MARK: The calendar, after the trip was made

    /// A finished trip with the calendar as it is now laid over it.
    private static func over(_ days: [TripDayPlan], _ r: TripCalendar.Read, _ placed: [String: TripPoint], _ home: TimeZone) -> TripFound? {
        guard let a = days.first, let b = days.last, let country = a.cities.first?.country ?? days.flatMap(\.cities).first?.country else { return nil }
        var t = TripFound(country: country, first: a.day, last: b.day)
        for d in days { if let c = d.cities.last { t.nights[d.day] = c; if !t.cities.contains(c) { t.cities.append(c) } } }
        t = TripCalendar.attach(r, to: t, home: home); t.placed = placed
        return t
    }
    /// Everything the calendar has on each of its days, by the clock of the city they're in.
    static func live(_ days: [TripDayPlan], _ r: TripCalendar.Read, placed: [String: TripPoint] = [:], home: TimeZone) -> [TripDay: [TripFixed]] {
        guard let t = over(days, r, placed, home) else { return [:] }
        return Dictionary(days.map { d in (d.day, on(t, d.day, d.cities.last?.zone ?? home, city: point(d.cities.last))) }, uniquingKeysWith: { a, _ in a })
    }
    private static func point(_ c: TripCity?) -> TripPoint? { c.flatMap { c in c.lat.flatMap { a in c.lng.map { TripPoint(lat: a, lng: $0) } } } }
    /// What the plan doesn't have yet and would be different with: a table, or anything on top of a planned meal. Still to come.
    static func news(_ days: [TripDayPlan], _ r: TripCalendar.Read, placed: [String: TripPoint] = [:], now: Date, home: TimeZone) -> [(day: TripDay, event: TripFixed)] {
        guard let t = over(days, r, placed, home) else { return [] }
        let live = live(days, r, placed: placed, home: home)
        var out: [(day: TripDay, event: TripFixed)] = []
        for d in days {
            for e in live[d.day] ?? [] where e.table && e.start > now && !(d.fixed ?? []).contains(where: { $0.id == e.id && $0.start == e.start }) { out.append((d.day, e)) }
        }
        for c in clashes(days, t, now: now, home: home) where !out.contains(where: { $0.event.id == c.event.id }) { out.append((c.day, c.event)) }
        return out.sorted { $0.event.start < $1.event.start }
    }

    struct Clash: Hashable { var day: TripDay; var meal: String; var event: TripFixed }
    /// Planned meals that something new in the calendar now sits on top of. Only days still to come, and only events the plan
    /// didn't already know about at that time.
    static func clashes(_ days: [TripDayPlan], _ t: TripFound, now: Date, home: TimeZone) -> [Clash] {
        days.flatMap { d in
            d.meals.compactMap { m -> Clash? in
                guard m.spot != nil, let at = m.at, at > now else { return nil }
                let zone = m.city.zone ?? home, end = at.addingTimeInterval(window(m.slot).length * 3600)
                let city = m.city.lat.flatMap { a in m.city.lng.map { TripPoint(lat: a, lng: $0) } }
                let e = on(t, d.day, zone, city: city).first { e in
                    !(d.fixed ?? []).contains { $0.id == e.id && $0.start == e.start && $0.end == e.end } && e.days == nil && e.start < end && e.end > at
                }
                return e.map { Clash(day: d.day, meal: m.id, event: $0) }
            }
        }
    }
}

extension TripDayPlan {
    /// The day with nothing from the calendar in it: no table, no event, and not that a place is close to one.
    /// The only form of a day that may leave this phone, for the account or for a friend.
    var withoutCalendar: TripDayPlan {
        var d = self
        d.fixed = nil
        d.meals.removeAll { $0.spot == nil }
        for i in d.meals.indices { d.meals[i].near = nil }
        return d
    }
}
