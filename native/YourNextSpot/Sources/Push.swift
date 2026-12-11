import UIKit
import UserNotifications

/// Instant friend alerts. This phone's push address goes to our server, which has Apple show "Maya wants to be
/// friends on Chili", "Maya said yes" or "Maya added you on Chili" the moment it happens, instead of whenever iOS
/// next wakes Chili for its background check (FriendWatch). Nothing about the alert comes from the phone.
@MainActor
enum Push {
    private static let d = UserDefaults.standard

    /// The server pushes friend alerts to this phone for whoever is signed in, so FriendWatch doesn't say them again.
    /// False until the server says it's sending (it needs Apple's push key), and for anyone else signing in here.
    static var live: Bool {
        guard let who = Store.shared.owner else { return false }
        return d.string(forKey: "push-live-for") == who
    }

    /// On launch and after signing in: asks iOS for this phone's push address. The answer comes to AppDelegate.
    /// Apple says to do this on every launch, since the address can change.
    static func register() {
        #if !APPCLIP
        guard !AppConfig.demo, API.token != nil else { return }
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// From AppDelegate.
    static func received(_ deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        d.set(token, forKey: "push-token")
        sync()
    }

    /// Profile > Notifications > Friends changed: the server stops (or starts) pushing them to this phone.
    nonisolated static func friendsSwitchChanged() { Task { @MainActor in sync() } }

    /// Tells the server this phone's address for whoever is signed in. Skipped when nothing has changed since the
    /// last time it said so today (it runs on every launch and sign-in refresh).
    static func sync() { Task { await upload() } }

    private static func upload() async {
        guard let token = d.string(forKey: "push-token"), API.token != nil, let who = Store.shared.owner else { return }
        struct Body: Encodable { let token: String; let sandbox: Bool; let friends: Bool }
        struct R: Decodable { let live: Bool }
        #if DEBUG
        let sandbox = true    // run from Xcode: Apple's sandbox
        #else
        let sandbox = false   // TestFlight and the App Store
        #endif
        let friends = Notify.enabled(.friends)
        let said = "\(who)|\(token)|\(sandbox)|\(friends)"
        if d.string(forKey: "push-sent") == said, let at = d.object(forKey: "push-sent-at") as? Date, Date.now.timeIntervalSince(at) < 86_400 { return }
        guard let r: R = try? await API.call("PUT", "/me/push", body: Body(token: token, sandbox: sandbox, friends: friends)),
              Store.shared.owner == who else { return }
        d.set(r.live ? who : nil, forKey: "push-live-for")
        d.set(said, forKey: "push-sent")
        d.set(Date.now, forKey: "push-sent-at")
    }

    /// Signing out: the server forgets this phone for that account, so the next person here doesn't get their alerts.
    /// Called with the session's token before it's cleared, since the request still has to say who it's for.
    static func forget(bearer: String?) {
        d.removeObject(forKey: "push-live-for")
        d.removeObject(forKey: "push-sent")
        guard let bearer, let token = d.string(forKey: "push-token") else { return }
        var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native/me/push"), timeoutInterval: 15)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(["token": token])
        let request = req
        Task.detached { _ = try? await URLSession.shared.data(for: request) }
    }
}
