import SwiftUI

// MARK: - Activity: what friends did about you, newest first (GET /activity)
//
// Likes, comments and replies, friend requests and yeses, who joined, and who logged somewhere with you. The same
// things the alerts say, so one that was swiped away can still be found. Opening the page marks it all seen.

struct ActivityPage: Hashable {}

struct ActivityItem: Decodable, Identifiable {
    enum Kind: String { case like, comment, reply, request, yes, added, joined, outing, because, addedTo, tab, followed, followRequest, followYes }
    let id: String
    let kind: String
    let by: Friend
    let visitId: String?
    let visitOwnerId: String?
    let placeName: String?
    let text: String?
    let createdAt: Date
    /// The shared visit a friend added to.
    var outingId: String? = nil
    /// Where you stand now, on who followed you and who said yes.
    var relation: Relation? = nil
    /// nil for something this version doesn't know yet: the row is left out.
    var what: Kind? { Kind(rawValue: kind) }
}

@MainActor
final class ActivityStore: ObservableObject {
    static let shared = ActivityStore()
    @Published private(set) var items: [ActivityItem]?
    /// How many came in since you last opened the page: the number on the heart.
    @Published private(set) var unseen = 0
    @Published private(set) var failed = false
    /// There are older ones: "Show more" at the end.
    @Published private(set) var more = false
    private var before: String?
    private var loadedAt: Date?
    @Published private(set) var loading = false

    func reset() { items = nil; unseen = 0; failed = false; more = false; before = nil; loadedAt = nil }

    /// What this version understands, so the server doesn't count anything it can't show.
    private static var asks: [String: String] { ["because": "1", "table": "1"].merging(Follows.on ? ["follows": "1"] : [:]) { $1 } }

    private struct Page: Decodable { let items: Lossy<ActivityItem>; let unseen: Int?; let nextBefore: String? }

    /// Friends is on screen: at most every 20 seconds, unless you pulled to refresh or opened the page.
    func load(force: Bool = false) async {
        if AppConfig.demo { if items == nil { items = Launch.early ? [] : Self.demo; unseen = Launch.early ? 0 : 2 }; return }
        // The page opened while Friends was still asking: leaving Friends calls that one off, and with nobody asking again
        // the page kept spinning. So it waits for that answer, and asks for itself when there wasn't one.
        if force {
            while loading { guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return } }
            if let loadedAt, items != nil, Date.now.timeIntervalSince(loadedAt) < 1 { return }
        }
        guard API.token != nil, !loading, force || loadedAt.map({ Date.now.timeIntervalSince($0) > 20 }) ?? true else { return }
        loading = true
        defer { loading = false }
        let who = Store.shared.owner
        do {
            let p: Page = try await API.call("GET", "/activity", query: Self.asks)
            guard Store.shared.owner == who else { return }
            items = p.items.items.filter { $0.what != nil }
            for i in p.items.items { Follows.shared.learn(i.by.id, i.relation) }
            unseen = p.unseen ?? 0
            before = p.nextBefore
            more = before != nil
            failed = false
            loadedAt = .now
        } catch {
            if Store.shared.owner == who, !Task.isCancelled { failed = true }
        }
    }

    func loadMore() async {
        guard !loading, !AppConfig.demo, let from = before else { return }
        loading = true
        defer { loading = false }
        let who = Store.shared.owner
        guard let p: Page = try? await API.call("GET", "/activity", query: Self.asks.merging(["before": from]) { $1 }), Store.shared.owner == who else { return }
        let have = Set((items ?? []).map(\.id))
        let new = p.items.items.filter { $0.what != nil && !have.contains($0.id) }
        items = (items ?? []) + new
        for i in new { Follows.shared.learn(i.by.id, i.relation) }
        before = p.nextBefore
        more = before != nil
    }

    func markSeen() async {
        guard unseen > 0 else { return }
        unseen = 0
        guard !AppConfig.demo else { return }
        _ = try? await API.send("POST", "/activity/seen")
    }

    private static var demo: [ActivityItem] {
        func at(_ hours: Double) -> Date { .now.addingTimeInterval(-hours * 3600) }
        let priya = Friend(id: "f-priya", name: "Priya"), arjun = Friend(id: "f-arjun", name: "Arjun"), mei = Friend(id: "f-mei", name: "Mei")
        return [
            .init(id: "a1", kind: "like", by: priya, visitId: nil, visitOwnerId: "me", placeName: "Burnt Ends", text: nil, createdAt: at(1)),
            .init(id: "a2", kind: "comment", by: arjun, visitId: nil, visitOwnerId: "me", placeName: "Burnt Ends", text: "Counter or table?", createdAt: at(3)),
            .init(id: "a4", kind: "because", by: arjun, visitId: nil, visitOwnerId: "f-arjun", placeName: "Cicheti", text: nil, createdAt: at(26)),
            .init(id: "a3", kind: "yes", by: mei, visitId: nil, visitOwnerId: nil, placeName: nil, text: nil, createdAt: at(30)),
        ]
    }
}

/// A date as the server's `before` reads it, to the millisecond.
enum FeedDate {
    static func text(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}

/// A round button at the top of a page, with how much is new behind it.
struct HeaderIcon: View {
    let icon: String
    let count: Int
    var body: some View {
        Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Ember.ink)
            .frame(width: 44, height: 44).quiet(Circle()).contentShape(Circle())
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                        .background(Ember.ember, in: Capsule())
                        .offset(x: 4, y: -4)
                        .transition(.opacity)
                }
            }
    }
}

/// The heart at the top of Friends, with a number on it while there's something new.
struct ActivityButton: View {
    @ObservedObject private var activity = ActivityStore.shared
    var body: some View {
        let n = activity.unseen
        NavigationLink(value: ActivityPage()) {
            HeaderIcon(icon: "heart", count: n)
        }
        .buttonStyle(.circle)
        .animation(Weight.fade, value: n)
        .accessibilityLabel("Activity")
        .accessibilityValue(n > 0 ? String(localized: "\(n) new") : "")
    }
}

struct ActivityView: View {
    /// Opens a friend's Passport on this tab.
    var onFriend: (Friend) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var activity = ActivityStore.shared
    @ObservedObject private var follows = Follows.shared
    /// The ones that were new when the page opened keep their dot while you read.
    @State private var fresh: Set<String> = []
    @State private var opening: String?

    var body: some View {
        let blocked = Set(store.blocked.map(\.id))
        let items = activity.items?.filter { !blocked.contains($0.by.id) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let items, !items.isEmpty {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                        row(a).lineAbove(i > 0)
                    }
                    if activity.more { ShowMore(loading: activity.loading) { Task { await activity.loadMore() } } }
                } else if items != nil {
                    Text("Nothing yet. Likes, comments and friend requests show up here.")
                        .font(.system(.body)).foregroundStyle(Ember.ink2).padding(.top, 24)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.friends.isEmpty { InviteShareLink { Label("Send your invite", systemImage: "square.and.arrow.up") }.buttonStyle(.ember).padding(.top, 20) }
                } else if activity.failed {
                    LoadFailedRow { await activity.load(force: true) }.padding(.top, 12)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .pullToRefresh { await activity.load(force: true); await settle() }
        .task { await activity.load(force: true); await settle() }
    }

    private func settle() async {
        fresh.formUnion((activity.items ?? []).prefix(activity.unseen).map(\.id))
        await activity.markSeen()
    }

    private func row(_ a: ActivityItem) -> some View {
        HStack(spacing: 12) {
            line(a)
            // Follow them back from right here. Friends already: nothing left to do.
            if a.what == .followed, follows.relation(a.by.id)?.friends != true {
                FollowButton(person: a.by, last: a.relation).fixedSize()
            }
        }
    }

    private func line(_ a: ActivityItem) -> some View {
        Button { open(a) } label: {
            HStack(alignment: .center, spacing: 16) {
                Avatar(friend: a.by, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    words(a).font(.system(.body)).foregroundStyle(Ember.ink)
                    if let t = a.text, !t.isEmpty {
                        Text(t).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2)
                    }
                    Text(FriendListRow.agoAlone(a.createdAt)).font(.system(.footnote)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).words()
                if opening == a.id {
                    ProgressView().tint(Ember.ink3)
                } else if fresh.contains(a.id) {
                    Circle().fill(Ember.ember).frame(width: 8, height: 8).accessibilityLabel("New")
                }
            }
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
    }

    private func words(_ a: ActivityItem) -> Text {
        let who = Text(TasteMatch.first(a.by.name)).fontWeight(.semibold)
        let place = (a.placeName ?? "").ifEmpty(String(localized: "your spot"))
        switch a.what {
        case .like: return Text("\(who) liked your visit to \(place)")
        case .comment: return Text("\(who) commented on \(place)")
        case .reply: return Text("\(who) replied on \(place)")
        case .request: return Text("\(who) wants to be friends")
        case .yes: return Text("\(who) said yes. You're friends now.")
        case .added: return Text("\(who) added you as a friend")
        case .joined: return Text("\(who) joined Chili")
        case .outing: return Text("\(who) logged \(place) with you")
        case .because: return Text("\(who) loved \(place), thanks to you")
        case .addedTo: return Text("\(who) added to your visit to \(place)")
        case .tab: return Text("\(who) sent you the tab")
        case .followed: return Text("\(who) started following you")
        case .followRequest: return Text("\(who) wants to follow you")
        case .followYes: return Text("\(who) said yes. You follow them now.")
        case nil: return who
        }
    }

    private func open(_ a: ActivityItem) {
        let router = AppRouter.shared
        let friend = store.friends.first { $0.id == a.by.id }
        switch a.what {
        case .request:
            // Still waiting: the requests page. Answered already: their Passport, if it was a yes.
            if store.incoming.contains(where: { $0.id == a.by.id }) { router.openRequests = true } else { onFriend(friend ?? a.by) }
        case .followRequest: router.openRequests = true
        case .followed, .followYes: onFriend(a.by)
        case .yes, .added:
            onFriend(friend ?? a.by)   // not friends any more: their page says so, rather than nothing happening
        case .joined:
            if let friend { onFriend(friend) } else { router.openJoined = JoinedRef(id: a.by.id, name: a.by.name) }
        case .outing:
            // "outing:<id>": the shared visit itself.
            if a.id.hasPrefix("outing:") { router.openOuting = OutingRef(id: String(a.id.dropFirst(7))) }
        case .addedTo:
            guard let id = a.outingId, opening == nil else { return }
            opening = a.id
            Task { await PushRoutes.openShared(id); opening = nil }
        case .tab:
            #if !APPCLIP
            Task { await TabStore.shared.load() }
            router.openTabWith = "u:" + a.by.id
            router.openTab = true
            #else
            break
            #endif
        default:
            openVisit(a)
        }
    }

    private func openVisit(_ a: ActivityItem) {
        guard let id = a.visitId, opening == nil else { return }
        opening = a.id
        Task {
            defer { opening = nil }
            if let owner = a.visitOwnerId, owner != Session.shared.user?.id { await PushRoutes.openFriendsVisit(id, owner: owner) }
            else { await PushRoutes.openVisit(id) }
        }
    }
}

/// The end of a list that has more: the next page comes when it's asked for, never by itself. The UK's rule for under-16s
/// (draft, May 2027) is about lists that keep loading, and nobody has to scroll without an end.
struct ShowMore: View {
    let loading: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                Text("Show more").opacity(loading ? 0 : 1)
                if loading { ProgressView() }
            }
        }
        .buttonStyle(.glass(height: 44)).disabled(loading)
        .frame(maxWidth: .infinity).padding(.top, 24)
        .accessibilityIdentifier("show-more")
    }
}

// MARK: - Everything from friends: the feed, as far back as it goes

struct FriendFeedPage: Hashable {}

struct FriendFeedView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var follows = Follows.shared
    @State private var reporting: FriendVisit?
    @State private var older: [FriendVisit] = []
    @State private var cursor: String?
    @State private var done = AppConfig.demo
    @State private var loading = false
    @State private var failed = false

    private var all: [FriendVisit] {
        if Follows.on {
            // In the server's order: only it knows when somebody who isn't a friend logged theirs.
            let gone = store.hiddenPeople, muted = Set(store.friends.filter { $0.muted == true }.map(\.id))
            var seen = Set<String>()
            return older.filter { !store.reportedVisits.contains($0.id) && !gone.contains($0.friend.id) && !muted.contains($0.friend.id) && follows.relation($0.friend.id)?.youFollow != Relation.Step.none && seen.insert($0.id).inserted }
        }
        // Someone removed, blocked or muted while this is open goes from here too.
        let show = Set(store.friends.filter { $0.muted != true }.map(\.id))
        var seen = Set<String>()
        return (store.friendVisits + older).filter { !store.reportedVisits.contains($0.id) && show.contains($0.friend.id) && seen.insert($0.id).inserted }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        let rows = all
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, v in
                    HStack(spacing: 0) {
                        ZoomLink(value: Route.friendVisit(v)) { FeedVisitRow(visit: v) }
                            .buttonStyle(.row)
                            .contextMenu {
                                MenuItems {
                                    if !store.visited(v.place) {
                                        let on = store.wantToGo.contains(v.place)
                                        Button(on ? "Take off your Hit list" : "Add to Hit list", systemImage: on ? "minus.circle" : "plus.circle") { store.wantFrom(v) }
                                    }
                                    Button("Report visit", systemImage: "flag") { reporting = v }
                                }
                            }
                        ChiliToggle(visitId: v.id, fallback: v.social, whose: String(localized: "\(TasteMatch.first(v.friend.name))'s"))
                        ZoomLink(value: Route.friendVisit(v)) { CommentCount(visitId: v.id, fallback: v.social) }
                            .buttonStyle(.circle(.light))
                            .accessibilityHint("Opens \(TasteMatch.first(v.friend.name))'s visit and its comments")
                    }
                    .lineAbove(i > 0)
                    .swipeRow("feed-\(v.id)", [.iWantToGo(v, store: store)], enabled: !store.visited(v.place))
                }
                if failed {
                    LoadFailedRow { await more() }.padding(.top, 12)
                } else if !done {
                    if rows.isEmpty {
                        // A page can hold only people you've muted or stopped following: on to the next one.
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 48).task(id: cursor) { await more() }
                    }
                    else { ShowMore(loading: loading) { Task { await more() } } }
                } else if rows.isEmpty {
                    Text(Follows.on ? "Nothing yet from the people you follow." : "Nothing from friends yet.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.vertical, 16)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(Follows.on ? "People you follow" : "From your friends")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .pullToRefresh {
            await store.pullFriends()
            if Follows.on { await more(fresh: true) }
        }
        // One page past what the phone already has, so the button is only there when it has something to show.
        .task { if cursor == nil { await more() } }
        // A friend who removed you while this is open: their visits go by themselves, not at the next pull.
        .onChange(of: store.friends.map(\.id)) { if Follows.on { Task { await more(fresh: true) } } }
        .confirmationDialog("What's wrong with this post?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.1) { label, reason in
                Button(label) { if let r = reporting { Task { await store.report(visit: r, user: nil, reason: reason) } } }
            }
        }
    }

    private func more(fresh: Bool = false) async {
        guard !loading, fresh || !done else { return }
        loading = true
        defer { loading = false }
        struct R: Decodable { let items: Lossy<FeedItem>; let nextBefore: String? }
        if Follows.on {
            do {
                // The cursor is the server's own: it can't be read here, only passed back.
                let r: R = try await API.call("GET", "/feed", query: ["following": "1"].merging(!fresh ? cursor.map { ["before": $0] } ?? [:] : [:]) { $1 })
                let new = r.items.items.map(\.friendVisit)
                older = fresh ? new : older + new
                cursor = r.nextBefore
                done = r.nextBefore == nil
                failed = false
            } catch is CancellationError {
            } catch { failed = true }
            return
        }
        let from = cursor ?? store.friendVisits.map(\.createdAt).min().map(FeedDate.text)
        do {
            let r: R = try await API.call("GET", "/feed", query: from.map { ["before": $0] } ?? [:])
            let new = r.items.items.map(\.friendVisit)
            older += r.items.items.map(\.friendVisit)
            // Null is the end. Never a "Show more" with nothing behind it.
            done = new.isEmpty || r.nextBefore == nil || r.nextBefore == from
            cursor = r.nextBefore ?? cursor
            failed = false
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }
}
