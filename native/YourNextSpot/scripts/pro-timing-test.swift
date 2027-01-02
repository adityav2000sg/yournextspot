// When Chili may ask for something by itself, and when a free week's reminders come. From native/YourNextSpot:
//   mkdir -p /tmp/timing && cp scripts/pro-timing-test.swift /tmp/timing/main.swift && swiftc -o /tmp/timing/t Sources/ProTiming.swift /tmp/timing/main.swift && /tmp/timing/t
import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Dubai")!
func at(_ day: Int, _ hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))! }
typealias S = ProTiming.Seen

func turn(_ s: S, _ n: Int = 9, days: Int = 2, sells: Bool = true, due: Bool = false, every: Int = 1) -> ProTiming.Turn? { ProTiming.turn(s, places: n, days: days, sells: sells, ratingDue: due, every: every) }
check(turn(S(), 0) == nil && turn(S(), 2, due: true) == nil, "nobody before their third place")
check(turn(S(), 3) == .offer, "the first opening after it")
check(turn(S(), days: 1) == nil && turn(S(), 2, days: 5) == nil, "Pro waits for a second day of logging, and a third place")
check(turn(S(rating: true), days: 1, due: true) == .rate, "the rating doesn't wait for it")
check(ProTiming.days([at(1, 9), at(1, 20), at(1, 21)], calendar: cal) == 1 && ProTiming.days([at(1, 21), at(2, 9)], calendar: cal) == 2 && ProTiming.days([]) == 0, "days, not places")
check(turn(S(rating: true)) == .offer, "the rating's turn, not due: Pro")
check(turn(S(), every: 0) == nil && turn(S(), sells: false, due: true, every: 0) == nil, "switched off")

/// Twenty openings in a row, as ProNudge keeps count: P for Pro, R for the rating, a dot for neither.
func live(sells: Bool = true, every: Int = 1, due: (Int, Int) -> Bool) -> String {
    var s = S(), out = "", rated = 0
    for i in 1...20 {
        let t = turn(s, sells: sells, due: due(i, rated), every: every)
        s = ProTiming.next(s, did: t)
        if t == .rate { rated += 1 }
        out += t == .offer ? "P" : t == .rate ? "R" : "."
    }
    return out
}
check(live { _, _ in true } == "PRPRPRPRPRPRPRPRPRPR", "taking turns: \(live { _, _ in true })")
check(live { _, r in r == 0 } == "PRPPPPPPPPPPPPPPPPPP", "one rating is all Apple gets: \(live { _, r in r == 0 })")
check(live { i, r in i >= 6 && r == 0 } == "PPPPPRPPPPPPPPPPPPPP", "due later: \(live { i, r in i >= 6 && r == 0 })")
check(live(sells: false) { i, r in i >= 3 && r == 0 } == "..R.................", "with Pro, the rating and nothing else")
check(live(every: 3) { _, r in r == 0 } == "P..R..P..P..P..P..P.", "every third: \(live(every: 3) { _, r in r == 0 })")

let ends = at(8, 14)
func due(_ d: Int, _ h: Int, _ renews: Bool = true) -> Int? { ProTiming.reminder(ends: ends, renews: renews, now: at(d, h)) }
check(due(1, 15) == nil && due(5, 13) == nil, "the first four days are quiet")
check(due(5, 15) == 1 && due(6, 13) == 1, "the fifth day")
check(due(6, 15) == 2 && due(7, 13) == 2, "the sixth")
check(due(7, 15) == nil, "too late to leave: nothing")
check(due(7, 15, false) == 2 && due(8, 13, false) == 2, "already left: until it ends")
check(due(8, 14, false) == nil && due(9, 9) == nil, "over")

check(ProTiming.alerts(ends: ends, calendar: cal) == [at(6, 13), at(7, 13)], "an ordinary one")
for h in 0..<24 {
    let e = at(8, h), a = ProTiming.alerts(ends: e, calendar: cal)
    check(a.allSatisfy { (9..<21).contains(cal.component(.hour, from: $0)) }, "waking hours, ends at \(h)")
    check(a[1] <= e.addingTimeInterval(-24 * 3600), "a day left to leave, ends at \(h)")
    check(a[0] < a[1], "one after the other, ends at \(h): \(a)")
    check(!cal.isDate(a[0], inSameDayAs: a[1]), "not both in one day, ends at \(h): \(a)")
}
print(failed == 0 ? "all passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
