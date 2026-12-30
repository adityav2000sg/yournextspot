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
            guard let r = Rating(rawValue: v), let p = Store.shared.place(id) ?? placesOpened[id] else { return }
            Trips.quickRate(p, r, on: .now, notify: false)
            NotificationArt.cancelDwell(id)
            Store.shared.banner = String(localized: "\(p.name): \(r.word). Add photos and dishes any time.")
        }
    }

    /// Opening a place you're standing in: put it on the Lock Screen. Once a day per place, never for one you've
    /// already logged today, and only one at a time.
    static func placeOpened(_ p: Place) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        #if DEBUG
        if AppConfig.demo, Launch.has("-outNow") { start(p); return }
        #endif
        guard startsAtPlaces else { return }
        guard !AppConfig.demo, let here = Here.shared.last else { return }
        let d = CLLocation(latitude: here.latitude, longitude: here.longitude).distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
        guard d <= near else { return }
        if Store.shared.visits(at: p).contains(where: { Calendar.current.isDateInToday($0.visitDate) }) { return }
        let k = "outnow-" + p.id
        if let last = UserDefaults.standard.object(forKey: k) as? Date, Calendar.current.isDateInToday(last) { return }
        UserDefaults.standard.set(Date.now, forKey: k)
        start(p)
    }

    /// Places put on the Lock Screen this run, for a verdict on one that isn't saved anywhere yet.
    private static var placesOpened: [String: Place] = [:]

    private static func start(_ p: Place) {
        placesOpened[p.id] = p
        // One at a time: a new spot replaces the last.
        for a in Activity<OutNowAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        let attrs = OutNowAttributes(placeID: p.id, name: p.name, area: p.area, kind: p.experience.rawValue, since: .now)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: .init(verdict: nil), staleDate: .now.addingTimeInterval(lasts)),
                                  pushType: nil)
    }

    /// Back in the app: logged it some other way, or it's gone stale. Either way it leaves the Lock Screen.
    static func tidy() {
        for a in Activity<OutNowAttributes>.activities {
            let logged = Store.shared.place(a.attributes.placeID).map { p in
                Store.shared.visits(at: p).contains { $0.visitDate >= Calendar.current.startOfDay(for: a.attributes.since) }
            } ?? false
            if logged || Date.now.timeIntervalSince(a.attributes.since) > lasts || a.activityState == .stale {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }
}
#endif
