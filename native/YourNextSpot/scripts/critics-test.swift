// You against the critics, tested without an iPhone. From native/YourNextSpot:
//   mkdir -p /tmp/cr && cp scripts/critics-test.swift /tmp/cr/main.swift && swiftc -swift-version 5 -o /tmp/cr/t Sources/CriticsMath.swift /tmp/cr/main.swift && /tmp/cr/t
import Foundation

var failed = 0, ran = 0
func check(_ what: String, _ ok: Bool, _ got: Any = "") { ran += 1; if !ok { failed += 1; print("FAILED", what, got) } }
func s(_ n: String, _ k: String, _ r: Int, _ l: Int?, _ c: Bool = true) -> CriticsSpot { .init(key: n, name: n, kind: k, rating: r, lists: l, covered: c) }

check("meh on a list", CriticsSay.of(rating: 2, lists: 2, covered: true) == .wrong)
check("never on a list", CriticsSay.of(rating: 1, lists: 1, covered: true) == .wrong)
check("solid on a list", CriticsSay.of(rating: 3, lists: 1, covered: true) == .close)
check("loved on a list", CriticsSay.of(rating: 5, lists: 1, covered: false) == .agree)
check("loved, on none, in a city they know", CriticsSay.of(rating: 4, lists: 0, covered: true) == .first)
check("loved, on none, where the lists don't go: say nothing", CriticsSay.of(rating: 5, lists: 0, covered: false) == nil)
check("meh and on none: nothing to say", CriticsSay.of(rating: 2, lists: 0, covered: true) == nil)

check("nobody's been anywhere", CriticsScore([]) == CriticsScore([]) && CriticsScore([]).been == 0 && CriticsScore([]).toughest == nil)
let a = CriticsScore([s("A", "restaurant", 5, 2), s("B", "restaurant", 4, 1), s("C", "restaurant", 2, 1), s("D", "bar", 2, 1), s("E", "bar", 3, 1), s("F", "bar", 5, 1),
                      s("G", "coffee", 5, 0), s("H", "coffee", 4, 0), s("I", "coffee", 5, 0, false), s("J", "coffee", 5, nil), s("K", "bar", 3, 0)])
check("loved 3 of 6", a.loved == 3 && a.been == 6, a)
check("toughest on bars, 1 of 3", a.toughest == .init(kind: "bar", loved: 1, been: 3), a)
check("on no list: the obsessed one first, and never where they don't go or it isn't known", a.unlisted == ["G", "H"], a.unlisted)
check("one kind only: nothing to compare", CriticsScore([s("A", "bar", 1, 1), s("B", "bar", 1, 1), s("C", "bar", 1, 1)]).toughest == nil)
check("two is too few", CriticsScore([s("A", "bar", 1, 1), s("B", "bar", 1, 1), s("C", "coffee", 5, 1)]).toughest == nil)
check("the same share on both: not tougher on either", CriticsScore((0..<3).flatMap { [s("A\($0)", "bar", 5, 1), s("B\($0)", "coffee", 5, 1)] }).toughest == nil)
print("\(ran - failed) of \(ran) passed"); exit(failed == 0 ? 0 : 1)
