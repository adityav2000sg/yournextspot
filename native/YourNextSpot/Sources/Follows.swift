import SwiftUI

// MARK: - Following people, the way Instagram does it
//
// You follow someone: a public account at once, a private one when they say yes. Two people who follow each other are friends,
// and only friends split bills, tag each other and see the day. The rules live on the server (lib/follows.ts); this is what the
// phone knows and shows. Somebody who hasn't chosen public or private yet is still asked to be friends, as before.

/// Where the two of you stand.
struct Relation: Codable, Equatable {
    enum Step: String, Codable { case none, requested, following }
    var youFollow: Step = .none
    var followsYou: Step = .none
    var friends = false
    static let friend = Relation(youFollow: .following, followsYou: .following, friends: true)
}

/// Someone in a list of people.
struct PersonCard: Decodable, Identifiable {
    let person: Friend
    /// "public" or "private"; nil: not chosen yet.
    let account: String?
    let relation: Relation?
    /// You, in somebody else's list.
    let you: Bool
    var id: String { person.id }
    init(_ p: FriendOfFriend) { person = p.person; account = p.account; relation = p.relation; you = false }
    private enum K: String, CodingKey { case account, relation, you }
    init(from d: Decoder) throws {
        person = try Friend(from: d)
        let c = try d.container(keyedBy: K.self)
        account = try c.decodeIfPresent(String.self, forKey: .account)
        relation = try c.decodeIfPresent(Relation.self, forKey: .relation)
        you = try c.decodeIfPresent(Bool.self, forKey: .you) ?? false
    }
}

/// The top of anyone's page: who they are to you, and their numbers (GET /people/:id).
struct PersonPage: Decodable {
    struct Known: Decodable { let count: Int; let people: [Friend] }
    let person: Friend
    let account: String?
    /// friend, follower, anyone, or none.
    let sees: String
    let relation: Relation
    let muted: Bool?
    let followerCount: Int?
    let followingCount: Int?
    let followedBy: Known?
    /// How many spots, said even when you can't see them.
    let spots: Int?
    var open: Bool { sees != "none" }
    /// Their lists of people open for whoever sees their visits, unless they closed them in an older version.
    var listsOpen: Bool { open && account != nil && followedBy != nil }
}

/// "2026-12": all that people who aren't friends are told about when.
enum VisitMonth {
    /// The middle of the month, so it's the same month in every time zone.
    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: 15, hour: 12))
    }
    /// "December", or "December 2025" once it's another year.
    static func text(_ s: String) -> String? {
        guard let d = date(s) else { return nil }
        let t = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year) ? d.formatted(.dateTime.month(.wide)) : d.formatted(.dateTime.month(.wide).year())
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}

@MainActor
final class Follows: ObservableObject {
    static let shared = Follows()
    /// The server can switch following off for everyone. Then all of this is hidden, and friends work as they always have.
    static var on: Bool { !AppConfig.demo && Session.shared.user?.follows == true }

    @Published private var known: [String: Relation] = [:]
    /// Everyone waiting for your yes to follow you. Friend requests from before are in Store.incoming.
    @Published private(set) var asking: [PersonCard] = [] { didSet { Store.shared.settleColours() } }

    /// The ones you said yes to while looking. The server no longer lists them, but their row stays, so Follow back
    /// can't vanish under your thumb. They go when you leave.
    private var answered: Set<String> = []
    private var looking: Set<String> = []

    /// Yeses on their way: the row's tick turns until the server has it.
    @Published private(set) var sending: Set<String> = []
    /// Said no to a moment ago: an answer that left the server before it can't bring the question back.
    private var refused: Set<String> = []

    func reset() { known = [:]; asking = []; answered = []; sending = []; refused = [] }

    /// The requests are on screen somewhere, so what's answered stays put until they aren't.
    var someoneLooking: Bool { !looking.isEmpty }

    /// Friends' card and the requests page both show these rows. Going from one to the other isn't leaving.
    func opened(_ page: String) { looking.insert(page) }
    func left(_ page: String) {
        looking.remove(page)
        guard looking.isEmpty else { return }
        FriendYes.shared.left()
        guard !answered.isEmpty else { return }
        asking.removeAll { answered.contains($0.id) }
        answered = []
    }

    /// Friends are known best by the friends list; anyone else as last heard.
    func relation(_ id: String) -> Relation? {
        if Store.shared.friends.contains(where: { $0.id == id }) { return .friend }
        return known[id]
    }
    func learn(_ id: String, _ r: Relation?) { if let r, known[id] != r { known[id] = r } }
    func learn(_ people: [PersonCard]) { for p in people { learn(p.id, p.relation) } }
    func drop(_ id: String) { known[id] = nil; answered.remove(id); asking.removeAll { $0.id == id } }

    /// The server has your yes: the row says so and offers Follow back, or goes if nobody's looking at it.
    private func said(yesTo p: Friend, friends: Bool) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(Weight.fade) {
            var now = known[p.id] ?? Relation()
            now.followsYou = .following
            known[p.id] = friends ? .friend : now
            if looking.isEmpty { asking.removeAll { $0.id == p.id } } else { answered.insert(p.id) }
        }
    }

    /// Still waiting for an answer. One just answered stays in `asking`, so its row can offer Follow back.
    var waiting: [PersonCard] { asking.filter { relation($0.id)?.followsYou == .requested } }

    private struct People: Decodable { let people: Lossy<PersonCard> }

    func loadRequests() async {
        guard Self.on, API.token != nil else { return }
        let who = Store.shared.owner
        // One lost answer would hide a question from you until the next look, minutes later: asked again first.
        var got: People?
        for n in 0..<3 where got == nil && !Task.isCancelled && Store.shared.owner == who {
            if n > 0 { try? await Task.sleep(for: .seconds(2)) }
            got = try? await API.call("GET", "/follow-requests")
        }
        guard let r = got, Store.shared.owner == who else { return }
        let old = Set(Store.shared.incoming.map(\.id)), gone = Store.shared.hiddenPeople
        // An answer that left the server before your yes reached it still calls them waiting: your yes is newer.
        let fresh = r.people.items.filter { !answered.contains($0.id) && !refused.contains($0.id) }
        learn(fresh)
        var now = fresh.filter { !old.contains($0.id) && !gone.contains($0.id) }
        for (i, p) in asking.enumerated() where answered.contains(p.id) && !gone.contains(p.id) { now.insert(p, at: min(i, now.count)) }
        guard now.map(\.id) != asking.map(\.id) else { asking = now; return }
        withAnimation(Weight.fade) { asking = now }
    }

    /// Follow, or ask to. Says where that left the two of you, nil when it didn't go through.
    @discardableResult
    func follow(_ p: Friend) async -> Relation? {
        struct R: Decodable { let status: String }
        let ok = await Store.shared.saving(String(localized: "That didn't go through.")) {
            let r: R = try await API.call("POST", "/follow/\(p.id)", body: [String: String]())
            var now = self.known[p.id] ?? Relation()
            now.youFollow = r.status == "requested" ? .requested : .following
            now.friends = r.status == "friends"
            if now.friends { await FriendProfiles.shared.meet(p) }
            if now.friends { now.followsYou = .following }
            withAnimation(Weight.fade) {
                self.known[p.id] = now
                // They join your list in the same moment the button says Friends.
                if now.friends { Store.shared.nowFriends(p) }
            }
            if r.status == "requested" { Push.askForFriends() }
            // The rest comes in behind: the button has its answer and doesn't wait for it. Someone who hasn't chosen an account
            // gets a friend request, which is in the friends list.
            Task { if r.status == "requested" { await Store.shared.pullFriends() }; await Session.shared.refresh() }
        }
        return ok ? relation(p.id) : nil
    }

    /// Stop following, or take the request back. They aren't told.
    func unfollow(_ p: Friend) async {
        await Store.shared.saving(String(localized: "That didn't go through.")) {
            _ = try await API.call("DELETE", "/follow/\(p.id)", as: API.Empty.self)
            var now = self.relation(p.id) ?? Relation()
            // They go on following you, unless you've never chosen an account: then nobody was ever told you had followers.
            if now.friends, Session.shared.user?.account == nil { now.followsYou = .none }
            let were = now.friends
            now.youFollow = .none; now.friends = false
            await self.ended(p, were, now)
        }
    }

    /// They stop following you. They aren't told, and you go on following them.
    func remove(_ p: Friend, account: String?) async {
        await Store.shared.saving(String(localized: "That didn't go through.")) {
            _ = try await API.call("DELETE", "/followers/\(p.id)", as: API.Empty.self)
            var now = self.relation(p.id) ?? Relation()
            if now.friends, account == nil { now.youFollow = .none }
            let were = now.friends
            now.followsYou = .none; now.friends = false
            await self.ended(p, were, now)
        }
    }

    private func ended(_ p: Friend, _ wereFriends: Bool, _ now: Relation) async {
        known[p.id] = now
        if wereFriends { Store.shared.friendEnded(p) } else { Store.shared.outgoingEnded(p) }
        FriendProfiles.shared.forget(p.id)
        await Session.shared.refresh()
        if wereFriends { await Store.shared.pullFriends() }
    }

    /// Yes waits for the server and says so meanwhile. No takes the question away at once; it comes back if that didn't go through.
    @discardableResult
    func answer(_ p: Friend, yes: Bool) async -> Bool {
        struct R: Decodable { let status: String }
        guard !sending.contains(p.id) else { return false }
        if yes {
            sending.insert(p.id)
            defer { sending.remove(p.id) }
            return await Store.shared.saving(String(localized: "That didn't go through.")) {
                let r: R = try await API.call("POST", "/followers/\(p.id)/accept", body: [String: String]())
                if r.status == "friends" { await FriendProfiles.shared.meet(p) }
                self.said(yesTo: p, friends: r.status == "friends")
                if r.status == "friends" { Store.shared.nowFriends(p) }
                Task { await Session.shared.refresh() }
            }
        }
        let was = known[p.id] ?? Relation(followsYou: .requested), at = asking.firstIndex { $0.id == p.id }
        let card = at.map { asking[$0] }
        refused.insert(p.id)
        withAnimation(Weight.fade) {
            known[p.id, default: was].followsYou = .none
            asking.removeAll { $0.id == p.id }
        }
        let ok = await Store.shared.saving(String(localized: "That didn't go through.")) {
            _ = try await API.call("DELETE", "/followers/\(p.id)", as: API.Empty.self)
            withAnimation(Weight.fade) { self.known[p.id, default: was].followsYou = .none; self.asking.removeAll { $0.id == p.id } }
            Task { await Session.shared.refresh() }
        }
        refused.remove(p.id)
        if !ok {
            withAnimation(Weight.fade) {
                known[p.id] = was
                if let card, let at, !asking.contains(where: { $0.id == p.id }) { asking.insert(card, at: min(at, asking.count)) }
            }
        }
        return ok
    }
}

// MARK: - The one button

/// Follow, Requested, Following or Friends, and what tapping each one does.
struct FollowButton: View {
    let person: Friend
    /// They've chosen public or private. If not, it asks to be friends, and says so.
    var chosen = true
    /// What this page last heard, for when nothing newer is known.
    var last: Relation? = nil
    var height: CGFloat = 44
    var wide = false
    var changed: () -> Void = {}
    @EnvironmentObject var store: Store
    @ObservedObject private var follows = Follows.shared
    @State private var working = false
    @State private var asking = false

    private var now: Relation { follows.relation(person.id) ?? last ?? Relation() }
    private var first: String { TasteMatch.first(person.name) }
    private var title: String {
        if now.friends { return String(localized: "Friends") }
        switch now.youFollow {
        case .following: return String(localized: "Following")
        case .requested: return String(localized: "Requested")
        case .none: return !chosen ? String(localized: "Add") : now.followsYou == .following ? String(localized: "Follow back") : String(localized: "Follow")
        }
    }

    var body: some View {
        Group {
            if now.youFollow == .none {
                EmberButton(title: title, height: height, wide: wide, working: working) { follow() }
            } else {
                // The arrow says there's something behind it, and nothing ends on the first tap.
                Menu {
                    MenuItems {
                        Button(now.youFollow == .requested ? "Cancel request" : "Unfollow", systemImage: "person.badge.minus", role: .destructive) { asking = true }.tint(.red)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(title)
                        Image(systemName: "chevron.down").scaledFont(11, .bold, cap: 1.35).accessibilityHidden(true)
                    }
                }
                .buttonStyle(.glass(height: height, wide: wide))
                .allowsHitTesting(!working)
            }
        }
        .animation(Weight.fade, value: now.youFollow)
        .accessibilityLabel("\(title), \(person.name)")
        .confirmationDialog(now.youFollow == .requested ? "Cancel your request to \(first)?" : "Unfollow \(first)?", isPresented: $asking, titleVisibility: .visible) {
            Button(now.youFollow == .requested ? "Cancel request" : "Unfollow", role: .destructive) { unfollow() }
            Button("Keep it", role: .cancel) {}
        } message: {
            if now.friends { Text("You'll stop being friends. They aren't told.") }
            else if now.youFollow == .following { Text("They aren't told.") }
        }
        .sensoryFeedback(.selection, trigger: now.youFollow)
    }

    private func follow() {
        guard !working else { return }
        working = true
        Task {
            follows.learn(person.id, now)
            // No banner: the button says Friends where you tapped, and the row above it says so too.
            await follows.follow(person)
            working = false
            changed()
        }
    }

    private func unfollow() {
        working = true
        Task {
            follows.learn(person.id, now)
            await follows.unfollow(person)
            working = false
            changed()
        }
    }
}

// MARK: - People in lists

/// Face and name, which open their page, then whatever this list lets you do.
struct PersonRow<Trailing: View>: View {
    let card: PersonCard
    var line: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            if card.you { face } else {
                NavigationLink(value: Route.friend(card.person)) { face }.buttonStyle(.row)
                    .accessibilityHint("Opens their page")
            }
            trailing().fixedSize()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 64)
    }

    private var face: some View {
        HStack(spacing: 16) {
            Avatar(friend: card.person, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.person.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if let l = line ?? card.person.username.map({ "@" + $0 }) {
                    Text(verbatim: l).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).words()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Someone asking to follow you: the same cross and tick as every other question. After a yes, Follow back.
struct FollowRequestRow: View {
    let card: PersonCard
    @ObservedObject private var follows = Follows.shared
    private var answered: Bool { follows.relation(card.id)?.followsYou == .following }
    private var line: String {
        !answered ? String(localized: "Wants to follow you") : follows.relation(card.id)?.friends == true ? String(localized: "Friends now") : String(localized: "Follows you now")
    }

    var body: some View {
        PersonRow(card: card, line: line) {
            if answered {
                FollowButton(person: card.person, chosen: card.account != nil, last: card.relation).transition(.opacity)
            } else {
                AnswerButtons(name: card.person.name, working: follows.sending.contains(card.id)) { yes in
                    Task { await follows.answer(card.person, yes: yes) }
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: answered)
        .transition(.opacity)
    }
}

enum FollowSide: String, Hashable, CaseIterable {
    case followers, following
    var title: String { self == .followers ? String(localized: "Followers") : String(localized: "Following") }
}

/// Followers and following: yours, or somebody else's when you can see their visits.
struct FollowListView: View {
    /// nil: yours.
    let owner: Friend?
    @State var side: FollowSide
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var follows = Follows.shared
    private struct Page: Decodable { let hidden: Bool; let people: Lossy<PersonCard>; let next: Int? }
    private struct Loaded { var people: [PersonCard] = []; var next: Int?; var hidden = false }
    @State private var lists: [FollowSide: Loaded] = [:]
    @State private var failed = false
    @State private var loading = false
    @State private var query = ""
    @State private var removing: PersonCard?

    private var q: String { query.trimmingCharacters(in: .whitespaces) }
    private var shown: [PersonCard] {
        let gone = store.hiddenPeople
        return (lists[side]?.people ?? []).filter { p in
            guard !gone.contains(p.id) else { return false }
            // Yours change under your hands: someone removed or unfollowed leaves the list at once.
            if owner == nil, let r = follows.relation(p.id), (side == .followers ? r.followsYou : r.youFollow) != .following { return false }
            return q.isEmpty || p.person.name.localizedCaseInsensitiveContains(q) || (p.person.username ?? "").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        let list = lists[side], people = shown
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Picker("Show", selection: $side) { ForEach(FollowSide.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 12)
                if list?.hidden == true {
                    note(String(localized: "Follow them to see this list."))
                } else if list == nil {
                    if failed { LoadFailedRow { await load(side) } } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
                } else if people.isEmpty, list?.next == nil {
                    note(!q.isEmpty ? String(localized: "Nobody called that.")
                         : side == .followers ? String(localized: "No followers yet.") : owner == nil ? String(localized: "You don't follow anyone yet.") : String(localized: "They don't follow anyone yet."))
                } else {
                    ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                        row(p).lineAbove(i > 0)
                    }
                    if list?.next != nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24).id(list?.next)
                            .onAppear { Task { await load(side, more: true) } }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(owner.map { TasteMatch.first($0.name) } ?? String(localized: "Your people"))
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .modifier(SearchWhenLong(on: (lists[side]?.people.count ?? 0) > 8, query: $query))
        .pullToRefresh { await load(side) }
        .task(id: side) { if lists[side] == nil { await load(side) } }
        // Looking for a name goes through the whole list, not only the part that's here.
        .task(id: "\(side.rawValue)|\(q)") { while !q.isEmpty, !failed, !Task.isCancelled, lists[side]?.next != nil { await load(side, more: true) } }
    }

    @ViewBuilder private func row(_ p: PersonCard) -> some View {
        if owner == nil, side == .followers {
            let both = follows.relation(p.id)?.friends ?? p.relation?.friends ?? false
            PersonRow(card: p, line: both ? String(localized: "You follow each other") : String(localized: "Follows you")) {
                Button("Remove") { removing = p }.buttonStyle(.glass(height: 44))
                    .accessibilityLabel("Remove \(p.person.name)")
                    .confirmationDialog("Remove \(TasteMatch.first(p.person.name)) as a follower?", isPresented: Binding(get: { removing?.id == p.id }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { Task { await follows.remove(p.person, account: p.account) } }
                    } message: { Text(both ? "You'll stop being friends. They aren't told." : "They aren't told.") }
            }
        } else {
            PersonRow(card: p) {
                if p.you { Text("You").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2) }
                else { FollowButton(person: p.person, chosen: p.account != nil, last: p.relation) }
            }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
    }

    private func load(_ s: FollowSide, more: Bool = false) async {
        guard !more || !loading else { try? await Task.sleep(for: .milliseconds(100)); return }
        loading = true
        defer { loading = false }
        let from = more ? lists[s]?.next : nil
        do {
            let p: Page = try await API.call("GET", "/people/\(owner?.id ?? "me")/\(s.rawValue)", query: from.map { ["from": "\($0)"] } ?? [:])
            follows.learn(p.people.items)
            var l = more ? lists[s] ?? Loaded() : Loaded()
            let have = Set(l.people.map(\.id))
            l.people += p.people.items.filter { !have.contains($0.id) }
            l.next = p.next; l.hidden = p.hidden
            lists[s] = l
            failed = false
        } catch is CancellationError {
        } catch { failed = true }
    }
}

/// "12 followers   9 following", each opening its list.
struct FollowNumbers: View {
    /// nil: yours.
    var owner: Friend?
    var spots: Int? = nil
    let followers: Int
    let following: Int
    var open = true

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            if let spots { number(spots, countLabel(String(localized: "\(spots) spots"))) }
            side(.followers, followers, countLabel(String(localized: "\(followers) followers")))
            side(.following, following, String(localized: "following"))
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func side(_ s: FollowSide, _ n: Int, _ label: String) -> some View {
        if open {
            NavigationLink(value: Route.follows(owner, s)) { number(n, label) }.buttonStyle(.plain)
                .accessibilityHint("Opens the list")
                .accessibilityIdentifier("open.\(s.rawValue)")
        } else { number(n, label) }
    }

    private func number(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(n.formatted()).typo(.group).foregroundStyle(Ember.ink)
            Text(label).font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Public or private

/// What each kind of account means, in the same words everywhere it's chosen.
enum AccountWords {
    static var isPublic: String { String(localized: "Anyone on Chili can follow you and see your spots, photos and verdicts.") }
    static var isPrivate: String { String(localized: "Only people you say yes to see your spots, photos and verdicts.") }
    /// Never shown to anyone but friends, whatever you choose.
    static var closer: String { String(localized: "Friends are people who follow each other. Only they see the exact day. \"Just me\" visits never show.") }
}

/// Asked once of everyone who joined before there were accounts to follow. Closed without an answer, nothing changes.
struct AccountChoice: View {
    var done: (String?) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var follows = Follows.shared
    @State private var pick: String?

    static let askedKey = "asked.account"
    static func due(_ u: MeUser?) -> Bool {
        guard let u, u.follows == true, u.account == nil else { return false }
        #if !APPCLIP
        // Nobody known to be under 18 is offered to go public.
        if AgeBand.isMinor { return false }
        #endif
        return !UserDefaults.standard.bool(forKey: askedKey)
    }

    var body: some View {
        SnugSheet {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("You can follow people now").typo(.title).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text("Your friends are still your friends. Only they can see your spots, until you choose.")
                        .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 12) {
                    choice("public", "globe", String(localized: "Public account"), AccountWords.isPublic + " " + store.waitingLine)
                    choice("private", "lock.fill", String(localized: "Private account"), AccountWords.isPrivate)
                }
                Text(AccountWords.closer).font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    EmberButton(title: String(localized: "Continue")) { done(pick) }.disabled(pick == nil)
                    TextLink(title: String(localized: "Not now")) { done(nil) }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
        }
        .sensoryFeedback(.selection, trigger: pick)
    }

    private func choice(_ value: String, _ icon: String, _ title: String, _ detail: String) -> some View {
        let on = pick == value
        return Button { withAnimation(Weight.fade) { pick = value } } label: {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(detail.trimmingCharacters(in: .whitespaces)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ember).opacity(on ? 1 : 0).accessibilityHidden(true)
            }
            .padding(16).contentShape(Rectangle())
            .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .overlay { if on { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Ember.ember, lineWidth: 2) } }
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("account.\(value)")
    }
}

extension Store {
    /// "Your 2 waiting requests will be accepted." Going public says yes to everyone waiting. Empty when nobody is.
    @MainActor var waitingLine: String {
        let n = incoming.count + Follows.shared.waiting.count
        return n == 0 ? "" : String(localized: "Your \(n) waiting requests will be accepted.")
    }
}
