// The weekly "worth sharing" note: which Saturday, which place, when it stops. From native/YourNextSpot:
//   mkdir -p /tmp/st && cp scripts/share-timing-test.swift /tmp/st/main.swift && swiftc -o /tmp/st/t Sources/ShareTiming.swift /tmp/st/main.swift && /tmp/st/t
import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Dubai")!
// January 2027 starts on a Friday, so Saturdays are the 2nd, 9th, 16th, 23rd and 30th.
func at(_ d: Int, _ h: Int = 20, m: Int = 1, y: Int = 2027) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
typealias T = ShareTiming
func spot(_ id: String, _ v: Int, _ d: Date, photo: Bool = false) -> T.Spot { .init(id: id, place: "p-" + id, verdict: v, day: d, photo: photo) }
func pick(_ s: [T.Spot], shared: Date? = nil, last: String? = nil, ignored: Int = 0) -> String? {
    T.pick(s, on: at(9, 11), shared: shared, lastPlace: last, ignored: ignored, calendar: cal)?.id
}

check(T.next(after: at(4), calendar: cal) == at(9, 11), "the Saturday after a Monday")
check(T.next(after: at(9, 10), calendar: cal) == at(9, 11), "that morning, an hour before")
check(T.next(after: at(9, 11), calendar: cal) == at(16, 11), "just sent: the next one is a week on, so never two in a week")
check(T.next(after: at(28, m: 4), calendar: cal) == nil, "Saturday 1 May has the month's own note")
check(T.next(after: at(27, m: 12, y: 2028), calendar: cal) == nil, "Saturday 30 December has the last call")

check(pick([]) == nil, "nothing logged")
check(pick([spot("solid", 3, at(6)), spot("never", 1, at(7))]) == nil, "nothing loved")
check(pick([spot("back", 4, at(8)), spot("obsessed", 5, at(5))]) == "obsessed", "the best verdict first")
check(pick([spot("new", 5, at(8)), spot("photo", 5, at(5), photo: true)]) == "photo", "then one with a photo")
check(pick([spot("a", 5, at(5)), spot("b", 5, at(8))]) == "b", "then the newest")
check(pick([spot("old", 5, at(1))]) == nil && pick([spot("edge", 5, at(2, 9))]) == "edge", "only the week before")
check(pick([spot("a", 5, at(8))], shared: at(6)) == nil, "shared this week already")
check(pick([spot("a", 5, at(8))], shared: at(1)) == "a", "shared the week before")
check(pick([spot("a", 5, at(8)), spot("b", 4, at(8))], last: "p-a") == "b", "not the same place again")
check(pick([spot("a", 5, at(8))], ignored: 2) == "a" && pick([spot("a", 5, at(8))], ignored: 3) == nil, "quiet after three left alone")
print(failed == 0 ? "share timing: all right" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
