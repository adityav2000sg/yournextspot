// Chili's notifications: what they say and when they may be sent. From native/YourNextSpot:
//   mkdir -p /tmp/nt && cp scripts/nudge-test.swift /tmp/nt/main.swift && swiftc -o /tmp/nt/t Sources/Say.swift Sources/NudgeRules.swift /tmp/nt/main.swift && /tmp/nt/t
import Foundation
#if os(Linux)
extension String { init(localized s: String) { self = s } }
#endif
var failed = 0
func same(_ a: Say.Line?, _ t: String, _ b: String) {
    if a?.title != t || a?.body != b { failed += 1; print("FAILED\n  got   \(a?.title ?? "nil") | \(a?.body ?? "nil")\n  want  \(t) | \(b)") }
}
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED", what) } }
let sara = Say.Quote("Sara", "sit at the counter, get the spicy miso.")

same(Say.nearby("Kinoya", minutes: 4, saved: "August", note: sara), "Kinoya is 4 minutes' walk away", "On your hit list since August. Sara's note says “sit at the counter, get the spicy miso”.")
same(Say.nearby("Kinoya", minutes: 0, saved: nil, note: nil), "Kinoya is a minute's walk away", "It's on your hit list.")
let march = Say.Last(when: "March", who: "Omar", dish: "corn bomb", verdict: "Obsessed")
same(Say.table("Orfali Bros", at: "8:00 PM", evening: true, last: march, note: sara), "Orfali Bros tonight at 8:00 PM", "You were there in March with Omar. Your favourite was the corn bomb.")
same(Say.table("Kinoya", at: "1:00 PM", evening: false, last: nil, note: sara), "Kinoya today at 1:00 PM", "Sara's note says “sit at the counter, get the spicy miso”.")
check(Say.table("Kinoya", at: "8:00 PM", evening: true, last: nil, note: nil) == nil, "nothing to add to your calendar")
same(Say.friendsIn("Tokyo", place: "Fuglen", names: ["Omar"], obsessed: true, kind: .cafe, area: "Shibuya", note: Say.Quote("Omar", "Go before ten and sit outside!"), more: 6),
     "Omar loves Fuglen in Tokyo", "A café in Shibuya. “Go before ten and sit outside!” Your list has 6 more from friends.")
same(Say.friendsIn("Tokyo", place: "Fuglen", names: ["Omar", "Sara", "Ali"], obsessed: false, kind: .cafe, area: nil, note: nil, more: 0), "Omar and 2 friends would go back to Fuglen in Tokyo", "")
check(Say.friendsIn("Tokyo", place: "Fuglen", names: [], obsessed: true, kind: .cafe, area: nil, note: nil, more: 3) == nil, "no friends, no line")
same(Say.friendWent("Sara", to: "Kinoya", yesterday: true, verdict: "Obsessed", note: Say.Quote("Sara", "go before seven or you'll queue")),
     "Sara went to Kinoya yesterday", "It's on your hit list, and the verdict was Obsessed. “go before seven or you'll queue”.")
same(Say.friendLoved("Sara", "Kinoya", obsessed: false, kind: .restaurant, area: "", note: nil), "Sara would go back to Kinoya", "You haven't been yet.")
same(Say.howWas("Kinoya", friends: ["Sara", "Omar"]), "How was Kinoya?", "Sara and Omar have both been. Hold this to rate it, then see what they said.")
same(Say.month("November", best: "Kinoya", day: "14 November", who: "Sara", spots: 9), "Your best of November was Kinoya", "You went on 14 November with Sara. You logged 9 spots that month.")
same(Say.share("Kinoya", day: "Tuesday", verdict: "Obsessed", dish: nil), "Kinoya, Tuesday", "You said Obsessed. The card is ready to send.")
let long = String(repeating: "really long words ", count: 8)
check(Say.Quote("S", long) == nil, "a long note isn't cut")
check(Say.Quote("S", "Get the ramen. " + long)?.text == "Get the ramen", "its first sentence is used")
check(Say.Quote("S", "Nice") == nil && Say.Quote("S", nil) == nil && Say.Quote("S", " \n") == nil, "too short to say anything")
check(Say.Quote("S", "Order “the lot”")?.text == "Order “the lot", "quote marks at the ends go")

let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
func n(_ k: String, _ ago: Double, place: String? = nil, opened: Bool = false, logged: Bool = false) -> NudgeNote {
    NudgeNote(id: "\(k)\(ago)", kind: k, place: place, at: now.addingTimeInterval(-ago * day), opened: opened, logged: logged)
}
typealias R = NudgeRules
check(R.room([], "walkPast", at: now), "the first one")
check(!R.room([n("share", 3)], "walkPast", at: now), "one of its own a week, whichever kind")
check(R.room([n("share", 7)], "walkPast", at: now), "a week later")
check(R.room([n("share", -3)], "walkPast", at: now), "one planned later doesn't hold up being near a place now")
check(R.room([n("share", 1)], "howWasIt", at: now) && R.room([n("share", 1)], "arrival", at: now) && R.room([n("share", 1)], "table", at: now), "what you did yourself isn't held to it")
check(R.room([n("howWasIt", 1), n("friends", 1)], "walkPast", at: now), "and doesn't use it up")
check(R.room([n("share", 2)], "share", at: now, skip: "share2.0"), "planning the same one again")
check(!R.resting([n("howWasIt", 3)], "howWasIt", at: now), "one left alone")
check(R.resting([n("howWasIt", 3), n("howWasIt", 9)], "howWasIt", at: now), "two in a row")
check(!R.resting([n("howWasIt", 0.5), n("howWasIt", 9)], "howWasIt", at: now), "the newest is too fresh to count")
check(!R.resting([n("howWasIt", 3, opened: true), n("howWasIt", 9)], "howWasIt", at: now), "the last one was opened")
check(!R.resting([n("howWasIt", 61), n("howWasIt", 70)], "howWasIt", at: now), "after two months it may ask again")
check(!R.resting([n("walkPast", 3), n("walkPast", 9)], "walkPast", at: now) && R.resting([n("walkPast", 3), n("walkPast", 9), n("walkPast", 20)], "walkPast", at: now), "three for the rest")
let ahead = [n("share", -3, place: "k"), n("recap", -6, place: "k"), n("recap", -5), n("share", -8, place: "k"), n("table", -1, place: "k"), n("walkPast", 2, place: "k")]
check(R.crowded(ahead, "walkPast", at: now, by: "new", now: now).map(\.id) == ["share-3.0", "recap-6.0"], "a note now takes the week's planned ones back, not the yearly one, a table or next week's")
check(R.crowded(ahead, "table", at: now, by: "new", now: now).isEmpty, "a table takes nothing back")
check(R.crowded(ahead, "share", at: now.addingTimeInterval(3 * day), by: "share-3.0", now: now).map(\.id) == ["recap-6.0", "share-8.0"], "nor itself")
func again(_ ago: Double, _ new: Double) -> Int {
    let one = { (d: Double) in NudgeNote(id: "a", kind: "walkPast", at: now.addingTimeInterval(-d * day)) }
    return R.adding(one(new), to: [one(ago)], now: now).count
}
check(again(20, 0) == 2, "the same place three weeks on: the first still counts as left alone")
check(again(-1, -2) == 1 && again(-1, 0) == 1, "a planned one is replaced")
check(again(3, -2) == 2, "one that has come stays when the next is planned")
let r = R.log([n("walkPast", 1, place: "k"), n("table", 3, place: "k"), n("howWasIt", 20, place: "x"), n("share", -1, place: "k")], place: "k", at: now)
check(r.worked == ["walkPast"], "only a note from the last two days worked: \(r.worked)")
check(r.notes.map(\.logged) == [true, false, true, false], "any log ends the silence on How was it: \(r.notes.map(\.logged))")
print(failed == 0 ? "nudges: all right" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
