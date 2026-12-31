#!/bin/bash
# Bills, opening hours and contacts' phone numbers as people really have them. Runs the app's own rules without an iPhone:
#   bash scripts/real-life-test.sh        (SWIFTC=/path/to/swiftc if it isn't on the PATH; works on Linux too)
set -e
here=$(cd "$(dirname "$0")/.." && pwd); out=$(mktemp -d)
python3 - "$here/Sources/" "$out/rules.swift" <<'PY'
import sys
S, to = sys.argv[1:]
rd = lambda f: open(S + f, encoding="utf-8").read()
def block(t, start):
    i = t.index(start); k = t.index('{', i); d = 0
    while True:
        d += (t[k] == '{') - (t[k] == '}')
        if d == 0: return t[i:k + 1]
        k += 1
r = rd('Receipt.swift')
o = "import Foundation\n" + "" + block(r, 'struct ReceiptItem') + "\n" + block(r, 'struct ReceiptRead: ') + "\nstruct ReceiptLine { let text: String; let confidence: Float }\n" + block(r, 'struct ReceiptPiece') + "\n"
o += "enum ReceiptReader {\n static let sureEnough: Float = 0.5\n" + r[r.index('    /// Receipts put the name and price far'):r.index('#if canImport(FoundationModels)\n/// Apple')]
o += block(rd('CostField.swift'), 'extension String {') + "\n"
o += "enum Money {\n" + block(rd('Models.swift'), 'static func parse(_ s: String') + "\n" + block(rd('Models.swift'), 'static func number(_ raw') + "\n}\n"
o += block(rd('CostField.swift'), 'enum Currency {') + "\n" + "enum Cost {\n" + block(rd('CostField.swift'), 'static func clean(_ s: String') + "\n" + block(rd('CostField.swift'), 'static func entered(') + "\n}\n" + block(rd('PlaceExtras.swift'), 'struct OpeningHours {') + "\n"
o += block(rd('PhoneVerify.swift'), 'enum PhoneNumbers {').split('    static func hash(')[0] + "}\n"
h = rd('ImportHistory.swift')
o += "enum HistoryImport {\n" + h[h.index('    private static let noise'):h.index('    /// Turns pasted text')] + block(h, 'static func clean(_ line').replace('nameFromMapsURL(s) ?? nameFromAppleMapsURL(s)', 'Optional<String>.none') + "\n}\n"
o = o.replace('String(localized: ', 'said(') + "\nfunc said(_ s: String) -> String { s }\n"
open(to, 'w', encoding="utf-8").write(o)
PY
cat > "$out/main.swift" <<'SW'
import Foundation
var failed = 0, n = 0
func check<T: Equatable>(_ what: String, _ got: T, _ want: T) { n += 1; if got != want { failed += 1; print("FAILED", what, "| got", got, "| want", want) } }
func bill(_ what: String, _ lines: [String], total: Double?, sub: Double? = nil, items: [Double], charges: [Double] = [], currency: String = "") {
    let r = ReceiptReader.parse(lines)
    check(what + " total", r.total, total); check(what + " subtotal", r.subtotal, sub); check(what + " items", r.items.map(\.price), items)
    check(what + " charges", r.charges.map(\.price), charges); check(what + " currency", r.currency, currency)
}
bill("Mumbai", ["Butter Chicken  1  650.00", "Dal Makhani  1  425.00", "Garlic Naan  3  270.00", "Sub Total  1,345.00", "CGST 2.5%  33.63", "SGST 2.5%  33.63", "Round Off  -0.26", "Grand Total  1,412.00"],
     total: 1412, sub: 1345, items: [650, 425, 270], charges: [33.63, 33.63, -0.26])
bill("Mumbai, no paise", ["Butter Chicken  Rs. 650", "Dal Makhani  Rs. 425/-", "Total  Rs. 1,075/-"], total: 1075, items: [650, 425])
bill("Delhi, a big table", ["Tasting menu  ₹1,10,000.00", "Total  ₹1,25,000.00"], total: 125000, items: [110000], currency: "₹")
bill("Dubai", ["Burrata  75.00", "Wagyu Ribeye  1,150.00", "Sub Total  1,225.00", "Total AED  1,225.00"], total: 1225, sub: 1225, items: [75, 1150], currency: "AED")
bill("New York", ["Cacio e Pepe  $28.00", "Negroni  $18.00", "Subtotal  $46.00", "Sales Tax 8.875%  $4.08", "Total  $50.08"], total: 50.08, sub: 46, items: [28, 18], charges: [4.08], currency: "$")
bill("Phnom Penh, US$", ["Amok  US$100.00", "Total  US$100.00"], total: 100, items: [100], currency: "USD")
bill("Toronto, CA$", ["Poutine  CA$18.50", "Total  CA$18.50"], total: 18.5, items: [18.5], currency: "CAD")
bill("Sydney, AU$ and a code", ["Flat white  AU$5.50", "Total AUD  5.50"], total: 5.5, items: [5.5], currency: "AUD")
bill("Hong Kong", ["Goose  HK$180.00", "Total  HK$180.00"], total: 180, items: [180], currency: "HK$")
bill("New York, over a thousand", ["Omakase  1,250.00", "Total  $1,360.94"], total: 1360.94, items: [1250], currency: "$")
bill("Singapore", ["Chilli Crab  98.00", "Subtotal  98.00", "10% Service Charge  9.80", "9% GST  9.70", "TOTAL  S$117.50"], total: 117.5, sub: 98, items: [98], charges: [9.8, 9.7], currency: "S$")
bill("Tokyo", ["Ramen  ¥1,200", "Gyoza  ¥450", "Total  ¥1,650"], total: 1650, items: [1200, 450], currency: "¥")
bill("Lisbon", ["Bacalhau  18,50", "Vinho  1.234,50", "Total  1.253,00"], total: 1253, items: [18.5, 1234.5])
bill("Tokyo, no yen sign", ["ラーメン  950", "餃子  450", "Beer  1,200", "合計 Total  2,600"], total: 2600, items: [950, 450, 1200])
bill("Osaka, yen after", ["Ramen  950円", "Total  950円"], total: 950, items: [950], currency: "¥")
bill("Pune, no sign, no paise", ["Hotel Shree, Pune 411004", "Bill No 2231", "Misal Pav  120", "Vegetable Biryani  1,240", "CGST  34", "SGST  34", "Total  1,428"], total: 1428, items: [120, 1240], charges: [34, 34])
bill("Words inside dishes", ["Vegetable Biryani  320.00", "Cashew Chicken  410.00", "Cardamom Tea  60.00", "Fondue  90.00", "Grande Latte  45.00", "Private Reserve  80.00", "Total  1,005.00"], total: 1005, items: [320, 410, 60, 90, 45, 80])
bill("Paying isn't food", ["Latte  5.00", "Total  5.00", "Credit Card  5.00", "Cash  10.00", "Change  5.00", "Time 20.15"], total: 5, items: [5])
bill("Madrid", ["Gambas  12,50 €", "Vino  1.234,50 €", "Total  1.247,00 €"], total: 1247, items: [12.5, 1234.5], currency: "€")
bill("Kraków", ["Żurek  24,00 zł", "Total  24,00 zł"], total: 24, items: [24], currency: "zł")
bill("Dubai, code after", ["Karak  5.00 AED", "Total  5.00 AED"], total: 5, items: [5], currency: "AED")
bill("Tax letters", ["Burger  12.50 A", "Water  2.00 *", "Total  14.50"], total: 14.5, items: [12.5, 2])
bill("Money off", ["Steak  1,200.00", "Discount  -200.00", "Voucher  (50.00)", "Loyalty  20.00-", "Service - 93.00", "Total  1,023.00"], total: 1023, items: [1200], charges: [-200, -50, -20, 93])
bill("Total with tax in it", ["Laksa  18.00", "Total incl. GST  18.00", "Total GST  1.49"], total: 18, items: [18])
bill("Total, then its tax", ["Laksa  18.00", "Total  18.00", "Total includes GST  1.49"], total: 18, items: [18])
bill("Dubai, tax inside", ["water still l  28.00", "flatbread  27.00", "flat iron steak  430.00", "fries  46.00", "Total  531.00", "A: VAT on 474.11: AED 23.71  =497.82", "B: DM Fees on 474.10: AED 33.19  =507.29"], total: 531, items: [28, 27, 430, 46], currency: "")
for (sign, what) in [("-", "minus"), ("", "nothing"), ("= ", "equals"), ("- ", "a dash")] {
    bill("Dubai, a line missed, \(what)", ["water still l  27.00", "flatbread  430.00", "flat iron steak  46.00", "Total  531.00", "A: VAT on 474.11: AED 23.71  \(sign)497.82", "B: DM Fees on 474.10: AED 33.19  \(sign)507.29"], total: 531, sub: 531, items: [27, 430, 46], currency: "")
}
bill("Dubai, tax on top", ["Steak  430.00", "Fries  44.11", "A: VAT on 474.11: AED 23.71  497.82", "B: DM Fees on 474.10: AED 33.19  507.29", "Total  531.01"], total: 531.01, items: [430, 44.11], charges: [23.71, 33.19])
bill("Dubai, tax table", ["Mezze  105.00", "Total  105.00", "Rate  Net  VAT  Gross", "A 5%  100.00  5.00  105.00"], total: 105, items: [105])
bill("Dubai, net above", ["Mezze  105.00", "Subtotal  100.00", "VAT 5%  5.00", "Total  105.00"], total: 105, items: [105])
bill("Dubai, service, fee and VAT", ["Mezze  100.00", "Subtotal  100.00", "Service charge 10%  10.00", "Municipality Fee 7%  7.00", "VAT 5%  5.85", "Total  122.85"], total: 122.85, sub: 100, items: [100], charges: [10, 7, 5.85])
bill("Dubai, net under the total", ["Mezze  105.00", "Grand Total  105.00", "Total excl. VAT  100.00", "VAT 5.00%  5.00"], total: 105, items: [105])
bill("Dubai, taxed twice on paper", ["Mezze  100.00", "VAT 5%  5.00", "Total  105.00", "VAT 5.00% on 100.00  5.00"], total: 105, items: [100], charges: [5])
bill("London, VAT on", ["Pie  12.00", "Total  £12.00", "VAT 20% on 10.00  2.00"], total: 12, items: [12], currency: "£")
bill("Dubai, tourism and tip", ["Mezze  200.00", "Tourism Fee  10.00", "Tip  20.00", "Total  230.00"], total: 230, items: [200], charges: [10, 20])
bill("A charge that can't be", ["Mezze  50.00", "Tea  10.00", "Service  900.00", "Total  95.00"], total: 95, items: [50, 10])
/// How many of each.
func many(_ what: String, _ lines: [String], _ want: [String]) {
    check(what, ReceiptReader.parse(lines).items.map { "\($0.qty) \($0.name) \($0.price)" }, want)
}
let four = ["2 flat iron steak 430.0"]
many("Two steaks in front", ["1 water still l  27.00", "1 flatbread  28.00", "2 flat iron steak  430.00", "1 fries  46.00", "Total  531.00"], ["1 water still l 27.0", "1 flatbread 28.0"] + four + ["1 fries 46.0"])
many("Two steaks, nothing else numbered", ["water still l  27.00", "2 flat iron steak  430.00", "Total  457.00"], ["1 water still l 27.0"] + four)
many("Two steaks with the price of one", ["flat iron steak  2  215.00  430.00", "fries  1  46.00  46.00", "Total  476.00"], four + ["1 fries 46.0"])
many("Two steaks, one price only", ["flat iron steak  215.00  430.00", "Total  430.00"], four)
many("Two steaks, in front with the price of one", ["2  flat iron steak  215.00  430.00", "Total  430.00"], four)
many("Two steaks, x", ["2x flat iron steak  430.00", "Total  430.00"], four)
many("Two steaks, under", ["flat iron steak  430.00", "2 x 215.00", "Total  430.00"], four)
many("Two steaks, under with both", ["flat iron steak", "2 x 215.00  430.00", "fries  46.00", "Total  476.00"], four + ["1 fries 46.0"])
many("Two steaks, the price of one first", ["2 x 215.00 flat iron steak  430.00", "Total  430.00"], four)
many("Three naans behind", ["Butter Chicken  1  650.00", "Garlic Naan  3  270.00", "Total  920.00"], ["1 Butter Chicken 650.0", "3 Garlic Naan 270.0"])
many("Names with numbers", ["7 Up  12.00", "4 Seasons Pizza  60.00", "3 Cheese Toast  30.00", "Cuvée 12  90.00", "Total  192.00"], ["1 7 Up 12.0", "1 4 Seasons Pizza 60.0", "1 3 Cheese Toast 30.0", "1 Cuvée 12 90.0"])
/// The same bill photographed crooked or bent: names at the left, prices at the right, as the phone hands them over.
func held(_ slope: Double, bend: Double = 0, seen: Bool, gap: Double = 0.03) -> ReceiptRead {
    let said = [("Table 12", ""), ("water still l", "27.00"), ("flatbread", "28.00"), ("2 flat iron steak", "430.00"), ("fries", "46.00"), ("", ""), ("Total", "531.00"), ("A: VAT on 474.11: AED 23.71", "=497.82"), ("B: DM Fees on 474.10: AED 33.19", "=507.29")]
    var all: [ReceiptPiece] = []
    for (i, l) in said.enumerated() {
        let y = 0.8 - Double(i) * gap
        for (t, x) in [(l.0, 0.25), (l.1, 0.85)] where !t.isEmpty {
            let k = slope + bend * (y - 0.5)
            all.append(ReceiptPiece(x: x, y: y + k * (x - 0.5), h: 0.018, w: x < 0.5 ? 0.3 : 0.1, slope: seen ? k : 0, s: t, c: 1))
        }
    }
    return ReceiptReader.parse(ReceiptReader.lined([all]))
}
for gap in [0.03, 0.022] { for seen in [true, false] { for k in [0, 0.02, -0.02, 0.04, -0.04, 0.05, -0.05, 0.06, -0.06] { for b in [0, 0.05, -0.05] {
    let r = held(k, bend: b, seen: seen, gap: gap)
    check("Lines \(gap) apart, held at \(k), bent \(b), \(seen ? "slope seen" : "not seen")", r.items.map { "\($0.qty) \($0.name) \($0.price)" }, ["1 water still l 27.0", "1 flatbread 28.0", "2 flat iron steak 430.0", "1 fries 46.0"])
} } } }
bill("Clock", ["Opened 7.45 PM", "Latte  22.00", "Total  22.00"], total: 22, items: [22])
for c in ["USD", "SGD", "HKD", "AUD", "CAD", "NZD", "TWD", "MXN", "BRL", "JPY", "CNY", "INR", "PKR", "LKR", "AED", "GBP", "EUR", "IDR"] { for land in ["SG", "US", "HK", "AU", "CA", "NZ", "TW", "MX", "BR", "JP", "CN", "IN", "PK", "LK", "AE", "GB", "ES", "ID", ""] {
    check("\(c) paid in \(land) comes back", Currency.code(forSymbol: Currency.written(c, in: land), country: land) ?? "", c)
} }
for (t, c, w) in [("$", "US", "$"), ("USD", "SG", "$"), ("$", "CA", Currency.symbol("CAD")), ("¥", "JP", "¥"), ("¥", "CN", "CNY"), ("CNY", "JP", "CNY"), ("JPY", "SG", "¥"), ("Rs", "LK", "LKR"), ("SGD", "SG", "S$"), ("", "AE", "AED"), ("AED", "AE", "AED"), ("??", "SG", "??")] {
    check("One sum \(t) in \(c)", Currency.apart(t, country: c), w)
}
for (p, c, w) in [("", "IN", "₹"), ("Rs.", "IN", "₹"), ("Rs", "PK", "Rs"), ("$", "SG", "S$"), ("SGD", "SG", "S$"), ("$", "US", "$"), ("USD", "KH", Currency.symbol("USD")), ("USD", "SG", "USD"), ("USD", "AE", "$"), ("SGD", "MY", "S$"), ("AUD", "AU", "A$"), ("CNY", "JP", "CNY"), ("CNY", "CN", "¥"), ("USD", "HK", "USD"), ("USD", "US", "$"), ("CAD", "CA", Currency.symbol("CAD")), ("Dhs", "AE", "AED"), ("", "AE", "AED"), ("¥", "JP", "¥"), ("TAX", "SG", "S$"), ("€", "ES", "€"), ("£", "SG", "£")] {
    check("Printed \(p) in \(c)", Currency.printed(p, country: c), w)
}
bill("Not money", ["Table 12", "Covers 4", "Tel 04 388 1234", "GSTIN 27AAACT2727Q1ZV", "Latte  22.00", "Croissant  18.00"], total: nil, items: [22, 18])

// Thousands the way other countries print them.
bill("Bali", ["Nasi Goreng  Rp 45.000", "Bebek  Rp 145.000", "Subtotal Rp 190.000", "PB1 10%  Rp 19.000", "Total Rp 209.000"], total: 209000, sub: 190000, items: [45000, 145000], charges: [19000], currency: "Rp")
bill("Hanoi", ["Pho  85.000đ", "Beer  25.000đ", "Total 110.000đ"], total: 110000, items: [85000, 25000], currency: "₫")
bill("Kuwait stays unread", ["Karak 0.500", "Machboos 4.250", "Total KD 4.750"], total: nil, items: [])
bill("Zurich", ["Rösti 1'240.00", "Summe 1'240.00", "MwSt 8.1% 92.92"], total: 1240, items: [1240])
bill("Warsaw", ["Żurek 24,00", "Kaczka 1 189,00", "Rabat 13,00", "SUMA PLN 1 200,00", "PTU B 8% 8,37", "Gotówka 1 200,00", "Reszta 0,00"], total: 1200, items: [24, 1189], charges: [-13], currency: "PLN")
bill("Warsaw, one of each", ["Pierogi 1 24,00", "Kawa 2 18,00", "Razem 42,00"], total: 42, items: [24, 18])
bill("Barcelona", ["Mesa 5 20.15", "Pulpo 18,00", "Caña 3,50", "IVA 10% 1,95", "TOTAL 21,50", "Efectivo 50,00", "Cambio 28,50"], total: 21.5, items: [18, 3.5])
bill("Tax on top stays", ["Burger 20.00", "Sales Tax 1.60", "Total 21.60"], total: 21.6, items: [20], charges: [1.6])
for (t, d, w) in [("45.000", 0, "45000"), ("1,650", 0, "1650"), ("Rp 45.000", 0, "45000"), ("45.5", 0, "45"), ("45.", 0, "45"), ("12,5", 2, "12.5"), ("1225.00", 2, "1225.00")] { check("typed " + t, Cost.clean(t, decimals: d), w) }

func open(_ raw: String) -> [String] { OpeningHours(raw)?.week.map { $0.map { "\($0.lowerBound / 60)-\($0.upperBound / 60)" }.joined(separator: ",") } ?? ["none"] }
let week = Array(repeating: "9-17", count: 5)
check("a comma before a day", open("Mo-Fr 09:00-17:00, Sa 10:00-14:00"), week + ["10-14", ""])
check("the same with a semicolon", open("Mo-Fr 09:00-17:00; Sa 10:00-14:00"), week + ["10-14", ""])
check("lunch and dinner", open("Mo-Su 12:00-15:00,19:00-23:00"), Array(repeating: "12-15,19-23", count: 7))
check("a second sitting added", open("Mo-Fr 12:00-15:00, Fr 19:00-23:00"), Array(repeating: "12-15", count: 4) + ["12-15,19-23", "", ""])
check("days in a list", open("Mo-Th,Su 12:00-00:00; Fr,Sa 12:00-02:00"), Array(repeating: "12-24", count: 4) + ["12-26", "12-26", "12-24"])
check("holidays first", open("PH,Mo-Su 11:00-23:00"), Array(repeating: "11-23", count: 7))
check("holidays last", open("Mo-Su 11:00-23:00, PH 12:00-20:00"), Array(repeating: "11-23", count: 7))
check("holidays alone", open("Mo-Su 11:00-23:00; PH off"), Array(repeating: "11-23", count: 7))
check("a note", open("Mo-Su 12:00-23:00 \"kitchen until 22:00\" || \"on appointment\""), Array(repeating: "12-23", count: 7))
check("closed on Mondays", open("Tu-Su 18:00-22:00; Mo off"), [""] + Array(repeating: "18-22", count: 6))

func reads(_ raw: String, _ code: String, _ want: String) { check("phone " + raw, PhoneNumbers.readings(raw, defaultCode: code).contains(want), true) }
reads("050 123 4567", "971", "+971501234567"); reads("971 50 123 4567", "971", "+971501234567"); reads("+971 (0)50 123 4567", "971", "+971501234567")
reads("98201 23456", "91", "+919820123456"); reads("919820123456", "91", "+919820123456"); reads("09820123456", "91", "+919820123456"); reads("91234 56789", "91", "+919123456789")
reads("(212) 555-0123", "1", "+12125550123"); reads("1 212 555 0123", "1", "+12125550123"); reads("011 91 98201 23456", "1", "+919820123456")
reads("9123 4567", "65", "+6591234567"); reads("6591234567", "65", "+6591234567"); reads("0044 7700 900123", "971", "+447700900123")
// A list pasted from Notes. Nothing means it's left out.
for (line, want) in [("- 3 Fils", "3 Fils"), ("11 Madison Park", "11 Madison Park"), ("2. 99 Sushi Bar", "99 Sushi Bar"), ("3. Burnt Ends", "Burnt Ends"), ("• Trèsind Studio 🔥", "Trèsind Studio"), ("21 Club - drinks", "21 Club drinks"),
                     ("1) Bademiya", "Bademiya"), ("50/50 Bar", "50/50 Bar")] { check("list " + line, HistoryImport.clean(line), want) }
reads("\u{202A}+44 7700 900123\u{202C}", "971", "+447700900123"); reads("٠٥٠ ١٢٣ ٤٥٦٧", "971", "+971501234567"); reads("\u{200E}+971 50 123 4567", "65", "+971501234567")
for (o, t, d, w) in [("12", "120.", 2, "120."), ("", "12", 2, "12"), ("120.", "120.50", 2, "120.50"), ("120.5", "120.505", 2, "120.50"), ("", "1,412.00", 2, "1412.00"), ("", "1.412,50", 2, "1412.50"), ("", "S$ 1,225", 2, "1225.00"), ("12", "12,5", 2, "12.5"), ("", "45.000", 0, "45000"), ("60.25", "40.25", 2, "40.25"), ("", "", 2, "")] { check("entered " + o + " to " + t, Cost.entered(t, after: o, decimals: d), w) }
for (t, d, w) in [("1234567.89", 2, "1234567.89"), ("1500000000", 0, "1500000000"), ("100000.505", 2, "100000.50")] { check("typed big " + t, Cost.clean(t, decimals: d), w) }
for (t, d, w) in [("٤٥٫٥", 2, "45.5"), ("४५", 2, "45"), ("١٢٢٥", 0, "1225")] { check("typed " + t, Cost.clean(t, decimals: d), w) }
check("Arabic figures", Money.number("١٬٢٢٥٫٥٠"), 1225.5); check("Kept as it is", "Café 45".figures, "Café 45")
for line in ["4.5", "4.5 (1,234)", "1,234 reviews", "12 places", "10 min", "2.3 km", "9:41", "85%", "7 Dempsey Road", "88 Market St", "24 hours", "20", "2026-12-30", "50 saved", "Open now", "15 mins walk"] { check("not a place: " + line, HistoryImport.clean(line), nil) }
print(failed == 0 ? "all \(n) passed" : "\(failed) of \(n) failed"); exit(failed == 0 ? 0 : 1)
SW
"${SWIFTC:-swiftc}" -swift-version 5 -o "$out/t" "$out/rules.swift" "$out/main.swift" && "$out/t"
