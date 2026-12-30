import Foundation

// MARK: - Reading a menu out of words
//
// A spot's own web page, PDF or a photo of its menu, turned into dishes and prices. Rules only: no AI, no server, nothing
// guessed. If it can't be read cleanly there's no list at all, and the page links to the original instead: half a menu, or a
// wrong price, is worse than none.
//
// Only names and prices are kept. Descriptions and photos are the restaurant's own.
//
// Foundation only, so scripts/menu-test.sh runs this same file anywhere.

struct MenuDish: Codable, Hashable {
    var name: String
    var price: Double?
    /// It comes in more than one size or price; `price` is the first one written.
    var more: Bool? = nil
}

struct MenuGroup: Codable, Hashable {
    /// Empty when the menu doesn't name its sections.
    var title: String
    var dishes: [MenuDish]
}

/// What was read, and the currency it said (nil: it never did).
struct MenuText: Codable, Hashable {
    var groups: [MenuGroup]
    var currency: String?
    var dishes: [MenuDish] { groups.flatMap(\.dishes) }
}

// MARK: Money

enum MenuMoney {
    /// What a menu writes, and the currencies it can mean.
    static let marks: [(mark: String, codes: [String])] = [
        ("S$", ["SGD"]), ("SG$", ["SGD"]), ("US$", ["USD"]), ("HK$", ["HKD"]), ("A$", ["AUD"]), ("AU$", ["AUD"]), ("NZ$", ["NZD"]), ("C$", ["CAD"]), ("CA$", ["CAD"]),
        ("NT$", ["TWD"]), ("R$", ["BRL"]), ("MX$", ["MXN"]), ("Dhs.", ["AED"]), ("Dhs", ["AED"]), ("Dh", ["AED", "MAD"]), ("د.إ", ["AED"]), ("درهم", ["AED", "MAD"]), ("\u{20C3}", ["AED"]),
        ("ر.س", ["SAR"]), ("ريال", ["SAR", "QAR", "OMR"]), ("\u{20C1}", ["SAR"]), ("SR", ["SAR"]), ("QR", ["QAR"]), ("KD", ["KWD"]), ("BD", ["BHD"]),
        ("฿", ["THB"]), ("บาท", ["THB"]), ("Baht", ["THB"]), ("RM", ["MYR"]), ("Rp.", ["IDR"]), ("Rp", ["IDR"]), ("₫", ["VND"]), ("đ", ["VND"]), ("₱", ["PHP"]), ("₩", ["KRW"]), ("원", ["KRW"]),
        ("¥", ["JPY", "CNY"]), ("￥", ["JPY", "CNY"]), ("円", ["JPY"]), ("元", ["CNY", "TWD"]), ("₹", ["INR"]), ("Rs.", ["INR", "PKR", "LKR", "NPR", "MUR"]), ("Rs", ["INR", "PKR", "LKR", "NPR", "MUR"]),
        ("€", ["EUR"]), ("£", ["GBP"]), ("zł", ["PLN"]), ("Kč", ["CZK"]), ("Ft", ["HUF"]), ("₺", ["TRY"]), ("TL", ["TRY"]), ("₪", ["ILS"]), ("₽", ["RUB"]), ("₴", ["UAH"]), ("kr.", ["DKK", "SEK", "NOK", "ISK"]), ("kr", ["SEK", "NOK", "DKK", "ISK"]),
        ("Fr.", ["CHF"]), ("$", ["USD", "SGD", "AUD", "CAD", "NZD", "HKD", "TWD", "MXN", "CLP", "COP", "ARS", "JMD", "FJD"]),
    ]
    private static let codes = ["AED", "SGD", "USD", "GBP", "EUR", "INR", "JPY", "CNY", "HKD", "AUD", "NZD", "CAD", "MYR", "KRW", "THB", "PHP", "VND", "IDR", "TWD", "CHF", "TRY", "ILS", "BRL", "MXN", "ZAR",
                                "PLN", "SEK", "NOK", "DKK", "CZK", "HUF", "RON", "SAR", "QAR", "KWD", "BHD", "OMR", "EGP", "MAD", "JOD", "LKR", "PKR", "NPR", "BDT", "KES", "NGN", "GEL", "UAH", "RUB", "CLP", "COP", "PEN", "ARS", "THB."]
    /// Every way to write money, longest first, for a pattern.
    static let pattern: String = (marks.map(\.mark) + codes).sorted { $0.count > $1.count }.map { m in
        let e = NSRegularExpression.escapedPattern(for: m)
        // Letters need an edge ("Rs" isn't in "Burgers"), but they may touch the number: "AED45".
        return (m.first!.isLetter && m.first!.isASCII ? "(?<![A-Za-z])" : "") + e + (m.last!.isLetter && m.last!.isASCII ? "(?![A-Za-z])" : "")
    }.joined(separator: "|")

    static func meanings(_ mark: String) -> [String] {
        let m = mark.trimmingCharacters(in: .whitespaces)
        if let hit = marks.first(where: { $0.mark.caseInsensitiveCompare(m) == .orderedSame }) { return hit.codes }
        let up = m.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return codes.contains(up) ? [up] : []
    }

    private static let threes: Set<String> = ["KWD", "BHD", "OMR", "JOD", "TND"]
    /// "45", "12.50", "12,50", "1,250", "45.000" (rupiah) and "45k". Three digits after a dot or comma are thousands, except in dinars.
    static func number(_ raw: String, currency: String) -> Double? {
        var t = raw.trimmingCharacters(in: .whitespaces).lowercased(), times = 1.0
        if t.hasSuffix("k") { t.removeLast(); times = 1000 }
        guard let last = t.lastIndex(where: { $0 == "." || $0 == "," }) else { return Double(t).map { $0 * times } }
        let after = t.distance(from: last, to: t.endIndex) - 1
        let whole = t[..<last].filter(\.isNumber), rest = String(t[t.index(after: last)...])
        if after == 3, !threes.contains(currency) || whole.count > 2 { return Double(whole + rest).map { $0 * times } }
        return Double(whole + "." + rest).map { $0 * times }
    }

    /// What a dish can cost somewhere, so a phone number or a year is never a price.
    static func sane(_ v: Double, _ code: String) -> Bool {
        switch code {
        case "IDR", "VND": v >= 1_000 && v <= 20_000_000
        case "KRW", "CLP", "COP", "PYG", "HUF", "ISK": v >= 100 && v <= 2_000_000
        case "JPY": v >= 50 && v <= 200_000
        case "KWD", "BHD", "OMR", "JOD": v >= 0.1 && v <= 500
        case "INR", "THB", "PHP", "TWD", "LKR", "PKR", "NPR", "BDT", "EGP", "NGN", "KES", "RUB", "CZK", "TRY", "ARS", "UAH", "MXN": v >= 5 && v <= 60_000
        default: v >= 0.5 && v <= 5_000
        }
    }
    /// From here up, a menu's middle price written as a bare whole number may be in cents.
    static func couldBeCents(_ code: String) -> Double {
        switch code {
        case "JPY", "KRW", "VND", "IDR", "CLP", "COP", "PYG", "ISK", "HUF": .infinity   // no cents to count in
        case "INR", "THB", "PHP", "TWD", "LKR", "PKR", "NPR", "BDT", "EGP", "NGN", "KES", "RUB", "CZK", "TRY", "ARS", "UAH", "MXN": 2_000
        default: 100
        }
    }
    /// The middle price of a real menu isn't this high: the numbers are cents, or they're not prices.
    static func tooDear(_ middle: Double, _ code: String) -> Bool { ["USD", "GBP", "EUR", "AED", "SGD", "AUD", "CAD", "NZD", "CHF", "SAR", "QAR"].contains(code) && middle > 400 }
}

// MARK: - Lines

/// One line of a page: its words, and what they looked like.
struct MenuLine: Hashable {
    var text: String
    /// Marked as a heading by the page, or set clearly larger than the words around it.
    var heading = false
    /// The kind of box it sat in ("h3.title"): lines that play the same part share one.
    var style = ""
}

enum MenuReading {
    // MARK: Prices

    private static let amount = #"\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?|\d{1,7}(?:[.,]\d{1,3})?"#
    private static let one = "(?:(\(MenuMoney.pattern))\\s{0,3}(\(amount))k?|(\(amount))k?\\s{0,3}(\(MenuMoney.pattern))?)(?:\\s?/-)?"
    /// What may stand between two sizes' prices: "12 / 18", "S 12 L 18", "Glass 45 | Bottle 210".
    private static let size = #"(?:small|medium|large|regular|glass|bottle|btl|single|double|half|full|hot|iced|cold|s|m|l|r|gls|\d{2,3}\s?ml|\d{1,2}\s?oz)"#
    /// A comma between two prices has a space after it, or it's part of a number; and nothing on a menu has more than six
    /// prices. Without both, a line like "20,21,22,…" could be read in millions of ways, and the phone tried them all.
    private static let between = "(?:\\s*[/|·•–—]\\s*|\\s+-\\s+|\\s*,\\s+|\\s+)"
    private static let onlyRe = try! NSRegularExpression(pattern: "^(?:from\\s+|\(size)\\s*:?\\s*)?\(one)(\(between)(?:\(size)\\s*:?\\s*)?\(one)){0,5}$", options: .caseInsensitive)
    private static let firstRe = try! NSRegularExpression(pattern: one, options: .caseInsensitive)
    /// A price at the end of a line that starts with words.
    private static let endRe = try! NSRegularExpression(pattern: "^(.*?\\p{L}.*?)([\\s.…·_:|–—-]+)(?:\(size)\\s*:?\\s*)?\(one)(\(between)(?:\(size)\\s*:?\\s*)?\(one)){0,5}$", options: .caseInsensitive)

    struct Price: Equatable { var value: Double; var mark: String?; var more: Bool }

    private static func prices(in s: String, currency: String) -> Price? {
        let ns = s as NSString, all = firstRe.matches(in: s, range: NSRange(location: 0, length: ns.length))
        func price(_ m: NSTextCheckingResult) -> (Double, String?)? {
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            guard let n = g(2) ?? g(3) else { return nil }
            let k = ns.substring(with: m.range).lowercased().contains(n + "k") ? "k" : ""
            return MenuMoney.number(n + k, currency: currency).map { ($0, g(1) ?? g(4)) }
        }
        // "250ml 18" and "8oz 4.50": the size isn't the price.
        let sized = s.replacingOccurrences(of: #"\d{1,4}\s?(?:ml|cl|oz|g|gr|kg|cm|pcs?|pieces?|pax|persons?|people|servings?)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        if sized != s { return prices(in: sized, currency: currency) }
        let found = all.compactMap(price)
        guard let first = found.first(where: { $0.1 != nil }) ?? found.first, MenuMoney.sane(first.0, currency) else { return nil }
        return Price(value: first.0, mark: found.compactMap(\.1).first, more: found.count > 1 && found.contains { $0.0 != first.0 })
    }

    /// A line that is nothing but its price.
    static func onlyPrice(_ line: String, currency: String) -> Price? {
        guard line.count <= 60, line.contains(where: \.isNumber) else { return nil }
        let s = line.replacingOccurrences(of: "/-", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " \t.…·_:|–—-()*"))
        guard s.count <= 40, onlyRe.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil else { return nil }
        // 2026 on its own is a year.
        if let n = Int(s), (1900...2099).contains(n), !["JPY", "KRW", "IDR", "VND"].contains(currency) { return nil }
        return prices(in: s, currency: currency)
    }

    /// "Flat white ..... 26": the words, and the price at the end.
    static func endPrice(_ line: String, currency: String) -> (name: String, price: Price, plain: Bool)? {
        // The dots that lead to the price say nothing by how many there are, and a long run of them is slow to read.
        let line = line.replacingOccurrences(of: #"(?:[.…·_]\s?){4,}"#, with: "... ", options: .regularExpression)
        guard line.count <= 160, line.contains(where: \.isNumber), let m = endRe.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let a = Range(m.range(at: 1), in: line), let gap = Range(m.range(at: 2), in: line) else { return nil }
        var tail = String(line[gap.upperBound...]), name = String(line[a])
        // "Tomato salad9.50": the photo's reader left no space, and the point split the price in two.
        if line[gap] == "." || line[gap] == ",", let last = name.last, last.isNumber {
            let whole = String(name.reversed().prefix { $0.isNumber }.reversed())
            name.removeLast(whole.count); tail = whole + line[gap] + tail
        }
        guard let p = prices(in: tail, currency: currency) else { return nil }
        // Without a currency, cents or a gap, "Table for 2" and "Route 66" look the same as a dish.
        let plain = p.mark == nil && tail.range(of: #"\d[.,]\d{2}\b"#, options: .regularExpression) == nil && line[gap].trimmingCharacters(in: .whitespaces).isEmpty && line[gap].count < 2
        return (name, p, plain)
    }

    // MARK: Names

    private static let notDishes = ["subtotal", "total", "delivery", "minimum order", "service charge", "vat", "tax", "phone", "tel:", "call us", "open daily", "opening hours", "copyright", "©", "all rights",
                                    "add to cart", "add to bag", "add to basket", "quantity", "qty", "sort by", "filter by", "price", "regular price", "sale price", "unit price", "checkout", "your cart", "gift card", "voucher",
                                    "reservation", "book a table", "per person", "deposit", "newsletter", "subscribe", "cookie", "followers", "calories", "kcal", "allerg", "po box", "p.o. box", "http", "www.", "@"]

    /// A dish's name without what menus hang on it: dots to the price, "(V)", "Add +", a number in front.
    static func clean(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\u{00A0}", with: " ")
        for (p, r) in [(#"[.…·_]{2,}.*$"#, ""), (#"\s*\((?:[A-Za-z]{1,3}|\d{1,2})(?:\s*[,/|&·]\s*(?:[A-Za-z]{1,3}|\d{1,2}))*\)"#, ""), (#"^\s*\d{1,3}\s*[.)]\s+"#, ""), (#"^\s*[A-Z]?\d{1,3}\s{2,}"#, ""),
                       (#"(?i)\s*(?:add to (?:cart|bag|order)|sold out|quick view|new!?|bestseller|best seller|must try)\s*$"#, ""), (#"\s+"#, " ")] {
            s = s.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t.…·•_:|–—-+*,;/✦★☆◆●○▪️🌶🌱"))
        // SHOUTED menus are read quietly: "FLAT WHITE" is "Flat White".
        if s.count > 3, s == s.uppercased(), s != s.lowercased() { s = quiet(s) }
        return s
    }
    private static let small: Set<String> = ["and", "with", "of", "the", "on", "in", "a", "de", "la", "le", "al", "di", "e", "y", "con", "du", "à", "or", "z", "i", "w"]
    private static func quiet(_ s: String) -> String {
        s.lowercased().components(separatedBy: " ").enumerated().map { i, w in
            if i > 0, small.contains(w) { return w }
            guard let f = w.firstIndex(where: \.isLetter) else { return w }
            return w[..<f] + w[f...].prefix(1).uppercased() + w[w.index(after: f)...]
        }.joined(separator: " ")
    }

    static func isName(_ s: String) -> Bool {
        let l = s.lowercased(), letters = s.unicodeScalars.filter(CharacterSet.letters.contains).count
        guard s.count <= 80, letters >= (s.unicodeScalars.contains { $0.value > 0x2E80 } ? 1 : 3) || l.range(of: #"^[a-z]{1,2}\d{2}$"#, options: .regularExpression) != nil, s.split(separator: " ").count <= 12 else { return false }
        let said = words(l)
        // Whole words for words, anywhere for phrases and signs.
        if notDishes.contains(where: { n in n.allSatisfy(\.isLetter) ? said.contains { $0 == n || (n.count > 5 && $0.hasPrefix(n)) } : l.contains(n) }) { return false }
        // Days on their own ("Sunday roast" is a dish), and what's left of an address or "Table for 2" without its number.
        if said.isSubset(of: days) || l.range(of: #"(?:^|[\s,])(?:street|floor|level|block|unit|building|table for|tables? of|gate|phase|route|since|page)$|\d.*\sroad$"#, options: .regularExpression) != nil { return false }
        // "Mon to Fri, 8am" and phone numbers.
        if l.range(of: #"\d{1,2}(?::\d{2})?\s?(?:am|pm)\b|\d{1,2}:\d{2}|\+\d{2,}|\d{3}[ -]\d{3,4}"#, options: .regularExpression) != nil { return false }
        // "From", "Per piece": what stands beside a price, never a dish.
        if said.isSubset(of: besides) || l.range(of: #"\b(?:serves|for|from)$"#, options: .regularExpression) != nil { return false }
        // Dates, and a price that got into the name.
        if !said.isDisjoint(with: months), said.count <= 6, said.contains(where: { $0.allSatisfy(\.isNumber) }) || said.isSubset(of: months.union(days)) { return false }
        if markRe.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil { return false }
        // "slices)": the end of a name whose start wasn't read.
        if let shut = s.firstIndex(of: ")"), !s[..<shut].contains("(") { return false }
        return !s.hasSuffix("?")
    }
    private static let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"]
    private static let besides: Set<String> = ["from", "to", "price", "prices", "per", "each", "only", "starting", "starts", "at", "piece", "pieces", "pc", "pcs", "pax", "person", "persons", "people", "serving", "servings", "g", "gr", "kg", "ml", "cl", "oz", "size",
                                               "small", "medium", "large", "regular", "the", "and", "or", "of", "a", "x"]
    /// Things you'd carry home, not eat. One of them for sale and the page is a shop's, whatever else is on it.
    static func isGoods(_ s: String) -> Bool {
        let w = words(s.lowercased())
        if !w.isDisjoint(with: ["tote", "totes", "tshirt", "shirt", "shirts", "hoodie", "hoodies", "sweatshirt", "apron", "aprons", "tumbler", "tumblers", "keychain", "keychains", "keyring", "sticker", "stickers", "cookbook", "cookbooks", "notebook",
                                "poster", "posters", "postcard", "postcards", "candle", "candles", "giftcard", "hamper", "hampers", "voucher", "vouchers", "merch", "merchandise", "socks", "umbrella", "aeropress", "chemex", "subscription"]) { return true }
        let l = key(s)
        // "'Dine Hard' Tee". On its own it's German for tea.
        if s.range(of: #"['"’”]\s*(?:tee|cap)s?$"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return l.range(of: #"\b(?:book|books|mug|mugs|gift cards?|gift sets?|gift box(?:es)?|t shirts?|baseball cap|filter papers?|whole beans?|wholesale coffee|coffee beans?)$"#, options: .regularExpression) != nil
    }
    private static let days: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "wed", "thu", "fri", "sat", "sun", "to", "and", "daily", "weekdays", "weekends"]
    private static func words(_ l: String) -> Set<String> { Set(l.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }) }

    /// Whether these words tell you about the dish named just before them.
    private static func describes(_ s: String, after name: MenuLine) -> Bool {
        guard !name.heading || s.count > 28 else { return false }
        return s.count > 40 || s.hasSuffix(".") || s.first?.isLowercase == true || (s.contains(",") && !name.text.contains(","))
    }

    private static func isHeading(_ line: MenuLine) -> Bool {
        let s = line.text
        guard s.count <= 60, isTitle(s) else { return false }
        if line.heading { return true }
        return s.split(separator: " ").count <= 5 && !s.contains(",") && !s.hasSuffix(".") && s.first.map { !$0.isLowercase } == true
    }
    /// Words a section could be called.
    private static func isTitle(_ s: String) -> Bool {
        let l = s.lowercased()
        return !s.hasPrefix("(") && s.unicodeScalars.contains(where: CharacterSet.letters.contains) && !["cookie", "©", "http", "@", "copyright", "add to", "view", "click", "download", "back to"].contains { l.contains($0) }
            && l.range(of: #"^(?:v|vg|vegan|vegetarian|gf|new|popular|spicy|n|d|g)$"#, options: .regularExpression) == nil
    }
    private static func isShop(_ title: String) -> Bool {
        let w = words(title.lowercased())
        return !w.isDisjoint(with: ["merch", "merchandise", "retail", "gift", "gifts", "equipment", "accessories", "subscription", "subscriptions", "apparel", "beans"])
    }

    // MARK: Lines into a menu

    /// `local` is the currency of the country the spot is in. Nil: it isn't a menu, or it can't be read cleanly.
    /// `web`: a page is full of numbers that aren't prices (years, steps, counts), so most must say their currency or their cents.
    static func menu(_ lines: [MenuLine], local: String, web: Bool = false) -> MenuText? {
        var lines = lines.map { l -> MenuLine in
            var l = l; l.text = l.text.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines); return l
        }.filter { !$0.text.isEmpty }
        // "Kushiyaki 2" and "PCS" in two boxes: how many you get, not what it costs.
        lines = lines.reduce(into: []) { out, l in
            if let last = out.last, last.text.last?.isNumber == true, l.text.range(of: #"(?i)^(?:pcs?|pieces?|pax|persons?|people|servings?|gr?|kg|ml|cl|oz)\b"#, options: .regularExpression) != nil { out[out.count - 1].text += " " + l.text } else { out.append(l) }
        }
        guard let code = currency(lines.map(\.text), local: local) else { return nil }

        enum Kind { case words, price(Price), dish(String, Price, Bool) }
        var kinds: [Kind] = lines.map { l in
            if let p = onlyPrice(l.text, currency: code.code) { return .price(p) }
            if let e = endPrice(l.text, currency: code.code) { return .dish(e.name, e.price, e.plain) }
            return .words
        }
        // A bare number after words is a price only where that's how this menu is written: most of them, and at least six.
        let plain = kinds.filter { if case .dish(_, _, true) = $0 { true } else { false } }.count
        let marked = kinds.filter { if case .dish(_, _, false) = $0 { true } else if case .price(let p) = $0 { p.mark != nil } else { false } }.count
        if plain < 6 || marked > plain { kinds = kinds.map { if case .dish(_, _, true) = $0 { .words } else { $0 } } }

        if web {
            let all = lines.indices.compactMap { i -> Bool? in
                switch kinds[i] {
                case .words: nil
                case .price(let p), .dish(_, let p, _): p.mark != nil || lines[i].text.range(of: #"\d[.,]\d{2}\b"#, options: .regularExpression) != nil
                }
            }
            if all.filter({ $0 }).count * 10 < all.count * 7 { return nil }
        }

        // Which look the names have. Between one price and the next come a heading, a name and a description, in any mix:
        // the look that turns up before the most prices is the name's.
        var buffers: [[Int]] = [], run: [Int] = []
        for (i, k) in kinds.enumerated() {
            switch k {
            case .words: run.append(i)
            case .price: buffers.append(run); run = []
            case .dish: run = []
            }
        }
        // Different words each time, because a badge ("New") or a stock description repeats and names don't. On a tie the one
        // further from the price: a description sits between them.
        var seen: [String: (said: Set<String>, back: Int)] = [:]
        for b in buffers {
            let near = Array(b.suffix(6))
            for (k, i) in near.enumerated() {
                let s = lines[i].style
                if let again = near.lastIndex(where: { lines[$0].style == s }), again != k { continue }
                seen[s, default: ([], 0)].said.insert(lines[i].text)
                seen[s]!.back += near.count - k
            }
        }
        let styled = Set(lines.map(\.style)).count > 1
        // A look that's the page's own heading, and nearly as common as any: that's the name, and what follows it describes it.
        let headed = Set(lines.filter(\.heading).map(\.style)), most = seen.values.map(\.said.count).max() ?? 0
        let titled = seen.filter { headed.contains($0.key) && $0.value.said.count * 10 >= most * 7 }
        let nameStyle: String? = !styled ? nil : (titled.isEmpty ? seen : titled).max { a, b in
            if a.value.said.count != b.value.said.count { return a.value.said.count < b.value.said.count }
            return a.value.back != b.value.back ? a.value.back < b.value.back : a.key > b.key
        }?.key

        // Some pages write the price first. Read the usual way, every dish would get the next one's price.
        if case .price? = kinds.first(where: { if case .words = $0 { false } else { true } }), let first = buffers.first, buffers.count >= 3, !run.isEmpty {
            if styled, let nameStyle, !first.contains(where: { lines[$0].style == nameStyle }), run.contains(where: { lines[$0].style == nameStyle }) {
                var l: [MenuLine] = [], k: [Kind] = [], held: (MenuLine, Kind)?
                for i in lines.indices {
                    if case .price = kinds[i] { held = (lines[i], kinds[i]); continue }
                    l.append(lines[i]); k.append(kinds[i])
                    if lines[i].style == nameStyle, let h = held { l.append(h.0); k.append(h.1); held = nil }
                }
                lines = l; kinds = k
            } else if !styled, first.isEmpty { return nil }
        }

        // The look of a line that follows a name or a price: descriptions, never headings.
        var follow: [String: Int] = [:]
        for i in lines.indices.dropFirst() where styled {
            if case .words = kinds[i], lines[i].text.count > 28 || lines[i].text.contains(",") { follow[lines[i].style, default: 0] += 1 }
        }
        let describing = follow.max { $0.value < $1.value }?.key ?? "\u{0}"
        var groups: [MenuGroup] = [], had = Set<String>()
        run = []
        var afterDish = false, goods = false
        // How often each look turns up: a section's title is rarer than its dishes, a description isn't.
        let looks = Dictionary(lines.map { ($0.style, 1) }, uniquingKeysWith: +), priced = kinds.filter { if case .words = $0 { false } else { true } }.count
        /// `before`: the lines between the last price and this dish. Names the section they start, if they do.
        func open(_ before: ArraySlice<Int>) {
            func fits(_ i: Int) -> Bool {
                guard isHeading(lines[i]) else { return false }
                guard styled else { return lines[i].heading || !afterDish }
                // Looks like a dish: only a heading if a dish comes straight after it, and the page gives neither a class.
                if lines[i].style == nameStyle { return lines[i].heading && i == before.last && lines[i].style.hasSuffix(".") }
                return lines[i].heading || (lines[i].style != describing && looks[lines[i].style, default: 0] * 2 <= priced)
            }
            guard let h = before.last(where: { lines[$0].heading && fits($0) }) ?? before.last(where: fits) else { return }
            groups.append(MenuGroup(title: clean(lines[h].text), dishes: []))
        }
        func add(_ raw: String, _ p: Price) {
            let name = clean(raw), key = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if isGoods(name), !isShop(groups.last?.title ?? "") { goods = true }
            // The same page is often written twice, once for phones: one dish, once.
            guard isName(name) else { return }
            guard had.insert(key).inserted else {
                // The same name at another price (a starter and a main): which one you had is anybody's guess.
                for g in groups.indices { for d in groups[g].dishes.indices where groups[g].dishes[d].name.caseInsensitiveCompare(name) == .orderedSame && groups[g].dishes[d].price != p.value { groups[g].dishes[d].more = true } }
                return
            }
            if groups.isEmpty { groups.append(MenuGroup(title: "", dishes: [])) }
            groups[groups.count - 1].dishes.append(MenuDish(name: name, price: p.value, more: p.more ? true : nil))
        }
        for (i, k) in kinds.enumerated() {
            switch k {
            case .words: run.append(i)
            case .dish(let name, let p, _):
                open(run[...]); add(name, p); run = []; afterDish = true
            case .price(let p):
                defer { run = []; afterDish = true }
                // A second price straight after the first: another size, in a column of its own.
                if run.isEmpty, let g = groups.indices.last, let d = groups[g].dishes.indices.last, i > 0, case .price = kinds[i - 1], groups[g].dishes[d].price != p.value { groups[g].dishes[d].more = true }
                guard !run.isEmpty else { continue }
                let near = run.suffix(6)
                let fair = near.filter { isName(clean(lines[$0].text)) }
                // One look for everything, or a description that looks like the name: step back over the longer words.
                var c = fair.filter { lines[$0].style == nameStyle }
                if c.isEmpty { c = fair }
                while c.count > 1, describes(lines[c.last!].text, after: lines[c[c.count - 2]]) { c.removeLast() }
                guard let n = c.last else { continue }
                open(run.prefix { $0 < n })
                // Two lines of the names' own look and one price: a long name on two lines, or a dish with no price before this
                // one. "Sourdough Sandwich" alone would be half of either.
                if styled, n > 0, run.contains(n - 1), lines[n - 1].style == nameStyle, lines[n].style == nameStyle, lines[n - 1].style.contains("."), !lines[n - 1].style.hasSuffix("."), isName(clean(lines[n - 1].text)) { continue }
                add(lines[n].text, p)
            }
        }
        if goods { return nil }
        return tidy(MenuText(groups: groups, currency: code.said ? code.code : nil), local: code.code)
    }

    private static let markRe = try! NSRegularExpression(pattern: "(\(MenuMoney.pattern))\\s{0,3}\\d|\\d(?:k|/-)?\\s{0,3}(\(MenuMoney.pattern))(?![A-Za-z])", options: .caseInsensitive)
    /// The currency the page writes, if it fits the country. Another country's prices aren't this spot's menu.
    private static func currency(_ lines: [String], local: String) -> (code: String, said: Bool)? {
        var fits = 0, others: [String: Int] = [:]
        for l in lines {
            guard l.count <= 300, l.contains(where: \.isNumber), let m = markRe.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)), let r = Range(m.range(at: 1), in: l) ?? Range(m.range(at: 2), in: l) else { continue }
            let codes = MenuMoney.meanings(String(l[r]))
            if codes.contains(local) { fits += 1 } else if let c = codes.first { others[c, default: 0] += 1 }
        }
        if let o = others.max(by: { $0.value < $1.value }), o.value > fits, o.value >= 3 {
            // A few countries price in dollars or euros beside their own money; anything else is another branch's page.
            return ["USD", "EUR"].contains(o.key) && ["KHR", "LBP", "MVR", "ZWL", "TRY", "GEL", "ARS", "EGP"].contains(local) ? (o.key, true) : nil
        }
        if local.isEmpty { return ("", false) }
        // "All prices in AED" counts as saying so.
        let told = lines.contains { l in l.count < 200 && l.range(of: "\\b\(local)\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        return (local, fits > 0 || told)
    }

    /// Sections with something in them, and only if the whole reads like a menu.
    static func tidy(_ m: MenuText, local: String) -> MenuText? {
        var m = m
        // Beans under "Retail" are kept apart by the menu itself. A mug among the food means a shop's page, and who knows which
        // of the rest is served at the table.
        m.groups = m.groups.filter { !$0.dishes.isEmpty && !isShop($0.title) }
        if m.dishes.contains(where: { isGoods($0.name) }) { return nil }
        m.groups = m.groups.reduce(into: []) { out, g in
            if let last = out.last, last.title == g.title { out[out.count - 1].dishes += g.dishes } else { out.append(g) }
        }
        // Signs that it was read the wrong way round: a heading for every other dish, or names that are lists of what's in them.
        if m.dishes.count >= 8, m.groups.count * 2 > m.dishes.count { return nil }
        if m.dishes.filter({ $0.name.contains(",") }).count * 3 > m.dishes.count { return nil }
        let all = m.dishes, prices = all.compactMap(\.price).sorted()
        guard all.count >= 5, all.count <= 600, prices.count * 2 >= all.count else { return nil }
        // Real menus have several prices, short names, and nothing absurd in the middle.
        guard Set(prices).count >= min(3, prices.count), !MenuMoney.tooDear(prices[prices.count / 2], local),
              Double(all.filter { $0.name.count <= 45 }.count) / Double(all.count) > 0.6 else { return nil }
        return m
    }

    /// Several parts of one menu (food, drinks, a PDF's pages) as one. A dish already there isn't added again.
    static func join(_ parts: [MenuText]) -> MenuText? {
        guard var out = parts.first else { return nil }
        var had = Set(out.dishes.map { key($0.name) })
        for p in parts.dropFirst() {
            out.currency = out.currency ?? p.currency
            for g in p.groups {
                for d in g.dishes where had.contains(key(d.name)) {
                    for i in out.groups.indices { for j in out.groups[i].dishes.indices where key(out.groups[i].dishes[j].name) == key(d.name) && d.price != nil && out.groups[i].dishes[j].price != d.price { out.groups[i].dishes[j].more = true } }
                }
                let fresh = g.dishes.filter { had.insert(key($0.name)).inserted }
                if !fresh.isEmpty { out.groups.append(MenuGroup(title: g.title, dishes: fresh)) }
            }
        }
        return out
    }

    // MARK: Your dishes on it

    static func key(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Whether what somebody typed is this dish: "tiramisu bowl" is Saddle Tiramisu Bowl. Every word they wrote must be in the
    /// name, or every word of the name in what they wrote, and one shared common word ("chicken") is never enough.
    static func same(_ typed: String, _ name: String) -> Bool {
        func set(_ s: String) -> Set<String> { Set(key(s).split(separator: " ").map { w in w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : String(w) }.filter { !["the", "a", "of", "with", "and", "de", "al"].contains($0) }) }
        let a = set(typed), b = set(name)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        let (few, many) = a.count < b.count ? (a, b) : (b, a)
        return few.count >= 2 && few.isSubset(of: many) && many.count - few.count <= 2
    }
    /// The words of a name, whatever their order, number or little words: "Flat whites" and "flat white" are one dish, "Iced
    /// latte" and "Iced oat latte" are two. Everything we say about a dish (its price, who had it) goes by this.
    static func exact(_ s: String) -> String {
        let k = key(s)
        let w = k.split(separator: " ").map { w in w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : String(w) }.filter { !["the", "a", "of", "with", "and", "de", "al"].contains($0) }
        return w.isEmpty ? k : w.sorted().joined(separator: " ")
    }
}

/// A menu made ready to look things up in, once: a long one is asked about on every letter you type.
struct MenuIndex {
    private var byName: [String: MenuDish] = [:], twice = Set<String>(), keys: [String: String] = [:]
    init(_ dishes: [MenuDish]) {
        for d in dishes {
            keys[d.name] = MenuReading.key(d.name)
            let e = MenuReading.exact(d.name)
            guard !e.isEmpty else { continue }
            if let had = byName[e] { if had != d { twice.insert(e) } } else { byName[e] = d }
        }
    }
    /// The dish of that name. Two that read the same at different prices: neither, so no price is ever a guess.
    func find(_ typed: String) -> MenuDish? {
        let e = MenuReading.exact(typed)
        return twice.contains(e) ? nil : byName[e]
    }
    /// `q` is a `MenuReading.key`.
    func matches(_ d: MenuDish, _ q: String) -> Bool { q.isEmpty || (keys[d.name] ?? MenuReading.key(d.name)).contains(q) }
}

// MARK: - A web page

enum MenuHTML {
    static func menu(_ html: String, local: String) -> MenuText? {
        if isShop(html) { return nil }
        // What the page tells search engines is the cleanest, then what it shows, then the data it draws itself from.
        let said = structured(html, local: local), shown = MenuReading.menu(lines(html), local: local, web: true)
        if let said, said.dishes.count >= (shown?.dishes.count ?? 0) / 2 { return said }
        return shown ?? embedded(html, local: local)
    }

    /// A web shop: it sells to take home or have sent, not what's on the table's menu.
    static func isShop(_ html: String) -> Bool {
        func times(_ p: String) -> Int { (try? NSRegularExpression(pattern: p, options: .caseInsensitive))?.numberOfMatches(in: html, range: NSRange(html.startIndex..., in: html)) ?? 0 }
        return times(#"add(?:ed)? to (?:cart|bag|basket)|class="[^"]*add_to_cart"#) >= 3 || times(#"href="[^"]*/product-category/"#) >= 3 || times(#"href="[^"]*/products?/[^"]"#) >= 5
    }
    /// What the page calls itself: its title and its main heading.
    static func names(_ html: String) -> String {
        func first(_ t: String) -> String {
            guard let re = try? NSRegularExpression(pattern: "<\(t)\\b[^>]*>(.*?)</\(t)\\s*>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return "" }
            return re.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(2).compactMap { Range($0.range(at: 1), in: html).map { decode(html[$0].replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)) } }.joined(separator: " ")
        }
        let h1 = first("h1")
        // An icon can have a title of its own; the page's comes first.
        // And what stands above the first price: "One Za'abeel" over the café's list.
        let top = lines(html), at = top.firstIndex { $0.text.range(of: #"\d"#, options: .regularExpression) != nil && MenuReading.onlyPrice($0.text, currency: "") != nil } ?? min(6, top.count)
        return first("title") + " " + (h1.contains(where: \.isLetter) ? h1 : first("h2")) + " " + top[..<at].suffix(8).filter { $0.text.count <= 40 }.map(\.text).joined(separator: " ")
    }

    // MARK: What it shows

    private static let blocks: Set<String> = ["p", "div", "li", "ul", "ol", "dl", "dt", "dd", "tr", "td", "th", "table", "section", "article", "header", "main", "aside", "figure", "figcaption", "br", "hr",
                                              "h1", "h2", "h3", "h4", "h5", "h6", "button", "label", "option", "summary", "details", "blockquote", "a", "span", "strong", "b"]
    private static let drop = ["script", "style", "noscript", "svg", "nav", "footer", "select", "template", "head", "iframe", "form"]
    private static let empty: Set<String> = ["br", "hr", "img", "input", "meta", "link", "source", "wbr", "area", "base", "col", "embed", "track"]

    /// The words on the page, one line per box, each with the box it sat in.
    static func lines(_ html: String) -> [MenuLine] {
        var s = html.replacingOccurrences(of: "<!--.*?-->", with: "", options: .regularExpression)
        for t in drop { s = s.replacingOccurrences(of: "(?is)<\(t)\\b[^>]*>.*?</\(t)\\s*>", with: " ", options: .regularExpression) }
        // Strikethrough is the old price.
        for t in ["del", "s", "strike"] { s = s.replacingOccurrences(of: "(?is)<\(t)(?:\\s[^>]*)?>.*?</\(t)\\s*>", with: " ", options: .regularExpression) }
        var out: [MenuLine] = [], stack: [(tag: String, look: String)] = [], text = "", look = "", heading = false
        func flush() {
            let t = decode(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !t.isEmpty { out.append(MenuLine(text: t, heading: heading, style: look)) }
            text = ""
        }
        var i = s.startIndex
        while i < s.endIndex {
            guard let open = s[i...].firstIndex(of: "<") else { note(s[i...]); break }
            note(s[i..<open])
            guard let close = s[open...].firstIndex(of: ">") else { break }
            let inside = s[s.index(after: open)..<close]
            i = s.index(after: close)
            let closing = inside.first == "/"
            let tag = String(inside.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }).lowercased()
            guard !tag.isEmpty else { continue }
            // A span is a line of its own only when it has a class, as shop pages do; plain emphasis stays in its sentence.
            let boxed = blocks.contains(tag) && !(["span", "strong", "b", "a"].contains(tag) && attribute("class", inside) == nil && !closing)
            if boxed { if closing || !["span", "strong", "b", "a"].contains(tag) || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { flush() } }
            if empty.contains(tag) || inside.last == "/" { continue }
            if closing {
                if let at = stack.lastIndex(where: { $0.tag == tag }) { stack.removeSubrange(at...) }
            } else {
                stack.append((tag, tag + "." + (attribute("class", inside) ?? "").split(whereSeparator: \.isWhitespace).prefix(3).joined(separator: ".")))
            }
        }
        flush()
        func note(_ t: Substring) {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !t.allSatisfy(\.isWhitespace) {
                look = stack.last { $0.tag != "strong" && $0.tag != "b" && $0.tag != "em" && $0.tag != "i" }?.look ?? ""
                heading = stack.contains { $0.tag.count == 2 && $0.tag.first == "h" && $0.tag.last!.isNumber }
            }
            text += t
        }
        return rejoin(out)
    }

    /// "AED" and "45" in two boxes are one price.
    private static func rejoin(_ lines: [MenuLine]) -> [MenuLine] {
        var out: [MenuLine] = []
        for l in lines {
            if let last = out.last {
                let mark = !MenuMoney.meanings(last.text).isEmpty, number = last.text.range(of: #"^\d[\d.,]*$"#, options: .regularExpression) != nil
                if mark, l.text.first?.isNumber == true, l.text.count < 12 { out[out.count - 1].text += " " + l.text; continue }
                if number, !MenuMoney.meanings(l.text).isEmpty { out[out.count - 1].text += " " + l.text; continue }
            }
            out.append(l)
        }
        return out
    }

    static func attribute(_ name: String, _ tag: Substring) -> String? {
        // Read by hand: this runs for every box on a page, and a pattern each time took seconds on a long one.
        var from = tag.startIndex
        while let r = tag.range(of: name, options: .caseInsensitive, range: from..<tag.endIndex) {
            from = r.upperBound
            if r.lowerBound > tag.startIndex, let c = tag[..<r.lowerBound].last, !c.isWhitespace, c != "\"", c != "'" { continue }
            var rest = tag[r.upperBound...].drop(while: \.isWhitespace)
            guard rest.first == "=" else { continue }
            rest = rest.dropFirst().drop(while: \.isWhitespace)
            guard let q = rest.first else { return nil }
            let v = String(q == "\"" || q == "'" ? rest.dropFirst().prefix { $0 != q } : rest.prefix { !$0.isWhitespace && $0 != ">" }).trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? nil : decode(v)
        }
        return nil
    }

    private static let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "rsquo": "\u{2019}", "lsquo": "\u{2018}", "rdquo": "\u{201D}", "ldquo": "\u{201C}", "ndash": "–", "mdash": "—",
                                   "hellip": "…", "eacute": "é", "egrave": "è", "ecirc": "ê", "agrave": "à", "acirc": "â", "ccedil": "ç", "ntilde": "ñ", "oacute": "ó", "aacute": "á", "iacute": "í", "uacute": "ú", "uuml": "ü", "ouml": "ö",
                                   "auml": "ä", "szlig": "ß", "icirc": "î", "ocirc": "ô", "ucirc": "û", "ugrave": "ù", "oslash": "ø", "aring": "å", "aelig": "æ", "Eacute": "É", "pound": "£", "euro": "€", "yen": "¥", "middot": "·", "bull": "•", "deg": "°", "frac12": "½", "times": "×", "reg": "", "trade": "", "shy": "", "zwnj": "", "zwj": ""]
    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let e = s[i...].prefix(12).firstIndex(of: ";") {
                let n = String(s[s.index(after: i)..<e])
                var got = entities[n]
                if n.hasPrefix("#x") || n.hasPrefix("#X") { got = UInt32(n.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                else if n.hasPrefix("#") { got = UInt32(n.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                if let got { out += got; i = s.index(after: e); continue }
            }
            out.append(s[i]); i = s.index(after: i)
        }
        return out
    }

    // MARK: What it tells search engines (schema.org)

    static func scripts(_ html: String, type: String) -> [Any] {
        guard let re = try? NSRegularExpression(pattern: "<script\\b[^>]*type\\s*=\\s*[\"']\(type)[\"'][^>]*>(.*?)</script>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(20).compactMap { m in
            guard let r = Range(m.range(at: 1), in: html), html[r].utf8.count < 4_000_000 else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(html[r].utf8), options: .fragmentsAllowed)
        }
    }

    private static func structured(_ html: String, local: String) -> MenuText? {
        var groups: [MenuGroup] = [], said: [String: Int] = [:], had: [String: Double?] = [:], twice = Set<String>()
        func type(_ d: [String: Any], _ t: String) -> Bool { (d["@type"] as? String) == t || (d["@type"] as? [String])?.contains(t) == true }
        func dish(_ d: [String: Any]) -> MenuDish? {
            guard let n = d["name"] as? String else { return nil }
            let name = MenuReading.clean(decode(n))
            guard MenuReading.isName(name) else { return nil }
            let offers = (d["offers"] as? [[String: Any]]) ?? (d["offers"] as? [String: Any]).map { [$0] } ?? []
            let prices = offers.compactMap { o in number(o["price"] ?? o["lowPrice"], local) }
            for c in offers.compactMap({ $0["priceCurrency"] as? String }) { said[c.uppercased(), default: 0] += 1 }
            let k = name.lowercased()
            if let before = had[k] { if before != prices.first { twice.insert(k) }; return nil }
            had[k] = .some(prices.first)
            return MenuDish(name: name, price: prices.first, more: Set(prices).count > 1 ? true : nil)
        }
        func list(_ v: Any?) -> [[String: Any]] { (v as? [[String: Any]]) ?? (v as? [String: Any]).map { [$0] } ?? (v as? [Any])?.compactMap { $0 as? [String: Any] } ?? [] }
        func walk(_ v: Any, _ depth: Int) {
            guard depth < 14 else { return }
            if let a = v as? [Any] { a.forEach { walk($0, depth + 1) }; return }
            guard let d = v as? [String: Any] else { return }
            if type(d, "MenuSection") || type(d, "Menu") {
                let dishes = list(d["hasMenuItem"]).compactMap(dish)
                if !dishes.isEmpty { groups.append(MenuGroup(title: MenuReading.clean(decode(d["name"] as? String ?? "")), dishes: dishes)) }
            }
            for (k, x) in d.sorted(by: { $0.key < $1.key }) where k != "hasMenuItem" { walk(x, depth + 1) }
        }
        scripts(html, type: "application/ld\\+json").forEach { walk($0, 0) }
        for g in groups.indices { for d in groups[g].dishes.indices where twice.contains(groups[g].dishes[d].name.lowercased()) { groups[g].dishes[d].more = true } }
        let code = said.max { $0.value < $1.value }?.key
        if let code, !local.isEmpty, code != local { return nil }
        return MenuReading.tidy(MenuText(groups: groups, currency: code), local: local)
    }

    private static func number(_ v: Any?, _ local: String) -> Double? {
        let n = (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap { s in
            s.range(of: #"\d[\d.,]*"#, options: .regularExpression).flatMap { MenuMoney.number(String(s[$0]), currency: local) }
        }
        return n.flatMap { MenuMoney.sane($0, local) ? $0 : nil }
    }

    // MARK: The data it draws itself from

    /// Pages drawn by script keep their menu in a block of data. Anything in it with a name and a price, in a list of at least three.
    private static func embedded(_ html: String, local: String) -> MenuText? {
        let names = ["name", "title", "itemName", "item_name", "label"], costs = ["displayPrice", "formattedPrice", "price", "basePrice", "base_price", "priceValue", "itemPrice"]
        var groups: [MenuGroup] = [], had = Set<String>(), bare: [Double] = []
        func dish(_ d: [String: Any]) -> MenuDish? {
            guard let n = names.lazy.compactMap({ d[$0] as? String }).first, let c = costs.lazy.compactMap({ d[$0] }).first else { return nil }
            let inner = (c as? [String: Any]).flatMap { $0["value"] ?? $0["amount"] ?? $0["formatted"] } ?? c
            let name = MenuReading.clean(decode(n))
            guard let p = number(inner, local), MenuReading.isName(name) else { return nil }
            // A whole number with no currency beside it: 350 can be three fifty.
            if "\(inner)".allSatisfy(\.isNumber) { bare.append(p) }
            return MenuDish(name: name, price: p)
        }
        func walk(_ v: Any, _ title: String, _ depth: Int) {
            guard depth < 24 else { return }
            if let a = v as? [Any] {
                let dishes = a.compactMap { ($0 as? [String: Any]).flatMap(dish) }
                if dishes.count >= 3 {
                    for d in dishes where had.contains(d.name.lowercased()) {
                        for g in groups.indices { for j in groups[g].dishes.indices where groups[g].dishes[j].name.lowercased() == d.name.lowercased() && groups[g].dishes[j].price != d.price { groups[g].dishes[j].more = true } }
                    }
                    let fresh = dishes.filter { had.insert($0.name.lowercased()).inserted }
                    if !fresh.isEmpty { groups.append(MenuGroup(title: title, dishes: fresh)) }
                    return
                }
                a.forEach { walk($0, title, depth + 1) }
                return
            }
            guard let d = v as? [String: Any] else { return }
            let own = names.lazy.compactMap { d[$0] as? String }.first.map { MenuReading.clean(decode($0)) }
            for (_, x) in d.sorted(by: { $0.key < $1.key }) where x is [Any] || x is [String: Any] { walk(x, own.flatMap { $0.count <= 50 ? $0 : nil } ?? title, depth + 1) }
        }
        scripts(html, type: "application/json").forEach { walk($0, "", 0) }
        // Shops often count in cents. If these could be, no price is better than one a hundred times too high.
        let whole = bare.sorted()
        if whole.count * 2 > groups.flatMap(\.dishes).count, whole[whole.count / 2] >= MenuMoney.couldBeCents(local) { return nil }
        return MenuReading.tidy(MenuText(groups: groups, currency: nil), local: local)
    }

    // MARK: When it last changed

    /// The date the page gives for itself, or nil.
    static func modified(_ html: String) -> Date? {
        for p in [#"(?is)<meta[^>]+(?:article:modified_time|og:updated_time)[^>]+content=["']([^"']+)"#, #""dateModified"\s*:\s*"([^"]+)""#] {
            guard let re = try? NSRegularExpression(pattern: p), let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)), let r = Range(m.range(at: 1), in: html) else { continue }
            if let d = day(String(html[r])) { return d }
        }
        return nil
    }
    static func day(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        // Noon: midnight in London is still the day before in New York.
        return s.count >= 10 ? f.date(from: String(s.prefix(10)))?.addingTimeInterval(43_200) : nil
    }
    /// "Wed, 23 Sep 2026 10:11:12 GMT"
    static func httpDate(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: s)
    }
}

// MARK: - Which link is the menu

struct MenuLink: Hashable {
    enum Form: String, Codable { case page, pdf, picture }
    var url: URL
    var words: String
    var form: Form
    var score: Int
}

enum MenuLinks {
    private static let menuWords = ["menu", "menus", "menú", "menù", "carta", "cartas", "speisekarte", "speisekarten", "cardápio", "cardapio", "ementa", "meny", "menukort", "menükarte", "karta", "la-carte", "carte", "ruokalista", "étlap", "jídelní",
                                    "菜單", "菜单", "餐單", "メニュー", "お品書き", "메뉴", "เมนู", "قائمة", "المنيو", "منيو", "меню"]
    private static let foodWords = ["food", "drinks", "drink", "eat", "dishes", "our-food", "coffee", "cocktails", "wine", "breakfast", "lunch", "dinner", "brunch"]
    private static let otherwise = ["catering", "event", "private", "wedding", "corporate", "group", "christmas", "festive", "xmas", "nye", "new-year", "newyear", "valentine", "ramadan", "iftar", "easter", "mothers-day", "thanksgiving", "career", "job",
                                    "gift", "voucher", "allergen", "nutrition", "privacy", "terms", "cookie", "policy", "login", "account", "cart", "checkout", "press", "blog", "news", "recipe", "franchise", "wp-json", "feed", "sitemap", "contact"]

    /// Links on a page that could be the menu, best first.
    static func find(_ html: String, base: URL) -> [MenuLink] {
        guard let re = try? NSRegularExpression(pattern: "<a\\b([^>]*)>(.{0,600}?)</a>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        var best: [String: MenuLink] = [:], order: [String] = []
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(600) {
            guard let a = Range(m.range(at: 1), in: html), let b = Range(m.range(at: 2), in: html), let h = MenuHTML.attribute("href", html[a]),
                  let u = URL(string: h.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "%20"), relativeTo: base)?.absoluteURL,
                  ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { continue }
            let alt = MenuHTML.attribute("aria-label", html[a]) ?? MenuHTML.attribute("title", html[a]) ?? html[b].range(of: "<img", options: .caseInsensitive).flatMap { MenuHTML.attribute("alt", html[$0.lowerBound..<b.upperBound]) } ?? ""
            let inner = MenuHTML.decode(html[b].replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            let words = inner.isEmpty ? alt : inner
            // The same page again, further down it: "#drinks".
            if u.fragment != nil, plain(u) == plain(base) { continue }
            guard let l = judge(u, words) else { continue }
            let k = plain(u)
            if let had = best[k] { if l.score > had.score { best[k] = l } } else { best[k] = l; order.append(k) }
        }
        return order.compactMap { best[$0] }.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element)
    }

    static func plain(_ u: URL) -> String { ((u.host ?? "").replacingOccurrences(of: "www.", with: "") + "/" + u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + (u.query.map { "?" + $0 } ?? "")).lowercased() }

    static func form(_ u: URL) -> MenuLink.Form {
        switch u.pathExtension.lowercased() { case "pdf": .pdf; case "jpg", "jpeg", "png", "webp": .picture; default: .page }
    }

    static func judge(_ u: URL, _ words: String) -> MenuLink? {
        let said = words.lowercased(), path = (u.path.removingPercentEncoding ?? u.path).lowercased(), all = tokens(said).union(tokens(path))
        let whole = said + " " + path
        func has(_ l: [String]) -> Bool { l.contains { w in w.unicodeScalars.allSatisfy(\.isASCII) || w.first!.isLetter && w.unicodeScalars.allSatisfy { $0.value < 0x250 } ? all.contains(w) || (w.contains("-") && whole.contains(w)) : whole.contains(w) } }
        guard !otherwise.contains(where: { all.contains($0) || ($0.contains("-") && whole.contains($0)) || all.contains($0 + "s") }), said.count <= 90 else { return nil }
        let form = form(u)
        var score = 0
        if has(menuWords) || all.contains(where: { $0.hasPrefix("menu") && $0.count <= 8 }) { score = tokens(said).contains(where: { menuWords.contains($0) }) ? 10 : 8 }
        else if form == .page, has(foodWords), said.split(separator: " ").count <= 4 { score = 4 }
        guard score > 0 else { return nil }
        if path.contains("/product") || path.contains("/collections/") || path.contains("/shop/") { return nil }
        return score > 0 ? MenuLink(url: u, words: words, form: form, score: score) : nil
    }
    static func tokens(_ s: String) -> Set<String> { Set(s.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }) }

    // MARK: Branches

    /// Where a menu can be from, as sites write it, by country code.
    fileprivate static let countries: [String: [String]] = [
        "AE": ["uae", "dubai", "abu dhabi", "sharjah", "emirates", "ajman", "ras al khaimah"], "SA": ["ksa", "saudi", "riyadh", "jeddah", "khobar"], "QA": ["qatar", "doha"], "KW": ["kuwait"], "BH": ["bahrain", "manama"], "OM": ["oman", "muscat"],
        "GB": ["uk", "london", "manchester", "edinburgh", "united kingdom"], "SG": ["singapore"], "TH": ["thailand", "bangkok", "phuket"], "MY": ["malaysia", "kuala lumpur"], "HK": ["hong kong"], "ID": ["indonesia", "jakarta", "bali"],
        "US": ["usa", "new york", "los angeles", "miami", "chicago"], "IN": ["india", "mumbai", "delhi", "bangalore"], "EG": ["egypt", "cairo"], "JO": ["jordan", "amman"], "LB": ["lebanon", "beirut"], "TR": ["turkey", "istanbul"], "FR": ["france", "paris"],
        "ES": ["spain", "madrid", "barcelona"], "IT": ["italy", "milan", "rome"], "DE": ["germany", "berlin", "munich"], "JP": ["japan", "tokyo"], "AU": ["australia", "sydney", "melbourne"], "PH": ["philippines", "manila"], "VN": ["vietnam", "hanoi", "saigon"],
    ]
    /// The ones above that are the country itself, and so say nothing about which of its branches.
    fileprivate static let whole: Set<String> = ["uae", "emirates", "ksa", "saudi", "qatar", "kuwait", "bahrain", "oman", "uk", "united kingdom", "singapore", "thailand", "malaysia", "hong kong", "indonesia", "usa", "india", "egypt", "jordan",
                                             "lebanon", "turkey", "france", "spain", "italy", "germany", "japan", "australia", "philippines", "vietnam"]
    private static let parts: Set<String> = ["food", "drink", "drinks", "beverage", "beverages", "breakfast", "lunch", "dinner", "brunch", "wine", "wines", "coffee", "tea", "dessert", "desserts", "cocktail", "cocktails", "bar", "main", "all", "day", "a", "la", "carte",
                                             "full", "our", "the", "view", "see", "download", "pdf", "menu", "menus", "carta", "kids", "daily", "set", "tasting", "evening", "weekend", "weekday", "and", "page", "open", "here", "click", "new", "winter", "summer", "spring", "autumn",
                                             "english", "en", "ar", "arabic", "2024", "2025", "2026", "2027", "html", "php", "www", "com", "wp", "content", "uploads", "files", "file", "static", "assets", "pages", "bites", "snacks", "sweet", "savoury", "savory", "speisekarte", "restaurant"]

    /// `asks`: there are several and nothing says which is this spot's, so `others` is the question and `same` is empty.
    struct Choice { var same: [MenuLink]; var others: [MenuLink]; var asks = false }
    /// Which of these are this spot's: another country's go, one named after this branch wins, food and drinks belong together,
    /// and what's left is a choice only the person can make.
    static func choose(_ links: [MenuLink], name: String, area: String, city: String, country: String) -> Choice {
        guard let top = links.first?.score, top >= 8 else { return Choice(same: Array(links.prefix(3)), others: []) }
        let strong = links.filter { $0.score >= 8 }
        func text(_ l: MenuLink) -> String { " " + tokensInOrder(l.words + " " + (l.url.path.removingPercentEncoding ?? "")).joined(separator: " ") + " " }
        let here = strong.filter { l in
            let t = text(l), mine = countries[country] ?? []
            return mine.contains { t.contains(" \($0) ") } || !countries.contains { c, w in c != country && w.contains { t.contains(" \($0) ") } }
        }
        guard !here.isEmpty else { return Choice(same: [], others: strong) }
        // Another city's in the same country: the Manchester menu isn't Soho's, though it's yours to pick.
        let town = " " + tokensInOrder(city + " " + area).joined(separator: " ") + " "
        let away = here.filter { l in let t = text(l); return (countries[country] ?? []).contains { !whole.contains($0) && !town.contains(" \($0) ") && t.contains(" \($0) ") } && !(countries[country] ?? []).contains { !whole.contains($0) && town.contains(" \($0) ") && t.contains(" \($0) ") } }
        if !away.isEmpty {
            let near = links.filter { !away.contains($0) }
            guard here.count > away.count else { return Choice(same: [], others: away, asks: true) }
            var c = choose(near, name: name, area: area, city: city, country: country)
            c.others += away
            return c
        }
        func words(_ s: String) -> Set<String> { Set(tokensInOrder(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))) }
        // What each says beyond "menu" and the parts of a meal.
        let spot = words(name), place = words(area).union(words(city))
        let ownHost = words((links[0].url.host ?? "").replacingOccurrences(of: ".", with: " "))
        func extra(_ l: MenuLink) -> Set<String> { words(text(l)).subtracting(parts).subtracting(ownHost).subtracting(Set((countries[country] ?? []).filter(whole.contains).flatMap { words($0) })).filter { !$0.allSatisfy(\.isNumber) } }
        let named = here.map { l in (l, extra(l).intersection(place.union(spot)).count, extra(l).subtracting(place).subtracting(spot).count) }
        let bestHit = named.map(\.1).max() ?? 0
        if bestHit > 0 {
            let hits = named.filter { $0.1 == bestHit }, exact = hits.map(\.2).min() ?? 0
            let same = hits.filter { $0.2 == exact }.map(\.0)
            // "Dubai Mall" and "Dubai Marina" both say Dubai, and a spot in Al Wasl is neither. Only its own name or area settles it.
            let own = spot.union(words(area)), rest = Set(same.map { extra($0).subtracting(place).subtracting(spot) })
            if here.count > 1, exact > 0, rest.count > 1 || !same.contains(where: { !extra($0).isDisjoint(with: own) }) { return Choice(same: [], others: here, asks: true) }
            // Plain food and drinks pages beside a branch's own belong to every branch.
            return Choice(same: Array(same.prefix(4)), others: here.filter { !same.contains($0) && !extra($0).isEmpty })
        }
        let plain = here.filter { extra($0).isEmpty }
        if !plain.isEmpty { return Choice(same: Array(plain.prefix(4)), others: here.filter { !plain.contains($0) }) }
        // One menu, whatever it's called. Several, and none of them named for here: another branch's prices would be worse than none.
        return here.count == 1 ? Choice(same: here, others: []) : Choice(same: [], others: here, asks: true)
    }
    static func tokensInOrder(_ s: String) -> [String] { s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty } }
}

// MARK: - Whether it's this spot's

/// A spot's site, and what on it can be this spot's menu. Another branch's dishes, or a bakery's web shop, are worse than no
/// dishes at all: whenever it isn't clear, the answer is no, and the page offers their site to open instead.
struct MenuSite {
    let name, area, city, country: String
    /// Where the site is, once it has sent us on.
    let home: URL
    /// The site is for several places, so a menu has to say it's this one's.
    let several: Bool
    private let mine: Set<String>, kinds: Set<String>

    private static let shops: Set<String> = ["shop", "shops", "store", "eshop", "webshop", "estore", "bakery", "gift", "gifts", "giftcard", "giftcards", "merch", "merchandise", "retail", "hamper", "hampers", "wholesale", "cart", "checkout"]
    /// Hosts that only hold a site's files.
    private static let files: Set<String> = ["cdn", "static", "assets", "media", "files", "images", "img", "uploads"]
    private static let areas: [String: [String]] = [
        "AE": ["dubai marina", "marina", "jbr", "jlt", "difc", "downtown", "dubai hills", "dubai mall", "mall of the emirates", "city walk", "business bay", "palm jumeirah", "the palm", "jumeirah", "umm suqeim", "al quoz", "alserkal", "al wasl", "dar wasl", "al safa",
               "mirdif", "mirdiff", "deira", "bur dubai", "karama", "satwa", "al barsha", "barsha heights", "motor city", "silicon oasis", "sports city", "bluewaters", "la mer", "festival city", "creek harbour", "expo city", "al khawaneej", "nad al sheba", "one zaabeel", "one za abel", "one zabeel",
               "zabeel", "al fahidi", "al seef", "ibn battuta", "jebel ali", "media city", "internet city", "production city", "al ain", "yas", "saadiyat", "al reem", "al maryah", "al bateen", "galleria", "khalidiya", "al qana", "aljada", "al jada", "dxb", "the greens", "arabian ranches", "town square", "damac hills"],
        "SG": ["orchard", "marina bay", "marina square", "sentosa", "holland village", "tiong bahru", "katong", "joo chiat", "dempsey", "raffles city", "raffles place", "jewel", "changi", "tanjong pagar", "keong saik", "duxton", "bugis", "clarke quay", "robertson quay", "boat quay",
               "river valley", "novena", "serangoon", "siglap", "east coast", "bukit timah", "funan", "vivocity", "suntec", "paragon", "takashimaya", "great world", "telok ayer", "amoy street", "ann siang", "club street", "chinatown", "little india", "kampong glam", "haji lane",
               "arab street", "beach road", "harding road", "ann siang hill", "martin road", "mohamed sultan", "stanley street", "cluny court", "tampines", "jurong", "punggol", "woodlands", "yishun", "bishan", "paya lebar", "one north", "fusionopolis", "harbourfront", "quayside isle", "jalan besar", "outram", "guoco tower", "capitaspring", "centrepoint", "wisma atria", "forum"],
        "GB": ["soho", "shoreditch", "mayfair", "covent garden", "camden", "borough", "brixton", "islington", "marylebone", "fitzrovia", "notting hill", "chelsea", "kensington", "hackney", "dalston", "clapham", "battersea", "canary wharf", "kings cross", "king s cross", "white city", "leeds", "bristol", "birmingham", "liverpool", "glasgow", "brighton", "oxford", "cambridge", "bath"],
    ]
    /// Kinds of places a branch is named for.
    private static let venues: Set<String> = ["hotel", "residence", "residences", "mall", "airport", "tower", "towers", "plaza", "intercontinental", "hilton", "marriott", "sheraton", "hyatt", "souk", "resort", "arcade", "outlet", "terminal"]
    /// Words that don't say which branch.
    private static let loose: Set<String> = ["the", "al", "of", "and", "city", "town", "street", "road", "bay", "place", "square", "village", "restaurant", "restaurants", "bistro", "kitchen", "at", "by", "in", "st", "rd", "menu", "food", "dining"]

    private static func words(_ s: String) -> [String] { MenuLinks.tokensInOrder(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
    private static func line(_ s: String) -> String { " " + words(s).joined(separator: " ") + " " }
    private static func path(_ u: URL) -> String { u.path.removingPercentEncoding ?? u.path }

    init(name: String, area: String, city: String, country: String, home: URL, html: String) {
        self.name = name; self.area = area; self.city = city; self.country = country; self.home = home
        let brand = Set(Self.words(MenuHTML.names(html))), host = Self.words(home.host ?? "").joined(separator: " ")
        let of = Set(Self.words(city)).union(Self.loose), kinds: Set<String> = ["cafe", "house", "truck", "bar", "kiosk", "express", "bakery", "roastery", "lounge", "beach", "garden", "rooftop"]
        // The brand's own words are on every branch's page. "Café" isn't the brand where there's also a truck.
        mine = Set(Self.words(area)).union(Set(Self.words(name)).filter { !brand.contains($0) && !host.contains($0) }).subtracting(of)
        self.kinds = Set(Self.words(name)).intersection(kinds)
        // What its links lead to: two places, or a page of them.
        let links = Self.links(html, home), said = links.map { Self.line($0.words + " " + Self.path($0.url)) }
        let here = (Self.areas[country] ?? []) + (MenuLinks.countries[country] ?? []).filter { !MenuLinks.whole.contains($0) && !Self.words(city).contains($0) && $0 != city.lowercased() }
        var found = Set<String>()
        for t in said { if let a = here.filter({ t.contains(" \($0) ") }).max(by: { $0.count < $1.count }) { found.insert(a) } }
        let listed = said.contains { t in ["locations", "branches", "outlets", "our restaurants", "our cafes", "our stores", "our shops", "our venues", "find a store", "store locator", "sucursales", "standorte"].contains { t.contains(" \($0) ") } }
        several = found.count >= 2 || listed
    }

    private static func links(_ html: String, _ base: URL) -> [(words: String, url: URL)] {
        guard let re = try? NSRegularExpression(pattern: "<a\\b([^>]*)>(.{0,400}?)</a>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return re.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(400).compactMap { m in
            guard let a = Range(m.range(at: 1), in: html), let b = Range(m.range(at: 2), in: html), let h = MenuHTML.attribute("href", html[a]), let u = URL(string: h.trimmingCharacters(in: .whitespaces), relativeTo: base)?.absoluteURL else { return nil }
            return (MenuHTML.decode(html[b].replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)), u)
        }
    }

    private static func bare(_ u: URL) -> String { let h = (u.host ?? "").lowercased(); return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
    /// "burntends.com.sg" of "bakery.burntends.com.sg".
    private static func root(_ h: String) -> String {
        let p = h.split(separator: "."), two = p.count >= 3 && p[p.count - 1].count == 2 && p[p.count - 2].count <= 3
        return p.suffix(two ? 3 : 2).joined(separator: ".")
    }
    /// Never a shop, a bakery's counter or a gift page, unless that's what the spot is.
    func isShop(_ u: URL, _ words: String = "") -> Bool {
        let sub = Self.words(Self.bare(u)).filter { !Self.words(Self.bare(home)).contains($0) }
        return !Set(sub + Self.words(words) + Self.words(Self.path(u))).intersection(Self.shops).subtracting(Self.words(name)).isEmpty
    }
    /// Whether to read it at all: the site itself, and files wherever a site builder keeps them. Another subdomain is another business.
    func reads(_ u: URL, _ words: String = "") -> Bool {
        if isShop(u, words) { return false }
        let a = Self.bare(u), b = Self.bare(home)
        if a == b { return true }
        guard MenuLinks.form(u) != .page else { return false }
        return Self.root(a) != Self.root(b) || Self.files.contains(String(a.prefix { $0 != "." }))
    }

    /// Whether what a link and its page call themselves is this spot. `under`: it hangs off a page that already is.
    func fits(_ u: URL, words: String, names: String = "", under: Bool = false) -> Bool {
        let link = Self.line(words + " " + Self.path(u)), all = Self.line(words + " " + Self.path(u) + " " + names)
        let own = Self.line(area + " " + name + " " + city), town = Self.line(city + " " + area)
        // Another country or city, and not this one as well.
        let cities = MenuLinks.countries.flatMap { c, w in w.map { (c, $0) } }.filter { all.contains(" \($0.1) ") }
        let away = cities.contains { c, w in c != country || (!MenuLinks.whole.contains(w) && !town.contains(" \(w) ")) }
        if away, !all.contains(Self.line(city)) || city.isEmpty { return false }
        // Another part of town, and not this one as well.
        let parts = (Self.areas[country] ?? []).filter { all.contains(" \($0) ") }
        func isMine(_ a: String) -> Bool { !Set(Self.words(a)).subtracting(Self.loose).subtracting(Self.words(city)).isDisjoint(with: mine) || own.contains(" \(a) ") }
        if !parts.isEmpty, !parts.contains(where: isMine) { return false }
        // A row of branches to pick from, and the page opens on one of them: whose prices these are, it doesn't say to us.
        let linked = parts.filter { link.contains(" \($0) ") }
        if linked.isEmpty, Set(parts.map { a in parts.filter { $0.contains(a) }.max { $0.count < $1.count } ?? a }).count >= 3 { return false }
        let at = Set(Self.words(link)).intersection(Self.venues)
        if !at.isEmpty, at.isDisjoint(with: Self.words(own)) { return false }
        if !several || under { return true }
        return !mine.isDisjoint(with: Self.words(all)) || !kinds.isDisjoint(with: Self.words(link)) || parts.contains(where: isMine)
    }
}

// MARK: - Words with places on a page (a PDF or a photo)

/// A piece of text and where it sits, from the top left. Everything is measured in page widths, so a gap across and a
/// letter's height can be compared.
struct MenuPiece { var text: String; var x, y, w, h: Double }

/// Words where a photo has them: their four corners, in widths of the photo, down from the top. A menu in a hand is never quite straight.
struct MenuBox {
    var text: String
    var topLeft, topRight, bottomRight, bottomLeft: SIMD2<Double>
    fileprivate var along: SIMD2<Double> { (topRight - topLeft + bottomRight - bottomLeft) / 2 }
    fileprivate var centre: SIMD2<Double> { (topLeft + topRight + bottomRight + bottomLeft) / 4 }
}

enum MenuLayout {
    /// Turns the page upright and flattens what the angle of the photo did to it, so a price is level with its own dish and not the next one.
    static func straight(_ boxes: [MenuBox]) -> [MenuPiece] {
        func long(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
        // Which way the words run: longer ones say it best. A logo or a stamp at its own angle doesn't count the second time.
        var way = boxes.reduce(SIMD2<Double>.zero) { $0 + $1.along * long($1.along) }
        for _ in 0..<2 where long(way) > 0 {
            let unit = way / long(way)
            way = boxes.filter { ($0.along * unit).sum() > 0.85 * long($0.along) }.reduce(.zero) { $0 + $1.along * long($1.along) }
        }
        let u = long(way) > 0 ? way / long(way) : SIMD2(1, 0)
        func turned(_ p: SIMD2<Double>) -> SIMD2<Double> { SIMD2(p.x * u.x + p.y * u.y, p.y * u.x - p.x * u.y) }
        struct Turned { var text: String, c: SIMD2<Double>, w: Double, h: Double, slope: Double }
        let all = boxes.map { b -> Turned in
            let a = turned(b.along), down = (b.bottomLeft - b.topLeft + b.bottomRight - b.topRight) / 2
            return Turned(text: b.text, c: turned(b.centre), w: long(b.along), h: long(down), slope: a.x > 0 ? a.y / a.x : 9)
        }
        // Seen from an angle, the lines fan out: how steep they are changes across and down the page.
        let good = all.filter { $0.w > $0.h * 3 && abs($0.slope) < 0.35 }
        let mid = good.isEmpty ? .zero : good.reduce(SIMD2<Double>.zero) { $0 + $1.c } / Double(good.count)
        var fit = [0.0, 0, 0]
        if good.count >= 6 {
            var trust = good.map { $0.w * $0.w }
            for _ in 0..<4 {
                var m = [[0.0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]
                for (g, t) in zip(good, trust) {
                    let v = [1, g.c.x - mid.x, g.c.y - mid.y]
                    for i in 0..<3 { for j in 0..<3 { m[i][j] += t * v[i] * v[j] }; m[i][3] += t * v[i] * g.slope }
                }
                // A little weight against fanning, so a page with few words stays flat.
                let whole = trust.reduce(0, +); m[1][1] += whole * 0.002; m[2][2] += whole * 0.002
                for i in 0..<3 {
                    guard abs(m[i][i]) > 1e-12 else { continue }
                    for k in 0..<3 where k != i { let f = m[k][i] / m[i][i]; for j in 0..<4 { m[k][j] -= f * m[i][j] } }
                }
                fit = (0..<3).map { abs(m[$0][$0]) > 1e-12 ? m[$0][3] / m[$0][$0] : 0 }
                trust = good.map { g in
                    let off = abs(g.slope - fit[0] - fit[1] * (g.c.x - mid.x) - fit[2] * (g.c.y - mid.y))
                    return g.w * g.w / (1 + (off / 0.02) * (off / 0.02))
                }
            }
        }
        return all.map { t in
            // Follows its line back to the middle of the page, and takes the height it has there.
            let dx = t.c.x - mid.x
            var y = t.c.y
            for _ in 0..<4 { y = t.c.y - dx * (fit[0] + fit[1] * dx / 2 + fit[2] * ((y + t.c.y) / 2 - mid.y)) }
            return MenuPiece(text: t.text, x: t.c.x - t.w / 2, y: y - t.h / 2, w: t.w, h: t.h)
        }
    }

    /// Pieces into lines in the order you'd read them: each column top to bottom, a price beside its own dish.
    static func lines(_ pieces: [MenuPiece], local: String) -> [MenuLine] {
        guard !pieces.isEmpty else { return [] }
        let heights = pieces.map(\.h).sorted(), usual = heights[heights.count / 2]
        // Rows first: a price belongs to the words just left of it, however wide the gap.
        var rows: [[MenuPiece]] = []
        for p in pieces.sorted(by: { $0.y < $1.y }) {
            if let i = rows.indices.reversed().prefix(3).first(where: { abs((rows[$0][0].y + rows[$0][0].h / 2) - (p.y + p.h / 2)) < min(rows[$0][0].h, p.h) * 0.6 }) { rows[i].append(p) } else { rows.append([p]) }
        }
        struct Cell { var text: String, x0: Double, x1: Double, words1: Double, y: Double, h: Double, priced = false }
        var cells: [Cell] = []
        for r in rows {
            var row: [Cell] = []
            for p in r.sorted(by: { $0.x < $1.x }) {
                let price = MenuReading.onlyPrice(p.text, currency: local) != nil
                if let last = row.last {
                    let gap = p.x - last.x1
                    if price, !last.text.isEmpty, !last.priced || gap < usual * 4 { row[row.count - 1].text += "  " + p.text; row[row.count - 1].x1 = p.x + p.w; row[row.count - 1].priced = true; continue }
                    // One line the reader broke in two.
                    if !last.priced, gap < usual * 1.5 { row[row.count - 1].text += " " + p.text; row[row.count - 1].x1 = p.x + p.w; row[row.count - 1].words1 = p.x + p.w; row[row.count - 1].priced = MenuReading.endPrice(p.text, currency: local).map { !$0.plain } ?? false; continue }
                }
                row.append(Cell(text: p.text, x0: p.x, x1: p.x + p.w, words1: p.x + p.w, y: p.y, h: p.h, priced: MenuReading.endPrice(p.text, currency: local).map { !$0.plain } ?? false))
            }
            cells += row
        }
        // Then columns: a cell joins the column it overlaps most. A title across the whole page starts a new band.
        var out: [MenuLine] = [], columns: [(x0: Double, x1: Double, cells: [Cell])] = []
        // "PANCAKES" over "bacon" and "salmon": capitals make a title where a priced dish comes next and isn't in capitals too.
        func capitals(_ t: String) -> Bool { t.filter(\.isLetter).count > 3 && t == t.uppercased() && t != t.lowercased() }
        let worded = cells.filter { $0.text.contains(where: \.isLetter) }, shouted = worded.filter { capitals($0.text) }.count * 3 < worded.count
        func close() {
            for c in columns.sorted(by: { $0.x0 < $1.x0 }) { for (i, cell) in c.cells.enumerated() {
                let over = shouted && capitals(cell.text) && i + 1 < c.cells.count && c.cells[i + 1].priced
                out.append(MenuLine(text: cell.text, heading: (cell.h > usual * 1.35 || over) && !cell.priced))
            } }
            columns = []
        }
        for c in cells.sorted(by: { $0.y < $1.y }) {
            let over = columns.indices.map { i in (i, min(columns[i].x1, c.x1) - max(columns[i].x0, c.x0)) }.filter { $0.1 > 0 }
            if over.count > 1, c.h > usual * 1.2 { close() }
            if let hit = over.max(by: { $0.1 < $1.1 }), !columns.isEmpty {
                // A price on its own, well below the words over it, is for something else on the page.
                if MenuReading.onlyPrice(c.text, currency: local) != nil, let up = columns[hit.0].cells.last, c.y + c.h / 2 - up.y - up.h / 2 > usual * 2.6 { continue }
                columns[hit.0].cells.append(c)
                // A column is as wide as its dishes, not its widest title.
                if over.count == 1 { columns[hit.0].x0 = min(columns[hit.0].x0, c.x0); columns[hit.0].x1 = max(columns[hit.0].x1, c.x1) }
            } else { columns.append((c.x0, c.x1, [c])) }
        }
        close()
        return out
    }

    static func menu(pages: [[MenuPiece]], local: String) -> MenuText? {
        guard var m = MenuReading.menu(pages.flatMap { lines($0, local: local) }, local: local) else { return nil }
        // "$495" among prices like 4.75: the point didn't show in the photo. The dish stays, without a price.
        let cents = m.dishes.compactMap(\.price).filter { $0 != $0.rounded() }.sorted()
        if cents.count >= 3, cents.count * 3 >= m.dishes.count {
            let middle = cents[cents.count / 2]
            for g in m.groups.indices { for d in m.groups[g].dishes.indices {
                if let v = m.groups[g].dishes[d].price, v == v.rounded(), v >= 100, v > middle * 12, v / 100 > middle / 5, v / 100 < middle * 5 { m.groups[g].dishes[d].price = nil }
            } }
        }
        return m
    }
}
