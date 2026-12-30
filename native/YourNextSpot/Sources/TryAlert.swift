#if DEBUG && !APPCLIP
import UserNotifications

/// A simulator never runs ChiliAlerts for a test push, so this does what iOS does on a real iPhone: hands the alert to the
/// same AlertService and shows what comes back, with the seconds it took in the words.
/// -demo -tryAlert <photo link> -tryAlertTitle "Mei went to Candlenut"
@MainActor
enum TryAlert {
    static func send(_ link: String) async {
        let alert = UNMutableNotificationContent()
        alert.title = Launch.value("-tryAlertTitle") ?? "Mei went to Candlenut"
        alert.body = "They loved it. It's on your list."
        alert.sound = .default
        alert.userInfo = ["kind": "visit", "visitId": "fv1", "userId": "f-mei", "photo": link]
        let service = AlertService(), start = Date()
        let made: UNNotificationContent = await withCheckedContinuation { go in
            service.didReceive(UNNotificationRequest(identifier: "try", content: alert, trigger: nil)) { go.resume(returning: $0) }
        }
        guard let shown = made.mutableCopy() as? UNMutableNotificationContent else { return }
        let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
        shown.body += " \(seconds)s, \(shown.attachments.count) photo, \(shown.userInfo["photo"] == nil ? "link gone" : "link kept")"
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: shown, trigger: nil))
    }
}
#endif
