import ActivityKit
import AppIntents
import UserNotifications
import Foundation

/// "Off to Bar Cicheti": a Live Activity from the moment you tap Directions until you've eaten.
/// Shared by the app and the widget extension.
struct TripAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Set when you tap "I'm here".
        var arrived: Date?
    }
    let placeID: String
    let name: String
    let area: String
    /// restaurant, coffee or bar
    let experience: String
    /// The experience colour, as 0xRRGGBB.
    let colour: UInt32
    /// The place, encoded, so the "how was it?" nudge can open the log screen for it.
    let placeJSON: Data
}

enum TripNudge {
    static let category = "how-was-it"

    /// "How was it?" a while after you get there (or a while after you set off, if you never say you've arrived).
    static func schedule(name: String, placeID: String, placeJSON: Data, after seconds: TimeInterval, attachment: URL? = nil) {
        let c = UNMutableNotificationContent()
        c.title = "How was \(name)?"
        c.body = "Give it a verdict while it's fresh. Takes 20 seconds."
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

/// The "I'm here" button on the Live Activity.
struct ArrivedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "I'm here"
    static var description = IntentDescription("Marks that you've arrived, so Chili can ask how it was later.")

    @Parameter(title: "Place") var placeID: String

    init() {}
    init(placeID: String) { self.placeID = placeID }

    func perform() async throws -> some IntentResult {
        for a in Activity<TripAttributes>.activities where a.attributes.placeID == placeID {
            await a.update(ActivityContent(state: .init(arrived: .now), staleDate: Date.now.addingTimeInterval(3 * 3600)))
            TripNudge.schedule(name: a.attributes.name, placeID: placeID, placeJSON: a.attributes.placeJSON, after: 75 * 60)
        }
        return .result()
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
