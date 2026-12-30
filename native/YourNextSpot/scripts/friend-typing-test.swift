// swiftc Sources/FriendTyping.swift scripts/friend-typing-test.swift (as main.swift) -o /tmp/t && /tmp/t
import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: \(what)"); exit(1) } }
let all: [FriendTyping.Name] = [
    .init(id: "kai", name: "Kai Tan", together: 1), .init(id: "karim", name: "Karim Haddad", together: 4), .init(id: "zoe", name: "Zoë Khan"),
    .init(id: "kaia", name: "Kai"), .init(id: "luk", name: "Łukasz Nowak"), .init(id: "sam", name: "Sam Okafor", username: "kingsam"),
]
func m(_ t: String) -> [String] { FriendTyping.matches(t, all) }
check(m("K") == ["karim", "kai", "kaia", "zoe", "sam"], "K: first names, most often together first, then surnames, then usernames")
check(m("the bar with k") == m("K"), "the last word of a sentence")
check(m("") == [] && m("the bar with ") == [], "nothing typed yet")
check(m("kai t") == ["kai"], "two words are one name")
check(m("zoe") == ["zoe"] && m("luk") == ["luk"], "accents don't matter")
check(m("@kings") == ["sam"], "a username")
check(m("Sam Okafor") == [], "nothing left to finish")
check(m("Kai") == ["kaia", "kai"], "one Kai typed whole still offers the other")
check(m("ramen") == [] && m("(k") == m("k"), "other words, and brackets")
check(FriendTyping.finish("the bar with kai t", with: "kai", all) == "the bar with Kai Tan ", "only the name changes")
check(FriendTyping.finish("@kings", with: "sam", all) == "Sam Okafor ", "the @ goes")
check(FriendTyping.finish("ramen", with: "sam", all) == "ramen", "nothing to finish")
print("all passed")
