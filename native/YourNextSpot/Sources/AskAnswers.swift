#if !APPCLIP
import Foundation

// MARK: - Ask Chili: finding the answer in what you've logged
//
// The server only turns a question into AskFilters. Everything here runs on the phone, on your own visits, and says only
// what's written there. No AI, no guessing: when something isn't written down, the answer says that.
// Plain Foundation on purpose, so it can be tested without an iPhone.

/// What the server understood (server/src/lib/askChili.ts, `filtersSchema`). Sent back as `previous` for a follow-up.
struct AskFilters: Codable, Equatable {
    enum Intent: String, Codable { case memory, places, count, order, opinion, friends, trip, safety, vague, offtopic, book, chat }
    enum Measure: String, Codable { case none, visits, places, cities, countries, money }
    var intent = Intent.memory
    var kind = "any"
    var dishes: [String] = [], alsoCalled: [String] = [], cuisines: [String] = []
    var place = "", people: [String] = [], `where` = "", nearMe = false
    /// Days as "2026-12-14", or empty.
    var from = "", to = ""
    var month = 0
    var vibes: [String] = [], diets: [String] = []
    var party = 0
    var price = "any", verdict = "any", isNew = false
    var measure = Measure.none
    /// The hour, "19:00", and what kind of booking: "new", "change", "cancel" or "show". Nil from a server that doesn't say.
    var time: String?, booking: String?
    /// What the outing is for ("New Year's Eve dinner"), and what to say back when they're only talking. Nil from an older server.
    var occasion: String?, say: String?

    /// Whether a kind of place ("restaurant", "coffee", "bar") can be what they asked for: a dinner is never a café, whoever
    /// loves it and whatever the server sends. The server holds to the same rule (askPick.ts, suitsOccasion).
    func suits(_ spot: String) -> Bool {
        if kind == "restaurant" || kind == "bar" { return spot == kind }
        guard kind == "any", dishes.isEmpty, cuisines.isEmpty, let o = occasion?.lowercased(), !o.isEmpty else { return true }
        func says(_ words: [String]) -> Bool { words.contains { o.contains($0) } }
        if says(["dinner", "lunch"]) { return spot == "restaurant" }
        if says(["coffee", "breakfast", "brunch", "afternoon tea", "cake", "study", "work"]) { return spot != "bar" }
        if says(["drink", "cocktail", "party", "night out", "toast"]) { return spot != "coffee" }
        return spot == "restaurant"
    }
}

/// A visit as Ask sees it: words only.
struct AskVisit: Equatable, Identifiable {
    struct Dish: Equatable { var name: String; var count = 1; var isStandout = false }
    var id: String, placeId: String, name: String
    /// "restaurant", "cafe" or "bar", as the filters say it.
    var kind: String
    var cuisine = "", area = "", city = "", country = ""
    /// "2026-12-14": the day it was where they were.
    var day: String
    /// 1 never again … 5 obsessed.
    var rating: Int
    var dishes: [Dish] = []
    /// Friends who were there, by who they are: a name can be two people's.
    var peopleIds: Set<String> = []
    var note = "", people: [String] = [], vibes: [String] = [], moment = ""
    var hasPhoto = false
    /// What they paid, when they wrote it: the symbol and the number.
    var paid: Paid?
    struct Paid: Equatable { var symbol: String; var amount: Double }
}

enum AskFound: Equatable {
    /// Nothing has been logged yet.
    case nothingLogged
    /// It's this one. `photoMayDiffer`: they asked about a dish and the photo could be of something else they had.
    case one(AskVisit, photoMayDiffer: Bool)
    /// It's one of these, best first; `total` places fit.
    case several([AskVisit], total: Int)
    /// The dish was never written down, but these fit everything else.
    case likely([AskVisit])
    /// Not logged. Under ten places it's worth saying why.
    case missing
    case count(AskCount)
    /// What they had there: the standouts and what they rated highest first, and what to skip.
    case order(AskVisit, best: [String], skip: [String])
    /// They've never logged this place.
    case neverBeen
}

extension AskFilters {
    /// "How many cafés this year?", asked of the year before. Nil when they didn't ask about this whole year.
    func lastYear(today: Date, calendar: Calendar = .current) -> AskFilters? {
        let y = calendar.component(.year, from: today)
        guard intent == .count, measure != .money, from == "\(y)-01-01" else { return nil }
        var f = self
        f.from = "\(y - 1)-01-01"; f.to = "\(y - 1)-12-31"
        return f
    }
}

struct AskCount: Equatable {
    var number = 0
    /// The place, or the city, that comes up most, when there's a clear winner.
    var top: String?, topCount = 0
    /// Visits that fit but don't say what was had, so they aren't in the number.
    var unsaid = 0
    /// Money, one total per currency, biggest first. Never added together.
    var money: [AskVisit.Paid] = []
    /// How many of the visits said what they cost.
    var priced = 0, visits = 0
    /// Different places among those visits.
    var places = 0
    /// Where the number comes from, most first: each place (or city, or country) with its latest visit. All of them, up to `most`.
    struct Line: Equatable { var visit: AskVisit; var count: Int; var paid: AskVisit.Paid? }
    var list: [Line] = []
    static let most = 60
}

struct AskDiary {
    var visits: [AskVisit]
    /// Friends picked by hand for this question. Their name then means only them.
    struct Someone: Equatable { var id: String, name: String }
    var chosen: [Someone] = []
    /// The country's name for a code, in the phone's language and in English.
    var countryNames: (String) -> [String] = { code in
        code.isEmpty ? [] : [Locale(identifier: "en_US").localizedString(forRegionCode: code.uppercased()), Locale.current.localizedString(forRegionCode: code.uppercased())].compactMap { $0 }
    }
    var places: Int { Set(visits.map(\.placeId)).count }

    func answer(_ f: AskFilters, question: String = "") -> AskFound {
        guard !visits.isEmpty else { return .nothingLogged }
        switch f.intent {
        case .count: return .count(count(f, question))
        case .order: return order(f)
        default: return memory(f, question)
        }
    }

    // MARK: Remembering

    private func memory(_ f: AskFilters, _ question: String) -> AskFound {
        let rest = visits.filter { fits($0, f, question, ignoring: [.dishes]) }
        let hits = f.dishes.isEmpty ? rest : rest.filter { had($0, f) }
        if !hits.isEmpty { return shown(hits, f) }
        // Not everyone tags the mood. Everything else fitting is worth showing, as a maybe.
        if !f.vibes.isEmpty {
            let loose = visits.filter { fits($0, f, question, ignoring: [.vibes]) && (f.dishes.isEmpty || had($0, f)) }
            if !loose.isEmpty, says(f, besides: .vibes) { return .likely(Self.best(loose, f)) }
        }
        guard !f.dishes.isEmpty else { return .missing }
        // The dish isn't written anywhere. A kitchen that would make it, or the rest of the question, narrows it down.
        let kitchens = Set((f.dishes + f.alsoCalled).flatMap { Self.kitchens(for: $0) })
        let cooked = kitchens.isEmpty ? [] : rest.filter { v in kitchens.contains { Self.has(v.cuisine, $0) } }
        if !cooked.isEmpty { return .likely(Self.best(cooked, f)) }
        // With no kitchen to go by, only a question that says something else too can point anywhere.
        if kitchens.isEmpty, says(f, besides: .dishes), rest.count <= 6, !rest.isEmpty { return .likely(Self.best(rest, f)) }
        return .missing
    }

    private func shown(_ hits: [AskVisit], _ f: AskFilters) -> AskFound {
        let list = Self.sorted(hits, f)
        // Once per place: the visit that answers best.
        var seen = Set<String>(), each: [AskVisit] = []
        for v in list where seen.insert(v.placeId).inserted { each.append(v) }
        if each.count == 1 {
            let v = each[0]
            return .one(v, photoMayDiffer: v.hasPhoto && !f.dishes.isEmpty && v.dishes.count != 1)
        }
        return .several(Array(each.prefix(AskCount.most)), total: each.count)
    }

    private static func best(_ v: [AskVisit], _ f: AskFilters) -> [AskVisit] {
        var seen = Set<String>()
        return Array(sorted(v, f).filter { seen.insert($0.placeId).inserted }.prefix(3))
    }

    /// Favourites by how much they were loved; everything else, newest first.
    private static func sorted(_ v: [AskVisit], _ f: AskFilters) -> [AskVisit] {
        v.sorted { a, b in
            if f.verdict == "loved", a.rating != b.rating { return a.rating > b.rating }
            if f.verdict == "disliked", a.rating != b.rating { return a.rating < b.rating }
            return a.day != b.day ? a.day > b.day : a.id < b.id
        }
    }

    // MARK: Counting

    private static func isLater(_ a: AskVisit, _ b: AskVisit) -> Bool { a.day != b.day ? a.day > b.day : a.id > b.id }
    /// Never called with none.
    private static func latest(_ v: [AskVisit]) -> AskVisit { v.dropFirst().reduce(v[0]) { isLater($1, $0) ? $1 : $0 } }

    private func count(_ f: AskFilters, _ question: String) -> AskCount {
        let rest = visits.filter { fits($0, f, question, ignoring: [.dishes]) }
        let hits = f.dishes.isEmpty ? rest : rest.filter { had($0, f) }
        var c = AskCount()
        c.visits = hits.count
        c.places = Set(hits.map(\.placeId)).count
        /// Most first, then the one they were at last.
        func lines(_ key: (AskVisit) -> String, _ worth: (AskVisit) -> Int) {
            var all: [AskCount.Line] = []
            for (k, vs) in Dictionary(grouping: hits, by: key) where !k.isEmpty { all.append(.init(visit: Self.latest(vs), count: vs.map(worth).reduce(0, +))) }
            all.sort { a, b in a.count != b.count ? a.count > b.count : Self.isLater(a.visit, b.visit) }
            c.list = Array(all.prefix(AskCount.most))
        }
        if !f.dishes.isEmpty { c.unsaid = rest.filter { $0.dishes.isEmpty && !had($0, f) && couldHaveHad($0, f) }.count }
        func top(_ key: (AskVisit) -> String, _ worth: (AskVisit) -> Int) {
            let sums = Dictionary(hits.map { (key($0), worth($0)) }, uniquingKeysWith: +).filter { !$0.key.isEmpty }
            let order = sums.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            // A tie has no winner, and once is nobody's favourite.
            guard let a = order.first, a.value > 1, order.count < 2 || order[1].value < a.value else { return }
            c.top = a.key; c.topCount = a.value
        }
        switch f.measure {
        case .places: c.number = c.places; top(\.city) { _ in 1 }; lines(\.placeId) { _ in 1 }
        case .cities: c.number = Set(hits.map(\.city).filter { !$0.isEmpty }.map(Self.fold)).count; top(\.city) { _ in 1 }; lines({ Self.fold($0.city) }) { _ in 1 }
        case .countries: c.number = Set(hits.map(\.country).filter { !$0.isEmpty }.map { $0.uppercased() }).count; top({ countryNames($0.country).last ?? "" }) { _ in 1 }; lines({ $0.country.uppercased() }) { _ in 1 }
        case .money:
            let paid = hits.compactMap(\.paid)
            c.priced = paid.count
            let sums = Dictionary(grouping: paid) { $0.symbol.uppercased() }
            c.money = sums.map { AskVisit.Paid(symbol: $0.value[0].symbol, amount: $0.value.map(\.amount).reduce(0, +)) }
                .sorted { a, b in (sums[a.symbol.uppercased()]?.count ?? 0, a.symbol) > (sums[b.symbol.uppercased()]?.count ?? 0, b.symbol) }
            c.number = hits.count
            // Where most of it went, in the currency they pay in most.
            if let main = c.money.first {
                var all: [AskCount.Line] = []
                for vs in Dictionary(grouping: hits.filter { $0.paid?.symbol.uppercased() == main.symbol.uppercased() }, by: \.placeId).values {
                    all.append(.init(visit: Self.latest(vs), count: vs.count, paid: .init(symbol: main.symbol, amount: vs.compactMap { $0.paid?.amount }.reduce(0, +))))
                }
                all.sort { a, b in a.paid?.amount != b.paid?.amount ? (a.paid?.amount ?? 0) > (b.paid?.amount ?? 0) : Self.isLater(a.visit, b.visit) }
                c.list = Array(all.prefix(AskCount.most))
            }
        case .visits, .none:
            // Two lattes are two, but one note about a coffee is one.
            func many(_ v: AskVisit) -> Int { f.dishes.isEmpty ? 1 : max(1, v.dishes.filter { isDish($0.name, f) }.map(\.count).reduce(0, +)) }
            c.number = hits.map(many).reduce(0, +)
            top(\.name, many); lines(\.placeId, many)
        }
        return c
    }

    /// Where a visit that says nothing about the order could well have had it: a café for coffee, a bar for a cocktail.
    private func couldHaveHad(_ v: AskVisit, _ f: AskFilters) -> Bool {
        f.dishes.contains { d in Self.families.contains { $0.kind == v.kind && !$0.kind.isEmpty && Self.names($0, d) } }
    }

    // MARK: What to order

    private func order(_ f: AskFilters) -> AskFound {
        let there = visits.filter { !f.place.isEmpty && Self.sameName($0.name, f.place) }.sorted { $0.day > $1.day }
        guard let last = there.first else { return .neverBeen }
        var score: [String: (name: String, points: Double, last: String)] = [:]
        for v in there {
            for d in v.dishes {
                let k = Self.fold(d.name)
                guard !k.isEmpty else { continue }
                let p = Double(v.rating - 3) + (d.isStandout ? 3 : 0)
                let was = score[k]
                score[k] = (was?.name ?? d.name, (was?.points ?? 0) + p, max(was?.last ?? "", v.day))
            }
        }
        let list = score.values.sorted { $0.points != $1.points ? $0.points > $1.points : $0.last != $1.last ? $0.last > $1.last : $0.name < $1.name }
        return .order(last, best: list.filter { $0.points > 0 }.prefix(2).map(\.name), skip: list.filter { $0.points < 0 }.suffix(1).map(\.name))
    }

    // MARK: Does a visit fit?

    /// Every visit that fits, the dish included.
    func matching(_ f: AskFilters, _ question: String) -> [AskVisit] {
        visits.filter { fits($0, f, question, ignoring: []) && (f.dishes.isEmpty || had($0, f)) }
    }

    private enum Part { case dishes, vibes }

    /// The question says something other than this.
    private func says(_ f: AskFilters, besides p: Part) -> Bool {
        !f.place.isEmpty || !f.people.isEmpty || !f.where.isEmpty || !f.from.isEmpty || !f.to.isEmpty || f.month > 0 || !f.cuisines.isEmpty
            || (p != .dishes && !f.dishes.isEmpty) || (p != .vibes && !f.vibes.isEmpty)
    }

    private func fits(_ v: AskVisit, _ f: AskFilters, _ question: String, ignoring: Set<Part>) -> Bool {
        if f.kind != "any", v.kind != f.kind { return false }
        if !f.place.isEmpty, !Self.sameName(v.name, f.place) { return false }
        if !f.from.isEmpty, v.day < f.from { return false }
        if !f.to.isEmpty, v.day > f.to { return false }
        if f.month > 0, Int(v.day.dropFirst(5).prefix(2)) != f.month { return false }
        if f.verdict == "loved", v.rating < 4 { return false }
        if f.verdict == "disliked", v.rating > 2 { return false }
        if !f.people.allSatisfy({ p in
            let exact = chosen.filter { Self.fold($0.name) == Self.fold(p) }, meant = exact.isEmpty ? chosen.filter { Self.has($0.name, p) || Self.has(p, $0.name) } : exact
            return meant.isEmpty ? v.people.contains { Self.has($0, p) } || Self.has(v.note, p) : meant.contains { v.peopleIds.contains($0.id) }
        }) { return false }
        if !f.where.isEmpty, !isIn(v, f.where, question) { return false }
        if !f.cuisines.isEmpty, !f.cuisines.contains(where: { c in Self.has(v.cuisine, c) || Self.has(v.note, c) }) { return false }
        if !ignoring.contains(.vibes), !f.vibes.isEmpty,
           !f.vibes.contains(where: { w in v.vibes.contains { Self.has($0, w) } || Self.has(v.note, w) || Self.has(v.moment, w) || (AskSolo.isSolo(w) && v.vibes.contains { AskSolo.isSolo($0) }) }) { return false }
        return true
    }

    /// The server names a place in English; what's logged is in whatever language the maps gave.
    private func isIn(_ v: AskVisit, _ place: String, _ question: String) -> Bool {
        let named = [v.city, v.area] + countryNames(v.country)
        let asked = Self.otherNames(of: place) + [place]
        if named.contains(where: { n in !n.isEmpty && asked.contains { Self.fold(n) == Self.fold($0) || Self.has(n, $0) } }) { return true }
        // Asked in the diary's own words: "en Sevilla", "w Krakowie" won't match, "Kraków" will.
        return named.contains { n in Self.fold(n).count > 3 && Self.has(question, n) }
    }

    private func had(_ v: AskVisit, _ f: AskFilters) -> Bool {
        v.dishes.contains { isDish($0.name, f) } || (f.dishes + f.alsoCalled).contains { Self.has(v.note, $0) }
    }

    private func isDish(_ name: String, _ f: AskFilters) -> Bool {
        (f.dishes + f.alsoCalled).contains { d in
            Self.has(name, d) || Self.families.contains { fam in Self.names(fam, d) && fam.members.contains { Self.has(name, $0) } }
        }
    }

    // MARK: Words

    /// "Café" and "cafe", "Kraków" and "krakow": the same letters.
    static func fold(_ s: String) -> String {
        let plain = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "Ł", with: "l").lowercased()
        return plain.split { !($0.isLetter || $0.isNumber) }.joined(separator: " ")
    }
    /// The words are in there, each from its start: "negroni" is in "Negronis", "bar" isn't in "rhubarb". A plural finds its single.
    static func has(_ text: String, _ words: String) -> Bool {
        let hay = " " + fold(text), w = fold(words)
        guard !w.isEmpty, hay.count > 1 else { return false }
        if w.count <= 3 { return (hay + " ").contains(" " + w + " ") || (hay + " ").contains(" " + w + "s ") }
        if hay.contains(" " + w) { return true }
        for end in ["es", "s"] where w.count > 4 && w.hasSuffix(end) && !w.hasSuffix("ss") && hay.contains(" " + w.dropLast(end.count)) { return true }
        // Written without a space on one side: 雲吞麺 inside a longer name. Letters like these have no word starts.
        return w.unicodeScalars.contains { $0.value > 0x2E80 } && hay.contains(w)
    }
    /// The same place: one name starts with, or is, the other. "Odette" is "Odette Restaurant"; "Bar" isn't "Bar Snack".
    static func sameName(_ a: String, _ b: String) -> Bool {
        let x = strip(fold(a)), y = strip(fold(b))
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y || x.replacingOccurrences(of: " ", with: "") == y.replacingOccurrences(of: " ", with: "") { return true }
        let short = x.count < y.count ? x : y, long = x.count < y.count ? y : x
        return short.count >= 4 && !generic.contains(short) && (long.hasPrefix(short + " ") || (" " + long + " ").contains(" " + short + " "))
    }
    private static func strip(_ s: String) -> String { s.hasPrefix("the ") ? String(s.dropFirst(4)) : s }
    private static let generic: Set<String> = ["cafe", "coffee", "restaurant", "pizza", "pizzeria", "ramen", "bistro", "bakery", "kitchen", "grill", "house", "sushi"]

    /// Asking for "coffee" means a flat white too.
    private struct Family { let names: [String]; let kind: String; let members: [String] }
    private static let families = [
        Family(names: ["coffee", "cafe", "kawa"], kind: "cafe", members: ["latte", "flat white", "espresso", "cappuccino", "americano", "cortado", "macchiato", "mocha", "cold brew", "v60", "pour over", "filter", "piccolo", "long black", "kopi", "affogato", "cafe", "coffee", "kawa"]),
        Family(names: ["cocktail", "coctel", "koktajl", "drink"], kind: "bar", members: ["negroni", "martini", "margarita", "old fashioned", "spritz", "mojito", "daiquiri", "manhattan", "highball", "whisky sour", "whiskey sour", "sidecar", "paloma", "gimlet", "boulevardier", "cocktail", "coctel", "gin and tonic", "g t"]),
        Family(names: ["wine", "vino", "vinho", "wino"], kind: "bar", members: ["wine", "vino", "vinho", "riesling", "pinot", "chardonnay", "malbec", "rioja", "prosecco", "champagne", "sauvignon", "syrah", "shiraz", "merlot", "cava", "chablis", "barolo"]),
        Family(names: ["beer", "cerveza", "cerveja", "piwo"], kind: "bar", members: ["beer", "pint", "lager", "ipa", "stout", "pilsner", "pale ale", "guinness", "cerveza", "piwo"]),
        Family(names: ["tea", "te", "cha", "herbata"], kind: "", members: ["tea", "matcha", "karak", "chai", "oolong", "earl grey", "hojicha"]),
        Family(names: ["dessert", "postre", "sobremesa", "deser"], kind: "", members: ["tiramisu", "cake", "gelato", "ice cream", "cheesecake", "panna cotta", "creme brulee", "brownie", "sorbet", "souffle", "pudding", "tart", "baklava", "churro"]),
    ]
    private static func names(_ f: Family, _ dish: String) -> Bool {
        let d = fold(dish)
        return f.names.contains { d == $0 || d == $0 + "s" }
    }

    /// Whose kitchen makes it. Only used to say "it may have been one of these", never as an answer.
    private static func kitchens(for dish: String) -> [String] { cooks.filter { has(dish, $0.0) }.flatMap(\.1) }
    private static let cooks: [(String, [String])] = [
        ("ramen", ["japanese"]), ("sushi", ["japanese"]), ("udon", ["japanese"]), ("soba", ["japanese"]), ("tonkatsu", ["japanese"]), ("yakitori", ["japanese"]), ("omakase", ["japanese"]), ("gyoza", ["japanese"]),
        ("pizza", ["italian", "pizza"]), ("pasta", ["italian"]), ("carbonara", ["italian"]), ("risotto", ["italian"]), ("tiramisu", ["italian"]), ("lasagne", ["italian"]), ("lasagna", ["italian"]), ("gnocchi", ["italian"]), ("burrata", ["italian"]),
        ("hummus", ["lebanese", "middle eastern", "israeli", "turkish"]), ("falafel", ["lebanese", "middle eastern", "israeli", "egyptian"]), ("shawarma", ["lebanese", "middle eastern"]), ("manakish", ["lebanese", "middle eastern"]), ("tabbouleh", ["lebanese", "middle eastern"]), ("kebab", ["turkish", "middle eastern", "persian"]),
        ("taco", ["mexican"]), ("burrito", ["mexican"]), ("quesadilla", ["mexican"]), ("guacamole", ["mexican"]), ("ceviche", ["peruvian"]),
        ("pho", ["vietnamese"]), ("banh mi", ["vietnamese"]), ("pad thai", ["thai"]), ("tom yum", ["thai"]), ("green curry", ["thai"]), ("som tam", ["thai"]),
        ("curry", ["indian", "thai", "japanese"]), ("dosa", ["indian"]), ("biryani", ["indian", "pakistani"]), ("naan", ["indian"]), ("butter chicken", ["indian"]), ("tikka", ["indian"]),
        ("dim sum", ["chinese", "cantonese"]), ("dumpling", ["chinese"]), ("mapo tofu", ["chinese", "sichuan"]), ("peking duck", ["chinese"]), ("xiao long bao", ["chinese"]),
        ("bibimbap", ["korean"]), ("bulgogi", ["korean"]), ("kimchi", ["korean"]), ("paella", ["spanish"]), ("tapas", ["spanish"]), ("jamon", ["spanish"]), ("croquetas", ["spanish"]),
        ("laksa", ["malaysian", "singaporean", "peranakan"]), ("satay", ["malaysian", "indonesian", "singaporean"]), ("chicken rice", ["singaporean", "chinese"]), ("nasi lemak", ["malaysian"]), ("rendang", ["indonesian", "malaysian"]),
        ("steak", ["steak", "argentinian"]), ("burger", ["american", "burger"]), ("ribs", ["barbecue", "bbq", "american"]), ("pierogi", ["polish"]), ("zurek", ["polish"]), ("pastel de nata", ["portuguese"]), ("bacalhau", ["portuguese"]), ("souvlaki", ["greek"]), ("gyros", ["greek"]), ("moussaka", ["greek"]),
    ]

    /// Cities the maps name in their own language.
    private static let cityNames: [[String]] = [
        ["Lisbon", "Lisboa"], ["Porto", "Oporto"], ["Warsaw", "Warszawa"], ["Krakow", "Kraków", "Cracow"], ["Wroclaw", "Wrocław"], ["Rome", "Roma"], ["Milan", "Milano"], ["Florence", "Firenze"],
        ["Venice", "Venezia"], ["Naples", "Napoli"], ["Turin", "Torino"], ["Munich", "München"], ["Cologne", "Köln"], ["Vienna", "Wien"], ["Prague", "Praha"], ["Copenhagen", "København"], ["Seville", "Sevilla"],
        ["San Sebastian", "Donostia"], ["Geneva", "Genève"], ["Brussels", "Bruxelles", "Brussel"], ["Athens", "Athina", "Αθήνα"], ["Gothenburg", "Göteborg"], ["Bucharest", "București"], ["Mexico City", "Ciudad de México"],
        ["Tokyo", "東京", "東京都"], ["Osaka", "大阪", "大阪市"], ["Kyoto", "京都", "京都市"], ["Seoul", "서울", "서울특별시"], ["Bangkok", "กรุงเทพมหานคร", "Krung Thep Maha Nakhon"], ["Ho Chi Minh City", "Saigon"], ["Taipei", "台北", "臺北市"], ["Dubai", "دبي"],
        ["New York", "New York City", "NYC", "Manhattan", "Brooklyn"], ["United Kingdom", "UK", "England"], ["United States", "USA", "America"], ["United Arab Emirates", "UAE"],
    ]
    /// 東京都 is "Tokyo", for a phone that doesn't read Japanese. Nil when the list hasn't got it.
    static func english(_ city: String) -> String? { cityNames.first { $0.contains(city) }?.first }
    private static func otherNames(of place: String) -> [String] { cityNames.first { $0.contains { fold($0) == fold(place) } } ?? [] }
}

// MARK: - A table for one

/// "Somewhere good on my own tonight", in the app's languages, read on the phone.
enum AskSolo {
    /// The tag on a visit. Chili only offers it for restaurants.
    static let tag = "Solo"
    private static let phrases = ["on my own", "by myself", "alone", "table for one", "party of one", "just me tonight", "just for me",
                                  "a solas", "por mi cuenta", "mesa para uno", "mesa para una persona", "sozinho", "sozinha", "por minha conta", "mesa para um", "mesa para uma pessoa",
                                  "samotnie", "w pojedynke", "dla jednej osoby", "zjesc sam", "zjesc sama", "ide sam", "ide sama", "pojsc sam", "pojsc sama", "jestem sam", "jestem sama"]
    /// "Solo dinner" and "cenar solo en Madrid" are alone. "Solo cafés cerca" only wants cafés.
    private static let after: Set<String> = ["dinner", "dinners", "lunch", "breakfast", "brunch", "coffee", "drink", "drinks", "meal", "meals", "dining", "diner", "night", "tonight", "today", "table", "date", "spot", "trip", "in", "near", "esta", "hoy", "manana"]
    private static let before: Set<String> = ["comer", "cenar", "desayunar", "almorzar", "ir", "voy", "salir", "salgo", "estoy", "como", "ceno", "tomar", "beber", "eat", "eating", "dine", "dining", "go", "going", "went", "good", "travelling", "traveling"]

    static func asks(_ question: String) -> Bool {
        let flat = AskDiary.fold(question), padded = " " + flat + " "
        if phrases.contains(where: { padded.contains(" " + $0 + " ") }) { return true }
        let words = flat.split(separator: " ").map(String.init)
        return words.indices.contains { i in ["solo", "sola"].contains(words[i]) && (i == words.count - 1 || after.contains(words[i + 1]) || i > 0 && before.contains(words[i - 1])) }
    }
    static func isSolo(_ vibe: String) -> Bool { asks(vibe) }

    /// Somewhere of theirs to send them back to: where they've gone alone and loved it, else a place they love.
    struct Mine: Equatable {
        var visit: AskVisit
        /// Visits there tagged Solo, and whether every one of them was loved.
        var times: Int, allLoved: Bool
    }
    static func mine(_ d: AskDiary, _ f: AskFilters, question: String) -> Mine? {
        // Nothing they've logged can answer for a diet, and somewhere new isn't somewhere they've been.
        guard !f.isNew, f.price == "any", f.diets.isEmpty else { return nil }
        var g = f
        g.intent = .memory; g.vibes = f.vibes.filter { !isSolo($0) }; g.verdict = "any"; g.party = 0; g.from = ""; g.to = ""; g.month = 0; g.people = []
        let there = d.matching(g, question)
        var all: [Mine] = []
        for (_, vs) in Dictionary(grouping: there, by: \.placeId) {
            // Every visit to the place counts, not only the ones that match: the last verdict is the one that stands.
            let every = d.visits.filter { $0.placeId == vs[0].placeId }
            guard let last = every.max(by: { ($0.day, $0.id) < ($1.day, $1.id) }), last.rating >= 4 else { continue }
            let solo = every.filter { $0.vibes.contains { isSolo($0) } }
            all.append(Mine(visit: last, times: solo.count, allLoved: solo.allSatisfy { $0.rating >= 4 }))
        }
        return all.sorted { a, b in
            if (a.times > 0) != (b.times > 0) { return a.times > 0 }
            if a.visit.rating != b.visit.rating { return a.visit.rating > b.visit.rating }
            if a.times != b.times { return a.times > b.times }
            return a.visit.day != b.visit.day ? a.visit.day > b.visit.day : a.visit.id < b.visit.id
        }.first
    }
}

// MARK: - When the server can't be asked

/// Offline, or the month's AI allowance is spent: the simplest reading of the words, on the phone. It only has to pick the
/// right road; HistorySearch then matches the words themselves.
enum AskGuess {
    /// It's plainly about something they already did.
    static func remembers(_ q: String) -> Bool { ["last", "that", "did", "had", "was", "were", "went", "remember", "pasado", "aquel", "ese", "passado", "aquele", "ostatnio", "tamten"].contains { AskDiary.has(q, $0) } }
    private static let dinner = ["dinner", "lunch", "supper", "cena", "cenar", "almuerzo", "almorzar", "comida", "jantar", "almoco", "almocar", "kolacja", "kolacje", "obiad"]
    private static let partner = ["my wife", "my husband", "my partner", "my girlfriend", "my boyfriend", "mi mujer", "mi marido", "mi esposa", "mi esposo", "mi pareja", "mi novia", "mi novio", "minha mulher", "meu marido", "minha esposa", "minha namorada", "meu namorado", "o meu marido", "a minha mulher", "moja zona", "z zona", "z mezem", "z partnerem", "z partnerka"]
    private static func names(_ q: String, _ words: [String]) -> Bool { words.contains { AskDiary.has(q, $0) } }
    /// Going out, with nothing that says it's a memory: "dinner", "drinks with Sam". Somewhere to go when nothing logged fits.
    static func isOuting(_ q: String) -> Bool {
        !remembers(q) && names(q, dinner + ["breakfast", "brunch", "drinks", "coffee", "date", "eat", "food", "hungry", "birthday", "anniversary", "new year", "desayuno", "copas", "cafe", "cita", "comer", "cumpleanos", "aniversario", "nochevieja", "cafe da manha", "pequeno-almoco", "bebidas", "encontro", "aniversário", "ano novo", "réveillon", "sniadanie", "drinki", "kawa", "kawe", "randka", "randke", "urodziny", "rocznica", "rocznice", "sylwester", "sylwestra"])
    }
    /// "With my wife", right after places to go: the same outing, with company.
    static func isCompany(_ q: String) -> Bool {
        let w = AskDiary.fold(q).split(separator: " ").map(String.init)
        return w.count <= 6 && ["with", "for", "con", "para", "com", "z", "ze", "dla"].contains(w.first ?? "") && !remembers(q)
    }
    static let newYear = "New Year's Eve dinner"
    static func party(_ q: String) -> Int { names(q, partner) ? 2 : 0 }

    /// "Hi", "thanks" and the like: the whole message, not a word in it.
    static func isHello(_ q: String) -> Bool { ["hi", "hello", "hey", "hiya", "hi chili", "hello chili", "hey chili", "good morning", "good evening", "good afternoon", "hola", "buenas", "buenos dias", "ola", "bom dia", "boa noite", "oi", "czesc", "hej", "dzien dobry"].contains(AskDiary.fold(q)) }
    static func isThanks(_ q: String) -> Bool { ["thanks", "thank you", "thank you so much", "thanks a lot", "thx", "ty", "cheers", "great", "perfect", "nice", "ok", "okay", "cool", "gracias", "muchas gracias", "obrigado", "obrigada", "dzieki", "dziekuje"].contains(AskDiary.fold(q)) }

    static func intent(_ question: String) -> AskFilters.Intent {
        if isHello(question) || isThanks(question) { return .chat }
        func says(_ words: [String]) -> Bool { words.contains { AskDiary.has(question, $0) } }
        if says(["allergy", "allergic", "allergies", "safe for", "coeliac", "celiac", "pregnant", "alergia", "alérgico", "alérgica", "celíaco", "embarazada", "grávida", "alergię", "uczulenie", "ciąża"]) { return .safety }
        if says(["how many", "how much", "how often", "cuántos", "cuántas", "cuánto", "quantos", "quantas", "quanto", "ile"]) { return .count }
        if remembers(question) { return .memory }
        if says(["who", "quién", "quem", "kto"]) { return .friends }
        if says(["where", "need", "want", "looking for", "place to", "place for", "recommend", "suggest", "craving", "hungry", "necesito", "quiero", "busco", "recomienda", "recomiendame", "preciso", "quero", "procuro", "recomenda", "potrzebuje", "chce", "szukam", "polec", "near me", "nearby", "best", "somewhere", "tonight", "dónde", "cerca", "mejor", "algún sitio", "onde", "algum lugar", "gdzieś", "perto", "melhor", "gdzie", "blisko", "najlepszy", "najlepsza"]) { return .places }
        return .memory
    }

    /// Somewhere to go, as far as the words say it by themselves: the city, a café or a bar, and the dish.
    static func places(_ question: String) -> AskFilters {
        var f = AskFilters()
        f.intent = .places
        f.where = city(question)
        f.party = party(question)
        // What it's for, as far as the words say: enough that a dinner never gets a café.
        let isDinner = names(question, dinner), isNewYear = names(question, ["new year", "new years", "nochevieja", "ano novo", "reveillon", "passagem de ano", "sylwester", "sylwestra"])
        if isNewYear { f.occasion = newYear }
        else if names(question, ["birthday", "cumpleanos", "urodziny"]) { f.occasion = "birthday" }
        else if names(question, ["anniversary", "rocznica", "rocznice"]) { f.occasion = "anniversary" }
        let words = TripCities.fold(question).split(separator: " ").map(String.init)
        let dishes = ["ramen", "sushi", "pizza", "pasta", "burger", "burgers", "taco", "tacos", "curry", "laksa", "pho", "noodles", "falafel", "shawarma", "hummus", "paella", "gelato", "tiramisu", "croissant", "croissants", "matcha"]
        if let d = words.first(where: dishes.contains) { f.dishes = [d] }
        else if words.contains(where: ["coffee", "cafe", "cafes", "kawa", "kawe", "kawiarnia", "kawiarnie"].contains) { f.kind = "cafe" }
        else if words.contains(where: ["bar", "bars", "bares", "cocktail", "cocktails", "coctel", "cocteles", "drinks", "copas", "drinki", "koktajle"].contains) { f.kind = "bar" }
        if f.kind == "any", f.dishes.isEmpty, isDinner { f.kind = "restaurant" }
        return f
    }

    private static let into: Set<String> = ["in", "en", "em", "w", "we", "around", "near", "cerca", "perto", "kolo"]
    /// The city or country they named, or "" when it's wherever they are. Without it "Where should I eat in Rome" was answered
    /// with places around the person asking.
    static func city(_ question: String) -> String {
        let words = question.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "-") }.map(String.init)
        // One Chili knows, wherever it stands. "Nice" and "Bath" only after "in": "somewhere nice" isn't a city.
        let folded = words.map(TripCities.fold)
        // Cut the very way find(in:) cuts it, as its places in the sentence are looked up here.
        let flat = TripCities.fold(question).split(separator: " ").map(String.init)
        let here = ["near me", "near here", "nearby", "around here", "around me", "cerca de mi", "cerca de aqui", "aqui cerca", "perto de mim", "aqui perto", "blisko mnie", "w poblizu", "niedaleko"].contains { (" " + flat.joined(separator: " ") + " ").contains(" \($0) ") }
        let hits = TripCities.find(in: question)
        if let h = hits.last(where: { h in h.range.lowerBound > 0 && into.contains(flat[h.range.lowerBound - 1]) }) ?? (here ? nil : hits.last(where: \.sure)) { return h.city.name }
        for i in words.indices.dropLast() where into.contains(folded[i]) {
            // "In Italy": which city is asked next.
            for n in stride(from: min(3, words.count - i - 1), through: 1, by: -1) {
                let said = words[(i + 1)...(i + n)].joined(separator: " ")
                if let c = TripAsk.countryIn(said), TripAsk.countryIn(words[i + 1]) != nil || n > 1 { return Locale(identifier: "en").localizedString(forRegionCode: c) ?? said }
            }
            // A town it doesn't know, written as a name: "in Hallstatt".
            var name: [String] = []
            for w in words[(i + 1)...] { guard w.first?.isUppercase == true, w.count > 1, !days.contains(TripCities.fold(w)) else { break }; name.append(w) }
            if !name.isEmpty { return name.joined(separator: " ") }
        }
        return ""
    }
    private static let days: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
                                            "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "christmas", "ramadan", "easter"]
}
#endif
