// How often Surprise me brings a friend's favourite. From native/YourNextSpot:
//   mkdir -p /tmp/mix && cp scripts/surprise-mix-test.swift /tmp/mix/main.swift && swiftc -o /tmp/mix/t Sources/SurpriseMix.swift /tmp/mix/main.swift && /tmp/mix/t
import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
check(!SurpriseMix.familiar(history: [], roll: 0), "the first is always somewhere new")
check(!SurpriseMix.familiar(history: [false, false], roll: 0), "so is the third")
check(SurpriseMix.familiar(history: [false, false, false], roll: 0.4), "the fourth can be a friend's")
check(!SurpriseMix.familiar(history: [false, false, false], roll: 0.6), "but needn't be")
check(!SurpriseMix.familiar(history: [true, false, false, false], roll: 0), "never two in a row")
check(!SurpriseMix.familiar(history: [false, false, true], roll: 0), "nor within three")
var h: [Bool] = [], n = 0
for _ in 0..<20_000 { let f = SurpriseMix.familiar(history: h, roll: .random(in: 0..<1)); if f { n += 1 }; h = Array(([f] + h).prefix(6)) }
check((3_700...4_300).contains(n), "about one in five, got \(n) in 20,000")
print(failed == 0 ? "all passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
