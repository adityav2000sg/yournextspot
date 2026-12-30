// Which Apple Maps name is the listed place. From native/YourNextSpot:
//   mkdir -p /tmp/listed && cp scripts/listed-name-test.swift /tmp/listed/main.swift && swiftc -o /tmp/listed/t Sources/ListedName.swift /tmp/listed/main.swift && /tmp/listed/t
import Foundation
var failed = 0
func check(_ want: Bool, _ a: String, _ b: String, _ areas: [String] = []) { if ListedName.same(a, b, areas: areas) != want { failed += 1; print("FAILED", want ? "same:" : "different:", a, "|", b) } }
for (a, b, c) in [("Mikla", "Mikla Restaurant", []), ("Araf Istanbul", "Araf İstanbul", ["Istanbul"]), ("SADE Beş Denizler Mutfağı", "Sade Bes Denizler", []), ("Ali Ocakbaşı Karaköy", "Ali Ocakbaşı - Karaköy", []),
                  ("Tershane", "Tershane Karaköy", ["Karaköy"]), ("FZN", "FZN by Björn Frantzén", []), ("G.O.D", "G.O.D (Genius.On.Dr*gs)", []), ("Go Benz", "Go-Benz", []), ("Roti Chaofa", "Chao Fa Roti", []),
                  ("3 Fils Dubai", "3Fils", ["Dubai"]), ("Miyamaso", "Miyamasou", []), ("Mor Mu Dong", "Mo Mu Dong Restaurant", []), ("Surf & Turf by Soul Kitchen", "Surf & Turf", []), ("Kokoro", "Kokoro Hand Roll Bar", []),
                  ("Omemo", "OMEMO Exclusive Swiss Dining", []), ("Bibik's Kitchen", "Bibik’s Kitchen Nyonya Cuisine", []), ("Teuchisoba Kanei", "Kanei", []), ("Kashiwaya Osaka Senriyama", "Kashiwaya", ["Osaka", "Senriyamanishi"]),
                  ("LPM Dubai", "LPM Restaurant & Bar", ["Dubai"]), ("LURRA", "LURRA°", []), ("徳ハ本也", "徳ﾊ本也", []), ("東山 吉寿", "東山吉寿", []), ("Bar Sathorn", "Bar Sathorn", ["Sathorn"]), ("One Chun", "One Chun Cafe n' Restaurant", [])] as [(String, String, [String])] { check(true, a, b, c) }
for (a, b, c) in [("Ah Boy Koay Teow Th'ng", "Ah Boy Fruit Rojak", ["Penang"]), ("Hachi", "KEN・HACHI", ["Osaka"]), ("Hachi", "Osaka Tenjimbashi Hachi Post Office", ["Osaka"]), ("Foxy Nişantaşı", "Foxy Local & Real", ["Nişantaşı", "Istanbul"]),
                  ("Field", "Rice Field Prague", ["Prague"]), ("Boca", "Boca Room Dubai", ["Dubai"]), ("Nicole", "Nicol House", []), ("Gēn", "Communal Table by gēn", []), ("Bar Us", "Bar", []), ("Bar Sathorn", "Bar", ["Sathorn"]),
                  ("Bar Sathorn", "Sathorn Kitchen", ["Sathorn"]), ("Naam Yoi", "Nami Sushi", []), ("Tershane", "Tersane", []), ("Green House Prawn Mee", "Green House Curry", [])] as [(String, String, [String])] { check(false, a, b, c) }
print(failed == 0 ? "all passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
