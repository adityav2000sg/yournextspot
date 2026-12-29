// When Ask may bring up Pro by itself. From native/YourNextSpot:
//   mkdir -p /tmp/offer && cp scripts/ask-offer-test.swift /tmp/offer/main.swift && swiftc -o /tmp/offer/t Sources/AskOffer.swift /tmp/offer/main.swift && /tmp/offer/t
import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
typealias M = AskOffer.Moment
let good = M(answered: true, cautious: false, opened: true, limited: false, allowed: true, ready: true, busy: false)
func but(_ change: (inout M) -> Void) -> Bool { var m = good; change(&m); return AskOffer.shows(m) }

check(AskOffer.shows(good), "a good answer, a place opened, and back")
check(!but { $0.answered = false }, "can't help, an allergy, nothing found, offline")
check(!but { $0.cautious = true }, "picks with something Ask can't vouch for")
check(!but { $0.opened = false }, "still reading: nothing opened")
check(!but { $0.limited = true }, "told the free ones are gone in this visit")
check(!but { $0.allowed = false }, "one came up lately, has Pro, or fewer than three places")
check(!but { $0.ready = false }, "prices not in yet")
check(!but { $0.busy = true }, "already asking something else")

// Every combination: only the one above ever shows it.
var shown = 0
for i in 0..<128 {
    func b(_ n: Int) -> Bool { i >> n & 1 == 1 }
    if AskOffer.shows(M(answered: b(0), cautious: b(1), opened: b(2), limited: b(3), allowed: b(4), ready: b(5), busy: b(6))) { shown += 1 }
}
check(shown == 1, "\(shown) of 128 show it")

let t = Date(timeIntervalSince1970: 1_800_000_000)
check(!AskOffer.isNewVisit(away: nil, now: t), "never left")
check(!AskOffer.isNewVisit(away: t - 299, now: t), "away for a moment")
check(AskOffer.isNewVisit(away: t - 301, now: t), "away for longer")
print(failed == 0 ? "all passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
