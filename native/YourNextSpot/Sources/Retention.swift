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
                content.body = "Last dinner, coffee or round of drinks out? Log it in ten seconds."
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
