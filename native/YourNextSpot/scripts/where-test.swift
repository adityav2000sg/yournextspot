import Foundation

var bad = 0
func check(_ what: String, _ got: WhereYouAre.Guess, _ want: WhereYouAre.Guess) {
    if got == want { print("ok   \(what)") } else { bad += 1; print("BAD  \(what): got \(got), wanted \(want)") }
}
func n(_ id: String, _ m: Double, known: Bool = false, expected: Bool = false) -> WhereYouAre.Near { .init(id: id, metres: m, known: known, expected: expected) }

check("nothing around", WhereYouAre.guess([], accuracy: 10), .none)
check("the only one, 400 m off", WhereYouAre.guess([n("a", 400)], accuracy: 10), .none)
check("the only one", WhereYouAre.guess([n("a", 12)], accuracy: 10), .sure("a", others: []))
check("the only one, over the road", WhereYouAre.guess([n("a", 72)], accuracy: 10), .which(["a"]))
check("clearly nearest", WhereYouAre.guess([n("b", 60), n("a", 10)], accuracy: 10), .sure("a", others: ["b"]))
check("next door", WhereYouAre.guess([n("a", 10), n("b", 22)], accuracy: 5), .which(["a", "b"]))
check("nearest by less than the phone may be off", WhereYouAre.guess([n("a", 10), n("b", 45)], accuracy: 50), .which(["a", "b"]))
check("a mall, on one spot", WhereYouAre.guess([n("a", 8), n("b", 8), n("c", 9)], accuracy: 10), .which(["a", "b", "c"]))
check("one you know leads the question", WhereYouAre.guess([n("a", 8), n("b", 12, known: true)], accuracy: 10), .which(["b", "a"]))
check("knowing it isn't being there", WhereYouAre.guess([n("a", 8, known: true), n("b", 9)], accuracy: 10), .which(["a", "b"]))
check("a booking settles it", WhereYouAre.guess([n("a", 8), n("b", 20, expected: true)], accuracy: 30), .sure("b", others: ["a"]))
check("two bookings don't", WhereYouAre.guess([n("a", 8, expected: true), n("b", 20, expected: true)], accuracy: 10), .which(["a", "b"]))
check("a booking across town doesn't", WhereYouAre.guess([n("a", 8), n("b", 900, expected: true)], accuracy: 10), .sure("a", others: []))
check("no idea which street", WhereYouAre.guess([n("a", 5)], accuracy: 200), .which(["a"]))
check("never more than six", WhereYouAre.guess((0..<20).map { n(String(format: "%02d", $0), Double($0)) }, accuracy: 10), .which(["00", "01", "02", "03", "04", "05"]))

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Dubai")!
func at(_ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }
func day(_ what: String, _ got: Date, _ want: Date) { if got == want { print("ok   \(what)") } else { bad += 1; print("BAD  \(what): \(got), wanted \(want)") } }
day("at the table", WhereYouAre.day(now: at(30, 21), there: true, evenings: true, calendar: cal), at(30, 21))
day("breakfast, there", WhereYouAre.day(now: at(30, 9), there: true, evenings: true, calendar: cal), at(30, 9))
day("the next morning", WhereYouAre.day(now: at(30, 9), there: false, evenings: true, calendar: cal), at(29, 20))
day("home after midnight", WhereYouAre.day(now: at(30, 1), there: false, evenings: true, calendar: cal), at(29, 20))
day("a café this morning", WhereYouAre.day(now: at(30, 10), there: false, evenings: false, calendar: cal), at(30, 10))
day("lunch, back at work", WhereYouAre.day(now: at(30, 15), there: false, evenings: true, calendar: cal), at(30, 15))
print(bad == 0 ? "All right" : "\(bad) wrong"); exit(bad == 0 ? 0 : 1)
