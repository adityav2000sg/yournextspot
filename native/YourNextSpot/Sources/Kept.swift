#if !APPCLIP
import Combine
import SwiftUI

/// What you set in Chili that a new phone should have too: the year goal, taste, "Not for me" and what you chose for a
/// guide. The phone's copy is the one in use; this carries changes up, and brings down what this phone doesn't have or
/// what another phone changed. Nothing here is ever taken away because it's missing: a missing value is a new phone.
@MainActor
final class Kept {
    static let shared = Kept()
    private var busy = false, again = false, waiting = false
    private var lastTry = Date.distantPast
    private init() {}

    private struct Values: Codable { let values: [String: String] }
    /// What this phone and the account last agreed on, by account: a difference from it is a change made here.
    private static func key(_ who: String) -> String { "kept.agreed.\(who)" }
    private static func agreed(_ who: String) -> [String: String] { UserDefaults.standard.dictionary(forKey: key(who)) as? [String: String] ?? [:] }
    static func forget(_ who: String) { UserDefaults.standard.removeObject(forKey: key(who)) }

    private var who: String? { AppConfig.demo || API.token == nil ? nil : Session.shared.user?.id }

    /// Something may have changed here: goes up if it did. Settings are written for many reasons, so this looks first.
    func touched() async {
        guard who != nil, !waiting else { return }
        // Not more than one look every 20 seconds, but the last change is never missed.
        waiting = true
        try? await Task.sleep(for: .seconds(max(0, 20 - Date.now.timeIntervalSince(lastTry))))
        waiting = false
        guard let who else { return }
        let agreed = Self.agreed(who)
        if here().contains(where: { agreed[$0.key] != $0.value }) { await sync() }
    }

    func sync() async {
        guard let who else { return }
        guard !busy else { again = true; return }
        busy = true
        defer { busy = false }
        repeat { again = false; await round(who) } while again && self.who == who
    }

    private func round(_ who: String) async {
        lastTry = .now
        guard let account: Values = try? await API.call("GET", "/me/kept"), self.who == who, Store.shared.owner == who else { return }
        let was = Self.agreed(who), mine = here()
        var agreed = was, up: [String: String] = [:]
        for k in Set(mine.keys).union(account.values.keys) {
            let l = mine[k], s = account.values[k]
            if l == s { agreed[k] = l; continue }
            guard let l else { if let s, put(k, s) { agreed[k] = s }; continue }
            // Not there yet, or changed here: up it goes. First time on this phone, what you just said counts, except for
            // a guide, where this phone may only have read its beginnings off the guide itself.
            guard let s else { up[k] = l; continue }
            if was[k] == l || (was[k] == nil && k.hasPrefix("guide.")) { if put(k, s) { agreed[k] = s } } else { up[k] = l }
        }
        if agreed != was { UserDefaults.standard.set(agreed, forKey: Self.key(who)) }
        for part in up.sorted(by: { $0.key < $1.key }).chunks(of: 50) {
            let values = Dictionary(uniqueKeysWithValues: part.map { ($0.key, $0.value) })
            guard let _: API.Empty = try? await API.call("PUT", "/me/kept", body: Values(values: values)), self.who == who else { return }
            agreed.merge(values) { $1 }
            UserDefaults.standard.set(agreed, forKey: Self.key(who))
        }
    }

    // MARK: As text, and back

    private func here() -> [String: String] {
        var out: [String: String] = [:]
        for (y, v) in YearGoal.shared.kept { out["goal.\(y)"] = v }
        for k in Parked.tasteKeys {
            switch UserDefaults.standard.object(forKey: k) {
            case let v as String: out[k] = "s:" + v
            case let v as Data: out[k] = "d:" + v.base64EncodedString()
            case let v as Bool: out[k] = v ? "b:1" : "b:0"
            default: break
            }
        }
        for (city, c) in GuideStore.shared.kept { out["guide.\(city)"] = c }
        return out.filter { $0.key.count <= 120 && $0.value.count <= 60_000 }
    }

    /// False when this version can't read it: then it's left alone, here and there.
    private func put(_ k: String, _ v: String) -> Bool {
        if k.hasPrefix("goal."), let y = Int(k.dropFirst(5)) { return YearGoal.shared.take(v, for: y) }
        if k.hasPrefix("guide.") { return GuideStore.shared.take(v, for: String(k.dropFirst(6))) }
        guard Parked.tasteKeys.contains(k) else { return false }
        let rest = String(v.dropFirst(2)), d = UserDefaults.standard
        switch v.prefix(2) {
        case "s:": d.set(rest, forKey: k)
        case "b:": d.set(rest == "1", forKey: k)
        case "d:": guard let data = Data(base64Encoded: rest) else { return false }; d.set(data, forKey: k)
        default: return false
        }
        TastePrefs.shared.objectWillChange.send()
        return true
    }
}

private extension Array {
    func chunks(of n: Int) -> [[Element]] { stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) } }
}

/// On signing in, on opening, each time Chili comes back to the front, and a moment after something changes.
struct KeptHook: ViewModifier {
    @ObservedObject private var session = Session.shared
    @Environment(\.scenePhase) private var phase
    private let changes = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in () }
        .merge(with: GuideStore.shared.objectWillChange.map { _ in () })
        .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
    func body(content: Content) -> some View {
        content
            .task(id: "\(session.user?.id ?? "")|\(phase == .active)") { if phase == .active { await Kept.shared.sync() } }
            .onReceive(changes) { Task { await Kept.shared.touched() } }
    }
}
#endif
