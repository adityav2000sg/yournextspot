import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var profiles = FriendProfiles.shared
    @ObservedObject private var past = PastVisits.shared
    @ObservedObject private var router = AppRouter.shared
    /// A NavigationPath, not [Route]: a story card pushes a FriendTake (the spot, with that friend's take up top).
    @State private var path = NavigationPath()
    @State private var showProfile = false
    @State private var adding = false
    @State private var reporting: FriendVisit?
    @State private var blocking: Friend?
    @State private var removing: Friend?
    @State private var reportingFriend: Friend?
    /// Friends whose line in the summary is open.
    @State private var open: Set<String> = []
    @State private var allNews = false

    @State private var clinking = Launch.has("-clink")
    @State private var startingCrew = Launch.has("-crewNew")
    @State private var codingShowdown = false
    @State private var showdownCode = ""
    @EnvironmentObject var sd: Showdown

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            ScrollView {
                TidyStack(spacing: 0) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("Friends").font(Typo.display(34)).tracking(-1).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if session.signedIn { ActivityButton() }
                        if session.signedIn {
                            // Words when they fit beside the title; otherwise the sign alone, never a title in two halves.
                            ViewThatFits(in: .horizontal) {
                                EmberButton(title: String(localized: "Add friends"), icon: "person.badge.plus", height: 40, wide: false) { adding = true }
                                EmberButton(title: String(localized: "Add friends"), icon: "person.badge.plus", height: 40, wide: false) { adding = true }.labelStyle(.iconOnly)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                    .padding(.top, 8)

                    if !session.signedIn {
                        FriendsEmpty(title: String(localized: "Eating's better with friends"), text: String(localized: "Sign in to swap spots with friends. Your visits stay private until you add someone."),
                                     button: String(localized: "Sign in")) { showProfile = true }
                            .padding(.horizontal, Theme.margin).gapAbove(28)
                    } else {
                        UsernameCard().padding(.horizontal, Theme.margin).gapAbove(20)
                        // Nobody here yet: a crew is the quickest way in, one link for the whole group chat.
                        if store.friends.isEmpty && !store.friendsLoadFailed {
                            CrewsSection(creating: $startingCrew) { id in path.append(Route.crew(id)) }
                                .padding(.horizontal, Theme.margin).gapAbove(24)
                        }
                        ClinkEntry { clinking = true }
                            .zoomTile("clink", corner: 22)
                            .padding(.horizontal, Theme.margin).gapAbove(20)
                        if !store.incoming.isEmpty || !store.outgoing.isEmpty {
                            RequestsCard(onAccepted: { f in path.append(Route.friend(f)) })
                                .padding(.horizontal, Theme.margin).gapAbove(24)
                        }
                        if store.friends.isEmpty && store.friendsLoadFailed {
                            LoadFailedRow(title: String(localized: "Couldn't load your friends.")) { await store.pullFriends() }
                                .padding(.horizontal, Theme.margin).gapAbove(28)
                        } else if store.friends.isEmpty {
                            FriendsEmpty(title: String(localized: "No friends yet. Fixable."), text: String(localized: "Send your invite link. When they open it and say yes, their spots show up here."),
                                         share: "invite")
                                .padding(.horizontal, Theme.margin).gapAbove(28)
                        } else {
                            // People first, then how the month's going, crews, and only then what everyone's been eating.
                            yourFriends
                                .friendActionDialogs(blocking: $blocking, removing: $removing, reporting: $reportingFriend)
                                .padding(.horizontal, Theme.margin).gapAbove(28)
                            FriendsLeaderboard().padding(.horizontal, Theme.margin).gapAbove(44).id("board")
                            CrewsSection(creating: $startingCrew) { id in path.append(Route.crew(id)) }
                                .padding(.horizontal, Theme.margin).gapAbove(44)
                            VStack(alignment: .leading, spacing: 16) {
                                EmberTitle(title: String(localized: "Latest from friends")).padding(.horizontal, Theme.margin)
                                friendCards
                                summary.padding(.horizontal, Theme.margin)
                                if !store.friendVisits.isEmpty {
                                    NavigationLink(value: FriendFeedPage()) {
                                        HStack {
                                            Text("Everything from friends").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.kicker)
                                            Spacer(minLength: 8)
                                            EmberChevron()
                                        }
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.row)
                                    .padding(.horizontal, Theme.margin)
                                }
                                // Only while there's something left to link (nothing skipped or linked comes back).
                                if !past.open.isEmpty {
                                    PastVisitsRow().padding(.horizontal, Theme.margin).transition(.opacity)
                                }
                            }
                            .gapAbove(44)
                            BothWantSection().gapAbove(48)
                        }
                        PhoneFindCard().padding(.horizontal, Theme.margin).gapAbove(20)
                        // The invite ladder, one card: 1 friend a Founding stamp, 3 Ember and Saffron, 10 the Scoville finish.
                        InviteLadderCard().padding(.horizontal, Theme.margin).gapAbove(20).id("unlock")
                        ShowdownEntryCard(onCode: { codingShowdown = true }, closing: true).gapAbove(52)
                    }
                }
                .padding(.bottom, session.signedIn ? 0 : 40)
                .readableColumn()
                // The page itself is cream (or char); only past the end, under the tab bar, is the Showdown red.
                .background(Theme.ground)
            }
            #if !APPCLIP
            .fullScreenCover(isPresented: $clinking) { ClinkView().zoomFrom("clink").environmentObject(store).environmentObject(session) }
            #endif
            #if DEBUG
            // -board (with -tab friends): opens scrolled to the leaderboard, for screenshots.
            // -invited N, -unlockReveal or -unlockLocked (with -tab friends): opens scrolled to the invite ladder.
            .task {
                if Launch.has("-invited") || Launch.has("-unlockReveal") || Launch.has("-unlockLocked") {
                    try? await Task.sleep(for: .seconds(1)); proxy.scrollTo("unlock", anchor: .center)
                }
            }
            .task { if Launch.once("-board") { try? await Task.sleep(for: .seconds(1)); proxy.scrollTo("board", anchor: .top) } }
            // -requests (with -tab friends, demo): people asking to be friends; -requestsPage opens the full page.
            .task {
                guard AppConfig.demo, Launch.once("-requests") || Launch.has("-requestsPage") else { return }
                store.seedRequests()
                if Launch.once("-requestsPage") { try? await Task.sleep(for: .milliseconds(600)); path.append(RequestsPage()) }
            }
            // -friend f-priya (with -tab friends): opens that friend's profile, for screenshots.
            .task {
                if let id = Launch.value("-friend"), Launch.once("-friend"), let f = store.friends.first(where: { $0.id == id }) {
                    try? await Task.sleep(for: .milliseconds(600)); path.append(Route.friend(f))
                }
            }
            #endif
            }
            .refreshable {
                await ActivityStore.shared.load(force: true)
                await store.pullFriends(); await Social.shared.refresh(); await past.load(force: true); await Crews.shared.load()
                await Leaderboards.shared.load(BoardPeriod(rawValue: UserDefaults.standard.string(forKey: "leaderboard.period") ?? "") ?? .month, force: true)
                for f in store.friends { await profiles.load(f, force: true) }
            }
            .task(id: store.friends.map(\.id)) {
                if session.signedIn, !store.friends.isEmpty { await past.load() }
                await profiles.loadAll(store.friends)
            }
            // Pulled past the end, the Showdown red carries on rather than a strip of cream.
            .background {
                VStack(spacing: 0) {
                    Theme.ground
                    if session.signedIn { Ember.bandA } else { Theme.ground }
                }
                .ignoresSafeArea()
            }
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            // A crew push (or -crew): open that crew on top of Friends.
            .onReceive(router.$openCrew) { ref in
                guard let ref else { return }
                router.openCrew = nil
                path.append(Route.crew(ref.id))
            }
            .appDestinations()
            .navigationDestination(for: AllFriendsPage.self) { _ in
                AllFriendsView { f in path.append(Route.friend(f)) }
            }
            .navigationDestination(for: ActivityPage.self) { _ in
                ActivityView { f in path.append(Route.friend(f)) }
            }
            .navigationDestination(for: FriendFeedPage.self) { _ in FriendFeedView() }
            .navigationDestination(for: RequestsPage.self) { _ in
                RequestsView { f in path.append(Route.friend(f)) }
            }
            .onReceive(router.$openRequests) { on in
                guard on else { return }
                router.openRequests = false
                path = NavigationPath([RequestsPage()])
            }
            .navigationDestination(for: FriendTake.self) { t in
                FriendVisitView(visit: t.visit).modifier(TakeZoom(id: t.visit.id))
            }
            // A tab's root always shows the tab bar, even after a cancelled swipe back from a page that hides it.
            // With a page open, that page decides: forcing it here kept the bar over pages that hide it.
            .toolbar(path.isEmpty ? .visible : .automatic, for: .tabBar)
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $startingCrew) { CrewCreateSheet { id in path.append(Route.crew(id)) }.environmentObject(store) }
            .sheet(isPresented: $adding, onDismiss: { Task { await store.pullFriends() } }) { AddFriendsSheet() }
            .alert("Join a Showdown", isPresented: $codingShowdown) {
                TextField("Game code", text: $showdownCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Join") { let c = showdownCode; showdownCode = ""; if !c.isEmpty { sd.open(code: c) } }
                Button("Cancel", role: .cancel) { showdownCode = "" }
            } message: { Text("Type the code from whoever started it.") }
            .confirmationDialog("What's wrong with this post?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                ForEach([(String(localized: "Inappropriate"), "inappropriate"), (String(localized: "Spam"), "spam"), (String(localized: "Harassment"), "harassment"), (String(localized: "Misleading"), "misleading"), (String(localized: "Something else"), "other")], id: \.1) { label, reason in
                    Button(label) { if let r = reporting { Task { await store.report(visit: r, user: nil, reason: reason) } } }
                }
            }
        }
    }

    private func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    // MARK: Friends' latest spots: a big photo card each. Tap one to open that visit (the spot, with their take up top);
    // hold it to see their Passport, remove, report or block.

    private var friendCards: some View {
        let latest = Dictionary(grouping: store.friendVisits, by: \.friend.id).compactMapValues { $0.max { $0.createdAt < $1.createdAt } }
        let order = store.friends.filter { $0.muted != true }.sorted { (latest[$0.id]?.createdAt ?? .distantPast) > (latest[$1.id]?.createdAt ?? .distantPast) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(order) { f in
                    Group {
                        if let v = latest[f.id] {
                            NavigationLink(value: FriendTake(visit: v)) { FriendSpotCard(friend: f, visit: v) }
                                .buttonStyle(.pressable)
                                .modifier(TakeSource(id: v.id))
                                .accessibilityHint("Opens \(v.place.name), with \(first(f.name))'s take")
                        } else {
                            // Nothing logged yet: the card opens their Passport.
                            ZoomLink(value: Route.friend(f)) { FriendSpotCard(friend: f, visit: nil) }
                                .buttonStyle(.pressable)
                                .accessibilityHint("Opens \(first(f.name))'s Passport")
                        }
                    }
                    .contextMenu { friendActions(f) }
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
    }

    /// Held on a friend's card or row: their Passport, then remove, report and block.
    @ViewBuilder private func friendActions(_ f: Friend) -> some View {
        Button("See \(first(f.name))'s Passport", systemImage: "person.crop.circle") { path.append(Route.friend(f)) }
        MuteButton(friend: f)
        Button("Remove friend", systemImage: "person.badge.minus") { removing = f }
        Button("Report", systemImage: "flag") { reportingFriend = f }
        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = f }
    }

    // MARK: Your friends: the three with the most spots, then See all.

    private var yourFriends: some View {
        let rows = FriendListRow.rows(store: store, profiles: profiles)
        return VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: String(localized: "Your friends"), count: rows.count > 1 ? "\(rows.count)" : nil)
            EmberRowGroup {
                ForEach(rows.prefix(3)) { r in
                    ZoomLink(value: Route.friend(r.friend)) { FriendListRow(row: r) }
                        .buttonStyle(.row)
                        .accessibilityHint("Opens \(first(r.friend.name))'s Passport")
                        .contextMenu { friendActions(r.friend) }
                }
                if rows.count > 3 {
                    NavigationLink(value: AllFriendsPage()) {
                        HStack {
                            Text("See all \(rows.count) friends").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.kicker)
                            Spacer(minLength: 8)
                            EmberChevron()
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                }
            }
        }
    }

    // MARK: The feed: one plain row per friend, opened on tap

    private var summary: some View {
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: .now) ?? .now
        let monthAgo = cal.date(byAdding: .day, value: -30, to: .now) ?? .now
        let week = store.friendVisits.filter { $0.createdAt >= weekAgo }
        let recent = week.isEmpty ? store.friendVisits.filter { $0.createdAt >= monthAgo } : week
        let byFriend = Dictionary(grouping: recent, by: \.friend.id)
        let order = byFriend.values.sorted { ($0.map(\.createdAt).max() ?? .distantPast) > ($1.map(\.createdAt).max() ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 0) {
            if order.isEmpty {
                Text("Quiet in here. Nobody's logged anything in the last month.").scaledFont(13.5, cap: 1.8).foregroundStyle(Ember.ink2)
            } else {
                // A few lines, so the page stays short; the rest open in place.
                ForEach(Array((allNews ? order : Array(order.prefix(3))).enumerated()), id: \.offset) { i, vs in
                    if i > 0 { Hairline() }
                    summaryLine(vs.sorted { $0.createdAt > $1.createdAt }, thisWeek: !week.isEmpty)
                }
                if order.count > 3, !allNews {
                    TextLink(title: String(localized: "\(order.count - 3) more")) { withAnimation(Weight.settle) { allNews = true } }
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func summaryLine(_ vs: [FriendVisit], thisWeek: Bool) -> some View {
        let f = vs[0].friend
        let spots = Set(vs.map { Outlet.key($0.place) }).count
        var seen = Set<String>()
        let names = vs.compactMap { seen.insert($0.place.name).inserted ? $0.place.name : nil }
        let listed = names.count > 2 ? String(localized: "\(names[0]), \(names[1]) and \(names.count - 2) more") : names.joined(separator: ", ")
        let isOpen = open.contains(f.id)
        return VStack(spacing: 0) {
            Button {
                withAnimation(Weight.settle) { if isOpen { open.remove(f.id) } else { open.insert(f.id) } }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    Avatar(friend: f, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        (thisWeek ? Text("\(Text(first(f.name)).fontWeight(.bold)) logged \(spots) spots this week")
                                  : Text("\(Text(first(f.name)).fontWeight(.bold)) logged \(spots) spots this month"))
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink)
                        Text(listed).scaledFont(13.5, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(4)
                    }
                    Spacer(minLength: 0)
                    PlaceThumb(place: vs[0].place, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 52, height: 52)
                        .rotationEffect(.zero)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint(isOpen ? "Hides their spots" : "Shows their spots")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(vs) { v in
                        HStack(spacing: 0) {
                            // A visit you were at too opens the two of you together; any other opens the place.
                            ZoomLink(value: v.withYou == true ? Route.friendVisit(v) : Route.place(v.place)) { CompactVisitRow(visit: v) }
                                .buttonStyle(.row)
                                .contextMenu {
                                    if !store.visited(v.place) {
                                        let on = store.wantToGo.contains(v.place)
                                        Button(on ? "Take off your Hit list" : "I want to go", systemImage: on ? "minus.circle" : "plus.circle") {
                                            store.wantFrom(v)
                                        }
                                    }
                                    Button("Comments", systemImage: "bubble.left") { path.append(Route.friendVisit(v)) }
                                    Button("Report post", systemImage: "flag") { reporting = v }
                                }
                            // A like to give, and the comments (which open their take, where the conversation is).
                            ChiliToggle(visitId: v.id, fallback: v.social, whose: String(localized: "\(first(v.friend.name))'s"))
                            ZoomLink(value: Route.friendVisit(v)) { CommentCount(visitId: v.id, fallback: v.social) }
                                .buttonStyle(.circle(.light))
                                .accessibilityHint("Opens \(first(v.friend.name))'s take and its comments")
                        }
                        .swipeRow("feed-\(v.id)", [.iWantToGo(v, store: store)], enabled: !store.visited(v.place))
                    }
                    TextLink(title: String(localized: "See all of \(first(f.name))'s spots")) { path.append(Route.friend(f)) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .transition(.opacity)
            }
        }
    }
}

/// A friend's latest spot as a big photo card: their face and name on top, the spot and their verdict on the fade.
struct FriendSpotCard: View {
    let friend: Friend
    let visit: FriendVisit?
    private var first: String { friend.name.split(separator: " ").first.map(String.init) ?? friend.name }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let visit {
                    Color.clear.overlay(PlaceThumb(place: visit.place, size: CGSize(width: 320, height: 420), corner: 0, hero: true))
                } else {
                    EmberFill(shape: Rectangle(), glow: false)
                }
            }
            .frame(width: 152, height: 200).clipped()
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.8), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                if visit?.withYou == true {
                    Text("With you").scaledFont(12.5, .semibold, cap: 1.3).foregroundStyle(.white.opacity(0.9))
                }
                FullName(visit?.place.name ?? String(localized: "Nothing yet"), size: 22, display: true).foregroundStyle(.white)
                if let visit {
                    Text(visit.rating.short).scaledFont(12.5, .semibold, cap: 1.3).foregroundStyle(.white).accessibilityLabel(visit.rating.word)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background {
                            // Solid, not glass: glass turns pale over a bright photo and the white word vanishes.
                            if visit.rating == .obsessed { EmberFill(shape: Capsule(), glow: false) }
                            else { Capsule().fill(.black.opacity(0.62)) }
                        }
                }
            }
            .padding(12)
        }
        .frame(width: 152, height: 200)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // a fixed photo tile: the name still fits at the largest sizes
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Avatar(friend: friend, size: 28).overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                Text(first).scaledFont(13.5, .semibold, cap: 1.3).foregroundStyle(.white).lineLimit(1)
            }
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .sameInBothModes()
        .accessibilityElement(children: .combine)
    }
}

/// Your own face: your photo, or your initial on ember.
struct MyFace: View {
    @EnvironmentObject var session: Session
    var size: CGFloat = 40
    var body: some View {
        if let u = session.user, u.avatarVersion != nil {
            Avatar(friend: Friend(id: u.id, name: u.displayName ?? "", avatarVersion: u.avatarVersion), size: size)
        } else {
            Monogram(initial: session.user?.displayName?.first.map { String($0).uppercased() } ?? "",
                     hue: Monogram.hue(for: session.user?.id ?? ""), size: size)
        }
    }
}

/// Add people, as a poster: your code big and hot, the invite link in ember, then contacts and codes on glass.
struct FriendCodeCard: View {
    @EnvironmentObject var session: Session
    var onContacts: () -> Void
    var onEnterCode: () -> Void
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Poster(kicker: String(localized: "Add people"), line: String(localized: "Bring your people."))
            if let code = session.user?.inviteCode {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your friend code").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Text(code).font(Typo.display(50)).tracking(-1.5).hotText()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .textSelection(.enabled)
                }
                HStack(spacing: 10) {
                    InviteShareLink {
                        Label("Share invite link", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(EmberButtonStyle(height: 50, wide: false))
                    Button {
                        UIPasteboard.general.string = code
                        withAnimation { copied = true }
                        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { copied = false } }
                    } label: {
                        IconCircleLabel(icon: copied ? "checkmark" : "doc.on.doc", size: 50)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.circle)
                    .accessibilityLabel(copied ? "Copied" : "Copy your friend code")
                }
            }
            HStack(spacing: 10) {
                GlassButton(title: String(localized: "From contacts"), icon: "person.crop.circle.badge.plus", action: onContacts)
                GlassButton(title: String(localized: "Enter a code"), icon: "number", action: onEnterCode)
            }
            Text("Anyone with your code can send you a request. You say yes.")
                .scaledFont(13.5, cap: 1.8).foregroundStyle(Ember.ink3).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .aura(0.28, size: 380)
    }
}

struct FaceButton: View {
    let icon: String, label: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).scaledFont(22, .medium, cap: 1.35)
                .foregroundStyle(Theme.primaryText)
                .frame(width: 60, height: 60)
                .glass(Circle(), shadow: false)
            Text(label).font(Typo.caption).foregroundStyle(Theme.primaryText)
        }
    }
}

/// Signed out or no friends yet: a poster line and one ember button, on the aura. No box.
struct FriendsEmpty: View {
    let title: String, text: String
    var button: String? = nil
    var share: String? = nil
    var action: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Poster(line: title, size: 36)
            Text(text).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            Group {
                if share != nil {
                    InviteShareLink { Label("Send your invite", systemImage: "square.and.arrow.up") }.buttonStyle(.ember)
                } else if let button {
                    EmberButton(title: button, action: action)
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Three friends' spots floating together, each a category icon, bobbing gently out of step.
struct FriendsCluster: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bob = false
    var body: some View {
        HStack(spacing: -14) {
            ForEach(Array(Experience.allCases.enumerated()), id: \.offset) { i, e in
                e.glyph(color: e.onColor).frame(width: 26, height: 26)
                    .frame(width: 64, height: 64)
                    .background(e.color, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.deepGreen, lineWidth: 4))
                    .offset(y: bob ? (i % 2 == 0 ? -6 : 6) : (i % 2 == 0 ? 6 : -6))
                    .animation(.easeInOut(duration: 1.6).repeatForever().delay(Double(i) * 0.2), value: bob)
            }
            Image(systemName: "plus").scaledFont(20, .bold, cap: 1.35).foregroundStyle(Theme.deepGreen)
                .frame(width: 64, height: 64).background(.white, in: Circle())
                .overlay(Circle().strokeBorder(Theme.deepGreen, lineWidth: 4))
                .scaleEffect(bob ? 1.06 : 0.94)
                .animation(.easeInOut(duration: 1.6).repeatForever(), value: bob)
        }
        .onAppear { bob = !still }
    }
}

struct FriendVisitCard: View {
    let visit: FriendVisit
    var body: some View {
        CardBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Avatar(friend: visit.friend, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(visit.withYou == true ? "\(visit.friend.name) went with you to" : "\(visit.friend.name) went to").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        Text(visit.place.name).font(Typo.headline)
                    }
                    Spacer()
                    Text(visit.when).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
                HStack(spacing: 12) {
                    PlaceThumb(place: visit.place, size: CGSize(width: 150, height: 150), corner: 12)
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 6) {
                        ScoreBadge(rating: visit.rating)
                        if !visit.note.isEmpty { Text("“\(visit.note)”").font(Typo.secondary).lineLimit(2) }
                    }
                }
                HStack(spacing: 6) {
                    Circle().fill(visit.place.experience.color).frame(width: 8, height: 8)
                    Text(visit.place.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
        }
    }
}

/// A story card's visit, pushed from Friends: the spot's page with that friend's take up top.
struct FriendTake: Hashable {
    let visit: FriendVisit
    static func == (a: FriendTake, b: FriendTake) -> Bool { a.visit.id == b.visit.id }
    func hash(into h: inout Hasher) { h.combine(visit.id) }
}

/// The story card a FriendTake grows out of, and shrinks back into (the app's zoom open, as ZoomLink does for routes).
private struct TakeSource: ViewModifier {
    let id: String
    @Environment(\.zoomSpace) private var space
    func body(content: Content) -> some View {
        if let space {
            content.matchedTransitionSource(id: "take-" + id, in: space) { $0.clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous)) }
        } else {
            content
        }
    }
}

private struct TakeZoom: ViewModifier {
    let id: String
    @Environment(\.zoomSpace) private var space
    func body(content: Content) -> some View {
        if let space { content.navigationTransition(.zoom(sourceID: "take-" + id, in: space)) } else { content }
    }
}

/// Clink's way in, at the top of Friends: phones together, friends in a second.
struct ClinkEntry: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1).frame(width: 46, height: 46)
                    Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1.2).frame(width: 32, height: 32)
                    Image(systemName: "iphone.gen3.radiowaves.left.and.right").font(.system(size: 17, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clink").font(Typo.display(22))
                    Text("Hold phones together. Friends in a second.").scaledFont(14, cap: 1.6).opacity(0.8)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(Ember.band, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .shadow(color: Ember.shadow.opacity(0.18), radius: 10, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityHint(Text("Becomes friends with someone whose phone is next to yours"))
    }
}
