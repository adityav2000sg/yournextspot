import SwiftUI

// MARK: - Friends' leaderboard: you and your friends this month, this year or all time, by new spots or
// cities. Counts only, never which places. From GET /leaderboard; ranks come from the server (ties share one).

enum BoardPeriod: String, CaseIterable, Hashable {
    case month, year, all
    var title: String { self == .month ? String(localized: "This month") : self == .year ? String(localized: "This year") : String(localized: "All time") }
    /// On the tabs over the list.
    var short: String { self == .month ? String(localized: "Month") : self == .year ? String(localized: "Year") : String(localized: "All time") }
}

enum BoardMetric: String, CaseIterable, Hashable {
    case newSpots, cities
    var label: String { self == .newSpots ? String(localized: "New spots") : String(localized: "Cities") }
    func count(_ n: Int) -> String {
        switch self {
        case .newSpots: String(localized: "\(n) spots")
        case .cities: String(localized: "\(n) cities")
        }
    }
    /// What the number means, under the board.
    func explain(_ p: BoardPeriod) -> String {
        switch (self, p) {
        case (.newSpots, .all): return String(localized: "Every spot each of you has been to.")
        case (.newSpots, .month): return String(localized: "Spots each of you went to for the first time this month.")
        case (.newSpots, .year): return String(localized: "Spots each of you went to for the first time this year.")
        case (.cities, .all): return String(localized: "Every city each of you has logged a visit in.")
        case (.cities, .month): return String(localized: "Cities each of you logged a visit in this month.")
        case (.cities, .year): return String(localized: "Cities each of you logged a visit in this year.")
        }
    }
}

struct Leaderboard: Decodable {
    struct Ranks: Decodable {
        var newSpots: Int?, cities: Int?, guidePlaces: Int?, visits: Int?
        init(newSpots: Int?, cities: Int?, guidePlaces: Int?, visits: Int?) {
            self.newSpots = newSpots; self.cities = cities; self.guidePlaces = guidePlaces; self.visits = visits
        }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            newSpots = (try? c.decodeIfPresent(Int.self, forKey: .newSpots)) ?? nil
            cities = (try? c.decodeIfPresent(Int.self, forKey: .cities)) ?? nil
            guidePlaces = (try? c.decodeIfPresent(Int.self, forKey: .guidePlaces)) ?? nil
            visits = (try? c.decodeIfPresent(Int.self, forKey: .visits)) ?? nil
        }
        enum K: String, CodingKey { case newSpots, cities, guidePlaces, visits }
    }
    struct Person: Decodable, Identifiable {
        let friend: Friend
        let me: Bool
        let newSpots: Int, cities: Int, guidePlaces: Int, visits: Int
        let rank: Ranks
        var id: String { friend.id }
        init(friend: Friend, me: Bool, newSpots: Int, cities: Int, guidePlaces: Int, visits: Int, rank: Ranks) {
            self.friend = friend; self.me = me; self.newSpots = newSpots; self.cities = cities
            self.guidePlaces = guidePlaces; self.visits = visits; self.rank = rank
        }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            friend = try c.decode(Friend.self, forKey: .friend)
            me = (try? c.decode(Bool.self, forKey: .me)) ?? false
            newSpots = (try? c.decode(Int.self, forKey: .newSpots)) ?? 0
            cities = (try? c.decode(Int.self, forKey: .cities)) ?? 0
            guidePlaces = (try? c.decode(Int.self, forKey: .guidePlaces)) ?? 0
            visits = (try? c.decode(Int.self, forKey: .visits)) ?? 0
            rank = (try? c.decode(Ranks.self, forKey: .rank)) ?? Ranks(newSpots: nil, cities: nil, guidePlaces: nil, visits: nil)
        }
        enum K: String, CodingKey { case friend, me, newSpots, cities, guidePlaces, visits, rank }

        func count(_ m: BoardMetric) -> Int { m == .newSpots ? newSpots : cities }
        func place(_ m: BoardMetric) -> Int? { m == .newSpots ? rank.newSpots : rank.cities }
    }
    let youShow: Bool
    let people: [Person]

    /// Without someone you've blocked or removed: everyone below them moves up one, as the server will have it.
    func without(_ id: String) -> Leaderboard {
        guard let gone = people.first(where: { $0.id == id && !$0.me }) else { return self }
        func up(_ rank: Int?, past: Int?) -> Int? { rank.map { r in past.map { r > $0 ? r - 1 : r } ?? r } }
        return Leaderboard(youShow: youShow, people: people.filter { $0.id != id }.map { p in
            Person(friend: p.friend, me: p.me, newSpots: p.newSpots, cities: p.cities, guidePlaces: p.guidePlaces, visits: p.visits,
                   rank: Ranks(newSpots: up(p.rank.newSpots, past: gone.rank.newSpots), cities: up(p.rank.cities, past: gone.rank.cities),
                               guidePlaces: up(p.rank.guidePlaces, past: gone.rank.guidePlaces), visits: up(p.rank.visits, past: gone.rank.visits)))
        })
    }

    init(youShow: Bool, people: [Person]) { self.youShow = youShow; self.people = people }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        youShow = (try? c.decode(Bool.self, forKey: .youShow)) ?? true
        people = (try? c.decode(Lossy<Person>.self, forKey: .people))?.items ?? []
    }
    enum K: String, CodingKey { case youShow, people }

    /// By the metric's rank, nobody-yet last; on a tie you come first, then by name, so the order never jumps about.
    func sorted(by m: BoardMetric) -> [Person] {
        people.sorted { a, b in
            let x = a.place(m) ?? .max, y = b.place(m) ?? .max
            if x != y { return x < y }
            if a.me != b.me { return a.me }
            return a.friend.name.localizedCaseInsensitiveCompare(b.friend.name) == .orderedAscending
        }
    }
}

@MainActor
final class Leaderboards: ObservableObject {
    static let shared = Leaderboards()
    @Published private(set) var boards: [BoardPeriod: Leaderboard] = [:]
    /// Periods whose last load didn't come back (offline, server busy). A 404 from an older server stays quiet.
    @Published private(set) var failed: Set<BoardPeriod> = []
    private var fetchedAt: [BoardPeriod: Date] = [:]
    /// Who your friends were when each board was asked for: somebody new isn't on it yet, somebody who left still is.
    private var fetchedWith: [BoardPeriod: Set<String>] = [:]

    /// Goes up when someone's dropped: an answer asked for before that may still have them.
    private var drops = 0

    func reset() { boards = [:]; fetchedAt = [:]; fetchedWith = [:]; failed = [] }

    /// Blocked or removed: off every board now, not the next time it's fetched.
    func drop(_ id: String) {
        drops += 1
        boards = boards.mapValues { $0.without(id) }
    }

    func load(_ period: BoardPeriod, force: Bool = false) async {
        if AppConfig.demo { boards[period] = Self.demo(period); return }
        guard API.token != nil else { return }
        let friends = Set(Store.shared.friends.map(\.id))
        if !force, let t = fetchedAt[period], Date.now.timeIntervalSince(t) < 300, friends == fetchedWith[period] ?? [] { return }
        let who = Store.shared.owner, before = drops
        // Offline or the server busy: a Retry row once there's no board to show. Anything else stays hidden.
        let b: Leaderboard
        do {
            b = try await API.call("GET", "/leaderboard", query: ["period": period.rawValue, "tz": TimeZone.current.identifier])
        } catch {
            if Store.shared.owner == who, !Task.isCancelled, (error as? APIError)?.retryable == true { failed.insert(period) }
            return
        }
        guard Store.shared.owner == who else { return }
        if drops != before { return await load(period, force: true) }
        failed.remove(period)
        boards[period] = Store.shared.hiddenPeople.reduce(b) { $0.without($1) }
        fetchedAt[period] = .now
        fetchedWith[period] = friends
    }

    /// Demo: you and the three sample friends, with a tie and someone not on the board yet.
    private static func demo(_ p: BoardPeriod) -> Leaderboard {
        // Yours are the ones Home and Passport count, so no two demo screens disagree. Priya is level with you this month.
        let store = Store.shared
        let mine = p == .month ? store.newThisMonth : p == .year ? store.newSpots(in: Facts.thisYear).count : Facts.spots(store.visits).count
        var counts: [(Friend, Bool, [Int])] = [
            (Friend(id: "me", name: "You"), true, [mine, p == .month ? 1 : store.cityCount, p == .month ? 2 : 4]),
            (Friend(id: "f-priya", name: "Priya"), false, p == .month ? [mine, 2, 1] : p == .year ? [44, 3, 12] : [70, 5, 15]),
            (Friend(id: "f-arjun", name: "Arjun"), false, p == .month ? [2, 1, 0] : p == .year ? [21, 4, 3] : [52, 7, 6]),
            (Friend(id: "f-mei", name: "Mei"), false, p == .month ? [1, 1, 3] : p == .year ? [17, 2, 9] : [29, 3, 11]),
        ]
        #if DEBUG
        // -boardEmpty: the first of January, when nobody has been anywhere yet.
        if Launch.has("-boardEmpty"), p != .all { counts = counts.map { ($0.0, $0.1, [0, 0, 0]) } }
        #endif
        func ranks(_ i: Int) -> [String: Int] {
            let sorted = counts.filter { $0.2[i] > 0 }.sorted { $0.2[i] > $1.2[i] }
            var out: [String: Int] = [:]
            for (n, row) in sorted.enumerated() {
                out[row.0.id] = n > 0 && sorted[n - 1].2[i] == row.2[i] ? out[sorted[n - 1].0.id] : n + 1
            }
            return out
        }
        let r = (0..<3).map(ranks)
        return Leaderboard(youShow: true, people: counts.map { f, me, c in
            Leaderboard.Person(friend: f, me: me, newSpots: c[0], cities: c[1], guidePlaces: c[2], visits: c[0] + 2,
                               rank: .init(newSpots: r[0][f.id], cities: r[1][f.id], guidePlaces: r[2][f.id], visits: nil))
        })
    }
}

/// Friends, as one list: you and everyone you know, ranked, each of you once, with what you did last. Which period is on the
/// line of tabs, and what's counted is in one menu beside it. Someone who isn't on the board comes after it, with no number.
struct FriendsRanking<Actions: View>: View {
    @Binding var blocking: Friend?
    @Binding var removing: Friend?
    @Binding var reporting: Friend?
    @ViewBuilder var actions: (Friend) -> Actions
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ObservedObject private var profiles = FriendProfiles.shared
    @ObservedObject private var boards = Leaderboards.shared
    @AppStorage("leaderboard.period") private var periodRaw = BoardPeriod.month.rawValue
    @AppStorage("leaderboard.metric") private var metricRaw = BoardMetric.newSpots.rawValue
    /// The page stays a page: past this many, See all has the rest.
    private static var most: Int { 10 }

    private var period: Binding<BoardPeriod> {
        Binding(get: { BoardPeriod(rawValue: periodRaw) ?? .month }, set: { periodRaw = $0.rawValue })
    }
    private var metric: BoardMetric { BoardMetric(rawValue: metricRaw) ?? .newSpots }

    private struct Row: Identifiable {
        let friend: Friend, me: Bool, rank: Int?, count: Int?
        var line: String
        var id: String { me ? "me" : friend.id }
    }

    private func rows(_ board: Leaderboard?) -> [Row] {
        let known = FriendListRow.rows(store: store, profiles: profiles)
        let lines = Dictionary(known.map { ($0.friend.id, FriendListRow.line($0)) }, uniquingKeysWith: { a, _ in a })
        let mine = Friend(id: session.user?.id ?? "me", name: session.user?.displayName ?? String(localized: "You"), avatarVersion: session.user?.avatarVersion)
        let last = store.visits.max { $0.visitDate < $1.visitDate }
        let myLine = last.map { String(localized: "\($0.place.name), \(FriendListRow.ago($0.visitDate))") } ?? String(localized: "Nothing logged yet")
        // Somebody who stopped being your friend goes at once, not when the board is next fetched.
        let friends = Set(store.friends.map(\.id))
        var out = (board?.sorted(by: metric) ?? []).filter { $0.me || !store.friendsLoaded || friends.contains($0.friend.id) }.map { p in
            Row(friend: p.friend, me: p.me, rank: p.place(metric), count: p.count(metric), line: p.me ? myLine : lines[p.friend.id].flatMap { $0 == String(localized: "Nothing logged yet") && p.count(metric) > 0 ? "" : $0 } ?? "")
        }
        // The board only has people who show on it. Friends who don't are still your friends.
        let there = Set(out.map(\.friend.id))
        if !out.contains(where: \.me) { out.insert(Row(friend: mine, me: true, rank: nil, count: nil, line: myLine), at: 0) }
        out += known.filter { !there.contains($0.friend.id) }.map { r in
            Row(friend: r.friend, me: false, rank: nil,
                count: period.wrappedValue == .all && metric == .newSpots && r.summary.sharing ? r.summary.spots : nil, line: FriendListRow.line(r))
        }
        return out
    }

    /// Your own visits say a number is on its way, so its room is there before the board is and nobody's face jumps sideways.
    private func numberComing(_ p: BoardPeriod) -> Bool {
        store.visits.contains { p == .all || Calendar.current.isDate($0.visitDate, equalTo: .now, toGranularity: p == .month ? .month : .year) }
    }

    var body: some View {
        let p = period.wrappedValue
        // While another period loads, the last one stays up, faded, so the switch doesn't vanish under your thumb.
        let board = boards.boards[p] ?? boards.boards.values.first
        // Nobody has a number yet, on the first of the month say: no column for it, and a line that says why.
        let all = rows(board), ranked = all.contains { $0.rank != nil } || (board == nil && !boards.failed.contains(p) && numberComing(p)), loading = board != nil && boards.boards[p] == nil
        VStack(alignment: .leading, spacing: 0) {
            LineTabs(options: BoardPeriod.allCases.map { ($0, $0.short) }, selection: period) { measure }
            if let nobody, board != nil, !loading, !ranked {
                Text(nobody).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
            VStack(spacing: 0) {
                ForEach(all.prefix(Self.most)) { r in
                    row(r, ranked: ranked).lineBelow()
                }
            }
            .opacity(loading ? 0.45 : 1)
            if all.count > Self.most {
                NavigationLink(value: AllFriendsPage()) { PlainRowLabel(title: String(localized: "See all \(store.friends.count) friends")) }.buttonStyle(.row)
                Hairline()
            }
            if board == nil, boards.failed.contains(p) {
                LoadFailedRow(title: String(localized: "Couldn't load the leaderboard.")) { await boards.load(p, force: true) }.padding(.top, 12)
            }
            // Settings answers first, so this goes the moment you flip the switch.
            if board != nil, !(session.user?.leaderboards ?? board?.youShow ?? true) {
                Text("Friends don't see you on this. Turn it on in Settings, Privacy.")
                    .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
        }
        .animation(Weight.fade, value: "\(periodRaw)-\(metricRaw)-\(loading)")
        .task(id: periodRaw + store.friends.map(\.id).sorted().joined()) { await boards.load(p) }
    }

    private var nobody: String? {
        switch period.wrappedValue {
        case .month: String(localized: "Nobody is ranked yet this month. Log somewhere new and you're first.")
        case .year: String(localized: "Nobody is ranked yet this year. Log somewhere new and you're first.")
        case .all: nil
        }
    }

    /// What the numbers count. The menu says it in full.
    private var measure: some View {
        Menu {
            MenuItems {
                Section(metric.explain(period.wrappedValue)) {
                    Picker("Count", selection: $metricRaw) { ForEach(BoardMetric.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) } }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(metric.label).font(.system(.body, weight: .semibold)).lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").scaledFont(13, .bold, cap: 1.35)
            }
            .foregroundStyle(Ember.link).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Count").accessibilityValue(metric.label)
    }

    /// VoiceOver says when someone has no number yet, once there's a board to be on.
    private func place(_ r: Row) -> String? {
        r.rank.map { String(localized: "Number \($0)") } ?? (boards.boards.isEmpty ? nil : String(localized: "Not on the board yet"))
    }

    @ViewBuilder private func row(_ r: Row, ranked: Bool) -> some View {
        let label = FriendRankRow(rank: r.rank, ranked: ranked, count: ranked ? r.count : nil, name: r.me ? String(localized: "You") : r.friend.name, line: r.line, top: r.me || r.rank == 1) {
            if r.me { MyFace(size: 48) } else { Avatar(friend: r.friend, size: 48) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([ranked ? place(r) : nil, r.me ? String(localized: "You") : r.friend.name, (ranked ? r.count : nil).map(metric.count), r.line].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        if r.me {
            Button { AppRouter.shared.tab = "passport" } label: { label }.buttonStyle(.row).accessibilityHint("Opens your Passport")
        } else {
            ZoomLink(value: Route.friend(r.friend)) { label }.buttonStyle(.row)
                .accessibilityHint("Opens \(TasteMatch.first(r.friend.name))'s Passport")
                .contextMenu { MenuItems { actions(r.friend) } }
                .friendActionDialogs(on: r.friend, blocking: $blocking, removing: $removing, reporting: $reporting)
        }
    }
}

/// Rank, face, name with what they did last, and the count. The ranks share a left edge and the counts a right one, in
/// figures all the same width, whatever the row says.
struct FriendRankRow<Face: View>: View {
    let rank: Int?
    /// Somebody on the list has a place. Without one there's no column for it; with one, whoever hasn't shows a dash.
    var ranked = true
    let count: Int?
    let name: String, line: String
    var top = false
    @ViewBuilder var face: Face
    @ScaledMetric(relativeTo: .body) private var rankWidth: CGFloat = 27

    var body: some View {
        HStack(spacing: 12) {
            if ranked {
                Text(rank.map(String.init) ?? "–").typo(.group).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(top && rank != nil ? Ember.ink : Ember.ink2)
                    .frame(minWidth: rankWidth, alignment: .leading)
            }
            face.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if !line.isEmpty { Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).words()
            if let count {
                Text("\(count)").typo(.section).monospacedDigit().foregroundStyle(Ember.ink).lineLimit(1).fixedSize()
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 76)
        .contentShape(Rectangle())
    }
}
