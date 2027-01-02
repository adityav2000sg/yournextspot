import SwiftUI
import ActivityKit
import UserNotifications
import MapKit
import CoreLocation

// MARK: - Trips: after Directions, Chili asks how it was

@MainActor
final class Trips: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Trips()

    /// A place to log, from tapping a "how was it?" nudge.
    @Published var logPlace: Place?
    /// The day to log it on, when the nudge was about a calendar booking (not today).
    @Published var logDate: Date?
    /// A place to show, from tapping a nudge.
    @Published var showPlace: Place?

    func setUp() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Called when you tap Directions: "How was it?" a couple of hours later, unless you log it first.
    func start(_ place: Place) {
        guard !AppConfig.demo, let json = try? JSONEncoder().encode(place) else { return }
        // Looking up somewhere in another city or country isn't a trip there: no "on your way" and no "how was it?".
        // Within 50 km counts (a long drive across town). If we don't know where you are, we don't guess.
        guard let here = Here.shared.last,
              CLLocation(latitude: here.latitude, longitude: here.longitude)
                .distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)) < 50_000
        else { return }
        // One of the answers to "Where were you?" later on.
        Headed.note(place)
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            // If you never tap "I'm here", ask anyway a couple of hours after you set off.
            guard NudgeBook.may(.howWasIt) else { return }
            NudgeBook.add("nudge-" + place.id, .howWasIt, place: place.id, at: .now.addingTimeInterval(2.5 * 3600))
            let ask = Say.howWas(place.name, friends: Said.names(at: place))
            TripNudge.schedule(title: ask.title, body: ask.body, placeID: place.id, placeJSON: json, after: 2.5 * 3600,
                               attachment: NotificationArt.howWasItArt(place))
        }
        // The old "on your way" Live Activity (builds before 1.3) is gone: clear any still on the Lock Screen.
        endStale()
    }

    /// Takes down any Live Activity left from older builds' trips. The Showdown one is its own type and stays.
    func endStale() {
        for a in Activity<ShowdownAttributes>.activities where a.activityState == .stale { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        // The 1.2 "on your way" one, with its timer: gone, every one of them.
        for a in Activity<TripAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Logged it: no need to ask, and the trip is over.
    func logged(_ place: Place) {
        TripNudge.cancel(placeID: place.id); NudgeBook.remove("nudge-" + place.id)
        NotificationArt.cancelDwell(place.id)
        MorningAfter.cancel(placeID: place.id)
    }

    // Show nudges even with the app open, and open the log screen when tapped.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        // A request, a yes or a tag while Chili is open: Friends and Waiting on you catch up with the banner.
        if let kind = notification.request.content.userInfo["kind"] as? String, kind == "friends" || kind == "outing" {
            Task { @MainActor in await Store.shared.pullFriends(); await OutingStore.shared.load() }
        }
        // Something said in a chat: Friends catches up, and nothing drops over the chat you're reading it in.
        let said = notification.request.content.userInfo["kind"] as? String == "chat" ? notification.request.content.userInfo["friendId"] as? String : nil
        if let said {
            Task { @MainActor in await Chats.shared.load(force: true); if Chats.shared.onScreen == said { await Chats.shared.refresh(said) } }
        }
        // On the main thread, like the answer below.
        DispatchQueue.main.async {
            let reading = said != nil && MainActor.assumeIsolated { Chats.shared.onScreen == said }
            done(reading ? [] : [.banner, .sound])
        }
    }

    // Not the `async` version of this: that one answers iOS off the main thread, and iOS then closes the app
    // ("Call must be made on main thread") whenever an alert is tapped with Chili in the background.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        Task {
            // Waiting for a log to be finished can take minutes: iOS gets its answer now.
            let waits = await OpenLog.unfinished
            if waits { DispatchQueue.main.async(execute: done) }
            await opened(response)
            await LaunchAlert.shared.landed()
            if !waits { DispatchQueue.main.async(execute: done) }
        }
    }

    /// An alert was tapped (or answered from the banner): each kind opens its own page.
    nonisolated private func opened(_ response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let kind = info["kind"] as? String
        let action = response.actionIdentifier
        let note = response.notification.request.identifier
        await MainActor.run { NudgeBook.opened(note) }
        // Answered on the alert itself: the words go, and nothing opens.
        if kind == "chat", action == "reply" {
            let who = response.notification.request.content.title, messageId = info["messageId"] as? String
            if let words = (response as? UNTextInputNotificationResponse)?.userText, let id = info["friendId"] as? String, !id.isEmpty {
                await Chats.shared.answer(words, to: id, name: who, after: messageId)
            }
            return
        }
        // Answers from the banner itself (a verdict, snooze, take me there) open nothing in Chili.
        if !action.hasPrefix("rate-"), action != "snooze", action != "go" { await OpenLog.closed() }
        #if !APPCLIP
        // The end of the free week: what it did and what happens next. Any other alert: Pro isn't brought up on this opening.
        if kind == "trial" { await MainActor.run { ProNudge.shared.tappedAlert() }; return }
        await MainActor.run { ProNudge.shared.take() }
        #endif
        if kind == "trip" || kind == "arrival" {
            let city = info["city"] as? String
            #if !APPCLIP
            // A trip Chili planned there: Trips, where it is.
            if let city, await MainActor.run(body: { BuiltTrips.shared.next?.cities.contains { TripCities.fold($0.name) == TripCities.fold(city) } == true }) {
                await MainActor.run { AppRouter.shared.tab = "trips" }
                return
            }
            #endif
            Task { @MainActor in
                await Social.shared.checkCity(await Here.shared.coordinate(ask: false).map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
                let store = Store.shared
                if Social.shared.trip != nil {
                    Social.shared.showTrip = true
                } else if let city, store.cities.contains(where: { $0.id == city }) {
                    store.cityID = city
                } else {
                    AppRouter.shared.openSearch = true
                }
            }
            return
        }
        // Chilis, comments, crews, lists, the Sunday digest and "just joined": each opens its own screen.
        let title = response.notification.request.content.title
        let sendable = info.reduce(into: [String: String]()) { d, kv in if let k = kv.key as? String, let v = kv.value as? String { d[k] = v } }
        if await MainActor.run(body: { PushRoutes.open(kind: kind, info: sendable, title: title) }) { return }
        // A friend asked you into their Showdown: straight into the game.
        if kind == "showdown", let code = info["code"] as? String, !code.isEmpty {
            await MainActor.run { Showdown.shared.open(code: code) }
            return
        }
        // A friend logged somewhere with you: their invite, to add your own rating.
        if kind == "outing", let id = info["outingId"] as? String, !id.isEmpty {
            await MainActor.run {
                AppRouter.shared.openOuting = OutingRef(id: id)
                Task { await OutingStore.shared.load() }
            }
            return
        }
        #if !APPCLIP
        // Somewhere worth sharing: its card, ready to send.
        if kind == "share", let id = info["visitId"] as? String {
            let spot = info["spot"] as? String ?? ""
            await MainActor.run { ShareNote.open(visitId: id, spot: spot) }
            return
        }
        #endif
        // Somewhere with several places around: the list for that spot, whenever it's tapped and wherever you are by then.
        if kind == "stop", let lat = info["lat"] as? Double, let lng = info["lng"] as? Double {
            let at = (info["at"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? .now
            let area = (info["area"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            await MainActor.run { AppRouter.shared.logStop(Stop(lat: lat, lng: lng, at: at, area: area)) }
            return
        }
        // An older build's evening check-in, still on the lock screen: Log it, which knows where you were or asks.
        if kind == "checkin" {
            await MainActor.run { AppRouter.shared.logNearest() }
            return
        }
        if kind == "recap" || kind == "friends" {
            let mine = info["myVisit"] as? String, five = info["topFive"] != nil
            await MainActor.run { if kind == "recap" { PushRoutes.openRecap(visit: mine, topFive: five) } else { AppRouter.shared.tab = "friends" } }
            return
        }
        guard let b64 = info["place"] as? String, let data = Data(base64Encoded: b64),
              let place = try? JSONDecoder().decode(Place.self, from: data) else {
            if kind == "calendar" { await MainActor.run { AppRouter.shared.openCalendar = true } }
            return
        }
        // A verdict straight from the banner: logged with just the rating, the rest can come later.
        if action.hasPrefix("rate-"), let r = Int(action.dropFirst(5)).flatMap(Rating.init(rawValue:)) {
            let date = kind == "calendar" ? (info["date"] as? Double).map { Date(timeIntervalSince1970: $0) } : nil
            await MainActor.run { Self.quickRate(place, r, on: date ?? .now) }
            return
        }
        if kind == "place" || kind == "friday" || kind == "logged" {
            await MainActor.run { self.showPlace = place }
            return
        }
        if kind == "walk" {
            await MainActor.run {
                switch action {
                case "snooze": WalkPast.shared.snooze(place.id)
                case "go": self.walk(to: place)
                default: self.showPlace = place
                }
            }
            return
        }
        // A calendar booking logs on the booking's date, so it clears from "From your calendar".
        let date = kind == "calendar" ? (info["date"] as? Double).map { Date(timeIntervalSince1970: $0) } : nil
        let from = info["chat"] as? String
        await MainActor.run {
            // Planned in a chat: the question is there, with who went already on it.
            if Chats.isOn, let id = from ?? date.flatMap({ ChatPlans.chat(for: place, on: $0) }), let f = Chats.shared.partner(id) ?? Store.shared.friends.first(where: { $0.id == id }) {
                AppRouter.shared.tab = "friends"; AppRouter.shared.openChat = f
                return
            }
            self.logDate = date; self.logPlace = place
        }
    }

    /// Logs a visit with only its verdict, then says so with a way back in to add photos and dishes.
    @MainActor @discardableResult static func quickRate(_ place: Place, _ r: Rating, on date: Date, notify: Bool = true) -> Visit {
        let store = Store.shared
        let v = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: date,
                      moment: CalendarWatch.shared.moment(for: place, on: date) ?? place.experience.moment(at: date),
                      rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
        _ = store.log(v, rankPosition: nil)
        guard notify else { return v }
        let c = UNMutableNotificationContent()
        c.title = "\(place.name): \(r.word)"
        c.body = String(localized: "It's on your map. Tap to add photos, dishes and who came.")
        c.threadIdentifier = "nudges"
        if let json = try? JSONEncoder().encode(place) { c.userInfo = ["kind": "logged", "place": json.base64EncodedString()] }
        AlertLine.add(UNNotificationRequest(identifier: "logged-\(v.id)", content: c, trigger: nil))
        return v
    }

    /// "Take me there" from a walk-past nudge: walking directions in Maps, and the trip on the Lock Screen.
    func walk(to place: Place) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        item.name = place.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
        start(place)
    }
}

extension Experience {
    /// Light-mode experience colour as 0xRRGGBB, for the Live Activity.
    var hex: UInt32 {
        switch self { case .restaurant: 0xC21E2B; case .coffee: 0xE09A2A; case .bar: 0x6FA80F }   // design-ok: sent to the Live Activity as a number
    }
}

/// Chili was closed and an alert opened it: the launch screen stays until the alert's own page is there underneath.
@MainActor final class LaunchAlert: ObservableObject {
    static let shared = LaunchAlert()
    @Published private(set) var holding = false

    func hold() {
        holding = true
        // Whatever happens to the alert, Chili opens.
        Task { try? await Task.sleep(for: .seconds(2)); release() }
    }
    func landed() async {
        guard holding else { return }
        try? await Task.sleep(for: .milliseconds(300))   // the page is put in place first
        release()
    }
    private func release() { if holding { withAnimation(Weight.fade) { holding = false } } }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PhoneCheck.configure()
        Diagnostics.start()
        MainActor.assumeIsolated {
            Trips.shared.setUp()
            NotificationArt.registerCategories()
            WalkPast.shared.wake()
            FriendWatch.register()
            Task { await FriendAlertsRow.learn() }
            Pro.shared.start()
        }
        return true
    }

    /// Opened from an alert: known here, before the first frame, so Home isn't shown on the way to what the alert is about.
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if options.notificationResponse != nil { MainActor.assumeIsolated { LaunchAlert.shared.hold() } }
        return UISceneConfiguration(name: nil, sessionRole: session.role)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.received(deviceToken)
    }
}
