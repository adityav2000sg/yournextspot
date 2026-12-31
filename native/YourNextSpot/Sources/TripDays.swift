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
    /// Its hours as OpenStreetMap writes them, when they're known.
    var hours: String? = nil
}

enum TripSlot: Int, Codable, CaseIterable, Comparable {
    // The numbers are in saved trips, so the later two follow the first three. `order` is their place in a day.
    case morning = 0, lunch = 1, evening = 2, afternoon = 3, late = 4
    /// The ones every day has. A stop in the afternoon and one late are only there beside something already booked.
    static let everyDay: [TripSlot] = [.morning, .lunch, .evening]
    private var order: Int { switch self { case .morning: 0; case .lunch: 1; case .afternoon: 2; case .evening: 3; case .late: 4 } }
    static func < (a: TripSlot, b: TripSlot) -> Bool { a.order < b.order }
}

struct TripMeal: Codable, Hashable, Identifiable {
    enum What: Codable, Hashable { case spot(TripSpot), booked(id: String, name: String, at: Date) }
    var slot: TripSlot
    var what: What
    var city: TripCity
    /// When to be there. Nil in trips from before 1.3.7, and for a table, which has its own time.
    var at: Date? = nil
    /// What it's close to. Off this phone it's left out.
    var near: TripNear? = nil
    var id: String { switch what { case .spot(let s): "\(slot.rawValue)-\(s.id)"; case .booked(let i, _, _): "\(slot.rawValue)-b-\(i)" } }
    var spot: TripSpot? { if case .spot(let s) = what { s } else { nil } }
}
struct TripDayPlan: Codable, Hashable, Identifiable {
    var day: TripDay
    var cities: [TripCity]
    var meals: [TripMeal]
    /// What the calendar has on this day. Off this phone it's left out.
    var fixed: [TripFixed]? = nil
    var id: String { day.description }
}

enum TripDays {
    struct Wants {
        var taste: TripTaste.Level = .none; var thrifty = false
        /// What they want found for them: coffee, lunch, dinner, a drink after it. Nobody gets three meals a day by rule.
        var slots: Set<TripSlot> = Set(TripSlot.everyDay)
    }
    /// What this person goes out for, from their own visits, as the first answer on "Is this right?". One in eight visits is a habit.
    /// Under ten visits says nothing yet, so it's coffee, lunch and dinner. Lunch and dinner are always found: away from home
    /// people eat out for both, whatever they log at home, and a day with one dinner on it looks unfinished.
    static func usual(_ visits: [TripSlot]) -> Set<TripSlot> {
        guard visits.count >= 10 else { return Set(TripSlot.everyDay) }
        // Coffee is coffee, whether it's at ten or at four.
        let n = Dictionary(grouping: visits.map { $0 == .afternoon ? .morning : $0 }) { $0 }.mapValues(\.count)
        return Set(n.filter { $0.value * 8 >= visits.count }.keys).union([.lunch, .evening])
    }

    /// Which city a meal is in. Before noon on a day they move, they're still where they slept, unless a train says otherwise.
    static func city(_ t: TripFound, _ d: TripDay, _ s: TripSlot, at: Date) -> TripCity? {
        if let x = t.rides.filter({ $0.timed && $0.to.country == t.country && $0.lands <= at && TripDay($0.lands, $0.to.zone ?? .current) == d }).max(by: { $0.lands < $1.lands }) { return x.to }
        if let x = t.rides.filter({ $0.timed && $0.from?.country == t.country && $0.leaves > at && TripDay($0.leaves, $0.from?.zone ?? .current) == d }).min(by: { $0.leaves < $1.leaves }), d != t.last { return x.from }
        if d == t.last, let f = t.rides.last(where: { $0.from?.country == t.country && $0.to.country != t.country })?.from { return s == .morning ? (t.nights[d.adding(-1)] ?? f) : f }
        if s == .morning, let c = t.nights[d.adding(-1)] { return c }
        return t.nights[d] ?? t.nights[d.adding(-1)]
    }

    /// When to sit down for this meal, or nil when there's no room. Two hours after landing, three before taking off, half an hour
    /// from now, and not over a meeting. `late`: it's for a bar, the kitchens are closing.
    static func free(_ t: TripFound, _ d: TripDay, _ s: TripSlot, zone: TimeZone, now: Date, fixed: [TripFixed]) -> (at: Date, late: Bool)? {
        let r = room(t, now)
        let taken = self.taken(t, fixed)
        if let at = TripFit.start(TripFit.window(s), d, zone, after: r.after, before: r.before, taken: taken) { return (at, s == .evening && hour(at, zone) >= 21) }
        guard s == .evening else { return nil }
        // Something fills the evening: dinner before it.
        if fixed.contains(where: { $0.days == nil && hour($0.start, zone) >= 18 }), let at = TripFit.start(TripFit.early, d, zone, after: r.after, before: r.before, taken: taken) { return (at, false) }
        // It's late already, or a show has just ended: a drink.
        return TripFit.start(TripFit.window(.late), d, zone, after: r.after, before: r.before, taken: taken).map { ($0, true) }
    }
    private static func room(_ t: TripFound, _ now: Date) -> (after: Date, before: Date?) {
        (max(now.addingTimeInterval(1800), t.lands?.addingTimeInterval(2 * 3600) ?? .distantPast), t.leaves?.addingTimeInterval(-3 * 3600))
    }
    private static func taken(_ t: TripFound, _ fixed: [TripFixed]) -> [(Date, Date)] {
        // On a train at lunch is not lunch.
        fixed.filter { $0.days == nil }.map(TripFit.takes) + t.rides.filter { $0.timed && $0.from?.country == t.country && $0.to.country == t.country }.map { ($0.leaves.addingTimeInterval(-1800), $0.lands.addingTimeInterval(1800)) }
    }
    private static func hour(_ d: Date, _ zone: TimeZone) -> Double {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let p = c.dateComponents([.hour, .minute], from: d)
        return Double(p.hour!) + Double(p.minute!) / 60
    }

    /// The slot a booked table takes.
    static func slot(_ d: Date, _ zone: TimeZone) -> TripSlot {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let h = c.component(.hour, from: d)
        return h < 11 ? .morning : h < 17 ? .lunch : .evening
    }

    /// One place under two names: "Trippa" in a guide is "Trattoria Trippa" to a friend. Close together, and the same once the kind is set aside.
    static func twins(_ a: TripSpot, _ b: TripSpot) -> Bool { twins(a.name, a.lat, a.lng, b.name, b.lat, b.lng) }
    static func twins(_ a: String, _ alat: Double, _ alng: Double, _ b: String, _ blat: Double, _ blng: Double) -> Bool {
        func own(_ s: String) -> Set<Substring> { let w = Set(TripCities.fold(s).split(separator: " ")), o = w.subtracting(kinds); return o.isEmpty ? w : o }
        return TripCalendar.km(alat, alng, blat, blng) < 0.4 && own(a) == own(b)
    }
    private static let kinds: Set<Substring> = ["the", "restaurant", "restaurante", "ristorante", "trattoria", "osteria", "pizzeria", "taverna", "tavern", "bistro", "brasserie", "cafe", "caffe", "coffee", "bar", "bakery", "roasters", "roastery", "da", "la", "le", "il", "el"]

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

    static func plan(_ t: TripFound, spots: [TripCity: [TripSpot]], loved: [String] = [], wants: Wants = Wants(), now: Date, home: TimeZone, here: TripPoint? = nil) -> [TripDayPlan] {
        guard let last = t.last else { return [] }
        var used = Set<String>(), had: [TripSpot] = [], dishes = Set<String>(), again = false
        /// Days that already have an expensive meal: no second one that day, unless they put it on their own hit list. A free lunch beats two tasting menus.
        var splurged = Set<TripDay>()
        var out: [TripDayPlan] = []
        // One place on Apple Maps is one place, and one they rated Never or Not again isn't offered.
        let pool = spots.mapValues { $0.filter { ($0.verdict ?? 5) > 2 }.sorted { worth($0, wants) > worth($1, wants) } }
        var booked = Set(t.tables.map { TripCities.fold($0.name) })
        booked.remove("")

        /// `beside`: something they're already going to, which counts for more than staying close to the day's other places.
        /// `within`: only this close to it, or nothing.
        func pick(_ kinds: [String], _ c: TripCity, _ d: TripDay, near: TripSpot?, dish: String? = nil, beside: TripPoint? = nil, within: Double? = nil) -> TripSpot? {
            func ok(_ s: TripSpot) -> Bool {
                kinds.contains(s.kind) && !used.contains(s.id) && !had.contains { twins($0, s) } && !booked.contains(TripCities.fold(s.name)) && !s.closed.contains(d.weekday)
                    && !(s.pricey && !s.onHitList && splurged.contains(d))
                    && !((s.verdict ?? 0) >= 4 && again) && (dish == nil ? s.dish.map { !dishes.contains($0) } ?? true : s.dish == dish)
            }
            let every = (pool[c] ?? []).filter { s in ok(s) && (within == nil || beside.map { TripCalendar.km($0.lat, $0.lng, s.lat, s.lng) <= within! } ?? false) }
            // A tasting menu two nights running only when there's nothing else to eat.
            let calm = splurged.contains(d.adding(-1)) || splurged.contains(d.adding(1)) ? every.filter { !$0.pricey || $0.onHitList } : every
            let all = calm.isEmpty ? every : calm
            // A kilometre costs about as much as half a vote, so a day stays together without passing up the best place.
            let best = all.max { a, b in
                func n(_ s: TripSpot) -> Double {
                    if let b = beside { return worth(s, wants) - min(30, 2 * TripCalendar.km(b.lat, b.lng, s.lat, s.lng)) }
                    return worth(s, wants) - (near.map { min(8, 0.6 * TripCalendar.km($0.lat, $0.lng, s.lat, s.lng)) } ?? 0)
                }
                return n(a) < n(b)
            }
            if let s = best { used.insert(s.id); had.append(s); if let x = s.dish { dishes.insert(x) }; if (s.verdict ?? 0) >= 4 { again = true }; if s.pricey { splurged.insert(d) } }
            return best
        }

        struct Open { let day: TripDay; let slot: TripSlot; let city: TripCity; let at: Date; let late: Bool; let by: (TripFixed, before: Bool)? }
        var open: [Open] = [], fixed: [TripDay: [TripMeal]] = [:], known: [TripDay: [TripFixed]] = [:], stops: [TripDay: TripMeal] = [:]
        func point(_ c: TripCity?) -> TripPoint? { c?.lat.flatMap { a in c?.lng.map { TripPoint(lat: a, lng: $0) } } }
        var d = t.first
        while d <= last {
            let base = t.nights[d] ?? t.nights[d.adding(-1)] ?? t.cities.first
            let zone = base?.zone ?? home
            let today = TripFit.on(t, d, zone, city: point(base))
            known[d] = today
            for s in TripSlot.everyDay {
                if let b = today.first(where: { $0.table && slot($0.start, zone) == s }) {
                    let said = t.tables.first { $0.id == b.id }?.city
                    if let c = said ?? city(t, d, s, at: b.start) ?? base { fixed[d, default: []].append(TripMeal(slot: s, what: .booked(id: b.id, name: b.name, at: b.start), city: c)) }
                    continue
                }
                guard wants.slots.contains(s), let f = free(t, d, s, zone: zone, now: now, fixed: today), let c = city(t, d, s, at: f.at) else { continue }
                open.append(Open(day: d, slot: s, city: c, at: f.at, late: f.late, by: TripFit.anchor(f.at, TripFit.window(s).length, today, s)))
            }
            // A drink after dinner, when they want one and dinner isn't already a drink.
            if wants.slots.contains(.late) {
                let dinner = open.last { $0.day == d && $0.slot == .evening }, r = room(t, now), w = TripFit.window(.late)
                let from = max(r.after, dinner?.at.addingTimeInterval(TripFit.window(.evening).length * 3600) ?? .distantPast)
                if dinner?.late != true, let at = TripFit.start(w, d, zone, after: from, before: r.before, taken: taken(t, today)), let c = city(t, d, .late, at: at) {
                    open.append(Open(day: d, slot: .late, city: c, at: at, late: true, by: TripFit.anchor(at, w.length, today, .late)))
                }
            }
            d = d.adding(1)
        }
        var chosen: [String: TripSpot] = [:]
        // A table they already have, or a day at a conference: coffee close to it first, while the best one there is still free.
        // One a day, a table's before a conference's, dinner's before lunch's.
        for d in known.keys.sorted() {
            let base = t.nights[d] ?? t.nights[d.adding(-1)] ?? t.cities.first, zone = base?.zone ?? home, today = known[d]!, r = room(t, now)
            for e in today.filter({ $0.table || TripFit.long($0) }).sorted(by: { ($0.table ? 1 : 0, $0.start) > ($1.table ? 1 : 0, $1.start) }) {
                // Coffee near the conference is already the morning's.
                if !e.table, open.contains(where: { $0.day == d && $0.slot == .morning && $0.by?.0.id == e.id }) { continue }
                guard wants.slots.contains(.morning), stops[d] == nil, let x = TripFit.beside(e, d, zone, after: r.after, before: r.before, taken: taken(t, today)), let c = city(t, d, x.slot, at: x.at) ?? base,
                      let s = pick(["coffee"], c, d, near: nil, beside: e.at, within: TripFit.close) ?? pick(["coffee"], c, d, near: nil, beside: e.at, within: TripFit.near) else { continue }
                stops[d] = TripMeal(slot: x.slot, what: .spot(s), city: c, at: x.at, near: TripNear(event: e.id, km: TripCalendar.km(e.at!.lat, e.at!.lng, s.lat, s.lng), before: x.at < e.start))
            }
        }
        func key(_ o: Open) -> String { "\(o.day)|\(o.slot.rawValue)" }
        func fits(_ dish: String, _ o: Open) -> Bool {
            let kind = (pool[o.city] ?? []).first { $0.dish == dish }?.kind
            return kind == "coffee" ? o.slot == .morning : o.slot != .morning
        }
        // The dishes they love first, each at the best place for it, at dinner if there's one free.
        for x in loved {
            let places = open.filter { chosen[key($0)] == nil && $0.by == nil && !$0.late && fits(x, $0) }.sorted { ($0.slot == .evening ? 0 : 1, $0.day.description) < ($1.slot == .evening ? 0 : 1, $1.day.description) }
            for o in places { if let s = pick(["restaurant", "coffee", "bar"], o.city, o.day, near: nil, dish: x) { chosen[key(o)] = s; break } }
        }
        // Then each day: dinner, lunch near it, coffee near lunch.
        for day in Array(Set(open.map(\.day))).sorted() {
            var near = open.filter { $0.day == day }.compactMap { chosen[key($0)] }.first
            for s in [TripSlot.evening, .late, .lunch, .morning] {
                guard let o = open.first(where: { $0.day == day && $0.slot == s }), chosen[key(o)] == nil else { continue }
                let same = near.flatMap { n in (pool[o.city] ?? []).contains { $0.id == n.id } ? n : nil }
                // Today's next meal starts from where they are, when the phone knows and it's in this city.
                let first = open.first { $0.day == day }.map { key($0) == key(o) } ?? false
                let start = here.flatMap { h in point(o.city).flatMap { c in first && same == nil && o.at.timeIntervalSince(now) < 2.5 * 3600 && TripCalendar.km(h.lat, h.lng, c.lat, c.lng) < 40 ? h : nil } }
                let by = o.by?.0.at ?? start
                let p = s == .morning ? pick(["coffee"], o.city, day, near: same, beside: by)
                    : s == .late ? pick(["bar"], o.city, day, near: same, beside: by)
                    : o.late ? pick(["bar"], o.city, day, near: same, beside: by) ?? pick(["restaurant"], o.city, day, near: same, beside: by)
                    : pick(["restaurant"], o.city, day, near: same, beside: by) ?? (s == .evening ? pick(["bar"], o.city, day, near: same, beside: by) : nil)
                if let p { chosen[key(o)] = p; near = p }
            }
        }
        d = t.first
        while d <= last {
            let picked = open.filter { $0.day == d }.compactMap { o in
                chosen[key(o)].map { s -> TripMeal in
                    let near = o.by.flatMap { e, before in e.at.map { TripNear(event: e.id, km: TripCalendar.km($0.lat, $0.lng, s.lat, s.lng), before: before) } }
                    return TripMeal(slot: o.slot, what: .spot(s), city: o.city, at: o.at, near: near.flatMap { $0.km <= TripFit.near ? $0 : nil })
                }
            }
            let meals = ((fixed[d] ?? []) + picked + [stops[d]].compactMap { $0 }).sorted { $0.slot < $1.slot }
            var cities: [TripCity] = []
            for m in meals where !cities.contains(m.city) { cities.append(m.city) }
            if cities.isEmpty, let c = t.nights[d] ?? t.nights[d.adding(-1)] { cities = [c] }
            if !meals.isEmpty || !cities.isEmpty { out.append(TripDayPlan(day: d, cities: cities, meals: meals, fixed: known[d].flatMap { $0.isEmpty ? nil : $0 })) }
            d = d.adding(1)
        }
        return out
    }
}

// MARK: - Swapping one place, without planning anything again

extension TripDays {
    /// What to offer instead of one planned place, the best first: the same kind, nowhere else in the trip, not shut that day
    /// and in that city. Only out of what was already found, so nothing is searched for.
    static func swaps(_ m: TripMeal, on day: TripDay, in days: [TripDayPlan], from pool: [TripSpot]) -> [TripSpot] {
        guard let now = m.spot else { return [] }
        let had = days.flatMap(\.meals).compactMap(\.spot), used = Set(had.map(\.id))
        // Beside something they're going to, close to that. Otherwise close to the place it stands in for.
        let from = m.near.flatMap { n in days.first { $0.day == day }?.fixed?.first { $0.id == n.event }?.at } ?? TripPoint(lat: now.lat, lng: now.lng)
        func far(_ s: TripSpot) -> Double { TripCalendar.km(from.lat, from.lng, s.lat, s.lng) }
        return pool.filter { s in
            s.kind == now.kind && !used.contains(s.id) && !had.contains { twins($0, s) } && !s.closed.contains(day.weekday) && (s.verdict ?? 5) > 2
                && TripCalendar.km(m.city.lat ?? now.lat, m.city.lng ?? now.lng, s.lat, s.lng) < 25
        }.sorted { (worth($0, Wants()) - min(12, far($0)), $1.id) > (worth($1, Wants()) - min(12, far($1)), $0.id) }
    }
    /// The same days with that one place changed. Everything else stays, its time too.
    static func swapped(_ days: [TripDayPlan], on day: TripDay, meal id: String, for s: TripSpot) -> [TripDayPlan] {
        days.map { d in
            guard d.day == day, let i = d.meals.firstIndex(where: { $0.id == id && $0.spot != nil }) else { return d }
            var d = d
            d.meals[i].what = .spot(s)
            d.meals[i].near = d.meals[i].near.flatMap { n in
                guard let e = d.fixed?.first(where: { $0.id == n.event })?.at else { return nil }
                let k = TripCalendar.km(e.lat, e.lng, s.lat, s.lng)
                return k <= TripFit.near ? TripNear(event: n.event, km: k, before: n.before) : nil
            }
            return d
        }
    }
    /// What was found and not used, kept with the trip so a place can be swapped later: a few of every kind in every city.
    static func spare(_ pools: [TripCity: [TripSpot]], _ days: [TripDayPlan], most: Int = 24) -> [TripSpot] {
        let used = Set(days.flatMap(\.meals).compactMap { $0.spot?.id }), each = max(4, most / max(1, pools.count))
        return pools.sorted { $0.key.key < $1.key.key }.flatMap { _, all -> [TripSpot] in
            let left = all.filter { !used.contains($0.id) && ($0.verdict ?? 5) > 2 }.sorted { worth($0, Wants()) > worth($1, Wants()) }
            func some(_ k: String, _ n: Int) -> [TripSpot] { Array(left.filter { $0.kind == k }.prefix(n)) }
            return some("restaurant", each / 2) + some("coffee", max(1, each / 4)) + some("bar", max(1, each / 4))
        }.map { var s = $0; s.votes = Array(s.votes.prefix(2)); return s }
    }
    /// Planned again for some days only: every other day is as it was, with its own places.
    static func only(_ new: [TripDayPlan], _ days: Set<TripDay>, else old: [TripDayPlan]) -> [TripDayPlan] {
        new.map { d in days.contains(d.day) ? d : old.first { $0.day == d.day } ?? d }
    }
    /// The places those other days have: not to be picked a second time.
    static func without(_ pool: [TripSpot], _ days: Set<TripDay>, _ old: [TripDayPlan]) -> [TripSpot] {
        let had = old.filter { !days.contains($0.day) }.flatMap(\.meals).compactMap(\.spot), ids = Set(had.map(\.id))
        return pool.filter { s in !ids.contains(s.id) && !had.contains { twins($0, s) } }
    }
    /// Whether two plans send them to the same places. The clock moves, and a new time is not a new plan.
    static func same(_ a: [TripDayPlan], _ b: [TripDayPlan]) -> Bool {
        func places(_ p: [TripDayPlan]) -> [String] { p.flatMap { d in d.meals.compactMap { m in m.spot.map { "\(d.day)|\($0.id)" } } } }
        return places(a) == places(b)
    }
}
