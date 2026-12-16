import SwiftUI

// MARK: - Friends' leaderboard: you and your friends this month, this year or all time, by new spots, cities or
// guide places. Counts only, never which places. From GET /leaderboard; ranks come from the server (ties share one).

enum BoardPeriod: String, CaseIterable, Hashable {
    case month, year, all
    var title: String { self == .month ? String(localized: "This month") : self == .year ? String(localized: "This year") : String(localized: "All time") }
    var short: String { self == .month ? String(localized: "Month") : self == .year ? String(localized: "Year") : String(localized: "All time") }
}

enum BoardMetric: String, CaseIterable, Hashable {
    case newSpots, cities, guidePlaces
    var label: String { self == .newSpots ? String(localized: "New spots") : self == .cities ? String(localized: "Cities") : String(localized: "List spots") }
    func count(_ n: Int) -> String {
        switch self {
        case .newSpots: String(localized: "\(n) spots")
        case .cities: String(localized: "\(n) cities")
        case .guidePlaces: String(localized: "\(n) list spots")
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
        case (.guidePlaces, .all): return String(localized: "Spots off the best-of lists each of you has ticked off.")
        case (.guidePlaces, .month): return String(localized: "Spots off the best-of lists each of you ticked off this month.")
        case (.guidePlaces, .year): return String(localized: "Spots off the best-of lists each of you ticked off this year.")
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

        func count(_ m: BoardMetric) -> Int { m == .newSpots ? newSpots : m == .cities ? cities : guidePlaces }
        func place(_ m: BoardMetric) -> Int? { m == .newSpots ? rank.newSpots : m == .cities ? rank.cities : rank.guidePlaces }
    }
    let youShow: Bool
    let people: [Person]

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

    func reset() { boards = [:]; fetchedAt = [:]; failed = [] }

    func load(_ period: BoardPeriod, force: Bool = false) async {
        if AppConfig.demo { boards[period] = Self.demo(period); return }
        guard API.token != nil else { return }
        if !force, let t = fetchedAt[period], Date.now.timeIntervalSince(t) < 300 { return }
        let who = Store.shared.owner
        // Offline or the server busy: a Retry row once there's no board to show. Anything else stays hidden.
        let b: Leaderboard
        do {
            b = try await API.call("GET", "/leaderboard", query: ["period": period.rawValue, "tz": TimeZone.current.identifier])
        } catch {
            if Store.shared.owner == who, (error as? APIError)?.retryable == true { failed.insert(period) }
            return
        }
        guard Store.shared.owner == who else { return }
        failed.remove(period)
        boards[period] = b
        fetchedAt[period] = .now
    }

    /// Demo: you and the three sample friends, with a tie and someone not on the board yet.
    private static func demo(_ p: BoardPeriod) -> Leaderboard {
        let counts: [(Friend, Bool, [Int])] = [
            (Friend(id: "me", name: "You"), true, p == .month ? [4, 1, 2] : p == .year ? [38, 4, 9] : [61, 6, 14]),
            (Friend(id: "f-priya", name: "Priya"), false, p == .month ? [4, 2, 1] : p == .year ? [44, 3, 12] : [70, 5, 15]),
            (Friend(id: "f-arjun", name: "Arjun"), false, p == .month ? [2, 1, 0] : p == .year ? [21, 4, 3] : [52, 7, 6]),
            (Friend(id: "f-mei", name: "Mei"), false, p == .month ? [1, 1, 3] : p == .year ? [17, 2, 9] : [29, 3, 11]),
        ]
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

/// The board on Friends: a title that follows the period, New spots / Cities / Guide places, Month / Year / All time,
/// then one row each. Hidden until there are at least two of you on it.
struct FriendsLeaderboard: View {
    @EnvironmentObject var session: Session
    @ObservedObject private var boards = Leaderboards.shared
    @AppStorage("leaderboard.period") private var periodRaw = BoardPeriod.month.rawValue
    @AppStorage("leaderboard.metric") private var metricRaw = BoardMetric.newSpots.rawValue
    @State private var metricTaps = 0

    private var period: Binding<BoardPeriod> {
        Binding(get: { BoardPeriod(rawValue: periodRaw) ?? .month }, set: { periodRaw = $0.rawValue })
    }
    private var metric: BoardMetric { BoardMetric(rawValue: metricRaw) ?? .newSpots }

    var body: some View {
        let p = period.wrappedValue
        // While another period loads, the last one stays up, faded, so the switch doesn't vanish under your thumb.
        let board = boards.boards[p] ?? boards.boards.values.first
        // A stack, not a Group: an empty Group has nothing for the loading task to hang on, so the board never loaded.
        VStack(spacing: 0) {
            if let board, board.people.count >= 2 {
                content(board, loading: boards.boards[p] == nil)
            } else if board == nil, boards.failed.contains(p) {
                LoadFailedRow(title: String(localized: "Couldn't load the leaderboard.")) { await boards.load(p, force: true) }
            }
        }
        .task(id: periodRaw) { await boards.load(p) }
    }

    private func content(_ board: Leaderboard, loading: Bool) -> some View {
        let p = period.wrappedValue
        let rows = board.sorted(by: metric)
        // Settings answers first, so the caption goes the moment you flip the switch.
        let youShow = session.user?.leaderboards ?? board.youShow
        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center) {
                    EmberTitle(title: p.title)
                    Spacer(minLength: 8)
                    periodSwitch
                }
                VStack(alignment: .leading, spacing: 10) {
                    EmberTitle(title: p.title)
                    periodSwitch
                }
            }
            .animation(.easeOut(duration: 0.2), value: periodRaw)
            metricTabs
            EmberRowGroup {
                ForEach(rows) { r in row(r) }
            }
            .id("\(periodRaw)-\(metricRaw)")
            .transition(.opacity)
            .opacity(loading ? 0.45 : 1)
            Text(metric.explain(p)).font(.system(.footnote)).foregroundStyle(Ember.ink3)
                .fixedSize(horizontal: false, vertical: true)
            if !youShow {
                Text("Friends don't see you on this. Turn it on in Settings, Privacy.")
                    .font(.system(.footnote)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: "\(periodRaw)-\(metricRaw)-\(youShow)-\(loading)")
    }

    private var periodSwitch: some View {
        Segment(options: BoardPeriod.allCases.map { ($0, $0.short) }, selection: period)
    }

    /// The three metrics as mode capsules: the chosen one solid ink, the others a breath of ink.
    private var metricTabs: some View {
        let tabs = ForEach(BoardMetric.allCases, id: \.self) { m in
            Button {
                metricTaps += 1
                withAnimation(.easeOut(duration: 0.25)) { metricRaw = m.rawValue }
            } label: {
                Text(m.label).font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(metric == m ? Ember.selectedText : Ember.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background {
                        if metric == m { Capsule().fill(Ember.selectedFill) } else { Capsule().fill(Ember.ink.opacity(0.06)) }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(metric == m ? .isSelected : [])
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { tabs.lineLimit(1) }
            VStack(spacing: 8) { tabs }
        }
        .sensoryFeedback(.selection, trigger: metricTaps)
    }

    @ViewBuilder private func row(_ r: Leaderboard.Person) -> some View {
        let place = r.place(metric)
        let first = r.friend.name.split(separator: " ").first.map(String.init) ?? r.friend.name
        let label = HStack(spacing: 12) {
            Text(place.map(String.init) ?? "–").font(.system(.body, weight: .semibold)).monospacedDigit()
                .foregroundStyle(r.me ? Ember.ink : Ember.ink2)
                .frame(minWidth: 24, alignment: .leading)
            Group {
                if r.me { MyFace(size: 36) } else { Avatar(friend: r.friend, size: 36) }
            }
            .accessibilityHidden(true)
            Text(r.me ? String(localized: "You") : r.friend.name).font(.system(.body, weight: r.me ? .semibold : .regular))
                .foregroundStyle(Ember.ink).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(metric.count(r.count(metric))).font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                .foregroundStyle(Ember.ink).lineLimit(1).fixedSize()
            EmberChevron()
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .background {
            if r.me {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ember.ember.opacity(0.12))
                    .padding(.horizontal, -10)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place.map { String(localized: "Number \($0)") } ?? String(localized: "Not on the board yet")), \(r.me ? String(localized: "You") : r.friend.name), \(metric.count(r.count(metric)))")
        if r.me {
            Button { AppRouter.shared.tab = "passport" } label: { label }
                .buttonStyle(.row)
                .accessibilityHint("Opens your Passport")
        } else {
            ZoomLink(value: Route.friend(r.friend)) { label }
                .buttonStyle(.row)
                .accessibilityHint("Opens \(first)'s Passport")
        }
    }
}
