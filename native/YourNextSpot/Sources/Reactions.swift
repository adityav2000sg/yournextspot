import SwiftUI

// MARK: - Chilis and comments on visits (G10). One reaction, a chili, and a short conversation under a visit.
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

@MainActor
final class Reactions: ObservableObject {
    static let shared = Reactions()

    /// Counts changed on this phone since the feed last came in (a chili given, a comment sent), so every row agrees.
    @Published private(set) var counts: [String: VisitSocial] = [:]
    @Published private(set) var comments: [String: [VisitComment]] = [:]
    @Published private(set) var chiliPeople: [String: [Friend]] = [:]
    /// Visits whose comments couldn't be loaded (shown as a retry row, not as "no comments").
    @Published private(set) var failed: Set<String> = []
    /// Your own visits' server ids, by client key: comments and pushes name the server's id.
    @Published private(set) var serverIds: [String: String] = UserDefaults.standard.dictionary(forKey: "visit.serverIds") as? [String: String] ?? [:]
    private var busy: Set<String> = []

    private var demo: Bool { AppConfig.demo }

    func social(_ visitId: String, fallback: VisitSocial?) -> VisitSocial { counts[visitId] ?? fallback ?? VisitSocial() }

    /// The feed came in fresh: its counts win again, except for a chili still on its way.
    func feedArrived() { counts = counts.filter { busy.contains($0.key) } }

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
        counts = [:]; comments = [:]; chiliPeople = [:]; failed = []; serverIds = [:]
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
            Store.shared.couldntSave(String(localized: "Couldn't save your chili.")) { [weak self] in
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
        withAnimation(.easeOut(duration: 0.2)) { comments[visitId]?.removeAll { $0.id == c.id } }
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
        withAnimation(.easeOut(duration: 0.2)) { comments[visitId]?.removeAll { $0.id == c.id } }
        if var s = counts[visitId] { s.comments = max(0, s.comments - 1); counts[visitId] = s }
        Store.shared.banner = String(localized: "Thanks. We'll look at it within 24 hours.")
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

// MARK: - The chili toggle: a quiet glyph and a count. Ember when it's yours.

struct ChiliToggle: View {
    let visitId: String
    let fallback: VisitSocial?
    /// Who it belongs to, for VoiceOver ("Give Priya's take a chili").
    var whose: String = ""
    @ObservedObject private var reactions = Reactions.shared

    var body: some View {
        let s = reactions.social(visitId, fallback: fallback)
        Button {
            Task { await reactions.toggleChili(visitId, from: s) }
        } label: {
            HStack(spacing: 5) {
                Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
                    .scaledFrame(15)
                    .foregroundStyle(s.chilied ? Ember.ember : Ember.ink3)
                    .opacity(s.chilied ? 1 : 0.8)
                if s.chilis > 0 {
                    Text("\(s.chilis)").font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(s.chilied ? Ember.ember : Ember.ink2)
                        .contentTransition(.numericText(value: Double(s.chilis)))
                }
            }
            .animation(.easeOut(duration: 0.2), value: s)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.circle(.medium))
        .accessibilityLabel(s.chilied ? "Take back your chili" : (whose.isEmpty ? "Give it a chili" : "Give \(whose) take a chili"))
        .accessibilityValue("\(s.chilis) chilis")
    }
}

/// The comment count: a speech bubble and a number. Opens the visit, where the conversation is.
struct CommentCount: View {
    let visitId: String
    let fallback: VisitSocial?
    @ObservedObject private var reactions = Reactions.shared
    var body: some View {
        let n = reactions.social(visitId, fallback: fallback).comments
        HStack(spacing: 5) {
            Image(systemName: n > 0 ? "bubble.left.fill" : "bubble.left").scaledFont(13, .semibold, cap: 1.35)
            if n > 0 { Text("\(n)").font(.system(.subheadline, weight: .semibold)).monospacedDigit() }
        }
        .foregroundStyle(n > 0 ? Ember.ink2 : Ember.ink3)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(n == 0 ? "Comment" : "\(n) comments")
    }
}

private extension View {
    /// A square glyph that grows with Dynamic Type.
    func scaledFrame(_ side: CGFloat) -> some View { modifier(ScaledSquare(side: side)) }
}

private struct ScaledSquare: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1
    let side: CGFloat
    func body(content: Content) -> some View {
        let s = side * min(scale, 1.6)
        return content.frame(width: s, height: s)
    }
}

// MARK: - The conversation under a visit: who gave it a chili, then the comments on one card, the box at the bottom.

struct VisitConversation: View {
    let visitId: String
    let fallback: VisitSocial?
    /// Your own visit: nothing shows until someone has given it a chili or said something.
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

    var body: some View {
        Group {
            if !own || !list.isEmpty || social.chilis > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    chiliLine
                    Text("Comments").font(Typo.display(20)).tracking(-0.4).foregroundStyle(Ember.ink)
                        .accessibilityAddTraits(.isHeader)
                    if reactions.failed.contains(visitId) && list.isEmpty {
                        LoadFailedRow(title: String(localized: "Couldn't load the comments.")) { await reactions.loadComments(visitId) }
                    } else {
                        card
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: list)
        .task(id: visitId) {
            if let f = fallback, reactions.counts[visitId] == nil { reactions.seed(visitId, f) }
            async let a: Void = reactions.loadComments(visitId)
            async let b: Void = reactions.loadChiliPeople(visitId)
            _ = await (a, b)
            loaded = true
        }
    }

    /// "Priya, Arjun and 2 more gave it a chili". The toggle itself sits up by the verdict.
    @ViewBuilder private var chiliLine: some View {
        let words = chiliWords
        if !words.isEmpty {
            HStack(spacing: 8) {
                Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().scaledFrame(14)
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
        if n == 0 { return own ? "" : String(localized: "No chilis yet. Be the first.") }
        let you = String(localized: "You")
        let names = people.map { $0.id == Session.shared.user?.id || $0.name == you ? you : ($0.name.split(separator: " ").first.map(String.init) ?? $0.name) }
        if names.isEmpty { return String(localized: "\(n) chilis") }
        let shown = Array(names.prefix(2))
        let more = max(0, n - shown.count)
        if more > 0 { return String(localized: "\(shown.joined(separator: ", ")) and \(more) more gave it a chili") }
        if shown.count == 2 {
            return shown[0] == you ? String(localized: "You and \(shown[1]) gave it a chili") : String(localized: "\(shown[0]) and \(shown[1]) gave it a chili")
        }
        return shown[0] == you ? String(localized: "You gave it a chili") : String(localized: "\(shown[0]) gave it a chili")
    }

    private var card: some View {
        VStack(spacing: 0) {
            if list.isEmpty && loaded {
                Text(own ? "Nobody's said anything yet." : "Nothing yet. Ask what to order.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
                EmberHairline(inset: 0)
            }
            ForEach(list) { c in
                row(c)
                EmberHairline(inset: 44)
            }
            composer
        }
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
    }

    private func row(_ c: VisitComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(friend: c.by, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(c.mine ? String(localized: "You") : c.by.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                    Text(c.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        .font(.system(.caption)).foregroundStyle(Ember.ink3).lineLimit(1)
                }
                Text(c.text).font(.system(.body)).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .contextMenu {
            if c.deletable {
                Button("Delete comment", systemImage: "trash", role: .destructive) { Task { await reactions.delete(c, on: visitId) } }
            }
            if !c.mine {
                Menu {
                    ForEach([(String(localized: "Inappropriate"), "inappropriate"), (String(localized: "Spam"), "spam"), (String(localized: "Harassment"), "harassment"), (String(localized: "Something else"), "other")], id: \.1) { label, reason in
                        Button(label) { Task { await reactions.report(c, on: visitId, reason: reason) } }
                    }
                } label: { Label("Report comment", systemImage: "flag") }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField(own ? "Reply" : "Add a comment", text: $draft, axis: .vertical)
                    .font(.system(.body))
                    .lineLimit(1...5)
                    .focused($typing)
                    .submitLabel(.send)
                    .onChange(of: draft) { _, new in
                        if error != nil { withAnimation(.easeOut(duration: 0.2)) { error = nil } }
                        if new.count > 280 { draft = String(new.prefix(280)) }
                    }
                    .padding(.vertical, 12)
                    .accessibilityLabel(own ? "Reply" : "Add a comment")
                let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button { Task { await send() } } label: {
                    Group {
                        if sending { ProgressView().tint(Ember.ink3) }
                        else { Image(systemName: "arrow.up").scaledFont(15, .bold, cap: 1.35).foregroundStyle(.white) }
                    }
                    .frame(width: 34, height: 34)
                    .emberFill(Circle(), glow: false)
                    .opacity(empty ? 0.4 : 1)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.circle(.medium))
                .disabled(empty || sending)
                .accessibilityLabel("Send")
            }
            if draft.count > 240 {
                Text("\(280 - draft.count) left").font(.system(.caption)).foregroundStyle(Ember.ink3).monospacedDigit()
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ember)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
    }

    private func send() async {
        guard !sending else { return }
        sending = true
        let e = await reactions.post(draft, on: visitId)
        sending = false
        withAnimation(.easeOut(duration: 0.2)) {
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
