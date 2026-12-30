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
                content.title = String(localized: "Your map's looking a bit empty")
                content.body = String(localized: "Last dinner, café or round of drinks out? Log it in ten seconds.")
            } else {
                content.title = String(localized: "Been anywhere good lately?")
                content.body = String(localized: "\(spots) spots on your map so far. Add the next one before it slips your mind.")
            }
            content.sound = .default

            let cal = Calendar.current
            guard let day = cal.date(byAdding: .day, value: 3, to: .now),
                  let when = cal.date(bySettingHour: 19, minute: 30, second: 0, of: day) else { return }
            #if !APPCLIP
            // A place worth sharing that day already: one a day.
            if await ShareNote.has(when) { return }
            #endif
            let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}

// MARK: - Once a day: the evening check-in, and Monday's week
//
// All local, all rescheduled every time you leave the app (logging always ends with leaving it), so each one
// carries today's numbers and a log today takes today's check-in back. Never two on the same day:
// - Evening check-in: at the time you usually log (8:30pm until we know), only on days you haven't logged.
//   Two evenings at most are queued, so if you ignore two in a row Chili goes quiet until the three-day
//   comeback note, then two Sundays, then nothing. A Smart nudges "How was it?" (it names the place) takes that day's check-in back.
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

    static func id(for day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return prefix + "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// A Smart nudges "How was it?" is on its way for today, so the generic check-in stands down.
    static func standDown(today: Date = .now) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(for: today)])
    }

    @MainActor static func schedule(visits: [Visit], spots: Int) {
        guard !AppConfig.demo else { return }
        let center = UNUserNotificationCenter.current()
        // Picked for the Monday it arrives. Never one that's closed, or one you marked Just me: a lock screen isn't private.
        let back = Facts.backTo(visits.filter { !$0.isJustMe }, on: weeks.dateInterval(of: .weekOfYear, for: .now)?.end ?? .now,
                                skip: { ClosedPlaces.shared.isClosed($0) })
        Task {
            let old = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(prefix) || $0.hasPrefix(weekPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard await Notify.allowed else { return }
            let cal = Calendar.current, now = Date.now
            let today = cal.startOfDay(for: now)

            // Monday 9am: last week, rated. Skipped when the 1st's month recap lands the same day.
            var mondayTaken: Date?
            if Notify.enabled(.recap), let week = weeks.dateInterval(of: .weekOfYear, for: now) {
                let monday = week.end
                let these = visits.filter { week.contains($0.visitDate) }
                if !these.isEmpty, cal.component(.day, from: monday) != 1,
                   let when = cal.date(bySettingHour: 9, minute: 0, second: 0, of: monday), when > now {
                    let c = UNMutableNotificationContent()
                    let spotsN = Set(these.map(\.place.id)).count
                    let best = these.filter { !$0.isJustMe }.max { a, b in a.rating.rawValue != b.rating.rawValue ? a.rating.rawValue < b.rating.rawValue : a.visitDate < b.visitDate }
                    c.title = String(localized: "Last week, rated.")
                    var bits = [String(localized: "\(spotsN) spots")]
                    if let best, best.rating.rawValue >= Rating.solid.rawValue { bits.append(String(localized: "Best was \(best.place.name), \(best.rating.word)")) }
                    // How many were somewhere new.
                    let before = Set(visits.filter { $0.visitDate < week.start }.map { Outlet.key($0.place) })
                    let fresh = Set(these.map { Outlet.key($0.place) }).subtracting(before).count
                    if fresh > 0 { bits.append(String(localized: "\(fresh) new to you")) }
                    // One spot you love that's been too long.
                    if let back { bits.append(String(localized: "Due another visit: \(back.name)")) }
                    c.body = bits.joined(separator: ". ") + "."
                    c.sound = .default
                    c.threadIdentifier = "recap"
                    c.userInfo = ["kind": "week"]
                    let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
                    try? await center.add(UNNotificationRequest(identifier: weekPrefix + String(id(for: monday).dropFirst(prefix.count)), content: c, trigger: trigger))
                    mondayTaken = cal.startOfDay(for: monday)
                }
            }

            // Gone quiet after that: two Sunday evenings, about the last place you logged, then nothing more.
            if Notify.enabled(.comeback), let last = visits.filter({ !$0.isJustMe }).max(by: { Facts.newer($1, $0) }) {
                for (i, day) in quietSundays(after: now).enumerated() {
                    guard let when = cal.date(bySettingHour: 19, minute: 30, second: 0, of: day) else { continue }
                    if cal.component(.day, from: day) == 1 && Notify.enabled(.recap) { continue }
                    let c = UNMutableNotificationContent()
                    c.title = i == 0 ? String(localized: "Where did you go after \(last.place.name)?") : String(localized: "Any new favourites?")
                    c.body = i == 0 ? String(localized: "Your last verdict was \(last.rating.word). Add the ones since while you still remember them.")
                        : String(localized: "Think of the last good table, coffee or bar. Ten seconds and it's on your map.")
                    c.sound = .default
                    c.threadIdentifier = "nudges"
                    c.userInfo = ["kind": "checkin"]
                    let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
                    try? await center.add(UNNotificationRequest(identifier: id(for: day), content: c, trigger: trigger))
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
                      let when = cal.date(bySettingHour: h, minute: m, second: 0, of: day) else { continue }
                if offset == 0 && loggedToday { continue }
                if day == mondayTaken { continue }
                #if !APPCLIP
                if await ShareNote.has(day) { continue }
                #endif
                if cal.component(.day, from: day) == 1 && Notify.enabled(.recap) { continue }
                let c = UNMutableNotificationContent()
                let line = lines[(cal.ordinality(of: .day, in: .era, for: day) ?? 0) % lines.count]
                c.title = line.0
                c.body = closeTo(spots).map { String(localized: "\($0) more and you're at \(String($0 + spots)) spots.") + " " + line.1 } ?? line.1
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

    /// The first two Sundays at least five days off, clear of the check-ins and the three-day note. Leaving Chili moves them on,
    /// so only someone who hasn't opened it for most of a week ever gets one.
    static func quietSundays(after now: Date, calendar cal: Calendar = .current) -> [Date] {
        guard let from = cal.date(byAdding: .day, value: 5, to: cal.startOfDay(for: now)),
              let first = (0..<7).lazy.compactMap({ cal.date(byAdding: .day, value: $0, to: from) }).first(where: { cal.component(.weekday, from: $0) == 1 }),
              let second = cal.date(byAdding: .day, value: 7, to: first) else { return [] }
        return [first, second]
    }

    /// Restaurants, cafés and bars, never only meals.
    private static let lines: [(String, String)] = [
        (String(localized: "Anywhere good today?"), String(localized: "Lunch, a coffee or a round of drinks. Log it while it's fresh.")),
        (String(localized: "What was today's spot?"), String(localized: "Ten seconds, and it's on your map for good.")),
        (String(localized: "Out today?"), String(localized: "Give it a verdict before the details go fuzzy.")),
        (String(localized: "Worth remembering?"), String(localized: "The good ones, the Meh ones, the Never agains. Log today's.")),
    ]

    /// How many spots to the next milestone, when it's one or two away.
    private static func closeTo(_ spots: Int) -> Int? {
        guard let next = [10, 25, 50, 100, 250].first(where: { $0 > spots }), next - spots <= 2 else { return nil }
        return next - spots
    }
}
