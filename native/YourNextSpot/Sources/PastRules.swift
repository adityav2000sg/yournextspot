import Foundation

// MARK: - Which place was it? The rules, with nothing of the phone's in them.
//
// Used for photos from your past, calendar entries and imported lists. In order:
//  1. Photos close in time and place are one sitting.
//  2. A sitting counts only if something in it is food, a drink, a menu or a bill.
//  3. A place is named only by a clue that says its whole name: read in the photo, in the calendar, in Google history.
//  4. No name and four or more places around: Chili doesn't guess. It asks, and you find it.
// Being the nearest never names anything: in a mall or an airport the nearest place is usually the wrong one.

/// Whether two names are the same place's name. All of the name has to be there: "Marina" isn't "Marina Social".
enum NameMatch {
    /// Words that say what a place is, not which one.
    private static let kinds: Set<String> = [
        "the", "and", "a", "of", "by", "at", "restaurant", "restaurants", "restaurante", "ristorante", "cafe", "cafeteria", "caffe", "coffee", "bar", "bistro",
        "kitchen", "grill", "lounge", "pub", "club", "eatery", "dining", "food", "house", "bakery", "company", "co", "ltd", "llc",
        "pte", "branch", "outlet", "mall", "airport", "terminal",
    ]

    static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// The words that tell a place apart, in order. `area` is where it is: "Zuma Dubai" in Dubai is Zuma.
    static func key(_ name: String, area: [String] = []) -> [String] {
        let all = words(name), here = Set(area.flatMap(words))
        let kept = all.filter { !kinds.contains($0) && !here.contains($0) }
        // "The Coffee House" and "Dubai" are all common words: then all of them count.
        return kept.isEmpty ? all : kept
    }

    /// Chinese, Japanese and Korean put no spaces between words, so those are compared letter by letter.
    private static func unspaced(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x3040...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }
    }

    /// What somebody typed or a file says, against a place on the map.
    static func same(_ typed: String, _ place: String, area: [String] = []) -> Bool {
        if one(typed, place, area) { return true }
        // "Burnt Ends, 7 Dempsey Road" and "Zuma (DIFC)": the part before is the name.
        guard let cut = typed.firstIndex(where: { ",(|\u{2013}\u{2014}".contains($0) }) else { return false }
        return one(String(typed[..<cut]), place, area)
    }

    private static func one(_ typed: String, _ place: String, _ area: [String]) -> Bool {
        let a = key(typed, area: area), b = key(place, area: area)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a.joined() == b.joined() { return true }
        if unspaced(typed), unspaced(place) {
            let x = a.joined(), y = b.joined()
            return min(x.count, y.count) >= 3 && (x.contains(y) || y.contains(x))
        }
        // One name is the start of the other, two real words at least: "Da Paolo" and "Da Paolo Gastronomia".
        let short = a.count < b.count ? a : b, long = a.count < b.count ? b : a
        return short.count >= 2 && short.joined().count >= 6 && Array(long.prefix(short.count)) == short
    }

    /// Whether the text read in a photo says this place's whole name.
    static func reads(_ lines: [String], _ place: String, area: [String] = []) -> Bool {
        let want = key(place, area: area)
        guard !want.isEmpty else { return false }
        if unspaced(place) {
            let w = want.joined()
            return w.count >= 3 && lines.contains { words($0).joined().contains(w) }
        }
        if want.count == 1 {
            // One word ("Smoke", "Home") turns up in menus: it counts only alone on its line.
            return want[0].count >= 3 && lines.contains { key($0, area: area) == want }
        }
        // More words can break over lines, as they do on a sign.
        guard want.joined().count >= 5 else { return lines.contains { key($0, area: area) == want } }
        let all = lines.flatMap(words).filter { !kinds.contains($0) }
        guard all.count >= want.count else { return false }
        return (0...(all.count - want.count)).contains { Array(all[$0..<($0 + want.count)]) == want }
    }
}

/// What a photo tells us, read on the phone.
struct PastPhoto: Codable, Hashable {
    var id: String
    /// The clock on the wall where it was taken.
    var date: Date
    var lat: Double?
    var lng: Double?
    /// How far off the location may be, in metres, when the photo says.
    var accuracy: Double?
    /// Food or a drink can be seen in it.
    var food = false
    /// The text in it, biggest first.
    var lines: [String] = []

    /// Food, a drink, a menu or a bill.
    var counts: Bool { food || PastRules.paper(lines) }
}

/// One meal or one round: photos taken close together in time and place.
struct Sitting: Codable, Hashable, Identifiable {
    var photos: [PastPhoto]
    var lat: Double
    var lng: Double
    /// No photo in it had a good location, so only a name can place it.
    var vague: Bool
    var id: String { photos[0].id }
    var date: Date { photos[0].date }
    var lines: [String] { photos.flatMap(\.lines) }
}

enum PastRules {
    /// A photo's location is good when it's within this many metres.
    static let goodFix = 65.0
    /// Places further than this from the photos aren't offered.
    static let reach = 100.0
    /// How far around the photos the map is asked, a little wider than what's offered.
    static let around = 150.0
    /// With no good location, how far away a place read by name can be.
    static let vagueReach = 1500.0
    static let gap: TimeInterval = 90 * 60
    static let walk = 200.0

    static func metres(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let r = Double.pi / 180, x = (b.1 - a.1) * r * cos((a.0 + b.0) / 2 * r), y = (b.0 - a.0) * r
        return (x * x + y * y).squareRoot() * 6_371_000
    }

    /// A menu or a bill, from its words: several prices, or a total.
    static func paper(_ lines: [String]) -> Bool {
        // "18.50", "$24", "AED 60", "€9,50". Not a year, a phone number or a time.
        let prices = lines.filter { $0.range(of: #"(?<![\d:/])\d{1,4}[.,]\d{2}(?![\d:/])|[$€£¥₹]\s?\d|(?i:\b(aed|sgd|usd|eur|gbp|inr|thb)\s?\d)"#, options: .regularExpression) != nil }.count
        let total = lines.contains { l in NameMatch.words(l).contains { ["total", "subtotal", "gst", "vat", "cuenta", "conto", "addition", "rachunek", "suma"].contains($0) } }
        return prices >= 4 || (total && prices >= 1)
    }

    /// Step 1. Photos without a time are dropped; ones without a location go with the photos taken around them.
    static func sittings(_ all: [PastPhoto]) -> [Sitting] {
        var groups: [[PastPhoto]] = []
        for p in all.sorted(by: { $0.date < $1.date }) {
            if let g = groups.last, let last = g.last, p.date.timeIntervalSince(last.date) <= gap, near(p, g) { groups[groups.count - 1].append(p) }
            else { groups.append([p]) }
        }
        return groups.compactMap { g in
            let good = g.filter { $0.lat != nil && $0.lng != nil && ($0.accuracy ?? 0) <= goodFix }
            let placed = good.isEmpty ? g.filter { $0.lat != nil && $0.lng != nil } : good
            guard !placed.isEmpty else { return nil }
            func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
            return Sitting(photos: g, lat: middle(placed.compactMap(\.lat)), lng: middle(placed.compactMap(\.lng)), vague: good.isEmpty)
        }
    }

    private static func near(_ p: PastPhoto, _ g: [PastPhoto]) -> Bool {
        guard let a = p.lat, let b = p.lng, let q = g.last(where: { $0.lat != nil && $0.lng != nil }) else { return true }
        return metres((a, b), (q.lat!, q.lng!)) <= max(walk, (p.accuracy ?? 0) + (q.accuracy ?? 0))
    }

    /// Step 2. Only meals and drinks, and not where you are most days (home, the office), unless a name was read there.
    static func worthAsking(_ all: [Sitting], calendar: Calendar = .current) -> [Sitting] {
        func cell(_ s: Sitting) -> String { "\(Int((s.lat * 1000).rounded())),\(Int((s.lng * 1000).rounded()))" }
        var days: [String: Set<Date>] = [:]
        for s in all { days[cell(s), default: []].insert(calendar.startOfDay(for: s.date)) }
        return all.filter { s in s.photos.contains(where: \.counts) && (days[cell(s)]!.count < 5 || PastRules.paper(s.lines)) }
    }

    /// What says a place's name.
    enum Clue: String, Codable, CaseIterable { case read, booked, history }

    struct Candidate: Equatable {
        var id: String
        var metres: Double
        var clues: Set<Clue> = []
    }

    /// Steps 3 and 4: the places to offer, best first. Empty: too many it could be, so you say it yourself.
    static func offer(_ all: [Candidate], vague: Bool) -> [Candidate] {
        let named = all.filter { !$0.clues.isEmpty }.sorted { ($1.clues.count, $0.metres) < ($0.clues.count, $1.metres) }
        if !named.isEmpty { return Array(named.prefix(3)) }
        let around = all.filter { $0.metres <= reach }.sorted { $0.metres < $1.metres }
        return !vague && around.count <= 3 ? around : []
    }
}

/// Place names in a calendar entry that isn't a tidy "Dinner at X".
enum PlainBooking {
    private static let notPlaces: Set<String> = [
        "mum", "mums", "mom", "moms", "dad", "dads", "mama", "papa", "nan", "nana", "granny", "grandma", "grandpa", "parents", "family", "in", "laws", "inlaws",
        "wife", "husband", "babe", "team", "boss", "client", "clients", "friends", "girls", "boys", "kids", "school", "office", "home", "work", "house", "hotel",
        "birthday", "bday", "anniversary", "date", "night", "party", "farewell", "leaving", "catch", "up", "and", "the", "tbc", "tbd", "for", "of", "s", "my", "our",
        "break", "prep", "order", "cook", "cooking", "meal", "ideas", "plan",
    ]

    /// "Zuma 8pm", "Zuma for 4", "lunch - Zuma", "🍣 Koyo". Only when the title says it's a meal, a table or a time:
    /// looking up every "Dentist" would take an hour and find the wrong things.
    static func name(inTitle raw: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count <= 60 else { return nil }
        var said = t.unicodeScalars.contains { (0x1F32D...0x1F37F).contains($0.value) || $0.value == 0x2615 || (0x1F950...0x1F96F).contains($0.value) || (0x1F9C0...0x1F9CB).contains($0.value) }
        t = String(String.UnicodeScalarView(t.unicodeScalars.filter { !($0.properties.isEmoji && $0.value > 0x2000) && $0.value != 0xFE0F }))
        func take(_ pattern: String) {
            let cut = t.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
            if cut != t { said = true; t = cut }
        }
        take(#"\b\d{1,2}([:.]\d{2})?\s?(am|pm)\b|\b\d{1,2}:\d{2}\b"#)
        take(#"\bfor \d{1,2}( people| pax)?\b|\b\d{1,2} ?(pax|people|ppl|covers)\b|\bx ?\d{1,2}$"#)
        take(#"\b(breakfast|brunch|lunch|dinner|supper|drinks|cocktails|coffee date|table|reservation|booking|booked|resy|cena|almuerzo|jantar|almoço|kolacja)\b"#)
        guard said else { return nil }
        // Who it's with isn't where it is.
        if let r = t.range(of: #"\b(with|w/|w)\s"#, options: [.regularExpression, .caseInsensitive]) { t = String(t[..<r.lowerBound]) }
        // "Dinner Mum", "Lunch home": people and rooms, not places.
        let rest = NameMatch.words(t)
        if !rest.isEmpty, rest.allSatisfy(notPlaces.contains) { return nil }
        t = t.replacingOccurrences(of: #"(?i)^\s*(at|@|in)\s+|\s+(at|@|in|on)\s*$"#, with: " ", options: .regularExpression)
        return tidy(t)
    }

    /// "Reservation at Burnt Ends", "Restaurant: Zuma", or a booking site's link, in the notes or the event's link.
    static func names(inNotes notes: String?, link: String?) -> [String] {
        var out: [String] = []
        func add(_ s: String?) { if let s, !out.contains(s) { out.append(s) } }
        let text = String((notes ?? "").prefix(4000))
        for line in text.components(separatedBy: .newlines) {
            for p in [#"(?i)\b(?:reservation|booking|table|your visit) (?:is confirmed )?at (.{3,50}?)(?=$|[.,!]| on | for | is )"#, #"(?i)^\s*(?:restaurant|venue|where)\s*:\s*(.{3,50}?)\s*(?=$|,)"#] {
                if let m = first(p, line) { add(tidy(m)) }
            }
        }
        for u in [link ?? "", text] {
            for p in [#"opentable\.[a-z.]+/r(?:estaurant/profile)?/([a-z][a-z0-9-]+)"#, #"resy\.com/cities/[a-z0-9-]+/(?:venues/)?([a-z][a-z0-9-]+)"#,
                      #"exploretock\.com/([a-z][a-z0-9-]+)"#, #"chope\.co/[a-z-]+/restaurant/([a-z][a-z0-9-]+)"#, #"thefork\.[a-z.]+/restaurant/([a-z][a-z0-9-]+?)-r\d+"#] {
                if let m = first(p, u.lowercased()) { add(tidy(m.replacingOccurrences(of: "-", with: " "))) }
            }
        }
        return Array(out.prefix(2))
    }

    private static func first(_ pattern: String, _ s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    private static func tidy(_ s: String) -> String? {
        let t = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-:,.;@|/\u{2013}\u{2014}&+")))
        return t.count >= 3 && t.count <= 50 && t.rangeOfCharacter(from: .letters) != nil && t.split(separator: " ").count <= 6 ? t : nil
    }
}
