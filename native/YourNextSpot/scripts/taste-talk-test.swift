import Foundation
@main struct T { static func main() {
var failed = 0
func check<V: Equatable>(_ what: String, _ got: V, _ want: V) { if got != want { failed += 1; print("FAILED", what, "| got", got, "| want", want) } }
func r(_ n: String, _ k: String, _ a: Int, _ b: Int, _ av: Int = 1, _ bv: Int = 1) -> TasteTalk.Row { .init(name: n, kind: k, mine: a, theirs: b, myVisits: av, theirVisits: bv) }
let none = TasteTalk(rows: [])
check("nobody", none.lines, []); check("nobody loved", none.loved, []); check("nobody same", none.same, 0)
let alike = TasteTalk(rows: [r("a", "coffee", 5, 5), r("b", "bar", 4, 4), r("c", "restaurant", 4, 5)])
check("alike says nothing extra", alike.lines, []); check("alike same", alike.same, 2); check("alike loved", alike.loved, [0]); check("alike apart", alike.apart, [])
check("nothing obsessed", TasteTalk(rows: [r("a", "bar", 4, 5), r("b", "bar", 4, 4), r("c", "bar", 3, 5)]).loved, [0, 1])
check("you're harder", TasteTalk(rows: [r("a", "x", 2, 5), r("b", "x", 3, 5), r("c", "x", 4, 5), r("d", "x", 5, 4)]).lines, [.harder(me: true, times: 3, of: 4)])
check("they're harder", TasteTalk(rows: [r("a", "x", 5, 2), r("b", "x", 5, 3), r("c", "x", 5, 4)]).lines, [.harder(me: false, times: 3, of: 3)])
check("two is not a habit", TasteTalk(rows: [r("a", "x", 5, 2), r("b", "x", 5, 3)]).lines, [])
check("even is not a habit", TasteTalk(rows: [r("a", "x", 5, 2), r("b", "x", 5, 3), r("c", "x", 5, 4), r("d", "x", 1, 4), r("e", "x", 1, 4)]).lines, [])
check("furthest apart first", TasteTalk(rows: [r("a", "x", 3, 5), r("b", "x", 1, 5), r("c", "x", 4, 5)]).apart, [1, 0])
let k = TasteTalk(rows: [r("a", "coffee", 5, 5), r("b", "coffee", 4, 4), r("c", "coffee", 3, 3), r("d", "restaurant", 5, 4), r("e", "restaurant", 3, 4), r("f", "restaurant", 4, 4)])
check("kinds", k.lines, [.kinds(best: "coffee", same: 3, of: 3, worst: "restaurant", worstSame: 1, worstOf: 3)])
check("a regular", TasteTalk(rows: [r("a", "x", 5, 5, 1, 8), r("b", "x", 4, 4, 2, 5)]).lines, [.regular(name: "a", theirs: 8, mine: 1)])
check("not a regular", TasteTalk(rows: [r("a", "x", 5, 5, 3, 8)]).lines, [])
print(failed == 0 ? "Taste talk: all passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
} }
