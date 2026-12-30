import UserNotifications

/// iOS hands an alert here for a moment before showing it, when the server sent a friend's photo with it (server/src/lib/push.ts).
/// The picture is added if it arrives in time. The words always go out, and never wait more than a few seconds for it.
final class AlertService: UNNotificationServiceExtension {
    private let lock = NSLock()
    private var show: ((UNNotificationContent) -> Void)?
    private var words: UNNotificationContent?
    private var fetching: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler show: @escaping (UNNotificationContent) -> Void) {
        guard let alert = request.content.mutableCopy() as? UNMutableNotificationContent else { return show(request.content) }
        let link = (alert.userInfo["photo"] as? String).flatMap(URL.init(string:))
        // The link opens the photo for whoever has it, so it isn't kept with the alert.
        alert.userInfo["photo"] = nil
        lock.withLock { self.show = show; words = alert.copy() as? UNNotificationContent }
        fetching = Task {
            if let link, let photo = await AlertPhoto.attachment(link) { alert.attachments = [photo] }
            finish(alert)
        }
    }

    /// iOS is out of patience: the words alone.
    override func serviceExtensionTimeWillExpire() {
        fetching?.cancel()
        if let words = lock.withLock({ words }) { finish(words) }
    }

    /// Once only, whichever comes first.
    private func finish(_ alert: UNNotificationContent) {
        let show = lock.withLock { defer { self.show = nil }; return self.show }
        show?(alert)
    }
}
