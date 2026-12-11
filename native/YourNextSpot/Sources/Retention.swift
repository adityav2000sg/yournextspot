import Foundation
import UserNotifications

// MARK: - Bringing you back, gently
//
// One local reminder, always three days after you last left the app, at 7:30 in the evening.
// Opening Chili pushes it back again, so someone who logs often never sees it.
// Only runs if you said yes to nudges; nothing is sent from a server.

enum Retention {
    private static let id = "chili-comeback"

    static func schedule(spots: Int) {
        guard !AppConfig.demo else { return }
        guard Notify.enabled(.comeback) else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
            return
        }
        let center = UNUserNotificationCenter.current()
        Task {
            let settings = await center.notificationSettings()
            center.removePendingNotificationRequests(withIdentifiers: [id])
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

            let content = UNMutableNotificationContent()
            if spots < 3 {
                content.title = "Your map's looking a bit empty"
                content.body = "Last dinner, café or round of drinks out? Log it in ten seconds."
            } else {
                content.title = "Been anywhere good lately?"
                content.body = "\(spots) spots on your map so far. Add the next one before it slips your mind."
            }
            content.sound = .default

            let cal = Calendar.current
            guard let day = cal.date(byAdding: .day, value: 3, to: .now),
                  let when = cal.date(bySettingHour: 19, minute: 30, second: 0, of: day) else { return }
            let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}

// MARK: - Once a day: the evening check-in, your weekly run, and Monday's week
//
// All local, all rescheduled every time you leave the app (logging always ends with leaving it), so each one
// carries today's numbers and a log today takes today's check-in back. Never two on the same day:
// - Evening check-in: at the time you usually log (8:30pm until we know), only on days you haven't logged.
//   Two evenings at most are queued, so if you ignore two in a row Chili goes quiet until the three-day
//   comeback note. A Smart nudges "How was it?" (it names the place) takes that day's check-in back.
// - Sunday 6pm: the check-in becomes "Keep your 6-week run going" when this week is still empty.
// - Monday 9am: "Last week, rated." when last week had a visit. No check-in that evening.

enum CheckIn {
    static let prefix = "chili-checkin-"
    static let weekPrefix = "chili-week-"
    private static let d = UserDefaults.standard

    /// Mondays to Sundays, wherever you are.
    static var weeks: Calendar { var c = Calendar.current; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; return c }

    /// Called on every log: when you log is when you'll want the nudge.
    static func noteLog(at date: Date = .now) {
        let cal = Calendar.current
        var mins = (d.array(forKey: "log-minutes") as? [Int]) ?? []
        mins.append(cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date))
        d.set(Array(mins.suffix(20)), forKey: "log-minutes")
        d.set(date, forKey: "log-last")
        // Logged today: today's check-in is done.
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(for: date)])
    }

    /// The middle of your last 20 log times, held between 6pm and 9:30pm (after you've been out, before the quiet
    /// hours) and rounded to the quarter hour. 8:30pm until there are five.
    static func usualTime() -> (hour: Int, minute: Int) {
        let mins = ((d.array(forKey: "log-minutes") as? [Int]) ?? []).sorted()
        guard mins.count >= 5 else { return (20, 30) }
        let m = min(max(mins[mins.count / 2], 18 * 60), 21 * 60 + 30) / 15 * 15
        return (m / 60, m % 60)
    }

    /// Weeks in a row with a visit, Monday to Sunday. This week counts once it has one; until then the run is
    /// still alive from last week.
    static func streak(_ visits: [Visit], now: Date = .now) -> (weeks: Int, thisWeek: Bool) {
        let cal = weeks
        let starts = Set(visits.compactMap { cal.dateInterval(of: .weekOfYear, for: $0.visitDate)?.start })
        guard var week = cal.dateInterval(of: .weekOfYear, for: now)?.start else { return (0, false) }
        let thisWeek = starts.contains(week)
        if !thisWeek { week = cal.date(byAdding: .weekOfYear, value: -1, to: week) ?? week }
        var n = 0
        while starts.contains(week) {
            n += 1
            guard let prev = cal.date(byAdding: .weekOfYear, value: -1, to: week) else { break }
            week = prev
        }
        return (n, thisWeek)
    }

    static func id(for day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return prefix + "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// A Smart nudges "How was it?" is on its way for today, so the generic check-in stands down.
    static func standDown(today: Date = .now) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(for: today)])
    }

    static func schedule(visits: [Visit], spots: Int) {
        guard !AppConfig.demo else { return }
        let center = UNUserNotificationCenter.current()
        Task {
            let old = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(prefix) || $0.hasPrefix(weekPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard await Notify.allowed else { return }
            let cal = Calendar.current, now = Date.now
            let today = cal.startOfDay(for: now)
            let run = streak(visits, now: now)

            // Monday 9am: last week, rated. Skipped when the 1st's month recap lands the same day.
            var mondayTaken: Date?
            if Notify.enabled(.recap), let week = weeks.dateInterval(of: .weekOfYear, for: now) {
                let monday = week.end
                let these = visits.filter { week.contains($0.visitDate) }
                if !these.isEmpty, cal.component(.day, from: monday) != 1,
                   let when = cal.date(bySettingHour: 9, minute: 0, second: 0, of: monday), when > now {
                    let c = UNMutableNotificationContent()
                    let spotsN = Set(these.map(\.place.id)).count
                    let best = these.max { a, b in a.rating.rawValue != b.rating.rawValue ? a.rating.rawValue < b.rating.rawValue : a.visitDate < b.visitDate }
                    c.title = "Last week, rated."
                    var body = "\(spotsN) \(spotsN == 1 ? "spot" : "spots")"
                    if let best, best.rating.rawValue >= Rating.solid.rawValue { body += ". Best was \(best.place.name), \(best.rating.word)" }
                    if run.thisWeek && run.weeks >= 2 { body += ". \(run.weeks) weeks in a row" }
                    c.body = body + "."
                    c.sound = .default
                    c.threadIdentifier = "recap"
                    c.userInfo = ["kind": "week"]
                    let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
                    try? await center.add(UNNotificationRequest(identifier: weekPrefix + String(id(for: monday).dropFirst(prefix.count)), content: c, trigger: trigger))
                    mondayTaken = cal.startOfDay(for: monday)
                }
            }

            // The next two evenings that want one, within three days (the comeback note has day three).
            guard Notify.enabled(.checkIn) else { return }
            let loggedToday = (d.object(forKey: "log-last") as? Date).map { cal.isDate($0, inSameDayAs: now) } ?? false
                || visits.contains { cal.isDateInToday($0.visitDate) }
            let (h, m) = usualTime()
            var queued = 0
            for offset in 0..<3 where queued < 2 {
                guard let day = cal.date(byAdding: .day, value: offset, to: today),
                      var when = cal.date(bySettingHour: h, minute: m, second: 0, of: day) else { continue }
                if offset == 0 && loggedToday { continue }
                if day == mondayTaken { continue }
                if cal.component(.day, from: day) == 1 && Notify.enabled(.recap) { continue }
                let c = UNMutableNotificationContent()
                // Sunday, with this week still empty and a run to lose: say so, a little earlier.
                if cal.component(.weekday, from: day) == 1, !run.thisWeek, run.weeks >= 2 {
                    when = cal.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? when
                    c.title = "Keep your \(run.weeks)-week run going"
                    c.body = "Nothing logged this week yet. One spot today keeps it alive."
                } else {
                    let line = lines[(cal.ordinality(of: .day, in: .era, for: day) ?? 0) % lines.count]
                    c.title = line.0
                    c.body = closeTo(spots).map { "\($0) more and you're at \($0 + spots) spots. " + line.1 } ?? line.1
                }
                guard when > now.addingTimeInterval(10 * 60) else { continue }
                c.sound = .default
                c.threadIdentifier = "nudges"
                c.userInfo = ["kind": "checkin"]
                let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id(for: day), content: c, trigger: trigger))
                queued += 1
            }
        }
    }

    /// Restaurants, cafés and bars, never only meals.
    private static let lines: [(String, String)] = [
        ("Anywhere good today?", "Lunch, a coffee or a round of drinks. Log it while it's fresh."),
        ("What was today's spot?", "Ten seconds, and it's on your map for good."),
        ("Out today?", "Give it a verdict before the details go fuzzy."),
        ("Worth remembering?", "The good ones, the Meh ones, the Never agains. Log today's."),
    ]

    /// How many spots to the next milestone, when it's one or two away.
    private static func closeTo(_ spots: Int) -> Int? {
        guard let next = [10, 25, 50, 100, 250].first(where: { $0 > spots }), next - spots <= 2 else { return nil }
        return next - spots
    }
}
