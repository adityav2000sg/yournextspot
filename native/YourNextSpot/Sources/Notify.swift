import SwiftUI
import BackgroundTasks
import UserNotifications
import CoreLocation

// MARK: - House rules for every notification Chili sends

/// Every kind of notification, each with its own switch in Profile > Notifications.
enum NotifyKind: String, CaseIterable, Identifiable {
    case arrival, walkPast, favourites, howWasIt, checkIn, friends, recap, comeback, fridayPlan, share, lastCall
    var id: String { rawValue }

    var title: String {
        switch self {
        case .arrival: String(localized: "Landing somewhere new")
        case .walkPast: String(localized: "Walking past your hit list")
        case .favourites: String(localized: "Old favourites when you're away")
        case .howWasIt: String(localized: "How was it?")
        case .checkIn: String(localized: "Evening check-in")
        case .friends: String(localized: "Friends")
        case .recap: String(localized: "Your week and month, rated")
        case .comeback: String(localized: "Gone-quiet reminders")
        case .fridayPlan: String(localized: "Friday plan")
        case .share: String(localized: "Worth sharing")
        case .lastCall: String(localized: "Hot Takes last call")
        }
    }
    var detail: String {
        switch self {
        case .arrival: String(localized: "Your spots and your friends' picks when you land in another city.")
        case .walkPast: String(localized: "A heads-up when you're steps from a spot you saved.")
        case .favourites: String(localized: "Places you loved, when you're back in their city after a while.")
        case .howWasIt: String(localized: "A nudge to rate a spot after you've been: after Directions, a booking in your calendar, or a visit (with Smart nudges on).")
        case .friends: String(localized: "Requests, yeses, a friend raving about somewhere you haven't been, and spots you both want.")
        case .checkIn: String(localized: "Once a day around when you usually log, only on days you haven't.")
        case .recap: String(localized: "Mondays: last week in one line. On the 1st: last month in numbers.")
        case .comeback: String(localized: "If you haven't logged anything for a few days.")
        case .fridayPlan: String(localized: "Fridays at 5pm: a spot from your hit list for tonight.")
        case .share: String(localized: "Once a week at most: a place you loved, its card ready to send. Never one you kept to yourself.")
        case .lastCall: String(localized: "30 December: your Hot Takes go away on the 31st.")
        }
    }
}

/// The alerts inside Friends, each with its own switch. The server keeps to them (PUT /me/push, `kinds`).
enum FriendAlert: String, CaseIterable, Identifiable {
    case requests, likes, comments, showdowns, lists
    var id: String { rawValue }
    var title: String {
        switch self {
        case .requests: String(localized: "Friend requests")
        case .likes: String(localized: "Likes")
        case .comments: String(localized: "Comments")
        case .showdowns: String(localized: "Showdown invites")
        case .lists: String(localized: "Shared lists")
        }
    }
    var on: Bool { UserDefaults.standard.object(forKey: "notify-friends-" + rawValue) as? Bool ?? true }
    func set(_ on: Bool) { UserDefaults.standard.set(on, forKey: "notify-friends-" + rawValue) }
}

enum Notify {
    private static let d = UserDefaults.standard

    static func enabled(_ k: NotifyKind) -> Bool { d.object(forKey: "notify-" + k.rawValue) as? Bool ?? true }
    static func set(_ k: NotifyKind, _ on: Bool) { d.set(on, forKey: "notify-" + k.rawValue) }

    /// Quiet from 10pm to 8am.
    static func quiet(_ date: Date = .now) -> Bool {
        let h = Calendar.current.component(.hour, from: date)
        return h >= 22 || h < 8
    }

    /// One a day at most, never at night, and only kinds you've left on. "How was it?" is exempt from the daily
    /// limit and the quiet hours (it follows something you just did). A friend request (or a yes to yours) skips the
    /// daily limit too, since someone is waiting on you, but still keeps to the quiet hours.
    static func mayPost(_ k: NotifyKind, at date: Date = .now, request: Bool = false) -> Bool {
        guard enabled(k) else { return false }
        if k == .howWasIt { return true }
        if quiet(date) { return false }
        if request { return true }
        if let last = d.object(forKey: "notify-last") as? Date, Calendar.current.isDate(last, inSameDayAs: date) { return false }
        return true
    }

    static func didPost(_ k: NotifyKind, at date: Date = .now) {
        if k != .howWasIt { d.set(date, forKey: "notify-last") }
    }

    /// The next 8am, for things that happen in the middle of the night (landing at 5am, say).
    static func nextMorning(after date: Date = .now) -> Date {
        let cal = Calendar.current
        let today8 = cal.date(bySettingHour: 8, minute: 5, second: 0, of: date) ?? date
        return today8 > date ? today8 : cal.date(byAdding: .day, value: 1, to: today8) ?? date
    }

    static var allowed: Bool {
        get async {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        }
    }
}

// MARK: - Milestones (shown on the moment after you log, not as a notification: you're already in the app)

enum Milestone {
    static func line(_ spots: Int) -> String? {
        switch spots {
        case 10: String(localized: "Double digits. You're getting good at this.")
        case 25: String(localized: "25 spots. Friends should be asking you by now.")
        case 50: String(localized: "50 spots. You're officially the friend people ask.")
        case 100: String(localized: "100 spots. Certified local legend.")
        case 250: String(localized: "250 spots. Should we be paying you?")
        default: nil
        }
    }
}

// MARK: - Your month, rated (local, scheduled for the 1st at 10am)

enum MonthRecap {
    private static let legacyID = "chili-recap"

    /// Rescheduled every time you leave the app, so it always carries this month's final numbers.
    @MainActor static func schedule(visits: [Visit]) {
        guard !AppConfig.demo else { return }
        let center = UNUserNotificationCenter.current()
        let cal = Facts.calendar
        guard let month = cal.dateInterval(of: .month, for: .now),
              let nextMonth = cal.date(byAdding: .month, value: 1, to: month.start) else { return }
        // Each month's note has its own id. Opening the app on the 1st before 10am used to cancel last month's
        // note (same id) and then find nothing new to say, so that month's recap never came.
        let id = "chili-recap-\(cal.component(.year, from: month.start))-\(cal.component(.month, from: month.start))"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        // Older builds' single-id note, if it's this month's: replaced below, so it doesn't arrive twice.
        Task {
            let old = await center.pendingNotificationRequests().filter {
                $0.identifier == legacyID && ((($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()) ?? .distantPast) >= nextMonth
            }
            if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: [legacyID]) }
        }
        guard Notify.enabled(.recap) else { return }
        let this = visits.filter { month.contains($0.visitDate) }
        // On 1 December the month note makes way for the year's Hot Takes, once there's a year worth recapping.
        let year = cal.component(.year, from: month.start)
        let yearSpots = Facts.spots(visits.filter { $0.year == year }).count
        let hotTakes = cal.component(.month, from: month.start) == 11 && yearSpots >= 3
        guard !this.isEmpty || hotTakes else { return }
        let before = visits.filter { $0.visitDate < month.start }
        let spots = Facts.spots(this).count
        let (y, m) = (year, cal.component(.month, from: month.start)), newPlaces = YearGoal.firsts(visits).filter { $0.isIn(year: y, month: m) }.count
        let newAreas = Set(Facts.areas(this).map(\.key)).subtracting(Facts.areas(before).map(\.key)).count
        let obsessed = this.filter { $0.rating == .obsessed }.count
        let never = this.filter { $0.rating == .never }.count

        var parts = [String(localized: "\(spots) spots")]
        if newAreas > 0 { parts.append(String(localized: "\(newAreas) new areas")) }
        else if newPlaces > 0 { parts.append(String(localized: "\(newPlaces) new")) }
        if never > 0 { parts.append(never == 1 ? String(localized: "one Never again") : String(localized: "\(never) Never agains")) }
        else if obsessed > 0 { parts.append(obsessed == 1 ? String(localized: "one Obsessed") : String(localized: "\(obsessed) Obsesseds")) }
        let name = month.start.formatted(.dateTime.month(.wide))

        let c = UNMutableNotificationContent()
        c.title = String(localized: "\(name), rated.")
        c.body = String(localized: "\(parts.joined(separator: ", ")). See your month.")
        if hotTakes {
            c.title = String(localized: "\(WrappedData.title(year)) are in.")
            c.body = String(localized: "\(yearSpots) spots, one year. Pull up a chair.")
        }
        // On 1 November it's the year's top five, when countries have bests to put head to head.
        if cal.component(.month, from: month.start) == 10, Experience.allCases.contains(where: { !YearFinal.run($0, store: .shared).over }) {
            c.title = String(localized: "Time to pick your \(String(year)) top five.")
            c.body = String(localized: "Your best from each country, head to head.")
        }
        c.sound = .default
        c.threadIdentifier = "recap"
        c.userInfo = ["kind": "recap"]
        guard let when = cal.date(bySettingHour: 10, minute: 0, second: 0, of: nextMonth) else { return }
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
}

// MARK: - Friday plan and Hot Takes last call (local, rescheduled every time you leave the app)

/// Both are scheduled ahead, so the one-a-day limit is kept by never landing on a day that already has one of
/// Chili's scheduled notes (the 1st's recap), and both sit outside the quiet hours.
enum WeekNotes {
    private static let fridayID = "chili-friday-plan"
    private static let lastCallID = "chili-hottakes-lastcall"

    @MainActor static func schedule(store: Store) {
        guard !AppConfig.demo else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [fridayID, lastCallID])
        let cal = Calendar.current

        // Friday plan: the next Friday at 5pm, only with something on the hit list in your city that's still open.
        let near = store.cityWants.filter { !ClosedPlaces.shared.isClosed($0) }
        if Notify.enabled(.fridayPlan), let pick = near.first,
           let friday = cal.nextDate(after: .now, matching: DateComponents(hour: 17, minute: 0, weekday: 6), matchingPolicy: .nextTime),
           cal.component(.day, from: friday) != 1 {
            let c = UNMutableNotificationContent()
            let more = near.count - 1
            c.title = String(localized: "Friday plan: \(pick.name)?")
            c.body = more > 0 ? String(localized: "It's been on your hit list a while. \(more) more if it's not the night for it.") : String(localized: "It's been on your hit list a while. Tonight could be the night.")
            c.sound = .default
            c.threadIdentifier = "plans"
            if let data = try? JSONEncoder().encode(pick) { c.userInfo = ["kind": "friday", "place": data.base64EncodedString()] }
            let t = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: friday), repeats: false)
            center.add(UNNotificationRequest(identifier: fridayID, content: c, trigger: t))
        }

        // Hot Takes last call: 30 December at 6pm, only when this year's Hot Takes are ready.
        let year = Facts.thisYear
        let ready = store.visits.filter { $0.year == year }.count >= 3
        if Notify.enabled(.lastCall), ready,
           let when = cal.date(from: DateComponents(year: year, month: 12, day: 30, hour: 18)), when > .now {
            let c = UNMutableNotificationContent()
            c.title = String(localized: "Last call for \(WrappedData.title(year))")
            c.body = String(localized: "They go away tomorrow night. Watch them once more, or send them to someone.")
            c.sound = .default
            c.threadIdentifier = "recap"
            c.userInfo = ["kind": "recap"]
            let t = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
            center.add(UNNotificationRequest(identifier: lastCallID, content: c, trigger: t))
        }
    }
}

// MARK: - Friends, checked in the background a few times a day

/// iOS wakes Chili now and then (more often the more you use it). We look for new friends, requests,
/// shared saves and friends rating your hit list, and send at most one notification. Things you've already
/// seen in the app never come back as a notification.
@MainActor
enum FriendWatch {
    static let taskID = "com.adityavaidya.chili.refresh"
    private static let d = UserDefaults.standard

    static func register() {
        #if APPCLIP
        return
        #else
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            let work = Task { @MainActor in
                await FriendWatch.check()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
            Task { @MainActor in FriendWatch.schedule() }
        }
        #endif
    }

    static func schedule() {
        #if APPCLIP
        return
        #else
        let r = BGAppRefreshTaskRequest(identifier: taskID)
        r.earliestBeginDate = Date.now.addingTimeInterval(3 * 3600)
        try? BGTaskScheduler.shared.submit(r)
        #endif
    }

    private struct Seen: Codable {
        var friends: Set<String> = []
        var incoming: Set<String> = []
        var outgoing: Set<String>? = []
        var matches: Set<String> = []
        var feed: Set<String> = []
        /// Shared-visit tags already told about (newer builds).
        var invites: Set<String>? = []
        var primed = false
    }

    private static var seen: Seen {
        get { d.data(forKey: "friend-watch").flatMap { try? JSONDecoder().decode(Seen.self, from: $0) } ?? Seen() }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "friend-watch") }
    }

    /// While the app is open, everything on screen counts as seen.
    static func markSeen(store: Store, social: Social) {
        var s = seen
        s.friends = Set(store.friends.map(\.id))
        s.incoming = Set(store.incoming.map(\.id))
        s.outgoing = Set(store.outgoing.map(\.id))
        s.matches = Set(social.bothWant.map(\.id))
        s.feed = Set(store.friendVisits.map(\.id))
        s.invites = (s.invites ?? []).union(OutingStore.shared.invites.map(\.id))
        s.primed = true
        seen = s
    }

    /// Opening the app: anyone who became your friend while it was closed (your invite link, a yes) gets a line at
    /// the top, so it never happens silently.
    @MainActor static func announce(store: Store) {
        let s = seen
        guard s.primed else { return }
        let new = store.friends.filter { !s.friends.contains($0.id) }
        guard let f = new.first else { return }
        let name = first(f.name)
        if new.count > 1 {
            store.banner = String(localized: "\(name) and \(new.count - 1) more are now your friends. Go see where they've been.")
        } else if (s.outgoing ?? []).contains(f.id) {
            store.banner = String(localized: "\(name) said yes. Your maps just got bigger.")
        } else {
            store.banner = String(localized: "\(name) added you on Chili. Go see where they've been.")
        }
    }

    static func check() async {
        guard !AppConfig.demo, API.token != nil else { return }
        let store = Store.shared, social = Social.shared
        await store.pullFriends()
        await social.refresh()
        let s = seen
        defer { markSeen(store: store, social: social) }
        guard s.primed, await Notify.allowed else { return }

        let c = UNMutableNotificationContent()
        c.sound = .default
        c.threadIdentifier = "friends"
        c.userInfo = ["kind": "friends"]
        let hitList = Set(store.wantToGo.map(\.id))
        // Tagged on a friend's visit in the last week, and the server couldn't push it: said here, like a request.
        await OutingStore.shared.load()
        let weekAgo = Date.now.addingTimeInterval(-7 * 86400)
        if !Push.live, let o = OutingStore.shared.invites.first(where: {
            !(s.invites ?? []).contains($0.id) && !OutingInviteNudge.wasOpened($0.id) && !$0.accepted && $0.visitDate > weekAgo
        }) {
            let when: Date? = Notify.quiet() ? Notify.nextMorning() : nil
            if Notify.mayPost(.friends, at: when ?? .now, request: true) {
                c.title = String(localized: "\(o.inviterName) logged \(o.place.name) with you")
                c.body = String(localized: "Were you there? Say yes, then rate it if you like.")
                c.threadIdentifier = "outings"
                c.userInfo = ["kind": "outing", "outingId": o.id]
                let trigger = when.map { UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0), repeats: false) }
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "outing-\(o.id)", content: c, trigger: trigger))
                return
            }
        }
        // Someone's waiting on you, said yes to you, or added you through your invite link (a friend at once, with
        // nothing for you to accept): these skip the one-a-day limit. When the server pushes them itself
        // (Push.live), they've been said already, so we go on to the rest instead of saying them twice.
        let newRequest = store.incoming.first { !s.incoming.contains($0.id) }
        let saidYes = store.friends.first { (s.outgoing ?? []).contains($0.id) }
        let addedYou = store.friends.first { !s.friends.contains($0.id) && !(s.outgoing ?? []).contains($0.id) && !s.incoming.contains($0.id) }
        if newRequest != nil || saidYes != nil || addedYou != nil, !Push.live, FriendAlert.requests.on {
            // Found at 2am: it's said at 8 instead of being lost.
            let when: Date? = Notify.quiet() ? Notify.nextMorning() : nil
            guard Notify.mayPost(.friends, at: when ?? .now, request: true) else { return }
            if let r = newRequest {
                c.title = String(localized: "\(first(r.name)) wants to be friends on Chili")
                c.body = String(localized: "Say yes and you'll see each other's spots.")
                c.userInfo = ["kind": "friends", "event": "request"]   // the tap opens the request, whatever the language
            } else if let f = saidYes {
                c.title = String(localized: "\(first(f.name)) said yes. See their spots.")
                c.body = String(localized: "Your maps just got bigger.")
            } else if let f = addedYou {
                c.title = String(localized: "\(first(f.name)) added you on Chili")
                c.body = String(localized: "Your maps are officially an item. Go and see where they've been.")
            }
            let trigger = when.map { UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0), repeats: false) }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "friends-\(UUID().uuidString.prefix(6))", content: c, trigger: trigger))
            return
        }
        guard Notify.mayPost(.friends) else { return }
        if let v = store.friendVisits.first(where: { !s.feed.contains($0.id) && hitList.contains($0.place.id) }) {
            c.title = String(localized: "\(first(v.friend.name)) went to \(v.place.name)")
            c.body = String(localized: "And called it \(v.rating.word). It's on your hit list. Your move.")
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(v.place))?.base64EncodedString() ?? ""]
        } else if let m = social.bothWant.first(where: { !s.matches.contains($0.id) }) {
            c.title = m.friends.first.map { String(localized: "You and \($0.first) both want to try \(m.place.name)") }
                ?? String(localized: "You and a friend both want to try \(m.place.name)")
            c.body = String(localized: "That's not a coincidence, that's a reservation.")
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(m.place.place))?.base64EncodedString() ?? ""]
        } else if let v = store.friendVisits.first(where: { v in
            !s.feed.contains(v.id) && v.rating.rawValue >= Rating.goBack.rawValue && store.visits(at: v.place).isEmpty
                && Social.home(store).map { CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: CLLocation(latitude: v.place.lat, longitude: v.place.lng)) < 50_000 } ?? true
        }) {
            // A friend loved somewhere near you that you haven't been to.
            c.title = v.rating == .obsessed ? String(localized: "\(first(v.friend.name)) is obsessed with \(v.place.name)") : String(localized: "\(first(v.friend.name)) would go back to \(v.place.name)")
            c.body = String(localized: "You haven't been. That's fixable.")
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(v.place))?.base64EncodedString() ?? ""]
        } else {
            return
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "friends-\(UUID().uuidString.prefix(6))", content: c, trigger: nil))
        Notify.didPost(.friends)
    }

    private static func first(_ name: String) -> String { FirstName.of(name) }
}

// MARK: - Profile > Notifications

struct NotificationSettings: View {
    @State private var on: [NotifyKind: Bool] = Dictionary(uniqueKeysWithValues: NotifyKind.allCases.map { ($0, Notify.enabled($0)) })
    @State private var alerts: [FriendAlert: Bool] = Dictionary(uniqueKeysWithValues: FriendAlert.allCases.map { ($0, $0.on) })
    /// Off for all of Chili in the iPhone's settings: the switches below can't do anything until that's changed.
    @State private var off = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    var body: some View {
        Section {
            if off {
                Button("Turned off. Tap to allow it in Settings") {
                    if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
                }
                .foregroundStyle(Theme.primaryText)
            }
            ForEach(NotifyKind.allCases.filter { $0 != .walkPast }) { k in
                Toggle(isOn: Binding(get: { on[k] ?? true }, set: { on[k] = $0; Notify.set(k, $0); if k == .friends { Task { await Push.upload() } } })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(k.title)
                        Text(k.detail).font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                    .padding(.vertical, 8)
                }
                .tint(Ember.ember)
                // What's in Friends, one by one.
                if k == .friends, on[k] ?? true {
                    ForEach(FriendAlert.allCases) { a in
                        Toggle(a.title, isOn: Binding(get: { alerts[a] ?? true }, set: { alerts[a] = $0; a.set($0); Task { await Push.upload() } }))
                            .tint(Ember.ember)
                            .padding(.leading, 20)
                    }
                }
            }
        } header: { Text("Notifications") } footer: {
            Text("At most one a day, and never between 10pm and 8am (except How was it?).")
        }
        .task(id: phase) { off = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }
}

// MARK: - The morning after a booking

/// A calendar booking you haven't logged by the next morning: "How was X last night?" at 9:30, opening the log on
/// the booking's date. Logging the place takes it back.
enum MorningAfter {
    static func schedule(place: Place, json: Data, booked: Date, ended: Date, booking: String) {
        guard Notify.enabled(.howWasIt) else { return }
        let cal = Calendar.current
        guard let nextDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ended)),
              let when = cal.date(bySettingHour: 9, minute: 30, second: 0, of: nextDay), when > .now else { return }
        let c = UNMutableNotificationContent()
        let hour = cal.component(.hour, from: booked)
        c.title = hour >= 17 ? String(localized: "How was \(place.name) last night?")
            : hour >= 11 ? String(localized: "How was \(place.name) yesterday?") : String(localized: "How was \(place.name) yesterday morning?")
        c.body = String(localized: "Give it a verdict before the details go fuzzy.")
        c.sound = .default
        c.threadIdentifier = "nudges"
        c.userInfo = ["kind": "calendar", "place": json.base64EncodedString(), "date": booked.timeIntervalSince1970, "booking": booking]
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "morning-" + place.id, content: c, trigger: trigger))
    }

    static func cancel(placeID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["morning-" + placeID])
    }
}
