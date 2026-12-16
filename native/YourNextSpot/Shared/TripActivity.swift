import ActivityKit
import AppIntents
import UserNotifications
import Foundation

/// The old "on your way" Live Activity from 1.2. Nothing starts it any more: the type stays only so the app can
/// find any still on a Lock Screen after updating and take it down. The widget no longer draws it.
struct TripAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var arrived: Date?
    }
    let placeID: String
    let name: String
    let area: String
    let experience: String
    let colour: UInt32
    let placeJSON: Data
}

enum TripNudge {
    static let category = "how-was-it"

    /// "How was it?" a while after you get there (or a while after you set off, if you never say you've arrived).
    static func schedule(name: String, placeID: String, placeJSON: Data, after seconds: TimeInterval, attachment: URL? = nil) {
        let c = UNMutableNotificationContent()
        c.title = String(localized: "How was \(name)?")
        c.body = String(localized: "Give it a verdict while it's fresh. Takes 20 seconds.")
        c.sound = .default
        c.categoryIdentifier = category
        c.threadIdentifier = "nudges"
        c.userInfo = ["placeID": placeID, "place": placeJSON.base64EncodedString()]
        c.interruptionLevel = .active
        if let attachment, let a = try? UNNotificationAttachment(identifier: "art", url: attachment, options: nil) { c.attachments = [a] }
        let req = UNNotificationRequest(identifier: "nudge-" + placeID, content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(60, seconds), repeats: false))
        UNUserNotificationCenter.current().add(req)
    }

    static func cancel(placeID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["nudge-" + placeID])
    }
}

/// A Showdown on the Lock Screen and Dynamic Island: the swipe clock, then the face-offs, then the winner.
struct ShowdownAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "Swipe round", "Semi-final 1", "The final", "Winner"
        var stage: String
        /// When the current clock runs out.
        var endsAt: Date?
        var winner: String?
        var players: Int
    }
    let code: String
}
