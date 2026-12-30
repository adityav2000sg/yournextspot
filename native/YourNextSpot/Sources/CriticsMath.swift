#if !APPCLIP
import Foundation

// MARK: - You against the critics: the sums
//
// Plain Foundation on purpose, so it can be tested without an iPhone (scripts/critics-test.swift).
// A list only says a place is on it. Nothing here pretends to know what a critic thought of a table.

/// One of your places, once per brand, with your latest verdict and what the published lists say.
struct CriticsSpot: Equatable {
    var key: String, name: String
    /// "restaurant", "coffee" or "bar".
    var kind: String
    /// 1 never again … 5 obsessed.
    var rating: Int
    /// How many best lists name it. Nil: not known yet.
    var lists: Int?
    /// The lists know this city for this kind of place, so being on none says something.
    var covered = false
    var isLoved: Bool { rating >= 4 }
}

/// What your verdict on one place says about the lists.
enum CriticsSay: Equatable {
    /// On a list, and you didn't care for it.
    case wrong
    /// On a list, and you loved it.
    case agree
    /// On a list, and it was solid.
    case close
    /// You love it, and it's on none in a city they know.
    case first

    static func of(rating: Int, lists: Int, covered: Bool) -> CriticsSay? {
        if lists > 0 { return rating <= 2 ? .wrong : rating >= 4 ? .agree : .close }
        return covered && rating >= 4 ? .first : nil
    }
}

struct CriticsScore: Equatable {
    struct Kind: Equatable { var kind: String, loved: Int, been: Int }
    /// Places on a best list you've been to, and how many of them you loved.
    var been = 0, loved = 0
    /// The kind you're hardest on: at least three listed ones been to, and another kind to compare it with.
    var toughest: Kind?
    /// Loved by you and on no list, best first.
    var unlisted: [String] = []

    init(_ spots: [CriticsSpot]) {
        let listed = spots.filter { ($0.lists ?? 0) > 0 }
        been = listed.count
        loved = listed.filter(\.isLoved).count
        let kinds = Dictionary(grouping: listed, by: \.kind).map { Kind(kind: $0.key, loved: $0.value.filter(\.isLoved).count, been: $0.value.count) }
        func share(_ k: Kind) -> Double { Double(k.loved) / Double(k.been) }
        if kinds.count > 1 {
            let order = kinds.filter { $0.been >= 3 }.sorted { share($0) != share($1) ? share($0) < share($1) : $0.been != $1.been ? $0.been > $1.been : $0.kind < $1.kind }
            // Toughest means tougher than on something else.
            if let k = order.first, kinds.contains(where: { share($0) > share(k) }) { toughest = k }
        }
        unlisted = spots.filter { $0.lists == 0 && $0.covered && $0.isLoved }
            .sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.name < $1.name }.map(\.name)
    }
}
#endif
