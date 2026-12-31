import SwiftUI

// MARK: - A friend's friends, so you can ask them too (like Instagram)
//
// Only a friend with a public account shows the list (GET /friends/:id/friends); a private one shows the count and
// nothing more. Nobody's visits or Passport open from here until they've said yes: a row that isn't your friend only
// offers Add, Requested or Accept.

struct FriendOfFriend: Decodable, Identifiable {
    let id: String
    let name: String
    let avatarVersion: Int64?
    /// "none", "incoming" (they asked you), "requested" (you asked) or "friend".
    var status: String
    var username: String? = nil
    /// "public", "private", or nil when they haven't chosen. With `relation`, from a server that has following.
    var account: String? = nil
    var relation: Relation? = nil
    var person: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion, username: username) }
}

struct FriendsOfFriendView: View {
    let friend: Friend
    @EnvironmentObject var store: Store
    @State private var people: [FriendOfFriend]?
    @State private var hidden = false
    @State private var failed = false
    @State private var query = ""
    private var first: String { TasteMatch.first(friend.name) }

    private var shown: [FriendOfFriend] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let blocked = Set(store.blocked.map(\.id))
        return (people ?? []).filter { !blocked.contains($0.id) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if hidden {
                    line(String(localized: "\(first) has a private account, so their friends list stays closed."), icon: "lock.fill")
                } else if people == nil {
                    if failed {
                        LoadFailedRow { await load() }.padding(.top, 12)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
                    }
                } else if shown.isEmpty {
                    line(query.isEmpty ? String(localized: "No other friends yet.") : String(localized: "Nobody called that."))
                } else {
                    EmberRowGroup {
                        ForEach(shown) { p in
                            FriendOfFriendRow(person: p) { s in set(p.id, s) }
                        }
                    }
                    Text("You can see someone's Passport once you're friends.")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("\(first)'s friends")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .modifier(SearchWhenLong(on: (people?.count ?? 0) > 8, query: $query))
        .pullToRefresh { await load() }
        .task { if people == nil { await load() } }
    }

    private func line(_ text: String, icon: String? = nil) -> some View {
        Label { Text(text) } icon: { if let icon { Image(systemName: icon) } }
            .font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 24)
    }

    private func set(_ id: String, _ status: String) {
        guard let i = people?.firstIndex(where: { $0.id == id }) else { return }
        people?[i].status = status
    }

    private func load() async {
        struct R: Decodable { let hidden: Bool; let people: [FriendOfFriend] }
        if AppConfig.demo { people = Self.demo; return }
        do {
            let r: R = try await API.call("GET", "/friends/\(friend.id)/friends")
            hidden = r.hidden; people = r.people; failed = false
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }

    private static let demo: [FriendOfFriend] = [
        .init(id: "r-noor", name: "Noor Haddad", avatarVersion: nil, status: "none"),
        .init(id: "r-kai", name: "Kai Tan", avatarVersion: nil, status: "none"),
        .init(id: "r-sam", name: "Sam Okafor", avatarVersion: nil, status: "incoming"),
        .init(id: "r-lena", name: "Lena Fischer", avatarVersion: nil, status: "requested"),
        .init(id: "f-arjun", name: "Arjun", avatarVersion: nil, status: "friend"),
    ]
}

/// The search field only earns its place on a long list.
struct SearchWhenLong: ViewModifier {
    let on: Bool
    @Binding var query: String
    func body(content: Content) -> some View {
        if on { content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a friend") } else { content }
    }
}

/// Face, name, and the one thing you can do. Friends open their Passport; nobody else's row is tappable.
struct FriendOfFriendRow: View {
    let person: FriendOfFriend
    var onStatus: (String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @State private var working = false

    var body: some View {
        // This phone may know better than the list: they said yes while it was open.
        if let f = store.friends.first(where: { $0.id == person.id }) {
            NavigationLink(value: Route.friend(f)) {
                row {
                    HStack(spacing: 8) {
                        Label("Friends", systemImage: "checkmark").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                        EmberChevron()
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.row)
        } else {
            row { action }
        }
    }

    /// Side by side, or the button under the name once the text is very large.
    private func row<A: View>(@ViewBuilder _ trailing: () -> A) -> some View {
        let t = trailing()
        let name = HStack(spacing: 16) {
            Avatar(friend: person.person, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                if let u = person.username, !u.isEmpty {
                    Text(verbatim: "@" + u).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
        }
        return Group {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) { name; t }
            } else {
                HStack(spacing: 12) { name; t.fixedSize() }
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var action: some View {
        switch person.status {
        case "requested":
            RequestedButton(friend: person.person) { onStatus("none") }
        case "incoming":
            EmberButton(title: String(localized: "Accept"), height: 44, wide: false) { accept() }
                .disabled(working)
                .accessibilityLabel("Accept \(person.name)")
        case "friend", "friends":
            // Friends on the server, not on this phone yet: no Passport to open until it has caught up.
            Label("Friends", systemImage: "checkmark").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                .task { if !AppConfig.demo { await store.pullFriends() } }
        default:
            EmberButton(title: String(localized: "Add"), height: 44, wide: false) { add() }
                .disabled(working)
                .accessibilityLabel("Add \(person.name)")
        }
    }

    private func add() {
        guard !working else { return }
        if AppConfig.demo { onStatus("requested"); return }
        working = true
        Task {
            if let s = await store.requestFriend(person.id) { onStatus(s == "friends" ? "friend" : "requested") }
            working = false
        }
    }

    private func accept() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            // The request may have come in since this phone last looked.
            if !store.incoming.contains(where: { $0.id == person.id }) { await store.pullFriends() }
            if store.friends.contains(where: { $0.id == person.id }) { onStatus("friend"); return }
            if await store.acceptRequest(store.incoming.first { $0.id == person.id } ?? person.person) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onStatus("friend")
            } else if !store.incoming.contains(where: { $0.id == person.id }) {
                onStatus("none")   // they took it back: you can ask them instead
            }
        }
    }
}
