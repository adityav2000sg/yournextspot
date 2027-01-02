import SwiftUI
import BackgroundTasks
import UserNotifications
import CoreLocation

// MARK: - House rules for every notification Chili sends

/// Every kind of notification, each with its own switch in Profile > Notifications.
enum NotifyKind: String, CaseIterable, Identifiable {
    case arrival, walkPast, favourites, table, howWasIt, friends, recap, share, lastCall
    var id: String { rawValue }

    var title: String {
        switch self {
        case .arrival: String(localized: "Landing somewhere new")
        case .walkPast: String(localized: "Walking past your hit list")
        case .favourites: String(localized: "Old favourites when you're away")
        case .table: String(localized: "Before a table")
        case .howWasIt: String(localized: "How was it?")
        case .friends: String(localized: "Friends")
        case .recap: String(localized: "Your best of the month")
        case .share: String(localized: "Worth sharing")
        case .lastCall: String(localized: "Hot Takes last call")
        }
    }
    var detail: String {
        switch self {
        case .arrival: String(localized: "Your spots and your friends' picks when you land in another city.")
        case .walkPast: String(localized: "A heads-up when you're steps from a spot you saved.")
        case .favourites: String(localized: "Places you loved, when you're back in their city after a while.")
        case .table: String(localized: "Two hours before a booking in your calendar, when you've been before or a friend left a note.")
        case .howWasIt: String(localized: "A nudge to rate a spot after you've been: after Directions, a booking in your calendar, or a visit, if alerts can use your location.")
        case .friends: String(localized: "Requests, yeses, a friend raving about somewhere you haven't been, and spots you both want.")
        case .recap: String(localized: "On the 1st: the place you loved most last month.")
        case .share: String(localized: "Once a week at most: a place you loved, its card ready to send. Never one you kept to yourself.")
        case .lastCall: String(localized: "30 December: your Hot Takes go away on the 31st.")
        }
    }
}

/// The alerts inside Friends, each with its own switch. The server keeps to them (PUT /me/push, `kinds`).
enum FriendAlert: String, CaseIterable, Identifiable {
    case requests, messages, likes, comments, showdowns, lists, tab
    var id: String { rawValue }
    var title: String {
        switch self {
        case .requests: String(localized: "Friend requests")
        case .messages: String(localized: "Messages")
        case .likes: String(localized: "Likes")
        case .comments: String(localized: "Comments")
        case .showdowns: String(localized: "Invites to pick a place together")
        case .lists: String(localized: "Shared lists")
        case .tab: String(localized: "The tab")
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

    /// One a day at most (one a week for Chili's own ideas, NudgeRules), never at night, and only kinds you've left on. "How was it?" is exempt from the daily
    /// limit and the quiet hours (it follows something you just did). A friend request (or a yes to yours) skips the
    /// daily limit too, since someone is waiting on you, but still keeps to the quiet hours.
    @MainActor static func mayPost(_ k: NotifyKind, at date: Date = .now, request: Bool = false) -> Bool {
        guard NudgeBook.may(k, at: date) else { return false }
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
        case 10: String(localized: "You've logged 10 spots.")
        case 25: String(localized: "You've logged 25 spots.")
        case 50: String(localized: "You've logged 50 spots.")
        case 100: String(localized: "You've logged 100 spots.")
        case 250: String(localized: "You've logged 250 spots.")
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
        AlertLine.remove([id]); NudgeBook.remove(id)
        // Older builds' single-id note, if it's this month's: replaced below, so it doesn't arrive twice.
        Task {
            let old = await center.pendingNotificationRequests().filter {
                $0.identifier == legacyID && ((($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()) ?? .distantPast) >= nextMonth
            }
            if !old.isEmpty { AlertLine.remove([legacyID]) }
        }
        guard Notify.enabled(.recap) else { return }
        let this = visits.filter { month.contains($0.visitDate) }
        // On 1 December the month note makes way for the year's Hot Takes, once there's a year worth recapping.
        let year = cal.component(.year, from: month.start)
        let yearSpots = Facts.spots(visits.filter { $0.year == year }).count
        let hotTakes = cal.component(.month, from: month.start) == 11 && yearSpots >= 3
        guard !this.isEmpty || hotTakes else { return }
        let c = UNMutableNotificationContent()
        // December makes way for the New Year note the server sends that morning.
        let best = Said.loved(this).first
        let december = cal.component(.month, from: month.start) == 12
        if let best, !december {
            c.say(Say.month(month.start.formatted(.dateTime.month(.wide)), best: best.place.name, day: best.visitDate.formatted(.dateTime.day().month(.wide)),
                             who: Said.with(best), spots: Facts.spots(this).count))
        }
        // The year's Hot Takes and top five come round once: they don't wait for a week with room.
        var yearly = hotTakes
        var opens: [String: String] = december || hotTakes ? [:] : best.map { ["myVisit": $0.id] } ?? [:]
        if hotTakes {
            c.title = String(localized: "Your \(WrappedData.title(year)) are ready")
            c.body = String(localized: "You went to \(yearSpots) spots this year.")
        }
        // On 1 November it's the year's top five, when countries have bests to put head to head.
        if cal.component(.month, from: month.start) == 10, Experience.allCases.contains(where: { !YearFinal.run($0, store: .shared).over }) {
            c.title = String(localized: "Time to pick your \(String(year)) top five.")
            c.body = String(localized: "Your best from each country, head to head.")
            yearly = true
            opens = ["topFive": "1"]
        }
        guard !c.title.isEmpty else { return }
        c.sound = .default
        c.threadIdentifier = "recap"
        opens["kind"] = "recap"
        c.userInfo = opens
        guard let when = cal.date(bySettingHour: 10, minute: 0, second: 0, of: nextMonth), yearly || NudgeBook.may(.recap, at: when) else { return }
        NudgeBook.add(id, .recap, place: yearly ? nil : best?.place.id, at: when)
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        AlertLine.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
}

// MARK: - Hot Takes last call (local, rescheduled every time you leave the app)

enum WeekNotes {
    private static let lastCallID = "chili-hottakes-lastcall"

    @MainActor static func schedule(store: Store) {
        guard !AppConfig.demo else { return }
        AlertLine.remove([lastCallID])
        let cal = Calendar.current

        // Hot Takes last call: 30 December at 6pm, only when this year's Hot Takes are ready.
        let year = Facts.thisYear
        let ready = store.visits.filter { $0.year == year }.count >= 3
        if Notify.enabled(.lastCall), ready,
           let when = cal.date(from: DateComponents(year: year, month: 12, day: 30, hour: 18)), when > .now {
            let c = UNMutableNotificationContent()
            c.title = String(localized: "Your \(WrappedData.title(year)) are up until 31 December")
            c.body = String(localized: "They go away tomorrow night. Watch them once more, or send them to someone.")
            c.sound = .default
            c.threadIdentifier = "recap"
            c.userInfo = ["kind": "recap"]
            let t = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
            AlertLine.add(UNNotificationRequest(identifier: lastCallID, content: c, trigger: t))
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
                #if !APPCLIP
                OutNow.tidy()
                #endif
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
        // Only promise their places when there are some to see: `spots` is missing for somebody who keeps theirs private.
        let shown = new.allSatisfy { ($0.spots ?? 0) > 0 }
        if new.count > 1 {
            store.banner = shown ? String(localized: "\(name) and \(new.count - 1) more are now your friends. Go see where they've been.")
                                 : String(localized: "\(name) and \(new.count - 1) more are now your friends.")
        } else if (s.outgoing ?? []).contains(f.id) {
            store.banner = shown && Session.shared.user?.shareVisits == true ? String(localized: "\(name) accepted your friend request. You can see each other's spots now.")
                                                                              : String(localized: "\(name) accepted your friend request.")
        } else {
            store.banner = shown ? String(localized: "\(name) added you on Chili. Go see where they've been.") : String(localized: "\(name) added you on Chili")
        }
    }

    static func check() async {
        guard !AppConfig.demo, API.token != nil else { return }
        let store = Store.shared, social = Social.shared
        TableTonight.recheck()
        NudgeBook.settle()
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
                c.body = String(localized: "You can see each other's spots now.")
            } else if let f = addedYou {
                c.title = String(localized: "\(first(f.name)) added you on Chili")
                c.body = String(localized: "You're friends now. You can see where they've been.")
            }
            let trigger = when.map { UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0), repeats: false) }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "friends-\(UUID().uuidString.prefix(6))", content: c, trigger: trigger))
            return
        }
        guard Notify.mayPost(.friends) else { return }
        // A friend's visit is said by the server, a little after they log it, when it can reach this phone.
        let visits = Push.live ? [] : store.friendVisits
        if let v = visits.first(where: { !s.feed.contains($0.id) && $0.sealed != true && hitList.contains($0.place.id) }) {
            c.say(Say.friendWent(first(v.friend.name), to: v.place.name, yesterday: Calendar.current.isDateInYesterday(v.visitDate), verdict: v.rating.word,
                                 note: Said.note(v)))
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(v.place))?.base64EncodedString() ?? ""]
        } else if let m = social.bothWant.first(where: { !s.matches.contains($0.id) }) {
            c.say(Say.bothWant(m.friends.first?.first, m.place.name, kind: Said.kind(m.place.experience), area: m.place.area))
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(m.place.place))?.base64EncodedString() ?? ""]
        } else if let v = visits.first(where: { v in
            !s.feed.contains(v.id) && v.sealed != true && v.rating.rawValue >= Rating.goBack.rawValue && store.visits(at: v.place).isEmpty
                && Social.home(store).map { CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: CLLocation(latitude: v.place.lat, longitude: v.place.lng)) < 50_000 } ?? true
        }) {
            // A friend loved somewhere near you that you haven't been to.
            c.say(Say.friendLoved(first(v.friend.name), v.place.name, obsessed: v.rating == .obsessed, kind: Said.kind(v.place.experience), area: v.place.area,
                                  note: Said.note(v)))
            c.userInfo = ["kind": "walk", "place": (try? JSONEncoder().encode(v.place))?.base64EncodedString() ?? ""]
        } else {
            return
        }
        let id = "friends-\(UUID().uuidString.prefix(6))"
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
        NudgeBook.add(id, .friends)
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
                .foregroundStyle(Ember.link)
            }
            // Before a table reads the calendar: with no way to it, the switch would do nothing.
            ForEach(NotifyKind.allCases.filter { $0 != .walkPast && ($0 != .table || FreeRules.calendar) }) { k in
                Toggle(isOn: Binding(get: { on[k] ?? true }, set: { on[k] = $0; Notify.set(k, $0); if !$0 { NudgeBook.off(k) }; if k == .friends { Task { await Push.upload() } } })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(k.title)
                        Text(k.detail).font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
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
            Text("About one a week from Chili, plus news from friends, your bookings, a new city and how it was. A kind you leave alone goes quiet by itself.")
        }
        .task(id: phase) { off = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }
}

// MARK: - The morning after a booking

/// A calendar booking you haven't logged by the next morning: "How was X last night?" at 9:30, opening the log on
/// the booking's date. Logging the place takes it back.
enum MorningAfter {
    @MainActor static func schedule(place: Place, json: Data, booked: Date, ended: Date, booking: String, chat: String? = nil) {
        let id = "morning-" + place.id
        guard NudgeBook.may(.howWasIt) else { return }
        let cal = Calendar.current
        guard let nextDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ended)),
              let when = cal.date(bySettingHour: 9, minute: 30, second: 0, of: nextDay), when > .now else { return }
        let c = UNMutableNotificationContent()
        let hour = cal.component(.hour, from: booked)
        c.say(Say.howWas(place.name, hour >= 17 ? .lastNight : hour >= 11 ? .yesterday : .yesterdayMorning, friends: Said.names(at: place)))
        c.categoryIdentifier = TripNudge.category
        c.sound = .default
        c.threadIdentifier = "nudges"
        c.userInfo = ["kind": "calendar", "place": json.base64EncodedString(), "date": booked.timeIntervalSince1970, "booking": booking]
        // Planned in a chat: a tap opens that chat, where the question already has whoever went on it.
        if let chat { c.userInfo["chat"] = chat }
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        AlertLine.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
        NudgeBook.add(id, .howWasIt, place: place.id, at: when)
    }

    @MainActor static func cancel(placeID: String) {
        AlertLine.remove(["morning-" + placeID]); NudgeBook.remove("morning-" + placeID)
    }
}
