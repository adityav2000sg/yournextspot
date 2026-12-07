import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var path: [Route] = []
    @State private var showSearch = false
    @State private var showProfile = false
    @State private var enteringCode = false
    @State private var findingFriends = false
    @State private var code = ""
    @State private var reporting: FriendVisit?
    @State private var blocking: Friend?
    @State private var removing: Friend?

    private var inviteText: String {
        "I'm keeping score of every spot I eat and drink at on Chili. Add me: \(session.user?.inviteUrl ?? "")"
    }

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
                        PhoneFindCard().padding(.horizontal, 16)
                        ShowdownEntryCard().padding(.horizontal, 16)
                        if !store.incoming.isEmpty { requests.padding(.horizontal, 16) }
                        faces
                        if store.friends.isEmpty {
                            FriendsEmpty(title: "No friends yet. Fixable.", text: "Send your invite link. When they open it, you're friends and their spots show up here.",
                                         share: inviteText)
                                .padding(.horizontal, 16)
                        } else {
                            BothWantSection()
                            BothBeenSection().padding(.horizontal, 16)
                            feed.padding(.horizontal, 16)
                            league.padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .refreshable { await store.pullFriends(); await Social.shared.refresh() }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            .fullScreenCover(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $findingFriends, onDismiss: { Task { await store.pullFriends() } }) { FindFriendsView() }
            .alert("Add a friend by code", isPresented: $enteringCode) {
                TextField("MAYA42", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Add friend") { let c = code; code = ""; Task { store.banner = await store.acceptInvite(c) } }
                Button("Cancel", role: .cancel) { code = "" }
            } message: { Text("Their friend code is their name and a number, like MAYA42. It's on their profile in Chili.") }
            .confirmationDialog("What's wrong with this post?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                ForEach([("Inappropriate", "inappropriate"), ("Spam", "spam"), ("Harassment", "harassment"), ("Misleading", "misleading"), ("Something else", "other")], id: \.1) { label, reason in
                    Button(label) { if let r = reporting { Task { await store.report(visit: r, user: nil, reason: reason) } } }
                }
            }
            .confirmationDialog(blocking.map { "Block \($0.name)? You'll stop being friends and won't see each other's visits." } ?? "",
                                isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                Button("Block", role: .destructive) { if let b = blocking { Task { await store.block(b) } } }
            }
            .confirmationDialog(removing.map { "Remove \($0.name) as a friend? You'll stop seeing each other's spots." } ?? "",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let f = removing { Task { await store.removeFriend(f) } } }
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

    private var requests: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Want to be friends")
            ForEach(store.incoming) { f in
                CardBox {
                    HStack(spacing: 12) {
                        Avatar(friend: f, size: 36)
                        Text(f.name).font(Typo.headline)
                        Spacer()
                        Button("Accept") { Task { await store.acceptRequest(f) } }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(Theme.primary, in: Capsule())
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var faces: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(store.friends) { f in
                    VStack(spacing: 6) {
                        Avatar(friend: f, size: 60)
                        Text(f.name).font(Typo.caption).lineLimit(1)
                    }
                    .frame(width: 64)
                    .contextMenu {
                        Button("Remove friend", systemImage: "person.badge.minus") { removing = f }
                        Button("Report", systemImage: "flag") { Task { await store.report(visit: nil, user: f, reason: "other") } }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = f }
                    }
                }
                InviteShareLink { FaceButton(icon: "plus", label: "Invite") }
                Button { findingFriends = true } label: { FaceButton(icon: "person.crop.circle.badge.plus", label: "Contacts") }.buttonStyle(.plain)
                Button { enteringCode = true } label: { FaceButton(icon: "number", label: "Add code") }.buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private var feed: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Fresh from friends")
            if store.friendVisits.isEmpty {
                Text("Quiet in here. Your friends haven't logged anything yet.").font(Typo.secondary).foregroundStyle(.secondary)
            }
            ForEach(store.friendVisits) { fv in
                NavigationLink(value: Route.place(fv.place)) { FriendVisitCard(visit: fv) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Report post", systemImage: "flag") { reporting = fv }
                        Button("Block \(fv.friend.name)", systemImage: "hand.raised", role: .destructive) { blocking = fv.friend }
                    }
            }
        }
    }

    private var league: some View {
        let cal = Calendar.current
        let month = store.friendVisits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }
        // Spots, counted the same way everywhere: a place with several outlets is one.
        var rows = Dictionary(grouping: month, by: \.friend).map { (name: $0.key.name, friend: Optional($0.key), count: Set($0.value.map { Outlet.key($0.place) }).count) }
        rows.append((name: "You", friend: nil, count: Set(store.visits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.map { Outlet.key($0.place) }).count))
        // Most first; on a tie you're listed first, then by name, so the order never jumps about.
        rows.sort { a, b in a.count != b.count ? a.count > b.count : (a.friend == nil) != (b.friend == nil) ? a.friend == nil : a.name < b.name }
        let leader = rows.first
        let tied = rows.count > 1 && rows[1].count == leader?.count
        return VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "\(Date.now.formatted(.dateTime.month(.wide))) league")
            CardBox {
                VStack(spacing: 14) {
                    ForEach(Array(rows.prefix(6).enumerated()), id: \.offset) { i, r in
                        LeaderRow(rank: i + 1, name: r.name, count: r.count, friend: r.friend)
                    }
                }
            }
            Text(leader?.count == 0 ? "Nobody's logged a spot this month yet. First one takes the lead."
                 : tied ? "Most spots this month. It's neck and neck."
                 : leader?.friend == nil ? "Most spots this month. You're top. Keep it that way."
                 : "Most spots this month. \(leader?.name ?? "A friend") is running away with it.")
                .font(Typo.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }
}

struct FaceButton: View {
    let icon: String, label: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22, weight: .medium))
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
            Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.deepGreen)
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
            Text("\(rank)").font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary).frame(width: 18)
            if let friend { Avatar(friend: friend, size: 32) } else {
                Image(systemName: "person.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                    .frame(width: 32, height: 32).background(Theme.primary, in: Circle())
            }
            Text(name).font(friend == nil ? Typo.headline : Typo.body)
            Spacer()
            Text("\(count)").font(.system(size: 17, weight: .semibold).monospacedDigit())
        }
    }
}
