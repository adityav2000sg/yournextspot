import Foundation

// MARK: - Why two people match, worked out from the places they've both been
//
// Every line is a count somebody could check by hand on "All the places you've both been". When nothing stands out, nothing is said.
// Kept free of screens, so scripts/taste-talk-test.sh runs it without an iPhone.

struct TasteTalk {
    /// One place you've both been: what each of you thinks now, 1 to 5, and how many times you've each gone.
    struct Row { let name: String; let kind: String; let mine: Int; let theirs: Int; var myVisits = 1; var theirVisits = 1 }

    enum Line: Equatable {
        /// Whoever gives the lower verdict nearly every time the two differ.
        case harder(me: Bool, times: Int, of: Int)
        /// The kind of place you agree on, beside the one you don't.
        case kinds(best: String, same: Int, of: Int, worst: String, worstSame: Int, worstOf: Int)
        /// Somewhere they keep going back to and you hardly go.
        case regular(name: String, theirs: Int, mine: Int)

        var isHarder: Bool { if case .harder = self { true } else { false } }
    }

    let rows: [Row]
    var same: Int { rows.filter { $0.mine == $0.theirs }.count }
    /// One verdict apart.
    var close: Int { rows.indices.filter { gap($0) == 1 }.count }
    /// Both Obsessed; without any, the places you'd both go back to.
    var bothObsessed: Bool { rows.contains { $0.mine == 5 && $0.theirs == 5 } }
    var loved: [Int] { rows.indices.filter { bothObsessed ? rows[$0].mine == 5 && rows[$0].theirs == 5 : rows[$0].mine >= 4 && rows[$0].theirs >= 4 } }
    /// Two verdicts apart or more, the furthest apart first.
    var apart: [Int] {
        rows.indices.filter { gap($0) >= 2 }.sorted { gap($0) != gap($1) ? gap($0) > gap($1) : $0 < $1 }
    }
    private func gap(_ i: Int) -> Int { abs(rows[i].mine - rows[i].theirs) }

    /// At most two, the most telling first.
    var lines: [Line] {
        var out: [Line] = []
        if let k = kinds { out.append(k) }
        let lower = rows.filter { $0.mine < $0.theirs }.count, higher = rows.filter { $0.mine > $0.theirs }.count, differ = lower + higher
        // Three of four or better, and at least three: one odd evening makes nobody a critic.
        if max(lower, higher) >= 3, max(lower, higher) * 4 >= differ * 3 { out.append(.harder(me: lower > higher, times: max(lower, higher), of: differ)) }
        if let r = rows.filter({ $0.theirVisits >= 4 && $0.theirVisits >= $0.myVisits * 3 }).max(by: { $0.theirVisits < $1.theirVisits }) {
            out.append(.regular(name: r.name, theirs: r.theirVisits, mine: r.myVisits))
        }
        return Array(out.prefix(2))
    }

    /// Only with three or more places of each kind, and a gap nobody would call chance.
    private var kinds: Line? {
        typealias Kind = (kind: String, same: Int, of: Int)
        func share(_ k: Kind) -> Double { Double(k.same) / Double(k.of) }
        var by: [Kind] = []
        for (kind, all) in Dictionary(grouping: rows, by: \.kind) where all.count >= 3 {
            by.append((kind, all.filter { $0.mine == $0.theirs }.count, all.count))
        }
        by.sort { share($0) == share($1) ? $0.kind < $1.kind : share($0) > share($1) }
        guard let a = by.first, let b = by.last, by.count > 1, share(a) - share(b) >= 0.4 else { return nil }
        return .kinds(best: a.kind, same: a.same, of: a.of, worst: b.kind, worstSame: b.same, worstOf: b.of)
    }
}
