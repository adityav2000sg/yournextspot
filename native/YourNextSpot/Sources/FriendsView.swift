import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var profiles = FriendProfiles.shared
    @State private var path: [Route] = []
    @State private var showSearch = false
    @State private var showProfile = false
    @State private var enteringCode = false
    @State private var findingFriends = false
    @State private var code = ""
    @State private var reporting: FriendVisit?
    @State private var blocking: Friend?
    @State private var removing: Friend?
    @State private var reportingFriend: Friend?
    /// The friend picked in the chip row; nil is Everyone.
    @State private var picked: Friend?
    /// Friends whose line in the summary is open.
    @State private var open: Set<String> = []
    @AppStorage("league.month") private var leagueMonth = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    TopBar(title: "Friends", subtitle: subtitle, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, 16)

                    if !session.signedIn {
                        FriendsEmpty(title: "Eating's better with friends", text: "Sign in to swap spots with friends. Your visits stay private until you add someone.",
                                     button: "Sign in") { showProfile = true }
                            .padding(.horizontal, 16)
                    } else {
                        if !store.incoming.isEmpty || !store.outgoing.isEmpty { requests.padding(.horizontal, 16) }
                        if store.friends.isEmpty {
                            FriendsEmpty(title: "No friends yet. Fixable.", text: "Send your invite link. When they open it and say yes, their spots show up here.",
                                         share: "invite")
                                .padding(.horizontal, 16)
                            FriendCodeCard(onContacts: { findingFriends = true }, onEnterCode: { enteringCode = true }).padding(.horizontal, 16)
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                // Remove, block and report open from the chips (or the friend's panel just below),
                                // so their dialogs come from there, not the middle of the screen.
                                chips
                                    .confirmationDialog(blocking.map { "Block \($0.name)? You'll stop being friends and won't see each other's visits." } ?? "",
                                                        isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                                        Button("Block", role: .destructive) { if let b = blocking { picked = nil; Task { await store.block(b) } } }
                                    }
                                    .confirmationDialog(removing.map { "Remove \($0.name) as a friend? You'll stop seeing each other's spots." } ?? "",
                                                        isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                                        Button("Remove", role: .destructive) { if let f = removing { picked = nil; Task { await store.removeFriend(f) } } }
                                    }
                                    .confirmationDialog(reportingFriend.map { "What's wrong with \(first($0.name))'s account?" } ?? "",
                                                        isPresented: Binding(get: { reportingFriend != nil }, set: { if !$0 { reportingFriend = nil } }), titleVisibility: .visible) {
                                        ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                                            Button(label) { if let f = reportingFriend { Task { await store.report(visit: nil, user: f, reason: reason) } } }
                                        }
                                    }
                                if let f = picked { friendPanel(f).padding(.horizontal, 16) } else { summary.padding(.horizontal, 16) }
                            }
                            .animation(.snappy, value: picked?.id)
                            if picked == nil {
                                BothWantSection()
                                league.padding(.horizontal, 16)
                            }
                            FriendCodeCard(onContacts: { findingFriends = true }, onEnterCode: { enteringCode = true }).padding(.horizontal, 16)
                        }
                        PhoneFindCard().padding(.horizontal, 16)
                        InviteRewardCard().padding(.horizontal, 16)
                        ShowdownEntryCard().padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .refreshable {
                await store.pullFriends(); await Social.shared.refresh()
                for f in store.friends { await profiles.load(f, force: true) }
            }
            .task(id: store.friends.map(\.id)) { await profiles.loadAll(store.friends) }
            .onChange(of: store.friends.map(\.id)) { _, ids in if let p = picked, !ids.contains(p.id) { picked = nil } }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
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
            .confirmationDialog("What's wrong with this post?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                    Button(label) { if let r = reporting { Task { await store.report(visit: r, user: nil, reason: reason) } } }
                }
            }
        }
    }

    private var subtitle: String {
        switch store.friends.count {
        case 0: "Better with company"
        case 1: "1 friend, very hungry"
        default: "\(store.friends.count) friends, all hungry"
        }
    }

    private func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    private var requests: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            if !store.incoming.isEmpty {
                SectionHeader(title: "Want to be friends")
                ForEach(store.incoming) { f in
                    CardBox {
                        HStack(spacing: 12) {
                            Avatar(friend: f, size: 36)
                            Text(f.name).font(Typo.headline).lineLimit(1)
                            Spacer(minLength: 8)
                            Button("Not now") { withAnimation(.easeOut(duration: 0.25)) { store.dropRequest(f) } }
                                .scaledFont(15, .medium).foregroundStyle(.secondary)
                                .frame(minHeight: 36).buttonStyle(.plain)
                            Button("Accept") { Task { await store.acceptRequest(f) } }
                                .scaledFont(15, .semibold).foregroundStyle(Theme.onPrimary)
                                .padding(.horizontal, 14).frame(minHeight: 36).background(Theme.primary, in: Capsule())
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            if !store.outgoing.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.outgoing) { f in
                        HStack(spacing: 10) {
                            Avatar(friend: f, size: 28)
                            Text("Waiting for \(first(f.name))").font(Typo.secondary).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            Button("Cancel") { withAnimation(.easeOut(duration: 0.25)) { store.dropRequest(f) } }
                                .font(Typo.secondary).foregroundStyle(Theme.primaryText)
                                .frame(minHeight: 36).buttonStyle(.plain)
                                .accessibilityLabel("Cancel your request to \(first(f.name))")
                        }
                    }
                }
                .padding(.top, store.incoming.isEmpty ? 0 : 4)
            }
        }
    }

    // MARK: Chips: Everyone, then each friend (hold one to remove, report or block)

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { picked = nil } label: { chip(nil, on: picked == nil) }.buttonStyle(.pressable)
                ForEach(store.friends) { f in
                    Button { picked = f } label: { chip(f, on: picked?.id == f.id) }
                        .buttonStyle(.pressable)
                        .contextMenu {
                            Button("See \(first(f.name))'s Passport", systemImage: "person.crop.circle") { path.append(.friend(f)) }
                            Button("Remove friend", systemImage: "person.badge.minus") { removing = f }
                            Button("Report", systemImage: "flag") { reportingFriend = f }
                            Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = f }
                        }
                }
            }
            .padding(.horizontal, 16)
        }
        .sensoryFeedback(.selection, trigger: picked?.id)
    }

    private func chip(_ f: Friend?, on: Bool) -> some View {
        HStack(spacing: 8) {
            if let f { Avatar(friend: f, size: 28) }
            Text(f.map { first($0.name) } ?? "Everyone").font(.system(.callout, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.7))
        .padding(.leading, f == nil ? 16 : 6).padding(.trailing, 16).frame(height: 44)
        .background(on ? Theme.card : .clear, in: Capsule())
        .overlay(Capsule().strokeBorder(on ? Theme.ink.opacity(0.12) : .clear, lineWidth: 1))
    }

    // MARK: One friend: their Passport, then their latest

    private func friendPanel(_ f: Friend) -> some View {
        let s = profiles.summary(f, store: store)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
            ZoomLink(value: Route.friend(f)) {
                HStack(spacing: 14) {
                    Image(systemName: "person.text.rectangle").scaledFont(20, .medium, cap: 1.35).foregroundStyle(Theme.primaryText)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(first(f.name))'s Passport").font(Typo.headline).foregroundStyle(Theme.ink)
                        if s.sharing {
                            Text("\(s.spots) \(s.spots == 1 ? "spot" : "spots") · \(s.cities) \(s.cities == 1 ? "city" : "cities")")
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                }
                .padding(16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .buttonStyle(.pressable)
                // Report, block and remove, in plain sight (also on a long press of their photo above).
                Menu {
                    Button("See \(first(f.name))'s Passport", systemImage: "person.crop.circle") { path.append(.friend(f)) }
                    Button("Report \(first(f.name))", systemImage: "flag") { reportingFriend = f }
                    Button("Remove friend", systemImage: "person.badge.minus") { removing = f }
                    Button("Block \(first(f.name))", systemImage: "hand.raised", role: .destructive) { blocking = f }
                } label: {
                    Image(systemName: "ellipsis").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Theme.ink)
                        .frame(width: 52).frame(maxHeight: .infinity)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
                .accessibilityLabel("More")
            }
            .fixedSize(horizontal: false, vertical: true)

            // Only here, with one friend picked: the places you've both been, three at a time, the rest a tap away.
            if s.sharing, !s.bothBeen.isEmpty {
                let total = max(s.bothBeen.count, profiles.bothCount(f) ?? 0)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionHeader(title: "You've both been")
                        Spacer()
                        if total > 3 {
                            NavigationLink { BothBeenList(friend: f, rows: s.bothBeen) } label: {
                                Text("See all \(total)").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText).frame(minHeight: 44)
                            }
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(s.bothBeen.prefix(3).enumerated()), id: \.offset) { i, b in
                            if i > 0 { Divider().padding(.leading, 70) }
                            ZoomLink(value: Route.place(b.place.place)) { BothBeenRow(friend: f, both: b) }.buttonStyle(.plain)
                        }
                    }
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
                SectionHeader(title: "\(first(f.name))'s latest")
            }
            if !s.sharing {
                Text("\(first(f.name)) keeps their visits to themselves.").font(Typo.secondary).foregroundStyle(.secondary)
            } else if s.visits.isEmpty {
                Text("\(first(f.name)) hasn't logged anything yet.").font(Typo.secondary).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(s.visits.prefix(10).enumerated()), id: \.element.id) { i, v in
                        if i > 0 { Divider().padding(.leading, 70) }
                        ZoomLink(value: Route.place(v.place)) { CompactVisitRow(visit: v) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Report post", systemImage: "flag") { reporting = v }
                            }
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }

    // MARK: Everyone: one line per friend, opened on tap, instead of a wall of big cards

    private var summary: some View {
        let cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: .now) ?? .now
        let monthAgo = cal.date(byAdding: .day, value: -30, to: .now) ?? .now
        let week = store.friendVisits.filter { $0.createdAt >= weekAgo }
        let recent = week.isEmpty ? store.friendVisits.filter { $0.createdAt >= monthAgo } : week
        let span = week.isEmpty ? "this month" : "this week"
        let byFriend = Dictionary(grouping: recent, by: \.friend.id)
        let order = byFriend.values.sorted { ($0.map(\.createdAt).max() ?? .distantPast) > ($1.map(\.createdAt).max() ?? .distantPast) }
        return VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: week.isEmpty ? "Lately" : "This week")
            if order.isEmpty {
                Text("Quiet in here. Nobody's logged anything in the last month.").font(Typo.secondary).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(order.enumerated()), id: \.offset) { i, vs in
                        if i > 0 { Divider().padding(.leading, 62) }
                        summaryLine(vs.sorted { $0.createdAt > $1.createdAt }, span: span)
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                // Opening a friend's week grows the card; the rows never spill outside it while it does.
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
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
                HStack(alignment: .top, spacing: 12) {
                    Avatar(friend: f, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(first(f.name)) logged \(spots) \(spots == 1 ? "spot" : "spots") \(span)").font(Typo.headline).foregroundStyle(Theme.ink)
                        Text(listed).font(Typo.secondary).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0)).padding(.top, 4)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides their spots" : "Shows their spots")
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(vs) { v in
                        ZoomLink(value: Route.place(v.place)) { CompactVisitRow(visit: v) }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Report post", systemImage: "flag") { reporting = v } }
                    }
                    Button { picked = f } label: {
                        Text("See all of \(first(f.name))'s spots").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: League: all time by default, or this month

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
        return VStack(alignment: .leading, spacing: Theme.inside) {
            HStack {
                Text("League").font(Typo.display(22))
                Spacer()
                Picker("Period", selection: $leagueMonth) {
                    Text("All time").tag(false)
                    Text("This month").tag(true)
                }
                .pickerStyle(.segmented).frame(width: 200)
            }
            CardBox {
                VStack(spacing: 14) {
                    ForEach(Array(rows.prefix(8).enumerated()), id: \.offset) { i, r in
                        if let f = r.friend {
                            ZoomLink(value: Route.friend(f)) { LeaderRow(rank: i + 1, name: r.name, count: r.count, friend: f) }.buttonStyle(.plain)
                        } else {
                            // You too: your own Passport.
                            Button { AppRouter.shared.tab = "passport" } label: {
                                LeaderRow(rank: i + 1, name: r.name, count: r.count, friend: nil).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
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
                .font(Typo.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }
}

/// Your friend code where people need it: "Add people. Your code is MAYA4821", with copy and share, plus Contacts and Add code.
struct FriendCodeCard: View {
    @EnvironmentObject var session: Session
    var onContacts: () -> Void
    var onEnterCode: () -> Void
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add people").font(Typo.display(22))
            if let code = session.user?.inviteCode {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your code").font(Typo.caption).foregroundStyle(.secondary)
                        Text(code).font(Typo.headline.monospaced()).tracking(1).foregroundStyle(Theme.ink).textSelection(.enabled)
                    }
                    Spacer()
                    Button {
                        UIPasteboard.general.string = code
                        withAnimation { copied = true }
                        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { copied = false } }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").scaledFont(16, .semibold, cap: 1.35)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 44, height: 44).background(Theme.fill, in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(copied ? "Copied" : "Copy your code")
                    InviteShareLink {
                        Image(systemName: "square.and.arrow.up").scaledFont(16, .semibold, cap: 1.35)
                            .frame(width: 44, height: 44).background(Theme.fill, in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Share your invite")
                }
            }
            HStack(spacing: 10) {
                Button(action: onContacts) { pill("From contacts", "person.crop.circle.badge.plus") }.buttonStyle(.pressable)
                Button(action: onEnterCode) { pill("Enter a code", "number") }.buttonStyle(.pressable)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
    private func pill(_ t: String, _ icon: String) -> some View {
        Label(t, systemImage: icon).scaledFont(15, .semibold).foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct FaceButton: View {
    let icon: String, label: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).scaledFont(22, .medium, cap: 1.35)
                .foregroundStyle(Theme.primaryText)
                .frame(width: 60, height: 60)
                .background(Theme.primary.opacity(0.12), in: Circle())
            Text(label).font(Typo.caption).foregroundStyle(Theme.primaryText)
        }
    }
}

struct FriendsEmpty: View {
    let title: String, text: String
    var button: String? = nil
    var share: String? = nil
    var action: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FriendsCluster().frame(height: 96).padding(.bottom, 4)
            Text(title).font(Typo.display(30)).fixedSize(horizontal: false, vertical: true)
            Text(text).font(Typo.body).opacity(0.9)
            Group {
                if share != nil {
                    InviteShareLink { label("Send your invite") }.buttonStyle(.pressable)
                } else if let button {
                    Button(action: action) { label(button) }.buttonStyle(.pressable)
                }
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.deepGreen, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
    private func label(_ t: String) -> some View {
        Text(t).font(Typo.headline).foregroundStyle(Theme.deepGreen)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Three friends' spots floating together, each a category icon, bobbing gently out of step.
struct FriendsCluster: View {
    @State private var bob = false
    var body: some View {
        HStack(spacing: -14) {
            ForEach(Array(Experience.allCases.enumerated()), id: \.offset) { i, e in
                e.glyph(color: .white).frame(width: 26, height: 26)
                    .frame(width: 64, height: 64)
                    .background(Color(uiColor: UIColor(hex: e == .restaurant ? 0xC21E2B : e == .coffee ? 0x6B3F26 : 0x4FA857)), in: Circle())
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
                        Text("\(visit.friend.name) went to").font(Typo.secondary).foregroundStyle(.secondary)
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
                    .frame(width: 32, height: 32).background(Theme.primary, in: Circle())
            }
            Text(name).font(friend == nil ? Typo.headline : Typo.body).foregroundStyle(Theme.ink)
            Spacer()
            Text("\(count) \(count == 1 ? "spot" : "spots")").scaledFont(17, .semibold).monospacedDigit().foregroundStyle(Theme.ink)
            Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
        }
    }
}
