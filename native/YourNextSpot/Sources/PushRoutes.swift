import SwiftUI

// MARK: - Where a server push opens: likes, comments, crews, lists, the Sunday digest and "just joined"

@MainActor
enum PushRoutes {
    /// Handles the server's newer push kinds. Returns false for anything it doesn't know, so older handling carries on.
    static func open(kind: String?, info: [String: String], title: String) -> Bool {
        let router = AppRouter.shared
        switch kind {
        case "chili", "comment":
            guard let id = info["visitId"], !id.isEmpty else { router.tab = "friends"; return true }
            if kind == "comment" { Reactions.shared.expectComments(id) }
            // Someone you follow who isn't a friend: this phone doesn't keep their visits, so the push says whose it is.
            if Follows.on, let owner = info["ownerId"], !owner.isEmpty, owner != Session.shared.user?.id {
                router.tab = "friends"
                Task { await openFriendsVisit(id, owner: owner) }
            } else { Task { await openVisit(id) } }
            return true
        case "because", "visit":
            // A friend loved a spot they first saw on yours, or went somewhere you'd care about: their visit there.
            guard let id = info["visitId"], !id.isEmpty, let owner = info["userId"], !owner.isEmpty else { router.tab = "friends"; return true }
            router.tab = "friends"
            Task { await openFriendsVisit(id, owner: owner) }
            return true
        case "outing" where info["event"] == "added":
            // Somebody you tagged has rated it: your own visit, with what they added.
            guard let id = info["outingId"], !id.isEmpty else { return false }
            Task { await openShared(id) }
            return true
        case "chat":
            // Friends, then what they said.
            router.tab = "friends"
            guard let id = info["friendId"], !id.isEmpty else { return true }
            router.openChat = Store.shared.friends.first { $0.id == id } ?? Friend(id: id, name: Chats.crewId(id) == nil ? title : info["crewName"] ?? title)
            return true
        case "joined":
            guard let id = info["userId"], !id.isEmpty else { router.tab = "friends"; return true }
            router.tab = "friends"
            router.openJoined = JoinedRef(id: id, name: info["name"] ?? joinedName(title))
            return true
        case "friends" where info["event"] == "followRequest":
            router.tab = "friends"
            router.openRequests = true
            Task { await Follows.shared.loadRequests() }
            return true
        case "friends" where info["event"] == "followed" || info["event"] == "followYes":
            router.tab = "friends"
            if let id = info["userId"], !id.isEmpty { openPerson(id) }
            return true
        // They said yes, or came in on your link: their page, which is what the alert is about. One that asks whether they
        // were with you somewhere stays on Friends, where that question is.
        case "friends" where (info["event"] == "yes" || info["event"] == "added") && info["asks"] == nil:
            router.tab = "friends"
            if let id = info["userId"], !id.isEmpty { openPerson(id) } else { Task { await Store.shared.pullFriends() } }
            return true
        case "friends" where info["event"] == "request" || title.localizedCaseInsensitiveContains("wants to be friends"):
            router.tab = "friends"
            router.openRequests = true
            Task { await Store.shared.pullFriends() }
            return true
        case "digest":
            router.tab = "friends"
            return true
        case "crew":
            // Friends, where crews live, then the crew itself.
            router.tab = "friends"
            if let id = info["crewId"], !id.isEmpty {
                router.openCrew = CrewRef(id: id)
                Task { await Crews.shared.load() }
            }
            return true
        #if !APPCLIP
        case "tab":
            router.tab = "friends"
            Task { await TabStore.shared.load() }
            router.openTabWith = info["with"].flatMap { $0.isEmpty ? nil : "u:" + $0 }
            router.openTab = true
            return true
        #endif
        case "hottakes":
            // Your year is ready (or on its last day): Hot Takes itself.
            router.tab = "passport"
            router.openRecap = true
            return true
        case "newyear":
            // Where to on New Year's: the crew it names, or Home.
            if let id = info["crewId"], !id.isEmpty { return open(kind: "crew", info: info, title: title) }
            router.tab = "home"
            return true
        case "list":
            // A list you edit with friends ("Priya added Kiln"): the push names its server id, which this phone keeps
            // on each list. Not here yet (you've just been added): catch up first, then open it. Else Home.
            let store = Store.shared
            guard let id = info["listId"], !id.isEmpty else { router.tab = "home"; return true }
            if let l = store.list(serverId: id) ?? store.lists.first(where: { $0.id == id }) {
                router.openList = ListRef(id: l.id)
            } else {
                router.tab = "home"
                Task {
                    await store.refresh()
                    if let l = store.list(serverId: id) { router.openList = ListRef(id: l.id) }
                }
            }
            return true
        default:
            return false
        }
    }

    /// Somebody's page. The push says who by id: a friend this phone knows opens at once, anyone else once their name is here.
    private static func openPerson(_ id: String) {
        let router = AppRouter.shared, store = Store.shared
        if let f = store.friends.first(where: { $0.id == id }) { router.openPerson = f; Task { await store.pullFriends() }; return }
        Task {
            async let friends: Void = store.pullFriends()
            if Follows.on { _ = await FriendProfiles.shared.loadPage(Friend(id: id, name: "")) } else { await friends }
            if let p = store.friends.first(where: { $0.id == id }) ?? FriendProfiles.shared.pages[id]?.person { router.openPerson = p }
            else if Follows.on { router.openActivity = true }
            await friends
        }
    }

    /// "Sam just joined Chili" → "Sam".
    static func joinedName(_ title: String) -> String {
        let suffix = " just joined Chili"
        let t = title.hasSuffix(suffix) ? String(title.dropLast(suffix.count)) : ""
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// The visit a chili or comment is about: yours (its place page, then the visit) or a friend's (their take).
    static func openVisit(_ serverId: String) async {
        let store = Store.shared, router = AppRouter.shared
        if openOwn(serverId) || openFriends(serverId) { return }
        // Not on this phone yet: catch up, then try again.
        await store.pullFriends()
        if openFriends(serverId) { return }
        await store.refresh()
        if openOwn(serverId) { return }
        router.tab = "friends"
    }

    /// A friend's visit that may be older than the feed on this phone: asked for by itself when it isn't here.
    static func openFriendsVisit(_ id: String, owner: String) async {
        if openFriends(id) { return }
        struct R: Decodable {
            struct V: Decodable { let visitId: String; let place: PlaceDTO; let verdict: Int; let visitDate: Date?; let month: String?; let note: String?; let withYou: Bool?; let outingId: String?; let sealed: Bool? }
            let friend: Friend?; let person: Friend?; let visit: V
        }
        do {
            let friends = !Follows.on || Store.shared.friends.contains { $0.id == owner }
            let r: R = try await API.call("GET", "/\(friends ? "friends" : "people")/\(owner)/visits/\(id)")
            let v = r.visit
            guard let who = r.friend ?? r.person else { throw APIError.decoding }
            let day = v.visitDate ?? v.month.flatMap(VisitMonth.date) ?? .now
            AppRouter.shared.openFriendVisit = FriendVisit(id: v.visitId, friend: who, place: v.place.place, visitDate: day, createdAt: day,
                                                           rating: Rating(rawValue: v.verdict) ?? .solid, note: v.note ?? "", withYou: v.withYou, outingId: v.outingId, sealed: v.sealed, month: v.visitDate == nil ? v.month : nil)
        } catch let e as APIError where e.retryable {
            Store.shared.banner = e.localizedDescription
        } catch {
            Store.shared.banner = String(localized: "That visit isn't there any more.")
        }
    }

    /// Your own visit to somewhere you went together, as it is now. Not on this phone: what the server has of it.
    static func openShared(_ outing: String) async {
        let store = Store.shared
        async let now = OutingStore.shared.get(outing)
        if !store.visits.contains(where: { $0.outingId == outing }) { await store.refresh() }
        _ = await now
        if let v = store.visits.first(where: { $0.outingId == outing }) { openMine(v.id) } else { AppRouter.shared.openOuting = OutingRef(id: outing) }
    }

    private static func openOwn(_ serverId: String) -> Bool {
        guard let key = Reactions.shared.clientKey(forServerId: serverId) else { return false }
        return openMine(key)
    }

    /// "Your best of March was Saddle": that visit. "Time to pick your top five": the picking itself. Else Passport, and
    /// Hot Takes while they're up.
    static func openRecap(visit: String?, topFive: Bool) {
        if let visit, openMine(visit) { return }
        AppRouter.shared.tab = "passport"
        if topFive { AppRouter.shared.openTopFive = true } else { AppRouter.shared.openRecap = true }
    }

    /// Your own visit by this phone's id for it: its place's page, then the visit.
    @discardableResult
    static func openMine(_ key: String) -> Bool {
        guard let v = Store.shared.visits.first(where: { $0.id == key }) else { return false }
        guard Trips.shared.showPlace?.id == v.place.id else {
            AppRouter.shared.ownVisitToOpen = key
            Trips.shared.showPlace = v.place
            return
        }
        // That spot's page is already up, and a page only looks for its visit as it opens: nothing happened, and the visit
        // came up by itself some other time. So it closes and opens again, on the visit.
        Trips.shared.showPlace = nil
        NextSheet.once {
            AppRouter.shared.ownVisitToOpen = key
            Trips.shared.showPlace = v.place
        }
    }

    private static func openFriends(_ serverId: String) -> Bool {
        guard let v = Store.shared.friendVisits.first(where: { $0.id == serverId }) else { return false }
        AppRouter.shared.tab = "friends"
        AppRouter.shared.openFriendVisit = v
        return true
    }
}

/// Someone from your contacts just joined: their face, and Add. Already friends opens their Passport instead.
struct JoinedSheet: View {
    let ref: JoinedRef
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var state: String?   // nil, "requested", "friends"
    @State private var sending = false

    private var person: Friend { Friend(id: ref.id, name: ref.name.isEmpty ? String(localized: "Someone you know") : ref.name) }
    /// Friends before this opened. Becoming friends here doesn't swap the card for a whole page under your thumb.
    @State private var already: Friend?
    init(ref: JoinedRef) {
        self.ref = ref
        _already = State(initialValue: Store.shared.friends.first { $0.id == ref.id })
    }

    var body: some View {
        if let f = already {
            NavigationStack {
                FriendProfileView(friend: f)
                    .appDestinations()
                    .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            }
            .presentationDetents([.large])
        } else {
            // One question: only as tall as that.
            SnugSheet { card }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }
            Avatar(friend: person, size: 84)
            VStack(alignment: .leading, spacing: 8) {
                Text("\(person.name) just joined Chili").typo(.title).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Follows.on ? "They're in your contacts. Follow them and see where they've been eating." : "They're in your contacts. Add them and see where they've been eating.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Group {
                switch state {
                case "requested":
                    VStack(alignment: .leading, spacing: 8) {
                        RequestedButton(friend: person) { withAnimation(Weight.fade) { state = nil } }
                        Text("They get your request and say yes.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                case "following":
                    settled(String(localized: "You follow them now."))
                case "friends":
                    settled(String(localized: "You're friends now."))
                default:
                    EmberButton(title: Follows.on ? String(localized: "Follow \(person.name)") : String(localized: "Add \(person.name)"), working: sending) { Task { await add() } }
                }
            }
            .transition(.opacity)
        }
        .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Weight.fade, value: state)
    }

    /// Done, and the way on: where they've been, which is why you said yes.
    private func settled(_ words: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(words, systemImage: "checkmark").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
            EmberButton(title: String(localized: "See \(person.name)'s spots")) {
                AppRouter.shared.tab = "friends"
                let them = person
                NextSheet.once { AppRouter.shared.openPerson = them }
                dismiss()
            }
        }
    }

    private func add() async {
        struct R: Decodable { let status: String }
        sending = true
        defer { sending = false }
        if AppConfig.demo { state = "requested"; return }
        if Follows.on {
            if let r = await Follows.shared.follow(person) { withAnimation(Weight.fade) { state = r.friends ? "friends" : r.youFollow == .following ? "following" : "requested" } }
            return
        }
        let id = ref.id
        await store.saving(String(localized: "Couldn't send the request.")) {
            let r: R = try await API.call("POST", "/friends/\(id)/request", body: [String: String]())
            withAnimation(Weight.fade) { state = r.status == "friends" ? "friends" : "requested" }
            if r.status != "friends" { Push.askForFriends() }
            await Store.shared.pullFriends()
        }
    }
}
