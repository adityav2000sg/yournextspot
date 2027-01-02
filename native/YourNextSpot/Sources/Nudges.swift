import CoreLocation
import EventKit
import Foundation
import UserNotifications

// MARK: - What Chili has sent, whether it helped, and the facts behind each line
//
// The words are in Say.swift, the limits in NudgeRules.swift. This keeps the list on the phone and counts, on the
// server, only the kind of note and what came of it: never who, which place or where.

@MainActor
enum NudgeBook {
    private static let key = "nudge-book"
    enum Did: String { case sent, opened, logged, off }
    private struct Body: Encodable { let kind: String, did: String }

    private(set) static var notes: [NudgeNote] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([NudgeNote].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(Array(newValue.sorted { $0.at < $1.at }.suffix(80))), forKey: key) }
    }

    /// Left on, not resting after being left alone, and inside one a week for Chili's own ideas.
    static func may(_ k: NotifyKind, at date: Date = .now, skip: String? = nil) -> Bool {
        Notify.enabled(k) && !NudgeRules.resting(notes, k.rawValue, at: .now) && NudgeRules.room(notes, k.rawValue, at: date, skip: skip)
    }

    static func add(_ id: String, _ k: NotifyKind, place: String? = nil, at date: Date = .now) {
        let now = Date.now, crowded = NudgeRules.crowded(notes, k.rawValue, at: date, by: id, now: now)
        notes = NudgeRules.adding(NudgeNote(id: id, kind: k.rawValue, place: place, at: date), to: notes, now: now)
        takeBack(crowded)
    }

    /// Taken back before it arrived.
    static func remove(_ id: String) {
        let all = notes, left = all.filter { $0.id != id || $0.at <= .now }
        if left.count != all.count { notes = left }
    }

    /// Switched off: what was already planned doesn't come either.
    static func off(_ k: NotifyKind) {
        count(k.rawValue, .off)
        takeBack(notes.filter { $0.kind == k.rawValue && $0.at > .now })
    }

    private static func takeBack(_ planned: [NudgeNote]) {
        guard !planned.isEmpty else { return }
        AlertLine.remove(planned.map(\.id))
        let ids = Set(planned.map(\.id))
        notes = notes.filter { !ids.contains($0.id) || $0.at <= .now }
        #if !APPCLIP
        // Or it would count as one that came and was left alone.
        if ids.contains(ShareNote.id) { ShareNote.giveWay() }
        #endif
    }

    static func opened(_ id: String) {
        var all = notes
        guard let i = all.lastIndex(where: { $0.id == id && $0.at <= .now.addingTimeInterval(60) }), !all[i].opened else { return }
        all[i].opened = true
        notes = all
        count(all[i].kind, .opened)
    }

    static func logged(_ p: Place) {
        let r = NudgeRules.log(notes, place: p.id, at: .now)
        notes = r.notes
        r.worked.forEach { count($0, .logged) }
    }

    /// The ones that have arrived since the last look are counted as sent.
    static func settle() {
        Task {
            guard await Notify.allowed else { notes = notes.filter { $0.counted || $0.at > .now }; return }
            countArrived()
        }
    }
    private static func countArrived() {
        var all = notes, new: [String] = []
        for i in all.indices where !all[i].counted && all[i].at <= .now { all[i].counted = true; new.append(all[i].kind) }
        guard !new.isEmpty else { return }
        notes = all
        new.forEach { count($0, .sent) }
    }

    /// Nothing waits for it and nothing shows if it fails.
    static func count(_ kind: String, _ did: Did) {
        #if !APPCLIP
        guard !AppConfig.demo, API.token != nil else { return }
        Task { _ = try? await API.send("POST", "/nudges", body: Body(kind: kind, did: did.rawValue)) }
        #endif
    }

    /// Sign-out: the next person's list starts empty.
    static func reset() { for k in [key, HitSince.key, TableTonight.key] { UserDefaults.standard.removeObject(forKey: k) } }
}

/// When you saved a place yourself, on this phone. Saves from before this, or from another phone, have no date and none is shown.
enum HitSince {
    static let key = "hit-since"
    static func set(_ ids: [String], on: Bool) {
        var d = (UserDefaults.standard.dictionary(forKey: key) as? [String: Date]) ?? [:]
        for id in ids { if on { d[id] = d[id] ?? .now } else { d[id] = nil } }
        UserDefaults.standard.set(d, forKey: key)
    }
    static func date(_ id: String) -> Date? { (UserDefaults.standard.dictionary(forKey: key) as? [String: Date])?[id] }
    /// "August", or nil when it's not known or it was this month.
    static func month(_ id: String) -> String? {
        guard let on = (UserDefaults.standard.dictionary(forKey: key) as? [String: Date])?[id],
              !Calendar.current.isDate(on, equalTo: .now, toGranularity: .month) else { return nil }
        return Said.month(on)
    }
}

/// Facts out of what Chili has, in the shape Say wants them.
@MainActor
enum Said {
    nonisolated static func month(_ d: Date) -> String {
        let thisYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted(thisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    static func kind(_ e: Experience) -> Say.Kind {
        switch e { case .restaurant: .restaurant; case .coffee: .cafe; case .bar: .bar }
    }

    /// Your last visit there that isn't Just me: a lock screen isn't private.
    static func last(_ p: Place, _ store: Store = .shared) -> Say.Last? {
        store.visits.filter { !$0.isJustMe && Outlet.key($0.place) == Outlet.key(p) }.max { Facts.newer($1, $0) }.map { last($0) }
    }
    static func last(_ v: Visit) -> Say.Last {
        Say.Last(when: v.isUndated ? "" : month(v.visitDate), who: with(v), dish: star(v), verdict: v.rating.word)
    }
    /// Somewhere you'd go back to, by your last visit to each, leaving out Just me and anywhere that has shut.
    static func loved(_ visits: [Visit]) -> [Visit] {
        var last: [String: Visit] = [:]
        for v in visits where !v.isJustMe {
            let k = Outlet.key(v.place)
            if last[k].map({ Facts.newer(v, $0) }) ?? true { last[k] = v }
        }
        return last.values.filter { $0.rating.rawValue >= Rating.goBack.rawValue && !ClosedPlaces.shared.isClosed($0.place) }.sorted {
            $0.rating != $1.rating ? $0.rating.rawValue > $1.rating.rawValue : Facts.newer($0, $1)
        }
    }

    /// The one person you were with. More than one, or nobody: no name.
    static func with(_ v: Visit) -> String? { v.with.count == 1 ? FirstName.of(v.with[0]).ifEmpty(v.with[0]) : nil }
    static func star(_ v: Visit) -> String? {
        v.orderItems.first { $0.star }.map { $0.name.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty || $0.count > 40 ? nil : $0 }
    }

    /// Friends who've been, newest first: only visits this person can already open, never one waiting for their own verdict.
    static func friends(at p: Place, _ store: Store = .shared) -> [FriendVisit] {
        FriendVisit.latest(store.friendVisits.filter { $0.sealed != true && !store.hiddenPeople.contains($0.friend.id) && Outlet.key($0.place) == Outlet.key(p) })
    }
    static func names(at p: Place) -> [String] { friends(at: p).map { FirstName.of($0.friend.name) } }

    /// What a friend who'd go back wrote about it.
    static func note(_ p: Place) -> Say.Quote? {
        friends(at: p).filter { $0.rating.rawValue >= Rating.goBack.rawValue }.lazy.compactMap { note($0) }.first
    }
    static func note(_ v: FriendVisit) -> Say.Quote? { Say.Quote(FirstName.of(v.friend.name), v.note) }
}

extension UNMutableNotificationContent {
    func say(_ l: Say.Line) { title = l.title; body = l.body }
}

// MARK: - Two hours before a table in your calendar

/// Only when there's something to add to what your calendar says: what you had last time, or a friend's note. Every
/// look at the calendar sets it again, so a booking that moved or went away takes its note with it.
@MainActor
enum TableTonight {
    private static let prefix = "table-"
    private static let ahead: TimeInterval = 2 * 3600
    private struct Table: Codable { let id: String, event: String, place: Place, start: Date, end: Date }
    static let key = "tables-ahead"
    private static var tables: [Table] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Table].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// The ones still to come, for the Lock Screen.
    static var coming: [(place: Place, start: Date)] { tables.filter { $0.start > .now }.map { ($0.place, $0.start) } }

    static func plan(_ p: Place, booking: String, event: String, start: Date, end: Date) {
        guard start > .now else { return }
        let was = tables.first { $0.id == booking }, t = Table(id: booking, event: event, place: p, start: start, end: end)
        tables = tables.filter { $0.id != booking } + [t]
        schedule(t)
        lockScreen()
        // Moved: "How was it?" moves with it.
        if let was, was.start != start || was.end != end { ask(p, booking: booking, start: start, end: end) }
    }

    /// "How was it?", once: an hour after it ends, or the next morning when that's late.
    static func ask(_ p: Place, booking: String, start: Date, end: Date) {
        guard let json = try? JSONEncoder().encode(p) else { return }
        unask(p.id)
        let at = end.addingTimeInterval(3600)
        guard !Notify.quiet(at) else { MorningAfter.schedule(place: p, json: json, booked: start, ended: end, booking: booking); return }
        guard NudgeBook.may(.howWasIt) else { return }
        let line = Say.howWas(p.name, friends: Said.names(at: p))
        NudgeBook.add("nudge-" + p.id, .howWasIt, place: p.id, at: at)
        TripNudge.schedule(title: line.title, body: line.body, placeID: p.id, placeJSON: json, after: at.timeIntervalSinceNow)
    }
    private static func unask(_ place: String) {
        TripNudge.cancel(placeID: place); NudgeBook.remove("nudge-" + place)
        MorningAfter.cancel(placeID: place)
    }

    /// You're leaving Chili: a visit logged, changed or deleted, or a switch, since it was last set.
    static func refresh() { tables.filter { $0.start > .now }.forEach(schedule) }

    /// The bookings still in the calendar after a whole look through it.
    static func keep(_ ids: Set<String>) {
        for t in tables where !ids.contains(t.id) || t.start <= .now { drop(t) }
    }

    private static func drop(_ t: Table) {
        tables = tables.filter { $0.id != t.id }
        guard t.start > .now else { return }
        lockScreen()
        AlertLine.remove([prefix + t.id]); NudgeBook.remove(prefix + t.id)
        // Cancelled: nobody went, so nobody's asked, unless there's another table there.
        if !tables.contains(where: { $0.place.id == t.place.id }) { unask(t.place.id) }
    }

    private static func lockScreen() {
        #if !APPCLIP
        OutNow.tables()
        #endif
    }

    private static func schedule(_ t: Table) {
        let id = prefix + t.id
        AlertLine.remove([id]); NudgeBook.remove(id)
        let cal = Calendar.current
        let when = t.start.addingTimeInterval(-ahead)
        guard when > .now, !Notify.quiet(when), NudgeBook.may(.table), !ClosedPlaces.shared.isClosed(t.place),
              let line = Say.table(t.place.name, at: t.start.formatted(date: .omitted, time: .shortened),
                                   evening: cal.component(.hour, from: t.start) >= 17, last: Said.last(t.place), note: Said.note(t.place)) else { return }
        let c = UNMutableNotificationContent()
        c.say(line)
        c.sound = .default
        c.threadIdentifier = "plans"
        c.userInfo = ["kind": "place", "place": (try? JSONEncoder().encode(t.place))?.base64EncodedString() ?? ""]
        // Two hours before the table itself, wherever the phone has flown to by then.
        var comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        comps.timeZone = cal.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        AlertLine.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
        NudgeBook.add(id, .table, place: t.place.id, at: when)
    }

    /// Between opens, a few times a day: a table that moved or was cancelled is put right, and new facts are used.
    static func recheck() {
        guard FreeRules.calendar, EKEventStore.authorizationStatus(for: .event) == .fullAccess, !tables.isEmpty else { return }
        let ek = EKEventStore()
        let soon = ek.events(matching: ek.predicateForEvents(withStart: .now, end: .now.addingTimeInterval(3 * 86_400), calendars: nil))
        for t in tables where t.start < .now.addingTimeInterval(2 * 86_400) {
            let same = soon.filter { $0.eventIdentifier == t.event && $0.status != .canceled }
            guard let e = same.min(by: { abs($0.startDate.timeIntervalSince(t.start)) < abs($1.startDate.timeIntervalSince(t.start)) }) else { drop(t); continue }
            plan(t.place, booking: t.id, event: t.event, start: e.startDate, end: e.endDate)
        }
    }
}

// MARK: - Notes Chili no longer sends

/// The evening check-in, the three-day and Sunday reminders, Monday's week and Friday's plan went to anyone, knowing
/// nothing. Any that an older build left waiting are taken back.
enum OldNotes {
    static func clear() {
        guard !UserDefaults.standard.bool(forKey: "old-notes-cleared") else { return }
        Task {
            let old = await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix("chili-checkin-") || $0.hasPrefix("chili-week-") || $0 == "chili-comeback" || $0 == "chili-friday-plan" }
            AlertLine.remove(old)
            UserDefaults.standard.set(true, forKey: "old-notes-cleared")
        }
    }
}

#if DEBUG
/// -nudgeShow near|table|city|asked, or all for each in turn: that notification, on the demo's own places, for looking at and for UITests/NudgeUITests.
@MainActor
enum NudgeShow {
    static func run(_ store: Store) async {
        guard let what = Launch.value("-nudgeShow") else { return }
        log("asking")
        do { log("allowed: \(try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))") } catch { log("asking failed: \(error)") }
        try? await Task.sleep(for: .seconds(2))
        // Somewhere a friend has been and written about, if the demo has one.
        let written = FriendVisit.stillLoved(store.friendVisits.filter { $0.sealed != true }).first { Said.note($0) != nil }?.place
        guard let loved = Said.loved(store.visits).first else { log("no loved place"); return }
        // Again every few seconds: a banner is gone in five, before a slow Mac has looked.
        for i in 0..<80 {
            let one = what == "all" ? ["near", "table", "city", "asked"][i % 4] : what
            await show(one, written: written, loved: loved, store); log(one)
            try? await Task.sleep(for: .seconds(8))
        }
    }
    /// For the test on this Mac to read: how far it got.
    private static func log(_ s: String) {
        let f = URL(fileURLWithPath: "/tmp/chili-nudges.txt"), was = (try? String(contentsOf: f, encoding: .utf8)) ?? ""
        try? (was + Date.now.formatted(date: .omitted, time: .standard) + " " + s + "; ").write(to: f, atomically: false, encoding: .utf8)
    }
    private static func show(_ what: String, written: Place?, loved: Visit, _ store: Store) async {
        switch what {
        case "near": await NotificationArt.postWalkPast(written ?? store.wantToGo.first ?? loved.place, metres: 320)
        case "city":
            await NotificationArt.postArrival(city: loved.place.cityKey, trip: nil, mine: store.visits,
                                              here: CLLocation(latitude: loved.place.lat, longitude: loved.place.lng), at: nil)
        case "table", "asked":
            let c = UNMutableNotificationContent()
            if what == "asked" { c.say(Say.howWas(loved.place.name, friends: Said.names(at: loved.place))); c.categoryIdentifier = TripNudge.category }
            else if let l = Say.table(loved.place.name, at: Date.now.formatted(date: .omitted, time: .shortened), evening: true, last: Said.last(loved), note: nil) { c.say(l) }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "show", content: c, trigger: nil))
        default: break
        }
    }
}
#endif
