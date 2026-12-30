#if !APPCLIP
import ActivityKit
import CoreLocation
import Foundation

/// The app's side of "Out at" (Shared/OutNow.swift): when to start it, and what a verdict from the Lock Screen does.
@MainActor
enum OutNow {
    /// How close counts as "you're there".
    private static let near: CLLocationDistance = 120
    private static let lasts: TimeInterval = 4 * 3600

    /// Off, Boss's choice of 30 Dec 2026: iOS can't start one as you walk in, so it only ever came to people already in Chili.
    /// Only a booked table gets one, from 1.3.7. Any still up from an older build goes by the same rules.
    private static let startsAtPlaces = false

    /// At launch: verdicts from the Lock Screen log through the same one-tap path as Home's "Waiting on you".
    static func install() {
        OutNowBridge.onRate = { id, v in
            guard let r = Rating(rawValue: v), let p = Store.shared.place(id) ?? kept.flatMap({ $0.id == id ? $0 : nil }) else { return false }
            // Already logged another way, on another phone say: one visit, not two.
            guard !logged(p, since: .now) else { return true }
            Trips.quickRate(p, r, on: .now, notify: false)
            NotificationArt.cancelDwell(id)
            Store.shared.banner = String(localized: "\(p.name): \(r.word). Add photos and dishes any time.")
            return true
        }
    }

    /// Opening a place you're standing in: put it on the Lock Screen. Once a day per place, never for one you've
    /// already logged today, and only one at a time.
    static func placeOpened(_ p: Place) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        #if DEBUG
        // Stands in for being there. Everything else goes as it does for real.
        if AppConfig.demo, Launch.has("-outNow") { if !logged(p, since: .now) { start(p) }; return }
        #endif
        guard startsAtPlaces else { return }
        guard !AppConfig.demo, let here = Here.shared.last else { return }
        let d = CLLocation(latitude: here.latitude, longitude: here.longitude).distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
        guard d <= near else { return }
        guard !logged(p, since: .now) else { return }
        let k = "outnow-" + p.id
        if let last = UserDefaults.standard.object(forKey: k) as? Date, Calendar.current.isDateInToday(last) { return }
        UserDefaults.standard.set(Date.now, forKey: k)
        start(p)
    }

    /// The place on the Lock Screen, for a verdict on one that isn't saved anywhere yet. Kept on the phone, as iOS may
    /// have closed Chili by the time it's tapped.
    private static var kept: Place? {
        get { UserDefaults.standard.data(forKey: "outnow-place").flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "outnow-place") }
    }

    /// The same place, also when it came from another search and has another id. Another outlet of the brand isn't.
    private static func same(_ a: Place, _ b: Place) -> Bool {
        a.id == b.id || (Outlet.same(a, b) && CLLocation(latitude: a.lat, longitude: a.lng).distance(from: CLLocation(latitude: b.lat, longitude: b.lng)) <= near)
    }

    /// From the start of the day it was six hours before: at ten past midnight, tonight's dinner is dated yesterday.
    private static func evening(of d: Date) -> Date { Calendar.current.startOfDay(for: d.addingTimeInterval(-6 * 3600)) }

    private static func logged(_ p: Place, since: Date) -> Bool {
        let from = evening(of: since)
        return Store.shared.visits.contains { $0.visitDate >= from && same($0.place, p) }
    }

    /// A visit was just saved, from anywhere in Chili: nothing left to ask, so it goes before you've left the app.
    static func saved(_ v: Visit) {
        for a in Activity<OutNowAttributes>.activities where a.attributes.placeID != OutNowBridge.rating {
            let it = a.attributes.placeID == v.place.id || (kept.map { $0.id == a.attributes.placeID && same($0, v.place) } ?? false)
            if it, v.visitDate >= evening(of: a.attributes.since) { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    /// Signed out: a verdict from the Lock Screen would go to whoever signs in next.
    static func reset() {
        kept = nil
        for a in Activity<OutNowAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    private static func start(_ p: Place) {
        kept = p
        // One at a time: a new spot replaces the last.
        for a in Activity<OutNowAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        let attrs = OutNowAttributes(placeID: p.id, name: p.name, area: p.area, kind: p.experience.rawValue, since: .now)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: .init(verdict: nil), staleDate: .now.addingTimeInterval(lasts)),
                                  pushType: nil)
    }

    /// Back in the app: logged it some other way, or it's gone stale. Either way it leaves the Lock Screen.
    static func tidy() {
        for a in Activity<OutNowAttributes>.activities {
            let p = Store.shared.place(a.attributes.placeID) ?? kept.flatMap { $0.id == a.attributes.placeID ? $0 : nil }
            if p.map({ logged($0, since: a.attributes.since) }) ?? false || Date.now.timeIntervalSince(a.attributes.since) > lasts || a.activityState == .stale {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }
}
#endif
