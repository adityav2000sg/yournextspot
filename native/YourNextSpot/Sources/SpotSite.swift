import Foundation

// MARK: - Whose website is it?
//
// Apple gives a hotel's restaurant the hotel group's address, a food court's stall the mall's, and a place that closed whatever
// its old address leads to now. The first photo there is of somewhere else: Cafebiz in Singapore wore a zipline over a jungle.
// So a photo counts only when the site is the spot's own, or the page it's on names the spot. When that isn't clear the answer is
// no, and the spot wears its colour and its name.

struct SpotSite {
    let name: String
    /// The words that tell this spot from others.
    private let mine: [String]
    private let compact: String
    private let initials: String
    /// Only everyday words, so all of them have to be there, in order.
    private let everyday: Bool

    /// Words half the spots in town have in their name.
    private static let common: Set<String> = ["the", "a", "an", "and", "of", "at", "by", "in", "on", "de", "la", "le", "el", "al", "und", "y", "e", "restaurant", "restaurants", "ristorante", "restaurante", "restauracja",
        "cafe", "caffe", "coffee", "coffeehouse", "bar", "bars", "bistro", "brasserie", "kitchen", "grill", "house", "lounge", "pub", "tavern", "eatery", "diner", "dining", "food", "foods", "tea", "bakery", "roastery", "roasters",
        "company", "co", "pte", "ltd", "llc", "inc", "hotel", "shop", "store", "branch", "outlet", "rooftop", "room", "club"]
    /// Groups with many hotels or shops: their name in the spot's name doesn't make their front page a picture of it.
    private static let groups = ["shangri-la", "marriott", "hilton", "hyatt", "ihg", "accor", "sofitel", "novotel", "fairmont", "raffles", "swissotel", "pullman", "movenpick", "mercure", "ibis", "fourseasons", "ritzcarlton", "sheraton", "westin",
        "starwoodhotels", "kempinski", "jumeirah", "rotana", "mandarinoriental", "peninsula", "panpacific", "parkroyalhotels", "millenniumhotels", "fullertonhotels", "capellahotels", "rosewoodhotels", "anantara", "dusit", "fourpoints", "wyndhamhotels",
        "radissonhotels", "bestwestern", "intercontinental", "crowneplaza", "holidayinn", "melia", "langhamhotels", "address-hotels", "addresshotels", "capitaland", "frasersproperty", "emaar", "marinabaysands", "rwsentosa", "changiairport", "jewelchangiairport", "atlantis", "banyantree", "belmond", "aman", "standardhotels", "acehotel", "thehoxton", "sohohouse"]
        .map { $0.replacingOccurrences(of: "-", with: "") }

    private static func plain(_ s: String) -> String {
        // "Wala'a" is "walaa" and "Joe's" is "joes", with either apostrophe.
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "['\u{2019}\u{2018}`\u{00B4}]", with: "", options: .regularExpression)
    }
    private static func words(_ s: String) -> [String] { plain(s).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }

    /// `area` and `city` say where it is, not which it is: "Tanglin" is on every page of the Tanglin hotel.
    init(name: String, area: String = "", city: String = "") {
        self.name = name
        let all = Self.words(name), place = Set(Self.words(area) + Self.words(city))
        let told = all.filter { !Self.common.contains($0) && !place.contains($0) }
        // "The Coffee Bar" has only everyday words: then all of them together are its name.
        let few = told.isEmpty || told.joined().count < 3 && all.count > told.count
        mine = few ? all : told
        everyday = few
        compact = all.joined()
        initials = all.compactMap(\.first).map(String.init).joined()
    }

    /// The part of an address somebody chose: "burntends" of "www.burntends.com.sg".
    static func label(_ host: String) -> String {
        var p = host.lowercased().split(separator: ".").map(String.init)
        if p.count > 1 { p.removeLast() }
        if p.count > 1, ["com", "co", "net", "org", "gov", "ac", "edu"].contains(p.last!) { p.removeLast() }
        return plain(p.last ?? "").components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// The address itself is the spot's name, or its initials.
    func owns(_ url: URL) -> Bool {
        let host = Self.label(url.host ?? "")
        guard host.count >= 3, !Self.groups.contains(where: { host.hasPrefix($0) }) else { return false }
        if host == compact { return true }
        // "pscafe" for "PS.Cafe at Harding Road": from the start of the name, and more than its everyday words.
        if host.count >= 4, compact.hasPrefix(host) || ("the" + compact).hasPrefix(host) || compact.hasPrefix("the" + host), !Self.common.contains(host) { return ends(host) }
        // "burntendssg", "eatatlas", "dinereif": all of its own words are in there, and are most of it.
        if !everyday, mine.allSatisfy(host.contains), mine.joined().count >= 3 {
            // "odetterestaurant" is Odette and what it is.
            var rest = mine.reduce(host) { $0.replacingOccurrences(of: $1, with: "") }
            for w in Self.common.subtracting(["hotel", "shop", "store"]).filter({ $0.count >= 3 }).sorted(by: { ($0.count, $0) > ($1.count, $1) }) { rest = rest.replacingOccurrences(of: w, with: "") }
            if rest.count <= mine.joined().count { return true }
        }
        // "cshhcoffee" for Chye Seng Huat Hardware.
        return initials.count >= 4 && host.hasPrefix(initials)
    }
    /// It stops where one of the name's words does: "park" isn't "Parkway Grill".
    private func ends(_ host: String) -> Bool {
        var so = host.hasPrefix("the") && !compact.hasPrefix("the") ? "the" : compact.hasPrefix("the") && !host.hasPrefix("the") ? "" : ""
        for w in Self.words(name) { if w == "the", !host.hasPrefix("the") { continue }; so += w; if so == host { return true } }
        return false
    }

    /// These words name the spot: nearly all that's its own, next to nothing for a stray match. "Summer Palace" isn't "Winter Palace".
    func isNamed(in text: String) -> Bool {
        let said = Self.words(text)
        guard !mine.isEmpty, !said.isEmpty else { return false }
        if everyday { return (" " + said.joined(separator: " ") + " ").contains(" " + mine.joined(separator: " ") + " ") }
        let set = Set(said), joined = said.joined()
        // One short everyday-looking word needs the whole name: "Atlas" in a list of hotels proves nothing, "Atlas Bar" does.
        let found = mine.filter { w in set.contains(w) || (w.count >= 5 || !w.allSatisfy(\.isASCII)) && joined.contains(w) }.count
        return mine.count <= 2 ? found == mine.count : found * 3 >= mine.count * 2 && found >= 2
    }

    /// What a page calls itself: its title, its own name for sharing and its first headings. Not its menus or its text.
    static func names(_ html: String) -> String {
        func all(_ p: String, _ s: String) -> [String] {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
            return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).prefix(60).compactMap { Range($0.range(at: 1), in: s).map { String(s[$0]) } }
        }
        var out = Array(all("<title\\b[^>]*>(.*?)</title", html).prefix(1)) + all("<h1\\b[^>]*>(.*?)</h1", html).prefix(2)
        for m in all("<meta\\b([^>]*)>", html) where m.range(of: "[\"'](og:title|og:site_name|twitter:title|application-name)[\"']", options: [.regularExpression, .caseInsensitive]) != nil {
            out += all("content\\s*=\\s*\"([^\"]*)\"", m).prefix(1) + all("content\\s*=\\s*'([^']*)'", m).prefix(1)
        }
        return out.joined(separator: " | ").replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&(#0?39|#x27|rsquo|lsquo|apos);", with: "'", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "&eacute;", with: "é", options: .caseInsensitive).replacingOccurrences(of: "&nbsp;", with: " ")
    }

    /// "bakery.burntends.com.sg" is Burnt Ends' bakery and its bottles, not the restaurant's table.
    private static func side(_ host: String) -> String? {
        let p = host.lowercased().split(separator: ".").map(String.init)
        guard p.count > 2, let first = p.first, first != label(host) else { return nil }
        return ["bakery", "shop", "store", "merch", "gift", "catering", "wine", "deli", "market"].first { first == $0 || first == $0 + "s" }
    }

    enum Page { case own, about, elsewhere }
    /// `own`: the whole site is the spot's. `about`: somebody else's site, but this page is about the spot. `elsewhere`: no photo
    /// on it can be trusted.
    func judge(_ url: URL, html: String) -> Page {
        if let side = Self.side(url.host ?? ""), !Self.words(name).contains(where: { $0.hasPrefix(side) }) { return .elsewhere }
        let names = Self.names(html)
        // "Regent Grill" on the front page of the Regent hotel: the photo there is of the lobby.
        let bigger: Set<String> = ["hotel", "hotels", "resort", "resorts", "mall", "airport", "casino", "casinos"]
        let isBigger = !bigger.isDisjoint(with: Self.words(names)) && bigger.isDisjoint(with: Self.words(name)) && Self.label(url.host ?? "") != compact
        if owns(url), !isBigger { return .own }
        let group = Self.groups.contains { Self.label(url.host ?? "").hasPrefix($0) }
        let front = url.path.split(separator: "/").filter { $0.count > 3 && !["index.html", "index.php", "home"].contains($0) }.isEmpty
        if front, group || isBigger { return .elsewhere }
        if isNamed(in: names) { return front ? .own : .about }
        // Drawn by script, a page may have no title to speak of. Its address can still say which restaurant it's for.
        return !front && isNamed(in: url.path.removingPercentEncoding ?? url.path) ? .about : .elsewhere
    }
}
