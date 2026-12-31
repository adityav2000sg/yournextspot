import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var profiles = FriendProfiles.shared
    @ObservedObject private var past = PastVisits.shared
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var chats = Chats.shared
    /// People you follow who don't follow you: they're in the feed though they aren't friends.
    private var followsMore: Bool { Follows.on && (session.user?.followingCount ?? 0) > store.friends.count }
    #if !APPCLIP
    @ObservedObject private var tab = TabStore.shared
    #endif
    /// A NavigationPath, not [Route]: a friend's menu pushes a FriendTake (the spot, with their take up top).
    @State private var path = NavigationPath()
    @State private var showProfile = false
    @State private var adding = false
    @State private var blocking: Friend?
    @State private var removing: Friend?
    @State private var reportingFriend: Friend?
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
                    HStack(alignment: .center, spacing: 12) {
                        Text("Friends").typo(.large).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if session.signedIn { ActivityButton() }
                        if session.signedIn {
                            Button { adding = true } label: { IconCircleLabel(icon: "plus", size: 44, ember: true) }
                                .buttonStyle(.circle).accessibilityLabel("Add friends")
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                    .padding(.top, 8)

                    if !session.signedIn {
                        FriendsEmpty(title: String(localized: "Add your friends"), text: String(localized: "Sign in to swap spots with friends."),
                                     button: String(localized: "Sign in")) { showProfile = true }
                            .padding(.horizontal, Theme.margin).gapAbove(24)
                    } else {
                        // Chats first: one row, always in the same place. What's said is behind it, not on people's own rows.
                        if Chats.isOn, !store.friends.isEmpty || !chats.crews.isEmpty { ChatsRow().padding(.horizontal, Theme.margin).gapAbove(12) }
                        UsernameCard().padding(.horizontal, Theme.margin).gapAbove(24)
                        // Nobody here yet: a crew is the quickest way in, one link for the whole group chat.
                        if !store.incoming.isEmpty || !store.outgoing.isEmpty || !follows.asking.isEmpty {
                            RequestsCard(onAccepted: { f in path.append(Route.friend(f)) })
                                .padding(.horizontal, Theme.margin).gapAbove(24)
                        }
                        if store.friends.isEmpty && store.friendsLoadFailed {
                            LoadFailedRow(title: String(localized: "Couldn't load your friends.")) { await store.pullFriends() }
                                .padding(.horizontal, Theme.margin).gapAbove(24)
                        } else if store.friends.isEmpty, !store.friendsLoaded, !AppConfig.demo {
                            // Not known yet, on a new phone say: "Nobody here" would be wrong to someone with eleven friends.
                            ProgressView().frame(maxWidth: .infinity, minHeight: 160).gapAbove(24)
                                .task {
                                    try? await Task.sleep(for: .seconds(6))
                                    if !Task.isCancelled, !store.friendsLoaded, !store.friendsLoadFailed { await store.pullFriends() }
                                }
                        } else if store.friends.isEmpty {
                            #if !APPCLIP
                            CriticsCard().padding(.horizontal, Theme.margin).gapAbove(24)
                            #endif
                            FriendsEmpty(title: String(localized: "Know someone already?"), text: String(localized: "Send them your invite link and swap spots."),
                                         share: "invite", step: .section)
                                .padding(.horizontal, Theme.margin).gapAbove(32)
                            if followsMore { feedRow.padding(.horizontal, Theme.margin).gapAbove(32) }
                            CrewsSection(creating: $startingCrew) { id in path.append(Route.crew(id)) }
                                .padding(.horizontal, Theme.margin).gapAbove(32)
                            clinkCard.gapAbove(24)
                        } else {
                            // Once, and where it's seen: under Crews it was two screens down.
                            TellMatchesQuestion().padding(.horizontal, Theme.margin).gapAbove(12)
                            // Everyone once, ranked, with what they did last. Then the quickest way to add someone.
                            FriendsRanking(blocking: $blocking, removing: $removing, reporting: $reportingFriend) { f in friendActions(f) }
                                .padding(.horizontal, Theme.margin).gapAbove(12).id("board")
                            clinkCard.gapAbove(24)
                            VStack(spacing: 0) {
                                // Only while there's something left to link (nothing skipped or linked comes back).
                                if !past.open.isEmpty {
                                    PastVisitsRow().transition(.opacity)
                                    if feedShows { Hairline() }
                                }
                                #if !APPCLIP
                                if tab.shows {
                                    TabRow()
                                    if feedShows { Hairline() }
                                }
                                #endif
                                if feedShows { feedRow }
                            }
                            .padding(.horizontal, Theme.margin).gapAbove(12)
                            CrewsSection(creating: $startingCrew) { id in path.append(Route.crew(id)) }
                                .padding(.horizontal, Theme.margin).gapAbove(32)
                            BothWantSection().gapAbove(32)
                        }
                        PhoneFindCard().padding(.horizontal, Theme.margin).gapAbove(24)
                        // The invite ladder, one card: 1 friend a Host seal, 3 Ember and Saffron, 10 the Scoville finish.
                        InviteLadderCard().padding(.horizontal, Theme.margin).gapAbove(24).id("unlock")
                        ShowdownEntryCard(onCode: { codingShowdown = true }).padding(.horizontal, Theme.margin).gapAbove(24)
                    }
                }
                .padding(.bottom, 32)
                .readableColumn()
            }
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
            // -chat f-priya (with -tab friends): your chat with that friend.
            .task {
                guard let id = Launch.value("-chat"), Launch.once("-chat") else { return }
                if let crew = Chats.crewId(id) {
                    // Signed out, a chat closes itself, so not before we know who this is.
                    for _ in 0..<80 where Session.shared.user == nil && !AppConfig.demo { try? await Task.sleep(for: .milliseconds(250)) }
                    try? await Task.sleep(for: .seconds(1)); path.append(Route.chat(Friend.crew(crew, Chats.shared.crews[id]?.name ?? ""))); return
                }
                // The list may still be on its way.
                for _ in 0..<60 where !store.friends.contains(where: { $0.id == id }) { try? await Task.sleep(for: .milliseconds(250)) }
                if let f = store.friends.first(where: { $0.id == id }) {
                    try? await Task.sleep(for: .milliseconds(600)); path.append(Route.chat(f))
                }
            }
            .task { if Launch.once("-chats") { try? await Task.sleep(for: .seconds(1)); path.append(ChatsPage()) } }
            // -friend f-priya (with -tab friends): opens that friend's profile, for screenshots.
            .task {
                if let id = Launch.value("-friend"), Launch.once("-friend"), let f = store.friends.first(where: { $0.id == id }) {
                    try? await Task.sleep(for: .milliseconds(600)); path.append(Route.friend(f))
                }
            }
            #endif
            }
            .pullToRefresh {
                // All at once: one after the other kept the spinner going for as long as you have friends.
                async let news: Void = ActivityStore.shared.load(force: true)
                async let chats: Void = Chats.shared.load(force: true)
                async let social: Void = Social.shared.refresh()
                async let been: Void = past.load(force: true)
                async let crews: Void = Crews.shared.load()
                #if !APPCLIP
                async let owed: Void = tab.load()
                #endif
                async let board: Void = Leaderboards.shared.load(BoardPeriod(rawValue: UserDefaults.standard.string(forKey: "leaderboard.period") ?? "") ?? .month, force: true)
                await store.pullFriends()
                await profiles.loadAll(store.friends, force: true)
                _ = await (news, chats, social, been, crews, board)
                #if !APPCLIP
                await owed
                #endif
            }
            #if !APPCLIP
            .fullScreenCover(isPresented: $clinking) { ClinkView().zoomFrom("clink").environmentObject(store).environmentObject(session) }
            #endif
            .task(id: store.friends.map(\.id)) {
                await Chats.shared.load()
                if session.signedIn, !store.friends.isEmpty { await past.load() }
                await profiles.loadAll(store.friends)
            }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            // A message push, or a place just sent: that chat, on top of Friends.
            .onReceive(router.$openChat) { f in
                guard let f else { return }
                router.openChat = nil
                guard Chats.isOn, Chats.shared.onScreen != f.id else { return }
                path.append(Route.chat(store.friends.first { $0.id == f.id } ?? f))
            }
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
            .navigationDestination(for: ChatsPage.self) { _ in ChatsView { path.append($0) } }
            .navigationDestination(for: ActivityPage.self) { _ in
                ActivityView { f in path.append(Route.friend(f)) }
            }
            .navigationDestination(for: FriendFeedPage.self) { _ in FriendFeedView() }
            .navigationDestination(for: RequestsPage.self) { _ in
                RequestsView { f in path.append(Route.friend(f)) }
            }
            #if !APPCLIP
            .task(id: session.signedIn) { if session.signedIn || AppConfig.demo { await tab.load() } }
            .onReceive(router.$openTab) { on in
                guard on else { return }
                router.openTab = false
                path.append(Route.tab)
            }
            #endif
            .onReceive(router.$openPerson) { p in
                guard let p else { return }
                router.openPerson = nil
                path.append(Route.friend(store.friends.first { $0.id == p.id } ?? p))
            }
            .onReceive(router.$openActivity) { on in
                guard on else { return }
                router.openActivity = false
                path.append(ActivityPage())
            }
            .onReceive(router.$openRequests) { on in
                guard on else { return }
                router.openRequests = false
                path = NavigationPath([RequestsPage()])
            }
            .navigationDestination(for: FriendTake.self) { t in
                FriendVisitView(visit: t.visit)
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
        }
    }

    private var feedShows: Bool { !store.friendVisits.isEmpty || followsMore }
    private var feedRow: some View {
        NavigationLink(value: FriendFeedPage()) {
            PlainRowLabel(title: Follows.on ? String(localized: "Everyone you follow") : String(localized: "Everything from friends"), subtitle: String(localized: "Where they've been, as they log it"))
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("feed")
    }

    private func first(_ name: String) -> String { FirstName.of(name) }

    private var clinkCard: some View {
        ClinkEntry { clinking = true }.zoomTile("clink", corner: Corner.hero).padding(.horizontal, Theme.margin)
    }

    /// Held on a friend's row: their Passport, their latest spot, then mute, remove, report and block.
    @ViewBuilder private func friendActions(_ f: Friend) -> some View {
        Button("See \(first(f.name))'s profile", systemImage: "person.crop.circle") { path.append(Route.friend(f)) }
        if Chats.isOn { Button("Message \(first(f.name))", systemImage: "bubble.left") { path.append(Route.chat(f)) } }
        if let v = store.friendVisits.filter({ $0.friend.id == f.id }).max(by: { $0.createdAt < $1.createdAt }) {
            Button("\(first(f.name))'s take on \(v.place.name)", systemImage: "text.bubble") { path.append(FriendTake(visit: v)) }
        }
        MuteButton(friend: f)
        Button("Report", systemImage: "flag") { reportingFriend = f }
        Button(Follows.on ? "Unfollow" : "Remove friend", systemImage: "person.badge.minus", role: .destructive) { removing = f }.tint(.red)
        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = f }.tint(.red)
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
            Monogram(initial: (session.user?.displayName?.first ?? String(localized: "You").first).map { String($0).uppercased() } ?? "",
                     hue: PersonColour.hue("me"), size: size)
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
            Poster(line: String(localized: "Invite your friends"))
            if let code = session.user?.inviteCode {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your friend code").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Text(code).typo(.hero).foregroundStyle(Ember.ember)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .textSelection(.enabled)
                }
                HStack(spacing: 12) {
                    InviteShareLink {
                        Label("Share invite link", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(EmberButtonStyle(height: 52, wide: false))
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
            HStack(spacing: 12) {
                GlassButton(title: String(localized: "From contacts"), icon: "person.crop.circle.badge.plus", action: onContacts)
                GlassButton(title: String(localized: "Enter a code"), icon: "number", action: onEnterCode)
            }
            Text("Anyone with your code can send you a request. You say yes.")
                .scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .aura(0.28, size: 380)
    }
}

/// Signed out or no friends yet: a poster line and one ember button, on the aura. No box.
struct FriendsEmpty: View {
    let title: String, text: String
    var button: String? = nil
    var share: String? = nil
    var step = TypoStep.large
    var action: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Poster(line: title, step: step)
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

/// A friend's latest visit, pushed from Friends: the spot's page with that friend's take up top.
struct FriendTake: Hashable {
    let visit: FriendVisit
    static func == (a: FriendTake, b: FriendTake) -> Bool { a.visit.id == b.visit.id }
    func hash(into h: inout Hasher) { h.combine(visit.id) }
}

/// Clink's way in, under your friends: phones together, one more friend.
struct ClinkEntry: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clink phones").typo(.section)
                    Text("Hold together to add a friend.").font(.system(.subheadline)).opacity(0.9)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ClinkMark()
            }
            .foregroundStyle(Ember.paper)
            .padding(.horizontal, 20).padding(.vertical, 20)
            .frame(minHeight: 100)
            .background(Ember.yes, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Becomes friends with someone whose phone is next to yours"))
    }
}

/// Two phones touching, one yours, with the clink above them.
struct ClinkMark: View {
    var body: some View {
        Canvas { ctx, _ in
            let line = StrokeStyle(lineWidth: 2.5, lineCap: .round)
            ctx.stroke(Path(roundedRect: CGRect(x: 1.5, y: 13, width: 20, height: 36), cornerRadius: 5, style: .continuous), with: .foreground, style: line)
            ctx.fill(Path(roundedRect: CGRect(x: 25.5, y: 11.75, width: 22.5, height: 38.5), cornerRadius: 6, style: .continuous), with: .foreground)
            for (a, b) in [(CGPoint(x: 11, y: 1.5), CGPoint(x: 15, y: 6.5)), (CGPoint(x: 24, y: 1), CGPoint(x: 24, y: 6.5)), (CGPoint(x: 37, y: 1.5), CGPoint(x: 33, y: 6.5))] {
                ctx.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .foreground, style: line)
            }
        }
        .frame(width: 49, height: 51).accessibilityHidden(true)
    }
}
