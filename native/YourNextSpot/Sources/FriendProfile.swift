import SwiftUI
import MapKit

// MARK: - A friend's profile: who they are as an eater, their numbers, their cities, favourites and recent spots.
// From GET /friends/:id/profile. Until that answers (or if it can't), we build what we can from the feed on this phone.

struct FriendProfile: Decodable {
    struct Stats: Decodable { let spots: Int; let visits: Int; let cities: Int; let thisMonthSpots: Int; let since: Date? }
    struct CityRow: Decodable, Hashable { let name: String; let country: String?; let spots: Int }
    struct TypeInfo: Decodable {
        let key: String; let name: String; let card: ArchetypeStore.Archetype.Card?
        /// Their top creds (title, fact, quip), strongest first. Older servers don't send them; a bad one never sinks the type.
        var creds: [Cred]? = nil
        init(key: String, name: String, card: ArchetypeStore.Archetype.Card?, creds: [Cred]? = nil) {
            self.key = key; self.name = name; self.card = card; self.creds = creds
        }
        private enum K: String, CodingKey { case key, name, card, creds }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            key = try c.decode(String.self, forKey: .key)
            name = loc(try c.decode(String.self, forKey: .name))
            card = try c.decodeIfPresent(ArchetypeStore.Archetype.Card.self, forKey: .card)
            creds = ((try? c.decodeIfPresent([Cred].self, forKey: .creds)) ?? nil)?.map(\.spoken)
        }
    }
    struct Item: Decodable {
        let visitId: String
        let place: PlaceDTO
        let verdict: Int
        let note: String?
        let visitDate: Date?
        let createdAt: Date?
        /// In place of both dates for anyone who isn't a friend.
        let month: String?
        /// You were there and haven't rated it: not shown until you have.
        let sealed: Bool?
    }
    let friend: Friend
    let sharing: Bool
    let stats: Stats?
    let cities: [CityRow]?
    let type: TypeInfo?
    let favourites: [PlaceDTO]?
    let visits: [Item]?
    /// Places you've both logged: both-loved first, then most recent.
    struct Both: Decodable {
        let place: PlaceDTO
        let mine: Int?
        let theirs: Int?
        let myVisits: Int?
        let theirVisits: Int?
        let lastAt: Date?
    }
    let bothBeenCount: Int?
    let bothBeen: [Both]?
    /// How alike your verdicts are on places you've both been. agreement is nil under three shared places.
    struct Taste: Decodable {
        let shared: Int
        let agreement: Int?
        let bothLoved: [TasteTwin.Spot]
        let splits: [TasteTwin.Split]
        init(shared: Int, agreement: Int?, bothLoved: [TasteTwin.Spot], splits: [TasteTwin.Split]) {
            self.shared = shared; self.agreement = agreement; self.bothLoved = bothLoved; self.splits = splits
        }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            shared = (try? c.decode(Int.self, forKey: .shared)) ?? 0
            agreement = (try? c.decodeIfPresent(Int.self, forKey: .agreement)) ?? nil
            bothLoved = (try? c.decode(Lossy<TasteTwin.Spot>.self, forKey: .bothLoved))?.items ?? []
            splits = (try? c.decode(Lossy<TasteTwin.Split>.self, forKey: .splits))?.items ?? []
        }
        enum K: String, CodingKey { case shared, agreement, bothLoved, splits }
    }
    let taste: Taste?
    /// Public: you can open their friends list. Private: only how many they have. nil from an older server.
    let publicProfile: Bool?
    let friendCount: Int?

    enum CodingKeys: String, CodingKey {
        case friend, person, sharing, stats, cities, type, favourites, visits, bothBeenCount, bothBeen, taste, publicProfile, friendCount
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        friend = try c.decodeIfPresent(Friend.self, forKey: .friend) ?? c.decode(Friend.self, forKey: .person)   // /people/:id says person
        sharing = try c.decode(Bool.self, forKey: .sharing)
        stats = try c.decodeIfPresent(Stats.self, forKey: .stats)
        cities = try c.decodeIfPresent([CityRow].self, forKey: .cities)
        type = try c.decodeIfPresent(TypeInfo.self, forKey: .type)
        favourites = try c.decodeIfPresent([PlaceDTO].self, forKey: .favourites)
        visits = try c.decodeIfPresent([Item].self, forKey: .visits)
        bothBeenCount = try c.decodeIfPresent(Int.self, forKey: .bothBeenCount)
        bothBeen = try c.decodeIfPresent([Both].self, forKey: .bothBeen)
        // Never lets the rest of the profile fail.
        taste = (try? c.decodeIfPresent(Taste.self, forKey: .taste)) ?? nil
        publicProfile = (try? c.decodeIfPresent(Bool.self, forKey: .publicProfile)) ?? nil
        friendCount = (try? c.decodeIfPresent(Int.self, forKey: .friendCount)) ?? nil
    }

    /// The visits as the app's own type.
    func friendVisits() -> [FriendVisit] {
        (visits ?? []).map {
            let day = $0.visitDate ?? $0.month.flatMap(VisitMonth.date) ?? .now
            return FriendVisit(id: $0.visitId, friend: friend, place: $0.place.place, visitDate: day, createdAt: $0.createdAt ?? day,
                               rating: Rating(rawValue: $0.verdict) ?? .solid, note: $0.note ?? "", month: $0.visitDate == nil ? $0.month : nil)
        }
    }
}

/// What a profile screen shows, from the server or, failing that, from the feed already on the phone.
struct FriendSummary {
    let friend: Friend
    let sharing: Bool
    let spots: Int, cities: Int, monthSpots: Int
    let since: Date?
    let cityRows: [FriendProfile.CityRow]
    let type: FriendProfile.TypeInfo?
    let favourites: [Place]
    let visits: [FriendVisit]
    let bothBeen: [FriendProfile.Both]
    let taste: FriendProfile.Taste?
    let publicProfile: Bool
    /// nil until the server has said (or from an older one): then nothing is shown.
    let friendCount: Int?
    /// True when this came from the feed on the phone, which only holds their latest few.
    let partial: Bool

    init(_ p: FriendProfile) {
        friend = p.friend; sharing = p.sharing
        spots = p.stats?.spots ?? 0; cities = p.stats?.cities ?? 0; monthSpots = p.stats?.thisMonthSpots ?? 0
        since = p.stats?.since
        cityRows = (p.cities ?? []).sorted { $0.spots > $1.spots }
        type = p.type
        favourites = (p.favourites ?? []).map(\.place)
        // Told only the month, the server's order is all there is to go by.
        let theirs = p.friendVisits()
        visits = theirs.contains { $0.month != nil } ? theirs : theirs.sorted { $0.visitDate > $1.visitDate }
        bothBeen = p.bothBeen ?? []
        taste = p.taste
        publicProfile = p.publicProfile ?? false; friendCount = p.friendCount
        partial = false
    }

    @MainActor
    init(local friend: Friend, store: Store) {
        self.friend = friend
        sharing = true
        let common = AppConfig.demo && friend.id == "f-priya" ? Self.demoCommon(store) : []
        var vs = store.friendVisits.filter { $0.friend.id == friend.id }
        // What she's been to with you is part of what she's been to.
        for (i, b) in common.enumerated() where !vs.contains(where: { $0.place.id == b.place.place.id }) {
            let day = Date.now.addingTimeInterval(-86400 * Double(5 + i * 4))
            vs.append(FriendVisit(id: "fv-both-\(i)", friend: friend, place: b.place.place, visitDate: day, createdAt: day, rating: Rating(rawValue: b.theirs ?? 4) ?? .goBack, note: ""))
        }
        vs.sort { $0.visitDate > $1.visitDate }
        visits = vs
        spots = Set(vs.map { Outlet.key($0.place) }).count
        let groups = Dictionary(grouping: vs.filter { $0.place.cityKey != "Elsewhere" }, by: \.place.cityKey)
        cityRows = groups.map { FriendProfile.CityRow(name: $0.key, country: $0.value.first?.place.country, spots: Set($0.value.map { Outlet.key($0.place) }).count) }
            .sorted { ($0.spots, $1.name) > ($1.spots, $0.name) }
        cities = cityRows.count
        monthSpots = Set(vs.filter { Calendar.current.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.map { Outlet.key($0.place) }).count
        since = vs.last?.visitDate
        type = AppConfig.demo ? Self.demoType[friend.id] : nil
        var seen = Set<String>()
        favourites = FriendVisit.stillLoved(vs).filter { $0.rating == .obsessed }.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
        bothBeen = common
        taste = AppConfig.demo ? (friend.id == "f-priya" ? Self.demoMatch(common) : Self.demoTaste[friend.id]) : nil
        // Demo: Priya's account is public, everyone else's private.
        publicProfile = AppConfig.demo && friend.id == "f-priya"
        friendCount = AppConfig.demo ? (friend.id == "f-priya" ? 6 : 14) : nil
        partial = true
    }
}

extension FriendSummary {
    /// Demo: Priya's type, with a cred to show under it.
    static let demoType: [String: FriendProfile.TypeInfo] = [
        "f-priya": .init(key: "cocktail", name: "The Cocktail Scout",
                         card: .init(name: "Negroni", background: "#150206", foreground: "#FFF0E8", label: "#F0A096",
                                     hero: AppConfig.apiBase.absoluteString + "/brand/cards/cocktail-hero@3x.jpg",
                                     heroLight: AppConfig.apiBase.absoluteString + "/brand/cards/cocktail-herolight@3x.jpg"),
                         creds: [Cred(key: "bars", level: 2, title: "Cocktail critic",
                                      fact: "6 bars off the best-of lists, 4 from Asia's 50 Best Bars 2026.",
                                      quip: "You've started judging garnishes.", count: 6)]),
    ]
    /// Demo: Arjun is one place short of a match.
    static let demoTaste: [String: FriendProfile.Taste] = [
        "f-arjun": .init(shared: 2, agreement: nil, bothLoved: [.init(name: "Dishoom Shoreditch", city: "London")], splits: []),
    ]
    /// Demo: the places you and Priya have both been, with what she thought and how often she went. Yours come from your own visits.
    @MainActor static func demoCommon(_ store: Store) -> [FriendProfile.Both] {
        let hers: [(String, Int, Int)] = [("cicheti", 5, 2), ("atlas-bar", 5, 1), ("kiln", 5, 1), ("jigger", 4, 1), ("atlas-coffee", 5, 7), ("bao", 5, 1), ("common-man", 5, 1), ("maxwell", 5, 1)]
        return hers.compactMap { id, verdict, times in
            let p = DemoSpots.place(id), mine = store.visits.filter { $0.place.id == p.id }.sorted { $0.visitDate > $1.visitDate }
            guard let last = mine.first else { return nil }
            return .init(place: PlaceDTO(p), mine: last.rating.rawValue, theirs: verdict, myVisits: mine.count, theirVisits: times, lastAt: last.visitDate)
        }
    }
    /// The server's own sum (tasteTwin.ts), for the demo.
    static func demoMatch(_ both: [FriendProfile.Both]) -> FriendProfile.Taste {
        let gaps = both.map { 1 - Double(abs(($0.mine ?? 0) - ($0.theirs ?? 0))) / 4 }
        return .init(shared: both.count, agreement: both.count < TasteMatch.threshold ? nil : Int((gaps.reduce(0, +) / Double(both.count) * 100).rounded()),
                     bothLoved: both.filter { $0.mine == 5 && $0.theirs == 5 }.prefix(3).map { .init(name: $0.place.name, city: $0.place.city) }, splits: [])
    }
}

@MainActor
final class FriendProfiles: ObservableObject {
    static let shared = FriendProfiles()
    @Published private(set) var loaded: [String: FriendSummary] = [:]
    private var fetchedAt: [String: Date] = [:]
    private var bothCounts: [String: Int] = [:]
    func bothCount(_ f: Friend) -> Int? { bothCounts[f.id] }

    func summary(_ f: Friend, store: Store) -> FriendSummary { loaded[f.id] ?? FriendSummary(local: f, store: store) }

    /// Sign-out: these were the last person's friends.
    func reset() { loaded = [:]; fetchedAt = [:]; pages = [:]; gone = [] }

    /// Anyone's page: who they are to you and their numbers, beside the summary above.
    @Published private(set) var pages: [String: PersonPage] = [:]
    /// The server says there's nobody there: deleted, or one of you blocked the other.
    @Published private(set) var gone: Set<String> = []
    func forget(_ id: String) { loaded[id] = nil; fetchedAt[id] = nil }

    /// The same for anyone, friend or not (GET /people/:id). Says whether it worked.
    func loadPage(_ f: Friend, learn: Bool = true) async -> Bool {
        guard API.token != nil else { return false }
        struct Whole: Decodable {
            let page: PersonPage, profile: FriendProfile?
            init(from d: Decoder) throws { page = try PersonPage(from: d); profile = try? FriendProfile(from: d) }
        }
        do {
            let who = Store.shared.owner
            let (status, data) = try await API.sendReading("GET", "/people/\(f.id)", query: ["tz": TimeZone.current.identifier])
            guard Store.shared.owner == who, API.token != nil else { return false }
            if status == 404 { gone.insert(f.id); return true }
            guard (200..<300).contains(status), let w = try? JSONDecoder.api.decode(Whole.self, from: data) else { return false }
            if learn { Follows.shared.learn(f.id, w.page.relation) }
            gone.remove(f.id)
            pages[f.id] = w.page
            if let p = w.profile, w.page.open { loaded[f.id] = FriendSummary(p); bothCounts[f.id] = p.bothBeenCount } else { loaded[f.id] = nil }
            fetchedAt[f.id] = .now
            return true
        } catch { return false }
    }

    /// How many of the two answers `meet` waits for are in.
    private var met: [String: Int] = [:]
    /// The server has just said you're friends: their latest spot and their page, asked for before anything on screen says so,
    /// so their row comes in whole. It never holds up the answer for longer than a moment.
    func meet(_ f: Friend) async {
        guard API.token != nil, !AppConfig.demo else { return }
        met[f.id] = 0
        Task {
            if Follows.on { _ = await loadPage(f, learn: false) } else { await load(f, force: true) }
            met[f.id, default: 0] += 1
            await TypeArt.warm(loaded[f.id]?.type?.card)
        }
        // Their number in the list, which is the board's to say.
        Task {
            await Leaderboards.shared.load(BoardPeriod(rawValue: UserDefaults.standard.string(forKey: "leaderboard.period") ?? "") ?? .month, force: true)
            met[f.id, default: 0] += 1
        }
        for _ in 0..<20 where met[f.id, default: 0] < 2 { try? await Task.sleep(for: .milliseconds(25)) }
    }

    /// Something about your friends changed on the server: whatever is on screen is asked for again, the rest when it's opened.
    @Published private(set) var news = 0
    func changed() { fetchedAt = [:]; news += 1 }

    func load(_ f: Friend, force: Bool = false) async {
        guard API.token != nil, !AppConfig.demo else { return }
        if !force, let t = fetchedAt[f.id], Date.now.timeIntervalSince(t) < 300 { return }
        // Their whole page in one go, so opening it from the list has everything on it from the first moment.
        if Follows.on { _ = await loadPage(f); return }
        do {
            let who = Store.shared.owner
            let p: FriendProfile = try await API.call("GET", "/friends/\(f.id)/profile", query: ["tz": TimeZone.current.identifier])
            guard Store.shared.owner == who, API.token != nil else { return }
            loaded[f.id] = FriendSummary(p)
            bothCounts[f.id] = p.bothBeenCount
            fetchedAt[f.id] = .now
        } catch {
            // Offline, not friends any more, or a server without profiles yet: the screen shows what the feed has.
        }
    }

    /// Everyone at once, for the league's all-time numbers.
    func loadAll(_ friends: [Friend], force: Bool = false) async {
        await withTaskGroup(of: Void.self) { g in
            for f in friends { g.addTask { await self.load(f, force: force) } }
        }
    }
}

struct FriendProfileView: View {
    let friend: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var profiles = FriendProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    /// Their big name has gone under the bar: the bar says it from there.
    @State private var pastName = false
    /// The type's art behind the name is dark or light: the words over it follow it.
    @State private var artDark: Bool?
    @Environment(\.colorScheme) private var scheme
    /// A city picked in the Cities row: Recent spots show only that city. nil is everywhere.
    @State private var city: String?
    private func inCity(_ p: Place) -> Bool { city.map { p.cityKey == $0 || p.city == $0 } ?? true }
    @State private var reporting = false
    @State private var blocking = false
    @State private var camera: MapCameraPosition?
    @EnvironmentObject var session: Session
    @ObservedObject private var follows = Follows.shared
    /// Their page couldn't be loaded, and nothing is known about them yet.
    @State private var failed = false
    /// The server has answered about them since this opened, or since you became friends.
    @State private var asked = false
    @State private var removing = false
    @ObservedObject private var yes = FriendYes.shared
    private var isFriend: Bool { store.friends.contains { $0.id == friend.id } }
    private var page: PersonPage? { Follows.on ? profiles.pages[friend.id] : nil }
    private var first: String { TasteMatch.first(friend.name) }
    #if DEBUG
    struct PreviewCard: Identifiable { let id = UUID(); let card: TasteShareCard }
    @State private var sharePreview: PreviewCard?
    #endif

    var body: some View {
        let s = profiles.summary(friend, store: store)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(s)
                if Follows.on {
                    person(s)
                } else if !store.friends.contains(where: { $0.id == friend.id }) && (!store.friends.isEmpty || store.friendsLoaded) {
                    if store.incoming.contains(where: { $0.id == friend.id }) {
                        asksYou
                        note(String(localized: "Say yes and you'll see each other's spots."))
                    } else if store.outgoing.contains(where: { $0.id == friend.id }) {
                        note(String(localized: "You've asked to be friends. Their spots show up here when they say yes."))
                        RequestedButton(friend: friend)
                    } else {
                        note(String(localized: "You're not friends, so their spots are hidden."))
                    }
                } else if !s.sharing {
                    note(String(localized: "Keeps their visits to themselves."))
                } else {
                    MessageButton(friend: friend)
                    spots(s)
                }
            }
            .animation(Weight.fade, value: isFriend)
            .animation(Weight.fade, value: page == nil)
            .padding(.horizontal, Theme.margin).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 48 } action: { _, past in withAnimation(Weight.fade) { pastName = past } }
        .navigationTitle(pastName ? friend.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(pastName ? .visible : .hidden, for: .navigationBar)
        .solidTopEdge(pastName)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if isFriend || page != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        MenuItems {
                            if let page, !isFriend {
                                if page.relation.youFollow == .following {
                                    Button(page.muted == true ? "Unmute" : "Mute", systemImage: page.muted == true ? "bell" : "bell.slash") {
                                        Task { await store.setMuted(friend, page.muted != true); await load() }
                                    }
                                }
                            } else { MuteButton(friend: friend) }
                            if Follows.on, follows.relation(friend.id)?.followsYou == .following {
                                Button("Remove follower", systemImage: "person.badge.minus") { removing = true }
                            }
                            Button("Report", systemImage: "flag") { reporting = true }
                            Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = true }.tint(.red)
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
                    .accessibilityLabel("More for \(friend.name)")
                    .confirmationDialog("What's wrong with \(friend.name)'s account?", isPresented: $reporting, titleVisibility: .visible) {
                        ForEach(ReportReason.all, id: \.1) { label, reason in
                            Button(label) { Task { await store.report(visit: nil, user: friend, reason: reason) } }
                        }
                    }
                    .confirmationDialog(isFriend ? "Block \(friend.name)? You'll stop being friends and won't see each other's visits." : "Block \(friend.name)? You won't see each other on Chili.", isPresented: $blocking, titleVisibility: .visible) {
                        Button("Block", role: .destructive) { Task { await store.block(friend); dismiss() } }
                    }
                    .confirmationDialog("Remove \(first) as a follower?", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { Task { await follows.remove(friend, account: page?.account); await load() } }
                    } message: { Text(isFriend ? "You'll stop being friends. They aren't told." : "They aren't told.") }
                }
            }
        }
        .task(id: profiles.news) { await load() }
        .pullToRefresh { await load(force: true) }
        #if DEBUG
        .sheet(item: $sharePreview) { c in
            TasteSharePreview(card: c.card) { present(c.card) }.environmentObject(store).environmentObject(session)
        }
        .task {
            // -tasteShare: the story card on screen, ready to screenshot or share.
            if Launch.once("-tasteShare"), let t = taste(profiles.summary(friend, store: store)), let card = shareCard(t) {
                try? await Task.sleep(for: .milliseconds(700))
                sharePreview = PreviewCard(card: card)
            }
        }
        #endif
    }

    private func load(force: Bool = false) async {
        guard Follows.on else { await profiles.load(friend, force: force); if !Task.isCancelled { asked = true }; return }
        failed = !(await profiles.loadPage(friend))
        if !Task.isCancelled { asked = true }
    }

    /// Their Passport, once there's something to show. Friends a moment ago, it's still on its way: "0 spots" would be wrong.
    @ViewBuilder private func spots(_ s: FriendSummary) -> some View {
        if !asked, !AppConfig.demo, profiles.loaded[friend.id] == nil, s.visits.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 48).transition(.opacity)
        } else {
            passport(s).transition(.opacity)
        }
    }

    // MARK: Following

    /// Everything under their name, for anyone at all: friend, follower, or somebody you've just found.
    @ViewBuilder private func person(_ s: FriendSummary) -> some View {
        if profiles.gone.contains(friend.id) {
            note(String(localized: "This person isn't on Chili any more."))
        } else if let p = page {
            let now = follows.relation(friend.id) ?? p.relation
            if p.account != nil, let a = p.followerCount, let b = p.followingCount {
                FollowNumbers(owner: friend, spots: p.open ? nil : p.spots, followers: a, following: b, open: p.listsOpen)
            }
            if now.followsYou == .requested { asksYou }
            HStack(spacing: 12) {
                if isFriend { MessageButton(friend: friend) }
                FollowButton(person: friend, chosen: p.account != nil, last: p.relation, height: 52, wide: true) { Task { await load() } }
            }
            if isFriend || p.open {
                if s.sharing { spots(s) } else { note(String(localized: "Keeps their visits to themselves.")) }
            } else {
                locked(p, now)
            }
        } else if isFriend {
            // Friends are kept on this phone, so there's something to show while it loads, or with no connection.
            HStack(spacing: 12) {
                MessageButton(friend: friend)
                FollowButton(person: friend, last: .friend, height: 52, wide: true) { Task { await load() } }
            }
            if s.sharing { spots(s) } else { note(String(localized: "Keeps their visits to themselves.")) }
        } else if failed {
            LoadFailedRow { await load() }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
        }
    }

    /// They want to follow you, or to be friends: the same cross and tick as in Requests, right where you decide who they are.
    private var asksYou: some View {
        let old = store.incoming.contains { $0.id == friend.id }
        return HStack(spacing: 12) {
            Text(old ? "\(first) wants to be friends" : "\(first) wants to follow you").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            AnswerButtons(name: friend.name, working: yes.steps[friend.id] == .sending || follows.sending.contains(friend.id)) { ok in
                Task {
                    if ok { asked = false }
                    if !old { await follows.answer(friend, yes: ok) }
                    else if ok { await store.acceptRequest(friend) }
                    else { withAnimation(Weight.fade) { store.dropRequest(friend); follows.drop(friend.id) } }
                    await load(force: true)
                }
            }
        }
        .transition(.opacity)
    }

    /// Nothing to see until they say yes: what's closed, and what opens it.
    private func locked(_ p: PersonPage, _ now: Relation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "lock.fill").scaledFont(22, .semibold, cap: 1.35).foregroundStyle(Ember.ink).padding(.bottom, 4)
            Text(p.account == nil ? "Only friends see their spots" : "This account is private").typo(.group).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(now.youFollow == .requested ? "You've asked. Their spots show up here when they say yes."
                 : p.account == nil ? "Add them. When they say yes, you see each other's spots." : "Follow them to see their spots and verdicts.")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }

    /// Why you match, then where they go. Somebody you're only looking at: where they go first, and the match once there is one.
    @ViewBuilder private func passport(_ s: FriendSummary) -> some View {
        let match = taste(s)
        if isFriend, let match { matchPart(match, s) }
        places(s)
        if !isFriend, let match, shareCard(match) != nil { matchPart(match, s) }
    }

    private func matchPart(_ t: FriendProfile.Taste, _ s: FriendSummary) -> some View {
        TasteMatchPart(friend: friend, taste: t, both: s.bothBeen, onShare: { shareMatch(t) }).padding(.top, 8)   // 24 and 8: a part of its own
    }

    /// Their numbers, their cities, the map and their latest, as one part.
    private func places(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Where \(first) goes").typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if s.visits.isEmpty {
                Text("Nothing logged yet.").font(.system(.body)).foregroundStyle(Ember.ink2)
            } else {
                stats(s)
                mapCard(s)
                if s.cityRows.count > 1 { citiesRow(s) }
                recent(s)
            }
        }
        .padding(.top, 8)
    }

    // MARK: Taste match

    private func taste(_ s: FriendSummary) -> FriendProfile.Taste? {
        #if DEBUG
        return TasteMatch.debugOverride(s.taste)
        #else
        return s.taste
        #endif
    }

    private func shareCard(_ t: FriendProfile.Taste) -> TasteShareCard? {
        guard let a = t.agreement, t.shared >= TasteMatch.threshold else { return nil }
        let me = session.user?.displayName.map(TasteMatch.first).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Me")
        let hue = session.user.map { Friend(id: $0.id, name: me, avatarVersion: nil).hue } ?? 0.3
        return TasteShareCard(me: me, meHue: hue, friend: friend, agreement: a, loved: t.bothLoved.prefix(3).map(\.name))
    }

    private func shareMatch(_ t: FriendProfile.Taste) {
        guard let card = shareCard(t) else { return }
        present(card)
    }

    private func present(_ card: TasteShareCard) {
        let v = TasteMatch.verdict(card.agreement)
        RichShare.present(image: TasteShareCard.image(card), url: nil,
                          text: String(localized: "\(TasteMatch.first(friend.name)) and I are a \(card.agreement)% taste match on Chili. \(v.name)."),
                          title: String(localized: "Our taste match"), counts: .taste)
    }

    /// Who they are: their face, their name, and their eating type with its own art behind it, as on your Passport.
    private func header(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Avatar(friend: friend, size: 88)
            VStack(alignment: .leading, spacing: 4) {
                FullName(friend.name, step: .large).foregroundStyle(Ember.ink)
                if let u = page?.person.username ?? friend.username { Text(verbatim: "@" + u).font(.system(.body)).foregroundStyle(Ember.ink2) }
            }
            if let t = s.type {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.name).typo(.group).foregroundStyle(Ember.ink)
                    Text("\(first)'s eating type").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let since = s.since, !s.partial { Text("On Chili since \(since.formatted(Self.monthYear))") }
                if let k = page?.followedBy, let line = Self.followedBy(k) { Text(line).fixedSize(horizontal: false, vertical: true) }
                if !Follows.on || page.map({ $0.account == nil }) == true, let n = s.friendCount, isFriend { friendsStat(n, open: s.publicProfile) }
            }
            .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .environment(\.colorScheme, s.type == nil ? scheme : artDark.map { $0 ? .dark : .light } ?? scheme)
        .background(alignment: .top) {
            if let t = s.type {
                // From behind the status bar, edge to edge: nothing cuts the art but the screen.
                TypeBackdrop(key: t.key, card: t.card, height: 460, artDark: $artDark)
                    .padding(.horizontal, -Theme.margin).offset(y: -130)
            }
        }
    }

    /// The server sends the first of the month to people who aren't friends, so it's read where the server is.
    private static var monthYear: Date.FormatStyle {
        var f = Date.FormatStyle.dateTime.month(.wide).year()
        f.timeZone = .gmt
        return f
    }

    /// "Followed by Priya and Arjun": people you follow who follow them.
    static func followedBy(_ k: PersonPage.Known) -> String? {
        let names = k.people.map { TasteMatch.first($0.name) }, more = k.count - names.count
        guard let a = names.first else { return nil }
        guard names.count > 1 else { return String(localized: "Followed by \(a)") }
        return more > 0 ? String(localized: "Followed by \(a), \(names[1]) and \(more) more") : String(localized: "Followed by \(a) and \(names[1])")
    }

    /// "12 friends": opens their list when their account is public. Private: the number, and a lock saying why not.
    @ViewBuilder private func friendsStat(_ n: Int, open: Bool) -> some View {
        let count = Text("\(n) friends").font(.system(.subheadline, weight: .semibold))
        if open {
            NavigationLink(value: Route.friendsOf(friend)) {
                HStack(spacing: 4) {
                    count.foregroundStyle(Ember.link)
                    Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35).foregroundStyle(Ember.link)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens their friends list")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                count.foregroundStyle(Ember.ink)
                Label("Private account", systemImage: "lock.fill").font(.system(.footnote)).foregroundStyle(Ember.ink2)
            }
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private func stats(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                stat(s.spots, countLabel(String(localized: "\(s.spots) spots")))
                Rectangle().fill(Ember.line).frame(width: 1, height: 40)
                stat(s.cities, countLabel(String(localized: "\(s.cities) cities"))).padding(.leading, 16)
                if s.monthSpots > 0 {
                    Rectangle().fill(Ember.line).frame(width: 1, height: 40)
                    stat(s.monthSpots, String(localized: "this month")).padding(.leading, 16)
                }
            }
            if s.partial { Text("From their latest visits").font(.footnote).foregroundStyle(Ember.ink2) }
        }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n.formatted()).typo(.title).foregroundStyle(Ember.ink)
            Text(label).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func pins(_ s: FriendSummary) -> [FriendVisit] {
        var seen = Set<String>()
        return s.visits.compactMap { seen.insert($0.place.id).inserted ? $0 : nil }
    }

    /// Framed on the picked city, or on their busiest city so one trip abroad doesn't zoom out to the planet.
    private func framing(_ s: FriendSummary) -> MapCameraPosition {
        let all = pins(s)
        let main = city.map { c in all.filter { inCity($0.place) } }.flatMap { $0.isEmpty ? nil : $0 }
            ?? Dictionary(grouping: all, by: \.place.cityKey).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.value ?? all
        let lats = main.map(\.place.lat), lngs = main.map(\.place.lng)
        let span = max(0.04, min(40, max((lats.max() ?? 0) - (lats.min() ?? 0), (lngs.max() ?? 0) - (lngs.min() ?? 0)) * 1.5))
        let centre = CLLocationCoordinate2D(latitude: ((lats.max() ?? 0) + (lats.min() ?? 0)) / 2, longitude: ((lngs.max() ?? 0) + (lngs.min() ?? 0)) / 2)
        return .region(MKCoordinateRegion(center: centre, span: .init(latitudeDelta: span, longitudeDelta: span)))
    }

    private func mapCard(_ s: FriendSummary) -> some View {
        let all = pins(s)
        return Map(position: Binding(get: { camera ?? framing(s) }, set: { camera = $0 })) {
            ForEach(all) { v in
                Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .bottom) {
                    StandingPin(face: .been(v.place.experience), size: 30).opacity(inCity(v.place) ? 1 : 0.3)
                }
                .annotationTitles(.hidden)
            }
        }
        .onChange(of: city) { _, c in
            // Their pins in that city, when we have them. Only their latest visits come with the profile, so a city
            // they logged a while ago may have none here: then fly to the city itself.
            if let c, !all.contains(where: { inCity($0.place) }) {
                let country = s.cityRows.first { $0.name == c }?.country ?? ""
                Task {
                    let r = MKLocalSearch.Request()
                    r.naturalLanguageQuery = country.isEmpty ? c : "\(c), \(Locale.current.localizedString(forRegionCode: country) ?? country)"
                    r.resultTypes = .address
                    guard let item = try? await MKLocalSearch(request: r).start().mapItems.first else { return }
                    withAnimation(.smooth(duration: 0.8)) {
                        camera = .region(MKCoordinateRegion(center: item.placemark.coordinate, span: .init(latitudeDelta: 0.25, longitudeDelta: 0.25)))
                    }
                }
            } else {
                withAnimation(.smooth(duration: 0.8)) { camera = framing(s) }
            }
        }
        .mapOnPage()
        .opensWhole(String(localized: "Where \(first) goes"), all.map { WholePin(place: $0.place, line: [$0.rating.word, $0.when].filter { !$0.isEmpty }.joined(separator: ", "), route: .friendVisit($0)) }, framing(s))
    }

    private func citiesRow(_ s: FriendSummary) -> some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(s.cityRows, id: \.self) { c in
                        let on = city == c.name
                        Button {
                            withAnimation(Weight.settle) { city = on ? nil : c.name; showAll = false }
                        } label: {
                            HStack(spacing: 4) {
                                Text(locCity(c.name)).font(.system(.subheadline, weight: .semibold))
                                Text(c.spots.formatted()).font(.system(.footnote, weight: .medium)).foregroundStyle(on ? Ember.selectedText.opacity(0.8) : Ember.ink2)
                            }
                            .foregroundStyle(on ? Ember.selectedText : Theme.ink)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(on ? Ember.selectedFill : Ember.wash, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityHint(on ? "Shows every city again" : "Shows only spots in \(locCity(c.name))")
                    }
                }
            }
            .scrollClipDisabled()
    }

    private func recent(_ s: FriendSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            // By the day they went, which is the day each row says.
            let visits = s.visits.filter { inCity($0.place) }.sorted { $0.visitDate > $1.visitDate }
            Text(city.map { String(localized: "Recent in \(locCity($0))") } ?? String(localized: "Recent spots")).typo(.group).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if visits.isEmpty {
                Text(city == nil ? "Nothing logged yet." : "Nothing in \(locCity(city ?? "")) yet.").font(Typo.secondary).foregroundStyle(Ember.ink2)
            } else {
                VStack(spacing: 0) {
                    let shown = showAll ? visits : Array(visits.prefix(8))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, v in
                        ZoomLink(value: Route.friendVisit(v)) { CompactVisitRow(visit: v) }.buttonStyle(.row)
                            .lineAbove(i > 0)
                            .swipeRow("profile-\(v.id)", [.iWantToGo(v, store: store)], enabled: !store.visited(v.place))
                    }
                }
                if visits.count > 8 && !showAll {
                    Button("Show all \(visits.count)") { withAnimation(Weight.settle) { showAll = true } }
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link).frame(minHeight: 44)
                }
            }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One friend visit as a single line: thumbnail, place, verdict and when. Tap for the place.
struct CompactVisitRow: View {
    let visit: FriendVisit
    private var shortWhen: String {
        if visit.month != nil { return visit.when }
        // The day they went, as the feed says it, never when they got round to logging it.
        let cal = Calendar.current, d = visit.visitDate
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
        return days < 2 ? MySpotsView.dayTitle(d) : days < 7 ? d.formatted(.dateTime.weekday(.abbreviated))
            : days < 300 ? d.formatted(.dateTime.day().month(.abbreviated)) : MySpotsView.shortDay(d)   // no year while it can't be mistaken
    }
    /// "Obsessed, with you", "Would go back, Singapore".
    private var line: String {
        if visit.withYou == true { return String(localized: "\(visit.rating.word), with you") }
        return [visit.rating.word, visit.place.city.ifEmpty(visit.place.area)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    var body: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: visit.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.place.name).font(Typo.headline).foregroundStyle(Theme.ink)
                HStack(spacing: 4) {
                    RatingMark(rating: visit.rating, size: 14)
                    Text(line).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .words()
            Text(shortWhen).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// A friend's visit in the feed: the spot with their face on its corner, its name, the verdict, then who and when.
struct FeedVisitRow: View {
    let visit: FriendVisit
    private var who: String {
        if visit.month != nil { return "\(TasteMatch.first(visit.friend.name)), \(visit.when)" }
        let cal = Calendar.current, d = visit.visitDate
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
        let day = days < 2 ? MySpotsView.dayTitle(d) : days < 7 ? d.formatted(.dateTime.weekday(.wide)) : MySpotsView.shortDay(d)
        return "\(TasteMatch.first(visit.friend.name)), \(day)"
    }
    var body: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: visit.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                .overlay(alignment: .bottomTrailing) {
                    Avatar(friend: visit.friend, size: 24).padding(2).background(Theme.ground, in: Circle()).offset(x: 6, y: 6)   // design-ok: a ring round a face
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.place.name).font(Typo.headline).foregroundStyle(Ember.ink)
                HStack(spacing: 4) {
                    RatingMark(rating: visit.rating, size: 15)
                    Text(visit.withYou == true ? String(localized: "\(visit.rating.word), with you") : visit.rating.word).font(.system(.subheadline)).foregroundStyle(Ember.ink)
                }
                Text(who).font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).words()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One place you've both been: whose verdict is which, each beside its mark, and how often when it's more than once.
struct BothBeenRow: View {
    let friend: Friend
    let both: FriendProfile.Both
    var body: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: both.place.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(both.place.name).font(Typo.headline).foregroundStyle(Theme.ink)
                verdict(String(localized: "You"), both.mine, both.myVisits)
                verdict(FirstName.of(friend.name), both.theirs, both.theirVisits)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .words()
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private func verdict(_ who: String, _ v: Int?, _ n: Int?) -> some View {
        if let v, let r = Rating(rawValue: v) {
            HStack(spacing: 8) {
                RatingMark(rating: r, size: 18)
                // The last verdict, then how often: "Obsessed ×8" would say it was that every time.
                Text(verbatim: "\(who): " + ((n ?? 0) > 1 ? String(localized: "\(r.word), \(n!) visits") : r.word)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
        }
    }
}

/// Every place you've both been, searchable.
struct BothBeenList: View {
    let friend: Friend
    let rows: [FriendProfile.Both]
    @State private var query = ""
    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? rows : rows.filter {
            $0.place.name.localizedCaseInsensitiveContains(q) || SpotNames.sounds($0.place.name, like: q) || ($0.place.area ?? "").localizedCaseInsensitiveContains(q)
                || ($0.place.city ?? "").localizedCaseInsensitiveContains(q) || ($0.place.cuisine ?? "").localizedCaseInsensitiveContains(q)
        }
        ScrollView {
            // Words or rows, never an empty card with the words under it, and always as wide as the phone.
            Group {
                if shown.isEmpty {
                    Text("No matches.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 32)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { i, b in
                            ZoomLink(value: Route.place(b.place.place)) { BothBeenRow(friend: friend, both: b) }.buttonStyle(.row)
                                .lineBelow(i < shown.count - 1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.margin).padding(.vertical, 12)
        }
        .background(Theme.ground)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search places")
        .navigationTitle("You've both been")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
    }
}
