import Foundation

// The rules behind your ranking, with no app in them so they can be checked on their own.
//
// 1. The verdict comes first: everything you're Obsessed with sits above everything Solid.
// 2. Inside a verdict, spots are placed by asking which one wins, only against spots in the same country.
// 3. Countries meet once a year, in the November top five (FinalRun).

/// Placing one spot among the ones it's compared with: a binary search, a tap at a time.
struct RankDuel: Equatable {
    /// Nobody wants a sixth question: after five it settles in the middle of what's left (up to 31 spots never get that far).
    static let most = 5
    enum Answer { case better, worse, same }

    private(set) var lo = 0
    private(set) var hi: Int
    private(set) var asked = 0

    init(count: Int) { hi = max(0, count) }

    var settled: Bool { lo >= hi }
    /// Where it goes among them, once settled.
    var spot: Int { lo }

    /// Who to ask about next: the middle one, or a more alike spot (same cuisine) near the middle when there's room.
    func rival(alike: (Int) -> Bool = { _ in false }) -> Int {
        let mid = (lo + hi) / 2
        let slack = (hi - lo) / 5
        guard slack > 0 else { return mid }
        for d in 0...slack {
            if mid + d < hi, alike(mid + d) { return mid + d }
            if mid - d >= lo, alike(mid - d) { return mid - d }
        }
        return mid
    }

    mutating func answer(_ a: Answer, against i: Int) {
        guard !settled, (lo..<hi).contains(i) else { return }
        asked += 1
        switch a {
        case .better: hi = i
        case .worse: lo = i + 1
        // Nothing between them: it goes in right behind.
        case .same: lo = i + 1; hi = lo
        }
        if asked >= Self.most, lo < hi { lo = (lo + hi) / 2; hi = lo }
    }
}

/// The year's top five across countries. Each country sends in its best, in the order you already gave them; a better
/// verdict goes through by itself, and only a tie on verdict is asked about.
struct FinalRun: Equatable {
    struct Entry: Equatable { let id: String; let tier: Int }
    static let size = 5

    private var shelves: [[Entry]]
    private(set) var picks: [String] = []
    /// The countries' best, level on verdict: tap one. Empty when it's over.
    private(set) var contenders: [String] = []

    init(_ shelves: [[Entry]]) {
        self.shelves = shelves.filter { !$0.isEmpty }
        advance()
    }

    var over: Bool { contenders.isEmpty }

    mutating func pick(_ id: String) {
        guard contenders.contains(id) else { return }
        take(id)
        advance()
    }

    private mutating func take(_ id: String) {
        picks.append(id)
        for i in shelves.indices where shelves[i].first?.id == id { shelves[i].removeFirst() }
        shelves.removeAll(where: \.isEmpty)
    }

    private mutating func advance() {
        contenders = []
        while picks.count < Self.size {
            let heads = shelves.compactMap(\.first)
            guard let top = heads.map(\.tier).max() else { return }
            let level = heads.filter { $0.tier == top }
            if level.count > 1 { contenders = level.map(\.id); return }
            take(level[0].id)
        }
    }
}

enum RankOrder {
    /// Best verdict first; within a verdict, the order it already had.
    static func byVerdict<T>(_ list: [T], _ verdict: (T) -> Int) -> [T] {
        list.enumerated().map { (i: $0.offset, v: verdict($0.element), x: $0.element) }
            .sorted { $0.v != $1.v ? $0.v > $1.v : $0.i < $1.i }.map(\.x)
    }

    /// Your order with the top five's answers in it: the picks come in the order you chose, and no country's own
    /// order changes (a spot that already beat a pick at home stays ahead of it).
    static func settle(_ order: [(id: String, country: String)], picks: [String]) -> [String] {
        let country = Dictionary(order.map { ($0.id, $0.country) }, uniquingKeysWith: { a, _ in a })
        var out: [String] = [], done = Set<String>()
        for p in picks {
            guard let c = country[p] else { continue }
            for o in order where o.country == c && !done.contains(p) {
                if done.insert(o.id).inserted { out.append(o.id) }
            }
        }
        return out + order.map(\.id).filter { !done.contains($0) }
    }
}
