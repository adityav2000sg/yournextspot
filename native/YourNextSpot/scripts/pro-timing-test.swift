// When Chili may ask for something by itself, and when a free week's reminders come. From native/YourNextSpot:
//   mkdir -p /tmp/timing && cp scripts/pro-timing-test.swift /tmp/timing/main.swift && swiftc -o /tmp/timing/t Sources/ProTiming.swift /tmp/timing/main.swift && /tmp/timing/t
import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Dubai")!
func at(_ day: Int, _ hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))! }
func offers(_ s: ProTiming.Seen, _ n: Int, _ now: Date) -> Bool { ProTiming.offers(s, places: n, now: now, calendar: cal) }
typealias S = ProTiming.Seen

check(!offers(S(), 0, at(1)), "nobody with nothing logged")
check(!offers(S(third: at(1)), 2, at(9)), "two places, one was deleted")
check(!offers(S(), 3, at(1)), "three places, not noted yet")
check(offers(S(third: at(1)), 3, at(1)), "three places, never offered")
check(!offers(S(third: at(1), last: at(1)), 9, at(1, 23)), "twice in a day")
check(!offers(S(third: at(1), asked: at(9, 8)), 9, at(9, 20)), "a rating this morning")
check(!offers(S(third: at(1), last: at(1)), 9, at(2)), "the day after")
check(offers(S(third: at(1), last: at(1, 20)), 9, at(3, 8)), "every other day, in the morning")
check(offers(S(third: at(1), last: at(12)), 9, at(14)), "still every other day at thirteen days")
check(!offers(S(third: at(1), last: at(13)), 9, at(15)), "weekly from two weeks")
check(!offers(S(third: at(1), last: at(12)), 9, at(18)), "six days")
check(offers(S(third: at(1), last: at(12)), 9, at(19)), "seven days")
check(offers(S(third: at(1), last: at(1), nos: 2), 9, at(4)), "two Not nows change nothing")
check(!offers(S(third: at(1), last: at(1), nos: 3), 9, at(30)), "three Not nows, twenty-nine days")
check(offers(S(third: at(1), last: at(1), nos: 3), 9, at(31)), "three Not nows, thirty days")
check(offers(S(third: at(1), last: at(300)), 9, at(2)), "a clock that was once wrong")

/// Three openings a day for sixty days, as ProNudge keeps count: P an offer, R a rating.
func live(says no: Bool, sells: Bool = true, rating: (Int) -> Bool) -> String {
    var s = S(third: at(1)), out: [String] = [], rated = false
    for d in 1...60 { for h in [8, 13, 21] {
        guard let t = ProTiming.turn(s, places: 9, sells: sells, ratingDue: !rated && rating(d), now: at(d, h), calendar: cal) else { continue }
        s.asked = at(d, h); s.rating = t == .offer
        if t == .offer { s.last = at(d, h); if no { s.nos += 1 }; out.append("P\(d)") }
        if t == .rate { rated = true; out.append("R\(d)") }
    } }
    return out.joined(separator: " ")
}
check(live(says: true) { _ in true } == "P1 R2 P3 P5 P35", "always no: \(live(says: true) { _ in true })")
check(live(says: true) { _ in false } == "P1 P3 P5 P35", "always no, no rating due: \(live(says: true) { _ in false })")
check(live(says: false) { $0 >= 4 } == "P1 P3 R4 P5 P7 P9 P11 P13 P20 P27 P34 P41 P48 P55", "never answers: \(live(says: false) { $0 >= 4 })")
check(live(says: true, sells: false) { $0 >= 4 } == "R4", "with Pro, one rating and nothing else")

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
