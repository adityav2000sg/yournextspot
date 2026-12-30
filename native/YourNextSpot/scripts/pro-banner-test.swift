// swiftc Sources/ProBannerSetting.swift scripts/pro-banner-test.swift (as main.swift) -o /tmp/t && /tmp/t
import Foundation
struct Me: Codable, Equatable { var id: String; var proBanner: ProBannerSetting? }
func me(_ json: String) -> Me { try! JSONDecoder().decode(Me.self, from: Data(json.utf8)) }
func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: \(what)"); exit(1) } }

check(me(#"{"id":"a"}"#).proBanner == nil, "missing")
check(me(#"{"id":"a","proBanner":null}"#).proBanner == nil, "null")
check(me(#"{"id":"a","proBanner":{"on":false}}"#).proBanner?.on == false, "off")
for bad in ["7", "\"no\"", "[]", "{}", #"{"on":"yes"}"#, #"{"on":true,"lines":[1]}"#, #"{"lines":{"en":"x"}}"#] {
    let m = me(#"{"id":"a","proBanner":"# + bad + "}")
    check(m.id == "a" && m.proBanner?.on != false && m.proBanner?.words("en") == nil, "can't be read: \(bad)")
}
check(me(#"{"id":"a","proBanner":{"on":false,"lines":5}}"#).proBanner?.on == false, "off still counts when the words can't be read")
let s = me(#"{"id":"a","proBanner":{"on":true,"lines":{"en":[["One","two"],["",""],["Alone"],[" ","x"],["Three","four"]],"pt":[["Um","dois"]],"es":[]}}}"#).proBanner!
check(s.words("en")!.map(\.title) == ["One", "Three"], "empty lines are skipped")
check(s.words("en-GB")!.count == 2, "a region falls back to its language")
check(s.words("pt-BR")!.first!.title == "Um", "pt covers pt-BR")
check(s.words("pl") == nil && s.words("es") == nil, "no words in that language: the built-in ones")
let kept = try! JSONDecoder().decode(Me.self, from: JSONEncoder().encode(Me(id: "a", proBanner: s)))
check(kept.proBanner == s, "kept on the phone")
print("all passed")
