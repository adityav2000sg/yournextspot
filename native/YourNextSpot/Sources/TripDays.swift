import Foundation

// MARK: - Laying out the days. Pure (UnitTests/TripDaysTests.swift).

/// A place that could be in a trip, already found on Apple Maps, so its position is real.
struct TripSpot: Hashable, Codable, Identifiable {
    struct Vote: Hashable, Codable { var kind: String; var line: String; var source: String? = nil; var url: String? = nil }
    var id: String
    var name: String
    /// "restaurant", "coffee" or "bar", as Experience writes them.
    var kind: String
    var lat: Double, lng: Double
    var votes: [Vote] = []
    var score: Double = 0
    /// One of their most loved dishes, when this is a place for it.
    var dish: String? = nil
    var onHitList = false
    /// Their own best verdict here, 1 to 5.
    var verdict: Int? = nil
    /// 1 Sunday … 7 Saturday, when the days it's shut are known.
    var closed: Set<Int> = []
    var pricey = false
    /// Their own photo of it, by its file on this phone.
    var photo: String? = nil
}

enum TripSlot: Int, Codable, CaseIterable, Comparable {
    case morning, lunch, evening
    static func < (a: TripSlot, b: TripSlot) -> Bool { a.rawValue < b.rawValue }
    /// When it can start, in hours of the day, and how long to sit down for.
    var window: (from: Double, to: Double, length: Double) { switch self { case .morning: (8, 11, 0.75); case .lunch: (12, 14.5, 1.25); case .evening: (18.5, 21.5, 1.5) } }
}

struct TripMeal: Codable, Hashable, Identifiable {
    enum What: Codable, Hashable { case spot(TripSpot), booked(id: String, name: String, at: Date) }
    var slot: TripSlot
    var what: What
    var city: TripCity
    var id: String { switch what { case .spot(let s): "\(slot.rawValue)-\(s.id)"; case .booked(let i, _, _): "\(slot.rawValue)-b-\(i)" } }
    var spot: TripSpot? { if case .spot(let s) = what { s } else { nil } }
}
struct TripDayPlan: Codable, Hashable, Identifiable {
    var day: TripDay
    var cities: [TripCity]
    var meals: [TripMeal]
    var id: String { day.description }
}

enum TripDays {
    struct Wants { var taste: TripTaste.Level = .none; var thrifty = false }

    /// Which city a meal is in. Before noon on a day they move, they're still where they slept, unless a train says otherwise.
    static func city(_ t: TripFound, _ d: TripDay, _ s: TripSlot, at: Date) -> TripCity? {
        if let x = t.rides.filter({ $0.timed && $0.to.country == t.country && $0.lands <= at && TripDay($0.lands, $0.to.zone ?? .current) == d }).max(by: { $0.lands < $1.lands }) { return x.to }
        if let x = t.rides.filter({ $0.timed && $0.from?.country == t.country && $0.leaves > at && TripDay($0.leaves, $0.from?.zone ?? .current) == d }).min(by: { $0.leaves < $1.leaves }), d != t.last { return x.from }
        if d == t.last, let f = t.rides.last(where: { $0.from?.country == t.country && $0.to.country != t.country })?.from { return s == .morning ? (t.nights[d.adding(-1)] ?? f) : f }
        if s == .morning, let c = t.nights[d.adding(-1)] { return c }
        return t.nights[d] ?? t.nights[d.adding(-1)]
    }

    /// Is there room to sit down in this meal's hours? Two hours after landing, three before taking off, and not over a meeting.
    static func free(_ t: TripFound, _ d: TripDay, _ s: TripSlot, zone: TimeZone, now: Date) -> Date? {
        let w = s.window
        var from = d.at(w.from, zone); let latest = d.at(w.to, zone), need = w.length * 3600
        if let l = t.lands { from = max(from, l.addingTimeInterval(2 * 3600)) }
        from = max(from, now)
        // On a train at lunch is not lunch.
        var taken = t.busy.map { ($0.start, $0.end) } + t.rides.filter { $0.timed && $0.from?.country == t.country && $0.to.country == t.country }.map { ($0.leaves.addingTimeInterval(-1800), $0.lands.addingTimeInterval(1800)) }
        taken.sort { $0.0 < $1.0 }
        for (a, b) in taken where a < from.addingTimeInterval(need) && b > from { from = max(from, b) }
        guard from <= latest else { return nil }
        if let l = t.leaves, from.addingTimeInterval(need) > l.addingTimeInterval(-3 * 3600) { return nil }
        return from
    }

    /// The slot a booked table takes.
    static func slot(_ d: Date, _ zone: TimeZone) -> TripSlot {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let h = c.component(.hour, from: d)
        return h < 11 ? .morning : h < 17 ? .lunch : .evening
    }

    static func worth(_ s: TripSpot, _ w: Wants) -> Double {
        var n = s.score
        if s.onHitList { n += 20 }
        let kinds = Set(s.votes.map(\.kind))
        switch w.taste {
        case .deep:  if kinds.contains("friend") { n += 4 }; if s.dish != nil { n += 3 }; if kinds.isSubset(of: ["guide", "crowd"]) { n -= 2 }   // they've done the famous ones
        case .some:  if kinds.contains("friend") { n += 1 }; if s.dish != nil { n += 1 }
        case .taste, .none: if kinds.contains("guide") { n += 2 }
        }
        if w.thrifty, s.pricey { n -= 1 }
        return n
    }

    static func plan(_ t: TripFound, spots: [TripCity: [TripSpot]], loved: [String] = [], wants: Wants = Wants(), now: Date, home: TimeZone) -> [TripDayPlan] {
        guard let last = t.last else { return [] }
        var used = Set<String>(), dishes = Set<String>(), again = false
        /// Days that already have an expensive meal: no second one that day, unless they put it on their own hit list. A free lunch beats two tasting menus.
        var splurged = Set<TripDay>()
        var out: [TripDayPlan] = []
        // One place on Apple Maps is one place, and one they rated Never or Not again isn't offered.
        let pool = spots.mapValues { $0.filter { ($0.verdict ?? 5) > 2 }.sorted { worth($0, wants) > worth($1, wants) } }
        var booked = Set(t.tables.map { TripCities.fold($0.name) })
        booked.remove("")

        func pick(_ kinds: [String], _ c: TripCity, _ d: TripDay, near: TripSpot?, dish: String? = nil) -> TripSpot? {
            func ok(_ s: TripSpot) -> Bool {
                kinds.contains(s.kind) && !used.contains(s.id) && !booked.contains(TripCities.fold(s.name)) && !s.closed.contains(d.weekday)
                    && !(s.pricey && !s.onHitList && splurged.contains(d))
                    && !((s.verdict ?? 0) >= 4 && again) && (dish == nil ? s.dish.map { !dishes.contains($0) } ?? true : s.dish == dish)
            }
            let every = (pool[c] ?? []).filter(ok)
            // A tasting menu two nights running only when there's nothing else to eat.
            let calm = splurged.contains(d.adding(-1)) || splurged.contains(d.adding(1)) ? every.filter { !$0.pricey || $0.onHitList } : every
            let all = calm.isEmpty ? every : calm
            // A kilometre costs about as much as half a vote, so a day stays together without passing up the best place.
            let best = all.max { a, b in
                func n(_ s: TripSpot) -> Double { worth(s, wants) - (near.map { min(8, 0.6 * TripCalendar.km($0.lat, $0.lng, s.lat, s.lng)) } ?? 0) }
                return n(a) < n(b)
            }
            if let s = best { used.insert(s.id); if let x = s.dish { dishes.insert(x) }; if (s.verdict ?? 0) >= 4 { again = true }; if s.pricey { splurged.insert(d) } }
            return best
        }

        struct Open { let day: TripDay; let slot: TripSlot; let city: TripCity; let from: Date }
        var open: [Open] = [], fixed: [TripDay: [TripMeal]] = [:]
        var d = t.first
        while d <= last {
            for s in TripSlot.allCases {
                let base = t.nights[d] ?? t.nights[d.adding(-1)] ?? t.cities.first
                let zone = base?.zone ?? home
                if let b = t.tables.first(where: { TripDay($0.start, zone) == d && slot($0.start, zone) == s }) {
                    if let c = b.city ?? city(t, d, s, at: b.start) ?? base { fixed[d, default: []].append(TripMeal(slot: s, what: .booked(id: b.id, name: b.name, at: b.start), city: c)) }
                    continue
                }
                guard let from = free(t, d, s, zone: zone, now: now), let c = city(t, d, s, at: from) else { continue }
                open.append(Open(day: d, slot: s, city: c, from: from))
            }
            d = d.adding(1)
        }
        var chosen: [String: TripSpot] = [:]
        func key(_ o: Open) -> String { "\(o.day)|\(o.slot.rawValue)" }
        func fits(_ dish: String, _ o: Open) -> Bool {
            let kind = (pool[o.city] ?? []).first { $0.dish == dish }?.kind
            return kind == "coffee" ? o.slot == .morning : o.slot != .morning
        }
        // The dishes they love first, each at the best place for it, at dinner if there's one free.
        for x in loved {
            let places = open.filter { chosen[key($0)] == nil && fits(x, $0) }.sorted { ($0.slot == .evening ? 0 : 1, $0.day.description) < ($1.slot == .evening ? 0 : 1, $1.day.description) }
            for o in places { if let s = pick(["restaurant", "coffee", "bar"], o.city, o.day, near: nil, dish: x) { chosen[key(o)] = s; break } }
        }
        // Then each day: dinner, lunch near it, coffee near lunch.
        for day in Array(Set(open.map(\.day))).sorted() {
            var near = open.filter { $0.day == day }.compactMap { chosen[key($0)] }.first
            for s in [TripSlot.evening, .lunch, .morning] {
                guard let o = open.first(where: { $0.day == day && $0.slot == s }), chosen[key(o)] == nil else { continue }
                let same = near.flatMap { n in (pool[o.city] ?? []).contains { $0.id == n.id } ? n : nil }
                let zone = o.city.zone ?? home
                var c = Calendar(identifier: .gregorian); c.timeZone = zone
                // In late: a bar, not a kitchen that's closing.
                let late = s == .evening && c.component(.hour, from: o.from) >= 21
                let p = s == .morning ? pick(["coffee"], o.city, day, near: same)
                    : late ? pick(["bar"], o.city, day, near: same) ?? pick(["restaurant"], o.city, day, near: same)
                    : pick(["restaurant"], o.city, day, near: same) ?? (s == .evening ? pick(["bar"], o.city, day, near: same) : nil)
                if let p { chosen[key(o)] = p; near = p }
            }
        }
        d = t.first
        while d <= last {
            let meals = ((fixed[d] ?? []) + open.filter { $0.day == d }.compactMap { o in chosen[key(o)].map { TripMeal(slot: o.slot, what: .spot($0), city: o.city) } }).sorted { $0.slot < $1.slot }
            var cities: [TripCity] = []
            for m in meals where !cities.contains(m.city) { cities.append(m.city) }
            if cities.isEmpty, let c = t.nights[d] ?? t.nights[d.adding(-1)] { cities = [c] }
            if !meals.isEmpty || !cities.isEmpty { out.append(TripDayPlan(day: d, cities: cities, meals: meals)) }
            d = d.adding(1)
        }
        return out
    }
}
