import Foundation
import Compression

// MARK: - A spreadsheet of places (Excel or CSV): one row per spot, with the tier, price and whether you've been.
// Read on the phone: an .xlsx is a zip of XML files, unzipped here with Apple's Compression and read with XMLParser.

/// The tiers people sort their spots into, from an everyday go-to to a once-a-year place.
enum ListTier: String, Codable, CaseIterable, Identifiable {
    case everyday, treat, occasion, celebration, crown
    var id: String { rawValue }

    /// The full name, as people write it in their sheets.
    var label: String {
        switch self {
        case .everyday: String(localized: "Everyday Delight")
        case .treat: String(localized: "Thoughtful Treat")
        case .occasion: String(localized: "Memorable Occasion")
        case .celebration: String(localized: "Landmark Celebration")
        case .crown: String(localized: "Crown Jewel")
        }
    }

    /// For the "What's it for?" chips.
    var short: String {
        switch self {
        case .everyday: String(localized: "Everyday")
        case .treat: String(localized: "Treat")
        case .occasion: String(localized: "Occasion")
        case .celebration: String(localized: "Celebrate")
        case .crown: String(localized: "Crown Jewel")
        }
    }

    /// "Everyday Delight", "Memorable Ocassion", "landmark", "Crown Jewel ⭐" …
    init?(text: String) {
        let t = text.lowercased()
        if t.contains("everyday") || t.contains("delight") { self = .everyday }
        else if t.contains("treat") || t.contains("thoughtful") { self = .treat }
        else if t.contains("memorable") || t.contains("occasion") || t.contains("ocassion") || t.contains("occassion") { self = .occasion }
        else if t.contains("landmark") || t.contains("celebration") { self = .celebration }
        else if t.contains("crown") || t.contains("jewel") { self = .crown }
        else { return nil }
    }

    /// The tiers a "What's it for?" chip covers: Celebration includes your crown jewels.
    func covers(_ other: ListTier) -> Bool { self == other || (self == .celebration && other == .crown) }
}

/// The tier you gave each place in your own sheet, kept on the phone by place ID.
final class ListTiers {
    static let shared = ListTiers()
    private static let key = "list.tiers"
    private(set) var tiers: [String: ListTier]

    private init() {
        tiers = (UserDefaults.standard.data(forKey: Self.key)).flatMap { try? JSONDecoder().decode([String: ListTier].self, from: $0) } ?? [:]
    }

    func tier(_ placeID: String) -> ListTier? { tiers[placeID] }
    var isEmpty: Bool { tiers.isEmpty }

    func set(_ tier: ListTier?, for placeID: String) {
        tiers[placeID] = tier
        if let d = try? JSONEncoder().encode(tiers) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

enum SheetImport {
    static let maxRows = 400

    // MARK: Reading the file

    /// Each sheet of an .xlsx as rows of text, with its name. Empty when the file isn't one.
    static func sheets(xlsx data: Data) -> [(name: String, rows: [[String]])] {
        let files = Zip.entries(data)
        guard let wb = files["xl/workbook.xml"] else { return [] }
        let shared = SharedStrings.parse(files["xl/sharedStrings.xml"] ?? Data())
        // Sheet names, and the file each one lives in.
        let rels = Rels.parse(files["xl/_rels/workbook.xml.rels"] ?? Data())
        var out: [(String, [[String]])] = []
        for (i, s) in Workbook.parse(wb).enumerated() {
            var target = rels[s.rid] ?? "worksheets/sheet\(i + 1).xml"
            if target.hasPrefix("/") { target.removeFirst() } else if !target.hasPrefix("xl/") { target = "xl/" + target }
            guard let xml = files[target] else { continue }
            let rows = SheetCells.parse(xml, shared: shared)
            if !rows.isEmpty { out.append((s.name, rows)) }
        }
        return out
    }

    /// Does this CSV look like a list of places with columns we understand (price, tier, address…)?
    static func looksLikeSheet(_ rows: [[String]]) -> Bool {
        guard let header = rows.first else { return false }
        let cols = Columns(header)
        return cols.tier != nil || cols.price != nil || cols.location != nil || cols.review != nil
    }

    // MARK: Rows into places

    /// The places in one sheet. The sheet's name says what kind of place they are ("Coffee", "Bars"), unless a column does.
    static func candidates(rows: [[String]], sheet: String) -> [ImportCandidate] {
        guard let headerAt = rows.prefix(5).firstIndex(where: { Columns($0).name != nil }) ?? (rows.isEmpty ? nil : 0) else { return [] }
        let cols = Columns(rows[headerAt])
        let sheetKind = kind(from: sheet)
        var out: [ImportCandidate] = []
        for r in rows.dropFirst(headerAt + 1) {
            func cell(_ i: Int?) -> String { i.flatMap { $0 < r.count ? r[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            let name = cleanName(cell(cols.name ?? 0))
            guard !name.isEmpty else { continue }
            // Gone for good: never worth matching.
            if r.contains(where: isClosed) { continue }
            var c = ImportCandidate(query: name, near: nil)
            let loc = cell(cols.location)
            c.address = loc.isEmpty ? nil : loc
            c.kind = cols.kind.flatMap { kind(from: cell($0)) } ?? sheetKind
            c.tier = ListTier(text: cell(cols.tier))
            c.price = price(cell(cols.price))
            // A date or a score means you've been; a blank means it's one to try.
            if cols.review != nil { c.been = !cell(cols.review).isEmpty }
            out.append(c)
            if out.count >= maxRows { break }
        }
        return out
    }

    /// Every sheet in the workbook, in order, without the same place twice.
    static func candidates(sheets: [(name: String, rows: [[String]])]) -> [ImportCandidate] {
        var out: [ImportCandidate] = [], seen = Set<String>()
        for s in sheets {
            for c in candidates(rows: s.rows, sheet: s.name) where seen.insert("\(c.kind?.rawValue ?? "")|\(c.query.lowercased())").inserted {
                out.append(c)
                if out.count >= maxRows { return out }
            }
        }
        return out
    }

    static func isClosed(_ s: String) -> Bool {
        let t = s.uppercased()
        return t.contains("CLOSED FOR GOOD") || t.contains("CLSOED") || t.contains("PERMANENTLY CLOSED") || t == "CLOSED"
    }

    /// "Native (Singapore ⭐️)" → "Native": notes in brackets and stars aren't part of the name.
    static func cleanName(_ s: String) -> String {
        var n = s.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        n = String(String.UnicodeScalarView(n.unicodeScalars.filter { !($0.properties.isEmojiPresentation || $0.value == 0x2B50 || $0.value == 0xFE0F) }))
        return n.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "&'’"))))
    }

    static func kind(from s: String) -> Experience? {
        let t = s.lowercased()
        if t.contains("bar") || t.contains("drink") || t.contains("cocktail") || t.contains("pub") { return .bar }
        if t.contains("coffee") || t.contains("caf") || t.contains("bakery") || t.contains("brunch") { return .coffee }
        if t.contains("restaurant") || t.contains("food") || t.contains("eat") || t.contains("dining") { return .restaurant }
        return nil
    }

    /// "$$$" stays; "45787" (a stray date in the price column) doesn't.
    static func price(_ s: String) -> String? {
        let d = s.filter { $0 == "$" || $0 == "£" || $0 == "€" }
        return (1...4).contains(d.count) ? String(repeating: "$", count: d.count) : nil
    }

    /// Which column is which, from the header row.
    struct Columns {
        var name, location, price, review, tier, kind: Int?
        init(_ header: [String]) {
            for (i, raw) in header.enumerated() {
                let h = raw.lowercased().trimmingCharacters(in: .whitespaces)
                guard !h.isEmpty else { continue }
                if name == nil, ["restaurant", "eatery", "name", "place", "spot", "bar", "cafe", "café", "coffee", "title"].contains(where: h.contains) { name = i }
                else if location == nil, h.contains("location") || h.contains("address") { location = i }
                else if price == nil, h.contains("price") || h.contains("cost") { price = i }
                else if review == nil, h.contains("review") || h.contains("visited") || h.contains("been") || h.contains("score") || h.contains("rating") { review = i }
                else if tier == nil, h.contains("classification") || h.contains("tier") || h.contains("occasion") { tier = i }
                else if kind == nil, h == "kind" || h == "type" || h == "category" { kind = i }
            }
        }
    }
}

// MARK: - Unzipping

enum Zip {
    /// The files in a zip, by path. Stored and deflated entries; anything else is skipped.
    static func entries(_ data: Data) -> [String: Data] {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < b.count ? u16(o) | u16(o + 2) << 16 : 0 }
        // The end-of-central-directory record, searched for from the back.
        guard b.count > 22, let eocd = stride(from: b.count - 22, through: max(0, b.count - 65_557), by: -1)
            .first(where: { u32($0) == 0x0605_4B50 }) else { return [:] }
        var p = u32(eocd + 16), out: [String: Data] = [:]
        for _ in 0..<u16(eocd + 10) {
            guard u32(p) == 0x0201_4B50 else { break }
            let method = u16(p + 10), csize = u32(p + 20), usize = u32(p + 24)
            let nlen = u16(p + 28), xlen = u16(p + 30), clen = u16(p + 32), local = u32(p + 42)
            guard p + 46 + nlen <= b.count else { break }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + xlen + clen
            guard u32(local) == 0x0403_4B50 else { continue }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + csize <= b.count else { continue }
            let raw = Data(b[start..<(start + csize)])
            if method == 0 { out[name] = raw }
            else if method == 8, let d = inflate(raw, size: usize) { out[name] = d }
        }
        return out
    }

    /// Raw DEFLATE (Apple's ZLIB here is headerless, which is what zip uses).
    private static func inflate(_ src: Data, size: Int) -> Data? {
        guard size > 0 else { return Data() }
        var dst = Data(count: size)
        let n = dst.withUnsafeMutableBytes { d in
            src.withUnsafeBytes { s in
                compression_decode_buffer(d.bindMemory(to: UInt8.self).baseAddress!, size,
                                          s.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n == size ? dst : nil
    }
}

// MARK: - The XML inside an .xlsx

private final class SharedStrings: NSObject, XMLParserDelegate {
    var out: [String] = [], cur = "", inT = false
    static func parse(_ d: Data) -> [String] {
        let s = SharedStrings(), p = XMLParser(data: d); p.delegate = s; p.parse(); return s.out
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch local(e) { case "si": cur = ""; case "t": inT = true; default: break }
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(e) { case "si": out.append(cur); case "t": inT = false; default: break }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if inT { cur += s } }
}

private final class Workbook: NSObject, XMLParserDelegate {
    var out: [(name: String, rid: String)] = []
    static func parse(_ d: Data) -> [(name: String, rid: String)] {
        let s = Workbook(), p = XMLParser(data: d); p.delegate = s; p.parse(); return s.out
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        guard local(e) == "sheet", let n = a["name"] else { return }
        out.append((n, a["r:id"] ?? a.first { $0.key.hasSuffix(":id") }?.value ?? ""))
    }
}

private final class Rels: NSObject, XMLParserDelegate {
    var out: [String: String] = [:]
    static func parse(_ d: Data) -> [String: String] {
        let s = Rels(), p = XMLParser(data: d); p.delegate = s; p.parse(); return s.out
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        if local(e) == "Relationship", let id = a["Id"], let t = a["Target"] { out[id] = t }
    }
}

/// A worksheet's cells into rows, placed by their column letter so blank cells don't shift the row.
private final class SheetCells: NSObject, XMLParserDelegate {
    let shared: [String]
    var rows: [[String]] = [], row: [String] = []
    var col = 0, type = "", text = "", reading = false
    init(shared: [String]) { self.shared = shared }

    static func parse(_ d: Data, shared: [String]) -> [[String]] {
        let s = SheetCells(shared: shared), p = XMLParser(data: d); p.delegate = s; p.parse()
        return s.rows
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch local(e) {
        case "row": row = []
        case "c":
            col = Self.column(a["r"] ?? "") ?? row.count
            type = a["t"] ?? ""; text = ""
        case "v", "t": reading = true
        default: break
        }
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(e) {
        case "v", "t": reading = false
        case "c":
            var v = text
            if type == "s", let i = Int(v), shared.indices.contains(i) { v = shared[i] }
            if !v.isEmpty {
                while row.count <= col { row.append("") }
                row[col] = v
            }
        case "row": if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        default: break
        }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if reading { text += s } }

    /// "C12" → 2.
    static func column(_ ref: String) -> Int? {
        var n = 0, any = false
        for ch in ref.uppercased() {
            guard let a = ch.asciiValue, (65...90).contains(a) else { break }
            n = n * 26 + Int(a - 64); any = true
        }
        return any ? n - 1 : nil
    }
}

private func local(_ e: String) -> String { e.split(separator: ":").last.map(String.init) ?? e }
