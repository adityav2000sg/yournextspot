// Run by scripts/periods-test.sh.
import Foundation
var failed = 0
func check(_ what: String, _ got: String, _ want: String) { if got != want { failed += 1; print("FAILED \(what): got \(got), want \(want)") } }
func s(_ p: Period) -> String { "\(p.first)..\(p.last)" }
func d(_ y: Int, _ m: Int, _ x: Int) -> TripDay { TripDay(y, m, x) }

check("a Wednesday's week", s(.week(d(2026, 12, 30))), "2026-12-28..2027-01-03")
check("a Monday's week", s(.week(d(2026, 12, 28))), "2026-12-28..2027-01-03")
check("a Sunday's week", s(.week(d(2027, 1, 3))), "2026-12-28..2027-01-03")
check("the week before New Year", s(Period.week(d(2027, 1, 1)).stepped(-1)), "2026-12-21..2026-12-27")
check("February", s(.month(d(2027, 2, 9))), "2027-02-01..2027-02-28")
check("a leap February", s(.month(d(2028, 2, 9))), "2028-02-01..2028-02-29")
check("the month after December", s(Period.month(d(2026, 12, 5)).stepped(1)), "2027-01-01..2027-01-31")
check("the month before January", s(Period.month(d(2027, 1, 31)).stepped(-1)), "2026-12-01..2026-12-31")
check("a year back", s(Period.year(2027).stepped(-1)), "2026-01-01..2026-12-31")
check("dates tapped backwards", s(.dates(d(2026, 11, 11), d(2026, 11, 4))), "2026-11-04..2026-11-11")

func b(_ p: Period, _ t: TripDay) -> String { p.before(today: t).map { s($0.days) + ($0.running ? " so far" : "") } ?? "none" }
check("this week so far", b(.week(d(2026, 12, 30)), d(2026, 12, 30)), "2026-12-21..2026-12-23 so far")
check("on Sunday it's the whole week", b(.week(d(2027, 1, 3)), d(2027, 1, 3)), "2026-12-21..2026-12-27")
check("31 March against February", b(.month(d(2027, 3, 1)), d(2027, 3, 30)), "2027-02-01..2027-02-28 so far")
check("a finished month", b(.month(d(2026, 11, 1)), d(2026, 12, 30)), "2026-10-01..2026-10-31")
check("29 February against last year", b(.year(2028), d(2028, 2, 29)), "2027-01-01..2027-02-28 so far")
check("a year on the same date", b(.year(2028), d(2028, 7, 4)), "2027-01-01..2027-07-04 so far")
check("your own dates", b(.dates(d(2026, 1, 1), d(2026, 2, 1)), d(2026, 12, 30)), "none")
check("a week that hasn't started", b(.week(d(2027, 2, 1)), d(2026, 12, 30)), "none")

// Every way of splitting a period covers each day once.
for p in [Period.week(d(2026, 12, 30)), .month(d(2026, 12, 1)), .month(d(2027, 2, 1)), .month(d(2027, 8, 1)), .year(2028), .dates(d(2026, 11, 4), d(2026, 11, 4)),
          .dates(d(2026, 11, 4), d(2026, 11, 17)), .dates(d(2026, 11, 4), d(2026, 11, 18)), .dates(d(2026, 9, 30), d(2026, 12, 30)), .dates(d(2025, 10, 6), d(2026, 12, 30))] {
    let parts = p.parts
    check("starts, \(s(p))", "\(parts.first!.days.first)", "\(p.first)")
    check("ends, \(s(p))", "\(parts.last!.days.last)", "\(p.last)")
    check("every day once, \(s(p))", "\(parts.map(\.days.count).reduce(0, +))", "\(p.count)")
    for (x, y) in zip(parts, parts.dropFirst()) { check("no gap, \(s(p))", "\(x.days.last.adding(1))", "\(y.days.first)") }
}
check("a week is seven days", "\(Period.week(d(2026, 12, 30)).parts.count)", "7")
check("December 2026 in weeks", Period.month(d(2026, 12, 1)).parts.map { "\($0.days.first.d)-\($0.days.last.d)" }.joined(separator: " "), "1-6 7-13 14-20 21-27 28-31")
check("a year opens months", Period.year(2026).parts.map { $0.days.by.rawValue }.joined(), String(repeating: "month", count: 12))
check("a fortnight is days", "\(Period.dates(d(2026, 11, 4), d(2026, 11, 17)).parts.count)", "14")
check("a day more is weeks", "\(Period.dates(d(2026, 11, 4), d(2026, 11, 18)).parts.count)", "3")
print(failed == 0 ? "periods: all passed" : "periods: \(failed) failed"); exit(failed == 0 ? 0 : 1)
