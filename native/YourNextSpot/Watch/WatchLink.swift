import Foundation
import Security
import WatchConnectivity
import WidgetKit

// MARK: - The phone, from the watch's side
//
// Everything the watch shows comes from the phone (WatchBridge.swift) as the application context. It's kept in
// the app group, without the token, so the complication can read the month's count; the token goes in the
// watch's keychain. A verdict goes to the phone when it's in reach; otherwise straight to Chili's server with
// the token, and also queued for the phone, which logs it on the same visit when it's back.

@MainActor
final class WatchLink: NSObject, ObservableObject {
    static let shared = WatchLink()

    @Published private(set) var context: WatchPayload.Context
    /// Something has come from the phone at least once.
    @Published private(set) var heard: Bool
    /// Meals rated here, hidden until the phone's next picture no longer has them.
    @Published private(set) var rated: Set<String>

    private static let shared_ = UserDefaults(suiteName: WatchPayload.appGroup) ?? .standard
    private static let contextKey = "watch-context.v1", ratedKey = "watch-rated.v1"

    private override init() {
        let d = Self.shared_
        let saved = WatchPayload.decode(WatchPayload.Context.self, d.data(forKey: Self.contextKey))
        context = saved ?? .empty
        heard = saved != nil
        rated = Set(d.stringArray(forKey: Self.ratedKey) ?? [])
        super.init()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { seedDemo() }
        #endif
    }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The meal to rate, unless it was just rated here.
    var pending: WatchPayload.Pending? {
        guard let p = context.rate, !rated.contains(p.key) else { return nil }
        return p
    }

    // MARK: From the phone

    fileprivate func take(_ ctx: WatchPayload.Context) {
        if let t = ctx.token { Keychain.token = t } else { Keychain.token = nil }
        var kept = ctx
        kept.token = nil
        let monthMoved = kept.month != context.month
        context = kept
        heard = true
        // A meal rated here stays hidden only while the phone still lists it.
        rated = rated.filter { $0 == kept.rate?.key }
        save()
        if monthMoved { WidgetCenter.shared.reloadAllTimelines() }
    }

    fileprivate func take(_ month: WatchPayload.Month) {
        guard month != context.month else { return }
        context.month = month
        save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func save() {
        let d = Self.shared_
        d.set(WatchPayload.encode(context), forKey: Self.contextKey)
        d.set(Array(rated), forKey: Self.ratedKey)
    }

    // MARK: A verdict

    enum Outcome { case phone, server, queued, gone }

    /// Phone first, then the server, then the phone again later. Never loses the verdict once it has a token or
    /// the phone comes back.
    func rate(_ p: WatchPayload.Pending, verdict: Int) async -> Outcome {
        let r = WatchPayload.Rated(key: p.key, verdict: verdict)
        guard let data = WatchPayload.encode(r) else { return .gone }
        defer {
            rated.insert(p.key)
            save()
        }
        let s = WCSession.default
        if s.activationState == .activated, s.isReachable {
            let reply: Bool? = await withCheckedContinuation { c in
                s.sendMessage([WatchPayload.ratedKey: data], replyHandler: { c.resume(returning: $0["ok"] as? Bool ?? false) },
                              errorHandler: { _ in c.resume(returning: nil) })
            }
            if reply == true { return .phone }
            // The phone has no such meal any more: rated on the phone already, or it wasn't a visit.
            if reply == false { return .gone }
        }
        // Out of reach (or it didn't answer): the phone logs it when it's back, on the same visit.
        if s.activationState == .activated { s.transferUserInfo([WatchPayload.ratedKey: data]) }
        if await put(p, verdict: verdict) { return .server }
        return .queued
    }

    /// PUT /api/native/visits/<key>, the way the phone's sync sends a visit.
    private func put(_ p: WatchPayload.Pending, verdict: Int) async -> Bool {
        guard let token = Keychain.token, let base = URL(string: context.api), base.scheme == "https",
              var body = (try? JSONSerialization.jsonObject(with: p.body)) as? [String: Any] else { return false }
        body["verdict"] = verdict
        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return false }
        var req = URLRequest(url: base.appendingPathComponent("api/native/visits/\(p.key)"), timeoutInterval: 20)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = json
        guard let (_, resp) = try? await URLSession.shared.data(for: req), let http = resp as? HTTPURLResponse,
              http.url?.host == base.host else { return false }
        return (200..<300).contains(http.statusCode)
    }

    #if DEBUG
    /// Screenshots: `-demo` on the watch app shows a meal to rate, four spots nearby and 7 spots this month. Not saved.
    private func seedDemo() {
        func spot(_ id: String, _ name: String, _ kind: String, _ m: Double, _ open: Bool?, _ opensAt: String? = nil) -> WatchPayload.Nearby {
            WatchPayload.Nearby(id: id, name: name, kind: kind, metres: m, open: open, opensAt: opensAt, lat: 51.5246, lng: -0.0784)
        }
        context = WatchPayload.Context(
            token: nil, api: "",
            rate: WatchPayload.Pending(key: "demo-watch-rate", name: "Brat", kind: "Restaurant", when: "Last night", body: Data("{}".utf8)),
            nearby: [spot("d1", "Bar Termini", "Bar", 420, true), spot("d2", "Prufrock Coffee", "Café", 900, true),
                     spot("d3", "Kiln", "Restaurant", 1600, nil), spot("d4", "Lyle's", "Restaurant", 650, false, "Opens at 18:00")],
            month: WatchPayload.Month(spots: 7, key: WatchPayload.Month.key()))
        heard = true
        rated = []
    }
    #endif
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated, let ctx = WatchPayload.decode(WatchPayload.Context.self, session.receivedApplicationContext[WatchPayload.contextKey]) else { return }
        Task { @MainActor in
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demo") { return }
            #endif
            WatchLink.shared.take(ctx)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let ctx = WatchPayload.decode(WatchPayload.Context.self, applicationContext[WatchPayload.contextKey]) else { return }
        Task { @MainActor in WatchLink.shared.take(ctx) }
    }

    /// The complication's count, sent on its own so it can wake the watch.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let m = WatchPayload.decode(WatchPayload.Month.self, userInfo[WatchPayload.monthKey]) else { return }
        Task { @MainActor in WatchLink.shared.take(m) }
    }
}

/// The session token, in the watch's own keychain (never the shared app group).
private enum Keychain {
    private static let service = "com.adityavaidya.chili.watch", account = "token"
    static var token: String? {
        get {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
            if newValue == token { return }
            SecItemDelete(q as CFDictionary)
            guard let v = newValue, let d = v.data(using: .utf8) else { return }
            var add = q
            add[kSecValueData as String] = d
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
