import SwiftUI

// MARK: - Invite links, with or without a crew on them
// https://<host>/invite/CODE?k=KEY&c=TOKEN or yournextspot://invite/CODE?k=KEY&c=TOKEN. The key makes you friends at
// once; the token puts you in the sender's crew as well. Older apps ignore the token and just make you friends.

extension InviteAsk {
    /// An invite link to its code, key and crew. Nil for any other link.
    init?(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        let code = url.host() == "invite" ? parts.first : (parts.first == "invite" ? parts.dropFirst().first : nil)
        guard let code, !code.isEmpty else { return nil }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let key = q.first { $0.name == "k" }?.value
        self.init(code: code, key: key?.isEmpty == false ? key : nil, crew: Self.crewToken(q.first { $0.name == "c" }?.value))
    }

    /// The first invite link in some pasted text.
    init?(text: String) {
        guard let r = text.range(of: #"(https?://\S+/invite/[A-Za-z0-9]+\S*|yournextspot://invite/[A-Za-z0-9]+\S*)"#, options: .regularExpression),
              let url = URL(string: String(text[r])), let ask = InviteAsk(url: url) else { return nil }
        self.init(code: ask.code.uppercased(), key: ask.key, crew: ask.crew)
    }

    /// Only a well-formed token counts: anything else (a full stop pasted along with it, say) is left off.
    static func crewToken(_ s: String?) -> String? {
        guard let s, let r = s.range(of: "^[A-Za-z0-9_-]{16}", options: .regularExpression) else { return nil }
        let rest = s[r.upperBound...]
        return rest.allSatisfy { !$0.isLetter && !$0.isNumber && $0 != "_" && $0 != "-" } ? String(s[r]) : nil
    }
}

/// The invite that's waiting for you to be signed in, or for the connection to come back: [code, key, crew token].
/// Versions before 1.3.6 (74) saved only [code, key], which still reads.
enum InviteWaiting {
    private static let key = "invite.waiting"
    static let changed = Notification.Name("chili.inviteWaiting")

    static var ask: InviteAsk? {
        guard let s = UserDefaults.standard.stringArray(forKey: key), let code = s.first, !code.isEmpty else { return nil }
        return InviteAsk(code: code, key: s.count > 1 && !s[1].isEmpty ? s[1] : nil, crew: s.count > 2 ? InviteAsk.crewToken(s[2]) : nil)
    }

    static func save(_ a: InviteAsk) {
        UserDefaults.standard.set([a.code, a.key ?? "", a.crew ?? ""], forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// Clears it once that code has been dealt with; someone else's waiting invite stays.
    static func clear(code: String) {
        if let a = ask, a.code.caseInsensitiveCompare(code) == .orderedSame { clear() }
    }
}

/// Came in on somebody's link before setup was done (RootView.waitForLater): no offer at the end of it.
enum ByLink {
    private static let key = "setup.byLink"
    static func note() { if !UserDefaults.standard.bool(forKey: "onboarded") { UserDefaults.standard.set(true, forKey: key) } }
    static var came: Bool { UserDefaults.standard.bool(forKey: key) }
}

/// What a crew link leads to, before you say yes. No sign-in needed.
struct CrewLinkInfo: Decodable, Equatable {
    struct Crew: Decodable, Equatable { let name: String; let count: Int }
    let crew: Crew
    let inviter: String?
    var first: String? { inviter?.split(separator: " ").first.map(String.init) }

    /// Nil when the link has run out or been turned off, or there's no connection.
    static func load(_ token: String) async -> CrewLinkInfo? {
        if AppConfig.demo { return CrewLinkInfo(crew: .init(name: "Thursday dinner lot", count: 6), inviter: "Aditya") }
        return try? await API.call("GET", "/crew-links/\(token)", timeout: 8, as: CrewLinkInfo.self)
    }
}

extension Crews {
    /// Says yes to a crew link: friends with whoever sent it, and in the crew. Returns the crew's id once you're in.
    /// A link that's run out, or a full crew, still makes you friends. With no connection the invite keeps waiting.
    func join(_ ask: InviteAsk, mine: Bool = false) async -> String? {
        guard let token = ask.crew else { return nil }
        if AppConfig.demo { await load(); return all.first?.id }
        let store = Store.shared
        InviteWaiting.save(ask)
        struct Out: Decodable { let crewId: String; let name: String; let joined: Bool? }
        struct Refused: Decodable { let error: String? }
        do {
            let (status, data) = try await API.sendReading("POST", "/crew-links/\(token)/join", body: [String: String]())
            if (200..<300).contains(status) {
                guard let r = try? JSONDecoder.api.decode(Out.self, from: data) else { throw APIError.decoding }
                InviteWaiting.clear(code: ask.code)
                if r.joined != false { store.banner = String(localized: "You're in the \(r.name) crew.") }
                await load()
                await loadDetail(r.crewId)
                await store.pullFriends()
                return r.crewId
            }
            if status >= 500 || status == 429 { throw APIError.server(APIError.busy) }
            let words = (try? JSONDecoder().decode(Refused.self, from: data))?.error.map(loc) ?? String(localized: "That link has run out. Ask for a new one.")
            // The crew part is settled either way: what's left is a plain invite.
            InviteWaiting.clear(code: ask.code)
            if !mine, status == 403 || status == 404 || status == 409 {
                let plain = InviteAsk(code: ask.code, key: ask.key)
                InviteWaiting.save(plain)
                if await store.acceptInvite(plain.code, key: plain.key) {
                    store.banner = [words, store.banner].compactMap { $0 }.joined(separator: " ")
                }
            } else {
                store.fail(words)
            }
            return nil
        } catch let e as APIError where !e.retryable {
            store.fail(e.localizedDescription)   // signed out: it waits for the next sign-in
            return nil
        } catch {
            store.couldntSave(String(localized: "Couldn't join the crew.")) { [weak self] in
                guard let self else { return true }
                if let id = await self.join(ask, mine: mine) { AppRouter.shared.show(crew: id); return true }
                // Still offline: join has offered Retry again. Anything else has said so itself.
                return InviteWaiting.ask == nil
            }
            return nil
        }
    }

    // MARK: Your crew's link

    /// The crew's link and the words that go with it. The same link until it runs out (30 days).
    private func link(_ id: String) async -> String? {
        if AppConfig.demo { return "Join Thursday dinner lot on Chili: \(AppConfig.apiBase.absoluteString)/invite/DEMO?k=demo&c=demodemodemodemo" }
        struct Out: Decodable { let url: String; let text: String? }
        var out: String?
        await Store.shared.saving(String(localized: "Couldn't get the crew's link.")) {
            let r: Out = try await API.call("POST", "/crews/\(id)/link", body: [String: String]())
            let words = (r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Messages and WhatsApp show the link's preview when it comes last.
            out = words.hasSuffix(r.url) ? words : [words.replacingOccurrences(of: r.url, with: "").trimmingCharacters(in: .whitespaces), r.url]
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        return out
    }

    /// Opens the share sheet with the crew's link in it.
    func share(_ id: String) async {
        guard let text = await link(id) else { return }
        RichShare.present(image: nil, url: nil, text: text, title: details[id]?.name ?? "")
    }

    func turnOffLink(_ id: String) async {
        let done = String(localized: "The link's off. Anyone already in stays in.")
        if AppConfig.demo { Store.shared.banner = done; return }
        await Store.shared.saving(String(localized: "Couldn't turn off the link.")) {
            let _: API.Empty = try await API.call("DELETE", "/crews/\(id)/link")
            Store.shared.banner = done
        }
    }
}

extension AppRouter {
    /// Friends, then that crew on top.
    @MainActor func show(crew id: String) {
        tab = "friends"
        openCrew = CrewRef(id: id)
    }
}

/// "Send the link to the group chat", busy while the link comes.
struct CrewLinkButton: View {
    let crewId: String
    @State private var getting = false
    var body: some View {
        EmberButton(title: getting ? String(localized: "Getting the link…") : String(localized: "Send the link to the group chat"), icon: "square.and.arrow.up") {
            guard !getting else { return }
            getting = true
            Task { await Crews.shared.share(crewId); getting = false }
        }
        .disabled(getting)
        .accessibilityHint("Anyone who opens it joins the crew and becomes your friend")
    }
}
