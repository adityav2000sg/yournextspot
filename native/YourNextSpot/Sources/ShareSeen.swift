import Foundation
import UserNotifications

// MARK: - Counting shared cards, and the weekly note about one worth sharing

/// What was shared, as the server counts it. Links to lists, guides and invites are counted by the people they bring instead.
enum ShareWhat: String { case visit, passport, hottakes, goal, taste, trip, type, other }

/// A count on the server, never who, which place or where it went. Nothing waits for it and nothing shows if it fails.
enum ShareSeen {
    enum Did: String { case sent, saved, opened }
    private struct Body: Encodable { let what: String, did: String, first: Bool, alert: Bool }
    private static let d = UserDefaults.standard

    /// When this phone last shared a card.
    static var last: Date? { d.object(forKey: "share.last") as? Date }

    @MainActor static func count(_ what: ShareWhat, _ did: Did, alert: Bool = false) {
        #if !APPCLIP
        guard !AppConfig.demo else { return }
        if did != .opened { d.set(Date.now, forKey: "share.last"); ShareNote.shared() }
        guard API.token != nil, let me = Session.shared.user?.id else { return }
        // This person's first this week, so people can be counted apart from cards.
        var first = false
        if did != .opened {
            let key = "share.week.\(me)", week = Int((CheckIn.weeks.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now).timeIntervalSince1970)
            first = d.integer(forKey: key) != week
            d.set(week, forKey: key)
        }
        Task { _ = try? await API.send("POST", "/shared", body: Body(what: what.rawValue, did: did.rawValue, first: first, alert: alert)) }
        #endif
    }
}

#if !APPCLIP
/// Saturday at 11, once a week at most: one place you loved, its card a tap away. Never one you kept to yourself.
/// Rescheduled every time you leave the app, like the other notes.
@MainActor
enum ShareNote {
    static let id = "chili-worth-sharing"
    private static let d = UserDefaults.standard

    /// The day it's set for: the evening check-in and the three-day note leave that day alone.
    private(set) static var planned: Date? {
        get { d.object(forKey: "share.note.at") as? Date }
        set { d.set(newValue, forKey: "share.note.at") }
    }
    /// How many have arrived in a row without being opened.
    private static var ignored: Int { get { d.integer(forKey: "share.note.ignored") } set { d.set(newValue, forKey: "share.note.ignored") } }

    static func schedule(visits: [Visit], now: Date = .now) {
        guard !AppConfig.demo else { return }
        // The last one arrived and wasn't opened (opening it clears `planned`).
        if let p = planned, p <= now { ignored += 1; d.set(d.string(forKey: "share.note.place"), forKey: "share.note.told") }
        planned = nil
        let center = UNUserNotificationCenter.current(), cal = Calendar.current
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard Notify.enabled(.share), let day = ShareTiming.next(after: now, calendar: cal) else { return }
        // Loved then, and still loved: what they said last is what counts, a visit kept to themselves included.
        let loved = Set(Facts.spots(visits).filter { $0.rating.rawValue >= Rating.goBack.rawValue }.map(\.key))
        let open = visits.filter { !$0.isJustMe && loved.contains(Outlet.key($0.place)) && !ClosedPlaces.shared.isClosed($0.place) }
        let spots = open.map { ShareTiming.Spot(id: $0.id, place: Outlet.key($0.place), verdict: $0.rating.rawValue, day: $0.visitDate, photo: !$0.photoFiles.isEmpty) }
        guard let best = ShareTiming.pick(spots, on: day, shared: ShareSeen.last, lastPlace: d.string(forKey: "share.note.told"), ignored: ignored, calendar: cal),
              let v = open.first(where: { $0.id == best.id }) else { return }
        let c = UNMutableNotificationContent()
        if v.rating == .obsessed {
            c.title = String(localized: "\(v.place.name) deserves a crowd.")
            c.body = String(localized: "You're obsessed. Your card's ready to send.")
        } else {
            c.title = String(localized: "Who'd love \(v.place.name)?")
            c.body = String(localized: "You'd go back. Your card's ready to send.")
        }
        c.sound = .default
        c.threadIdentifier = "nudges"
        c.userInfo = ["kind": "share", "visitId": v.id, "spot": best.place]
        planned = day
        d.set(best.place, forKey: "share.note.place")
        let t = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: day), repeats: false)
        Task {
            guard await Notify.allowed else { planned = nil; return }
            try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: t))
        }
    }

    /// Tapped: the card itself, ready to send. The place page if the visit has gone.
    static func open(visitId: String, spot: String) {
        planned = nil; ignored = 0
        d.set(spot, forKey: "share.note.told")
        ShareSeen.count(.visit, .opened, alert: true)
        guard Store.shared.visits.contains(where: { $0.id == visitId && !$0.isJustMe }) else { AppRouter.shared.tab = "passport"; return }
        AppRouter.shared.shareVisit = ShareRef(id: visitId)
    }

    /// Shared something by yourself: this week's note isn't needed, and it's welcome again after going quiet.
    static func shared() {
        ignored = 0; planned = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    /// On the day it's due, it's that day's one note.
    static func has(_ day: Date) -> Bool { planned.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
}
#endif
