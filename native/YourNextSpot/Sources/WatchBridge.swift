#if !APPCLIP
import Foundation
import Combine
import CoreLocation
import WatchConnectivity
import UIKit

// MARK: - The Apple Watch, from the phone's side
//
// The watch app can't read anything on the phone, so this sends it what it shows (WatchPayload.Context) as the
// application context: the sign-in token, the latest meal waiting on a verdict (Waiting on you's first meal),
// your hit list near you with open now first, and this month's spots for the complication. It resends a moment
// after anything changes. A verdict from the watch comes back here and is logged through the Store, exactly as
// the verdict buttons on Home log one. Not in the App Clip.

@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()

    private var watching: Set<AnyCancellable> = []
    private var lastSent: WatchPayload.Context?
    private var lastMonth: WatchPayload.Month?
    /// Each meal waiting on a verdict gets its visit's client key once, kept across launches, so a verdict that
    /// travels the long way (watch to server, server to phone) lands on the same visit as one that comes straight here.
    private var keys: [String: String] = UserDefaults.standard.dictionary(forKey: "watch-keys.v1") as? [String: String] ?? [:]

    /// Called once at launch. Does nothing on a phone that has never had a watch.
    func start() {
        guard WCSession.isSupported(), watching.isEmpty else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let changes: [AnyPublisher<Void, Never>] = [
            Store.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            Session.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            CalendarWatch.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            DwellLog.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            // Opening the app: you may have moved, and the hours have moved on.
            NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self] in self?.send() }
            .store(in: &watching)
    }

    /// Sends the watch the latest picture, when there's a watch with Chili on it and something changed.
    func send() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let ctx = context()
        guard ctx != lastSent, let data = WatchPayload.encode(ctx) else { return }
        do {
            try s.updateApplicationContext([WatchPayload.contextKey: data])
            lastSent = ctx
        } catch { return }
        // The complication has a small daily budget of wake-ups: spend one only when the count moves.
        if s.isComplicationEnabled, ctx.month != lastMonth, let m = WatchPayload.encode(ctx.month) {
            s.transferCurrentComplicationUserInfo([WatchPayload.monthKey: m])
            lastMonth = ctx.month
        }
    }

    // MARK: What the watch shows

    private func context() -> WatchPayload.Context {
        let store = Store.shared
        let month = WatchPayload.Month(
            spots: store.spotsThisMonth,
            key: WatchPayload.Month.key())
        return WatchPayload.Context(token: AppConfig.demo ? nil : API.token, api: AppConfig.apiBase.absoluteString,
                                    rate: pending(), nearby: nearby(), month: month)
    }

    private struct Meal { let item: String; let place: Place; let date: Date; let bookings: [CalendarWatch.Booking] }

    /// The meals waiting on a verdict, newest first, as Waiting on you lists them.
    private func meals() -> [Meal] {
        let waiting = WaitingInbox.items().compactMap { i -> Meal? in
            guard case .rate(let place, let date, let bookings, _) = i.kind else { return nil }
            return Meal(item: i.id, place: place, date: date, bookings: bookings)
        }
        return here().filter { h in !waiting.contains { $0.item == h.item } } + waiting
    }

    /// The place you're in now, before its question is due: at the table is when your wrist is nearest. It goes by the same
    /// id as in Waiting on you, so a verdict that arrives after the question came up still finds it.
    private func here() -> [Meal] {
        let store = Store.shared, cal = Calendar.current
        return DwellLog.shared.stays.filter { $0.at > .now }.compactMap { s in
            guard !store.visits.contains(where: { $0.place.id == s.place.id && abs($0.visitDate.timeIntervalSince(s.at)) < 36 * 3600 }) else { return nil }
            // `at` is when the question is due; you got there up to 45 minutes before.
            let day = Int(cal.startOfDay(for: s.at).timeIntervalSince1970)
            return Meal(item: "rate|\(s.place.id)|\(day)", place: s.place, date: s.at.addingTimeInterval(-45 * 60), bookings: [])
        }
    }

    private func key(for meal: Meal) -> String {
        if let k = keys[meal.item] { return k }
        let k = UUID().uuidString.lowercased()
        // Only the meals still waiting are worth remembering.
        let live = Set(meals().map(\.item))
        keys = keys.filter { live.contains($0.key) }
        keys[meal.item] = k
        UserDefaults.standard.set(keys, forKey: "watch-keys.v1")
        return k
    }

    /// The visit a verdict makes: just the place, the day and the verdict, like a verdict from a notification.
    private func visit(_ meal: Meal, key: String, rating: Rating) -> Visit {
        Visit(id: key, place: meal.place, visitDate: meal.date, moment: meal.bookings.first?.moment ?? meal.place.experience.moment(at: meal.date),
              rating: rating, rank: nil, vibes: [], answers: [:], note: "", with: [])
    }

    private func pending() -> WatchPayload.Pending? {
        guard let meal = meals().first else { return nil }
        let k = key(for: meal)
        guard let body = try? JSONEncoder.api.encode(VisitDTO(visit(meal, key: k, rating: .solid))) else { return nil }
        return WatchPayload.Pending(key: k, name: meal.place.name, kind: loc(meal.place.experience.single),
                                    when: WaitingInbox.whenStart(meal.date), body: body)
    }

    /// Up to eight hit-list spots: open now first, then unknown hours, then opening later, then shut for the day;
    /// nearest first within each. Distances only when the phone already knows where it is (it never asks for this).
    private func nearby() -> [WatchPayload.Nearby] {
        let here = Here.shared.last.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        let rows: [(row: WatchPayload.Nearby, tier: Int)] = Store.shared.wantToGo.map { p in
            let metres = here.map { $0.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) }
            let open: Bool?, opensAt: String?, tier: Int
            switch RightNow.today(p) {
            case .open: (open, opensAt, tier) = (true, nil, 0)
            case .unknown: (open, opensAt, tier) = (nil, nil, 1)
            case .opensAt(let m): (open, opensAt, tier) = (false, String(localized: "Opens at \(OpeningHours.clock(m))"), 2)
            case .shut: (open, opensAt, tier) = (false, nil, 3)
            }
            return (WatchPayload.Nearby(id: p.id, name: p.name, kind: loc(p.experience.single), metres: metres, open: open,
                                        opensAt: opensAt, lat: p.lat, lng: p.lng), tier)
        }
        // Somewhere in another city isn't "nearby": keep to 25 km when we know where you are.
        let near = rows.filter { ($0.row.metres ?? 0) < 25_000 }
        return near.sorted { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            return (a.row.metres ?? .infinity) < (b.row.metres ?? .infinity)
        }
        .prefix(8).map(\.row)
    }

    // MARK: A verdict from the watch

    /// Logs it through the Store, as Home's verdict buttons do. True when it's on the phone (now or already).
    @discardableResult
    func apply(_ r: WatchPayload.Rated) -> Bool {
        guard let rating = Rating(rawValue: r.verdict) else { return false }
        let store = Store.shared
        // It came round through the server already.
        if store.visits.contains(where: { $0.id == r.key }) { return true }
        guard let meal = meals().first(where: { keys[$0.item] == r.key }) else { return false }
        _ = store.log(visit(meal, key: r.key, rating: rating), rankPosition: nil)
        for b in meal.bookings { CalendarWatch.shared.finished(b, store: store) }
        DwellLog.shared.remove(meal.place.id)
        store.banner = String(localized: "\(meal.place.name): \(rating.word). Add photos and dishes any time.")
        send()
        return true
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in WatchBridge.shared.lastSent = nil; WatchBridge.shared.send() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Switching to another watch: start again with that one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchBridge.shared.lastSent = nil; WatchBridge.shared.send() }
    }

    /// The watch, with the phone in reach: log it now and say so.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let r = WatchPayload.decode(WatchPayload.Rated.self, message[WatchPayload.ratedKey]) else { replyHandler(["ok": false]); return }
        Task { @MainActor in replyHandler(["ok": WatchBridge.shared.apply(r)]) }
    }

    /// The watch, with the phone out of reach: queued by the system and delivered when it's back.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let r = WatchPayload.decode(WatchPayload.Rated.self, userInfo[WatchPayload.ratedKey]) else { return }
        Task { @MainActor in WatchBridge.shared.apply(r) }
    }
}
#endif
