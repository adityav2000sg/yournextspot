#if !APPCLIP
import ActivityKit
import CoreLocation
import Foundation
import UIKit

/// The app's side of a table on the Lock Screen (Shared/OutNow.swift): when it goes up, and what a verdict there does.
@MainActor
enum OutNow {
    /// How close two finds of one place can be.
    private static let near: CLLocationDistance = 120
    private static var lasts: TimeInterval {
        #if DEBUG
        if AppConfig.demo, let s = Launch.value("-outLasts").flatMap(Double.init) { return s }
        #endif
        return 4 * 3600
    }

    /// At launch: verdicts from the Lock Screen log through the same one-tap path as Home's "Waiting on you".
    static func install() {
        OutNowBridge.onRate = { id, v in
            note("verdict reached Chili at \(Date.now)")
            guard let r = Rating(rawValue: v), let p = place(id) else { return false }
            // Already logged another way, on another phone say: one visit, not two.
            let table = Activity<OutNowAttributes>.activities.first { $0.attributes.placeID == id }?.attributes.table
            guard !logged(p, at: table ?? .now) else { return true }
            // Tapped after midnight, it's still last night's dinner.
            Trips.quickRate(p, r, on: table.map { min($0, .now) } ?? .now, notify: false)
            NotificationArt.cancelDwell(id)
            Store.shared.banner = String(localized: "\(p.name): \(r.word). Add photos and dishes any time.")
            return true
        }
    }

    // MARK: Putting a table up

    private struct Coming { let place: Place; let at: Date; let clock: String }

    /// The next table still to come, from the ones booked through Chili and the ones in the calendar.
    private static func next() -> Coming? {
        #if DEBUG
        // -outTable 90: a table in the demo, that many seconds from launch.
        // With -outBooked it's kept as a booking made in Chili, so it can be cancelled.
        if AppConfig.demo, Launch.has("-outBooked") { demoBooked() } else if AppConfig.demo {
            guard let p = Store.shared.place("level33"), let at = demoTable, at > .now else { return nil }
            return logged(p, at: at) ? nil : Coming(place: p, at: at, clock: at.formatted(date: .omitted, time: .shortened))
        }
        #endif
        let mine = Tables.shared.all.map { t -> Coming in
            var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = t.tz
            return Coming(place: t.place, at: t.date, clock: t.date.formatted(f))
        }
        let calendar = TableTonight.coming.map { Coming(place: $0.place, at: $0.start, clock: $0.start.formatted(date: .omitted, time: .shortened)) }
        // Chili's own first: the same table can be in the calendar too.
        return (mine + calendar).filter { $0.at > .now && !logged($0.place, at: $0.at) && !ClosedPlaces.shared.isClosed($0.place) }
            .min { $0.at < $1.at }
    }
    #if DEBUG
    private static let demoTable: Date? = Launch.value("-outTable").flatMap(Double.init).map { Date.now.addingTimeInterval($0) }
    private static func demoBooked() {
        guard Launch.once("-outBooked"), var p = Store.shared.place("level33"), let at = demoTable else { return }
        if Launch.has("-outLong") { p.name = "The Kitchen at Marina Bay Financial Centre Brewery & Bar" }
        Tables.shared.all.forEach { Tables.shared.drop($0.id) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: at)
        let want = TableWant(day: TripDay(at, .current), minutes: (c.hour ?? 0) * 60 + (c.minute ?? 0), party: 2)
        Tables.shared.keep(BookedTable(id: UUID(), place: p, want: want, zone: TimeZone.current.identifier), store: Store.shared)
    }
    #endif

    private static let before: TimeInterval = 3600
    /// Tables already put up, so one that was swiped away stays away.
    private static var shown: [String] {
        get { UserDefaults.standard.stringArray(forKey: "outnow-tables") ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(20)), forKey: "outnow-tables") }
    }

    /// The Lock Screen follows the bookings: a new one is set, one that moved or went is taken down. Safe to call any time;
    /// iOS only lets a new one be set while Chili is open.
    static func tables() {
        // One at a time: taking one down and putting the next up in the same moment can leave neither showing.
        let last = turn
        turn = Task { await last?.value; await follow() }
    }
    private static var turn: Task<Void, Never>?
    private static func follow() async {
        let coming = next()
        var standing = false
        for a in Activity<OutNowAttributes>.activities {
            // Once its time has come it's no longer about the booking: tidy() decides.
            guard let at = a.attributes.table, at > .now, a.activityState != .ended, a.activityState != .dismissed else { continue }
            if let c = coming, c.place.id == a.attributes.placeID, abs(c.at.timeIntervalSince(at)) < 1 { standing = true }
            else {
                shown.removeAll { $0 == key(a.attributes.placeID, at) }
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
        // Read again: it may have been logged or cancelled while the old one was going.
        guard !standing, let c = next(), UIApplication.shared.applicationState != .background,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let k = key(c.place.id, c.at)
        guard !shown.contains(k) else { return }
        let p = c.place, starts = c.at.addingTimeInterval(-before)
        let attrs = OutNowAttributes(placeID: p.id, name: p.name, area: p.area, kind: p.experience.rawValue, since: max(.now, starts), table: c.at, clock: c.clock)
        // Out of date at the time of the table: iOS draws it again then, without Chili running, and it asks how it is.
        let content = ActivityContent(state: OutNowAttributes.ContentState(verdict: nil), staleDate: c.at)
        if starts <= .now {
            // Lunch was never answered and dinner is next: one table on the Lock Screen, the one that's coming.
            for a in Activity<OutNowAttributes>.activities where a.activityState != .ended && a.activityState != .dismissed { await a.end(nil, dismissalPolicy: .immediate) }
        }
        do {
            if starts > .now {
                // Before iOS 26 it can't be set for later. Opening Chili in the last hour still puts it up.
                guard #available(iOS 26.0, *) else { return }
                _ = try Activity.request(attributes: attrs, content: content, pushType: nil, style: .standard,
                                         alertConfiguration: AlertConfiguration(title: "\(p.name) at \(c.clock)", body: "Your table is in an hour.", sound: .default),
                                         start: starts)
            } else {
                _ = try Activity.request(attributes: attrs, content: content, pushType: nil)
            }
            keep(p)
            shown.append(k)
            note("set for \(starts), it's \(Date.now)")
        } catch {
            // Too many on the phone already, or switched off: the usual notification still asks.
            note("refused: \(error)")
        }
    }
    /// For the screen tests: what iOS said.
    private static func note(_ s: String) {
        #if DEBUG
        guard AppConfig.demo, Launch.has("-outTable") else { return }
        let states = Activity<OutNowAttributes>.activities.map { "\($0.activityState)" }
        try? (s + ". Here now: " + states.joined(separator: ", ")).write(toFile: "/tmp/chili-table.txt", atomically: true, encoding: .utf8)
        #endif
    }
    private static func key(_ id: String, _ at: Date) -> String { id + "@" + String(Int(at.timeIntervalSince1970)) }

    // MARK: The place it's about

    /// Places on the Lock Screen, for a verdict on one that isn't saved anywhere yet. Kept on the phone, as iOS may have
    /// closed Chili by the time it's tapped.
    private static var kept: [Place] {
        get { UserDefaults.standard.data(forKey: "outnow-places").flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "outnow-places") }
    }
    private static func keep(_ p: Place) { kept = kept.filter { $0.id != p.id }.suffix(5) + [p] }
    private static func place(_ id: String) -> Place? { Store.shared.place(id) ?? kept.first { $0.id == id } }

    /// The same place, also when it came from another search and has another id. Another outlet of the brand isn't.
    private static func same(_ a: Place, _ b: Place) -> Bool {
        a.id == b.id || (Outlet.same(a, b) && CLLocation(latitude: a.lat, longitude: a.lng).distance(from: CLLocation(latitude: b.lat, longitude: b.lng)) <= near)
    }

    /// A visit from two hours before the table on is that table. Lunch there doesn't answer for dinner.
    private static func counts(_ v: Visit, for table: Date) -> Bool { v.visitDate >= table.addingTimeInterval(-2 * 3600) }
    private static func logged(_ p: Place, at table: Date) -> Bool { Store.shared.visits.contains { counts($0, for: table) && same($0.place, p) } }

    /// A visit was just saved, from anywhere in Chili: nothing left to ask, so it goes before you've left the app.
    static func saved(_ v: Visit) {
        for a in Activity<OutNowAttributes>.activities where a.attributes.placeID != OutNowBridge.rating {
            let it = a.attributes.placeID == v.place.id || (place(a.attributes.placeID).map { same($0, v.place) } ?? false)
            if it, counts(v, for: a.attributes.table ?? a.attributes.since) { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    /// Signed out: a verdict from the Lock Screen would go to whoever signs in next.
    static func reset() {
        kept = []; shown = []
        for a in Activity<OutNowAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Whenever Chili runs: logged some other way, or the evening is over. Either way it leaves the Lock Screen.
    static func tidy() {
        for a in Activity<OutNowAttributes>.activities {
            let at = a.attributes.table ?? a.attributes.since
            guard Date.now >= at else { continue }
            if Date.now.timeIntervalSince(at) > lasts || (place(a.attributes.placeID).map { logged($0, at: at) } ?? false) {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }
}
#endif
