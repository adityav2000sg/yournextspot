import SwiftUI
import MapKit
#if canImport(FoundationModels)
import FoundationModels
#endif

#if !APPCLIP
// MARK: - A trip that builds itself: one sentence, their calendar, and places with a vote behind them

/// A finished trip, kept on the phone and with the account.
struct BuiltTrip: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var country: String
    var first: TripDay
    var last: TripDay
    var cities: [TripCity]
    var days: [TripDayPlan]
    var dishes: [TripDish] = []
    /// How many places it chose from.
    var looked = 0
    var made = Date.now
    /// Called off. Kept, so it can be brought back.
    var cancelled: Date? = nil
    /// Planned again while they were there: the day the new plan starts. The days before it are as they were.
    var again: TripDay? = nil
    /// How many times it was changed without Pro. Trips from before that was counted start with both changes left.
    var redone: Int? = nil
    /// Made where Pro isn't on sale: every day of it stays open once it is.
    var whole: Bool? = nil
    /// What they wanted found: coffee, lunch, dinner, drinks. Nil in trips from before anyone was asked.
    var wants: [TripSlot]? = nil
    /// Found and not used, so one place can be swapped without planning again.
    var others: [TripSpot]? = nil
    /// When it was last changed on any phone. Nil in trips from before they were kept with the account.
    var changed: Date? = nil
    var spots: [TripSpot] { days.flatMap(\.meals).compactMap(\.spot) }
    var title: String { cities.map(\.shown).formatted(.list(type: .and)) }
}
struct TripDish: Codable, Hashable { var dish: String; var times: Int; var loved: Int }

@MainActor
final class BuiltTrips: ObservableObject {
    static let shared = BuiltTrips()
    @Published private(set) var all: [BuiltTrip] = []
    private static let file = URL.applicationSupportDirectory.appending(path: "trips-built.json")
    private init() {
        #if DEBUG
        if let w = Launch.value("-tripsMade") { all = TripMadeUp.trips(w); return }
        if Launch.has("-tripsOld") { UserDefaults.standard.removeObject(forKey: Self.waitingKey) }
        // As on a new phone: only what the account has.
        if Launch.has("-tripsForget") { try? FileManager.default.removeItem(at: Self.file); UserDefaults.standard.removeObject(forKey: Self.waitingKey) }
        #endif
        guard !AppConfig.demo, let d = try? Data(contentsOf: Self.file), let t = try? JSONDecoder().decode([BuiltTrip].self, from: d) else { return }
        all = t
        // The first time with a version that keeps them with the account: all of them go up.
        waiting = UserDefaults.standard.stringArray(forKey: Self.waitingKey).map(Set.init) ?? Set(t.map(\.id))
    }

    // MARK: Kept with the account (TripSync.swift)

    private static let waitingKey = "trips.waiting"
    /// Changed on this phone and not with the account yet.
    var waiting: Set<String> = [] { didSet { if keeps, waiting != oldValue { UserDefaults.standard.set(Array(waiting), forKey: Self.waitingKey) } } }
    var syncing = false, again = false
    /// Not the made-up ones of a test or the demo.
    var keeps: Bool {
        #if DEBUG
        // -tripsOld: as the version before this one, which kept them on the phone alone.
        if Launch.has("-tripsMade") || Launch.has("-tripsOld") { return false }
        #endif
        return !AppConfig.demo
    }
    /// What came down from the account.
    func take(_ t: [BuiltTrip]) { all = t; save() }

    /// In place of the one it changes, when it changes one.
    func add(_ t: BuiltTrip, for old: String? = nil) {
        if let old { drop(old) }
        all.insert(t, at: 0); changed(0)
        if let old { ChatTrips.changed(old, now: t.id) }
    }
    func remove(_ id: String) { drop(id); save(); ChatTrips.changed(id); Task { await sync() } }
    func cancel(_ id: String) { guard let i = all.firstIndex(where: { $0.id == id }) else { return }; all[i].cancelled = .now; changed(i); ChatTrips.changed(id) }
    func restore(_ id: String) { guard let i = all.firstIndex(where: { $0.id == id }) else { return }; all[i].cancelled = nil; changed(i); ChatTrips.changed(id) }
    /// One place for another; nothing else moves. Not a new plan, so it isn't one of the two free changes.
    func swap(_ id: String, on day: TripDay, meal: String, for s: TripSpot) {
        guard let i = all.firstIndex(where: { $0.id == id }), let was = all[i].days.first(where: { $0.day == day })?.meals.first(where: { $0.id == meal })?.spot else { return }
        all[i].days = TripDays.swapped(all[i].days, on: day, meal: meal, for: s)
        all[i].others = (all[i].others ?? []).filter { $0.id != s.id } + [was]
        changed(i); ChatTrips.changed(id)
    }
    /// Opening hours that came after it was made. The plan is as it was, so it isn't a change.
    func learn(_ id: String, _ hours: [String: String]) {
        guard !hours.isEmpty, let i = all.firstIndex(where: { $0.id == id }) else { return }
        for d in all[i].days.indices { for m in all[i].days[d].meals.indices {
            if case .spot(var s) = all[i].days[d].meals[m].what, s.hours == nil, let h = hours[s.id] { s.hours = h; all[i].days[d].meals[m].what = .spot(s) }
        } }
        save()
    }
    private func changed(_ i: Int) {
        if keeps { all[i].changed = .now; waiting.insert(all[i].id) }
        save(); Task { await sync() }
    }
    private func drop(_ id: String) {
        all.removeAll { $0.id == id }; waiting.remove(id)
        if keeps, let who = Session.shared.user?.id { setGone(id, .now, who) }
    }
    /// Sign-out: these were the last person's. They're put aside for that account, and are there again when it signs back in.
    func reset(parkFor id: String? = nil) {
        #if DEBUG
        // A test signs in as someone new, which would clear the made-up ones.
        if Launch.has("-tripsMade") { return }
        #endif
        if let id, !all.isEmpty, !AppConfig.demo, let d = try? JSONEncoder().encode(all) {
            try? d.write(to: Self.parked(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        all = []; waiting = []; try? FileManager.default.removeItem(at: Self.file); TripPlaced.forget(); TripDiary.forget(); TripDesk.shared.reset()
    }
    /// This account is back on this phone: so are its trips, beside any made before signing in.
    func back(for id: String) {
        guard let d = try? Data(contentsOf: Self.parked(id)), let t = try? JSONDecoder().decode([BuiltTrip].self, from: d) else { return }
        let new = t.filter { p in !all.contains { $0.id == p.id } }
        // Up again too: some may never have got there. An older copy never replaces a newer one.
        all += new; waiting.formUnion(new.map(\.id))
        save(); try? FileManager.default.removeItem(at: Self.parked(id))
    }
    /// The account is gone: nothing of it is kept.
    static func discard(_ id: String) { try? FileManager.default.removeItem(at: parked(id)); forgetGone(id) }
    private static func parked(_ id: String) -> URL {
        let safe = String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init)).prefix(64)
        return .applicationSupportDirectory.appending(path: "trips-parked-\(safe).json")
    }
    private func save() {
        #if DEBUG
        if Launch.has("-tripsMade") { return }
        #endif
        guard !AppConfig.demo, let d = try? JSONEncoder().encode(all) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Where an event is, when they said so themselves: asked once, kept on this phone, gone with the person who signs out.
enum TripPlaced {
    private static let key = "trips.placed"
    static var all: [String: TripPoint] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]).compactMapValues { $0.count == 2 ? TripPoint(lat: $0[0], lng: $0[1]) : nil }
    }
    static func keep(_ id: String, _ p: TripPoint) {
        var a = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        a[id] = [p.lat, p.lng]; UserDefaults.standard.set(a, forKey: key)
    }
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
}

@MainActor
final class TripMaker: ObservableObject {
    enum Step: Equatable { case reading, pro, place, calendar, which, yours, dates, nights([TripDay]), ready, building, done }
    @Published private(set) var step = Step.reading { didSet { if step != .reading, step != .building, step != .ready { early = false } } }
    @Published private(set) var country: String?
    @Published private(set) var found: TripFound?
    /// Trips the calendar has there, when there are several.
    @Published private(set) var choices: [TripFound] = []
    /// Best cities in the country, for people whose calendar says nothing and as answers to "Where are you on Friday?".
    @Published private(set) var known: [TripCity] = []
    @Published private(set) var fromCalendar = false
    @Published private(set) var refused = false
    /// The calendar could have had the dates, with Chili Pro.
    @Published private(set) var locked = false
    /// Named, and not in this trip: another country. Where they live isn't somewhere they expect it to plan.
    var leftOut: [TripCity] { ask.others.filter { $0.zone?.identifier != home.identifier } }
    @Published private(set) var trip: BuiltTrip?
    @Published private(set) var problem: String?
    /// Votes come from the account's friends and everyone on Chili: with no account it asks for one, and goes on by itself.
    @Published private(set) var needsAccount = false
    @Published var first = Date.now
    @Published var last = Date.now
    let scene = TripSceneModel()

    private var ask = TripAsk()
    private var calendarRead = false
    /// Everything the calendar said, for a trip whose days they gave themselves: Friday's dinner is on Friday either way.
    private var read: TripCalendar.Read?
    /// What they want found. Their own visits answer first, "Is this right?" lets them change it.
    @Published var slots = Set(TripSlot.everyDay)
    /// One clock for a whole build, so planning twice never moves dinner.
    private var now: Date {
        #if DEBUG
        // -tripNow 17: as if it were five in the afternoon.
        if let h = Launch.value("-tripNow").flatMap(Double.init) { return today.at(h, home) }
        #endif
        return .now
    }
    /// The days are known without the calendar: from the sentence, or from the trip being changed.
    var saidWhen: Bool { (ask.first != nil && ask.last != nil) || carried?.last != nil }
    private var home: TimeZone { .current }
    private var today: TripDay { TripDay(.now, home) }
    private var work: Task<Void, Never>?
    private var store: Store { .shared }

    // MARK: Understanding it

    /// The trip being changed, and the places it already had when all they said was "again".
    private var old: BuiltTrip?
    private var avoid = Set<String>()
    /// A city they named while changing a trip with several: offered first when asked where they are.
    private var named: TripCity?
    private var goes = false
    /// Planned again for something new in the calendar. It isn't one of the changes that are counted.
    private var around = false
    /// The days it's for. The others stay as they are.
    private var fresh = Set<TripDay>()
    /// A trip that moves to another month, until its days are chosen.
    private var moving: BuiltTrip?
    /// The problem is the place, not the line: trying again finds the same.
    private(set) var sparse = false
    /// Everything was said, so the map starts drawing the moment the page opens, while the rest is read behind it.
    @Published private(set) var early = false

    private(set) var started = false
    /// What they asked for, kept while they sign in.
    private(set) var said: TripOrder?

    /// The same trip, said better: they put right what couldn't be read.
    func again(_ sentence: String) {
        guard var o = said else { return }
        if TripDesk.shared.draft.trimmingCharacters(in: .whitespacesAndNewlines) == o.sentence { TripDesk.shared.draft = sentence }
        o.sentence = sentence
        work?.cancel()
        country = nil; found = nil; carried = nil; known = []; calendarRead = false; datesSet = false; fromCalendar = false
        step = .reading
        start(o)
    }

    /// What the server makes of a sentence this phone wasn't sure of. Only the sentence and today's date go. Four seconds, then the phone's own reading stands.
    private nonisolated static func online(_ sentence: String, _ today: TripDay) async -> TripAsk.Said? {
        // Claude reads it there, so only with their yes from Ask. Without one, nothing leaves the phone and nothing more is asked here.
        guard await AskConsent.shared.isYes else { return nil }
        struct Body: Encodable { let sentence: String, today: String }; struct R: Decodable { let trip: TripAsk.Said? }
        return await within(4) { (try? await API.call("POST", "/ask/trip", body: Body(sentence: String(sentence.prefix(300)), today: today.description), timeout: 6) as R)?.trip }
    }
    /// The trip it changes, unless they named another country.
    private func changing(_ o: TripOrder) -> BuiltTrip? { BuiltTrips.shared.all.first { $0.id == o.changes }.flatMap { t in !ask.hasPlace || ask.country == t.country ? t : nil } }

    func start(_ o: TripOrder) {
        started = true; said = o; moving = nil
        // Before anything is read or asked.
        guard API.token != nil else { needsAccount = true; return }
        let sentence = o.sentence
        goes = o.goes; around = o.around; fresh = []
        ask = TripAsk.read(sentence, today: today)
        if let f = o.offer { ask.country = f.country; ask.first = f.first; ask.last = f.last }
        let was = changing(o)
        // Nothing in it that changes a trip: it may name a place this phone doesn't know.
        let lost = was != nil && !around && !sentence.isEmpty && !ask.says && !TripRules.isChange(sentence)
        // "Rome" is short, not unclear.
        let vague = was == nil && o.offer == nil && !ask.isClear && !(ask.hasPlace && !ask.unsure && sentence.split(separator: " ").count <= 4)
        guard lost || vague else { return begin(o, was) }
        work = Task {
            let mine = ask
            if let s = await Self.online(sentence, today) { ask = mine.with(s, today: today) }
            if Task.isCancelled { return }
            if !ask.hasPlace || ask.first == nil, let better = await SmartTripAsk.read(sentence, today: today) {
                // Apple's model on the phone only fills what's still missing.
                if !ask.hasPlace { ask.country = better.country; ask.city = better.city }
                if ask.first == nil { ask.first = better.first; ask.last = better.last }
            }
            if Task.isCancelled { return }
            // Still not a word of it understood, and it isn't "again": asked about, never planned over.
            if lost, !ask.says { ask = TripAsk(); step = .place; return }
            begin(o, changing(o))
        }
    }
    private func begin(_ o: TripOrder, _ was: BuiltTrip?) {
        slots = was?.wants.map(Set.init) ?? TripDays.usual(Self.outings(store))
        // Built without being asked: a trip has a dinner in it, unless they've said otherwise before.
        if goes, was?.wants == nil { slots.insert(.evening) }
        if around, let was { fresh = Set(TripDiary.shared.news(was).map(\.day)) }
        if let was {
            // "In February instead": the days are asked for first, then the trip moves to them.
            if ask.around != nil, ask.first == nil { moving = was; ask.country = was.country; ask.length = ask.length ?? was.first.days(to: was.last) + 1 } else { carry(was) }
        }
        country = ask.country
        if goes, leftOut.isEmpty, let c = ask.country, around || TripRules.allows(c), ask.first != nil, ask.last != nil, ask.city != nil || carried?.gaps.isEmpty == true, CalendarWatch.tripAccess != .ask {
            early = true
            scene.begin(country: c, cities: (!ask.cities.isEmpty ? ask.cities : ask.city.map { [$0] } ?? was?.cities ?? []).filter { $0.lat != nil })
        }
        work = Task { await next() }
    }
    func stop() { work?.cancel() }
    /// Changed their mind while it's being made: back to what they asked for. Nothing is kept, and no change is used up.
    func cancel() {
        guard step == .building, trip == nil else { return }
        work?.cancel(); scene.pause()
        problem = nil; needsAccount = false
        step = .ready
    }
    /// Pro came through: on with the country they asked for.
    func carryOn() async { if step == .pro { step = .reading; await next() } }

    /// What they didn't say stays as it was.
    private func carry(_ t: BuiltTrip) {
        old = t
        let long = t.first.days(to: t.last), said = ask.city != nil || ask.first != nil || ask.length != nil || ask.shift != nil || ask.grow != nil
        // Said nothing else: other places than now. And never yesterday's dinner again tonight.
        avoid = Set(t.days.filter { !(said || around) || $0.day < today }.flatMap(\.meals).compactMap { $0.spot?.id })
        let move = ask.first == nil ? ask.shift ?? 0 : 0, more = ask.grow ?? 0
        let a = max(ask.first ?? t.first.adding(move), today)
        // Moved, it's as long as it was. One already under way still ends when it did, and "five days" counts the days they've had.
        let end = ask.first != nil || (move != 0 && t.first >= today) ? a.adding(long) : t.last.adding(move)
        let b = max(a, ask.last ?? ask.length.map { (ask.first == nil && t.first < today ? t.first : a).adding($0 - 1) } ?? end.adding(more))
        // Under way, the cities keep their own days: counted from today again, Milan came back in the middle of Rome.
        let along = ask.first == nil && t.first < today ? move : t.first.days(to: a)
        ask.country = t.country; ask.first = a; ask.last = b
        // "Add a day in Florence": the days they had stay where they were, and the new ones are there.
        let extra = more > 0 && ask.city != nil && !t.cities.contains { $0.name == ask.city?.name } ? ask.city : nil
        if extra != nil { ask.city = nil }
        // "Rome instead of Milan", with both or more in it: Milan's nights are Rome's.
        let swap = t.cities.count > 1 && ask.cities.isEmpty && t.cities.contains { c in ask.instead.contains { $0.name == c.name } } ? ask.city : nil
        if swap != nil { ask.city = nil }
        guard let c = ask.city else {
            if t.cities.count == 1, extra == nil { ask.city = t.cities[0]; return }
            // The same nights in the same cities, moved along with the dates. Longer or shorter: the new nights are asked about.
            var f = TripFound(country: t.country, first: a, last: b)
            TripCalendar.place(&f, home: home)
            for d in t.days where d.day < t.last {
                let on = d.day.adding(along)
                if on >= a, on < b, let c = d.cities.last { f = TripCalendar.answer(f, [on], swap.flatMap { s in ask.instead.contains { $0.name == c.name } ? s : nil } ?? c) }
            }
            if let extra, let e = f.gaps.last { f = TripCalendar.answer(f, e, extra) }
            carried = f
            return
        }
        // One city before, one city now. With several, which nights it takes is asked.
        // Two or more named: those are the cities now, and the nights are shared out between them.
        if t.cities.count > 1, ask.cities.isEmpty { named = c; ask.city = nil }
    }
    private var carried: TripFound?

    func place(_ c: HereCity) async {
        ask.country = c.country.uppercased(); ask.cities = []; ask.city = TripCity(name: c.name, country: c.country.uppercased(), lat: c.lat, lng: c.lng)
        country = ask.country
        await next()
    }

    func useCalendar(_ yes: Bool) async {
        if yes, await CalendarWatch.shared.askForTrip() { await next() } else { calendarRead = true; refused = yes; if !yes { TripDesk.shared.noCalendar = true }; await next() }
    }
    /// They got Pro while choosing the dates: the calendar may have them, so it starts where it would have with it.
    func unlocked() async {
        guard locked, step == .dates, CalendarWatch.tripAccess != .pro else { return }
        locked = false; calendarRead = false; step = .reading
        // They've just asked for it, whatever they answered another time.
        if CalendarWatch.tripAccess == .ask { await useCalendar(true) } else { await next() }
    }
    func choose(_ t: TripFound?) async { choices = []; if let t { take(t) } else { fromCalendar = false }; await next() }
    func mine(_ yes: Bool) async {
        if yes { for i in found?.rides.indices ?? 0..<0 { found?.rides[i].maybeNotYours = false } }
        else { found = nil; fromCalendar = false }
        await next()
    }
    func setDates() async {
        let a = TripDay(first, home), b = max(a, TripDay(last, home))
        if found != nil {
            found?.last = b
            if !fromCalendar || found!.rides.isEmpty { found?.first = a }
            place()
        } else {
            ask.first = a; ask.last = b
            if let t = moving { moving = nil; carry(t) }
        }
        datesSet = true
        await next()
    }
    /// "Change it" on what was understood: the dates, then the cities again.
    func change() { fromCalendar = false; datesSet = false; ask.city = nil; ask.cities = []; ask.first = nil; if let f = found { first = date(f.first); last = date(f.last ?? f.first) }; found = nil; step = .dates }
    func answer(_ days: [TripDay], _ c: TripCity) async {
        if let f = found { found = TripCalendar.answer(f, days, c) }
        await next()
    }
    private var datesSet = false
    func date(_ d: TripDay) -> Date { d.at(12, home) }

    private func take(_ t: TripFound) { found = t; fromCalendar = true }
    private func place() { if var f = found { TripCalendar.place(&f, home: home); found = f } }

    private func next() async {
        guard let country else { step = .place; return }
        guard around || TripRules.allows(country) else { step = .pro; return }
        if known.isEmpty { known = await cities(country) }
        if !calendarRead {
            switch CalendarWatch.tripAccess {
            case .ask: if !TripDesk.shared.noCalendar { step = .calendar; return }
            case .no: refused = true
            case .pro: locked = true
            case .yes:
                let r = TripCalendar.read(await CalendarWatch.shared.tripEvents(), home: home, also: known)
                read = r
                var t = TripCalendar.trips(r, country: country, city: ask.city, now: .now, home: home)
                // They said when: only the trip around then counts.
                if let a = ask.first { t = t.filter { $0.first <= (ask.last ?? a) && ($0.last ?? $0.first.adding(30)) >= a } }
                else if let m = ask.around { t = t.filter { ($0.first.y, $0.first.m) == (m.y, m.m) || ($0.last.map { ($0.y, $0.m) == (m.y, m.m) } ?? false) } }
                if t.count > 1 { choices = t } else if let one = t.first { take(one) }
            }
            calendarRead = true
        }
        if found == nil, let f = carried { found = f }
        carried = nil
        if !choices.isEmpty { step = .which; return }
        // They said that day themselves, or tapped the trip it's for: the flight is theirs.
        if fromCalendar, let a = ask.first, let f = found { for i in f.rides.indices where abs(TripDay(f.rides[i].leaves, f.rides[i].from?.zone ?? home).days(to: a)) <= 1 || said?.offer != nil { found!.rides[i].maybeNotYours = false } }
        // The calendar has the way there, and they said when it ends.
        if fromCalendar, let f = found, f.last == nil, let b = ask.last, b >= f.first { found!.last = b; place() }
        if found?.maybeNotYours == true { step = .yours; return }
        // The calendar knew the days of the month it moves to: the trip goes along, as when the days are chosen by hand.
        if let t = moving, let f = found, let end = f.last { moving = nil; ask.first = f.first; ask.last = end; carry(t); carried = nil }
        if found == nil {
            guard let a = ask.first, let b = ask.last else {
                if !datesSet { let from = ask.first ?? ask.around ?? today.adding(1); first = date(from); last = date(from.adding((ask.length ?? 5) - 1)) }
                step = .dates; return
            }
            found = TripFound(country: country, first: a, last: b); place()
        }
        if found!.last == nil {
            let l = found!.nights.keys.max()?.adding(1) ?? found!.first.adding(3)
            first = date(found!.first); last = date(l); step = .dates; return
        }
        // "Delhi till the 14th, then Bombay till the 18th": what they said is where they are, whatever the calendar left open.
        if ask.nights.count == ask.cities.count, ask.nights.count > 1 {
            var d = ask.first ?? found!.first
            for (c, long) in zip(ask.cities, ask.nights) {
                let on = (0..<long).map { d.adding($0) }.filter { $0 >= found!.first && $0 < found!.last! }
                if !on.isEmpty { found = TripCalendar.answer(found!, on, c) }
                d = d.adding(long)
            }
        }
        // They named several and the calendar has nothing else to say: the nights are shared out in that order, the first
        // cities taking any left over.
        if ask.cities.count > 1, found!.nights.isEmpty, Set(found!.cities).isSubset(of: ask.cities) {
            let n = max(1, found!.first.days(to: found!.last!)), k = ask.cities.count
            var day = ask.nights.count == k ? n : 0
            for (i, c) in ask.cities.enumerated() where day < n {
                let long = n / k + (i < n % k ? 1 : 0)
                found = TripCalendar.answer(found!, (day..<(day + long)).map { found!.first.adding($0) }, c); day += long
            }
        }
        // They named one city and the calendar has nothing else to say: that's where they are.
        if let c = ask.city, found!.nights.isEmpty, found!.cities.isEmpty || found!.cities == [c] {
            let n = max(1, found!.first.days(to: found!.last!))
            found = TripCalendar.answer(found!, (0..<n).map { found!.first.adding($0) }, c)
        }
        // A day there and back has no nights, but it's still somewhere.
        if found!.first == found!.last, found!.cities.isEmpty { step = .nights([found!.first]); return }
        if let g = found!.gaps.first { step = .nights(g); return }
        if !fromCalendar, let read { found = TripCalendar.attach(read, to: found!, home: home) }
        found!.placed.merge(TripPlaced.all) { a, _ in a }
        // The flight says Delhi, the hotel New Delhi: one name for it, here and on the finished trip.
        func at(_ c: TripCity) -> TripCity { c.lat != nil ? c : known.first { $0 == c && $0.lat != nil } ?? c }
        for c in found!.cities where !found!.nights.values.contains(c) {
            if let twin = found!.cities.first(where: { $0 != c && found!.nights.values.contains($0) && TripCities.twins(at($0), at(c)) }) { found = found!.calling(c, twin) }
        }
        step = .ready
        // Said plainly, or answered just now: nothing to confirm. What the calendar said is shown first.
        // A city that isn't in it is said first, too.
        if goes, leftOut.isEmpty, !fromCalendar, old != nil || found!.tables.isEmpty { build() } else { early = false }
    }

    /// A night from one city to the next, or back.
    func move(after i: Int, by n: Int) { if let f = found { found = TripCalendar.move(f, after: i, by: n) } }
    /// Their answer to "Where is it?".
    func put(_ event: String, at p: TripPoint) { TripPlaced.keep(event, p); found?.placed[event] = p }

    /// The cities to offer: what the calendar already says first, then the country's best.
    var offers: [TripCity] {
        let mine = [named].compactMap { $0 } + (found?.cities ?? []).filter { $0 != named }
        return Array((mine + known.filter { !mine.contains($0) }).prefix(max(6, mine.count + 4)))
    }

    private func cities(_ country: String) async -> [TripCity] {
        struct R: Decodable { struct C: Decodable { let name: String; let country: String?; let lat: Double?; let lng: Double? }; let cities: [C] }
        let r: R? = API.token == nil ? nil : try? await API.call("GET", "/trip/cities", query: ["country": country], timeout: 8)
        let got = (r?.cities ?? []).map { TripCity(name: $0.name, country: country, lat: $0.lat, lng: $0.lng) }
        return got.isEmpty ? TripCities.all(in: country) : got
    }

    // MARK: Building it

    func build() {
        guard let t = found, let last = t.last else { return }
        problem = nil; sparse = false
        step = .building
        work?.cancel()
        needsAccount = API.token == nil
        if needsAccount { early = false; scene.pause(); return }
        work = Task { await run(t, last) }
    }

    /// Signed in from the trip's own page: on with what they said, unless this account's free trip is another country.
    func signedIn() {
        guard needsAccount, API.token != nil, let said else { return }
        needsAccount = false
        guard step == .building else { start(said); return }
        if let country, TripRules.allows(country) { build() } else { step = .pro }
    }

    private struct Guide: Decodable {
        struct Spot: Decodable { struct Vote: Decodable { let kind: String; let line: String; let source: String?; let url: String? }; struct Hint: Decodable { let lat: Double; let lng: Double }
            let name: String; let kind: String?; let place: PlaceDTO?; let hint: Hint?; let votes: [Vote]; let score: Double; let dish: String?; let starred: Bool?
            /// The server says so. Before it did, only the English line told.
            var hasStar: Bool { starred ?? votes.contains { ($0.source ?? "").contains("MICHELIN") && $0.line.range(of: "\\bstars?\\b", options: .regularExpression) != nil } } }
        struct Dish: Decodable { let dish: String; let times: Int; let loved: Int }
        let spots: [Spot]; let dishes: [Dish]?
    }

    private func run(_ asked: TripFound, _ last: TripDay) async {
        var found = asked
        // Only the cities they're in, in order, each once.
        var order: [TripCity] = []
        for d in found.nights.keys.sorted() { if let c = found.nights[d], !order.contains(c) { order.append(c) } }
        for c in found.cities where !order.contains(c) { order.append(c) }
        guard !order.isEmpty else { return }
        for i in order.indices {
            if order[i].lat == nil, let k = known.first(where: { $0 == order[i] }), k.lat != nil { order[i] = k }
            if order[i].lat == nil, let p = await Self.spot("\(order[i].name), \(Locale(identifier: "en").localizedString(forRegionCode: order[i].country) ?? order[i].country)") {
                order[i].lat = p[0]; order[i].lng = p[1]
            }
        }
        guard !Task.isCancelled else { return }
        guard order.allSatisfy({ $0.lat != nil }) else { return fail(String(localized: "Couldn't find those cities on the map. Check your connection and try again.")) }
        // The flight says Delhi, the hotel New Delhi: one city, under the name they sleep in.
        for c in order where !found.nights.values.contains(c) {
            if let twin = order.first(where: { $0 != c && found.nights.values.contains($0) && TripCities.twins($0, c) }) { found = found.calling(c, twin); order.removeAll { $0 == c } }
        }
        if early, problem == nil, scene.country == found.country { scene.meet(order) } else { scene.begin(country: found.country, cities: order) }
        early = false
        let taste = TripTaste.read(Self.history(store), country: found.country)
        let wants = TripDays.Wants(taste: taste.level, thrifty: Self.thrifty(store), slots: slots), now = TripFit.there(self.now, home: home, city: found.cities.first?.zone, lands: found.lands)
        // Where they are, only if the phone knows already: this never asks.
        let here = found.first == today ? Here.shared.last.map { TripPoint(lat: $0.latitude, lng: $0.longitude) } : nil
        var pools: [TripCity: [TripSpot]] = [:], dishes: [TripDish] = [], looked = 0, reached = false, cut = false
        ahead = [:]
        // Every city is looked up at the same time, from the start: by the time the map gets to the second, its places are here.
        // Apple Maps slows down after about fifty searches a minute, so the cities share them.
        let most = max(10, 44 / order.count)
        let jobs = order.enumerated().map { n, c in
            let days = max(1, found.nights.values.filter { $0 == c }.count + 1)
            return Task { () -> Looked in
                guard let g = await guide(c) else { return Looked(guide: nil, spots: await find([], c, need: days, most: 0, at: 1, wants: wants).spots, cut: true) }
                let f = await find(g.spots, c, need: days, most: most, at: n == 0 ? 6 : 3, wants: wants)
                // Opening hours are asked for as soon as its places are known, not when the map gets there.
                let so = TripDays.plan(found, spots: [c: f.spots], loved: (g.dishes ?? []).map(\.dish), wants: wants, now: now, home: home, here: here)
                return Looked(guide: g, spots: f.spots, cut: f.cut, hours: Task { await self.hours(so, in: c, within: 4) })
            }
        }
        var hours: [Task<[String: String], Never>] = []
        defer { jobs.forEach { $0.cancel() }; hours.forEach { $0.cancel() } }
        for (n, c) in order.enumerated() {
            guard !Task.isCancelled else { return }
            if n == 0 { scene.go(to: c) } else { await scene.fly(to: c) }
            for s in ahead[c] ?? [] where !Task.isCancelled {
                scene.drop(s, city: c)
                if !scene.still { try? await Task.sleep(for: .milliseconds(25)) }
            }
            let got = await withTaskCancellationHandler { await jobs[n].value } onCancel: { jobs.forEach { $0.cancel() } }
            guard !Task.isCancelled else { return }
            reached = reached || got.guide != nil
            // The line went before this city had enough: its days would be empty.
            cut = cut || (got.guide == nil ? got.spots.isEmpty : got.cut)
            for d in got.guide?.dishes ?? [] where !dishes.contains(where: { $0.dish == d.dish }) { dishes.append(TripDish(dish: d.dish, times: d.times, loved: d.loved)) }
            looked += got.spots.count
            pools[c] = fresh.isEmpty ? got.spots : TripDays.without(got.spots, fresh, old?.days ?? [])
            let so = TripDays.plan(found, spots: pools, loved: dishes.map(\.dish), wants: wants, now: now, home: home, here: here)
            if let h = got.hours { hours.append(h) }
            await scene.settle(c, chosen: so.flatMap(\.meals).compactMap { m in m.city == c ? m.spot : nil })
        }
        guard !Task.isCancelled else { return }
        // No answer for a city: only their own hit list to go on, so it would be a trip of empty days.
        guard reached, !cut else { return fail(String(localized: "No connection. Nothing was lost, so try again when you're back online.")) }
        var days = TripDays.plan(found, spots: pools, loved: dishes.map(\.dish), wants: wants, now: now, home: home, here: here)
        scene.wrapUp()
        // Shut at the time it's planned for, where OpenStreetMap knows: that meal is chosen again.
        var open: [String: String] = [:]
        // A second and a half more for hours that are slow to come: then the trip is there without them.
        if let h = await Self.within(1.5, { [hours] in var all: [String: String] = [:]; for h in hours { all.merge(await h.value) { a, _ in a } }; return all }) { open = h }
        // One place a round is found shut, and early in the evening many cafés are: three in a row left no coffee before a
        // booked dinner, with a fourth open round the corner.
        for i in 0..<6 {
            // By place, the days of the week it isn't open when they'd be there.
            var wrong: [String: Set<Int>] = [:]
            for d in days { for m in d.meals { if let s = m.spot, let h = open[s.id], Self.shut(h, d.day, m) { wrong[s.id, default: []].insert(d.day.weekday) } } }
            guard !wrong.isEmpty, !Task.isCancelled else { break }
            for (c, s) in pools { pools[c] = s.map { x in var x = x; x.closed.formUnion(wrong[x.id] ?? []); return x } }
            let again = TripDays.plan(found, spots: pools, loved: dishes.map(\.dish), wants: wants, now: now, home: home, here: here)
            if again == days { break }
            days = again
            if i < 5 { for c in order { open.merge(await self.hours(days, in: c, within: 1, but: Set(open.keys))) { a, _ in a } } }
        }
        // Still shut at that time after all that, and nothing else to put there: left out. Known hours are never ignored.
        for i in days.indices { let day = days[i].day; days[i].meals.removeAll { m in m.spot.flatMap { s in open[s.id].map { Self.shut($0, day, m) } } ?? false } }
        guard !Task.isCancelled else { return }
        // One dinner in four days isn't a trip: it says so, and they choose somewhere else or fewer days.
        guard days.reduce(0, { $0 + $1.meals.count }) * 3 >= days.count, days.contains(where: { !$0.meals.isEmpty }) else {
            sparse = true
            return fail(String(localized: "There aren't enough recommended places there yet."))
        }
        for i in days.indices { for k in days[i].meals.indices { if case .spot(var s) = days[i].meals[k].what { s.hours = open[s.id]; days[i].meals[k].what = .spot(s) } } }
        if !fresh.isEmpty, let o = old { days = TripDays.only(days, fresh, else: o.days) }
        var t = BuiltTrip(country: found.country, first: found.first, last: last, cities: order, days: days, dishes: dishes, looked: looked)
        t.wants = slots.sorted(); t.others = TripDays.spare(pools, days)
        // Planned again while they're there: the days they've had stay as they were.
        if let o = old, o.first < today, found.first == today {
            let had = o.days.filter { $0.day < today }
            t.first = o.first; t.made = o.made; t.again = today; t.days = had + t.days
            for c in had.flatMap(\.cities).reversed() where !t.cities.contains(c) { t.cities.insert(c, at: 0) }
        }
        // Free, there's one trip, and this is it now.
        let was = old ?? (Pro.shared.works ? nil : BuiltTrips.shared.all.first { $0.country == t.country && $0.last >= today })
        // Only a new plan counts: not one that failed, was left halfway or came back the same.
        t.redone = around ? was?.redone : TripRules.made(t.country, new: was.map { !TripDays.same($0.days, t.days) } ?? true) ?? was?.redone
        if Pro.shared.notSold || was?.whole == true { t.whole = true }
        BuiltTrips.shared.add(t, for: was?.id)
        Self.keepSeen()
        trip = t
        if let said { TripDesk.shared.made(said) }
        TripDiary.shared.find()
        step = .done
    }
    private func fail(_ s: String) { scene.pause(); problem = s }
    /// What a city came back with. `cut`: the line went, so there may be more than this.
    private struct Looked { let guide: Guide?; let spots: [TripSpot]; let cut: Bool; var hours: Task<[String: String], Never>? }
    /// Places already found in a city the map hasn't come to yet.
    private var ahead: [TripCity: [TripSpot]] = [:]

    private func guide(_ c: TripCity) async -> Guide? {
        guard API.token != nil else { return nil }
        #if DEBUG
        if Launch.once("-tripOffline") { return nil }
        #endif
        // Two goes: a train tunnel shouldn't end a trip.
        for i in 0..<2 {
            if let g: Guide = try? await API.call("GET", "/trip/guide", query: ["city": c.name, "country": c.country, "lat": String(format: "%.4f", c.lat ?? 0), "lng": String(format: "%.4f", c.lng ?? 0)], timeout: 25) { return g }
            if i == 0 { try? await Task.sleep(for: .seconds(1.5)) }
            if Task.isCancelled { return nil }
        }
        return nil
    }

    /// Names to places on Apple Maps, best first, `width` at a time and at most `most` searches. One that isn't found is
    /// dropped, so nothing shown is a guess.
    private func find(_ spots: [Guide.Spot], _ c: TripCity, need days: Int, most: Int, at width: Int, wants: TripDays.Wants) async -> (spots: [TripSpot], cut: Bool) {
        let centre = CLLocationCoordinate2D(latitude: c.lat ?? 0, longitude: c.lng ?? 0)
        func near(_ p: Place) -> Bool { p.lat != 0 && TripCalendar.km(p.lat, p.lng, centre.latitude, centre.longitude) < 25 }
        let hits = store.wantToGo.filter(near)
        let mine = Dictionary(grouping: store.visits.filter { near($0.place) }, by: \.place.id).mapValues { ($0[0].place, $0.map(\.rating.rawValue).max() ?? 0) }
        func same(_ a: Place, _ b: Place) -> Bool { a.id == b.id || (PlaceSearch.sameName(a.name, b.name) && TripCalendar.km(a.lat, a.lng, b.lat, b.lng) < 0.25) }
        var out: [TripSpot] = []
        func add(_ p: Place, kind: String, votes: [TripSpot.Vote], score: Double, dish: String?, starred: Bool = false) {
            // What they eat, weighed as the picks do: a steakhouse isn't offered to a vegan.
            guard !out.contains(where: { $0.id == p.id }), near(p), !Dietary.shared.clashes(p) else { return }
            var s = TripSpot(id: p.id, name: p.name, kind: kind, lat: p.lat, lng: p.lng, votes: votes, score: score + Double(Dietary.shared.fit(p)), dish: dish)
            s.onHitList = hits.contains { same($0, p) }
            s.verdict = mine.values.first { same($0.0, p) }?.1
            s.pricey = p.price.count >= 3 || starred
            s.photo = photo(p)
            // Planned again with nothing else said: somewhere else, where there is somewhere else.
            if avoid.contains(p.id) { s.score -= 8 }
            out.append(s)
        }
        for h in hits { add(h, kind: h.experience.rawValue, votes: [.init(kind: "list", line: String(localized: "On your hit list"))], score: 6, dish: nil) }
        for (p, v) in mine.values where v >= 4 { add(p, kind: p.experience.rawValue, votes: [.init(kind: "you", line: v >= 5 ? String(localized: "You're obsessed with it") : String(localized: "You'd go back"))], score: 6, dish: nil) }
        // Enough of each kind to choose from, and no more searches than that.
        let meals = wants.slots.intersection([.lunch, .evening]).count, coffee = wants.slots.contains(.morning)
        // Something of their own to be close to: more cafés to choose from. Where it is never goes into a search.
        let busy = found?.fixed.contains { $0.at != nil && ($0.table || TripFit.long($0) || $0.days != nil && !$0.stay) } ?? false
        let want = ["restaurant": days * meals + 3, "coffee": coffee ? days + 2 + (busy ? 4 : 0) : 1, "bar": wants.slots.contains(.late) ? days + 2 : max(2, days / 2)]
        var asked: [String: Int] = [:], stars = 0
        // In the server's own order, which already weighs friends, guides and the crowd. A few starred tables are plenty.
        let todo = Array(spots.filter { s in
            if s.dish == nil, s.hasStar { stars += 1; return stars <= days + 1 }
            let k = s.kind ?? "restaurant"; asked[k, default: 0] += 1
            return s.dish != nil || asked[k]! <= (want[k] ?? 4)
        }.prefix(most))
        let place = Dictionary(spots.enumerated().map { ($1.name, 10 * (1 - Double($0) / Double(max(1, spots.count)))) }, uniquingKeysWith: max)
        var got: [Int: Place] = [:], shown = Set<String>()
        let own = out
        // Their own places, then the found ones in the server's order, whichever order they came in: the same places always
        // make the same plan. A new one is shown the moment it's here.
        func sort() {
            out = own
            for i in got.keys.sorted() {
                let p = got[i]!, s = todo[i], votes = s.votes.map { TripSpot.Vote(kind: $0.kind, line: $0.line, source: $0.source, url: $0.url) }
                if let j = out.firstIndex(where: { $0.id == p.id || PlaceSearch.sameName($0.name, p.name) || TripDays.twins($0.name, $0.lat, $0.lng, p.name, p.lat, p.lng) }) { out[j].votes = votes + out[j].votes; out[j].score = max(out[j].score, place[s.name] ?? 0); out[j].dish = out[j].dish ?? s.dish }
                else { add(p, kind: s.kind ?? p.experience.rawValue, votes: votes, score: place[s.name] ?? 0, dish: s.dish, starred: s.hasStar) }
            }
            // One they'd never go back to isn't counted as a candidate or shown.
            for s in out where (s.verdict ?? 5) > 2 && shown.insert(s.id).inserted { ahead[c, default: []].append(s); scene.drop(s, city: c) }
        }
        sort()
        let began = Date.now
        var missed = 0
        func have(_ kind: String) -> Int { out.count { $0.kind == kind } }
        await withTaskGroup(of: (Int, Found).self) { g in
            var next = 0
            func ask() {
                guard next < todo.count else { return }
                let i = next, s = todo[i], town = c.name; next += 1
                let given = s.place?.place, at = s.hint.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                g.addTask { if let given, given.lat != 0 { return (i, .here(given)) }; return (i, await Self.look(s.name, town, centre, at)) }
            }
            // Looked at every half second too: when Apple Maps asks for a pause no answer comes in to look at it.
            func tick() { g.addTask { try? await Task.sleep(for: .seconds(0.5)); return (-1, .nowhere) } }
            tick()
            for _ in 0..<width { ask() }
            var open = min(width, todo.count)
            while open > 0, let (i, f) = await g.next() {
                if Task.isCancelled { break }
                if i >= 0 { open -= 1 }
                switch f {
                case .here(let p): got[i] = p; sort()
                case .nowhere: break
                case .cut: missed += 1
                }
                // Once there's enough to choose from, the trip goes on with that. On a slow line it waits longer for enough.
                let spent = Date.now.timeIntervalSince(began)
                let paused = Self.quietUntil > .now
                if spent > 25 || (spent > 10 && out.count >= days * 2) || (spent > 5 && paused && out.count >= days * 3) || (spent > 4 && have("restaurant") > days * meals && (!coffee || have("coffee") >= days) && (!wants.slots.contains(.late) || have("bar") >= days)) { break }
                if i < 0 { tick() } else if next < todo.count { ask(); open += 1 }
            }
            g.cancelAll()
        }
        // Most of them unanswered and too few to fill the days: the line went.
        return (out, missed > got.count && out.count < days * 2)
    }

    /// `cut`: no answer at all, so asking again may well find it.
    enum Found: Sendable { case here(Place), nowhere, cut }
    /// What was found, for as long as the app is open: trying again or changing the trip doesn't ask for it twice.
    /// And for a week after that, so the next trip there doesn't run into Apple's limit.
    private static var seen: [String: Place] = forgets ? [:] : (try? Data(contentsOf: seenFile)).flatMap { try? JSONDecoder().decode(Seen.self, from: $0) }.flatMap { $0.since > .now.addingTimeInterval(-7 * 86_400) ? $0.places : nil } ?? [:]
    /// The tests that cut or slow the line need it to be asked.
    private static var forgets: Bool {
        #if DEBUG
        Launch.has("-tripCut") || Launch.has("-tripSlow")
        #else
        false
        #endif
    }
    private struct Seen: Codable { let since: Date; let places: [String: Place] }
    private static var seenFile: URL { URL.cachesDirectory.appending(path: "trip-places.json") }
    private static var seenSince = (try? Data(contentsOf: seenFile)).flatMap { try? JSONDecoder().decode(Seen.self, from: $0).since }.flatMap { $0 > .now.addingTimeInterval(-7 * 86_400) ? $0 : nil } ?? .now
    private static func keepSeen() {
        guard !seen.isEmpty else { return }
        let all = Seen(since: seenSince, places: seen), to = seenFile
        Task.detached(priority: .utility) { try? JSONEncoder().encode(all).write(to: to, options: .atomic) }
    }
    /// Apple Maps asked for a pause: every search waits for it, instead of each running into it.
    private static var quietUntil = Date.distantPast
    private nonisolated static func look(_ name: String, _ city: String, _ centre: CLLocationCoordinate2D, _ hint: CLLocationCoordinate2D?) async -> Found {
        let key = "\(name)|\(city)|\(Int(centre.latitude * 10))|\(Int(centre.longitude * 10))"
        if let p = await seen[key] { return .here(p) }
        for i in 0..<3 {
            let wait = await quietUntil.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return .cut }
            switch await within(6, { await search(name, city, centre, hint) }) {
            case .found(let p)?: await MainActor.run { seen[key] = p }; return .here(p)
            case .nowhere?: return .nowhere
            case .slowDown?: await MainActor.run { quietUntil = max(quietUntil, .now.addingTimeInterval(2 + 2 * Double(i))) }
            case .noAnswer?, nil: return .cut
            }
        }
        return .cut
    }
    /// One place by its name, for Ask.
    nonisolated static func lookup(_ name: String, _ city: String, _ centre: CLLocationCoordinate2D, _ hint: CLLocationCoordinate2D?) async -> Place? {
        if case .here(let p) = await look(name, city, centre, hint) { return p }
        return nil
    }
    /// Where a town is, latitude first. Fifteen seconds, then it counts as not found.
    private nonisolated static func spot(_ town: String) async -> [Double]? {
        await within(15) { await AskTalk.town(town)?.location.map { [$0.coordinate.latitude, $0.coordinate.longitude] } }
    }
    /// The answer, or nil once the time is up. A task group waits for all its work, also for work that doesn't stop when it's
    /// told to, so its limit isn't one: here the slow answer is left behind.
    nonisolated static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        let (answers, first) = AsyncStream.makeStream(of: T?.self)
        let asked = Task { first.yield(await work()); first.finish() }
        let clock = Task { try? await Task.sleep(for: .seconds(seconds)); first.finish() }
        defer { asked.cancel(); clock.cancel() }
        for await a in answers { return a }
        return nil
    }
    #if DEBUG
    private static var asked = 0
    #endif
    private enum Answer: Sendable { case found(Place), nowhere, slowDown, noAnswer }
    private nonisolated static func search(_ name: String, _ city: String, _ centre: CLLocationCoordinate2D, _ hint: CLLocationCoordinate2D?) async -> Answer {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = name
        r.resultTypes = .pointOfInterest
        r.region = MKCoordinateRegion(center: hint ?? centre, latitudinalMeters: hint == nil ? 30_000 : 1_500, longitudinalMeters: hint == nil ? 30_000 : 1_500)
        #if DEBUG
        // -tripSlow: every answer takes three seconds.
        if Launch.has("-tripSlow") { try? await Task.sleep(for: .seconds(3)) }
        // -tripCut: the signal goes after four searches, and is back a while later.
        if Launch.has("-tripCut") { let n = await MainActor.run { asked += 1; return asked }; if n > 4, n <= 40 { return .noAnswer } }
        #endif
        do {
            let items = try await MKLocalSearch(request: r).start().mapItems
            // The same name, or a near one standing right where the server says it is.
            let hit = ListedName.pick(items, name: name, city: city, near: hint ?? centre) ?? hint.flatMap { h in items.prefix(5).first { m in
                guard let n = m.name, let at = m.placemark.location, at.distance(from: CLLocation(latitude: h.latitude, longitude: h.longitude)) < 150 else { return false }
                return max(HistoryImport.similarity(name, n), HistoryImport.similarity(n, name)) >= 0.6
            } }
            guard let hit else { return .nowhere }
            return .found(await MainActor.run { Place(item: hit) })
        } catch let e as MKError where e.code == .loadingThrottled { return .slowDown }
        catch let e as MKError where e.code == .placemarkNotFound { return .nowhere }
        catch { return .noAnswer }
    }

    /// Yours, off this phone. Friends' photos and the rest come with the design pass; until then a spot wears its kind.
    private func photo(_ p: Place) -> String? { store.visits.filter { $0.place.id == p.id }.flatMap(\.photoFiles).first }

    /// The hours of each planned place in a city, where they're known. `most` seconds: a trip doesn't wait on this.
    private func hours(_ days: [TripDayPlan], in city: TripCity, within most: Double, but known: Set<String> = []) async -> [String: String] {
        let on = days.flatMap(\.meals).filter { $0.city == city }.compactMap(\.spot).filter { !known.contains($0.id) }
        return await Self.hours(on, in: city, within: most)
    }
    static func hours(_ spots: [TripSpot], in city: TripCity, within most: Double) async -> [String: String] {
        guard !spots.isEmpty else { return [:] }
        return await withTaskGroup(of: (String, String)?.self) { g in
            for s in spots {
                g.addTask {
                    let p = Place(id: s.id, name: s.name, experience: Experience(rawValue: s.kind) ?? .restaurant, cuisine: "", area: "", lat: s.lat, lng: s.lng, city: city.name, country: city.country)
                    guard let raw = await Self.within(most, { await PlaceInfoStore.shared.info(for: p)?.hours }), OpeningHours(raw) != nil else { return nil }
                    return (s.id, raw)
                }
            }
            var out: [String: String] = [:]
            for await x in g { if let x { out[x.0] = x.1 } }
            return out
        }
    }
    /// Not open when they'd be there, or about to close.
    static func shut(_ raw: String, _ d: TripDay, _ m: TripMeal) -> Bool {
        guard let h = OpeningHours(raw), !h.everyDay24 else { return false }
        // OpeningHours counts from Monday, the calendar from Sunday.
        let i = (d.weekday + 5) % 7
        guard let at = m.at else { return h.week[i].isEmpty }
        let x = Int(at.timeIntervalSince(d.at(0, m.city.zone ?? .current)) / 60)
        return !h.week[i].contains { $0.lowerBound <= x && $0.upperBound >= x + 30 } && !h.week[(i + 6) % 7].contains { $0.upperBound >= x + 1440 + 30 }
    }

    // MARK: What they already know

    static func history(_ store: Store) -> [TripTaste.Had] {
        store.visits.map { v in
            let items = OrderItem.decode(v.answers["dishes"]) ?? OrderItem.legacy(v.answers["order"])
            let stars = items.filter(\.star)
            return .init(key: v.place.id, name: v.place.name, cuisine: v.place.cuisine, city: v.place.city, verdict: v.rating.rawValue, loved: v.rating.rawValue >= 4 ? (stars.isEmpty ? items : stars).map(\.name) : [])
        }
    }
    /// What each visit was: coffee, a lunch, a dinner or a drink. Restaurants say which meal.
    static func outings(_ store: Store) -> [TripSlot] {
        store.visits.map { v in
            switch v.place.experience {
            case .coffee: return .morning
            case .bar: return .late
            case .restaurant: return (v.place.experience.moments.firstIndex(of: v.moment) ?? 4) < 4 ? .lunch : .evening
            }
        }
    }
    private static func thrifty(_ store: Store) -> Bool {
        let p = store.visits.map(\.place.price.count).filter { $0 > 0 }.sorted()
        return p.count >= 8 && p[p.count / 2] <= 1
    }
}

extension TripCities {
    /// The same city under two names: one name holds the other, and they're in the same place.
    static func twins(_ a: TripCity, _ b: TripCity) -> Bool {
        guard a.country == b.country, let x = a.lat, let y = a.lng, let u = b.lat, let v = b.lng, TripCalendar.km(x, y, u, v) < 25 else { return false }
        let p = Set(fold(a.name).split(separator: " ")), q = Set(fold(b.name).split(separator: " "))
        return p.isSubset(of: q) || q.isSubset(of: p)
    }
}
extension TripFound {
    /// The same trip, with one city under another's name.
    func calling(_ old: TripCity, _ new: TripCity) -> TripFound {
        func f(_ c: TripCity) -> TripCity { c == old ? new : c }
        var t = self
        t.nights = nights.mapValues(f); t.cities = cities.map(f).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        for i in rides.indices { t.rides[i].to = f(rides[i].to); t.rides[i].from = rides[i].from.map(f) }
        for i in stays.indices { t.stays[i].city = stays[i].city.map(f) }
        for i in tables.indices { t.tables[i].city = tables[i].city.map(f) }
        return t
    }
}

/// Apple's model on the phone, for a sentence plain reading couldn't place: "a week eating round Puglia after Easter".
enum SmartTripAsk {
    static func read(_ s: String, today: TripDay) async -> TripAsk? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability else { return nil }
        guard let o = try? await LanguageModelSession(instructions: "You read one sentence about a trip and copy out what it says. Leave anything it doesn't say empty. Never guess.")
            .respond(to: s, generating: Said.self).content else { return nil }
        // It only points at the words: the same plain reading decides what they mean.
        var a = TripAsk.read(o.place, today: today)
        let w = TripAsk.read(o.when, today: today)
        a.first = w.first; a.last = w.last; a.length = w.length
        return a
        #else
        return nil
        #endif
    }
    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    @Generable struct Said {
        @Guide(description: "The city and country they're going to, in English, like Bari, Italy. Empty if none is named.") var place: String
        @Guide(description: "When, in the sentence's own words. Empty if it doesn't say.") var when: String
    }
    #endif
}

#if DEBUG
/// Made-up calendars for the simulator: -tripAccess yes -tripCalendar gap.
enum TripMadeUp {
    static func events(_ which: String) -> [TripEvent] {
        let home = TimeZone.current, rome = TimeZone(identifier: "Europe/Rome")!, d0 = TripDay(.now, home).adding(5)
        func e(_ t: String, _ a: Date, _ b: Date, _ at: String = "", shared: Bool = false) -> TripEvent { TripEvent(id: t, title: t, location: at, start: a, end: b, shared: shared) }
        func hotel(_ t: String, _ a: Int, _ b: Int, _ at: String) -> TripEvent { TripEvent(id: t, title: t, location: at, start: d0.adding(a).at(0, home), end: d0.adding(b).at(23.9, home), allDay: true) }
        let out = e("EK 91 DXB-MXP", d0.at(12.7, rome).addingTimeInterval(-6.5 * 3600), d0.at(12.7, rome))
        let romeHome = e("EK 98 FCO-DXB", d0.adding(6).at(20.5, rome), d0.adding(6).at(20.5, rome).addingTimeInterval(5.5 * 3600))
        let milan = hotel("Hotel Spadari", 0, 3, "Via Spadari 11, Milano"), romeStay = hotel("Airbnb Trastevere", 3, 6, "Via della Scala, Roma")
        switch which {
        case "gap": return [out, milan, romeHome]
        case "full": return [out, milan, romeStay, romeHome]
        case "booked": return [out, milan, romeStay, romeHome, e("Dinner at Trattoria Trippa", d0.adding(1).at(20, rome), d0.adding(1).at(22, rome)), e("Board call", d0.adding(2).at(12, rome), d0.adding(2).at(15, rome))]
        // No flight: a dinner and a conference with a place on the map, and a dinner that doesn't say where.
        case "fits":
            func at(_ x: TripEvent, _ la: Double, _ lo: Double) -> TripEvent { var x = x; x.lat = la; x.lng = lo; return x }
            return [e("Dinner with Ana", d0.at(20, rome), d0.at(22, rome)), at(e("Board dinner", d0.adding(1).at(20, rome), d0.adding(1).at(22, rome)), 45.4675, 9.1905), at(e("Design summit", d0.adding(2).at(9, rome), d0.adding(2).at(17, rome)), 45.4800, 9.2050)]
        // A dinner in the middle of the trip that -tripsMade one has already.
        case "during":
            var x = e("Board dinner", d0.adding(5).at(20, rome), d0.adding(5).at(22, rome)); x.lat = 45.4675; x.lng = 9.1905
            return [x]
        case "oneway": return [out]
        // An invitation from the airline, as Boss's was.
        case "invite":
            let india = TimeZone(identifier: "Asia/Kolkata")!, a = d0.at(11, india)
            return [e("IndiGo flight from Dubai to Delhi", a, a.addingTimeInterval(3.25 * 3600), shared: true)]
        case "india":
            let delhi = TimeZone(identifier: "Asia/Kolkata")!
            return [e("EK 510 DXB-DEL", d0.at(9, delhi).addingTimeInterval(-3.5 * 3600), d0.at(9, delhi)), hotel("The Imperial", 0, 3, "Janpath, New Delhi"), hotel("Taj Mahal Palace", 3, 6, "Apollo Bunder, Mumbai"),
                    e("EK 501 BOM-DXB", d0.adding(6).at(20, delhi), d0.adding(6).at(23.5, delhi))]
        case "two": return [out, e("EK 92 MXP-DXB", d0.adding(3).at(15, rome), d0.adding(3).at(21, rome)), e("EK 97 DXB-FCO", d0.adding(40).at(8, rome), d0.adding(40).at(13, rome)), e("EK 98 FCO-DXB", d0.adding(44).at(15, rome), d0.adding(44).at(21, rome))]
        // Milan and back, in another month than a trip nine days from now.
        case "later": return [e("EK 91 DXB-MXP", d0.adding(40).at(6, rome), d0.adding(40).at(12.7, rome)), e("EK 92 MXP-DXB", d0.adding(43).at(15, rome), d0.adding(43).at(21, rome))]
        case "theirs": return [e("EK 91 DXB-MXP", d0.at(6, rome), d0.at(12.7, rome), shared: true), e("EK 92 MXP-DXB", d0.adding(4).at(15, rome), d0.adding(4).at(21, rome), shared: true)]
        default: return []
        }
    }

    /// Trips for the simulator: -tripsMade many | one | now | done | cancelled. Real places, made-up plans.
    static func trips(_ which: String) -> [BuiltTrip] {
        let today = TripDay(.now, .current)
        typealias P = (n: String, k: String, la: Double, lo: Double)
        let towns: [String: (c: String, la: Double, lo: Double, p: [P])] = [
            "Milan": ("IT", 45.4642, 9.19, [("Pavé", "coffee", 45.4801, 9.205), ("Trattoria Trippa", "restaurant", 45.4522, 9.2036), ("Bar Basso", "bar", 45.479, 9.2217), ("Orsonero Coffee", "coffee", 45.479, 9.2046), ("Ratanà", "restaurant", 45.4853, 9.1926)]),
            "Rome": ("IT", 41.9028, 12.4964, [("Faro", "coffee", 41.9092, 12.4977), ("Roscioli", "restaurant", 41.8941, 12.474), ("Armando al Pantheon", "restaurant", 41.8991, 12.4763), ("Sant'Eustachio Il Caffè", "coffee", 41.8983, 12.4754)]),
            "Tokyo": ("JP", 35.6812, 139.7671, [("Fuglen Tokyo", "coffee", 35.6687, 139.6927), ("Butagumi", "restaurant", 35.6606, 139.7243), ("Bar Benfiddich", "bar", 35.6927, 139.6957)]),
            "Paris": ("FR", 48.8566, 2.3522, [("Boot Café", "coffee", 48.8619, 2.3653), ("Septime", "restaurant", 48.8536, 2.3807)]),
            "Lisbon": ("PT", 38.7223, -9.1393, [("Fábrica Coffee Roasters", "coffee", 38.7157, -9.1431), ("Taberna da Rua das Flores", "restaurant", 38.7107, -9.1428)]),
            "Barcelona": ("ES", 41.3874, 2.1686, [("Nomad Coffee Lab", "coffee", 41.3869, 2.1757), ("Bar Cañete", "restaurant", 41.3797, 2.1733)]),
            "London": ("GB", 51.5074, -0.1278, [("Monmouth Coffee", "coffee", 51.5144, -0.1268), ("St. John", "restaurant", 51.5204, -0.1013)]),
            "Seoul": ("KR", 37.5665, 126.978, [("Fritz Coffee Company", "coffee", 37.5412, 126.9498), ("Mingles", "restaurant", 37.5252, 127.044)]),
            "Bangkok": ("TH", 13.7563, 100.5018, [("Roots", "coffee", 13.7246, 100.5847), ("Raan Jay Fai", "restaurant", 13.7526, 100.5048)]),
            "Istanbul": ("TR", 41.0082, 28.9784, [("Petra Roasting", "coffee", 41.0633, 28.9928), ("Çiya Sofrası", "restaurant", 40.9903, 29.0247)]),
            "Mexico City": ("MX", 19.4326, -99.1332, [("Quentin Café", "coffee", 19.4146, -99.1717), ("Contramar", "restaurant", 19.4197, -99.1671)]),
        ]
        func trip(_ names: [String], _ start: Int, _ n: Int, off: Bool = false) -> BuiltTrip {
            let cities = names.map { TripCity(name: $0, country: towns[$0]!.c, lat: towns[$0]!.la, lng: towns[$0]!.lo) }
            let days = (0..<n).map { i -> TripDayPlan in
                let c = cities[min(cities.count - 1, i * cities.count / n)], p = towns[c.name]!.p
                let some = (0..<min(3, p.count)).map { p[(i * 3 + $0) % p.count] }
                var used = Set<TripSlot>()
                let meals = some.compactMap { x -> TripMeal? in
                    let s: TripSlot = x.k == "coffee" ? .morning : x.k == "bar" || used.contains(.lunch) ? .evening : .lunch
                    guard used.insert(s).inserted else { return nil }
                    return TripMeal(slot: s, what: .spot(TripSpot(id: "made-" + x.n, name: x.n, kind: x.k, lat: x.la, lng: x.lo, votes: [.init(kind: "list", line: "On the city's best lists")])), city: c)
                }.sorted { $0.slot < $1.slot }
                return TripDayPlan(day: today.adding(start + i), cities: [c], meals: meals)
            }
            // Two more that aren't in it, so a place can be swapped.
            let c = cities[0], spare = [("Swapped Coffee", "coffee"), ("Swapped Kitchen", "restaurant"), ("Swapped Bar", "bar")].map { TripSpot(id: "made-" + $0.0, name: $0.0, kind: $0.1, lat: c.lat! + 0.002, lng: c.lng! + 0.002, votes: [.init(kind: "list", line: "On the city's best lists")]) }
            return BuiltTrip(country: cities[0].country, first: today.adding(start), last: today.adding(start + n - 1), cities: cities, days: days, made: Date.now.addingTimeInterval(-86_400 * Double(max(3, 20 - start))), cancelled: off ? .now : nil, others: spare)
        }
        switch which {
        case "now": return [trip(["Milan"], -1, 5)]
        case "one": return [trip(["Milan"], 9, 4)]
        case "done": return [trip(["Rome"], -22, 4)]
        case "cancelled": return [trip(["Milan"], 9, 4, off: true)]
        default:
            return [trip(["Milan", "Rome"], 9, 6), trip(["Paris"], 31, 3), trip(["Tokyo"], 52, 6), trip(["Lisbon"], 76, 4), trip(["Barcelona"], 98, 3), trip(["London"], 120, 4), trip(["Seoul"], 143, 5),
                    trip(["Bangkok"], 171, 4), trip(["Istanbul"], 196, 3), trip(["Mexico City"], 224, 5),
                    trip(["Rome"], -22, 4), trip(["London"], -64, 3), trip(["Paris"], -120, 3), trip(["Lisbon"], -190, 4),
                    trip(["Barcelona"], 18, 3, off: true), trip(["Tokyo"], -80, 5, off: true)]
        }
    }
}
#endif
#endif
