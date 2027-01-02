import Foundation

/// People say where a place is by what's around it: "Nala, Mall of Emirates", "coffee near Burj Khalifa", "din tai fung
/// jewel". This reads a query as a place and somewhere, says whether what Apple calls that somewhere is what was typed,
/// and whether a place is inside a mall. No screen and no map in here: scripts/search-where-test.sh runs it in seconds.
enum SearchWhere {
    struct Reading: Equatable {
        /// What to look for, and around what.
        let rest: String, area: String
        /// Said outright ("x, y", "x near y"), not guessed from where the words fall.
        var said = false
        /// "near", "opposite", "next to": another restaurant will do as the landmark.
        var beside = false
    }

    // MARK: Reading the query

    private static let beside = ["near to", "near", "next to", "close to", "beside", "opposite", "across from", "around", "behind", "outside", "by",
                                 "cerca de", "al lado de", "junto a", "frente a", "perto de", "ao lado de", "em frente a", "obok", "koło", "blisko", "przy"]
    private static let within = ["inside", "in", "at", "dentro de", "en", "em", "w", "we"]
    /// Words that hang on the next or the last one: no name of a place starts or ends there.
    private static let links: Set<String> = ["of", "and", "&", "de", "del", "di", "du", "da", "do", "the", "at", "in", "near", "by", "to", "next"]
    private static let weak: Set<String> = ["the", "of", "and", "de", "del", "di", "du", "la", "le", "el", "at", "in"]
    private static let here: Set<String> = ["me", "here", "my location", "by", "mi", "mim", "mnie"]

    /// Letters people use for a place, and the city they mean it in (so "moe's" in New York stays Moe's).
    private static let short: [(said: String, name: String, lat: Double, lng: Double)] = [
        ("moe", "Mall of the Emirates", 25.2, 55.27), ("difc", "Dubai International Financial Centre", 25.2, 55.27),
        ("jlt", "Jumeirah Lakes Towers", 25.2, 55.27), ("mbs", "Marina Bay Sands", 1.35, 103.8), ("bkc", "Bandra Kurla Complex", 19.07, 72.87),
        ("klcc", "Suria KLCC", 3.14, 101.69), ("msg", "Madison Square Garden", 40.71, -74.0),
    ]
    static func spelled(_ area: String, lat: Double, lng: Double) -> String {
        let a = area.lowercased()
        return short.first { $0.said == a && abs($0.lat - lat) < 0.6 && abs($0.lng - lng) < 0.6 }?.name ?? area
    }

    /// Every way to read it, the likeliest first. Ones said outright lead; `ends` has the somewhere last ("nala mall of
    /// emirates"), `starts` has it first ("holland v dtf").
    static func readings(_ q: String) -> (said: [Reading], ends: [Reading], starts: [Reading]) {
        let clean = q.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var said: [Reading] = []
        func add(_ rest: String, _ area: String, beside: Bool = false) {
            let trim = CharacterSet.whitespaces.union(.init(charactersIn: ",;()|@-–—"))
            let r = rest.trimmingCharacters(in: trim), a = area.trimmingCharacters(in: trim)
            guard r.count >= 2, a.count >= 2, !here.contains(a.lowercased()), !tokens(a).isEmpty else { return }
            let one = Reading(rest: r, area: a, said: true, beside: beside)
            if !said.contains(where: { $0.rest == r && $0.area == a }) { said.append(one) }
        }
        // "Nala, Mall of Emirates, Dubai": the part after the name, then all of it.
        let parts = clean.components(separatedBy: CharacterSet(charactersIn: ",;،、，")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count > 1 {
            add(parts[0], parts[1])
            if parts.count > 2 { add(parts[0], parts.dropFirst().joined(separator: ", ")) }
        }
        for sep in [" @ ", " @", " - ", " – ", " — ", " | ", " ("] { if let r = clean.range(of: sep) { add(String(clean[..<r.lowerBound]), String(clean[r.upperBound...])) } }
        let low = clean.lowercased()
        for (list, next) in [(beside, true), (within, false)] {
            for w in list { if low.count == clean.count, let r = low.range(of: " \(w) ") {
                let a = clean.index(clean.startIndex, offsetBy: low.distance(from: low.startIndex, to: r.lowerBound)), b = clean.index(clean.startIndex, offsetBy: low.distance(from: low.startIndex, to: r.upperBound))
                add(String(clean[..<a]), String(clean[b...]), beside: next)
            } }
        }
        let words = clean.split { $0 == " " || $0 == "," }.map(String.init)
        var ends: [Reading] = [], starts: [Reading] = []
        guard words.count > 1 else { return (said, [], []) }
        func whole(_ w: ArraySlice<String>) -> Bool {
            guard let a = w.first?.lowercased(), let z = w.last?.lowercased() else { return false }
            return (a == "the" || !links.contains(a)) && !links.contains(z) && !tokens(w.joined(separator: " ")).isEmpty && w.joined(separator: " ").count >= 2
        }
        // "the Mall of the Emirates Dubai" is the longest anybody types.
        for n in stride(from: min(5, words.count - 1), through: 1, by: -1) {
            let a = words.suffix(n), r = words.dropLast(n)
            if whole(a), whole(r) { ends.append(.init(rest: r.joined(separator: " "), area: a.joined(separator: " "))) }
        }
        for n in stride(from: min(4, words.count - 1), through: 1, by: -1) {
            let a = words.prefix(n), r = words.dropFirst(n)
            if whole(a), whole(r) { starts.append(.init(rest: r.joined(separator: " "), area: a.joined(separator: " "))) }
        }
        let known = Set(said.map { tokens($0.area) })
        return (said, ends.filter { !known.contains(tokens($0.area)) }, starts)
    }

    /// Not a name but a wish: "coffee near Burj Khalifa" is anything there that serves it.
    static func isWish(_ rest: String) -> Bool {
        let w = tokens(rest)
        return !w.isEmpty && w.allSatisfy(wishes.contains)
    }
    private static let wishes: Set<String> = ["coffee", "cafe", "cafes", "restaurant", "restaurants", "bar", "bars", "food", "breakfast", "brunch", "lunch", "dinner", "drinks",
        "cocktails", "wine", "beer", "pub", "pubs", "bakery", "dessert", "desserts", "ice", "cream", "sushi", "ramen", "pizza", "burger", "burgers", "tacos", "shawarma", "biryani", "curry",
        "noodles", "pasta", "steak", "seafood", "tea", "matcha", "places", "place", "spot", "spots", "eat", "best", "good", "cheap", "vegan", "vegetarian", "halal",
        "indian", "italian", "japanese", "chinese", "thai", "korean", "lebanese", "mexican", "french", "turkish", "greek", "spanish", "arabic", "vietnamese", "persian", "pakistani",
        "restaurante", "restaurantes", "cafeteria", "desayuno", "comida", "cena", "almoco", "jantar", "kawa", "kawiarnia", "restauracja", "obiad", "kolacja"]

    // MARK: Is that what they meant?

    /// "Mall of the Emirates" and "mall of emirates" are both mall, emirates.
    static func tokens(_ s: String) -> Set<String> {
        Set(SpotNames.plain(s).replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { !weak.contains($0) })
    }

    private static func alike(_ typed: String, _ real: String) -> Bool {
        if typed == real || (typed.count >= 4 && real.hasPrefix(typed)) { return true }
        // "centre" and "center", "emirate" and "emirates", and a slip of the thumb.
        guard typed.count >= 5, abs(typed.count - real.count) <= 2 else { return false }
        return slips(Array(typed), Array(real)) <= (typed.count >= 8 ? 2 : 1)
    }
    private static func slips(_ a: [Character], _ b: [Character]) -> Int {
        var last = Array(0...b.count)
        var before = last
        for i in a.indices {
            var row = [i + 1]
            for j in b.indices {
                var d = min(last[j + 1] + 1, row[j] + 1, last[j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { d = min(d, before[j - 1] + 1) }   // two letters swapped
                row.append(d)
            }
            before = last; last = row
        }
        return last[b.count]
    }

    /// How sure it is that a place Apple gave is the somewhere typed. 3: its name. 2: its name and more, or the typed has more (a
    /// city). 1: its address says it. 0: nothing in it does.
    static func match(_ area: String, name: String, address: [String] = []) -> Int {
        let a = tokens(area), n = tokens(name)
        guard !a.isEmpty else { return 0 }
        let inName = a.allSatisfy { t in n.contains { alike(t, $0) } }
        if inName, a.count == n.count { return 3 }
        if inName { return 2 }
        let full = n.union(address.flatMap(tokens))
        if n.count > 1, n.allSatisfy({ t in a.contains { alike($0, t) } }), a.allSatisfy({ t in full.contains { alike(t, $0) } }) { return 2 }
        if address.contains(where: { let w = tokens($0); return a.allSatisfy { t in w.contains { alike(t, $0) } } }) { return 1 }
        return SpotNames.otherScript(name, than: area) ? 1 : 0
    }

    /// What to call it on screen: Apple's name when that's what was typed, else the typed words.
    static func shown(_ area: String, name: String, sure: Int) -> String {
        if sure == 3 { return name }
        if sure == 2, tokens(name).count < tokens(area).count { return name }
        guard area == area.lowercased() else { return area }
        return area.split(separator: " ").enumerated().map { i, w in i > 0 && weak.contains(String(w)) ? String(w) : w.prefix(1).uppercased() + w.dropFirst() }.joined(separator: " ")
    }

    // MARK: Inside a mall

    /// Apple's answer to "shopping mall" has single shops in it too. A café at a toy shop's street number isn't in the toy shop.
    static func isMall(_ name: String) -> Bool {
        let w = Set(SpotNames.plain(name).split { !($0.isLetter || $0.isNumber) }.map(String.init))
        return w.isDisjoint(with: notMalls) && (!w.isDisjoint(with: mallWords) || famous.contains { phrase(name).contains(" \($0) ") })
    }
    private static let mallWords: Set<String> = ["mall", "malls", "centre", "center", "plaza", "shopping", "arcade", "galleria", "galeria", "galerie", "galeries", "galerias", "passage",
        "souk", "souq", "westfield", "outlet", "outlets", "shops", "mallen", "centro", "shoppingcenter", "einkaufszentrum", "avm", "plaza", "arkadia", "\u{0645}\u{0648}\u{0644}"]
    private static let notMalls: Set<String> = ["parking", "information", "entrance", "gate", "station", "garden", "service", "medical", "repair", "supermarket", "hypermarket"]
    private static let famous = ["ion orchard", "great world", "jewel changi airport", "vivocity", "paragon", "marina bay sands", "raffles city", "funan", "new bahru", "palladium", "city walk",
        "bluewaters", "nakheel", "suria klcc", "pavilion kuala lumpur", "iconsiam", "siam paragon", "centralworld", "emquartier", "emporium", "jio world drive", "hudson yards", "grand central",
        "chelsea market", "covent garden", "coal drops yard", "battersea power station", "shibuya parco", "shibuya hikarie", "shibuya scramble square", "ginza six", "roppongi hills", "k11 musea", "harbour city", "ifc", "elements",
        "pacific place", "times square mall", "alserkal avenue", "time out market"]

    struct Spot { var name: String, street: String?, number: String?, address: String? }

    /// Shops in a mall carry the mall's own street number ("783 Sheikh Zayed Rd"), or its name in their address.
    static func inside(_ place: Spot, _ mall: Spot, metres: Double) -> Bool {
        guard metres < 800 else { return false }
        func same(_ a: String?, _ b: String?) -> Bool { let x = tokens(a ?? ""), y = tokens(b ?? ""); return !x.isEmpty && x == y }
        if same(place.street, mall.street), same(place.number, mall.number) { return true }
        // On top of its pin, unless the address says it's another door.
        if metres < 40, (place.street ?? "").isEmpty || (place.number ?? "").isEmpty || (mall.street ?? "").isEmpty { return true }
        let m = phrase(mall.name)   // has a space at each end
        guard m.count >= 8 else { return false }
        return phrase(place.address ?? "").contains(m) || phrase(place.name).contains(m)
    }
    private static func phrase(_ s: String) -> String {
        " " + SpotNames.plain(s).split { !($0.isLetter || $0.isNumber) }.joined(separator: " ") + " "
    }
}
