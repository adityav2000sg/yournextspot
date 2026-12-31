import Foundation

/// Where a new person came from: the first link that opened Chili on this phone (an invite, a guest link, a shared
/// list, a city page...). Remembered at open, sent once after the first sign-in. The server ignores it if the
/// account already has a source or is more than a week old, so a reinstall can't rewrite history.
enum Attribution {
    private static let firstKey = "attribution.first"      // [source, ref]
    private static func sentKey(_ user: String) -> String { "attribution.sent." + user }

    /// A link opened the app. Only the first one counts.
    static func note(_ url: URL) {
        guard UserDefaults.standard.stringArray(forKey: firstKey) == nil, let (source, ref) = parse(url) else { return }
        UserDefaults.standard.set([source, ref ?? ""], forKey: firstKey)
    }

    /// An invite pasted on the first screen counts like the link it came from.
    static func noteInvite(_ code: String) {
        guard UserDefaults.standard.stringArray(forKey: firstKey) == nil else { return }
        UserDefaults.standard.set(["invite", String(code.prefix(120))], forKey: firstKey)
    }

    /// yournextspot://invite/CODE or https://…/invite/CODE (and /u/CODE), /o/TOKEN, /l/TOKEN, /best/CITY, /h/TOKEN,
    /// /loved/ID or /spots/SLUG, /showdown/CODE. Anything else isn't a source.
    static func parse(_ url: URL) -> (String, String?)? {
        guard !url.isFileURL else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        let custom = url.scheme == "yournextspot"
        // The custom scheme puts the kind in the host; a web link puts it first in the path.
        let kind = custom ? url.host() : parts.first
        let ref = (custom ? parts.first : parts.dropFirst().first)?.removingPercentEncoding
        // …/@name/city, a guide by its owner's name: sent as the guide's token once it's known.
        if !custom, parts.count == 2, parts[0].hasPrefix("@") { return ("guide", String((parts[0] + "/" + parts[1]).prefix(120))) }
        let source: String
        switch kind {
        case "invite", "u": source = "invite"
        case "o", "outing": source = "guest"
        case "l", "list": source = "list"
        case "g", "guide": source = "guide"
        case "best", "city": source = "city"
        case "h", "hottakes": source = "hottakes"
        case "loved", "spots", "venue": source = "venue"
        case "showdown": source = "showdown"
        default: return nil
        }
        return (source, ref.map { String($0.prefix(120)) })
    }

    /// After sign-in: once per account on this phone. No link at all means they found Chili on the App Store.
    @MainActor
    static func sendIfNeeded(userID: String?) async {
        guard let userID, !AppConfig.demo, API.token != nil, !UserDefaults.standard.bool(forKey: sentKey(userID)) else { return }
        let saved = UserDefaults.standard.stringArray(forKey: firstKey)
        struct Body: Encodable { let source: String; let ref: String? }
        let source = saved?.first ?? "appstore"
        var ref = saved.flatMap { $0.count > 1 && !$0[1].isEmpty ? $0[1] : nil }
        if source == "guide", let name = ref, name.hasPrefix("@") {
            struct Guide: Decodable { let token: String? }
            do { let g: Guide = try await API.call("GET", "/guides/open/\(name)"); ref = g.token }
            catch APIError.server(let m) where m != APIError.busy { ref = nil }   // not shared any more
            catch { return }                                                     // offline: the next launch tries again
        }
        // The invite itself goes first (OnboardingView.signedIn): heard of this way round, the friend would be asked and then told.
        if InviteWaiting.ask != nil || UserDefaults.standard.string(forKey: "outing.waiting") != nil { try? await Task.sleep(for: .seconds(5)) }
        guard let status = try? await API.send("POST", "/me/source", body: Body(source: source, ref: ref)) else { return }
        // Taken, ignored, or refused for good: either way it's done. Busy: the next launch tries again.
        if status < 500, status != 429 { UserDefaults.standard.set(true, forKey: sentKey(userID)) }
    }
}
