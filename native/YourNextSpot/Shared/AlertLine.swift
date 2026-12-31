import Foundation
import UserNotifications

/// Everything Chili tells iOS about its notes and the number on its icon, one after another and never on the main thread.
/// Each of these waits for iOS's notification service, which right after a restart can take a very long time to answer: asked
/// from the main thread, the badge alone froze the whole app for more than a minute and a half. In a line, so taking a note
/// back never overtakes setting the new one, and the last number on the icon is the one that counts.
enum AlertLine {
    private static let line = DispatchQueue(label: "chili.alerts", qos: .userInitiated)   // Set as you leave Chili, so before iOS pauses it.

    static func add(_ note: UNNotificationRequest) {
        line.async { UNUserNotificationCenter.current().add(note) }
    }
    static func remove(_ ids: [String]) {
        line.async { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }
    }
    /// Sign-out: nothing about the last person's spots arrives later.
    static func removeAll() {
        line.async {
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        }
    }
    /// You're in that chat: what it already told you about goes from Notification Centre.
    static func clearChat(_ friendId: String) {
        line.async {
            let centre = UNUserNotificationCenter.current()
            centre.getDeliveredNotifications { all in
                let ids = all.map(\.request).filter { $0.content.userInfo["kind"] as? String == "chat" && $0.content.userInfo["friendId"] as? String == friendId }.map(\.identifier)
                if !ids.isEmpty { centre.removeDeliveredNotifications(withIdentifiers: ids) }
            }
        }
    }
    static func categories(_ all: Set<UNNotificationCategory>) {
        line.async { UNUserNotificationCenter.current().setNotificationCategories(all) }
    }
    /// Refused when notifications are off, which is fine: there's no number to show then.
    static func badge(_ n: Int) {
        line.async { UNUserNotificationCenter.current().setBadgeCount(n) { _ in } }
    }
}
