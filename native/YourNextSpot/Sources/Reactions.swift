import SwiftUI

// MARK: - Likes and comments on visits (G10): a heart, and a short conversation under a visit. The server and the
// code still call a like a "chili", its first name; nobody using the app sees that.
// Friends see them on the feed and on a friend's take; you see them on your own visit.

/// A visit's counts, as the feed and the visit view send them.
struct VisitSocial: Codable, Equatable {
    var chilis: Int = 0
    var chilied: Bool = false
    var comments: Int = 0
}

struct VisitComment: Decodable, Identifiable, Equatable {
    let id: String
    let by: Friend
    let text: String
    let createdAt: Date
    var mine: Bool = false
    var canDelete: Bool? = nil
    var deletable: Bool { canDelete ?? mine }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Asks again when a page's first question got no answer. Opened from a notification with Chili closed, the phone may still be
/// finding its signal: the page asked once, got nothing, and stayed without its comments and its tab.
@MainActor
enum AskAgain {
    static func until(_ there: () async -> Bool) async {
        for wait in [0.0, 1.5, 4, 10, 30] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return }
            if await there() { return }
        }
    }
}

@MainActor
final class Reactions: ObservableObject {
    static let shared = Reactions()

    /// Counts changed on this phone since the feed last came in (a chili given, a comment sent), so every row agrees.
    @Published private(set) var counts: [String: VisitSocial] = [:] {
        didSet { for (id, s) in counts where oldValue[id] != s { changed[id] = .now } }
    }
    /// When each count last changed here: a feed asked for before that doesn't know it yet.
    private var changed: [String: Date] = [:]
    @Published private(set) var comments: [String: [VisitComment]] = [:]
    @Published private(set) var chiliPeople: [String: [Friend]] = [:]
    /// Visits whose comments couldn't be loaded (shown as a retry row, not as "no comments").
    @Published private(set) var failed: Set<String> = []
    /// Your own visits' server ids, by client key: comments and pushes name the server's id.
    @Published private(set) var serverIds: [String: String] = UserDefaults.standard.dictionary(forKey: "visit.serverIds") as? [String: String] ?? [:]
    /// Visits opened from "… commented": there's a comment to come, so the page says so while it's on its way.
    @Published private(set) var expected: Set<String> = []
    func expectComments(_ visitId: String) { expected.insert(visitId) }
    private var busy: Set<String> = []

    private var demo: Bool { AppConfig.demo }

    func social(_ visitId: String, fallback: VisitSocial?) -> VisitSocial { counts[visitId] ?? fallback ?? VisitSocial() }

    /// The feed came in fresh: its counts win, except over what changed here after it was asked for. A visit that isn't in it
    /// keeps what's known: dropped, a page that was open went back to the numbers it opened with, and your like seemed gone.
    func feedArrived(_ feed: [FriendVisit], asked: Date) {
        var now = counts
        for v in feed {
            guard now[v.id] != nil, let s = v.social, !busy.contains(v.id), (changed[v.id] ?? .distantPast) < asked else { continue }
            now[v.id] = s
        }
        if now != counts { counts = now }
    }

    func seed(_ visitId: String, _ s: VisitSocial) {
        guard !busy.contains(visitId) else { return }
        counts[visitId] = s
    }

    func rememberServerIds(_ pairs: [(clientKey: String, id: String)]) {
        guard !pairs.isEmpty else { return }
        var m = serverIds
        for p in pairs { m[p.clientKey] = p.id }
        serverIds = m
        UserDefaults.standard.set(m, forKey: "visit.serverIds")
    }

    func clientKey(forServerId id: String) -> String? { serverIds.first { $0.value == id }?.key }

    func reset() {
        counts = [:]; changed = [:]; comments = [:]; chiliPeople = [:]; failed = []; expected = []; serverIds = [:]
        UserDefaults.standard.removeObject(forKey: "visit.serverIds")
    }

    // MARK: Chilis

    /// Gives or takes back your chili. Shows at once; if the server doesn't take it, it goes back and says so.
    func toggleChili(_ visitId: String, from s: VisitSocial) async {
        guard !busy.contains(visitId) else { return }
        let on = !s.chilied
        let before = s
        counts[visitId] = VisitSocial(chilis: max(0, s.chilis + (on ? 1 : -1)), chilied: on, comments: s.comments)
        if let me = Session.shared.user {
            let you = Friend(id: me.id, name: String(localized: "You"), avatarVersion: me.avatarVersion)
            var people = chiliPeople[visitId] ?? []
            people.removeAll { $0.id == me.id }
            if on { people.insert(you, at: 0) }
            if chiliPeople[visitId] != nil { chiliPeople[visitId] = people }
        }
        guard !demo else { return }
        busy.insert(visitId)
        defer { busy.remove(visitId) }
        struct R: Decodable { let chilis: Int; let chilied: Bool }
        do {
            let r: R = try await API.call(on ? "POST" : "DELETE", "/visits/\(visitId)/chili")
            var now = counts[visitId] ?? before
            now.chilis = r.chilis; now.chilied = r.chilied
            counts[visitId] = now
        } catch {
            var back = counts[visitId] ?? before
            back.chilis = before.chilis; back.chilied = before.chilied
            counts[visitId] = back
            Store.shared.couldntSave(String(localized: "Couldn't save your like.")) { [weak self] in
                guard let self else { return false }
                await self.toggleChili(visitId, from: back)
                return self.counts[visitId]?.chilied == on
            }
        }
    }

    func loadChiliPeople(_ visitId: String) async {
        if demo { chiliPeople[visitId] = Self.demoPeople(visitId, count: counts[visitId]?.chilis ?? 0); return }
        struct R: Decodable { let people: Lossy<Friend> }
        if let r: R = try? await API.call("GET", "/visits/\(visitId)/chilis") {
            let me = Session.shared.user?.id
            chiliPeople[visitId] = r.people.items.map { $0.id == me ? Friend(id: $0.id, name: String(localized: "You"), avatarVersion: $0.avatarVersion) : $0 }
        }
    }

    // MARK: Comments

    func loadComments(_ visitId: String) async {
        if demo {
            if comments[visitId] == nil { comments[visitId] = Self.demoComments(visitId, count: counts[visitId]?.comments ?? 0) }
            return
        }
        struct R: Decodable { let comments: Lossy<VisitComment> }
        do {
            let r: R = try await API.call("GET", "/visits/\(visitId)/comments")
            comments[visitId] = r.comments.items
            failed.remove(visitId)
            if var s = counts[visitId] { s.comments = r.comments.items.count; counts[visitId] = s }
        } catch {
            if comments[visitId] == nil { failed.insert(visitId) }
        }
    }

    /// Sends a comment. Returns nil when it's posted, else what to say under the box (the word filter's reason,
    /// or that it didn't send). The text stays in the box until it lands.
    func post(_ text: String, on visitId: String) async -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        guard t.count <= 280 else { return String(localized: "Keep it to 280 characters.") }
        let added: VisitComment
        if demo {
            let me = Session.shared.user
            added = VisitComment(id: UUID().uuidString, by: Friend(id: me?.id ?? "me", name: me?.displayName ?? String(localized: "You"), avatarVersion: me?.avatarVersion),
                                 text: t, createdAt: .now, mine: true, canDelete: true)
        } else {
            struct Body: Encodable { let text: String }
            struct R: Decodable { let comment: VisitComment }
            do {
                let r: R = try await API.call("POST", "/visits/\(visitId)/comments", body: Body(text: t))
                added = r.comment
            } catch let e as APIError where !e.retryable {
                return e.localizedDescription
            } catch {
                return String(localized: "Couldn't send that. Check your connection and try again.")
            }
        }
        comments[visitId, default: []].append(added)
        var s = counts[visitId] ?? VisitSocial()
        s.comments = comments[visitId]?.count ?? s.comments + 1
        counts[visitId] = s
        return nil
    }

    func delete(_ c: VisitComment, on visitId: String) async {
        let before = comments[visitId] ?? []
        withAnimation(Weight.fade) { comments[visitId]?.removeAll { $0.id == c.id } }
        if var s = counts[visitId] { s.comments = max(0, s.comments - 1); counts[visitId] = s }
        guard !demo else { return }
        do {
            let _: API.Empty = try await API.call("DELETE", "/comments/\(c.id)")
        } catch {
            comments[visitId] = before
            if var s = counts[visitId] { s.comments = before.count; counts[visitId] = s }
            Store.shared.couldntSave(String(localized: "Couldn't delete that comment.")) { [weak self] in
                guard let self else { return false }
                await self.delete(c, on: visitId)
                return !(self.comments[visitId] ?? []).contains(c)
            }
        }
    }

    /// Reported comments disappear for you straight away; two reports hide them for everyone until we look.
    func report(_ c: VisitComment, on visitId: String, reason: String) async {
        struct Body: Encodable { let commentId: String; let reason: String }
        let ok = demo ? true : await Store.shared.saving(String(localized: "Couldn't send your report.")) {
            let _: API.Empty = try await API.call("POST", "/reports", body: Body(commentId: c.id, reason: reason))
        }
        guard ok else { return }
        withAnimation(Weight.fade) { comments[visitId]?.removeAll { $0.id == c.id } }
        if var s = counts[visitId] { s.comments = max(0, s.comments - 1); counts[visitId] = s }
        Store.shared.banner = ReportReason.thanks(reason)
    }

    // MARK: Demo (-demo): believable chilis and a short back-and-forth

    private static func demoPeople(_ visitId: String, count: Int) -> [Friend] {
        let pool = [Friend(id: "f-priya", name: "Priya Nair"), Friend(id: "f-arjun", name: "Arjun Mehta"), Friend(id: "f-mei", name: "Mei Tan"),
                    Friend(id: "f-sam", name: "Sam Okafor")]
        return Array(pool.prefix(max(0, count)))
    }

    private static func demoComments(_ visitId: String, count: Int) -> [VisitComment] {
        let lines: [(Friend, String, Bool)] = [
            (Friend(id: "f-arjun", name: "Arjun Mehta"), "Was it busy? Thinking Friday.", false),
            (Friend(id: "me", name: String(localized: "You")), "Book ahead. The counter goes first.", true),
            (Friend(id: "f-mei", name: "Mei Tan"), "Adding it to my list. Thank you.", false),
        ]
        return lines.prefix(max(0, count)).enumerated().map { i, l in
            VisitComment(id: "\(visitId)-c\(i)", by: l.0, text: l.1, createdAt: .now.addingTimeInterval(Double(i - 3) * 3600), mine: l.2, canDelete: l.2)
        }
    }
}

// MARK: - The like button: a heart and a count. Filled when it's yours.

struct ChiliToggle: View {
    let visitId: String
    let fallback: VisitSocial?
    /// Who it belongs to, for VoiceOver ("Like Priya's take").
    var whose: String = ""
    @ObservedObject private var reactions = Reactions.shared

    var body: some View {
        let s = reactions.social(visitId, fallback: fallback)
        Button {
            Task { await reactions.toggleChili(visitId, from: s) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: s.chilied ? "heart.fill" : "heart").scaledFont(15, .semibold, cap: 1.6)
                    .foregroundStyle(s.chilied ? Ember.ember : Ember.ink3)
                    .contentTransition(.symbolEffect(.replace))
                if s.chilis > 0 {
                    Text("\(s.chilis)").font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(s.chilied ? Ember.ember : Ember.ink2)
                        .contentTransition(.numericText(value: Double(s.chilis)))
                }
            }
            .animation(Weight.fade, value: s)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.circle(.medium))
        .accessibilityLabel(s.chilied ? "Unlike" : (whose.isEmpty ? "Like" : "Like \(whose) take"))
        .accessibilityValue("\(s.chilis) likes")
    }
}

/// The comment count: a speech bubble and a number. Opens the visit, where the conversation is.
struct CommentCount: View {
    let visitId: String
    let fallback: VisitSocial?
    @ObservedObject private var reactions = Reactions.shared
    var body: some View {
        let n = reactions.social(visitId, fallback: fallback).comments
        HStack(spacing: 4) {
            Image(systemName: n > 0 ? "bubble.left.fill" : "bubble.left").scaledFont(13, .semibold, cap: 1.35)
            if n > 0 { Text("\(n)").font(.system(.subheadline, weight: .semibold)).monospacedDigit() }
        }
        .foregroundStyle(n > 0 ? Ember.ink2 : Ember.ink2)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(n == 0 ? "Comment" : "\(n) comments")
    }
}

// MARK: - The conversation under a visit: who liked it, then the comments on one card, the box at the bottom.

struct VisitConversation: View {
    let visitId: String
    let fallback: VisitSocial?
    /// Your own visit: nothing shows until someone has liked it or said something.
    var own = false
    @ObservedObject private var reactions = Reactions.shared
    @State private var draft = ""
    @State private var error: String?
    @State private var sending = false
    @State private var loaded = false
    @FocusState private var typing: Bool

    private var list: [VisitComment] { reactions.comments[visitId] ?? [] }
    private var social: VisitSocial { reactions.social(visitId, fallback: fallback) }
    private var people: [Friend] { reactions.chiliPeople[visitId] ?? [] }
    /// A notification said there's a comment, and it isn't here yet. Your own visit said nothing at all about it meanwhile.
    private var awaited: Bool { own && list.isEmpty && reactions.expected.contains(visitId) && (!loaded || reactions.failed.contains(visitId)) }

    var body: some View {
        // A stack, not a Group: with nothing in it yet a Group isn't there at all, so its task never ran and the comments on
        // your own visits were never asked for.
        VStack(alignment: .leading, spacing: 0) {
            if !own || !list.isEmpty || social.chilis > 0 || awaited {
                VStack(alignment: .leading, spacing: 12) {
                    chiliLine
                    Text("Comments").typo(.group).foregroundStyle(Ember.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 12)
                    if reactions.failed.contains(visitId) && list.isEmpty {
                        LoadFailedRow(title: String(localized: "Couldn't load the comments.")) { await reactions.loadComments(visitId) }
                    } else if awaited {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 44).accessibilityLabel("Comments")
                    } else {
                        card
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: list)
        .task(id: visitId) {
            if let f = fallback, reactions.counts[visitId] == nil { reactions.seed(visitId, f) }
            async let a: Void = AskAgain.until { await reactions.loadComments(visitId); return !reactions.failed.contains(visitId) }
            async let b: Void = reactions.loadChiliPeople(visitId)
            _ = await (a, b)
            loaded = true
        }
    }

    /// "Priya, Arjun and 2 more liked this". The toggle itself sits up by the verdict.
    @ViewBuilder private var chiliLine: some View {
        let words = chiliWords
        if !words.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: social.chilis > 0 ? "heart.fill" : "heart").scaledFont(13, .semibold, cap: 1.6)
                    .foregroundStyle(social.chilis > 0 ? Ember.ember : Ember.ink3)
                    .accessibilityHidden(true)
                Text(words).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .transition(.opacity)
        }
    }

    private var chiliWords: String {
        let n = social.chilis
        if n == 0 { return own ? "" : String(localized: "No likes yet. Be the first.") }
        let you = String(localized: "You")
        let names = people.map { $0.id == Session.shared.user?.id || $0.name == you ? you : FirstName.of($0.name) }
        if names.isEmpty { return String(localized: "\(n) likes") }
        let shown = Array(names.prefix(2))
        let more = max(0, n - shown.count)
        if more > 0 { return String(localized: "\(shown.joined(separator: ", ")) and \(more) more liked this") }
        if shown.count == 2 {
            return shown[0] == you ? String(localized: "You and \(shown[1]) liked this") : String(localized: "\(shown[0]) and \(shown[1]) liked this")
        }
        return shown[0] == you ? String(localized: "You liked this") : String(localized: "\(shown[0]) liked this")
    }

    private var card: some View {
        VStack(spacing: 0) {
            if list.isEmpty && loaded {
                Text(own ? "Nobody's said anything yet." : "Nothing yet. Ask what to order.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 16)
                Hairline()
            }
            ForEach(list) { c in
                row(c).lineBelow()
            }
            composer
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .plate(Corner.shape(Corner.card))
    }

    private func row(_ c: VisitComment) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(friend: c.by, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(c.mine ? String(localized: "You") : c.by.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                    Text(c.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                Text(c.text).font(.system(.body)).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .words()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .contextMenu {
            MenuItems {
                if c.deletable {
                    Button("Delete comment", systemImage: "trash", role: .destructive) { Task { await reactions.delete(c, on: visitId) } }.tint(.red)
                }
                if !c.mine {
                    Menu {
                        ForEach(ReportReason.forWords, id: \.1) { label, reason in
                            Button(label) { Task { await reactions.report(c, on: visitId, reason: reason) } }
                        }
                    } label: { Label("Report comment", systemImage: "flag") }
                }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                TextField(own ? "Reply" : "Add a comment", text: $draft, axis: .vertical)
                    .font(.system(.body))
                    .lineLimit(1...5)
                    .focused($typing)
                    .submitLabel(.send)
                    .onChange(of: draft) { _, new in
                        if error != nil { withAnimation(Weight.fade) { error = nil } }
                        if new.count > 280 { draft = String(new.prefix(280)) }
                    }
                    .padding(.vertical, 12)
                    .accessibilityLabel(own ? "Reply" : "Add a comment")
                let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button { Task { await send() } } label: {
                    Group {
                        if sending { ProgressView().tint(Ember.ink3) }
                        else { Image(systemName: "arrow.up").scaledFont(15, .bold, cap: 1.35).foregroundStyle(empty ? Ember.ink3 : .white) }
                    }
                    .frame(width: 34, height: 34)
                    .background { if empty || sending { Circle().fill(Ember.wash) } else { EmberFill(shape: Circle(), glow: false) } }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .disabled(empty || sending)
                .accessibilityLabel("Send")
            }
            if draft.count > 240 {
                Text("\(280 - draft.count) left").font(.system(.footnote)).foregroundStyle(Ember.ink2).monospacedDigit()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ember)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
    }

    private func send() async {
        guard !sending else { return }
        sending = true
        let e = await reactions.post(draft, on: visitId)
        sending = false
        withAnimation(Weight.fade) {
            error = e
            if e == nil { draft = "" }
        }
    }
}

/// Your own visit's conversation, when the server has it (it needs the server's id, which arrives with a sync).
struct OwnVisitConversation: View {
    let clientKey: String
    @ObservedObject private var reactions = Reactions.shared
    var body: some View {
        if let id = reactions.serverIds[clientKey] ?? (AppConfig.demo && clientKey == "demo-cicheti-2" ? "demo-own-\(clientKey)" : nil) {
            VisitConversation(visitId: id, fallback: AppConfig.demo ? VisitSocial(chilis: 2, chilied: false, comments: 2) : nil, own: true)
        }
    }
}
