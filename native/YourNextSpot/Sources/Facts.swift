import Foundation

// MARK: - One rule for every fact about you
//
// Your number one, your regular, when you go out, how many cities: each is worked out here and nowhere else, and every
// screen, card, widget and notification reads it. Two screens can only disagree when they're counting different visits
// (this year's, one kind's, the ones that aren't Just me), never because they count differently.
//
// Ties always end the same way, whatever order the visits come in: the most recent wins, then the name.
//
// A spot's verdict is the one you gave it last. Obsessed in March and Never again in June is Never again, everywhere. Each
// visit keeps its own.
//
// Launch with -factsCheck to check the rules on made-up visits (and -strict to stop the app if one is wrong).

@MainActor
enum Facts {
    // MARK: Time

    /// Years and months as visits keep them ("2026-12-14"), whatever calendar the phone is set to, in your language.
    nonisolated static var calendar: Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = .current; g.locale = .current; g.firstWeekday = Calendar.current.firstWeekday
        return g
    }
    /// Mondays to Sundays, wherever you are.
    nonisolated static var weeks: Calendar { var c = Calendar.current; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; return c }
    nonisolated static var thisYear: Int { calendar.component(.year, from: .now) }
    nonisolated static var thisMonth: Int { calendar.component(.month, from: .now) }
    nonisolated static var today: TripDay { TripDay(.now, .current) }

    // MARK: Most often

    struct Count<Key: Hashable> { let key: Key; let n: Int; let last: Visit }

    /// The later of two visits: by day, then by meal (dinner is after lunch, whichever you wrote down first), then by the
    /// time, then by which was logged last. A visit with no meal (an import) comes before the ones that have one.
    nonisolated static func newer(_ a: Visit, _ b: Visit) -> Bool {
        let x = a.day ?? Visit.dayKey(a.visitDate), y = b.day ?? Visit.dayKey(b.visitDate)
        if x != y { return x > y }
        let m = slot(a), n = slot(b)
        if m != n { return m > n }
        if a.visitDate != b.visitDate { return a.visitDate > b.visitDate }
        let s = a.loggedAt ?? .distantPast, t = b.loggedAt ?? .distantPast
        return s != t ? s > t : a.id < b.id
    }
    private nonisolated static func slot(_ v: Visit) -> Int { v.place.experience.moments.firstIndex(of: v.moment) ?? -1 }

    /// Each key with how many visits it's on, most first. Level: the one on the latest visit, then by name.
    static func most<Key: Hashable>(_ rows: [(key: Key, visit: Visit)]) -> [Count<Key>] {
        var out: [Key: (n: Int, last: Visit)] = [:]
        for r in rows {
            if let o = out[r.key] { out[r.key] = (o.n + 1, newer(r.visit, o.last) ? r.visit : o.last) } else { out[r.key] = (1, r.visit) }
        }
        return out.map { Count(key: $0.key, n: $0.value.n, last: $0.value.last) }.sorted { a, b in
            if a.n != b.n { return a.n > b.n }
            if a.last.id != b.last.id { return newer(a.last, b.last) }
            return "\(a.key)" < "\(b.key)"
        }
    }

    // MARK: Your spots, best first

    struct Ranked: Equatable { let key: String; let place: Place; let visits: Int; let rating: Rating }

    /// Each brand once: the outlet you went to last, every visit counted, the verdict you gave it last.
    static func spots(_ vs: [Visit]) -> [Ranked] {
        var out: [String: (last: Visit, n: Int)] = [:]
        for v in vs {
            let k = Outlet.key(v.place)
            if let o = out[k] { out[k] = (newer(v, o.last) ? v : o.last, o.n + 1) } else { out[k] = (v, 1) }
        }
        return out.map { Ranked(key: $0.key, place: $0.value.last.place, visits: $0.value.n, rating: $0.value.last.rating) }
    }

    /// Every kind in one list: by verdict, then its place in its own kind's ranking, then more visits, then the name.
    static func overall(_ vs: [Visit], place: [String: Int]) -> [Ranked] {
        spots(vs).sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            let x = place[a.key] ?? .max, y = place[b.key] ?? .max
            if x != y { return x < y }
            if a.visits != b.visits { return a.visits > b.visits }
            return a.place.name != b.place.name ? a.place.name < b.place.name : a.key < b.key
        }
    }

    /// Some of your visits (a year's, the ones that aren't Just me): by the last verdict among those, then the overall order.
    static func overall(_ vs: [Visit], after all: [Ranked]) -> [Ranked] {
        let at = Dictionary(all.enumerated().map { ($0.element.key, $0.offset) }, uniquingKeysWith: { a, _ in a })
        return spots(vs).sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            let x = at[a.key] ?? .max, y = at[b.key] ?? .max
            return x != y ? x < y : a.key < b.key
        }
    }

    // MARK: Your regular, and the one you're most obsessed with

    /// The place you keep going back to: the most visits, at least two, and not one you've since called Never again.
    /// Between places you've been to as often, one you've since called Meh gives way to one you still like.
    static func regular(_ vs: [Visit]) -> (place: Place, visits: Int)? {
        let gone = Set(spots(vs).filter { $0.rating == .never }.map(\.key))
        let meh = Set(spots(vs).filter { $0.rating == .meh }.map(\.key))
        let often = most(vs.map { (Outlet.key($0.place), $0) }).filter { !gone.contains($0.key) }
        guard let top = often.first, top.n > 1 else { return nil }
        let pick = often.first { $0.n == top.n && !meh.contains($0.key) } ?? top
        return (pick.last.place, pick.n)
    }
    /// The place you're Obsessed with, going by the verdict you gave it last: the one with the most in a row, counting back
    /// from your latest visit. Level, the one higher in your overall ranking (`all`), so this and Home name the same place.
    static func obsession(_ vs: [Visit], after all: [Ranked]) -> (place: Place, running: Int, visits: Int)? {
        let by = Dictionary(grouping: vs) { Outlet.key($0.place) }
        var top: (place: Place, running: Int, visits: Int)?
        for r in overall(vs, after: all) where r.rating == .obsessed {
            let n = (by[r.key] ?? []).sorted(by: newer).prefix { $0.rating == .obsessed }.count
            if n > top?.running ?? 0 { top = (r.place, n, r.visits) }
        }
        return top
    }

    /// A spot worth going back to this week: one you loved, in the city you were last out in, and not for a month. The most
    /// loved first, then the longest away; a different one of the first few each week, so it never nags about the same place.
    static func backTo(_ vs: [Visit], on date: Date = .now, skip: (Place) -> Bool = { _ in false }) -> Place? {
        guard let city = vs.max(by: { newer($1, $0) })?.place.cityKey, city != nowhere else { return nil }
        let monthAgo = date.addingTimeInterval(-30 * 86_400)
        var last: [String: Date] = [:]
        for v in vs { let k = Outlet.key(v.place); last[k] = max(last[k] ?? .distantPast, v.visitDate) }
        let due = spots(vs).filter { s in
            s.place.cityKey == city && s.rating.rawValue >= Rating.goBack.rawValue && last[s.key]! < monthAgo && !skip(s.place)
        }.sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            return last[a.key]! != last[b.key]! ? last[a.key]! < last[b.key]! : a.key < b.key
        }.prefix(4)
        guard !due.isEmpty else { return nil }
        return due[Int(date.timeIntervalSince1970 / (7 * 86_400)) % due.count].place
    }

    // MARK: When you go out

    struct Peak: Equatable {
        /// 0 is Monday. Two when they're level.
        let weekdays: [Int]
        /// Every visit on them: what their circles show, so the words, the picture and the number say one thing.
        let visits: Int
        /// "Thursday", or "Thursday and Sunday".
        @MainActor var label: String { weekdays.map(Facts.dayName).formatted(.list(type: .and)) }
        /// "Thursdays", for "You go out most on". The other languages say it with the day's plain name.
        @MainActor var often: String {
            guard Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true else { return label }
            return weekdays.map { Facts.dayName($0) + "s" }.formatted(.list(type: .and))
        }
    }
    /// The day you're out the most, with three visits at least. Two level days share it; with three or more level, no day
    /// stands out. Never a day and a meal together: three Sunday dinners aren't your busiest day when Thursday has eight visits.
    static func peak(_ vs: [Visit]) -> Peak? {
        let d = days(vs), top = d.max() ?? 0, on = d.indices.filter { d[$0] == top }
        return top > 2 && on.count < 3 ? Peak(weekdays: on, visits: top * on.count) : nil
    }
    /// "You're a dinner person": only when that's the moment you're out the most, ahead of every other, at a third of your
    /// visits or more.
    static func person(_ vs: [Visit]) -> (moment: String, share: Int)? {
        let all = most(vs.compactMap { v in moment(v).map { ($0, v) } })
        guard (days(vs).max() ?? 0) > 2, let top = all.first, all.count < 2 || all[1].n < top.n, top.n * 3 >= vs.count else { return nil }
        return (top.key, Int((Double(top.n) / Double(vs.count) * 100).rounded()))
    }
    private static func moment(_ v: Visit) -> String? {
        let m = v.moment.trimmingCharacters(in: .whitespaces)
        return m.isEmpty ? nil : m
    }
    static func dayName(_ weekday: Int) -> String { calendar.standaloneWeekdaySymbols[(weekday + 1) % 7] }

    /// Visits on each day, Monday first.
    static func days(_ vs: [Visit]) -> [Int] {
        var d = Array(repeating: 0, count: 7)
        for v in vs where !v.isUndated { d[v.weekday] += 1 }
        return d
    }

    /// The places you've been to more than once on your busiest day, three at most.
    static func usual(_ vs: [Visit], on peak: Peak) -> [Ranked] {
        Array(spots(vs.filter { peak.weekdays.contains($0.weekday) }).filter { $0.visits > 1 }.sorted { $0.visits > $1.visits }.prefix(3))
    }

    // MARK: Times of day

    static let timeNames = [String(localized: "Breakfast"), String(localized: "Lunch"), String(localized: "Afternoon"), String(localized: "Dinner"), String(localized: "Late")]
    /// Which of those a visit was, by the moment it was saved with.
    static func time(_ v: Visit) -> Int? {
        switch v.moment.lowercased() {
        case "breakfast", "brunch", "early morning", "morning": 0
        case "lunch", "midday": 1
        case "afternoon": 2
        case "dinner", "evening": 3
        case "late night": 4
        default: nil
        }
    }
    static func times(_ vs: [Visit]) -> [Int] {
        var n = Array(repeating: 0, count: timeNames.count)
        for v in vs { if let t = time(v) { n[t] += 1 } }
        return n
    }

    // MARK: Months

    struct Month: Hashable, Comparable {
        let year: Int, month: Int
        static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
        /// The first of it, for writing its name.
        @MainActor var date: Date { Facts.calendar.date(from: DateComponents(year: year, month: month)) ?? .now }
    }
    /// The month you went out the most.
    static func busiestMonth(_ vs: [Visit]) -> (month: Month, visits: Int)? {
        most(vs.filter { !$0.isUndated }.map { (Month(year: $0.year, month: $0.month), $0) }).first.map { ($0.key, $0.n) }
    }
    /// The month you tried the most places for the first time.
    static func newestMonth(_ vs: [Visit]) -> (month: Month, spots: Int)? {
        busiestMonth(YearGoal.firsts(vs)).map { ($0.month, $0.visits) }
    }
    /// Visits in each of the last months, this one last, the empty ones too.
    static func lastMonths(_ vs: [Visit], _ count: Int, now: Date = .now) -> [(month: Month, visits: Int)] {
        let c = calendar.dateComponents([.year, .month], from: now), last = (c.year ?? 2027) * 12 + (c.month ?? 1) - 1
        return ((last - count + 1)...last).map { m in
            let month = Month(year: m / 12, month: m % 12 + 1)
            return (month, vs.count { $0.year == month.year && $0.month == month.month })
        }
    }
    /// Visits in each month of these, January first.
    static func months(_ vs: [Visit]) -> [Int] {
        var m = Array(repeating: 0, count: 12)
        for v in vs where !v.isUndated { m[v.month - 1] += 1 }
        return m
    }

    // MARK: What and where

    /// Visits to restaurants, cafés and bars. Always visits, not spots: three trips to one bar are three nights at a bar.
    static func mix(_ vs: [Visit]) -> [(kind: Experience, visits: Int)] {
        Experience.allCases.map { e in (e, vs.reduce(0) { $0 + ($1.place.experience == e ? 1 : 0) }) }
    }
    /// Whole percentages that add up to 100: the ones that lost most to rounding get the points left over.
    static func percents(_ ns: [Int]) -> [Int] {
        let total = ns.reduce(0, +)
        guard total > 0 else { return ns.map { _ in 0 } }
        var out = ns.map { $0 * 100 / total }
        let left = 100 - out.reduce(0, +)
        for i in ns.indices.sorted(by: { a, b in
            let x = ns[a] * 100 % total, y = ns[b] * 100 % total
            return x != y ? x > y : a < b
        }).prefix(left) { out[i] += 1 }
        return out
    }

    /// Cities you've been to. A spot saved without a city isn't in one, so it doesn't count as one.
    static func cities(_ vs: [Visit]) -> Set<String> { Set(vs.map(\.place.cityKey)).subtracting([nowhere]) }
    static let nowhere = "Elsewhere"

    /// The verdict you give most: level ones go to the higher.
    nonisolated static func usual(_ counts: [Int]) -> Rating {
        Rating(rawValue: (counts.indices.max { (counts[$0], $0) < (counts[$1], $1) } ?? 3) + 1) ?? .goBack
    }
    /// The kind of critic that makes you, in English as it goes on your Hot Takes page. Passport says the verdict itself.
    nonisolated static func critic(_ counts: [Int]) -> String {
        switch usual(counts) {
        case .obsessed: "The hype machine"
        case .goBack, .solid: "The fair judge"
        case .meh: "The tough crowd"
        case .never: "The unimpressed"
        }
    }

    struct Area: Hashable { let city: String; let name: String }
    /// The areas these visits were in, most visits first. The same name in two cities is two areas.
    static func areas(_ vs: [Visit]) -> [Count<Area>] {
        most(vs.compactMap { v in v.place.areaName.map { (Area(city: v.place.cityKey, name: $0), v) } })
    }
    /// The areas with their names, and their city where two share one.
    static func areaNames(_ vs: [Visit]) -> [(name: String, visits: Int)] {
        let all = areas(vs), times = Dictionary(all.map { ($0.key.name, 1) }, uniquingKeysWith: +)
        return all.map { a in (times[a.key.name]! > 1 && a.key.city != a.key.name ? a.key.name + ", " + a.key.city : a.key.name, a.n) }
    }

    /// The cuisines you ate, in English as they're stored, most visits first. Restaurants only: "Specialty coffee" is what
    /// a café is, not a cuisine.
    static func cuisines(_ vs: [Visit]) -> [(name: String, visits: Int)] {
        let rows = vs.filter { $0.place.experience == .restaurant }.compactMap { v in
            (v.place.realCuisine ?? PlaceInfoStore.shared.cached(v.place)?.cuisineName).map { (name: $0.trimmingCharacters(in: .whitespaces), visit: v) }
        }.filter { !$0.name.isEmpty }
        return most(rows.map { ($0.name.lowercased(), $0.visit) }).map { c in
            (rows.first { $0.visit.id == c.last.id && $0.name.lowercased() == c.key }?.name ?? c.key, c.n)
        }
    }

    // MARK: Who with

    struct Person: Equatable { let key: String; let name: String; let n: Int }
    /// Everyone you've been out with, by person, not by spelling (see Store.company). Most outings first.
    static func crew(_ vs: [Visit], company: (Visit) -> [(key: String, name: String)]) -> [Person] {
        var names: [String: String] = [:]
        var rows: [(key: String, visit: Visit)] = []
        for v in vs { for p in company(v) { names[p.key] = min(names[p.key] ?? p.name, p.name); rows.append((p.key, v)) } }
        return most(rows).map { Person(key: $0.key, name: names[$0.key] ?? $0.key, n: $0.n) }
    }
    /// Everyone level at the top. More than one: nobody's crowned.
    static func leaders(_ crew: [Person]) -> [Person] { crew.filter { $0.n == crew.first?.n } }
}

// MARK: - A visit's own day

extension Visit {
    /// The day it was where you were: what the year, the month and the weekday of a visit always go by.
    private var ymd: (y: Int, m: Int, d: Int) {
        if let day {
            let p = day.split(separator: "-").compactMap { Int($0) }
            // A phone on another calendar can have kept "2569-12-14": the date itself is still right.
            if p.count == 3, (1900...2200).contains(p[0]), (1...12).contains(p[1]) { return (p[0], p[1], p[2]) }
        }
        var g = Calendar(identifier: .gregorian)
        g.timeZone = .current
        let c = g.dateComponents([.year, .month, .day], from: visitDate)
        return (c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
    /// Nought when nobody said which: it's then in no year's count.
    var year: Int { isUndated ? 0 : ymd.y }
    var month: Int { ymd.m }
    /// 0 is Monday.
    var weekday: Int {
        let (y0, m, d) = ymd
        let y = m < 3 ? y0 - 1 : y0
        return (y + y / 4 - y / 100 + y / 400 + [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4][m - 1] + d + 6) % 7
    }
    /// The day itself, for a week, a month or dates of your own (Periods.swift).
    var ownDay: TripDay { let c = ymd; return TripDay(c.y, c.m, c.d) }
    func isIn(year: Int, month: Int? = nil) -> Bool { let c = ymd; return !isUndated && c.y == year && (month == nil || c.m == month) }
}

// MARK: - Yours

extension Store {
    /// The visits anyone may see: everything made to be shared is made from these.
    var openVisits: [Visit] { visits.filter { !$0.isJustMe } }

    /// All your spots, best first, every kind together.
    var rankedOverall: [Facts.Ranked] {
        if let r = memo.overall { return r }
        var place: [String: Int] = [:]
        for e in Experience.allCases {
            for (i, p) in ranked(e).enumerated() { let k = Outlet.key(p); place[k] = min(place[k] ?? i, i) }
        }
        let r = Facts.overall(visits, place: place)
        memo.overall = r
        return r
    }
    /// The same order for some of your visits.
    func rankedOverall(in vs: [Visit]) -> [Facts.Ranked] { Facts.overall(vs, after: rankedOverall) }

    /// What you think of a place: the last verdict you gave it, at any of its outlets. Nil when you haven't been.
    func verdict(_ p: Place) -> Rating? {
        if memo.verdicts == nil { memo.verdicts = Dictionary(Facts.spots(visits).map { ($0.key, $0.rating) }, uniquingKeysWith: { a, _ in a }) }
        return memo.verdicts?[Outlet.key(p)]
    }
    /// Your verdict as other people may see it: from the visits that aren't Just me.
    func openVerdict(_ p: Place) -> Rating? {
        let k = Outlet.key(p)
        return Facts.spots(openVisits.filter { Outlet.key($0.place) == k }).first?.rating
    }
    /// The same, with Never again standing in for never been: for sorting.
    func verdictOrNever(_ p: Place) -> Rating { verdict(p) ?? .never }

    /// Cities you've been to. Saved ones don't count until you go.
    var cityCount: Int { Facts.cities(visits).count }
    /// Countries you've been to.
    func countryCount(_ vs: [Visit]) -> Int { Set(vs.map { countryKey($0.place) }).subtracting([""]).count }

    /// Where you always end up: your regular, or your number one until there is one.
    var goTo: Place? { Facts.regular(visits)?.place ?? rankedOverall.first.flatMap { $0.rating.rawValue >= Rating.solid.rawValue ? $0.place : nil } }

    /// How many times a friend has loved a spot they first saw on yours. The server counts it (/me). -led N for pictures.
    var ledCount: Int {
        #if DEBUG
        if let n = Launch.value("-led").flatMap(Int.init) { return n }
        #endif
        return Session.shared.user?.ledCount ?? 0
    }

    func crew(_ vs: [Visit]) -> [Facts.Person] { Facts.crew(vs, company: company) }

    /// Spots logged this month.
    var spotsThisMonth: Int { Facts.spots(visits.filter { $0.isIn(year: Facts.thisYear, month: Facts.thisMonth) }).count }
}

#if DEBUG
extension Facts {
    /// -factsCheck: every rule above, on made-up visits in fifty different orders. Prints what failed, or that nothing did.
    static func selfCheck() {
        func p(_ n: String, _ e: Experience = .restaurant, _ area: String = "", _ city: String = "London", _ cuisine: String = "") -> Place {
            Place(id: n + city, name: n, experience: e, cuisine: cuisine, area: area, lat: 0, lng: 0, city: city, country: city.isEmpty ? "" : city == "Paris" ? "FR" : "GB")
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd HH:mm"
        var n = 0
        func v(_ place: Place, _ day: String, _ moment: String, _ r: Rating, with: [String] = [], justMe: Bool = false, at: Date? = nil) -> Visit {
            n += 1
            var x = Visit(id: "v\(n)", place: place, visitDate: at ?? f.date(from: day + " 20:00")!, moment: moment, rating: r, vibes: [], answers: [:], note: "", with: with, day: day)
            x.justMe = justMe ? true : nil
            return x
        }
        let nye = ISO8601DateFormatter().date(from: "2027-01-01T07:30:00Z")!   // half past eleven at night on the 31st in Los Angeles
        let all = [
            v(p("Kiln (Soho)", .restaurant, "Chinatown", "London", "Thai"), "2026-02-06", "Dinner", .goBack, with: ["Sam"]),      // Friday
            v(p("Kiln - Borough", .restaurant, "Borough", "London", "Thai"), "2026-03-13", "Dinner", .obsessed, with: ["Mei"]),   // Friday, the other outlet
            v(p("Brat", .restaurant, "Shoreditch", "London", "Basque"), "2026-03-15", "Lunch", .obsessed, with: ["Mei"]),        // Sunday
            v(p("Brat", .restaurant, "Shoreditch", "London", "Basque"), "2026-05-17", "Lunch", .solid, with: ["Sam"]),           // Sunday
            v(p("Monmouth", .coffee, "Borough"), "2026-05-19", "Morning", .goBack),
            v(p("Septime", .restaurant, "Chinatown", "Paris", "French"), "2025-11-05", "Dinner", .obsessed),
            v(p("Roadside Grill", .restaurant, "", ""), "2025-07-01", "Lunch", .meh),
            v(p("Secret Bar", .bar, "Soho"), "2026-06-03", "Late night", .obsessed, justMe: true),
            v(p("Den", .bar, "Soho"), "2026-12-31", "Late night", .solid, at: nye),
        ]
        let saved = p("Noma", .restaurant, "", "Copenhagen")   // never been: no part of any count
        let place = ["brat": 0, "kiln": 1, "septime": 2, "roadside grill": 3, "monmouth": 0, "secret bar": 0, "den": 1]
        func answers(_ vs: [Visit]) -> [String] {
            let at = Dictionary(uniqueKeysWithValues: spots(vs).map { ($0.key, place[Outlet.brandName($0.place.name)] ?? 99) })
            let whole = overall(vs, place: at), year = vs.filter { $0.year == 2026 }, open = vs.filter { !$0.isJustMe }
            let crew = Self.crew(vs) { $0.with.map { (key: $0.lowercased(), name: $0) } }
            return [
                "overall: " + whole.map { "\($0.place.name) \($0.visits) \($0.rating)" }.joined(separator: ", "),
                "2026: " + overall(year, after: whole).map(\.place.name).joined(separator: ", "),
                "open: " + overall(open, after: whole).prefix(3).map(\.place.name).joined(separator: ", "),
                "regular: \(regular(vs)?.place.name ?? "") \(regular(vs)?.visits ?? 0)",
                "obsession: \(obsession(vs, after: whole).map { "\($0.place.name) \($0.running) of \($0.visits)" } ?? "none")",
                "peak: \(peak(vs).map { "\($0.weekdays) \($0.visits)" } ?? "none")",
                "person: \(person(vs).map { "\($0.moment) \($0.share)" } ?? "none")",
                "month: \(busiestMonth(vs).map { "\($0.month.year)-\($0.month.month) \($0.visits)" } ?? "none")",
                "new: \(newestMonth(vs).map { "\($0.month.year)-\($0.month.month) \($0.spots)" } ?? "none")",
                "mix: " + mix(vs).map { "\($0.visits)" }.joined(separator: " ") + " = " + percents(mix(vs).map(\.visits)).map(String.init).joined(separator: " "),
                "cities: \(cities(vs).sorted().joined(separator: ", "))",
                "areas: " + areaNames(vs).map { "\($0.name) \($0.visits)" }.joined(separator: ", "),
                "cuisines: " + cuisines(vs).map { "\($0.name) \($0.visits)" }.joined(separator: ", "),
                "crew: " + crew.map { "\($0.name) \($0.n)" }.joined(separator: ", ") + " leaders \(leaders(crew).count)",
                "years: " + [2025, 2026, 2027].map { y in "\(vs.filter { $0.year == y }.count)" }.joined(separator: " "),
            ]
        }
        let want = [
            "overall: Secret Bar 1 obsessed, Kiln - Borough 2 obsessed, Septime 1 obsessed, Monmouth 1 goBack, Brat 2 solid, Den 1 solid, Roadside Grill 1 meh",
            "2026: Secret Bar, Kiln - Borough, Monmouth, Brat, Den",
            "open: Kiln - Borough, Septime, Monmouth",
            "regular: Brat 2", "obsession: Secret Bar 1 of 1", "peak: none", "person: none",
            "month: 2026-5 2", "new: 2026-3 1".replacingOccurrences(of: "2026-3 1", with: "2026-12 1"),
            "mix: 6 1 2 = 67 11 22", "cities: London, Paris",
            "areas: Soho 2, Borough 2, Shoreditch 2, Chinatown, London 1, Chinatown, Paris 1", "cuisines: Basque 2, Thai 2, French 1",
            "crew: Sam 2, Mei 2 leaders 2", "years: 2 7 0",
        ]
        var failed = Set<String>()
        for _ in 0..<50 {
            for (got, right) in zip(answers(all.shuffled()), want) where got != right { failed.insert("got \"\(got)\", wanted \"\(right)\"") }
        }
        // The last verdict counts: down, up, twice in a day (by meal, then by when it was logged), and a year on its own.
        let turned = p("Turned"), day = f.date(from: "2026-04-04 20:00")!
        func says(_ name: String, _ vs: [Visit], _ right: Rating) {
            for _ in 0..<20 where spots(vs.shuffled()).first?.rating != right { failed.insert(name); break }
        }
        let march = v(turned, "2026-03-01", "Dinner", .obsessed), june = v(turned, "2026-06-01", "Lunch", .never)
        says("down: Obsessed then Never again", [march, june], .never)
        says("up: Never again then Obsessed", [v(turned, "2026-03-01", "Dinner", .never), v(turned, "2026-06-01", "Lunch", .obsessed)], .obsessed)
        // Dinner was written down first, and lunch at nine that evening: dinner is still the last word.
        says("same day: dinner after lunch", [v(turned, "", "Dinner", .never, at: day), v(turned, "", "Lunch", .obsessed, at: day.addingTimeInterval(3600))], .never)
        for (a, b) in [(Rating.obsessed, Rating.never), (.never, .obsessed)] {
            var x = v(turned, "", "Dinner", a, at: day), y = v(turned, "", "Dinner", b, at: day)
            x.loggedAt = day; y.loggedAt = day.addingTimeInterval(60)
            says("same meal: the one logged last", [x, y], b)
        }
        says("an import with no meal doesn't outrank the day's dinner", [v(turned, "", "", .meh, at: day), v(turned, "2026-04-04", "Dinner", .goBack)], .goBack)
        let before = v(turned, "2025-10-01", "Dinner", .obsessed), whole = overall([before, june], place: [:])
        if overall([before], after: whole).first?.rating != .obsessed { failed.insert("2025 keeps what 2025 said") }
        if overall([june], after: whole).first?.rating != .never { failed.insert("2026 keeps what 2026 said") }
        if regular([march, june]) != nil { failed.insert("Never again isn't your regular") }
        // Two spots with two visits each: the one you've gone off gives way, though you were there last.
        let liked = p("Liked"), off = p("Gone off")
        let tie = [v(liked, "2026-01-01", "Dinner", .solid), v(liked, "2026-01-02", "Dinner", .goBack), v(off, "2026-02-01", "Dinner", .obsessed), v(off, "2026-02-02", "Dinner", .meh)]
        if regular(tie)?.place.name != "Liked" { failed.insert("a tie goes to the one you still like") }
        if regular(tie + [v(off, "2026-02-03", "Dinner", .meh)])?.place.name != "Gone off" { failed.insert("more visits still win") }
        // The busiest day: what its circle shows, whatever the meal.
        func on(_ d: Int, _ moments: [String]) -> [Visit] { moments.enumerated().map { v(liked, String(format: "2026-06-%02d", $0.offset * 7 + d), $0.element, .solid) } }
        let fri = on(5, ["Dinner", "Dinner"])   // 5 June 2026 is a Friday
        if peak(fri) != nil { failed.insert("two Fridays aren't a habit") }
        if peak(on(5, ["Dinner", "Lunch", "Dinner"])) != Peak(weekdays: [4], visits: 3) { failed.insert("three Fridays name the day") }
        let sunday = on(7, ["Dinner", "Dinner", "Dinner"]), thursday = on(4, ["Lunch", "Dinner", "Lunch", "Late night"])
        if peak(sunday + thursday) != Peak(weekdays: [3], visits: 4) { failed.insert("three Sunday dinners don't beat four Thursdays") }
        if peak(sunday + on(4, ["Lunch", "Dinner", "Lunch"])) != Peak(weekdays: [3, 6], visits: 6) { failed.insert("two level days share it") }
        if peak(sunday + on(4, ["Lunch", "Dinner", "Lunch"]) + on(1, ["Lunch", "Lunch", "Lunch"])) != nil { failed.insert("three level days name none") }
        if person(on(4, ["Lunch", "Lunch", "Dinner", "Dinner"])) != nil { failed.insert("lunch and dinner level is neither's person") }
        // Most obsessed with: the latest verdict, in a row, and level with Home's order.
        func most(_ name: String, _ vs: [Visit], order: [String] = [], _ right: String) {
            let at = Dictionary(uniqueKeysWithValues: spots(vs).map { ($0.key, order.firstIndex(of: $0.place.name) ?? 99) })
            for _ in 0..<20 {
                let s = vs.shuffled(), got = obsession(s, after: overall(s, place: at)).map { "\($0.place.name) \($0.running) of \($0.visits)" } ?? "none"
                if got != right { failed.insert("\(name): got \(got), wanted \(right)"); break }
            }
        }
        let a = p("A"), b = p("B")
        most("Obsessed then Never again isn't an obsession", [march, june], "none")
        most("the one you've gone off gives way", [v(a, "2026-01-01", "Dinner", .obsessed), v(a, "2026-01-02", "Dinner", .obsessed), v(a, "2026-01-03", "Dinner", .never), v(b, "2026-01-04", "Dinner", .obsessed)], "B 1 of 1")
        most("a Solid in between ends the run", [v(a, "2026-01-01", "Dinner", .obsessed), v(a, "2026-01-02", "Dinner", .solid), v(a, "2026-01-03", "Dinner", .obsessed)], "A 1 of 3")
        most("two running", [v(a, "2026-01-01", "Dinner", .solid), v(a, "2026-01-02", "Dinner", .obsessed), v(a, "2026-01-03", "Dinner", .obsessed)], "A 2 of 3")
        most("Solid first isn't straight to Obsessed", [v(a, "2026-01-01", "Dinner", .solid), v(a, "2026-01-02", "Dinner", .obsessed)], "A 1 of 2")
        most("a tie goes to your number one, not the newest", [v(a, "2026-01-01", "Dinner", .obsessed), v(b, "2026-06-01", "Dinner", .obsessed)], order: ["A", "B"], "A 1 of 1")
        if cities(all).contains(saved.cityKey) { failed.insert("a saved city counted") }
        for ns in [[1, 1, 1], [6, 4, 3], [0, 0, 0], [1, 0, 0], [2, 1, 4]] {
            let s = percents(ns).reduce(0, +)
            if s != (ns.reduce(0, +) == 0 ? 0 : 100) { failed.insert("\(ns) adds up to \(s)") }
        }
        // Back to: loved, same city as the last visit, a month away, and never a spot you've since gone off.
        let tenth = f.date(from: "2026-06-10 09:00")!, spring = all.filter { $0.visitDate < tenth && !$0.isJustMe }
        let week: TimeInterval = 7 * 86_400
        let picks = Set((0..<4).compactMap { backTo(spring, on: tenth.addingTimeInterval(Double($0) * week))?.name })
        if picks != ["Kiln - Borough", "Monmouth"] { failed.insert("back to: \(picks.sorted())") }
        if backTo(spring, on: tenth) != backTo(spring.shuffled(), on: tenth) { failed.insert("back to changes with the order") }
        if backTo(spring, on: tenth, skip: { _ in true }) != nil { failed.insert("back to a closed spot") }
        let gone = spring + [v(p("Kiln (Soho)", .restaurant, "Chinatown", "London", "Thai"), "2026-04-02", "Dinner", .never)]
        if backTo(gone, on: tenth)?.name.hasPrefix("Kiln") == true { failed.insert("back to one you've gone off") }
        if peak(Array(all.prefix(1))) != nil { failed.insert("one visit isn't a habit") }
        if percents([0, 0]).contains(where: { $0 != 0 }) { failed.insert("nothing is nothing") }
        // The weekday by hand and by the calendar, for every day of three years.
        var g = Calendar(identifier: .gregorian); g.timeZone = .current
        for d in 0..<1100 {
            guard let date = g.date(byAdding: .day, value: d, to: g.date(from: DateComponents(year: 2025, month: 1, day: 1, hour: 12))!) else { continue }
            let c = g.dateComponents([.year, .month, .day, .weekday], from: date)
            let x = Visit(id: "d", place: saved, visitDate: date, moment: "", rating: .solid, vibes: [], answers: [:], note: "", with: [], day: String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
            if x.weekday != (c.weekday! + 5) % 7 { failed.insert("weekday of \(x.day ?? "")"); break }
        }
        // A test sees a wrong rule as a crash that names it.
        if Launch.has("-strict"), !failed.isEmpty { fatalError(failed.sorted().joined(separator: "; ")) }
        print(failed.isEmpty ? "factsCheck: all passed, 50 orders" : "factsCheck FAILED:\n" + failed.sorted().joined(separator: "\n"))
    }
}
#endif
