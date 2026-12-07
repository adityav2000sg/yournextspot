import SwiftUI
import ActivityKit
import UserNotifications
import MapKit
import CoreLocation

// MARK: - Trips: Directions starts a Live Activity; afterwards Chili asks how it was

@MainActor
final class Trips: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Trips()

    /// A place to log, from tapping a "how was it?" nudge.
    @Published var logPlace: Place?
    /// The day to log it on, when the nudge was about a calendar booking (not today).
    @Published var logDate: Date?
    /// A place to show, from tapping the Live Activity.
    @Published var showPlace: Place?

    func setUp() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Called when you tap Directions. Starts the Live Activity and sets a fallback nudge.
    func start(_ place: Place) {
        guard !AppConfig.demo, let json = try? JSONEncoder().encode(place) else { return }
        // Looking up somewhere in another city or country isn't a trip there: no "on your way" and no "how was it?".
        // Within 50 km counts (a long drive across town). If we don't know where you are, we don't guess.
        guard let here = Here.shared.last,
              CLLocation(latitude: here.latitude, longitude: here.longitude)
                .distance(from: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)) < 50_000
        else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            // If you never tap "I'm here", ask anyway a couple of hours after you set off.
            guard Notify.enabled(.howWasIt) else { return }
            TripNudge.schedule(name: place.name, placeID: place.id, placeJSON: json, after: 2.5 * 3600,
                               attachment: NotificationArt.howWasItArt(place))
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for a in Activity<TripAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        let attrs = TripAttributes(placeID: place.id, name: place.name, area: place.area, experience: place.experience.rawValue,
                                   colour: place.experience.hex, placeJSON: json)
        _ = try? Activity.request(attributes: attrs,
                                  content: ActivityContent(state: .init(arrived: nil), staleDate: Date.now.addingTimeInterval(4 * 3600)),
                                  pushType: nil)
    }

    /// A trip you never logged or ended: once it's gone stale (4 hours), take it off the Lock Screen.
    func endStale() {
        for a in Activity<TripAttributes>.activities where (a.content.staleDate ?? .distantFuture) < .now {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Logged it: no need to ask, and the trip is over.
    func logged(_ place: Place) {
        TripNudge.cancel(placeID: place.id)
        NotificationArt.cancelDwell(place.id)
        for a in Activity<TripAttributes>.activities where a.attributes.placeID == place.id {
            Task { await a.end(nil, dismissalPolicy: .after(.now + 5)) }
        }
    }

    // Show nudges even with the app open, and open the log screen when tapped.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let kind = info["kind"] as? String
        let action = response.actionIdentifier
        if kind == "trip" || kind == "arrival" {
            let city = info["city"] as? String
            Task { @MainActor in
                await Social.shared.checkCity(await Here.shared.coordinate().map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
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
        if kind == "recap" || kind == "friends" {
            await MainActor.run {
                AppRouter.shared.tab = kind == "recap" ? "passport" : "friends"
                if kind == "recap" { AppRouter.shared.openRecap = true }
            }
            return
        }
        guard let b64 = info["place"] as? String, let data = Data(base64Encoded: b64),
              let place = try? JSONDecoder().decode(Place.self, from: data) else {
            if kind == "calendar" { await MainActor.run { AppRouter.shared.openCalendar = true } }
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
        await MainActor.run { self.logDate = date; self.logPlace = place }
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
        switch self { case .restaurant: 0xC21E2B; case .coffee: 0x7A4A2E; case .bar: 0x2F7D32 }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PhoneCheck.configure()
        MainActor.assumeIsolated {
            Trips.shared.setUp()
            NotificationArt.registerCategories()
            WalkPast.shared.wake()
            FriendWatch.register()
        }
        return true
    }
}
