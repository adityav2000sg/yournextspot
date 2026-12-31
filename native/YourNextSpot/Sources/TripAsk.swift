import Foundation

// MARK: - "I'm going to Italy next week. Make me a food trip." Pure, in the five languages Chili speaks.

struct TripAsk: Equatable {
    /// ISO code, when a country (or a city's country) was named.
    var country: String?
    var city: TripCity?
    /// "Delhi and Mumbai": all of them, in the order said, when there's more than one in the country.
    var cities: [TripCity] = []
    /// "Instead of Milan".
    var instead: [TripCity] = []
    var first: TripDay?
    var last: TripDay?
    /// "for 5 days" with no start: kept, so only the start is asked.
    var length: Int?
    /// "In February", with no day: never a date. It's the month the dates open on, and which trips in the calendar count.
    var around: TripDay?
    /// "a day later", "two days earlier": days the whole trip moves by. Never a length.
    var shift: Int?
    /// "a day longer", "one more day", "home a day earlier": days added at the end, or taken off it.
    var grow: Int?
    /// "Delhi from the 2nd to the 14th, then Bombay till the 18th": the nights in each city, when they gave them.
    var nights: [Int] = []
    /// A word had to be guessed at ("Dheli"), or a number in it wasn't used: worth a second reading before it's believed.
    var unsure = false
    /// Cities they named in another country. A trip is one country, so these aren't in it, and that's said before it's made.
    var others: [TripCity] = []
    var hasPlace: Bool { country != nil }
    var hasDates: Bool { first != nil && last != nil }

    /// It says something a trip can be made or changed with.
    var says: Bool { hasPlace || first != nil || last != nil || around != nil || length != nil || shift != nil || grow != nil }
    /// Everything a trip starts with was said, and all of it was understood.
    var isClear: Bool { hasPlace && !unsure && (hasDates || first == nil && (around != nil || length != nil)) }

    /// What the server made of the same sentence (server/src/lib/askTrip.ts): a place misspelt or days said loosely.
    struct Said: Decodable {
        struct Stop: Decodable { var city, country, from, to: String; var nights: Int }
        var stops: [Stop], from, to: String, days: Int, month: String
    }
    /// Its reading, with what it left out filled in from this one, as long as that was sure of itself.
    func with(_ s: Said, today: TripDay) -> TripAsk {
        func day(_ t: String) -> TripDay? {
            let p = t.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 && (1...12).contains(p[1]) && (1...31).contains(p[2]) ? TripDay(p[0], p[1], p[2]) : nil
        }
        // One trip, one country: the first one they name.
        guard let country = s.stops.first?.country, country.count == 2 else { return self }
        var a = TripAsk(); a.country = country; a.instead = instead
        a.others = s.stops.filter { $0.country != country && !$0.city.isEmpty }.map { x in TripCities.named(x.city) ?? TripCity(name: x.city, country: x.country) }
        let stops = s.stops.filter { $0.country == country && !$0.city.isEmpty }
        let cities = stops.map { x in TripCities.named(x.city).flatMap { $0.country == country ? $0 : nil } ?? TripCity(name: x.city, country: country) }
        a.city = cities.last
        if Set(cities).count == cities.count, cities.count > 1 { a.cities = cities }
        a.first = day(s.from) ?? stops.first.flatMap { day($0.from) }
        a.last = day(s.to) ?? stops.last.flatMap { day($0.to) }
        if a.first == nil, a.last == nil, !unsure, self.country == country { a.first = first; a.last = last }
        if s.days > 0 { a.length = s.days }
        if let f = a.first, a.last == nil, let n = a.length { a.last = f.adding(n - 1) }
        if let f = a.first, let l = a.last, l < f || f < today.adding(-1) { a.first = nil; a.last = nil }
        if !a.cities.isEmpty {
            let n = stops.map { x in x.nights > 0 ? x.nights : day(x.from).flatMap { f in day(x.to).map { f.days(to: $0) } } ?? 0 }
            if n.allSatisfy({ $0 > 0 }) {
                let all = n.reduce(0, +)
                if let f = a.first, a.last == nil || f.days(to: a.last!) == all { a.nights = n; a.last = f.adding(all) } else if a.first == nil { a.nights = n; a.length = all + 1 }
            }
        }
        if a.first == nil { a.around = day(s.month + "-01").map { max($0, today.adding(1)) } ?? around }
        return a
    }

    /// "With 4 friends", "3 of us", "a group of 6": how many they are is never a day.
    private static func withoutHeads(_ s: String) -> String {
        let who = "friends?|people|persons?|ppl|pax|of us|of them|kids?|children|child|adults?|couples?|guests?|guys|girls|boys|mates|colleagues|coworkers|teens|toddlers|babies|amig[oa]s?|personas?|niñ[oa]s?|hij[oa]s?|adult[oa]s?|parejas?|compañer[oa]s|colegas|de nosotr[oa]s|pessoas?|crianças?|filh[oa]s?|casais|casal|de nós|os[oó]b[ay]?|os[oó]b|przyjaci[oó][lł]|przyjaciele|znajomych|znajomymi|dzieci|dziećmi|doros[lł]ych|doros[lł]e|pary|par|z nas"
        let kind = "(?:(?:close|good|old|small|little|young|other|more|buenos|grandes|bons|małych) )?"
        return s.replacingOccurrences(of: "(?i)(?<![0-9-])\\b[0-9]{1,2}(?:-[0-9]{1,2})? +(?=\(kind)(?:\(who))\\b)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)\\b((?:party|group|family|grupo|familia|família) (?:of|de)) +[0-9]{1,2}\\b(?! *-)", with: "$1", options: .regularExpression)
    }

    static func read(_ said: String, today: TripDay, also: [TripCity] = []) -> TripAsk {
        var a = TripAsk()
        let mended = mended(said), text = withoutHeads(mended)
        a.unsure = mended != said
        // A comma between two cities is an "and".
        let row = text.replacingOccurrences(of: "[,;&+/]", with: " and ", options: .regularExpression), all = TripCities.find(in: row, also: also)
        // Where they come from, and what it's instead of, isn't where they're going: "from Dubai to Milan". Alone, it's all there is.
        let going = all.filter { !isLeft(row, $0.range.lowerBound) }, hits = going.isEmpty ? all : going
        // "Nice", "Bath" and "Split" count here: someone writing where they're going means the place, if nothing surer is said.
        if let c = countryIn(text) { a.country = c; a.city = hits.last { $0.city.country == c && $0.sure }?.city }
        else if let h = hits.last(where: \.sure) ?? hits.last { a.city = h.city; a.country = h.city.country }
        // "Goa" is a word too, but not in "Goa and Mumbai".
        let words = TripCities.fold(row).split(separator: " ").map(String.init), joins: Set = ["and", "then", "y", "e", "i", "luego", "depois", "potem"]
        func listed(_ h: TripCities.Hit) -> Bool {
            // "Three nights in Rome, then two in Florence".
            let before = h.range.lowerBound > 0 ? words[h.range.lowerBound - 1] : "", next = h.range.upperBound < words.count ? words[h.range.upperBound] : ""
            if ["in", "to", "en", "a", "para", "em", "do", "w"].contains(before), next.isEmpty || joins.contains(next) || till.contains(next) || ["from", "for", "on", "the", "del", "de", "por", "od", "na"].contains(next) || next.first?.isNumber == true,
               hits.contains(where: { $0.sure && $0.city != h.city && $0.city.country == h.city.country }) { return true }
            return hits.contains { o in
                let gap = o.range.lowerBound >= h.range.upperBound ? h.range.upperBound..<o.range.lowerBound : o.range.upperBound..<max(o.range.upperBound, h.range.lowerBound)
                return o.city != h.city && (1...2).contains(gap.count) && gap.allSatisfy { joins.contains(words[$0]) }
            }
        }
        let named = hits.filter { ($0.sure || listed($0)) && $0.city.country == a.country }.map(\.city).reduce(into: [TripCity]()) { if !$0.contains($1) { $0.append($1) } }
        if named.count > 1 { a.cities = named }
        a.instead = all.filter { $0.sure && isLeft(row, $0.range.lowerBound, from: false) }.map(\.city)
        dates(text, today, &a)
        if a.cities.count > 1 { legs(row, a.cities, today, &a) }
        // "Rome from 3 to 6 March, then Paris till the 9th": the first country, on its own days.
        let every = hits.filter { $0.sure || listed($0) }.map(\.city).reduce(into: [TripCity]()) { if !$0.contains($1) { $0.append($1) } }
        if a.city != nil, every.contains(where: { $0.country != a.country }) {
            var b = a; b.nights = []
            legs(row, every, today, &b)
            if countryIn(text) == nil, b.nights.count == every.count {
                let mine = Array(every.prefix { $0.country == every[0].country }), n = Array(b.nights.prefix(mine.count))
                a.country = every[0].country; a.city = mine.last; a.cities = mine.count > 1 ? mine : []; a.nights = mine.count > 1 ? n : []
                a.first = b.first; a.last = b.first?.adding(n.reduce(0, +)); a.length = b.first == nil ? n.reduce(0, +) + 1 : nil; a.around = b.around
            }
            // Whose nights they are isn't clear: asked, not given to the wrong city.
            else if stay(TripCities.fold(written(row)).split(separator: " ").map(String.init)) != nil { a.length = nil; a.last = nil }
            a.others = every.filter { $0.country != a.country }
        }
        // Two dates are one stay. A third one, or a second that led nowhere, wasn't understood.
        let days = !a.others.isEmpty && a.first != nil && a.last != nil ? 0 : dated(TripCities.fold(written(row)).split(separator: " ").map(String.init)).count
        if days > (a.nights.isEmpty ? 2 : 2 * a.cities.count) || (days == 2 && a.first != nil && a.last == nil) { a.unsure = true }
        return a
    }

    // MARK: Spelling

    /// "Dheli", "Barselona", "Itlay": a word nobody knows, where a place would stand, is the one place it's a slip away from.
    static func mended(_ text: String) -> String {
        guard let r = try? NSRegularExpression(pattern: "[\\p{L}\\p{M}]+") else { return text }
        let marks: Set = ["to", "in", "and", "then", "from", "visit", "visiting", "at", "around", "via", "a", "en", "y", "e", "i", "para", "por", "luego", "depois", "em", "do", "w", "potem", "until", "till", "the", "or", "not"]
        var out = text, before = ""
        var swaps: [(Range<String.Index>, String)] = []
        let all = r.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        for (i, at) in all.enumerated() {
            let raw = String(text[at]), w = TripCities.fold(raw)
            defer { before = w }
            // First, after a word like "to", after a comma, or written with a capital.
            let gap = i == 0 ? "," : String(text[all[i - 1].upperBound..<at.lowerBound])
            guard i == 0 || marks.contains(before) || gap.contains(",") || raw.first?.isUppercase == true else { continue }
            guard w.count >= 4, !ordinary.contains(w), months[w] == nil, weekdays[w] == nil, countries[w] == nil, TripCities.named(w) == nil else { continue }
            // Part of a longer name: "York" in "New York".
            let next = i + 1 < all.count ? TripCities.fold(String(text[all[i + 1]])) : ""
            guard TripCities.find(in: "\(before) \(w)").allSatisfy({ $0.range.count < 2 }), TripCities.find(in: "\(w) \(next)").allSatisfy({ $0.range.count < 2 }) else { continue }
            if let p = nearest(w) { swaps.append((at, p)) }
        }
        for (at, p) in swaps.reversed() { out.replaceSubrange(at, with: p) }
        return out
    }
    /// One slip in a short name, two in a long one, and only when no other place is as close.
    private static func nearest(_ w: String) -> String? {
        let most = w.count >= 8 ? 2 : 1
        var best = most + 1, found = Set<String>(), name: String?
        for p in TripCities.words + countries.keys where p.count >= 4 && !p.contains(" ") && p.first == w.first && abs(p.count - w.count) <= most {
            // "Deli" and "Rome" are short enough that a letter more is another word, but not when it's a letter missing from five.
            if w.count == 4, p.count == 4 { continue }
            // The right letters in the wrong order are one slip: "Dheli".
            let d = w.sorted() == p.sorted() ? 1 : slips(Array(w), Array(p), most)
            guard d <= most else { continue }
            let of = TripCities.named(p)?.key ?? countries[p] ?? p
            if d < best { best = d; found = [of]; name = p } else if d == best { found.insert(of) }
        }
        return found.count == 1 ? name : nil
    }
    /// Letters added, left out, wrong or swapped with the one beside them.
    static func slips(_ a: [Character], _ b: [Character], _ most: Int) -> Int {
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        for i in 1...a.count { for j in 1...b.count {
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
        } }
        return d[a.count][b.count]
    }
    /// Words people do write there, a slip away from a place.
    private static let ordinary: Set<String> = Set(["make", "male", "food", "trip", "plan", "going", "then", "with", "week", "weeks", "weekend", "days", "some", "pairs", "pair", "part", "parts", "parties", "party", "porto", "ports", "port", "line", "lines", "love", "mind", "mine", "main", "many", "more", "most", "march", "beach", "best", "bars", "bar", "been", "about", "after", "again", "there", "their", "these", "those", "three", "where", "while", "want", "wants", "would", "could", "should", "please", "dinner", "lunch", "coffee", "drinks", "good", "nice", "great", "days", "night", "nights", "home", "house", "hotel", "friends", "friend", "family", "wife", "husband", "leave", "leaving", "land", "landing", "flying", "flight", "travel", "travelling", "visit", "somewhere", "back", "next", "last", "first", "start", "finish", "until", "till", "same", "other", "another", "chill", "chili", "chile", "china", "spin", "span", "polish", "french", "indian", "italian", "japanese", "spanish", "greek", "turkish", "german", "irish", "danish", "thai", "maybe", "only", "also", "just", "around", "early", "late", "later", "earlier", "longer", "shorter", "change", "cancel", "instead", "spend", "stay", "stop", "stops", "come", "came", "time", "work", "meet", "meeting", "city", "cities", "place", "places", "country", "holiday", "vacation", "birthday", "wedding", "conference", "mediados", "fines", "finales", "partir", "malaya", "manila", "lagos", "largo", "larga", "nada", "casa", "viaje", "viagem", "semana"]).union("adelante adora agora agustin alegria alemana alemanes amanda american americana americano americans americas analog angela apenas argentino argentinos armonia atacante atlantic australian australii austrian banku bare base based bases batch baths begin belas belgian bialorusi biologia biologii bomba bombas bomby botao boton braku brasileira brazylii brighter bulgarian buscan cade caido caio cair calar camada cambiado cameron campeoes canadians cansada cantar cardenal carioca caro carro carta casada casar casco catarina cechy chain channels chase chave child chino chiny chwile citar coaching colombiana colombiano colonial colonias colonies colores combo compares compras cono conto coracao corda core cores corey corke corki coroa correa corta crea creia criacao criativa cuban custo cyrus czech czegos czytania dana danca danie danza daria dever diana dinamica dnia dominicana dominion espada espalhar espanhol espanhola espanola estancia estranha exito farao filipino floresta fraca frances francesa francis franco game ganan ganar ganas ganha genera germans gracia grana greene guide habana harley haslem hawaiian hispanic hiszpanski homeland hungarian hungry indica indice indies indio indonesian iraku iraqi irmao israeli italiana italiano izraela japonesa jason jeden kanye karta kocha kogo kolory kong konia konto korean korei krajow krajowa labios lago largos latwo leche letnia libertad libertar limpa linia lubia lucha lucia macho macro madera madres maila mala malaysian malej males mami manana manera maple marka marta mata materia material materias maternal medico meters metre metres mexicano mialo mila milhao milho milo minal modelling moderna molina moneda morena multa napoleon niche niece niemiecki niemniej nigel nigerian noiva norwegian oposto pada paga pagar pais pakistani palacu palm palmas panorama para pares parish parks parto pary paula pisac pisal pisma pista pisza plague polaka polske polski polsko polsku poludnia ponto porco porno porta portao porte portu position positivo posto poznac praca pragne praia prasa prata prawa presence providence proviene province provinces queria quinto quiso quit quita quite recibe recipe reis reunioes reuniones rhode robienia roja rojas roman romantic romeo rompe rosa rosji rosna rozmawia rusa russa russian russians rusza sama samba samo scena semillas sencilla servir serviu settle shark siega sienta silna sinta sofa sofrendo solia soul spark spit stain staly stan stand stanowi stanowia stanowic stanu stark stary strain suelo suena surgiram susan syrian syrii taxas taxes tearing temas tenga tenis tetas texts tonta torno tune tuned turn ubrania ukrainian ukrainie ukrainy vence venia verano vergonha viana vieja viene vietnamese violencia wages wakes walks walls waves whales wiedzial".split(separator: " ").map(String.init))

    // MARK: Days in each city

    /// A day named in a run of words: which, and whether it's when they leave.
    private struct Day { var d: Int? = nil, m: Int? = nil, y: Int? = nil, weekday: Int? = nil, ends: Bool, at: Int }
    private static func dated(_ w: [String]) -> [Day] {
        var out: [Day] = []
        for i in w.indices {
            let before = i > 0 ? (["the", "el", "o", "il"].contains(w[i - 1]) && i > 1 ? w[i - 2] : w[i - 1]) : ""
            let ends = till.contains(before) || (["to", "al", "ao", "do", "and", "a"].contains(before) && !(out.last?.ends ?? true))
            if let k = weekdays[w[i]], w[i] != "sun", w[i] != "sat" { out.append(Day(weekday: k, ends: ends, at: i)); continue }
            guard let r = w[i].range(of: "^[0-9]{1,2}(st|nd|rd|th|o)?$", options: .regularExpression), !r.isEmpty, let d = Int(w[i].prefix { $0.isNumber }), (1...31).contains(d) else { continue }
            let next = i + 1 < w.count ? w[i + 1] : ""
            if lengths.contains(next) || ["am", "pm", "h", "people", "of", "personas", "pessoas", "osob", "friends", "adults", "kids"].contains(next) && !(next == "of" && i + 2 < w.count && months[w[i + 2]] != nil) { continue }
            let m = months[next] ?? (["de", "of"].contains(next) && i + 2 < w.count ? months[w[i + 2]] : nil) ?? (i > 0 ? months[w[i - 1]] : nil)
            out.append(Day(d: d, m: m, y: w.dropFirst(i + 1).prefix(3).compactMap(Int.init).first { $0 > 2000 && $0 < 2100 }, ends: ends, at: i))
        }
        return out
    }
    private static func stay(_ w: [String]) -> Int? {
        for i in w.indices.dropFirst() where lengths.contains(w[i]) {
            guard let n = Int(w[i - 1]) ?? numbers[w[i - 1]], n > 0, n < 60 else { continue }
            return ["week", "weeks", "semana", "semanas", "tydzien", "tygodnie", "tygodni"].contains(w[i]) ? n * 7 : n
        }
        return nil
    }
    /// Each city with the words beside it, before or after, and what those say about when. Only when every city has its own:
    /// "Milan and Rome, 10 to 16 March" is one stretch for both.
    private static func legs(_ row: String, _ cities: [TripCity], _ today: TripDay, _ a: inout TripAsk) {
        let w = TripCities.fold(written(row)).split(separator: " ").map(String.init), hits = TripCities.find(in: w.joined(separator: " "))
        let at = cities.compactMap { c in hits.first { $0.city == c }?.range }
        guard at.count == cities.count, zip(at, at.dropFirst()).allSatisfy({ $0.upperBound <= $1.lowerBound }) else { return }
        func says(_ s: [String]) -> Bool { !dated(s).isEmpty || stay(s) != nil }
        let after = at.indices.map { i in Array(w[at[i].upperBound..<(i + 1 < at.count ? at[i + 1].lowerBound : w.count)]) }
        let ahead = at.indices.map { i in Array(w[(i > 0 ? at[i - 1].upperBound : 0)..<at[i].lowerBound]) }
        /// "London for 3 nights, then Rome for 2": nights again.
        func again(_ p: [[String]], _ i: Int) -> Int? {
            guard i > 0, dated(p[i]).allSatisfy({ $0.m == nil && $0.weekday == nil }), stay(p[i]) == nil, stay(p[0]) != nil,
                  let k = p[i].firstIndex(where: { ["for", "por", "na", "durante"].contains($0) }), k + 1 < p[i].count,
                  k + 2 == p[i].count || ["and", "then", "y", "e", "i", "luego", "depois", "potem"].contains(p[i][k + 2]) else { return nil }
            return (Int(p[i][k + 1]) ?? numbers[p[i][k + 1]]).flatMap { (1...30).contains($0) ? $0 : nil }
        }
        let parts = ahead.allSatisfy(says) ? ahead : after.indices.allSatisfy({ says(after[$0]) || again(after, $0) != nil }) ? after : []
        guard !parts.isEmpty else { return }
        var from = a.first.map { min($0, today) } ?? today, nights: [Int] = [], first: TripDay?, cursor: TripDay?
        let named = parts.indices.map { again(parts, $0) == nil ? dated(parts[$0]) : [] }
        /// The next time that day comes round.
        func on(_ x: Day, _ i: Int) -> TripDay? {
            if let k = x.weekday { let n = (k - from.weekday + 7) % 7; return from.adding(n == 0 && (x.ends || from == today) ? 7 : n) }
            guard let d = x.d else { return nil }
            // A month said once goes for the days beside it.
            let m = x.m ?? named[i].first { $0.m != nil && $0.at > x.at }?.m ?? (cursor == nil ? named.dropFirst(i + 1).flatMap { $0 }.first { $0.m != nil }?.m : nil)
            var c = TripDay(x.y ?? from.y, m ?? from.m, 1)
            for _ in 0..<14 {
                let day = TripDay(c.y, c.m, d)
                if day >= from, day.adding(1).adding(-1) == day { return day }
                if m != nil { c.y += 1 } else { c.m += 1; if c.m > 12 { c.m = 1; c.y += 1 } }
            }
            return nil
        }
        for i in parts.indices {
            var start = cursor, end: TripDay?
            for x in named[i].prefix(2) {
                guard let d = on(x, i) else { return }
                if x.ends || (start != nil && named[i].count == 1 && d > start! && i > 0 && stay(parts[i]) == nil && !["on", "from"].contains(x.at > 0 ? parts[i][x.at - 1] : "")) || (x.at != named[i][0].at) { end = d } else { start = d }
                from = d
            }
            // A gap between two cities, or one on top of the other, isn't something to fill in.
            if let c = cursor, let s = start, s != c { return }
            // "Till Friday": from now, or from when they said.
            if i == 0, start == nil, let e = end, let f = a.first, f < e { start = f }
            if first == nil { first = start }
            if let s = start, let e = end { guard s < e, s.days(to: e) <= 90 else { return }; nights.append(s.days(to: e)); cursor = e; from = e }
            else if let n = stay(parts[i]) ?? again(parts, i) {
                // "Three days in Rome" at the end of a trip is two nights and the day home.
                let days = Set(again(parts, i) == nil ? parts[i] : parts[0]).isDisjoint(with: ["night", "nights", "noche", "noches", "noite", "noites", "noc", "noce", "nocy"])
                let k = max(1, i == parts.count - 1 && days ? n - 1 : n)
                nights.append(k); cursor = start.map { $0.adding(k) }; if let c = cursor { from = c }
            } else { return }
        }
        a.nights = nights; a.around = first == nil ? a.around : nil
        let n = nights.reduce(0, +)
        if let f = first ?? a.first { a.first = f; a.last = f.adding(n); a.length = nil } else { a.last = nil; a.length = n + 1 }
    }
    /// The word before the city says it's not one they're going to.
    private static func isLeft(_ text: String, _ i: Int, from: Bool = true) -> Bool {
        let w = TripCities.fold(text).split(separator: " ").map(String.init)
        if i >= 1, w.indices.contains(i), (from ? ["from", "desde", "zamiast", "not", "nao", "nie"] : ["zamiast", "not", "nao", "nie"]).contains(w[i - 1]) { return true }
        return i >= 2 && w.indices.contains(i) && ["instead of", "en vez de", "em vez de", "vez de", "lugar de"].contains(w[(i - 2)..<i].joined(separator: " "))
    }

    // MARK: Countries

    private static let extra: [String: String] = ["uk": "GB", "england": "GB", "scotland": "GB", "wales": "GB", "britain": "GB", "great britain": "GB", "inglaterra": "GB", "escocia": "GB", "anglia": "GB", "anglii": "GB",
        "usa": "US", "us": "US", "the states": "US", "america": "US", "estados unidos": "US", "eua": "US", "stany": "US", "stanow": "US", "uae": "AE", "emirates": "AE", "emiratos": "AE", "holland": "NL", "holanda": "NL", "holandia": "NL", "holandii": "NL",
        "turkey": "TR", "turkiye": "TR", "korea": "KR", "south korea": "KR", "corea": "KR", "coreia": "KR", "czech republic": "CZ", "hong kong": "HK", "macau": "MO", "bali": "ID", "sicily": "IT", "sardinia": "IT", "tuscany": "IT", "sicilia": "IT", "toscana": "IT", "cerdena": "IT", "puglia": "IT", "amalfi": "IT", "amalfi coast": "IT",
        "rajasthan": "IN", "kerala": "IN", "provence": "FR", "andalusia": "ES", "andalucia": "ES", "basque country": "ES", "algarve": "PT", "bavaria": "DE", "hokkaido": "JP", "california": "US", "texas": "US", "florida": "US", "hawaii": "US",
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
        for (i, all) in ["january jan enero ene janeiro styczen stycznia styczniu", "february feb febrero fevereiro fev luty lutego lutym", "march mar marzo marco marzec marca marcu", "april apr abril abr kwiecien kwietnia kwietniu", "may mayo maio maj maja maju", "june jun junio junho czerwiec czerwca czerwcu",
                         "july jul julio julho lipiec lipca lipcu", "august aug agosto ago sierpien sierpnia sierpniu", "september sep sept septiembre setembro set wrzesien wrzesnia wrzesniu", "october oct octubre outubro out pazdziernik pazdziernika pazdzierniku", "november nov noviembre novembro listopad listopada listopadzie", "december dec diciembre dic dezembro dez grudzien grudnia grudniu"].enumerated() {
            for w in all.split(separator: " ") { m[String(w)] = i + 1 }
        }
        return m
    }()
    private static let weekdays: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, all) in ["sunday sun domingo niedziela niedziele niedzieli", "monday mon lunes segunda poniedzialek poniedzialku", "tuesday tue tues martes terca wtorek wtorku", "wednesday wed miercoles quarta sroda srode srody", "thursday thu thurs jueves quinta czwartek czwartku", "friday fri viernes sexta piatek piatku", "saturday sat sabado sobota sobote soboty"].enumerated() {
            for w in all.split(separator: " ") { m[String(w)] = i + 1 }
        }
        return m
    }()
    private static let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "ten": 10, "un": 1, "una": 1, "uma": 1, "um": 1, "dos": 2, "dois": 2, "duas": 2, "tres": 3, "cuatro": 4, "quatro": 4, "cinco": 5, "dwa": 2, "trzy": 3, "cztery": 4, "piec": 5]

    private static let units = ["day": 1, "days": 1, "dia": 1, "dias": 1, "dzien": 1, "dni": 1, "week": 7, "weeks": 7, "semana": 7, "semanas": 7, "tydzien": 7, "tygodnie": 7, "tygodni": 7]
    /// What a day or a week is measured against: later, earlier, longer or shorter than the trip already is.
    /// Answers which words were spent on it, so they aren't read as a length or a date again.
    private static func relative(_ w: [String], _ a: inout TripAsk) -> Set<Int> {
        let ends: Set = ["end", "ends", "ending", "finish", "home", "return", "returning", "coming", "come", "stay", "until", "termina", "terminar", "acaba", "acabar", "vuelve", "volver", "vuelvo", "vuelta", "regreso", "regresa", "regresar", "volta", "voltar", "volto", "regressa", "regressar", "regresso", "koniec", "skoncz", "zakoncz", "konczy", "wroc", "wracam", "wracamy", "powrot"]
        let more: Set = ["more", "extra", "another", "additional", "mas", "otro", "otra", "mais", "outro", "outra", "dodatkowy", "dodatkowe", "wiecej"], fewer: Set = ["less", "fewer", "menos", "mniej"]
        let add: Set = ["add", "anade", "agrega", "adiciona", "acrescenta", "dodaj"], drop: Set = ["drop", "remove", "quita", "tira", "usun"]
        let on: Set = ["delay", "postpone", "push", "move", "shift", "retrasa", "retrasalo", "pospon", "aplaza", "atrasa", "adia", "przesun", "opoznij"], forward: Set = ["forward", "adelanta", "adelantalo", "antecipa", "adianta", "przyspiesz"]
        // "Three days, more coffee" asks for coffee, not for days.
        let after: Set = ["", "in", "at", "and", "or", "please", "to", "en", "y", "o", "por", "para", "em", "no", "na", "e", "w", "i", "albo", "prosze"]
        var spent = Set<Int>(), from = 0
        for i in w.indices {
            guard let unit = units[w[i]] else { continue }
            func at(_ k: Int) -> String { w.indices.contains(k) ? w[k] : "" }
            func count(_ s: String) -> Int? { s == "jeden" ? 1 : Int(s) ?? numbers[s] }
            let beside = more.contains(at(i - 1)) || fewer.contains(at(i - 1))
            let k = count(at(i - 1)) != nil ? i - 1 : beside && count(at(i - 2)) != nil ? i - 2 : i
            let n = (k < i ? count(w[k])! : 1) * unit
            // "More days" and "move the day" don't say how many.
            let bare = ["dzien", "tydzien"].contains(w[i]), counted = k < i || bare
            guard n > 0, n < 60, counted || ["day", "week", "dia", "semana"].contains(w[i]) else { continue }
            let word = beside ? at(i - 1) : at(k - 1), next = at(i + 1), then = at(i + 2)
            let before = Set(w[from..<max(from, k)]), out = ends.isDisjoint(with: before)
            var move: Int?, long: Int?
            if ["later", "despues", "depois", "pozniej"].contains(next) || (["mas", "mais"].contains(next) && then == "tarde") || (["after", "afterwards"].contains(next) && then.isEmpty) { move = n }
            else if ["earlier", "sooner", "early", "antes", "wczesniej"].contains(next) || (["mas", "mais"].contains(next) && ["temprano", "pronto", "cedo"].contains(then)) { move = -n }
            else if ["longer", "dluzej"].contains(next) || (more.contains(next) && after.contains(then)) || (next == "a" && then == "mais") { long = n }
            else if ["shorter", "krocej"].contains(next) || (fewer.contains(next) && after.contains(then)) || (next == "a" && then == "menos") { long = -n }
            else if counted, !forward.isDisjoint(with: before) || next == "forward" { move = -n }
            else if counted, !on.isDisjoint(with: before) { move = n }
            else if fewer.contains(word) || (counted && !drop.isDisjoint(with: before)) { long = -n }
            else if more.contains(word) || (counted && !add.isDisjoint(with: before)) { long = n }
            guard move != nil || long != nil else { continue }
            if let m = move { if out { a.shift = m } else { a.grow = m } } else { a.grow = long }
            spent.formUnion([k, i]); from = i + 1
        }
        return spent
    }

    private static let lengths: Set = ["day", "days", "dia", "dias", "dni", "dzien", "night", "nights", "noche", "noches", "noite", "noites", "noc", "noce", "nocy", "week", "weeks", "semana", "semanas", "tydzien", "tygodnie", "tygodni"]
    /// "May", "mar" and "Marco" are words and names too: those need an "in" before them. "February" doesn't, only not "with April".
    private static func bare(_ x: String, after prev: String) -> Bool {
        let into: Set = ["in", "during", "this", "next", "early", "mid", "middle", "late", "end", "beginning", "start", "around", "until", "to", "for", "en", "durante", "este", "proximo", "principios", "mediados", "finales", "fines", "para", "em", "neste", "inicio", "meados", "final", "fim", "w", "we", "na", "poczatek", "poczatku", "polowie", "koniec", "koncu"]
        return into.contains(prev) || (x.count > 3 && !["marco", "marca", "mayo", "julio"].contains(x) && !["with", "con", "com", "z", "and", "y", "e", "i"].contains(prev))
    }
    /// The month itself, or what's left of it: "late March" opens on the 21st. One that has gone by is next year's.
    private static func month(_ m: Int, _ year: Int?, _ w: [String], _ i: Int, _ today: TripDay) -> TripDay {
        let near = Set(w[max(0, i - 3)..<i])
        let d = !near.isDisjoint(with: ["late", "end", "finales", "fines", "final", "fim", "koniec", "koncu"]) ? 21 : !near.isDisjoint(with: ["mid", "middle", "mediados", "meados", "polowie"]) ? 11 : 1
        let on = TripDay(year ?? (m < today.m ? today.y + 1 : today.y), m, d)
        return on > today ? on : today.adding(1)
    }

    /// "12/1" is the first of December only where people write the month first.
    static var monthFirst = Locale.current.region?.identifier == "US"
    /// "12/1/2027", "15/1" and "2027-01-12" as words the rest can read: "12 january 2027".
    private static func written(_ text: String) -> String {
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        var out = text
        func swap(_ pattern: String, _ make: ([String]) -> String?) {
            guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            for m in r.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed() {
                let bits = (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: out).map { String(out[$0]) } ?? "" }
                if let s = make(bits), let all = Range(m.range, in: out) { out.replaceSubrange(all, with: s) }
            }
        }
        func say(_ d: Int?, _ m: Int?, _ y: String) -> String? {
            guard let d, let m, (1...31).contains(d), (1...12).contains(m) else { return nil }
            return "\(d) \(names[m - 1])" + (y.isEmpty ? "" : " " + (y.count == 2 ? "20" + y : y)) + " "
        }
        swap("\\b(20\\d\\d)-(\\d{1,2})-(\\d{1,2})\\b") { say(Int($0[2]), Int($0[1]), $0[0]) }
        // Not "24/7", and not "2/3 people".
        swap("\\b(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?\\b(?!/|\\s*(?:people|person|of|personas|pessoas|osob))") { b in
            guard (b[0], b[1]) != ("24", "7") else { return nil }
            let x = Int(b[0]), y = Int(b[1])
            return monthFirst ? say(y, x, b[2]) ?? say(x, y, b[2]) : say(x, y, b[2]) ?? say(y, x, b[2])
        }
        swap("\\b(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})\\b") { say(Int($0[0]), Int($0[1]), $0[2]) }
        return out
    }
    private static let till: Set = ["until", "till", "til", "through", "thru", "hasta", "ate"]
    /// "from the 5th to the 9th", "del 5 al 9", with no month: the next time those days come round.
    private static func daysAlone(_ w: [String], _ today: TripDay) -> (TripDay, TripDay?)? {
        func day(_ i: Int) -> Int? {
            guard w.indices.contains(i), let r = w[i].range(of: "^[0-9]{1,2}(st|nd|rd|th)?$", options: .regularExpression), !r.isEmpty, let d = Int(w[i].prefix { $0.isNumber }), (1...31).contains(d) else { return nil }
            // A clock, a party, a price or a street.
            let next = i + 1 < w.count ? w[i + 1] : ""
            return ["am", "pm", "people", "of", "floor", "street", "avenue", "ave", "st", "anniversary", "birthday", "time", "personas", "pessoas", "osob", "h"].contains(next) || lengths.contains(next) ? nil : d
        }
        func next(_ d: Int, _ from: TripDay) -> TripDay? {
            var y = from.y, m = from.m
            for _ in 0..<3 {
                let on = TripDay(y, m, d)
                // The 31st waits for a month that has one.
                if on >= from, on.adding(1).adding(-1) == on { return on }
                m += 1; if m > 12 { m = 1; y += 1 }
            }
            return nil
        }
        func ordinal(_ i: Int) -> Bool { w[i].range(of: "[a-z]$", options: .regularExpression) != nil }
        for i in w.indices {
            guard let d = day(i) else { continue }
            var j = i + 1
            if j < w.count, ["to", "and", "al", "a", "ao", "do"].contains(w[j]) || till.contains(w[j]) {
                let joint = w[j]; j += 1
                if j < w.count, ["the", "el", "o"].contains(w[j]) { j += 1 }
                let opens = i > 0 && (["from", "del", "de", "od"].contains(w[i - 1]) || (["the", "el", "o"].contains(w[i - 1]) && i > 1 && ["from", "de", "desde"].contains(w[i - 2])))
                if let e = day(j), ordinal(i) || ordinal(j) || (opens && joint != "and"), let a = next(d, today), let b = next(e, a), a.days(to: b) <= 60 { return (a, b) }
            }
            // "5th-9th"
            if ordinal(i), let e = day(i + 1), ordinal(i + 1), let a = next(d, today), let b = next(e, a), a.days(to: b) <= 60 { return (a, b) }
            if ordinal(i), i > 0, ["the", "el", "o"].contains(w[i - 1]), let a = next(d, today) { return (a, nil) }
        }
        return nil
    }

    private static func dates(_ said: String, _ today: TripDay, _ a: inout TripAsk) {
        let text = written(said)
        let t = " " + TripCities.fold(text) + " "
        let w = t.split(separator: " ").map(String.init)
        func has(_ all: String...) -> Bool { all.contains { t.contains(" \($0) ") } }
        func num(_ s: String) -> Int? { Int(s.replacingOccurrences(of: "(st|nd|rd|th|o)$", with: "", options: .regularExpression)) ?? numbers[s] }

        let spent = relative(w, &a)
        // "for 5 days", "a week", "10 nights", "por una semana".
        for i in w.indices.dropLast() where !spent.contains(i + 1) {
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
        for (i, x) in w.enumerated() where !spent.contains(i) {
            if let m = months[x] {
                // "may" and "mar" alone are words: a month here sits beside a number.
                let prev = i > 0 ? (["de", "of"].contains(w[i - 1]) && i > 1 ? w[i - 2] : w[i - 1]) : ""
                let next = i + 1 < w.count ? w[i + 1] : ""
                let year = w.dropFirst(i + 1).prefix(3).compactMap(Int.init).first { $0 > 2000 && $0 < 2100 }
                if num(prev) != nil, Int(prev.prefix(1)) != nil {
                    for k in found.indices where found[k].m == nil { found[k].m = m }
                    if let y = year { for k in found.indices { found[k].y = y } }
                } else if let d = num(next), Int(next.prefix(1)) != nil, d <= 31, i + 2 >= w.count || !lengths.contains(w[i + 2]) {
                    found.append((d, m, year))
                } else if a.around == nil, bare(x, after: prev), i > 0 || !next.isEmpty {
                    a.around = month(m, year, w, i, today)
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
        // "Until 5 January", "until Sunday": they're there already, or go now.
        let ends = w.indices.contains { i in till.contains(w[i]) && (i + 1 < w.count) && { let n = ["the", "el", "o"].contains(w[i + 1]) && i + 2 < w.count ? w[i + 2] : w[i + 1]; return num(n) != nil || months[n] != nil }() }
        let onDays = w.indices.filter { weekdays[w[$0]] != nil }
        // "Friday to Sunday": two days of the week, with only a small word between them.
        let span: (Int, Int)? = zip(onDays, onDays.dropFirst()).first { i, j in j - i == 1 || (j - i == 2 && (["to", "a", "al", "ao", "do", "and", "y", "e", "i"].contains(w[i + 1]) || till.contains(w[i + 1]))) }.map { ($0, $1) }
        if let d = real.first, real.count == 1, ends, a.length == nil, d >= today {
            a.first = today; a.last = d
        } else if let d = real.first {
            a.first = d
            if real.count > 1 { var l = real[1]; if l < d { l.y += 1 }; if d.days(to: l) <= 90 { a.last = l } }
        } else if a.first == nil {
            let monday = today.adding((9 - today.weekday) % 7 == 0 ? 7 : (9 - today.weekday) % 7)
            let saturday = today.adding((7 - today.weekday + 7) % 7)
            if has("next weekend", "proximo fim de semana", "proximo fin de semana", "przyszly weekend") { a.first = saturday.adding(7); a.last = a.first!.adding(1) }
            else if has("weekend", "fin de semana", "fim de semana", "finde") { a.first = today.weekday == 1 ? today : saturday; a.last = today.weekday == 1 ? today : saturday.adding(1) }
            else if has("next week", "la proxima semana", "proxima semana", "semana que viene", "semana que vem", "przyszlym tygodniu", "przyszly tydzien") { a.first = monday; if a.length == nil { a.last = monday.adding(6) } }
            else if has("tomorrow", "manana", "amanha", "jutro") { a.first = today.adding(1) }
            else if has("today", "hoy", "hoje", "dzis", "dzisiaj", "tonight", "this evening", "right now", "here now", "esta noche", "esta noite", "ahora", "agora", "teraz") {
                a.first = today
                // "Tonight until Sunday", "in Rome right now, leaving Sunday".
                if a.length == nil, onDays.count == 1, let day = weekdays[w[onDays[0]]] { a.last = today.adding((day - today.weekday + 7) % 7 == 0 ? 7 : (day - today.weekday + 7) % 7) }
            }
            else if let (i, j) = span, let from = weekdays[w[i]], let to = weekdays[w[j]], from != to {
                let ahead = (from - today.weekday + 7) % 7
                a.first = today.adding(ahead); a.last = a.first!.adding((to - from + 7) % 7)
            }
            else if let i = onDays.first, i > 0, till.contains(w[i - 1]), let day = weekdays[w[i]], a.length == nil {
                let ahead = (day - today.weekday + 7) % 7
                a.first = today; a.last = today.adding(ahead == 0 ? 7 : ahead)
            }
            else if let (from, to) = daysAlone(w, today) { a.first = from; a.last = to }
            else if let day = w.compactMap({ weekdays[$0] }).first, !has("sun", "sat") {
                let ahead = (day - today.weekday + 7) % 7
                a.first = today.adding(ahead == 0 ? 7 : ahead)
            }
        }
        if a.around == nil, has("next month", "proximo mes", "mes que viene", "mes que entra", "mes que vem", "mes seguinte", "przyszlym miesiacu", "przyszly miesiac", "nastepnym miesiacu") { a.around = today.m == 12 ? TripDay(today.y + 1, 1, 1) : TripDay(today.y, today.m + 1, 1) }
        if a.first != nil { a.around = nil }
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
