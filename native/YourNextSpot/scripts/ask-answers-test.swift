// Ask's own-visit answers, tested without an iPhone. From native/YourNextSpot:
//   mkdir -p /tmp/ask && cp scripts/ask-answers-test.swift /tmp/ask/main.swift && swiftc -swift-version 5 -o /tmp/ask/t Sources/AskAnswers.swift Sources/Trip{Ask,Cities,Calendar,Days,Fit}.swift /tmp/ask/main.swift && /tmp/ask/t
import Foundation

func locCity(_ s: String) -> String { s }

var failed = 0, ran = 0
func check(_ what: String, _ ok: Bool, _ got: Any = "") { ran += 1; if !ok { failed += 1; print("FAILED", what, got) } }
var n = 0
func v(_ name: String, _ kind: String, _ day: String, _ rating: Int, _ dishes: [AskVisit.Dish] = [], cuisine: String = "", city: String = "Singapore", country: String = "SG",
       area: String = "", note: String = "", with: [String] = [], vibes: [String] = [], photo: Bool = true, paid: AskVisit.Paid? = nil) -> AskVisit {
    n += 1
    return AskVisit(id: "v\(n)", placeId: AskDiary.fold(name + city), name: name, kind: kind, cuisine: cuisine, area: area, city: city, country: country, day: day, rating: rating,
                    dishes: dishes, note: note, people: with, vibes: vibes, hasPhoto: photo, paid: paid)
}
func d(_ s: String, _ c: Int = 1, _ star: Bool = false) -> AskVisit.Dish { .init(name: s, count: c, isStandout: star) }
let diary = AskDiary(visits: [
    v("Bait Maryam", "restaurant", "2025-03-14", 5, cuisine: "Lebanese", city: "Dubai", country: "AE", note: "Hummus with the lamb. Get extra bread.", with: ["Sam"]),
    v("Al Safadi", "restaurant", "2025-07-02", 4, [d("Mixed shawarma plate")], cuisine: "Lebanese", city: "Dubai", country: "AE"),
    v("Cicheti", "restaurant", "2026-05-03", 5, [d("Tiramisù", 1, true), d("Margherita")], cuisine: "Italian", with: ["Priya Nair"]),
    v("Cicheti", "restaurant", "2026-08-09", 4, [d("Tiramisu"), d("Crab linguine", 1, true)], cuisine: "Italian", paid: .init(symbol: "S$", amount: 120)),
    v("Amò", "restaurant", "2026-02-01", 4, [d("Tiramisu")], cuisine: "Italian", paid: .init(symbol: "S$", amount: 80)),
    v("Nylon Coffee", "cafe", "2026-05-05", 5, [d("Flat white", 2)], area: "Everton Park"),
    v("Nylon Coffee", "cafe", "2026-06-05", 5, [d("Flat white")], area: "Everton Park"),
    v("Apartment", "cafe", "2026-06-07", 3, [d("Matcha latte"), d("Croissant")]),
    v("Tanamera", "cafe", "2026-06-09", 3, photo: false),
    v("Native", "bar", "2026-06-12", 4, [d("Negroni", 2)], with: ["Sam"], paid: .init(symbol: "S$", amount: 60)),
    v("Atlas", "bar", "2026-10-03", 5, [d("Dry martini")], with: ["sam lee"], vibes: ["Date night"]),
    v("Café Zoë", "cafe", "2024-06-01", 2, [d("Espresso")], city: "Lisboa", country: "PT"),
    v("Nakiryu", "restaurant", "2024-11-02", 1, [d("Tantanmen")], cuisine: "Japanese", city: "東京都", country: "JP", paid: .init(symbol: "¥", amount: 1400)),
])
func ask(_ edit: (inout AskFilters) -> Void) -> AskFound { var f = AskFilters(); edit(&f); return diary.answer(f) }
func names(_ f: AskFound) -> [String] {
    switch f { case .one(let v, _): [v.name]; case .several(let l, _), .likely(let l): l.map(\.name); default: [] }
}

// Remembering
var r = ask { $0.dishes = ["hummus"]; $0.from = "2025-01-01"; $0.to = "2025-12-31" }
check("hummus, from the note", names(r) == ["Bait Maryam"], r)
if case .one(_, let differ) = r { check("a photo can't be tied to a dish from the note", differ) } else { check("one", false) }
r = ask { $0.dishes = ["shawarma"] }
if case .one(let v, let differ) = r { check("one written dish, one photo", v.name == "Al Safadi" && !differ) } else { check("shawarma", false, r) }
r = ask { $0.dishes = ["falafel"] }
if case .likely(let l) = r { check("falafel isn't written: the Lebanese nights, newest first", l.map(\.name) == ["Al Safadi", "Bait Maryam"], l.map(\.name)) } else { check("falafel is a maybe, never a yes", false, r) }
r = ask { $0.dishes = ["tiramisu"] }
if case .several(let l, let total) = r { check("tiramisu once per place, accents aside", l.map(\.name) == ["Cicheti", "Amò"] && total == 2, l.map(\.name)) } else { check("tiramisu", false, r) }
r = ask { $0.dishes = ["tiramisu"]; $0.verdict = "loved" }
check("favourite tiramisu leads with the one they were obsessed with", { if case .several(let l, _) = r { return l[0].rating == 5 }; return false }(), r)
check("drinks with Sam: both, by first name or full name", names(ask { $0.kind = "bar"; $0.people = ["Sam"] }) == ["Atlas", "Native"])
check("nobody called Leo", ask { $0.people = ["Leo"] } == .missing)
check("where did we go in Lisbon: the map says Lisboa", names(ask { $0.where = "Lisbon" }) == ["Café Zoë"])
check("Portugal, by its code", names(ask { $0.where = "Portugal" }) == ["Café Zoë"])
check("Tokyo, written in Japanese", names(ask { $0.where = "Tokyo" }) == ["Nakiryu"])
check("by area", names(ask { $0.where = "Everton Park" }) == ["Nylon Coffee"])
check("a month, any year", names(ask { $0.month = 6; $0.kind = "bar" }) == ["Native"])
check("the worst", names(ask { $0.verdict = "disliked" }) == ["Nakiryu", "Café Zoë"])
check("sushi never eaten, though a Japanese place was: a maybe", { if case .likely(let l) = ask({ $0.dishes = ["sushi"] }) { return l.map(\.name) == ["Nakiryu"] }; return false }())
check("goulash: nothing to go on", ask { $0.dishes = ["goulash"] } == .missing)
check("goulash with Sam: his nights, as a maybe", { if case .likely(let l) = ask({ $0.dishes = ["goulash"]; $0.people = ["Sam"] }) { return l.count == 3 }; return false }())
check("a coffee means a flat white too", names(ask { $0.dishes = ["coffee"]; $0.from = "2026-05-01"; $0.to = "2026-05-31" }) == ["Nylon Coffee"])
check("a birthday nobody tagged is missing", ask { $0.vibes = ["birthday"] } == .missing)
check("date night, tagged", names(ask { $0.vibes = ["date"] }) == ["Atlas"])
check("nothing logged", AskDiary(visits: []).answer(AskFilters()) == .nothingLogged)

check("where have I been: every place, not three", { if case .several(let l, let total) = ask({ $0.where = "Singapore" }) { return l.count == total && total == 7 }; return false }())
check("hello is hello, and a question with hi in it isn't", AskGuess.intent("Hi") == .chat && AskGuess.intent("Thanks!") == .chat && AskGuess.intent("hi where should I eat") == .places)

func outing(_ o: String, _ kind: String = "any", _ dishes: [String] = []) -> [String] { var f = AskFilters(); f.occasion = o; f.kind = kind; f.dishes = dishes; return ["restaurant", "coffee", "bar"].filter(f.suits) }
check("a dinner is never a café", outing("New Year's Eve dinner") == ["restaurant"] && outing("birthday") == ["restaurant"] && outing("", "restaurant") == ["restaurant"])
check("but a coffee is, and a dish can be anywhere", outing("coffee with a client") == ["restaurant", "coffee"] && outing("birthday drinks") == ["restaurant", "bar"] && outing("birthday", "any", ["cake"]).count == 3 && outing("").count == 3)

// Read without Claude: a no, no signal, or the month's allowance used up
for q in ["I need a place to go for New Years dinner", "I want sushi", "Necesito un sitio para cenar en Nochevieja", "Preciso de um lugar para o ano novo", "Szukam miejsca na sylwestra"] { check("somewhere to go: " + q, AskGuess.intent(q) == .places, AskGuess.intent(q)) }
let eve = AskGuess.places("I need a place to go for New Years dinner with my wife")
check("New Year's dinner for two, never a café", eve.occasion == "New Year's Eve dinner" && eve.party == 2 && !eve.suits("coffee") && eve.suits("restaurant"), eve)
check("dinner is an outing, that dinner is a memory", AskGuess.isOuting("dinner with Priya") && !AskGuess.isOuting("that dinner with Priya") && AskGuess.intent("the dinner I had last week") == .memory && !AskGuess.isOuting("Odette"))
check("company added to a plan", AskGuess.isCompany("with my wife") && AskGuess.party("with my wife") == 2 && !AskGuess.isCompany("where did I go with Sam"))

// "This year", asked in the first days of the next one
var newYear = AskFilters(); newYear.intent = .count; newYear.kind = "cafe"; newYear.measure = .places; newYear.from = "2027-01-01"; newYear.to = "2027-12-31"
let january = ISO8601DateFormatter().date(from: "2027-01-02T10:00:00Z")!
check("an empty new year looks at the one before", newYear.lastYear(today: january)?.from == "2026-01-01" && newYear.lastYear(today: january)?.to == "2026-12-31", newYear.lastYear(today: january) as Any)
newYear.from = "2026-05-01"; check("only when they asked about this year", newYear.lastYear(today: january) == nil)

// Counting
func count(_ edit: (inout AskFilters) -> Void) -> AskCount { if case .count(let c) = ask({ $0.intent = .count; edit(&$0) }) { return c }; return AskCount() }
var c = count { $0.dishes = ["coffee"]; $0.measure = .visits; $0.from = "2026-01-01"; $0.to = "2026-12-29" }
check("coffees this year: two flat whites are two", c.number == 4, c)
check("and one café visit didn't say", c.unsaid == 1, c)
check("and each place it comes from, most first", c.list.map(\.visit.name) == ["Nylon Coffee", "Apartment"] && c.list.map(\.count) == [3, 1] && c.places == 2, c.list)
check("Nylon leads", c.top == "Nylon Coffee" && c.topCount == 3, c)
c = count { $0.dishes = ["cocktail"]; $0.measure = .visits }
check("cocktails: two negronis and a martini", c.number == 3 && c.unsaid == 0, c)
c = count { $0.measure = .cities }; check("cities", c.number == 4 && c.list.count == 4 && c.list[0].count == 9, c)
c = count { $0.measure = .countries }; check("countries", c.number == 4, c)
c = count { $0.measure = .places; $0.where = "Singapore" }; check("places in Singapore", c.number == 7, c)
c = count { $0.measure = .money }
check("money: never added across currencies", c.money == [.init(symbol: "S$", amount: 260), .init(symbol: "¥", amount: 1400)] && c.priced == 4 && c.visits == 13 && c.list.map { $0.paid?.amount } == [120, 80, 60], c)
c = count { $0.dishes = ["goulash"]; $0.measure = .visits }; check("none is none", c.number == 0 && c.top == nil, c)

// What to order
if case .order(let v, let best, let skip) = ask({ $0.intent = .order; $0.place = "cicheti" }) {
    check("at Cicheti: the two standouts", best.count == 2 && Set(best.map(AskDiary.fold)) == ["tiramisu", "crab linguine"] && skip.isEmpty && v.day == "2026-08-09", best)
} else { check("order", false) }
check("never been to Odette", ask { $0.intent = .order; $0.place = "Odette" } == .neverBeen)

// Words
check("bar isn't in rhubarb", !AskDiary.has("Rhubarb tart", "bar"))
check("bar isn't Barcelona", !AskDiary.has("Barcelona", "bar"))
check("pho isn't in phone", !AskDiary.has("Lost my phone", "pho"))
check("tacos finds taco", AskDiary.has("Taco al pastor", "tacos"))
check("tomatoes finds tomato", AskDiary.has("Tomato salad", "tomatoes"))
check("Odette is Odette Restaurant", AskDiary.sameName("Odette Restaurant", "odette"))
check("Ramen isn't Ramen Nagi", !AskDiary.sameName("Ramen Nagi", "ramen"))
check("the is nothing", AskDiary.sameName("The Naked Finn", "Naked Finn"))
check("ł", AskDiary.fold("Łódź") == "lodz", AskDiary.fold("Łódź"))

// Without the server
for (q, want) in [("Is there anything safe for a nut allergy here?", .safety), ("how many coffees this year", .count), ("that hummus I had last year", .memory), ("best ramen near me", .places),
                  ("who knows ramen in Tokyo", .friends), ("¿dónde como hoy?", .places), ("ile kaw w tym roku", .count), ("Cicheti", .memory), ("where did we go in Rome", .memory)] as [(String, AskFilters.Intent)] {
    let g = AskGuess.intent(q); check(q, g == want, g)
}
// On their own
for q in ["Somewhere good on my own tonight", "dinner alone in Dubai", "a table for one", "solo dinner", "cenar solo", "cenar solo en Madrid", "Solo lunch near me", "quiero comer sola esta noche", "un sitio para ir por mi cuenta", "jantar sozinha hoje", "mesa para um", "zjeść sam", "kolacja w pojedynkę", "Where should I eat solo?"] { check("alone: " + q, AskSolo.asks(q)) }
for q in ["solo quiero tacos", "Solo cafés cerca", "Solo restaurantes italianos", "a solomillo place", "dinner with Sam", "Solomon's Deli", "where should I eat now", "best ramen near me", "drinks with Priya"] { check("not alone: " + q, !AskSolo.asks(q)) }
let mineDiary = AskDiary(visits: [
    v("Koba", "restaurant", "2026-10-01", 4, [d("Ramen")], cuisine: "Japanese", vibes: ["Solo"]), v("Koba", "restaurant", "2026-11-01", 5, vibes: ["Solo", "Quiet"]),
    v("Marlow", "restaurant", "2026-12-01", 5, vibes: ["With friends"]), v("Fallen", "restaurant", "2026-06-01", 5, vibes: ["Solo"]), v("Fallen", "restaurant", "2026-12-02", 2),
    v("Dim", "bar", "2026-12-03", 4), v("Meh Place", "restaurant", "2026-12-04", 3, vibes: ["Solo"]), v("Bait", "restaurant", "2026-12-05", 5, city: "Dubai", country: "AE"),
])
func mine(_ edit: (inout AskFilters) -> Void) -> AskSolo.Mine? { var f = AskFilters(); f.intent = .places; edit(&f); return AskSolo.mine(mineDiary, f, question: "") }
check("the one they've gone to alone and loved leads, over an equal favourite", mine { _ in }.map { $0.visit.name == "Koba" && $0.times == 2 && $0.allLoved } == true, mine { _ in } as Any)
check("one that fell out of favour never comes back", mine { $0.where = "Singapore" }?.visit.name == "Koba")
check("in Dubai nothing was alone: the loved one, no claim", mine { $0.where = "Dubai" }.map { $0.visit.name == "Bait" && $0.times == 0 } == true)
check("a bar for one", mine { $0.kind = "bar" }.map { $0.visit.name == "Dim" && $0.times == 0 } == true)
check("ramen alone", mine { $0.dishes = ["ramen"] }?.visit.name == "Koba")
check("sushi alone: none of theirs", mine { $0.dishes = ["sushi"] } == nil)
check("somewhere new isn't theirs", mine { $0.isNew = true } == nil)
check("a diet isn't something a visit can answer", mine { $0.diets = ["vegan"] } == nil)
check("quiet and alone", mine { $0.vibes = ["quiet", "alone"] }?.visit.name == "Koba")
if case .several(let l, let total) = mineDiary.answer({ var f = AskFilters(); f.vibes = ["alone"]; return f }()) { check("where did I go alone", total == 3 && l[0].name == "Meh Place", l.map(\.name)) } else { check("where did I go alone", false) }
check("asked without the server", AskGuess.intent("Somewhere good on my own tonight") == .places)

// Two friends called Priya: the one picked is the one meant
var twoPriyas = AskDiary(visits: [v("One", "bar", "2026-10-01", 5, with: ["Priya"]), v("Two", "bar", "2026-10-02", 5, with: ["Priya"]), v("Three", "bar", "2026-10-03", 5, with: ["Priyanka"])])
twoPriyas.visits[0].peopleIds = ["a"]; twoPriyas.visits[1].peopleIds = ["b"]; twoPriyas.visits[2].peopleIds = ["c"]
func withPriya(_ chosen: [AskDiary.Someone]) -> [String] { var f = AskFilters(); f.people = ["Priya"]; twoPriyas.chosen = chosen; return names(twoPriyas.answer(f)) }
check("the second Priya only", withPriya([.init(id: "b", name: "Priya")]) == ["Two"], withPriya([.init(id: "b", name: "Priya")]))
check("nobody picked: everyone it could be", withPriya([]).count == 3)

print("\(ran - failed) of \(ran) passed"); exit(failed == 0 ? 0 : 1)
