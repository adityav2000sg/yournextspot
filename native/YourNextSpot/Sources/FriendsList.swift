import SwiftUI
import UserNotifications

// MARK: - Your friends, in full: the page behind "See all" on Friends

struct AllFriendsPage: Hashable {}

struct AllFriendsView: View {
    var onOpen: (Friend) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var profiles = FriendProfiles.shared
    @State private var query = ""
    @State private var blocking: Friend?
    @State private var removing: Friend?
    @State private var reporting: Friend?
    @State private var adding = false

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let rows = FriendListRow.rows(store: store, profiles: profiles)
            .filter { q.isEmpty || $0.friend.name.localizedCaseInsensitiveContains(q) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if rows.isEmpty {
                    Text(q.isEmpty ? "No friends yet." : "Nobody called that.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 24)
                } else {
                    EmberRowGroup {
                        ForEach(rows) { r in
                            ZoomLink(value: Route.friend(r.friend)) { FriendListRow(row: r) }
                                .buttonStyle(.row)
                                .contextMenu {
                                    MenuItems {
                                        Button("See their profile", systemImage: "person.crop.circle") { onOpen(r.friend) }
                                        MuteButton(friend: r.friend)
                                        Button("Report", systemImage: "flag") { reporting = r.friend }
                                        Button("Remove friend", systemImage: "person.badge.minus", role: .destructive) { removing = r.friend }.tint(.red)
                                        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = r.friend }.tint(.red)
                                    }
                                }
                                .friendActionDialogs(on: r.friend, blocking: $blocking, removing: $removing, reporting: $reporting)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)   // nobody found is a few words: the page stays as wide
            .padding(.horizontal, Theme.margin).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Your friends")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add friends", systemImage: "person.badge.plus") { adding = true }.labelStyle(.iconOnly).tint(Ember.link)
            }
        }
        .pullToRefresh { await store.pullFriends(); await profiles.loadAll(store.friends) }
        .sheet(isPresented: $adding) { AddFriendsSheet() }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a friend")
        .task(id: profiles.news) { await profiles.loadAll(store.friends) }
    }
}

/// Mute or Unmute, for a friend's menu.
struct MuteButton: View {
    let friend: Friend
    @EnvironmentObject var store: Store
    var body: some View {
        // The friends list knows; the friend a page was opened with may be older.
        let on = (store.friends.first { $0.id == friend.id } ?? friend).muted == true
        Button(on ? "Unmute" : "Mute", systemImage: on ? "bell" : "bell.slash") { Task { await store.setMuted(friend, !on) } }
    }
}

/// One friend: avatar, name, their latest and when, and how many spots.
struct FriendListRow: View {
    struct Row: Identifiable {
        let friend: Friend, summary: FriendSummary, last: FriendVisit?
        /// Their page has loaded, so nothing there means nothing logged, not a bad connection.
        var known = true
        var id: String { friend.id }
    }
    let row: Row

    /// Most spots first, then by name. Anyone who keeps their visits private comes last: they show no count.
    @MainActor static func rows(store: Store, profiles: FriendProfiles) -> [Row] {
        let latest = Dictionary(grouping: store.friendVisits, by: \.friend.id).compactMapValues { $0.max { $0.visitDate < $1.visitDate } }
        return store.friends.map { f in
            let s = profiles.summary(f, store: store)
            let last = [s.visits.first, latest[f.id]].compactMap { $0 }.max { $0.visitDate < $1.visitDate }
            return Row(friend: f, summary: s, last: s.sharing ? last : nil, known: AppConfig.demo || profiles.loaded[f.id] != nil)
        }
        .sorted { a, b in
            let x = a.summary.sharing ? a.summary.spots : -1, y = b.summary.sharing ? b.summary.spots : -1
            return x != y ? x > y : a.friend.name.localizedCaseInsensitiveCompare(b.friend.name) == .orderedAscending
        }
    }

    /// What they did last: "With you at Bar Cicheti", "Level33, yesterday".
    static func line(_ row: Row) -> String {
        if row.friend.muted == true { return String(localized: "Muted") }
        guard row.summary.sharing else { return String(localized: "Keeps their visits private") }
        // Theirs may be a visit you're on and haven't rated: it stays secret, but "nothing" would be wrong.
        guard let v = row.last else { return row.summary.spots > 0 || !row.known ? "" : String(localized: "Nothing logged yet") }
        return v.withYou == true ? String(localized: "With you at \(v.place.name)") : String(localized: "\(v.place.name), \(ago(v.visitDate))")
    }

    var body: some View {
        let s = row.summary
        HStack(spacing: 16) {
            Avatar(friend: row.friend, size: 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.friend.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(Self.line(row)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            if s.sharing {
                Text("\(s.spots) spots").font(.system(.subheadline)).monospacedDigit()
                    .foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
            }
            EmberChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The same, standing on its own: "Today", "Yesterday", "A week ago".
    static func agoAlone(_ d: Date) -> String { let s = ago(d); return s.prefix(1).uppercased() + s.dropFirst() }
    /// "today", "yesterday", "3 days ago", "2 weeks ago", then the date.
    static func ago(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
        switch days {
        case ..<1: return String(localized: "today")
        case 1: return String(localized: "yesterday")
        case 2..<7: return String(localized: "\(days) days ago")
        case 7..<14: return String(localized: "a week ago")
        case 14..<31: return String(localized: "\(days / 7) weeks ago")
        default:
            return cal.isDate(d, equalTo: .now, toGranularity: .year) ? d.formatted(.dateTime.day().month(.abbreviated))
                                                                      : d.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }
}

// MARK: - Remove, block and report, asked from the list they were held on

private struct FriendActionDialogs: ViewModifier {
    @EnvironmentObject var store: Store
    /// The friend whose row this is on, so the question points at them.
    let friend: Friend
    @Binding var blocking: Friend?
    @Binding var removing: Friend?
    @Binding var reporting: Friend?
    private func shown(_ b: Binding<Friend?>) -> Binding<Bool> { Binding(get: { b.wrappedValue?.id == friend.id }, set: { if !$0 { b.wrappedValue = nil } }) }
    func body(content: Content) -> some View {
        content
            .confirmationDialog(blocking.map { "Block \($0.name)? You'll stop being friends and won't see each other's visits." } ?? "",
                                isPresented: shown($blocking), titleVisibility: .visible) {
                Button("Block", role: .destructive) { if let b = blocking { blocking = nil; Task { await store.block(b) } } }
            }
            .confirmationDialog(removing.map { Follows.on ? "Unfollow \($0.name)? You'll stop being friends. They aren't told." : "Remove \($0.name) as a friend? You'll stop seeing each other's spots." } ?? "",
                                isPresented: shown($removing), titleVisibility: .visible) {
                Button(Follows.on ? "Unfollow" : "Remove", role: .destructive) {
                    if let f = removing { removing = nil; Task { if Follows.on { await Follows.shared.unfollow(f) } else { await store.removeFriend(f) } } }
                }
            }
            .confirmationDialog(reporting.map { "What's wrong with \(TasteMatch.first($0.name))'s account?" } ?? "",
                                isPresented: shown($reporting), titleVisibility: .visible) {
                ForEach(ReportReason.all, id: \.1) { label, reason in
                    Button(label) { if let f = reporting { Task { await store.report(visit: nil, user: f, reason: reason) } } }
                }
            }
    }
}

extension View {
    func friendActionDialogs(on friend: Friend, blocking: Binding<Friend?>, removing: Binding<Friend?>, reporting: Binding<Friend?>) -> some View {
        modifier(FriendActionDialogs(friend: friend, blocking: blocking, removing: removing, reporting: reporting))
    }
}

// MARK: - Adding friends: your link, your code, your contacts and their code, in one place

struct AddFriendsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var contacts = false
    @State private var entering = false
    @State private var code = ""
    @State private var search = ""
    @State private var clinking = false
    var body: some View {
        NavigationStack { ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    if search.isEmpty { UsernameCard() }
                    PeopleSearch(query: $search)
                    // Out of the way while you're searching.
                    if search.isEmpty {
                        FriendCodeCard(onContacts: { contacts = true }, onEnterCode: { entering = true })
                        #if !APPCLIP
                        ClinkEntry { clinking = true }
                        #endif
                        PhoneFindCard()
                        // 1 friend a Host seal, 3 Ember and Saffron, 10 the Scoville finish.
                        InviteLadderCard().id("unlock")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
            }
            .background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .appDestinations()
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            #if DEBUG
            .task {
                if Launch.has("-invited") || Launch.has("-unlockReveal") || Launch.has("-unlockLocked") { try? await Task.sleep(for: .seconds(1)); proxy.scrollTo("unlock", anchor: .top) }
            }
            #endif
        } }
        #if !APPCLIP
        .fullScreenCover(isPresented: $clinking) { ClinkView() }
        #endif
        .presentationBackground(Theme.ground)
        .sheet(isPresented: $contacts, onDismiss: { Task { await store.pullFriends() } }) { FindFriendsView() }
        .alert("Add a friend by code", isPresented: $entering) {
            TextField("MAYA4821", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button("Send request") {
                let c = code.trimmingCharacters(in: .whitespaces); code = ""
                // A username typed here finds them all the same. Codes are a name and four digits.
                if c.range(of: "^[^@\\s]+[0-9]{4}$", options: .regularExpression) == nil, Username.valid(Username.clean(c)) { search = Username.clean(c) }
                else { Task { await store.acceptInvite(c) } }
            }
            Button("Cancel", role: .cancel) { code = "" }
        } message: { Text("Their code is their name and a number, like MAYA4821, on their profile in Chili. They get a request and say yes. They don't need yours.") }
        .sessionErrors()
    }
}

// MARK: - Requests: who's asking, and who you've asked

struct RequestsPage: Hashable {}

/// "Requested": tap to take the request back.
struct RequestedButton: View {
    let friend: Friend
    var onCancelled: () -> Void = {}
    @EnvironmentObject var store: Store
    @State private var asking = false
    var body: some View {
        Button { asking = true } label: { Label("Requested", systemImage: "clock") }
            .buttonStyle(.glass(height: 44))
            .accessibilityHint("Cancels your request")
            .confirmationDialog("Cancel your request to \(TasteMatch.first(friend.name))?", isPresented: $asking, titleVisibility: .visible) {
                Button("Cancel request", role: .destructive) {
                    withAnimation(Weight.fade) { store.dropRequest(friend) }
                    onCancelled()
                }
                Button("Keep it", role: .cancel) {}
            }
    }
}

/// A yes to somebody who asked to be friends, from the tap until you leave the page, the same wherever the question was.
/// Their row stays where it is and says how it's going; nobody's row jumps into the gap.
@MainActor
final class FriendYes: ObservableObject {
    static let shared = FriendYes()
    enum Step { case sending, friends }
    @Published private(set) var steps: [String: Step] = [:]
    /// Said yes to while looking, and where their row was.
    private var kept: [(at: Int, friend: Friend)] = []

    func reset() { steps = [:]; kept = [] }

    /// False when it's on its way already: a second tap does nothing.
    func begin(_ f: Friend) -> Bool {
        guard steps[f.id] == nil else { return false }
        let at = rows(Store.shared.incoming).firstIndex { $0.id == f.id } ?? 0
        kept.removeAll { $0.friend.id == f.id }
        kept.append((at, f))
        steps[f.id] = .sending
        return true
    }

    func failed(_ f: Friend) { kept.removeAll { $0.friend.id == f.id }; steps[f.id] = nil }

    func done(_ f: Friend) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard Follows.shared.someoneLooking else { kept.removeAll { $0.friend.id == f.id }; steps[f.id] = nil; return }
        if !kept.contains(where: { $0.friend.id == f.id }) { kept.append((rows(Store.shared.incoming).firstIndex { $0.id == f.id } ?? 0, f)) }
        withAnimation(Weight.fade) { steps[f.id] = .friends }
    }

    /// You've left: they're with your friends now.
    func left() {
        kept.removeAll { steps[$0.friend.id] == .friends }
        steps = steps.filter { $0.value == .sending }
    }

    /// Everyone asking, and the ones you've just said yes to, each in the place they had.
    func rows(_ incoming: [Friend]) -> [Friend] {
        var out = incoming.filter { f in !kept.contains { $0.friend.id == f.id } }
        for k in kept.sorted(by: { $0.at < $1.at }) { out.insert(k.friend, at: min(k.at, out.count)) }
        return out
    }
}

/// One person asking: face, name, what you share, then a cross or a tick, the same as Waiting on you. After a yes the row
/// says you're friends and leads to their spots.
struct RequestRow: View {
    let friend: Friend
    /// Their page.
    var onOpen: (Friend) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var yes = FriendYes.shared

    /// The one thing that helps you place them: who you both know, or how many spots they have. One line, so every row is as tall as the next.
    static func line(_ f: Friend) -> String {
        if let n = f.mutualFriends, n > 0 { return String(localized: "\(n) friends in common") }
        if let n = f.spots, n > 0 { return String(localized: "\(n) spots") }
        return String(localized: "Sent a request")
    }
    private var friends: Bool { yes.steps[friend.id] == .friends }
    private var open: () -> Void { { onOpen(store.friends.first { $0.id == friend.id } ?? friend) } }

    var body: some View {
        HStack(spacing: 12) {
            // Who is it? Their face opens their page, where there is one before you've said yes.
            if friends || Follows.on { Button(action: open) { face }.buttonStyle(.row).accessibilityHint("Opens their page") } else { face }
            if friends {
                Button("See spots", action: open).buttonStyle(.glass(height: 44))
                    .accessibilityLabel("See \(TasteMatch.first(friend.name))'s spots")
                    .transition(.opacity)
            } else {
                AnswerButtons(name: friend.name, working: yes.steps[friend.id] == .sending) { ok in
                    if ok { Task { await store.acceptRequest(friend) } } else { withAnimation(Weight.fade) { store.dropRequest(friend) } }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 16)
        .transition(.opacity)
    }

    private var face: some View {
        HStack(spacing: 12) {
            Avatar(friend: friend, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(friend.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                Group {
                    if friends { Text("Friends now") } else { Text(Self.line(friend)) }
                }
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).transition(.opacity)
            }
            .multilineTextAlignment(.leading)
            .words()
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// On Friends, only when there's someone waiting: up to three, or the first two and See all for the rest.
struct RequestsCard: View {
    var onOpen: (Friend) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var yes = FriendYes.shared

    /// Somebody waiting, somebody you've just said yes to, or somebody you've asked.
    @MainActor static func shows(_ store: Store) -> Bool {
        !FriendYes.shared.rows(store.incoming).isEmpty || !store.outgoing.isEmpty || !Follows.shared.asking.isEmpty
    }

    var body: some View {
        // Asking to follow you, then asking to be friends (an older app, or before you chose an account).
        let rows = yes.rows(store.incoming)
        // Three fit, so "3 people" is never two rows and a link. From four on: two, and See all.
        let n = rows.count + follows.asking.count, cap = n <= 3 ? 3 : 2
        let asks = Array(follows.asking.prefix(cap)), friends = rows.prefix(cap - asks.count)
        let wantFriends = rows.filter { yes.steps[$0.id] != .friends }.count, waiting = wantFriends + follows.waiting.count
        VStack(alignment: .leading, spacing: 4) {
            if n > 0 {
                EmberTitle(title: asks.isEmpty ? (wantFriends == 0 ? String(localized: "New friends") : String(localized: "\(wantFriends) people want to be friends"))
                           : waiting == 0 ? String(localized: "New followers") : String(localized: "\(waiting) people want to follow you"))
                    .contentTransition(.opacity).animation(Weight.fade, value: waiting).padding(.bottom, 4)
                ForEach(Array(asks.enumerated()), id: \.element.id) { i, p in FollowRequestRow(card: p).lineAbove(i > 0) }
                ForEach(Array(friends.enumerated()), id: \.element.id) { i, f in
                    RequestRow(friend: f, onOpen: onOpen).lineAbove(i > 0 || !asks.isEmpty)
                }
                if n > cap || !store.outgoing.isEmpty { Hairline() }
            }
            if n > cap || !store.outgoing.isEmpty {
                NavigationLink(value: RequestsPage()) {
                    HStack {
                        Text(n > cap ? "See all requests" : "\(store.outgoing.count) requests sent")
                            .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Spacer(minLength: 8)
                        EmberChevron()
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            FriendAlertsRow()
        }
        .padding(.horizontal, 16).padding(.vertical, n > 0 ? 16 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .transition(.opacity)
        .onAppear { follows.opened("card") }
        .onDisappear { follows.left("card") }
    }
}

/// Under your requests, only while this phone can't be told about them: what's missing, and the way to fix it.
/// Never asked: iOS asks now. Said no before: Settings, the only place it can be changed.
struct FriendAlertsRow: View {
    /// As last known, so the row is there from the start instead of pushing what's under it down a moment later.
    /// Kept between openings too, and asked for as Chili starts.
    private static var last: UNAuthorizationStatus? {
        get { (UserDefaults.standard.object(forKey: "alerts.status") as? Int).flatMap(UNAuthorizationStatus.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "alerts.status") }
    }
    static func learn() async {
        guard !AppConfig.demo else { return }
        last = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
    @State private var status = FriendAlertsRow.last
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    var body: some View {
        Group {
            if status == .notDetermined || status == .denied {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Friend alerts are off").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text("Hear when someone asks or says yes.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 8)
                    Button("Turn on") { turnOn() }.buttonStyle(.glass(height: 44))
                }
                .padding(.vertical, 12)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task { await check() }
        .onChange(of: phase) { _, p in if p == .active { Task { await check() } } }
    }

    private func check() async {
        guard !AppConfig.demo else { return }
        await Self.learn()
        let now = Self.last
        if now != status { withAnimation(Weight.fade) { status = now } }
    }

    private func turnOn() {
        if status == .denied {
            if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
            return
        }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            Push.register()
            await check()
        }
    }
}

struct RequestsView: View {
    var onOpen: (Friend) -> Void
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var yes = FriendYes.shared
    @EnvironmentObject var store: Store
    @State private var adding = false
    /// The server has been asked since this opened. Until then nobody is told they have no requests: an alert about one
    /// brings you here before the request itself.
    @State private var checked = AppConfig.demo
    var body: some View {
        let rows = yes.rows(store.incoming), waiting = rows.filter { yes.steps[$0.id] != .friends }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if !follows.asking.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: String(localized: "Want to follow you"), count: follows.waiting.isEmpty ? nil : "\(follows.waiting.count)")
                        ForEach(Array(follows.asking.enumerated()), id: \.element.id) { i, p in FollowRequestRow(card: p).lineAbove(i > 0) }
                    }
                }
                if follows.asking.isEmpty || !rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !rows.isEmpty {
                        EmberTitle(title: waiting == 0 ? String(localized: "New friends") : String(localized: "Want to be friends"), count: waiting == 0 ? nil : "\(waiting)")
                            .contentTransition(.opacity).animation(Weight.fade, value: waiting)
                    }
                    if rows.isEmpty {
                        Group {
                            if checked { Text("You have no requests.").font(.system(.body)).foregroundStyle(Ember.ink2).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading) }
                            else { ProgressView().frame(maxWidth: .infinity) }
                        }
                        .frame(minHeight: 80, alignment: .top).transition(.opacity)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, f in
                        RequestRow(friend: f, onOpen: onOpen).lineAbove(i > 0)
                    }
                }
                }
                if !store.outgoing.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: String(localized: "Sent"), count: "\(store.outgoing.count)")
                        ForEach(Array(store.outgoing.enumerated()), id: \.element.id) { i, f in
                            HStack(spacing: 12) {
                                Avatar(friend: f, size: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                                    Text("Waiting for a yes").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                                .words()
                                Spacer(minLength: 8)
                                Button("Cancel") { withAnimation(Weight.fade) { store.dropRequest(f) } }
                                    .buttonStyle(.glass(height: 44))
                                    .accessibilityLabel("Cancel your request to \(f.name)")
                            }
                            .padding(.vertical, 12)
                            .lineAbove(i > 0)
                        }
                    }
                }
                VStack(spacing: 0) {
                    FriendAlertsRow()
                    EmberButton(title: String(localized: "Add friends"), icon: "person.badge.plus") { adding = true }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Requests")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .pullToRefresh { await store.pullFriends() }
        .onAppear { follows.opened("page") }
        .onDisappear { follows.left("page") }
        .task {
            await store.pullFriends()
            if !Task.isCancelled { withAnimation(Weight.fade) { checked = true } }
        }
        .sheet(isPresented: $adding) { AddFriendsSheet() }
    }
}
