import SwiftUI
import Vision
import VisionKit
import PhotosUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Snap the receipt
//
// 1. Apple's on-device text recognition reads every line (free, private, nothing uploaded).
// 2. On phones with Apple Intelligence, Apple's on-device language model (also free and offline) turns those lines
//    into a clean list of items and prices. Elsewhere, our own line parser does it.
// 3. The receipt checks itself: items should add up to the subtotal, and the subtotal plus each charge (service
//    charge, GST, VAT, tips, discounts, rounding, all listed on their own) to the total. Anything we couldn't read
//    clearly is marked "Check this" instead of being guessed silently.
// The photo never leaves the phone. One it can't read is typed in by hand, in the same sheet.
// Receipts come from the document camera or from Photos (a picture taken earlier, or a screenshot).
// 4. You check the list in a sheet, fix or add anything, and (for a shared bill) split it evenly or pick what you had.

struct ReceiptItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// For all of them together, as the line prints it.
    var price: Double
    /// One for each more of it ("2 steaks" is one here), so two people can each tick their own.
    var more: [UUID] = []
    var qty: Int { more.count + 1 }
    var units: [UUID] { [id] + more }
    var each: Double { price / Double(qty) }
    /// The text on this line was faint, glared or bent, so we ask the person to look at it.
    var unsure = false

    init(name: String, price: Double, unsure: Bool = false, qty: Int = 1) {
        self.name = name; self.price = price; self.unsure = unsure
        more = (1..<max(2, min(qty, 50) + 1)).dropFirst().map { _ in UUID() }
    }
}

struct ReceiptRead: Hashable {
    var items: [ReceiptItem]
    var total: Double?
    var currency: String
    var subtotal: Double? = nil
    /// Service charge, GST, VAT, tips, discounts (negative) and rounding, each as printed.
    var charges: [ReceiptItem] = []
    /// What a tax line says it was worked out on ("VAT on 474.11"): dishes that come to more have the tax in their prices.
    var net: Double? = nil

    static let empty = ReceiptRead(items: [], total: nil, currency: "")
    /// Typed in, with no photo behind it.
    var typed = false
    static func typed(in country: String) -> ReceiptRead {
        var r = empty
        r.typed = true; r.currency = Currency.symbol(Currency.code(forCountry: country) ?? Currency.home)
        return r
    }
    /// Almost nothing came through: no total and hardly any items.
    var unreadable: Bool { total == nil && items.count < 2 }
}

/// One recognised row of the receipt, with how sure Vision was about it (0 to 1).
struct ReceiptLine { let text: String; let confidence: Float }

/// A piece of text on the photo: its middle, height and width as parts of the photo's, measured from the bottom left,
/// and how much it climbs from left to right.
struct ReceiptPiece { let x, y, h, w, slope: Double; let s: String; let c: Float }

/// What the receipt sheet hands back to the log screen.
struct ReceiptResult {
    var items: [OrderItem]       // what you had
    var yourCost: Double
    var tableTotal: Double?      // the whole bill, when it was shared
    var currency: String
}

enum ReceiptReader {
    /// Reads one or more photos of the same receipt (long receipts can be scanned in parts, top to bottom).
    static func read(_ images: [UIImage]) async -> ReceiptRead {
        var pages: [[ReceiptPiece]] = []
        for image in images {
            guard let cg = image.cgImage else { continue }
            let orientation = CGImagePropertyOrientation(image.imageOrientation)
            pages.append(await Task.detached(priority: .userInitiated) {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = false
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
                guard (try? handler.perform([req])) != nil else { return [ReceiptPiece]() }
                return (req.results ?? []).compactMap { o -> ReceiptPiece? in
                    guard let top = o.topCandidates(1).first else { return nil }
                    let run = o.bottomRight.x - o.bottomLeft.x
                    return ReceiptPiece(x: o.boundingBox.midX, y: (o.topLeft.y + o.topRight.y + o.bottomLeft.y + o.bottomRight.y) / 4, h: o.topLeft.y - o.bottomLeft.y,
                                        w: run, slope: run > 0.02 ? (o.bottomRight.y - o.bottomLeft.y) / run : 0, s: top.string, c: top.confidence)
                }
            }.value)
        }
        return await readOnPhone(lined(pages))
    }

    private static func readOnPhone(_ lines: [ReceiptLine]) async -> ReceiptRead {
        guard !lines.isEmpty else { return .empty }
        let basic = parse(lines)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), var smart = await SmartReceipt.read(lines.map(\.text)), !smart.items.isEmpty {
            // The model tidies names; Vision still knows which lines were hard to read, and the rules find the subtotal.
            for i in smart.items.indices {
                let price = String(format: "%.2f", smart.items[i].price)
                // Yen and round rupees are printed without cents.
                let round = smart.items[i].price == smart.items[i].price.rounded() ? String(Int(smart.items[i].price)) : price
                let source = lines.first { $0.text.replacingOccurrences(of: ",", with: "").contains(round) || $0.text.contains(price.replacingOccurrences(of: ".", with: ",")) }
                smart.items[i].unsure = source == nil || (source?.confidence ?? 1) < sureEnough
            }
            smart.subtotal = basic.subtotal
            if smart.total == nil { smart.total = basic.total }
            if smart.charges.isEmpty { smart.charges = basic.charges }
            // How many, as our own rules read it off the same line.
            for i in smart.items.indices {
                let same = basic.items.filter { abs($0.price - smart.items[i].price) < 0.005 }
                if same.count == 1 { smart.items[i].more = same[0].more }
            }
            smart.net = basic.net
            smart = settled(smart)
            // Our own reading comes to the total and the model's doesn't: ours.
            if let t = basic.total, adds(basic, to: t), smart.total.map({ adds(smart, to: $0) }) != true { return basic }
            // Two totals: the printed one, when the lines add up to it.
            if let t = basic.total, let s = smart.total, abs(t - s) >= 0.05,
               abs((smart.items + smart.charges).map(\.price).reduce(0, +) - t) < 0.05 { smart.total = t }
            return smart
        }
        #endif
        return basic
    }

    static func read(_ image: UIImage) async -> ReceiptRead { await read([image]) }

    /// Below this, Vision is guessing: we show the line as "Check this".
    static let sureEnough: Float = 0.5

    /// Receipts put the name and price far apart on one line; stitch pieces at the same height back together.
    /// `slope` is how much a printed line climbs across the photo, `bend` how much more it does further up. Held a little
    /// crooked, the price at the right stands level with the dish above or below, and every price went to its neighbour.
    static func rows(_ pieces: [ReceiptPiece], slope: Double = 0, bend: Double = 0) -> [ReceiptLine] {
        let level = pieces.map { p in (y: p.y - (slope + bend * (p.y - 0.5)) * (p.x - 0.5), p: p) }.sorted { $0.y > $1.y }
        var rows: [[(y: Double, p: ReceiptPiece)]] = []
        for l in level {
            // Two prices one under the other are two lines, however close: the flatbread's went to the water above it.
            if let row = rows.last, let first = row.first, abs(first.y - l.y) < max(first.p.h, l.p.h) * 0.6,
               !row.contains(where: { min($0.p.x + $0.p.w / 2, l.p.x + l.p.w / 2) - max($0.p.x - $0.p.w / 2, l.p.x - l.p.w / 2) > min($0.p.w, l.p.w) * 0.5 }) { rows[rows.count - 1].append(l) } else { rows.append([l]) }
        }
        return rows.map { r in
            ReceiptLine(text: r.sorted { $0.p.x < $1.p.x }.map(\.p.s).joined(separator: "  "), confidence: r.map(\.p.c).min() ?? 1)
        }
    }

    /// The lines of every photo. The bill checks which way it was held: the slope at which the dishes come to the printed total.
    static func lined(_ pages: [[ReceiptPiece]]) -> [ReceiptLine] {
        // How the long pieces of text lie, as the phone saw them.
        let lies = pages.map { page -> Double in
            let long = page.filter { $0.w > 0.12 }.map(\.slope).sorted()
            return long.isEmpty ? 0 : long[long.count / 2]
        }
        func at(_ more: Double, _ bend: Double) -> [ReceiptLine] { zip(pages, lies).flatMap { rows($0, slope: $1 + more, bend: bend) } }
        func right(_ l: [ReceiptLine]) -> Bool {
            let r = parse(l)
            return !r.items.isEmpty && r.total.map { adds(r, to: $0) } == true
        }
        let first = at(0, 0)
        if right(first) { return first }
        for bend in [0, 0.03, -0.03, 0.06, -0.06] {
            for step in 0...12 { for more in step == 0 ? [0] : [Double(step) * 0.005, Double(step) * -0.005] {
                let l = at(more, bend)
                if right(l) { return l }
            } }
        }
        return first
    }

    /// Whole words only: "Vegetable Biryani" has "table" in it, "Cashew Chicken" has "cash" and "Cardamom Tea" has "card".
    private static let skipWords: Set<String> = ["change", "cash", "card", "visa", "mastercard", "amex", "balance", "table", "guest", "guests",
                                                 "receipt", "invoice", "tel", "phone", "date", "time", "amount", "due", "paid", "payment", "thank",
                                                 // The same in Spanish, Portuguese and Polish.
                                                 "efectivo", "tarjeta", "cambio", "entregado", "fecha", "hora", "mesa", "factura", "importe",
                                                 "dinheiro", "troco", "cartão", "pagamento", "gotówka", "karta", "reszta", "stolik", "paragon", "zapłacono"]
    /// On a bill with no cents a number on its own could be anything, so more is left out.
    private static let looseWords: Set<String> = ["covers", "pax", "order", "bill", "no", "token", "kot", "server", "cashier", "check", "gstin", "trn", "fssai", "pin", "qty", "items"]
    private static func words(_ lower: String) -> Set<String> { Set(lower.components(separatedBy: CharacterSet.letters.inverted)) }
    /// Lines the bill adds or takes off after the food: each one is kept and shown on its own.
    /// Matched anywhere in the label (distinct enough not to appear in a dish name).
    private static let chargeWords = ["service", "gst", "gratuity", "surcharge", "cover charge", "discount", "rounding", "round adj", "round off", "roundoff",
                                      "descuento", "desconto", "rabat", "pb1"]
    /// Matched only as whole words, so "Tipsy Cake" or "Promo Set Lunch" stay dishes.
    private static let chargeWholeWords: Set<String> = ["svc", "vat", "tax", "tip", "tips", "promo", "coperto", "iva", "ptu", "mwst", "propina", "servicio", "serviço", "napiwek", "serwis",
                                                        "fee", "fees", "municipality", "levy", "cess", "hst", "pst", "sst", "tva"]
    private static func isCharge(_ lower: String) -> Bool {
        if chargeWords.contains(where: { lower.contains($0) }) { return true }
        return !words(lower).isDisjoint(with: chargeWholeWords) && !lower.contains("set")
    }
    /// "Incl. GST 9.17": tax already inside the prices, so it isn't added again.
    private static let includedWords = ["incl", "included", "includes", "inclusive"]

    static func parse(_ lines: [String]) -> ReceiptRead { parse(lines.map { ReceiptLine(text: $0, confidence: 1) }) }

    /// "TOTAL" as other countries print it. Whole words, so "Consuma" isn't one.
    private static let totalWords: Set<String> = ["suma", "razem", "summe", "gesamt", "gesamtbetrag", "totale", "totaal", "toplam"]
    private static func isTotal(_ lower: String) -> Bool {
        lower.contains("total") || lower.contains("amount due") || lower.contains("do zapłaty") || lower.contains("合計") || words(lower) == ["grand"] || !words(lower).isDisjoint(with: totalWords)
    }
    /// Thousands as they're printed elsewhere, made into the "1,240" the rest reads: "12'500.00" in Zurich, and in
    /// Warsaw "1 240,50". With a space only on a total: on a dish, "1 240,50" is as likely one of something for 240,50.
    private static func grouped(_ line: String, every: Bool = false) -> String {
        var t = line.replacingOccurrences(of: #"(?<=\d)['’\x{00A0}\x{202F}](?=\d{3}(?!\d))"#, with: ",", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<=\d),(\d{3}),(\d{2})(?!\d)"#, with: "$1,$2", options: .regularExpression)
        if every || isTotal(t.lowercased()) { t = t.replacingOccurrences(of: #"(?<![\d.,])(\d{1,3}) (\d{3}),(\d{2})(?!\d)"#, with: "$1$2,$3", options: .regularExpression) }
        return t
    }
    /// "Rp 45.000" and "85.000đ": dots between thousands, where nobody uses cents. Kuwait, Bahrain, Oman, Jordan and
    /// Tunisia print three decimals ("4.750"), so a bill that could be theirs is left to be typed in.
    private static func dotted(_ lines: [ReceiptLine]) -> [ReceiptLine] {
        let threes = #"(?<![\d.,])0\.\d{3}(?!\d)|(?<![A-Za-z])(?:KD|KWD|BD|BHD|OMR|R\.?O|JD|JOD|DT|TND)(?![A-Za-z])"#
        guard !lines.contains(where: { $0.text.range(of: threes, options: .regularExpression) != nil }) else { return lines }
        return lines.map { l in
            var t = l.text
            while let r = t.range(of: #"(?<![\d.,])\d{1,3}(?:\.\d{3})+(?![\d.])"#, options: .regularExpression) { t.replaceSubrange(r, with: t[r].replacingOccurrences(of: ".", with: ",")) }
            return ReceiptLine(text: t, confidence: l.confidence)
        }
    }

    static func parse(_ lines: [ReceiptLine]) -> ReceiptRead {
        let read = settled(parseLines(lines.map { ReceiptLine(text: grouped($0.text), confidence: $0.confidence) }))
        guard let t = read.total, !adds(read, to: t) else { return read }
        // It doesn't add up, and would if "1 250,00" on a dish were over a thousand: then it is.
        let all = settled(parseLines(lines.map { ReceiptLine(text: grouped($0.text, every: true), confidence: $0.confidence) }))
        return all.total.map { adds(all, to: $0) } == true ? all : read
    }
    private static func adds(_ r: ReceiptRead, to t: Double) -> Bool { abs((r.items + r.charges).map(\.price).reduce(0, +) - t) < 0.02 }
    /// The charges that really come on top. Many bills only say what's inside the prices, as Dubai's do with VAT and the
    /// municipality's fee; others print the same tax twice, on its line and in a table at the foot.
    static func settled(_ r: ReceiptRead) -> ReceiptRead {
        guard let t = r.total, !r.items.isEmpty else { return r }
        func tidy(_ x: ReceiptRead) -> ReceiptRead {
            var x = x
            // "Subtotal 474.11" is without the tax. Dishes printed with it can't come to that.
            if let sub = x.subtotal, abs(food(x) - sub) >= 0.05 { x.subtotal = nil }
            return x
        }
        if adds(r, to: t) { return r }
        var once = r, seen = Set<Int>()
        once.charges.removeAll { !seen.insert(Int(($0.price * 100).rounded())).inserted }
        if adds(once, to: t) { return once }
        var untaxed = r
        untaxed.charges.removeAll { $0.price > 0 && isTax($0.name.lowercased()) }
        if adds(untaxed, to: t) { return tidy(untaxed) }
        var bare = r
        bare.charges.removeAll { $0.price > 0 }
        if adds(bare, to: t) { return tidy(bare) }
        // A line was missed, so nothing adds up. The dishes already cost more than what was taxed: the tax is in them.
        var x = r
        if let net = r.net, food(r) > net + 0.05, net < t {
            x = tidy(untaxed)
            if x.charges.isEmpty, x.subtotal == nil { x.subtotal = t }
        }
        // No charge or discount is bigger than the meal: that's another number, read wrong. The printed total stands.
        let most = min(food(x), t)
        x.charges.removeAll { abs($0.price) > most }
        return x
    }
    private static func food(_ r: ReceiptRead) -> Double { r.items.map(\.price).reduce(0, +) }
    private static func isTax(_ lower: String) -> Bool { lower.contains("gst") || !words(lower).isDisjoint(with: ["vat", "tax", "iva", "ptu", "mwst", "tva", "hst", "pst", "sst", "cess", "levy", "municipality", "dm"]) }

    private static func parseLines(_ lines: [ReceiptLine]) -> ReceiptRead {
        let (read, cents) = parse(lines, loose: false)
        guard !cents else { return read }
        let lines = dotted(lines)
        // Not one price with cents: yen, or rupees in round numbers. Then a number at the end of a line is a price, as long
        // as there's a total and nothing on the list costs more than it (a postcode does).
        var whole = parse(lines, loose: true).read
        guard let t = whole.total else { return read }
        whole.items.removeAll { $0.price > t }
        return whole
    }

    /// Before the number, or after it ("12,50 €", "1.234,50 zł", "45.00 AED").
    private static let signs = #"(?:(?<![A-Za-z])(?:US|SG|CA|AU|HK|NZ|NT|MX|S|R|A|C)\$|[£$€₹¥₩฿₱₫₺]|(?<![A-Za-z])(?:RM|Rs\.?|Rp\.?|Dhs?\.?|zł|AED|INR|SGD|USD|AUD|CAD|NZD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF))"#
    /// Dollars said in full: "US$100" was read as "S$100", Singapore's. As a code, so the spot's own "$" can't take it over either.
    private static let dollars = ["US$": "USD", "SG$": "SGD", "CA$": "CAD", "AU$": "AUD"]
    /// After it: the currency, a tax letter ("12.50 A"), and a minus or a bracket that takes it off the bill.
    private static let tail = #"\s{0,2}(?:([£€₹円元đ₫]|zł|(?:AED|INR|SGD|USD|AUD|CAD|NZD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF|VND|KRW|COP|CLP|Dhs?)\b\.?)|(?!AM|PM)[A-Z*]{1,2}(?![A-Za-z]))?\s{0,2}(/-|-|\))?\s*$"#
    // "1,412.00", "1,25,000.00", "1.234,50" and "38.00". Without cents only right after the currency ("Rs. 650", "¥1,200"):
    // a number on its own is as often a quantity or a table. Never the end of a longer number: 1,412.00 isn't 412.00.
    private static let priceRe = try! NSRegularExpression(pattern: "(" + signs + #")?\s{0,3}(?<![\d.,])(\d{1,3}(?:,\d{2,3})+\.\d{2}|\d{1,3}(?:\.\d{3})+,\d{2}|\d{1,6}[.,]\d{2})"# + tail)
    private static let wholeRe = try! NSRegularExpression(pattern: "(" + signs + #")\s{0,3}(\d{1,3}(?:,\d{2,3})+|\d{1,6})"# + tail)
    private static let looseRe = try! NSRegularExpression(pattern: "(" + signs + #")?\s{0,3}(?<![\d.,:/#-])(\d{1,3}(?:,\d{2,3})+|\d{2,6})"# + tail)

    private static func parse(_ lines: [ReceiptLine], loose: Bool) -> (read: ReceiptRead, cents: Bool) {
        var items: [ReceiptItem] = []
        var charges: [ReceiptItem] = []
        var total: Double?
        var subtotal: Double?
        var currency = "", cents = false, net: Double?
        /// A dish whose price is on the next line, by itself: "Flat iron steak", then "2 x 215.00  430.00".
        var waiting = ""
        /// Dishes with a bare number behind them: a column of how many, when most lines have one.
        var behind: [Int: (name: String, n: Int)] = [:]
        for raw in lines {
            let line = raw.text.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            let all = NSRange(location: 0, length: ns.length)
            func part(_ m: NSTextCheckingResult, _ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
            let priced = priceRe.firstMatch(in: line, range: all)
            if priced != nil { cents = true }
            guard let m = priced ?? wholeRe.firstMatch(in: line, range: all) ?? (loose ? looseRe.firstMatch(in: line, range: all) : nil) else {
                let letters = line.filter(\.isLetter).count
                waiting = letters > 2 && words(line.lowercased()).isDisjoint(with: skipWords) ? line : ""
                continue
            }
            let above = waiting
            waiting = ""
            let sym = part(m, 1).isEmpty ? part(m, 3) : part(m, 1)
            // "Rs" is rupees in four countries: the spot's own country says which.
            if !sym.isEmpty { currency = sym.hasPrefix("Rs") ? "" : sym == "円" || sym == "元" ? "¥" : sym == "đ" ? "₫" : dollars[sym] ?? sym }
            let amount = Money.number(part(m, 2)) ?? 0
            let label = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let lower = label.lowercased(), spoken = words(lower)
            let isTax = isTax(lower)
            let isTotal = isTotal(lower)
            let food = items.map(\.price).reduce(0, +)
            if includedWords.contains(where: { lower.contains($0) }), isTax {
                // "Total incl. GST 124.70" is the total. "Total includes GST 9.17" and "Incl. VAT" are tax already inside the prices.
                if isTotal, food > 0, amount > food * 0.75 { total = amount }
                continue
            }
            if lower.contains("subtotal") || lower.contains("sub total") || lower.contains("sub-total") || lower.contains("小計") || lower.contains("suma częściowa") {
                subtotal = amount
                continue
            }
            // "Total excl. VAT 474.11", often under the total: not what was paid.
            if isTotal, !spoken.isDisjoint(with: ["excl", "excluding", "exclusive", "before", "without"]) {
                if subtotal == nil { subtotal = amount }
                continue
            }
            if isTotal {
                // "Total GST 9.17" under the total isn't what was paid.
                if isTax, total != nil || amount < food * 0.5 { continue }
                total = amount     // the last total wins (it's usually the grand total)
                continue
            }
            // "-20.00", "(20.00)" and "20.00-" come off. "Service - 12.00" doesn't: that dash only sits between them.
            let before = ns.substring(to: m.range.location)
            let figure = ns.substring(to: m.range(at: 1).location == NSNotFound ? m.range(at: 2).location : m.range(at: 1).location), last = figure.last
            let lone = figure.dropLast().last.map { !$0.isLetter && !$0.isNumber } ?? true
            let off = last == "-" && lone || last == "\u{2212}" || last == "(" && part(m, 4) == ")" || part(m, 4) == "-"
            // "VAT on 474.11: AED 23.71 = 497.82" and "A 5% 474.11 23.71 497.82": what was taxed, the tax, and the two together.
            let sums = figures(in: before) + [amount]
            let three = sums.count > 2 ? Array(sums.suffix(3)) : []
            let table = three.count == 3 && min(three[0], three[1]) > 0 && abs(three[0] + three[1] - three[2]) < 0.025
            if table && (isCharge(lower) || line.contains("%")) || isTax && sums.count > 1 {
                let tax = table ? min(three[0], three[1]) : sums.min() ?? amount
                net = max(net ?? 0, table ? max(three[0], three[1]) : (sums.max() ?? 0) - (isTax && sums.max() == amount && !before.lowercased().contains(" on ") ? tax : 0))
                if tax > 0 { charges.append(ReceiptItem(name: chargeName(before), price: tax, unsure: raw.confidence < sureEnough)) }
                continue
            }
            if isCharge(lower) || off {
                let negative = off || ["discount", "promo", "descuento", "desconto", "rabat"].contains { lower.contains($0) }
                // Keep the rate ("GST 9%"), so only trim spaces and separators.
                let printed = before.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-\u{2212}:(")))
                let name = printed.isEmpty ? String(localized: "Charge") : (printed == printed.uppercased() ? printed.capitalized : printed)
                charges.append(ReceiptItem(name: name, price: negative ? -amount : amount, unsure: raw.confidence < sureEnough))
                continue
            }
            // "2 x 215.00" under or over the dish's own line.
            if let g = match(#"^\s*(\d{1,2})\s*[xX×*@]\s*[^\d]{0,5}([\d.,]+)?\s*[^\d]{0,5}$"#, before), let n = Int(g[1]), n > 0 {
                let one = Money.number(g[2]) ?? amount, whole = g[2].isEmpty ? amount * Double(n) : amount
                if let i = items.indices.last, abs(items[i].price - one * Double(n)) < 0.02 {
                    if items[i].qty == 1 { items[i] = ReceiptItem(name: items[i].name, price: items[i].price, unsure: items[i].unsure, qty: n) }
                    continue
                }
                if !above.isEmpty { items.append(ReceiptItem(name: above == above.uppercased() ? above.capitalized : above, price: whole, unsure: raw.confidence < sureEnough, qty: n)) }
                continue
            }
            guard spoken.isDisjoint(with: skipWords), !loose || spoken.isDisjoint(with: looseWords), label.count >= (label.unicodeScalars.allSatisfy { $0.value > 0x2E7F || $0 == " " } ? 2 : 3) else { continue }
            // "2 flat iron steak  215.00  430.00": the price of one, before the price of both.
            var name = label, one: Double?
            // "2 x 215.00 flat iron steak  430.00".
            if let g = match(#"^\s*(\d{1,2})\s*[xX×@]\s*[^\d\s]{0,3}\s?(\d[\d.,]*[.,]\d{2})\s+(\p{L}.*)$"#, name), let u = Money.number(g[2]) {
                name = g[1] + " x " + g[3]; one = u
            } else if let m = amountRe.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)), m.range.location > 2 {
                let cut = (label as NSString).substring(to: m.range.location)
                if cut.rangeOfCharacter(from: .letters) != nil { name = cut.replacingOccurrences(of: #"[\s@]*(?:AED|Dhs?\.?|[£$€₹])?\s*$"#, with: "", options: .regularExpression); one = figures(in: label).last }
            }
            func makes(_ n: Int) -> Bool { one.map { abs($0 * Double(n) - amount) < 0.02 } ?? false }
            var qty = 1, bare: Int?
            if let g = match(#"^\s*(\d{1,2})\s*([xX×@])?\s+(\p{L}.*)$"#, name), let n = Int(g[1]) {
                // "7 Up", "4 Seasons" and "3 Cheese Pizza" are names.
                let named = g[2].isEmpty && !makes(n) && match(#"^(?i)(?:up|cheeses?|seasons?|spices?|courses?|fils|pieces?|pcs?|layers?|inch|eggs?|shots?|ways?|stagioni|formaggi|quesos|queijos|estaciones|sery|min|hours?|years?|yo|oz|cl|ml)(?![\p{L}])"#, g[3]) != nil
                if !named { name = g[3]; if n > 1 { qty = n } }
            } else if let g = match(#"^(.*\p{L}\S*)(\s+)([xX×])?\s*(\d{1,2})\s*([xX×])?$"#, name), let n = Int(g[4]) {
                if makes(n) || !g[3].isEmpty || !g[5].isEmpty { name = g[1]; if n > 0 { qty = n } } else if g[2].count > 1 { bare = n; behind[items.count] = (g[1], n) }
            }
            if qty == 1, bare == nil, let u = one, u > 0 {
                let n = (amount / u).rounded()
                if n >= 2, n <= 20, abs(n * u - amount) < 0.02 { qty = Int(n) }
            }
            name = name.trimmingCharacters(in: .whitespaces)
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            items.append(ReceiptItem(name: name == name.uppercased() ? name.capitalized : name, price: amount, unsure: raw.confidence < sureEnough, qty: qty))
        }
        // "Garlic Naan  3  270.00", when that's how the bill is laid out: one "Cuvée  12" alone is a name.
        if behind.count * 2 > items.count, behind.count > 1 || items.count == 1 {
            for (i, b) in behind { items[i] = ReceiptItem(name: b.name == b.name.uppercased() ? b.name.capitalized : b.name, price: items[i].price, unsure: items[i].unsure, qty: max(1, b.n)) }
        }
        return (ReceiptRead(items: Array(items.prefix(40)), total: total, currency: currency, subtotal: subtotal,
                            charges: Array(charges.prefix(10)), net: net), cents)
    }
    private static func match(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : (s as NSString).substring(with: m.range(at: $0)) }
    }
    /// Every amount in a piece of a line, rates left out ("5.00%").
    private static func figures(in s: String) -> [Double] {
        let ns = s as NSString
        return amountRe.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { Money.number(ns.substring(with: $0.range)) }
    }
    private static let amountRe = try! NSRegularExpression(pattern: #"(?<![\d.,])(?:\d{1,3}(?:,\d{2,3})+\.\d{2}|\d{1,3}(?:\.\d{3})+,\d{2}|\d{1,6}[.,]\d{2})(?![\d.,]|\s?%)"#)
    /// "VAT", from "A: VAT on 474.11: AED 23.71": the numbers have their own place.
    private static func chargeName(_ before: String) -> String {
        var t = before
        if let m = amountRe.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) { t = (t as NSString).substring(to: m.range.location) }
        t = t.replacingOccurrences(of: #"^\s*[A-Za-z0-9]\s*[:).]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)[\s:=-]*(?:\bon\b|\bof\b)?[\s:=-]*(?:AED|Dhs?\.?|SGD|USD|INR|GBP|EUR|[£$€₹])?[\s:=-]*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard t.rangeOfCharacter(from: .letters) != nil, t.count > 1 else { return String(localized: "Charge") }
        return t == t.uppercased() && t.count > 4 ? t.capitalized : t
    }
}

#if canImport(FoundationModels)
/// Apple's on-device model, for phones that have it: reads messy receipts far better than rules can.
@available(iOS 26.0, *)
enum SmartReceipt {
    @Generable struct Line {
        @Guide(description: "The dish or drink, as a person would say it, in title case. No codes or quantities.")
        var name: String
        @Guide(description: "How many of it were ordered: the number in front of the name or in the quantity column. 1 if none is printed.")
        var quantity: Int
        @Guide(description: "The line's price as a plain number, for all units of this line together")
        var price: Double
    }
    @Generable struct Bill {
        @Guide(description: "Only food and drink lines. Leave out subtotals, tax, GST, VAT, service charge, tips, discounts and payments.")
        var items: [Line]
        @Guide(description: "Each line the bill adds or takes off after the food, on its own, in the receipt's words with its rate, like Service charge 10%, GST 9%, VAT 20%, Tip, Discount, Rounding. Discounts as negative numbers. Leave out lines saying tax is already included.")
        var charges: [Line]
        @Guide(description: "The final amount paid, including tax and service. 0 if you can't find it.")
        var total: Double
        @Guide(description: "The currency symbol or code printed on the receipt, like S$, $, £, € or SGD. Empty if none.")
        var currency: String
    }

    static func read(_ lines: [String]) async -> ReceiptRead? {
        guard case .available = SystemLanguageModel.default.availability, !lines.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: "You read restaurant, café and bar receipts and list exactly what was ordered.")
        let text = lines.prefix(120).joined(separator: "\n")
        guard let r = try? await session.respond(to: "Here is a receipt, line by line:\n\(text)", generating: Bill.self).content else { return nil }
        let items = r.items.filter { !$0.name.isEmpty && $0.price > 0 }.map { ReceiptItem(name: $0.name, price: $0.price, qty: $0.quantity) }
        let charges = r.charges.filter { !$0.name.isEmpty && $0.price != 0 }.map { ReceiptItem(name: $0.name, price: $0.price) }
        return ReceiptRead(items: items, total: r.total > 0 ? r.total : nil, currency: r.currency, charges: charges)
    }
}
#endif

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up; case .down: self = .down; case .left: self = .left; case .right: self = .right
        case .upMirrored: self = .upMirrored; case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored; case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// The document camera, which finds the receipt's edges and flattens it.
struct ReceiptCamera: UIViewControllerRepresentable {
    /// Long receipts: up to four parts. A menu has more pages.
    var most = 4
    var onScan: ([UIImage]) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(most: most, onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let most: Int, onScan: ([UIImage]) -> Void
        init(most: Int, onScan: @escaping ([UIImage]) -> Void) { self.most = most; self.onScan = onScan }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan((0..<min(scan.pageCount, most)).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { onScan([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { onScan([]) }
    }
}

/// "Snap the receipt" on the log screen: scan it or pick a photo taken earlier, then check and split in a sheet.
struct ReceiptButton: View {
    var tint: Color
    /// Where it was, for the money a bill typed by hand is in.
    var country: String
    /// Everyone at the table, you included (1 when it's just your bill).
    var people: Int
    var shared: Bool
    /// Fills the form in, and says how many dishes were new there.
    var onDone: (ReceiptResult) -> Int
    @State private var scanning = false
    @State private var choosing = false
    @State private var showPhotos = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var read: ReceiptRead?
    @State private var draft = ReceiptDraft(.empty)
    @State private var ask: ProAsk?
    @State private var result: String?
    @State private var failed = false

    var body: some View {
        Button {
            // Typing a dish when you reach for the bill: the keyboard came back up over it afterwards.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            if FreeRules.canScan { snap() } else { ask = .receipt }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.viewfinder").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(tint)
                    .frame(width: 40, height: 40).quiet(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(reading ? "Reading it…" : "Snap the receipt").font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(result ?? String(localized: "Scan it, or pick a photo you took earlier."))
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if reading { ProgressView() }
            }
            .padding(12)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
        .disabled(reading)
        .confirmationDialog("Add the receipt", isPresented: $choosing, titleVisibility: .visible) {
            Button("Scan it now") { scanning = true }
            Button("Choose from Photos") { showPhotos = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Scanning flattens it best. A photo you took earlier, or a screenshot, works too.")
        }
        .fullScreenCover(isPresented: $scanning) {
            ReceiptCamera { imgs in
                scanning = false
                readImages(imgs)
            }
            .ignoresSafeArea()
        }
        // Long receipt photographed in parts? Pick up to four, top to bottom.
        .photosPicker(isPresented: $showPhotos, selection: $picked, maxSelectionCount: 4, selectionBehavior: .ordered, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            reading = true
            Task {
                var imgs: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { imgs.append(img) }
                }
                picked = []
                readImages(imgs)
            }
        }
        .confirmationDialog("We couldn't read that one", isPresented: $failed, titleVisibility: .visible) {
            Button("Try again") { if VNDocumentCameraViewController.isSupported { choosing = true } else { showPhotos = true } }
            Button("Just enter the total") { open(.typed(in: country)) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Lay the receipt flat, turn the flash off and fill the frame.")
        }
        .sheet(item: Binding(get: { read.map(ReadBox.init) }, set: { if $0 == nil { read = nil } })) { box in
            ReceiptSheet(read: box.read, draft: draft, people: people, shared: shared, tint: tint) { res in
                read = nil
                let added = onDone(res)
                result = added == 0
                    ? String(localized: "Added \(Money.exact(res.currency, res.yourCost)) for you.")
                    : String(localized: "Added \(added) items, \(Money.exact(res.currency, res.yourCost)) for you.")
            }
            .presentationDetents([.large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
        }
        .sensoryFeedback(.success, trigger: result) { $1 != nil }
        // Another split, another share: "100.00 USD for you" stayed when 50 of it was yours.
        .onChange(of: shared) { _, _ in result = nil }
        .onChange(of: people) { _, _ in result = nil }
        .proAsk($ask, other: { open(.typed(in: country)) }, then: snap)
    }

    private func snap() {
        if AppConfig.demo {
            FreeRules.scanned()
            open(DemoSpots.singapore
                ? ReceiptRead(items: [ReceiptItem(name: "Crab spaghettini", price: 38), ReceiptItem(name: "Burrata", price: 26),
                                      ReceiptItem(name: "Negroni", price: 24, unsure: true), ReceiptItem(name: "Tiramisu", price: 16)],
                              total: 124.70, currency: "S$", subtotal: 104,
                              charges: [ReceiptItem(name: "Service charge 10%", price: 10.40), ReceiptItem(name: "GST 9%", price: 10.30)])
                : ReceiptRead(items: [ReceiptItem(name: "Cacio e pepe", price: 28), ReceiptItem(name: "Burrata", price: 22),
                                      ReceiptItem(name: "Negroni", price: 18, unsure: true), ReceiptItem(name: "Tiramisu", price: 14)],
                              total: 89.28, currency: "$", subtotal: 82,
                              charges: [ReceiptItem(name: "Sales tax 8.875%", price: 7.28)]))
        } else if let picture = Self.pictureForTests {
            readImages([picture])
        } else if VNDocumentCameraViewController.isSupported {
            choosing = true
        } else {
            showPhotos = true
        }
    }


    /// UI tests, in place of the camera: `-receiptBlank` hands over a picture with nothing on it, and
    /// `-receiptBill "Steak|880.00;Total|S$880.00"` one with those lines printed on it, to be read like any photo.
    private static var pictureForTests: UIImage? {
        #if DEBUG
        let size = CGSize(width: 1000, height: 1500), bill = Launch.value("-receiptBill")
        guard bill != nil || Launch.has("-receiptBlank") else { return nil }
        return UIGraphicsImageRenderer(size: size).image { c in
            (bill == nil ? UIColor.lightGray : .white).setFill(); c.fill(CGRect(origin: .zero, size: size))
            let ink: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 38), .foregroundColor: UIColor.black]
            for (i, line) in (bill ?? "").split(separator: ";").enumerated() {
                let part = line.split(separator: "|").map(String.init), y = 80 + CGFloat(i) * 90
                (part[0] as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: ink)
                if part.count > 1 { (part[1] as NSString).draw(at: CGPoint(x: 940 - (part[1] as NSString).size(withAttributes: ink).width, y: y), withAttributes: ink) }
            }
        }
        #else
        return nil
        #endif
    }

    private func open(_ r: ReceiptRead) { draft = ReceiptDraft(r); read = r }

    private func readImages(_ imgs: [UIImage]) {
        guard !imgs.isEmpty else { reading = false; return }
        reading = true
        Task {
            var r = await ReceiptReader.read(imgs)
            // Most bills don't print their currency, and "Rs" is four of them: the spot's country says.
            r.currency = Currency.printed(r.currency, country: country)
            reading = false
            if r.unreadable { failed = true } else { FreeRules.scanned(); open(r) }
        }
    }

    private struct ReadBox: Identifiable { let read: ReceiptRead; var id: Int { read.hashValue } }
}

/// What's typed on the bill. iOS rebuilds a sheet opened from inside the log form when Chili leaves the screen, and what
/// the sheet itself held was gone on the way back. The button it opens from stays, so it's kept there.
@MainActor final class ReceiptDraft: ObservableObject {
    @Published var items: [ReceiptItem]
    @Published var charges: [ReceiptItem]
    @Published var totalText: String
    @Published var adding = false
    @Published var addingCharge = false
    @Published var step = 0            // 0: the list, 1: your share
    @Published var pickMine = false
    @Published var mine: Set<UUID> = []
    /// The row being added, while it's typed.
    @Published var newName = ""
    @Published var newPrice = ""
    @Published var newDiscount = false
    private let start: ReceiptRead
    init(_ r: ReceiptRead) { start = r; items = r.items; charges = r.charges; totalText = r.total.map(ReceiptSheet.plain) ?? "" }
    var changed: Bool { items != start.items || charges != start.charges || totalText != (start.total.map(ReceiptSheet.plain) ?? "") || !newName.isEmpty }
    func newRow(price: Double? = nil) { newName = ""; newPrice = price.map(ReceiptSheet.plain) ?? ""; newDiscount = false }
}

/// The receipt, checked: every item and price, a way to add what it missed, the total, then (for a shared bill)
/// split evenly or pick what you had.
struct ReceiptSheet: View {
    let read: ReceiptRead
    @ObservedObject var draft: ReceiptDraft
    let people: Int
    let shared: Bool
    let tint: Color
    var onSave: (ReceiptResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var leaving = false

    private struct Unit: Identifiable { let id: UUID; let name: String; let price: Double }
    private var items: [ReceiptItem] { draft.items }
    private var charges: [ReceiptItem] { draft.charges }
    private var step: Int { draft.step }
    private var pickMine: Bool { draft.pickMine }
    private var mine: Set<UUID> { draft.mine }
    private var cur: String { read.currency }
    private var itemsTotal: Double { items.map(\.price).reduce(0, +) }
    private var chargesTotal: Double { charges.map(\.price).reduce(0, +) }
    private var total: Double? { Self.number(draft.totalText) }
    /// What's still unexplained between the lines and the total (charges the receipt didn't print, or we missed).
    private var leftover: Double { max(0, (total ?? 0) - itemsTotal - chargesTotal) }
    /// Tax, service and discounts, spread over items in proportion, so picked items carry their fair share of each.
    private var extrasFactor: Double { billTotal > 0 && itemsTotal > 0 ? billTotal / itemsTotal : 1 }
    private var billTotal: Double {
        if let t = total, t > 0 { return t }
        return itemsTotal + chargesTotal
    }
    private var unsureCount: Int { items.filter(\.unsure).count }

    static func number(_ s: String) -> Double? { Money.number(s.trimmingCharacters(in: .whitespaces)) }
    static func plain(_ v: Double) -> String { String(format: "%.2f", v) }

    /// The receipt checking itself. Items should match the printed subtotal; without one, they can't be more than the total.
    private enum Check { case good, short(Double, Double), over(Double, Double), none }
    private var check: Check {
        guard !items.isEmpty else { return .none }
        if let sub = read.subtotal, abs(itemsTotal - sub) >= 0.05 {
            return itemsTotal < sub ? .short(itemsTotal, sub) : .over(itemsTotal, sub)
        }
        // With the charges listed, food plus charges should land on the total to the cent.
        if let t = total, !charges.isEmpty {
            let sum = itemsTotal + chargesTotal
            return abs(sum - t) < 0.05 ? .good : sum < t ? .short(sum, t) : .over(sum, t)
        }
        if read.subtotal != nil { return .good }
        if let t = total {
            if itemsTotal > t + 0.05 { return .over(itemsTotal, t) }
            // Tax and service rarely add more than about 30%; a bigger gap usually means a line was missed.
            if itemsTotal < t / 1.32 { return .short(itemsTotal, t) }
            return .good
        }
        return .none
    }
    private var myShare: Double {
        pickMine ? items.map { it in it.each * Double(it.units.filter(mine.contains).count) }.reduce(0, +) * extrasFactor : billTotal / Double(max(1, people))
    }

    /// The keyboard is up. Save steps aside then, or it covers the very number being typed.
    @State private var typing = false
    @FocusState private var onTotal: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Group {
                if step == 0 {
                    checkSection
                    Section {
                        ForEach($draft.items) { $it in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    TextField("Item", text: $it.name).font(Typo.body)
                                    Spacer()
                                    PriceField(value: $it.price, currency: cur)
                                }
                                if it.qty > 1 {
                                    Text(verbatim: "\(it.qty) × \(Money.exact(cur, it.each))").font(Typo.caption).foregroundStyle(Ember.ink2).monospacedDigit()
                                }
                                if it.unsure {
                                    Text("Hard to read. Check the name and price.")
                                        .font(Typo.caption).foregroundStyle(Theme.amberText)
                                }
                            }
                            .listRowBackground(it.unsure ? Theme.amber.opacity(0.14) : Theme.card)
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }   // or it starts under the "AED" behind the price
                            .onChange(of: it.name) { _, _ in it.unsure = false }
                            .onChange(of: it.price) { _, _ in it.unsure = false }
                        }
                        .onDelete { draft.items.remove(atOffsets: $0) }
                        Button { add() } label: {
                            Label(read.typed ? "Add a dish or a drink" : "Missed anything? Add it", systemImage: "plus.circle.fill").font(Typo.headline).foregroundStyle(tint)
                        }
                    } header: { Text(read.typed ? "What you had" : "What's on the receipt").kicker().textCase(nil) } footer: { if !items.isEmpty { Text("Swipe left to remove a line. Tap a name or price to fix it.") } }
                    if !charges.isEmpty || leftover > 0.01 {
                        Section {
                            ForEach($draft.charges) { $c in
                                HStack {
                                    TextField("Charge", text: $c.name).font(Typo.body)
                                    Spacer()
                                    PriceField(value: $c.price, currency: cur)
                                }
                                .listRowBackground(c.unsure ? Theme.amber.opacity(0.14) : Theme.card)
                                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }   // or it starts under the "AED" behind the price
                                .onChange(of: c.price) { _, _ in c.unsure = false }
                            }
                            .onDelete { draft.charges.remove(atOffsets: $0) }
                            Button { draft.newRow(price: leftover > 0.01 ? leftover : nil); draft.addingCharge = true } label: {
                                Label("Add service, tax or a discount", systemImage: "plus.circle").font(Typo.secondary).foregroundStyle(tint)
                            }
                        } header: { Text("Service, tax and the rest").kicker().textCase(nil) } footer: {
                            Text("Each charge on its own, as the receipt prints it. Discounts count as minus.")
                        }
                    }
                    Section {
                        row(String(localized: "Food and drinks"), itemsTotal)
                        if !charges.isEmpty { row(String(localized: "Service, tax and the rest"), chargesTotal) }
                        if leftover > 0.01, !items.isEmpty { row(charges.isEmpty && read.subtotal != read.total ? String(localized: "Tax and service (not listed)") : String(localized: "Not listed"), leftover) }
                        HStack {
                            Text("Total").font(Typo.headline)
                            Spacer()
                            if !Money.after(cur) { Text(cur).foregroundStyle(Ember.ink2) }
                            TextField("0.00", text: $draft.totalText).accessibilityIdentifier("receipt.total").keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(Typo.headline.monospacedDigit()).frame(minWidth: 40).fixedSize()
                                .focused($onTotal)
                            if Money.after(cur) { Text(cur).foregroundStyle(Ember.ink2) }
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .id("total")
                    } footer: {
                        if read.total == nil, !read.typed {
                            Text("Couldn't read the total. Check the bottom of the receipt and type it in.").foregroundStyle(Theme.amberText)
                        }
                    }
                } else {
                    Section {
                        Button { withAnimation(Weight.settle) { draft.pickMine = false } } label: {
                            choice(String(localized: "Split it evenly"), String(localized: "\(Money.exact(cur, billTotal)) between \(people): \(Money.exact(cur, billTotal / Double(max(1, people)))) each"), on: !pickMine)
                        }
                        .accessibilityAddTraits(!pickMine ? .isSelected : [])
                        Button { withAnimation(Weight.settle) { draft.pickMine = true } } label: {
                            choice(String(localized: "Pick what I had"), String(localized: "Service, tax and the rest shared out in proportion"), on: pickMine)
                        }
                        .accessibilityAddTraits(pickMine ? .isSelected : [])
                    } header: { Text("How do you want to split it?").kicker().textCase(nil) }
                    if pickMine {
                        Section {
                            // Two steaks are two rows: one each.
                            ForEach(items.flatMap { it in it.units.map { Unit(id: $0, name: it.name, price: it.each) } }) { it in
                                Button { if mine.contains(it.id) { draft.mine.remove(it.id) } else { draft.mine.insert(it.id) } } label: {
                                    HStack {
                                        Image(systemName: mine.contains(it.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(mine.contains(it.id) ? tint : Ember.ink3).scaledFont(20)
                                            .accessibilityHidden(true)
                                        Text(it.name).foregroundStyle(Ember.ink)
                                        Spacer()
                                        Text(Money.exact(cur, it.price)).foregroundStyle(Ember.ink2).monospacedDigit()
                                    }
                                }
                                .accessibilityAddTraits(mine.contains(it.id) ? .isSelected : [])
                            }
                        } header: { Text("Tap what you had").kicker().textCase(nil) }
                    }
                    // Your share, big: the number the whole sheet is for.
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your share").kicker()
                            Text(Money.exact(cur, myShare)).typo(.hero).monospacedDigit()
                                .foregroundStyle(Ember.ember).contentTransition(.numericText())
                                .animation(Weight.settle, value: myShare)
                        }
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                    }
                }
                }
                .listRowBackground(Theme.card)
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(24)
            .listRowSeparatorTint(Ember.line)
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(step == 1 ? "Your share" : read.typed ? "The bill" : "Your receipt")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()   // the charges were read through the title
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == 1 ? "Back" : "Cancel") { if step == 1 { draft.step = 0 } else if draft.changed { leaving = true } else { dismiss() } }
                        .confirmationDialog("Discard your changes?", isPresented: $leaving, titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
            // Once the keyboard has settled, the total is in sight, while typing and after Done.
            .onChange(of: onTotal) { _, on in
                Task { try? await Task.sleep(for: .milliseconds(on ? 350 : 600)); guard on || !typing else { return }; withAnimation(Weight.settle) { proxy.scrollTo("total", anchor: .center) } }
            }
            // Any figure can bring in a row or a notice above it, which pushed the field under the keyboard.
            .onChange(of: draft.totalText) { old, new in
                guard onTotal else { return }
                // To the cent, like every amount: "286.001" was taken as typed.
                let clean = CostField.entered(new, after: old, decimals: cur == "¥" ? 2 : Currency.digits(cur))   // "¥" could be yuan
                if clean != new { draft.totalText = clean; return }
                Task { try? await Task.sleep(for: .milliseconds(100)); withAnimation(Weight.settle) { proxy.scrollTo("total", anchor: .center) } }
            }
            .safeAreaInset(edge: .bottom) {
                if !typing {
                PrimaryButton(title: shared && step == 0 ? String(localized: "Next: your share") : String(localized: "Save")) {
                    if shared && step == 0 { draft.step = 1 } else { save() }   // at once: fading, the receipt and your share were read through each other
                }
                .disabled((items.isEmpty && total == nil) || (step == 1 && pickMine && mine.isEmpty))
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
                } else { NumberPadBar() }
            }
            }
            .sheet(isPresented: $draft.adding) {
                AddReceiptItem(draft: draft, currency: cur, tint: tint) { draft.items.append($0) }
                    .presentationDetents([.height(320)]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            }
            .sheet(isPresented: $draft.addingCharge) {
                AddReceiptItem(draft: draft, currency: cur, tint: tint, charge: true) { draft.charges.append($0) }
                    .presentationDetents([.height(440)]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            }
        }
        // Typed something: a swipe down doesn't throw it away. Cancel still closes it.
        .interactiveDismissDisabled(draft.changed || !read.typed)
    }

    private func add() { draft.newRow(); draft.adding = true }

    /// What the self-check found, in plain words, with a way to fix it right there.
    @ViewBuilder private var checkSection: some View {
        switch check {
        case .good where unsureCount == 0:
            Section { Label("The receipt adds up.", systemImage: "checkmark.seal.fill").font(Typo.secondary).foregroundStyle(Theme.green) }
        case .short(let have, let want):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Something's missing", systemImage: "exclamationmark.triangle.fill").font(Typo.headline).foregroundStyle(Theme.amberText)
                    Text("The lines add up to \(Money.exact(cur, have)), the receipt says \(Money.exact(cur, want)). A line may be bent out of view or faded.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    Button("Add what's missing") { add() }.font(Typo.headline).foregroundStyle(tint)
                }
                .padding(.vertical, 4)
            }
        case .over(let have, let want):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Doesn't add up", systemImage: "exclamationmark.triangle.fill").font(Typo.headline).foregroundStyle(Theme.amberText)
                    // Points at highlighted lines only when there are some.
                    Text(items.contains(where: \.unsure) || charges.contains(where: \.unsure)
                         ? "The lines come to \(Money.exact(cur, have)), more than the \(Money.exact(cur, want)) printed. A price was probably misread. Check the highlighted ones."
                         : "The lines come to \(Money.exact(cur, have)), more than the total of \(Money.exact(cur, want)). Check the prices and the total.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .padding(.vertical, 4)
            }
        default:
            if unsureCount > 0 {
                Section {
                    Label("\(unsureCount) lines were hard to read. Give them a quick look.",
                          systemImage: "eye.fill").font(Typo.secondary).foregroundStyle(Theme.amberText)
                }
            } else if items.isEmpty {
                Section { Text("Type the total below, and add items if you want them in your stats.").font(Typo.secondary).foregroundStyle(Ember.ink2) }
            }
        }
    }

    private func save() {
        let had = items.compactMap { it -> OrderItem? in
            let n = shared && pickMine ? it.units.filter(mine.contains).count : it.qty
            return n > 0 ? OrderItem(name: it.name, qty: n) : nil
        }
        onSave(ReceiptResult(items: had, yourCost: shared ? myShare : billTotal,
                             tableTotal: shared ? billTotal : nil, currency: cur))
    }

    private func row(_ label: String, _ v: Double, bold: Bool = false) -> some View {
        HStack {
            Text(label).font(bold ? Typo.headline : Typo.body)
            Spacer()
            Text(Money.exact(cur, v)).font((bold ? Typo.headline : Typo.body).monospacedDigit())
        }
    }

    private func choice(_ title: String, _ sub: String, on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: on ? "largecircle.fill.circle" : "circle").scaledFont(22, cap: 1.35).foregroundStyle(on ? tint : Ember.ink3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(sub).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A price you can tap to fix.
private struct PriceField: View {
    @Binding var value: Double
    let currency: String
    @State private var text = ""
    var body: some View {
        HStack(spacing: 4) {
            if !currency.isEmpty, !Money.after(currency) { Text(currency).foregroundStyle(Ember.ink2) }
            TextField("0.00", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .frame(minWidth: 72).fixedSize()   // 125,000.00 needs more room than 38.00
            if Money.after(currency) { Text(currency).foregroundStyle(Ember.ink2) }
        }
        .font(Typo.body.monospacedDigit())
        .onAppear { text = ReceiptSheet.plain(value) }
        .onChange(of: text) { _, t in if let v = ReceiptSheet.number(t), abs(v - value) > 0.001 { value = v } }
    }
}

/// "What did we miss?": one item (or one charge: service, tax, tip, discount), its price, save.
struct AddReceiptItem: View {
    @ObservedObject var draft: ReceiptDraft
    let currency: String
    let tint: Color
    var charge = false
    var onSave: (ReceiptItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool

    private var name: String { draft.newName }
    private static let presets = ["Service charge", "GST", "VAT", "Tax", "Tip", "Discount"]
    private var amount: Double? { ReceiptSheet.number(draft.newPrice) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(charge ? "Add a charge" : "Add an item").typo(.section)
            if charge {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.self) { p in
                            Button {
                                draft.newName = loc(p)
                                draft.newDiscount = p == "Discount"
                            } label: {
                                Text(loc(p)).font(Typo.secondary).foregroundStyle(name == loc(p) ? Ember.selectedText : Theme.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(name == loc(p) ? Ember.selectedFill : Ember.solidGlass, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            TextField(charge ? "Service charge 10%" : "What was it?", text: $draft.newName).focused($focus)
                .font(Typo.body).padding(16).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            HStack {
                Text(currency.isEmpty ? String(localized: "Price") : currency).foregroundStyle(Ember.ink2)
                TextField("0.00", text: $draft.newPrice).keyboardType(.decimalPad)
            }
            .font(Typo.body).padding(16).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            if charge {
                Toggle("Takes money off (a discount)", isOn: $draft.newDiscount).tint(tint).font(Typo.secondary)
            }
            PrimaryButton(title: String(localized: "Save")) {
                let v = abs(amount ?? 0)
                onSave(ReceiptItem(name: name.trimmingCharacters(in: .whitespaces), price: charge && draft.newDiscount ? -v : v))
                draft.newRow()
                dismiss()
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amount == nil)
        }
        .padding(Theme.margin)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.ground)
        .onAppear { focus = true }
    }
}
