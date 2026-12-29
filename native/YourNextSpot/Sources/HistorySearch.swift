import SwiftUI

// MARK: - Search your own history: what you had, what you wrote, who came, the city and the vibe. On the phone, instant.

enum HistorySearch {
    struct Hit: Identifiable {
        let visit: Visit
        /// Why it matched, as a short line: "Had the laksa", "With Priya", "Date night".
        let why: String
        var id: String { visit.id }
    }

    /// Every visit the words find, newest first, each once. The first thing that matched explains it.
    @MainActor
    static func find(_ raw: String, in store: Store, kind: Experience? = nil, skipping places: Set<String> = []) -> [Hit] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        let names = Dictionary(store.friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let matched = matching(q, store.visits.filter { kind == nil || $0.place.experience == kind }, names: names)
        let plain = PlainQuery(q)
        var out: [Hit] = [], seen = Set<String>()
        for v in matched where !places.contains(v.place.id) && seen.insert(v.id).inserted {
            out.append(Hit(visit: v, why: reason(v, q, names) ?? why(v, plain, names)))
        }
        return out
    }

    /// The visits some words find: the exact phrase first, then every word of it anywhere on the visit ("that ramen in
    /// Tokyo", "the bar with Sam", "cocktails last month"), and only if that finds none, what the words hint at.
    static func matching(_ raw: String, _ visits: [Visit], names: [String: String]) -> [Visit] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return visits }
        let exact = visits.filter { $0.place.name.localizedCaseInsensitiveContains(q) || SpotNames.sounds($0.place.name, like: q) || reason($0, q, names) != nil
            || $0.place.cuisine.localizedCaseInsensitiveContains(q) }
        let plain = PlainQuery(q)
        // One plain word that already found something: that's the answer.
        if !exact.isEmpty, plain.isOneWord { return exact }
        guard !plain.isEmpty else { return exact }
        let inTime = visits.filter(plain.inTime).map { ($0, PlainQuery.haystack($0, names)) }
        var found = inTime.filter { plain.matches($0.0, $0.1, hints: false) }.map(\.0)
        if found.isEmpty { found = inTime.filter { plain.matches($0.0, $0.1, hints: true) }.map(\.0) }
        guard !exact.isEmpty else { return found }
        let ids = Set(exact.map(\.id)).union(found.map(\.id))
        return visits.filter { ids.contains($0.id) }
    }

    /// Why a several-word search found it: the two best reasons, or what and where it was.
    private static func why(_ v: Visit, _ q: PlainQuery, _ names: [String: String]) -> String {
        var lines: [String] = []
        for w in q.words {
            if let r = reason(v, w, names), !lines.contains(r) { lines.append(r) }
            if lines.count == 2 { break }
        }
        return lines.isEmpty ? v.place.subtitle.ifEmpty(loc(v.place.experience.single)) : lines.joined(separator: " · ")
    }

    private static func reason(_ v: Visit, _ q: String, _ names: [String: String]) -> String? {
        func has(_ s: String) -> Bool { s.localizedCaseInsensitiveContains(q) }
        if let d = v.orderItems.first(where: { has($0.name) }) { return String(localized: "Had \(d.name)") }
        if let o = v.order, has(o) { return String(localized: "Had \(o)") }
        let friends = v.withIds.compactMap { names[$0] } + v.with
        if let f = friends.first(where: has) { return String(localized: "With \(f)") }
        if let w = v.vibes.first(where: has) { return loc(w) }
        if has(v.note) { return "\u{201C}\(snippet(v.note, around: q))\u{201D}" }
        for (k, a) in v.answers where k != "dishes" && k != "order" && has(a) { return snippet(a, around: q) }
        let city = v.place.cityKey
        if has(city) || has(v.place.city) || has(v.place.country) { return String(localized: "In \(loc(city))") }
        if has(v.place.area) { return String(localized: "In \(v.place.area)") }
        return nil
    }

    /// A few words either side of the match, so a long note still shows why it came up.
    private static func snippet(_ text: String, around q: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > 60, let r = flat.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) else { return flat }
        let start = flat.index(r.lowerBound, offsetBy: -24, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(r.upperBound, offsetBy: 30, limitedBy: flat.endIndex) ?? flat.endIndex
        return (start == flat.startIndex ? "" : "…") + flat[start..<end].trimmingCharacters(in: .whitespaces) + (end == flat.endIndex ? "" : "…")
    }
}

/// One of your visits in search: its photo, the place, when, and why it came up.
struct HistoryHitRow: View {
    let hit: HistorySearch.Hit
    var body: some View {
        let v = hit.visit
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                VisitPhoto(visit: v, corner: 12).frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(v.place.name).font(Typo.headline).foregroundStyle(.primary).lineLimit(4).minimumScaleFactor(0.75)
                    Text([v.date, loc(v.place.cityKey)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                    Text(hit.why).font(Typo.caption.weight(.medium)).foregroundStyle(Ember.kicker).lineLimit(1)
                }
                Spacer(minLength: 0)
                VisitFaces(visit: v, size: 22, ring: Theme.ground)
                RatingMark(rating: v.rating, size: 16)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Hairline().padding(.leading, 16)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Plain words: "that ramen in Tokyo", "the bar with Sam", "cocktails last month". No AI, all on the phone.

struct PlainQuery {
    /// What's left once the filler and the dates are out.
    private(set) var words: [String] = []
    private var range: DateInterval?
    /// "in March" with no year: any March.
    private var month: Int?
    private let count: Int
    var isEmpty: Bool { words.isEmpty && range == nil && month == nil }
    var isOneWord: Bool { count == 1 }

    private static let filler: Set<String> = ["that", "the", "a", "an", "this", "place", "places", "spot", "spots", "with", "in", "at", "from", "my", "i", "we",
        "had", "have", "went", "go", "to", "for", "of", "and", "where", "which", "what", "when", "was", "were", "is", "did", "ate", "eat", "drank", "got", "me",
        "one", "some", "near", "around", "on", "last", "us", "our", "been", "visit", "visits", "it", "by", "really", "good", "nice", "time", "ago",
        // Spanish, Portuguese, Polish
        "el", "la", "los", "las", "un", "una", "ese", "esa", "aquel", "aquella", "con", "en", "de", "del", "al", "y", "donde", "que", "fui", "fuimos", "mi", "sitio", "pasado", "pasada",
        "o", "os", "as", "um", "uma", "aquele", "aquela", "esse", "essa", "com", "em", "no", "na", "nos", "nas", "do", "da", "dos", "das", "e", "onde", "meu", "minha", "lugar", "passado", "passada",
        "ten", "ta", "to", "tamten", "tamta", "z", "ze", "w", "we", "na", "i", "gdzie", "moj", "moja", "miejsce", "zeszly", "zeszlym", "zeszla", "ubiegly", "ubieglym"]
    /// Words that name a kind of spot.
    private static let kinds: [String: Experience] = ["bar": .bar, "pub": .bar, "taproom": .bar, "cafe": .coffee, "coffee": .coffee, "bakery": .coffee,
                                                      "restaurant": .restaurant, "diner": .restaurant, "eatery": .restaurant,
                                                      "cafeteria": .coffee, "kawiarnia": .coffee, "kawiarni": .coffee, "restaurante": .restaurant, "restauracja": .restaurant,
                                                      "restauracji": .restaurant, "barze": .bar, "baru": .bar]
    /// Looser: used only when nothing says the word itself.
    private static let kindHints: [String: Experience] = ["cocktail": .bar, "wine": .bar, "beer": .bar, "pint": .bar, "negroni": .bar, "drinks": .bar, "latte": .coffee,
        "espresso": .coffee, "matcha": .coffee, "flat": .coffee, "croissant": .coffee, "lunch": .restaurant, "dinner": .restaurant,
        "cena": .restaurant, "almuerzo": .restaurant, "comida": .restaurant, "jantar": .restaurant, "almoco": .restaurant, "kolacja": .restaurant, "obiad": .restaurant,
        "copa": .bar, "copas": .bar, "vino": .bar, "vinho": .bar, "cerveza": .bar, "cerveja": .bar, "wino": .bar, "piwo": .bar, "drink": .bar, "kawa": .coffee]
    private static let cuisineHints: [String: String] = ["ramen": "japanese", "sushi": "japanese", "udon": "japanese", "izakaya": "japanese", "omakase": "japanese", "yakitori": "japanese",
        "pizza": "italian", "pasta": "italian", "taco": "mexican", "burrito": "mexican", "pho": "vietnamese", "banh": "vietnamese", "curry": "indian", "dosa": "indian", "biryani": "indian",
        "dim": "chinese", "dumpling": "chinese", "noodle": "chinese", "bulgogi": "korean", "bbq": "korean", "paella": "spanish", "tapas": "spanish", "burger": "american", "steak": "steak",
        "shawarma": "middle eastern", "kebab": "turkish", "laksa": "malaysian", "satay": "indonesian"]

    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current).replacingOccurrences(of: "ł", with: "l") }
    private static func split(_ s: String) -> [String] {
        fold(s).replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "\u{2019}s", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    /// Month names in English and the phone's language, full and short ("may" counts: it's rarely anything else here).
    private static let months: [String: Int] = {
        var out: [String: Int] = [:]
        for id in ["en_US_POSIX", Locale.current.identifier] {
            let f = DateFormatter(); f.locale = Locale(identifier: id)
            for names in [f.monthSymbols, f.standaloneMonthSymbols, f.shortMonthSymbols] {
                for (i, n) in (names ?? []).enumerated() { let k = fold(n).trimmingCharacters(in: .punctuationCharacters); if k.count >= 3 { out[k] = i + 1 } }
            }
        }
        out["sept"] = 9
        return out
    }()

    init(_ raw: String, now: Date = .now, calendar cal: Calendar = .current) {
        var t = Self.split(raw)
        count = t.count
        func span(_ unit: Calendar.Component, back: Int) -> DateInterval? {
            cal.date(byAdding: unit, value: -back, to: now).flatMap { cal.dateInterval(of: unit == .weekOfYear ? .weekOfYear : unit, for: $0) }
        }
        let units: [String: Calendar.Component] = ["week": .weekOfYear, "month": .month, "year": .year]
        // "el mes pasado", "mês passado", "w zeszłym miesiącu": put as "last month", so one set of rules reads them all.
        let unitWords = ["semana": "week", "mes": "month", "ano": "year", "tydzien": "week", "tygodniu": "week", "miesiac": "month", "miesiacu": "month", "rok": "year", "roku": "year"]
        let gone: Set<String> = ["pasado", "pasada", "passado", "passada", "zeszly", "zeszlym", "ubiegly", "ubieglym"], now_: Set<String> = ["este", "esta", "neste", "nesta", "ten", "tym"]
        for k in t.indices {
            guard let u = unitWords[t[k]] else { continue }
            if k + 1 < t.count, gone.contains(t[k + 1]) { t[k] = "last"; t[k + 1] = u }
            else if k > 0, gone.contains(t[k - 1]) { t[k - 1] = "last"; t[k] = u }
            else if k > 0, now_.contains(t[k - 1]) { t[k - 1] = "this"; t[k] = u }
        }
        t = t.map { ["ayer": "yesterday", "ontem": "yesterday", "wczoraj": "yesterday", "hoy": "today", "hoje": "today", "dzisiaj": "today"][$0] ?? $0 }
        var i = 0
        while i < t.count {
            let next = i + 1 < t.count ? t[i + 1] : ""
            if t[i] == "last" || t[i] == "this", let u = units[next] {
                range = span(u, back: t[i] == "last" ? 1 : 0); t.removeSubrange(i...(i + 1)); continue
            }
            if t[i] == "last", next == "night" { range = span(.day, back: 1); t.removeSubrange(i...(i + 1)); continue }
            if t[i] == "yesterday" || t[i] == "today" { range = span(.day, back: t[i] == "today" ? 0 : 1); t.remove(at: i); continue }
            if let m = Self.months[t[i]] {
                month = m
                // "last March": the one that's gone by, not any of them.
                if i > 0, t[i - 1] == "last" {
                    let y = cal.component(.year, from: now), gone = cal.component(.month, from: now) > m
                    range = cal.date(from: DateComponents(year: gone ? y : y - 1, month: m)).flatMap { cal.dateInterval(of: .month, for: $0) }
                }
                t.remove(at: i); continue
            }
            if t[i].count == 4, let y = Int(t[i]), (2000...cal.component(.year, from: now)).contains(y) {
                range = cal.date(from: DateComponents(year: y, month: 1)).flatMap { cal.dateInterval(of: .year, for: $0) }
                t.remove(at: i); continue
            }
            i += 1
        }
        let kept = t.filter { !Self.filler.contains($0) }
        words = kept
    }

    func inTime(_ v: Visit) -> Bool {
        if let r = range, !(v.visitDate >= r.start && v.visitDate < r.end) { return false }
        if let m = month, Calendar.current.component(.month, from: v.visitDate) != m { return false }
        return true
    }

    /// Every word on the visit, folded, with a space before each so a search word can match from a word's start.
    static func haystack(_ v: Visit, _ names: [String: String]) -> String {
        let p = v.place
        let country = p.country.isEmpty ? "" : (Locale.current.localizedString(forRegionCode: p.country.uppercased()) ?? "")
        let parts = [p.name, p.cuisine, p.area, p.city, p.cityKey, country, v.note, v.moment, v.order ?? ""] + v.orderItems.map(\.name) + v.vibes + v.vibes.map(loc) + [loc(p.cuisine), loc(p.experience.single)] + v.with
            + v.withIds.compactMap { names[$0] } + v.answers.filter { $0.key != Visit.dayAnswer && $0.key != "cost" }.values
        return " " + split(parts.joined(separator: " ")).joined(separator: " ")
    }

    func matches(_ v: Visit, _ hay: String, hints: Bool) -> Bool {
        words.allSatisfy { w in
            // "cocktails" finds "cocktail", "bars" finds "bar".
            let one = w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
            if hay.contains(" " + one) || Self.kinds[one] == v.place.experience { return true }
            guard hints else { return false }
            if (Self.kindHints[one] ?? Self.kindHints[w]) == v.place.experience { return true }
            return Self.cuisineHints[one].map { hay.contains(" " + $0) } ?? false
        }
    }
}
