import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var profiles = FriendProfiles.shared
    /// A NavigationPath, not [Route]: a story card pushes a FriendTake (the spot, with that friend's take up top).
    @State private var path = NavigationPath()
    /// Counts taps on the story cards, for their haptic (.pressable has none of its own).
    @State private var cardTaps = 0
    @State private var showSearch = false
    @State private var showProfile = false
    @State private var enteringCode = false
    @State private var findingFriends = false
    @State private var code = ""
    @State private var reporting: FriendVisit?
    @State private var blocking: Friend?
    @State private var removing: Friend?
    @State private var reportingFriend: Friend?
    /// Friends whose line in the summary is open.
    @State private var open: Set<String> = []
    @AppStorage("league.month") private var leagueMonth = false

    @State private var codingShowdown = false
    @State private var showdownCode = ""
    @EnvironmentObject var sd: Showdown

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                TidyStack(spacing: 0) {
                    // Header: the title, a glass search circle and an ember plus.
                    HStack(alignment: .center, spacing: 10) {
                        Text("Friends").font(Typo.display(34)).tracking(-1).foregroundStyle(Ember.ink)
                        Spacer()
                        IconCircle(icon: "magnifyingglass", label: "Search and add", size: 44) { showSearch = true }
                        IconCircle(icon: "plus", label: "Add people", size: 44, ember: true) { findingFriends = true }
                    }
                    .padding(.horizontal, Theme.margin)
                    .padding(.top, 8)

                    if !session.signedIn {
                        FriendsEmpty(title: "Eating's better with friends", text: "Sign in to swap spots with friends. Your visits stay private until you add someone.",
                                     button: "Sign in") { showProfile = true }
                            .padding(.horizontal, Theme.margin).gapAbove(28)
                    } else {
                        if !store.incoming.isEmpty || !store.outgoing.isEmpty { requests.padding(.horizontal, Theme.margin).gapAbove(20) }
                        if store.friends.isEmpty {
                            FriendsEmpty(title: "No friends yet. Fixable.", text: "Send your invite link. When they open it and say yes, their spots show up here.",
                                         share: "invite")
                                .padding(.horizontal, Theme.margin).gapAbove(28)
                        } else {
                            // Remove, block and report open from a friend's card or row (hold it),
                            // so their dialogs come from there, not the middle of the screen.
                            friendCards
                            .confirmationDialog(blocking.map { "Block \($0.name)? You'll stop being friends and won't see each other's visits." } ?? "",
                                                isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                                Button("Block", role: .destructive) { if let b = blocking { Task { await store.block(b) } } }
                            }
                            .confirmationDialog(removing.map { "Remove \($0.name) as a friend? You'll stop seeing each other's spots." } ?? "",
                                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                                Button("Remove", role: .destructive) { if let f = removing { Task { await store.removeFriend(f) } } }
                            }
                            .confirmationDialog(reportingFriend.map { "What's wrong with \(first($0.name))'s account?" } ?? "",
                                                isPresented: Binding(get: { reportingFriend != nil }, set: { if !$0 { reportingFriend = nil } }), titleVisibility: .visible) {
                                ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                                    Button(label) { if let f = reportingFriend { Task { await store.report(visit: nil, user: f, reason: reason) } } }
                                }
                            }
                            .gapAbove(20)
                            yourFriends.padding(.horizontal, Theme.margin).gapAbove(40)
                            league.padding(.horizontal, Theme.margin).gapAbove(44)
                            summary.padding(.horizontal, Theme.margin).gapAbove(28)
                            BothWantSection().gapAbove(48)
                        }
                        FriendCodeCard(onContacts: { findingFriends = true }, onEnterCode: { enteringCode = true })
                            .padding(.horizontal, Theme.margin).gapAbove(52)
                        PhoneFindCard().padding(.horizontal, Theme.margin).gapAbove(20)
                        InviteRewardCard().padding(.horizontal, Theme.margin).gapAbove(20)
                        ShowdownEntryCard(onCode: { codingShowdown = true }, closing: true).gapAbove(52)
                    }
                }
                .padding(.bottom, session.signedIn ? 0 : 40)
                // The page itself is cream (or char); only past the end, under the tab bar, is the Showdown red.
                .background(Theme.ground)
            }
            .refreshable {
                await store.pullFriends(); await Social.shared.refresh()
                for f in store.friends { await profiles.load(f, force: true) }
            }
            .task(id: store.friends.map(\.id)) { await profiles.loadAll(store.friends) }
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
            .appDestinations()
            .navigationDestination(for: FriendTake.self) { t in
                FriendVisitView(visit: t.visit).modifier(TakeZoom(id: t.visit.id))
            }
            // A tab's root always shows the tab bar, even after a cancelled swipe back from a page that hides it.
            .toolbar(.visible, for: .tabBar)
            .fullScreenCover(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $findingFriends, onDismiss: { Task { await store.pullFriends() } }) { FindFriendsView() }
            .alert("Add a friend by code", isPresented: $enteringCode) {
                TextField("MAYA4821", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Send request") { let c = code; code = ""; Task { await store.acceptInvite(c) } }
                Button("Cancel", role: .cancel) { code = "" }
            } message: { Text("Their code is their name and a number, like MAYA4821, on their profile in Chili. They get a request and say yes. They don't need yours.") }
            .alert("Join a Showdown", isPresented: $codingShowdown) {
                TextField("Game code", text: $showdownCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Join") { let c = showdownCode; showdownCode = ""; if !c.isEmpty { sd.open(code: c) } }
                Button("Cancel", role: .cancel) { showdownCode = "" }
            } message: { Text("Type the code from whoever started it.") }
            .confirmationDialog("What's wrong with this post?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                    Button(label) { if let r = reporting { Task { await store.report(visit: r, user: nil, reason: reason) } } }
                }
            }
        }
    }

    private func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    /// Requests as dark glass rows: avatar, name, an ember Accept and a glass close.
    private var requests: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(store.incoming) { f in
                HStack(spacing: 12) {
                    Avatar(friend: f, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                        Text("Wants to be friends").font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    EmberButton(title: "Accept", height: 36, wide: false) { Task { await store.acceptRequest(f) } }
                    IconCircle(icon: "xmark", label: "Not now", size: 36) { withAnimation(.easeOut(duration: 0.25)) { store.dropRequest(f) } }
                }
                .padding(12)
                .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .transition(.opacity)
            }
            ForEach(store.outgoing) { f in
                HStack(spacing: 10) {
                    Avatar(friend: f, size: 28)
                    Text("Waiting for \(first(f.name))").font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(1)
                    Spacer(minLength: 8)
                    TextLink(title: "Cancel", chevron: false) { withAnimation(.easeOut(duration: 0.25)) { store.dropRequest(f) } }
                        .frame(minHeight: 36)
                        .accessibilityLabel("Cancel your request to \(first(f.name))")
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: Friends' latest spots: a big photo card each. Tap one to open that visit (the spot, with their take up top);
    // hold it to see their Passport, remove, report or block.

    private var friendCards: some View {
        let latest = Dictionary(grouping: store.friendVisits, by: \.friend.id).compactMapValues { $0.max { $0.createdAt < $1.createdAt } }
        let order = store.friends.sorted { (latest[$0.id]?.createdAt ?? .distantPast) > (latest[$1.id]?.createdAt ?? .distantPast) }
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
                    .simultaneousGesture(TapGesture().onEnded { cardTaps += 1 })
                    .contextMenu { friendActions(f) }
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .sensoryFeedback(.impact(weight: .light), trigger: cardTaps)
    }

    /// Held on a friend's card or row: their Passport, then remove, report and block.
    @ViewBuilder private func friendActions(_ f: Friend) -> some View {
        Button("See \(first(f.name))'s Passport", systemImage: "person.crop.circle") { path.append(Route.friend(f)) }
        Button("Remove friend", systemImage: "person.badge.minus") { removing = f }
        Button("Report", systemImage: "flag") { reportingFriend = f }
        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = f }
    }

    // MARK: Your friends: one row each, no box. Avatar, name, spots, their latest and when; opens their Passport.

    private var yourFriends: some View {
        let latest = Dictionary(grouping: store.friendVisits, by: \.friend.id).compactMapValues { $0.max { $0.visitDate < $1.visitDate } }
        let rows: [(friend: Friend, summary: FriendSummary, last: FriendVisit?)] = store.friends.map { f in
            let s = profiles.summary(f, store: store)
            let last = [s.visits.first, latest[f.id]].compactMap { $0 }.max { $0.visitDate < $1.visitDate }
            return (f, s, s.sharing ? last : nil)
        }
        .sorted { a, b in
            let x = a.last?.visitDate ?? .distantPast, y = b.last?.visitDate ?? .distantPast
            return x != y ? x > y : a.friend.name.localizedCaseInsensitiveCompare(b.friend.name) == .orderedAscending
        }
        return VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: "Your friends", count: rows.count > 1 ? "\(rows.count)" : nil)
            EmberRowGroup {
                ForEach(rows, id: \.friend.id) { r in
                    ZoomLink(value: Route.friend(r.friend)) { friendRow(r.friend, r.summary, last: r.last) }
                        .buttonStyle(.row)
                        .accessibilityHint("Opens \(first(r.friend.name))'s Passport")
                        .contextMenu { friendActions(r.friend) }
                }
            }
        }
    }

    private func friendRow(_ f: Friend, _ s: FriendSummary, last: FriendVisit?) -> some View {
        let line: String = !s.sharing ? "Keeps their visits private"
            : last.map { "\($0.place.name)\($0.withYou == true ? " · with you" : "") · \(ago($0.visitDate))" } ?? "Nothing logged yet"
        return HStack(spacing: 14) {
            Avatar(friend: f, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if s.sharing {
                Text("\(s.spots) \(s.spots == 1 ? "spot" : "spots")").font(.system(.subheadline)).monospacedDigit()
                    .foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
            }
            EmberChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "today", "yesterday", "3 days ago", "2 weeks ago", then the date.
    private func ago(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        case 2..<7: return "\(days) days ago"
        case 7..<14: return "a week ago"
        case 14..<31: return "\(days / 7) weeks ago"
        default:
            return cal.isDate(d, equalTo: .now, toGranularity: .year) ? d.formatted(.dateTime.day().month(.abbreviated))
                                                                      : d.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    // MARK: The feed: one plain row per friend, opened on tap

    private var summary: some View {
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: .now) ?? .now
        let monthAgo = cal.date(byAdding: .day, value: -30, to: .now) ?? .now
        let week = store.friendVisits.filter { $0.createdAt >= weekAgo }
        let recent = week.isEmpty ? store.friendVisits.filter { $0.createdAt >= monthAgo } : week
        let span = week.isEmpty ? "this month" : "this week"
        let byFriend = Dictionary(grouping: recent, by: \.friend.id)
        let order = byFriend.values.sorted { ($0.map(\.createdAt).max() ?? .distantPast) > ($1.map(\.createdAt).max() ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 0) {
            if order.isEmpty {
                Text("Quiet in here. Nobody's logged anything in the last month.").font(.system(size: 13.5)).foregroundStyle(Ember.ink2)
            } else {
                ForEach(Array(order.enumerated()), id: \.offset) { i, vs in
                    if i > 0 { Hairline() }
                    summaryLine(vs.sorted { $0.createdAt > $1.createdAt }, span: span)
                }
            }
        }
    }

    private func summaryLine(_ vs: [FriendVisit], span: String) -> some View {
        let f = vs[0].friend
        let spots = Set(vs.map { Outlet.key($0.place) }).count
        var seen = Set<String>()
        let names = vs.compactMap { seen.insert($0.place.name).inserted ? $0.place.name : nil }
        let listed = names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " and \(names.count - 2) more" : "")
        let isOpen = open.contains(f.id)
        return VStack(spacing: 0) {
            Button {
                withAnimation(.snappy) { if isOpen { open.remove(f.id) } else { open.insert(f.id) } }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    Avatar(friend: f, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        (Text(first(f.name)).fontWeight(.bold) + Text(" logged \(spots) \(spots == 1 ? "spot" : "spots") \(span)"))
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink)
                        Text(listed).font(.system(size: 13.5)).foregroundStyle(Ember.ink2).lineLimit(1)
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
                        ZoomLink(value: Route.place(v.place)) { CompactVisitRow(visit: v) }
                            .buttonStyle(.row)
                            .contextMenu {
                                if !store.visited(v.place) {
                                    let on = store.wantToGo.contains(v.place)
                                    Button(on ? "Take off your Hit list" : "I want to go", systemImage: on ? "minus.circle" : "plus.circle") {
                                        store.setHitList(v.place, on: !on)
                                    }
                                }
                                Button("Report post", systemImage: "flag") { reporting = v }
                            }
                    }
                    TextLink(title: "See all of \(first(f.name))'s spots") { path.append(Route.friend(f)) }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: League: a podium for the top three, plain rows after

    private var league: some View {
        let cal = Calendar.current
        let monthName = Date.now.formatted(.dateTime.month(.wide))
        func mine() -> Int {
            leagueMonth ? Set(store.visits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.map { Outlet.key($0.place) }).count
                        : store.spotCount
        }
        var rows: [(name: String, friend: Friend?, count: Int)] = store.friends.map { f in
            let s = profiles.summary(f, store: store)
            return (name: f.name, friend: Optional(f), count: s.sharing ? (leagueMonth ? s.monthSpots : s.spots) : 0)
        }
        rows.append((name: "You", friend: nil, count: mine()))
        // Most first; on a tie you're listed first, then by name, so the order never jumps about.
        rows.sort { a, b in a.count != b.count ? a.count > b.count : (a.friend == nil) != (b.friend == nil) ? a.friend == nil : a.name < b.name }
        let leader = rows.first
        let tied = rows.count > 1 && rows[1].count == leader?.count
        let podium = Array(rows.prefix(3))
        // Second, first, third: the leader stands in the middle, tallest.
        let stand: [Int] = podium.count == 3 ? [1, 0, 2] : podium.count == 2 ? [1, 0] : [0]
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center) {
                Text(leagueMonth ? "This month's league" : "The league").font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Segment(options: [(true, "Month"), (false, "All time")], selection: $leagueMonth)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(stand, id: \.self) { i in
                    let r = podium[i]
                    podiumStep(rank: i, name: r.friend == nil ? "You" : first(r.name), count: r.count, friend: r.friend)
                }
            }
            .animation(.spring(duration: 0.45, bounce: 0.25), value: leagueMonth)
            if rows.count > 3 {
                VStack(spacing: 0) {
                    ForEach(Array(rows.dropFirst(3).prefix(5).enumerated()), id: \.offset) { i, r in
                        if i > 0 { Hairline() }
                        if let f = r.friend {
                            ZoomLink(value: Route.friend(f)) { LeaderRow(rank: i + 4, name: r.name, count: r.count, friend: f).padding(.vertical, 10) }.buttonStyle(.row)
                        } else {
                            Button { AppRouter.shared.tab = "passport" } label: {
                                LeaderRow(rank: i + 4, name: r.name, count: r.count, friend: nil).padding(.vertical, 10)
                            }
                            .buttonStyle(.row)
                            .accessibilityHint("Opens your Passport")
                        }
                    }
                }
            }
            Text(leagueMonth && leader?.count == 0 ? "Nobody's logged a spot in \(monthName) yet. First one takes the lead."
                 : leagueMonth ? "Spots you each visited in \(monthName)." + (tied ? " Neck and neck." : "")
                 : tied ? "Every spot you've each logged. Neck and neck."
                 : leader?.friend == nil ? "Every spot you've each logged. You're top."
                 : "Every spot you've each logged. \(first(leader?.name ?? "A friend")) leads.")
                .font(.system(size: 13.5)).foregroundStyle(Ember.ink3)
        }
    }

    /// One step of the podium: the face, the name, then the block with the count. Yours is ember when you lead.
    @ViewBuilder private func podiumStep(rank: Int, name: String, count: Int, friend: Friend?) -> some View {
        let hot = rank == 0 && friend == nil
        let height: CGFloat = rank == 0 ? 128 : rank == 1 ? 98 : 80
        let label = VStack(spacing: 8) {
            Group {
                if let friend { Avatar(friend: friend, size: 60) } else { MyFace(size: 60) }
            }
            .padding(3)
            .overlay(Circle().strokeBorder(rank == 0 ? AnyShapeStyle(Ember.fill) : AnyShapeStyle(Ember.ink.opacity(0.7)), lineWidth: 2.5))
            Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
            VStack(spacing: 0) {
                Text("\(count)").font(Typo.display(rank == 0 ? 38 : 32)).tracking(-1).foregroundStyle(Ember.ink)
                    .contentTransition(.numericText(value: Double(count)))
                Text(count == 1 ? "spot" : "spots").font(.system(size: 13)).foregroundStyle(hot ? .white.opacity(0.85) : Ember.ink2)
            }
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                if hot { EmberFill(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)) }
                else { GlassFill(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), shadow: false) }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        if let friend {
            ZoomLink(value: Route.friend(friend)) { label }.buttonStyle(.pressable)
        } else {
            Button { AppRouter.shared.tab = "passport" } label: { label }.buttonStyle(.pressable).accessibilityHint("Opens your Passport")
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
                    Text("With you").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                }
                Text(visit?.place.name ?? "Nothing yet").font(Typo.display(22)).tracking(-0.6).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
                if let visit {
                    Text(visit.rating.short).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background {
                            if visit.rating == .obsessed { EmberFill(shape: Capsule(), glow: false) }
                            else { GlassFill(shape: Capsule(), dark: false, shadow: false) }
                        }
                }
            }
            .padding(12)
        }
        .frame(width: 152, height: 200)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Avatar(friend: friend, size: 28).overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                Text(first).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            }
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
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
            Group {
                if let n = session.user?.displayName?.first { Text(String(n).uppercased()) } else { Image(systemName: "person.fill") }
            }
            .font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).emberFill(Circle(), glow: false)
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
            Poster(kicker: "Add people", line: "Bring your people.")
            if let code = session.user?.inviteCode {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your code").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Text(code).font(Typo.display(50)).tracking(-1.5).hotText()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .shadow(color: Ember.glow.opacity(0.35), radius: 18)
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
                    .accessibilityLabel(copied ? "Copied" : "Copy your code")
                }
            }
            HStack(spacing: 10) {
                GlassButton(title: "From contacts", icon: "person.crop.circle.badge.plus", action: onContacts)
                GlassButton(title: "Enter a code", icon: "number", action: onEnterCode)
            }
            Text("Anyone with your code can send you a request. You say yes.")
                .font(.system(size: 13.5)).foregroundStyle(Ember.ink3).fixedSize(horizontal: false, vertical: true)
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
        .onAppear { bob = true }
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
                        Text(visit.withYou == true ? "\(visit.friend.name) went with you to" : "\(visit.friend.name) went to").font(Typo.secondary).foregroundStyle(.secondary)
                        Text(visit.place.name).font(Typo.headline)
                    }
                    Spacer()
                    Text(visit.when).font(Typo.caption).foregroundStyle(.secondary)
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
                    Text(visit.place.subtitle).font(Typo.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct LeaderRow: View {
    let rank: Int
    let name: String
    let count: Int
    let friend: Friend?
    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)").scaledFont(17, .semibold).monospacedDigit()
                .foregroundStyle(.secondary).frame(width: 18)
            if let friend { Avatar(friend: friend, size: 32) } else {
                Image(systemName: "person.fill").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 32, height: 32).emberFill(Circle(), glow: false)
            }
            Text(name).font(.system(.body, weight: friend == nil ? .semibold : .regular)).foregroundStyle(Ember.ink)
            Spacer()
            Text("\(count) \(count == 1 ? "spot" : "spots")").scaledFont(17, .semibold).monospacedDigit().foregroundStyle(Ember.ink)
            Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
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
            content.matchedTransitionSource(id: "take-" + id, in: space) { $0.clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)) }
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
