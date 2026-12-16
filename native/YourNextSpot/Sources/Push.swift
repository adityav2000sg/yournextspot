import UIKit
import UserNotifications

// MARK: - Instant friend alerts
//
// The server pushes "Maya added you on Chili", "Maya wants to be friends" and "Maya said yes" through Apple the
// moment they happen (server/src/lib/push.ts), but only to phones that have told it where to send them. Before
// this, the app never did, so those alerts waited for iOS's background check, which can take hours or never come.

enum Push {
    private static let d = UserDefaults.standard
    private static let tokenKey = "push.token"
    /// The server pushes (it has Apple's key): the background check then leaves friend requests and yeses to it.
    static var live: Bool { d.bool(forKey: "push.live") }

    /// Every time the app opens, as Apple asks: the address can change. Only once notifications are allowed.
    @MainActor static func register() {
        guard !AppConfig.demo else { return }
        Task { @MainActor in
            guard await Notify.allowed else { return }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// You've just asked someone to be friends, so there's a yes to hear about: iOS's own question, if it's never been
    /// asked. Before this, only the check-in and calendar nudges asked, and anyone who skipped those never got a
    /// friend alert.
    @MainActor static func askForFriends() {
        guard !AppConfig.demo else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            if (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true { register() }
        }
    }

    static func received(_ token: Data) {
        d.set(token.map { String(format: "%02x", $0) }.joined(), forKey: tokenKey)
        Task { await upload() }
    }

    /// Tells the server this phone's address for whoever is signed in. Also after signing in, and when the Friends
    /// switch in Notifications changes.
    static func upload() async {
        guard API.token != nil, let token = d.string(forKey: tokenKey) else { return }
        struct Body: Encodable { let token: String; let sandbox: Bool; let friends: Bool }
        struct R: Decodable { let live: Bool? }
        #if DEBUG
        let sandbox = true      // a build from Xcode gets Apple's test push service
        #else
        let sandbox = false     // TestFlight and the App Store use the real one
        #endif
        if let r: R = try? await API.call("PUT", "/me/push", body: Body(token: token, sandbox: sandbox, friends: Notify.enabled(.friends))) {
            d.set(r.live ?? false, forKey: "push.live")
        }
    }

    /// Signing out: this phone stops getting that account's alerts. Sent with the old sign-in, before it's cleared.
    static func forget(authToken: String?) {
        guard let authToken, let token = d.string(forKey: tokenKey) else { return }
        var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native/me/push"), timeoutInterval: 15)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(["token": token])
        URLSession.shared.dataTask(with: req).resume()
        d.set(false, forKey: "push.live")
    }
}
