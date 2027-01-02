import Foundation
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("FAILED  \(what)") } }
typealias W = SearchWhere

/// The reading wanted is there, and the first `within` questions to Apple reach it.
func reads(_ q: String, _ rest: String, _ area: String, said: Bool = false, within: Int = 3, line: Int = #line) {
    let r = W.readings(q), all = r.said + r.ends + r.starts
    let i = all.firstIndex { $0.rest == rest && $0.area == area }
    check(i != nil && i! < within && all[i!].said == said, "\(line): \(q) → \(all.map { "\($0.rest) | \($0.area)\($0.said ? " !" : "")" })")
}
reads("Nala, Mall of Emirates", "Nala", "Mall of Emirates", said: true, within: 1)
reads("Nala Mall of Emirates", "Nala", "Mall of Emirates", within: 1)
reads("nala mall of the emirates", "nala", "mall of the emirates", within: 1)
reads("Nala, Mall of Emirates, Dubai", "Nala", "Mall of Emirates", said: true, within: 1)
reads("Nala in Mall of the Emirates", "Nala", "Mall of the Emirates", said: true, within: 1)
reads("Nala @ MOE", "Nala", "MOE", said: true, within: 1)
reads("Nala (Mall of the Emirates)", "Nala", "Mall of the Emirates", said: true, within: 1)
reads("Saddle Cafe - Grove Mall", "Saddle Cafe", "Grove Mall", said: true, within: 1)
reads("coffee near Burj Khalifa", "coffee", "Burj Khalifa", said: true, within: 1)
reads("din tai fung jewel", "din tai fung", "jewel", within: 3)
reads("holland v dtf", "dtf", "holland v", within: 4)
reads("dishoom shoreditch", "dishoom", "shoreditch", within: 1)
reads("Blue Bottle Rockefeller Center", "Blue Bottle", "Rockefeller Center", within: 3)
reads("ramen next to Shibuya Station", "ramen", "Shibuya Station", said: true, within: 1)
reads("café cerca de Plaza Mayor", "café", "Plaza Mayor", said: true, within: 1)
check(W.readings("coffee near me").said.isEmpty, "near me isn't a place")
check(W.readings("Nala").ends.isEmpty, "one word has no somewhere")
// Nothing asked that no place is called.
for q in ["Nala Mall of the Emirates", "Nala Mall of Emirates"] {
    let r = W.readings(q); check((r.ends + r.starts).allSatisfy { !$0.area.lowercased().hasPrefix("of") && !$0.rest.lowercased().hasSuffix("of") }, q)
    check(r.ends.count <= 2, "\(q) asks \(r.ends.count)")
}
check(W.readings("Stay by Yannick Alleno").said.first?.beside == true && !W.readings("Stay by Yannick Alleno").ends.isEmpty, "by can be part of a name")

func m(_ a: String, _ n: String, _ want: Int, line: Int = #line) { m(a, n, [], want, line: line) }
func m(_ a: String, _ n: String, _ addr: [String], _ want: Int, line: Int = #line) { let g = W.match(a, name: n, address: addr); check(g == want, "\(line): \(a) ~ \(n) is \(g), not \(want)") }
m("Mall of Emirates", "Mall of the Emirates", 3); m("emirates mall", "Mall of the Emirates", 3); m("Mall of Emirats", "Mall of the Emirates", 3); m("mall of teh emriates", "Mall of the Emirates", 0)
m("Emirates", "JW Marriott Marquis Hotel Dubai", ["Al Mustaqbal Street", "Dubai"], 0)
m("Kings Cross", "King's Cross Saint Pancras Station", 2); m("ion", "ION Orchard", 2); m("Rockefeller Centre", "Rockefeller Center", 3)
m("mall of the emirates dubai", "Mall of the Emirates", ["Dubai"], 2); m("Al Quoz", "Some Garage", ["Al Quoz", "Dubai"], 1)
m("Phoenix Palladium", "Phoenix Palladium Parking", 2); m("Nala", "Nail Bar", 0);
check(W.shown("mall of emirates", name: "Mall of the Emirates", sure: 3) == "Mall of the Emirates", "shown 1")
check(W.shown("phoenix palladium", name: "Phoenix Palladium Parking", sure: 2) == "Phoenix Palladium", "shown 2")
check(W.shown("mall of the emirates dubai", name: "Mall of the Emirates", sure: 2) == "Mall of the Emirates", "shown 3")
check(W.spelled("MOE", lat: 25.1, lng: 55.2) == "Mall of the Emirates" && W.spelled("MOE", lat: 40.7, lng: -74) == "MOE", "moe")
check(W.isWish("coffee") && W.isWish("best sushi") && !W.isWish("Nala") && !W.isWish("Coffee Bean"), "wishes")

let moe = W.Spot(name: "Mall of the Emirates", street: "Sheikh Zayed Rd", number: "783", address: nil)
check(W.inside(.init(name: "NALA", street: "Sheikh Zayed Rd", number: "783", address: nil), moe, metres: 300), "same door")
check(!W.inside(.init(name: "Nala", street: "6 Street", number: "81/2", address: nil), moe, metres: 3663), "Al Quoz")
check(!W.inside(.init(name: "Cafe", street: "Sheikh Zayed Rd", number: "785", address: nil), moe, metres: 200), "next door")
check(!W.inside(.init(name: "Cafe", street: nil, number: nil, address: nil), moe, metres: 200), "no address")
check(W.inside(.init(name: "PVR", street: "SB Marg", number: nil, address: "First Floor, Phoenix Palladium, 462, SB Marg"), .init(name: "Phoenix Palladium", street: nil, number: nil, address: nil), metres: 200), "named in the address")
check(W.inside(.init(name: "Nala", street: nil, number: nil, address: nil), moe, metres: 26), "on the pin")
for (n, yes) in [("Mall of the Emirates", true), ("ION Orchard", true), ("Westfield London", true), ("Miniso", false), ("Line Friends", false), ("Phoenix Palladium Parking", false), ("Palladium", true), ("City Walk", true), ("The Shops at Columbus Circle", true)] { check(W.isMall(n) == yes, "isMall \(n)") }
print(failed == 0 ? "All passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
