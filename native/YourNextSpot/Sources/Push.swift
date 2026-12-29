import UIKit
import UserNotifications

// MARK: - Instant friend alerts
//
// The server pushes "Maya added you on Chili", "Maya wants to be friends" and "Maya said yes" through Apple the
// moment they happen (server/src/lib/push.ts), but only to phones that have told it where to send them. Before
// this, the app never did, so those alerts waited for iOS's background check, which can take hours or never come.

/// The red number on Chili's icon: friend requests you haven't seen yet. Opening Friends (or a request) clears it, and
/// so does answering one. While Chili is closed, the number on a push comes from the server; this puts it right on opening.
@MainActor
enum AppIconBadge {
    private static let seenKey = "badge.seenRequests"

    static func update(_ incoming: [Friend]) {
        guard !AppConfig.demo else { return }
        #if !APPCLIP
        // Whoever isn't waiting any more is forgotten, so if they ask again they count again.
        let before = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        let seen = Set(before).intersection(incoming.map(\.id))
        if seen.count != before.count { UserDefaults.standard.set(Array(seen), forKey: seenKey) }
        show(incoming.filter { !seen.contains($0.id) }.count)
        #endif
    }

    /// Friends is on screen.
    static func seen(_ incoming: [Friend]) {
        guard !AppConfig.demo else { return }
        #if !APPCLIP
        UserDefaults.standard.set(incoming.map(\.id), forKey: seenKey)
        show(0)
        #endif
    }

    private static func show(_ n: Int) {
        // Refused when notifications are off, which is fine: there's no number to show then.
        UNUserNotificationCenter.current().setBadgeCount(n) { _ in }
    }
}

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
            guard await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
            await ask()
        }
    }

    /// iOS's own question. A yes tells the server where to send friend alerts straight away: before, someone who said
    /// yes got none until the next time they opened Chili.
    @MainActor static func ask() async {
        if (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) == true { register() }
    }

    static func received(_ token: Data) {
        d.set(token.map { String(format: "%02x", $0) }.joined(), forKey: tokenKey)
        Task { await upload() }
    }

    /// Tells the server this phone's address for whoever is signed in. Also after signing in, and when the Friends
    /// switch in Notifications changes.
    static func upload() async {
        guard API.token != nil, let token = d.string(forKey: tokenKey) else { return }
        /// `locale`: alerts come in the language Chili is shown in.
        struct Body: Encodable { let token: String; let sandbox: Bool; let friends: Bool; let locale: String; let kinds: [String: Bool] }
        struct R: Decodable { let live: Bool? }
        #if DEBUG
        let sandbox = true      // a build from Xcode gets Apple's test push service
        #else
        let sandbox = false     // TestFlight and the App Store use the real one
        #endif
        if let r: R = try? await API.call("PUT", "/me/push", body: Body(token: token, sandbox: sandbox, friends: Notify.enabled(.friends),
                                                                             locale: locale,
                                                                             kinds: Dictionary(uniqueKeysWithValues: FriendAlert.allCases.map { ($0.rawValue, $0.on) }))) {
            d.set(r.live ?? false, forKey: "push.live")
        }
    }

    /// Where Apple delivers this phone's alerts.
    static var address: String? { d.string(forKey: tokenKey) }

    /// Signed out: the server stops sending here (SignOutQueue tells it), so the background check isn't left to it.
    static func stopped() { d.set(false, forKey: "push.live") }

    /// The language Chili is shown in, as the server knows it. Anything else would be refused, address and all.
    static var locale: String {
        let l = Bundle.main.preferredLocalizations.first ?? "en"
        return ["es", "pt-BR", "pt-PT", "pl"].contains(l) ? l : "en"
    }
}
