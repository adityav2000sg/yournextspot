import Foundation

// MARK: - "I'm going to Italy next week. Make me a food trip." Pure, in the five languages Chili speaks.

struct TripAsk: Equatable {
    /// ISO code, when a country (or a city's country) was named.
    var country: String?
    var city: TripCity?
    var first: TripDay?
    var last: TripDay?
    /// "for 5 days" with no start: kept, so only the start is asked.
    var length: Int?
    var hasPlace: Bool { country != nil }
    var hasDates: Bool { first != nil && last != nil }

    static func read(_ text: String, today: TripDay, also: [TripCity] = []) -> TripAsk {
        var a = TripAsk()
        let hits = TripCities.find(in: text, also: also)
        // "Nice", "Bath" and "Split" count here: someone writing where they're going means the place, if nothing surer is said.
        if let c = countryIn(text) { a.country = c; a.city = hits.last { $0.city.country == c && $0.sure }?.city }
        else if let h = hits.last(where: \.sure) ?? hits.last { a.city = h.city; a.country = h.city.country }
        dates(text, today, &a)
        return a
    }

    // MARK: Countries

    private static let extra: [String: String] = ["uk": "GB", "england": "GB", "scotland": "GB", "wales": "GB", "britain": "GB", "great britain": "GB", "inglaterra": "GB", "escocia": "GB", "anglia": "GB", "anglii": "GB",
        "usa": "US", "us": "US", "the states": "US", "america": "US", "estados unidos": "US", "eua": "US", "stany": "US", "stanow": "US", "uae": "AE", "emirates": "AE", "emiratos": "AE", "holland": "NL", "holanda": "NL", "holandia": "NL", "holandii": "NL",
        "turkey": "TR", "turkiye": "TR", "korea": "KR", "south korea": "KR", "corea": "KR", "coreia": "KR", "czech republic": "CZ", "hong kong": "HK", "macau": "MO", "bali": "ID", "sicily": "IT", "sardinia": "IT", "tuscany": "IT", "sicilia": "IT", "toscana": "IT", "cerdena": "IT",
        // Polish names its countries differently after "do".
        "wloch": "IT", "wloszech": "IT", "wlochy": "IT", "hiszpanii": "ES", "portugalii": "PT", "francji": "FR", "niemiec": "DE", "grecji": "GR", "japonii": "JP", "turcji": "TR", "tajlandii": "TH", "chorwacji": "HR", "wietnamu": "VN", "meksyku": "MX", "indii": "IN", "chin": "CN", "maroka": "MA", "szwajcarii": "CH", "austrii": "AT", "belgii": "BE", "danii": "DK", "szwecji": "SE", "norwegii": "NO", "irlandii": "IE", "indonezji": "ID", "singapuru": "SG"]
    private static let countries: [String: String] = {
        var m: [String: String] = [:]
        for l in ["pl", "pt_PT", "pt_BR", "es", "en"] {
            let loc = Locale(identifier: l)
            for r in Locale.Region.isoRegions where r.identifier.count == 2 {
                if let n = loc.localizedString(forRegionCode: r.identifier) { m[TripCities.fold(n)] = r.identifier }
            }
        }
        // Small words that are countries in one language and something else in another.
        for w in ["oman", "chile", "peru", "cuba", "mali", "niger", "chad", "togo", "guam", "jersey", "iran"] where m[w] == nil { m[w] = nil }
        return m.merging(extra) { _, b in b }
    }()
    static func countryIn(_ text: String) -> String? {
        let w = TripCities.fold(text).split(separator: " ").map(String.init)
        for n in stride(from: 4, through: 1, by: -1) where w.count >= n {
            for i in 0...(w.count - n) {
                let s = w[i..<(i + n)].joined(separator: " ")
                // "us" is a country only in capitals: "find us somewhere".
                if s == "us", text.range(of: "\\b(US|U\\.S\\.)", options: .regularExpression) == nil { continue }
                if let c = countries[s] { return c }
            }
        }
        return nil
    }

    // MARK: Dates

    private static let months: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, all) in ["january jan enero ene janeiro styczen stycznia", "february feb febrero fevereiro fev luty lutego", "march mar marzo marco marzec marca", "april apr abril abr kwiecien kwietnia", "may mayo maio maj maja", "june jun junio junho czerwiec czerwca",
                         "july jul julio julho lipiec lipca", "august aug agosto ago sierpien sierpnia", "september sep sept septiembre setembro set wrzesien wrzesnia", "october oct octubre outubro out pazdziernik pazdziernika", "november nov noviembre novembro listopad listopada", "december dec diciembre dic dezembro dez grudzien grudnia"].enumerated() {
            for w in all.split(separator: " ") { m[String(w)] = i + 1 }
        }
        return m
    }()
    private static let weekdays: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, all) in ["sunday sun domingo niedziela niedziele", "monday mon lunes segunda poniedzialek", "tuesday tue tues martes terca wtorek", "wednesday wed miercoles quarta sroda srode", "thursday thu thurs jueves quinta czwartek", "friday fri viernes sexta piatek", "saturday sat sabado sobota sobote"].enumerated() {
            for w in all.split(separator: " ") { m[String(w)] = i + 1 }
        }
        return m
    }()
    private static let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "ten": 10, "un": 1, "una": 1, "uma": 1, "um": 1, "dos": 2, "dois": 2, "duas": 2, "tres": 3, "cuatro": 4, "quatro": 4, "cinco": 5, "dwa": 2, "trzy": 3, "cztery": 4, "piec": 5]

    private static func dates(_ text: String, _ today: TripDay, _ a: inout TripAsk) {
        let t = " " + TripCities.fold(text) + " "
        let w = t.split(separator: " ").map(String.init)
        func has(_ all: String...) -> Bool { all.contains { t.contains(" \($0) ") } }
        func num(_ s: String) -> Int? { Int(s.replacingOccurrences(of: "(st|nd|rd|th|o)$", with: "", options: .regularExpression)) ?? numbers[s] }

        // "for 5 days", "a week", "10 nights", "por una semana".
        for i in w.indices.dropLast() {
            guard let n = num(w[i]), n > 0, n < 60 else { continue }
            let u = w[i + 1]
            let before = i > 0 ? w[i - 1] : ""
            if ["in", "en", "em", "za", "dentro", "daqui"].contains(before) || (before == "de" && i > 1 && w[i - 2] == "dentro") {
                // "in 5 days", "in two weeks": when it starts.
                if ["day", "days", "dias", "dia", "dni"].contains(u) { a.first = today.adding(n) }
                if ["week", "weeks", "semana", "semanas", "tygodnie", "tydzien"].contains(u) { a.first = today.adding(n * 7) }
                continue
            }
            if ["day", "days", "dias", "dia", "dni"].contains(u) { a.length = n }
            if ["night", "nights", "noches", "noche", "noites", "noite", "noce", "nocy"].contains(u) { a.length = n + 1 }
            if ["week", "weeks", "semana", "semanas", "tygodnie", "tydzien"].contains(u) { a.length = n * 7 }
        }

        // Written days: "3 to 10 January", "Jan 3-10", "3 Jan to 2 Feb", "del 3 al 10 de enero".
        var found: [(d: Int, m: Int?, y: Int?)] = []
        for (i, x) in w.enumerated() {
            if let m = months[x] {
                // "may" and "mar" alone are words: a month here sits beside a number.
                let prev = i > 0 ? (["de", "of"].contains(w[i - 1]) && i > 1 ? w[i - 2] : w[i - 1]) : ""
                let next = i + 1 < w.count ? w[i + 1] : ""
                let year = w.dropFirst(i + 1).prefix(3).compactMap(Int.init).first { $0 > 2000 && $0 < 2100 }
                if num(prev) != nil, Int(prev.prefix(1)) != nil {
                    for k in found.indices where found[k].m == nil { found[k].m = m }
                    if let y = year { for k in found.indices { found[k].y = y } }
                } else if let d = num(next), Int(next.prefix(1)) != nil, d <= 31 {
                    found.append((d, m, year))
                }
            } else if Int(x.prefix(1)) != nil, let d = num(x), (1...31).contains(d), i + 1 >= w.count || !["day", "days", "dias", "dia", "dni", "night", "nights", "noches", "noites", "nocy", "noce", "week", "weeks", "semanas", "tygodnie", "people", "of"].contains(w[i + 1]) || (w[i + 1] == "of") {
                // The number already taken as "Jan 3".
                if i > 0, months[w[i - 1]] != nil, found.last?.d == d { continue }
                found.append((d, i > 0 ? nil : nil, nil))
            }
        }
        // "Jan 3-10": the second day borrows the first one's month.
        for k in found.indices where found[k].m == nil && k > 0 { found[k].m = found[k - 1].m; found[k].y = found[k - 1].y }
        let real = found.compactMap { f -> TripDay? in
            guard let m = f.m else { return nil }
            var d = TripDay(f.y ?? today.y, m, f.d)
            if f.y == nil, d < today.adding(-30) { d.y += 1 }
            return d
        }
        if let d = real.first {
            a.first = d
            if real.count > 1 { var l = real[1]; if l < d { l.y += 1 }; if d.days(to: l) <= 90 { a.last = l } }
        } else if a.first == nil {
            let monday = today.adding((9 - today.weekday) % 7 == 0 ? 7 : (9 - today.weekday) % 7)
            let saturday = today.adding((7 - today.weekday + 7) % 7)
            if has("next weekend", "proximo fim de semana", "proximo fin de semana", "przyszly weekend") { a.first = saturday.adding(7); a.last = a.first!.adding(1) }
            else if has("weekend", "fin de semana", "fim de semana", "finde") { a.first = today.weekday == 1 ? today : saturday; a.last = today.weekday == 1 ? today : saturday.adding(1) }
            else if has("next week", "la proxima semana", "proxima semana", "semana que viene", "semana que vem", "przyszlym tygodniu", "przyszly tydzien") { a.first = monday; if a.length == nil { a.last = monday.adding(6) } }
            else if has("tomorrow", "manana", "amanha", "jutro") { a.first = today.adding(1) }
            else if has("today", "hoy", "hoje", "dzis", "dzisiaj") { a.first = today }
            else if let day = w.compactMap({ weekdays[$0] }).first, !has("sun", "sat") {
                let ahead = (day - today.weekday + 7) % 7
                a.first = today.adding(ahead == 0 ? 7 : ahead)
            }
        }
        if let f = a.first, a.last == nil, let n = a.length { a.last = f.adding(n - 1) }
    }
}

// MARK: - What they already know of a country's food: every spot, in every city, each counted once.

struct TripTaste: Equatable {
    enum Level { case deep, some, taste, none }
    var level: Level = .none
    var count = 0
    var cities: [String] = []
    /// What they love most of it, best first.
    var dishes: [String] = []

    struct Had { var key: String; var name: String; var cuisine: String; var city: String; var verdict: Int; var loved: [String] = [] }

    /// Cuisine words per country, as Chili's own cuisine field writes them.
    static let cuisines: [String: [String]] = [
        "IT": ["italian", "pizza", "pasta", "sicilian", "roman", "neapolitan", "trattoria", "osteria"], "JP": ["japanese", "sushi", "ramen", "izakaya", "udon", "soba", "yakitori", "omakase", "tempura", "yakiniku"], "FR": ["french", "bistro francais", "brasserie", "crepes"],
        "ES": ["spanish", "tapas", "basque", "catalan", "paella"], "PT": ["portuguese"], "GR": ["greek"], "TR": ["turkish"], "MX": ["mexican", "tacos", "taqueria"], "IN": ["indian", "south indian", "north indian"], "TH": ["thai"], "VN": ["vietnamese", "pho", "banh mi"], "KR": ["korean", "korean bbq"],
        "CN": ["chinese", "sichuan", "cantonese", "dim sum", "hotpot", "hot pot", "dumplings"], "HK": ["cantonese", "dim sum", "chinese"], "TW": ["taiwanese"], "ID": ["indonesian", "balinese"], "MY": ["malaysian", "malay", "nyonya", "peranakan"], "SG": ["singaporean", "peranakan", "hawker"], "PH": ["filipino"],
        "LB": ["lebanese"], "AE": ["emirati"], "MA": ["moroccan"], "PE": ["peruvian"], "BR": ["brazilian", "churrascaria"], "AR": ["argentinian", "argentine"], "US": ["american", "burgers", "burger", "bbq", "barbecue", "southern"], "GB": ["british", "english", "fish and chips", "gastropub"], "DE": ["german"], "PL": ["polish"], "GE": ["georgian"], "ET": ["ethiopian"], "LK": ["sri lankan"], "PK": ["pakistani"],
    ]

    static func read(_ all: [Had], country: String) -> TripTaste {
        guard let words = cuisines[country] else { return TripTaste() }
        // One spot is one spot however often they've been; its best verdict counts.
        var spots: [String: Had] = [:]
        for h in all {
            let c = TripCities.fold(h.cuisine)
            guard words.contains(where: { c == $0 || " \(c) ".contains(" \($0) ") }) else { continue }
            if var o = spots[h.key] { o.verdict = max(o.verdict, h.verdict); o.loved += h.loved; spots[h.key] = o } else { spots[h.key] = h }
        }
        guard !spots.isEmpty else { return TripTaste() }
        let mine = Array(spots.values)
        var t = TripTaste(level: .taste, count: mine.count)
        let loved = mine.filter { $0.verdict >= 4 }.count
        t.level = mine.count >= 20 && loved * 2 > mine.count ? .deep : mine.count >= 5 ? .some : .taste
        let byCity = Dictionary(grouping: mine.filter { !$0.city.isEmpty }, by: \.city)
        t.cities = byCity.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
        var dishes: [String: (name: String, n: Int)] = [:]
        for d in mine.flatMap(\.loved) { dishes[TripCities.fold(d), default: (d, 0)].n += 1 }
        t.dishes = dishes.values.sorted { ($0.n, $1.name) > ($1.n, $0.name) }.map(\.name)
        return t
    }
}
