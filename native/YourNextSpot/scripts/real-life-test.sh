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
o = "import Foundation\n" + block(r, 'struct ReceiptItem') + "\n" + block(r, 'struct ReceiptRead: ') + "\nstruct ReceiptLine { let text: String; let confidence: Float }\n"
o += "enum ReceiptReader {\n static let sureEnough: Float = 0.5\n" + r[r.index('    private static let skip ='):r.index('#if canImport(FoundationModels)\n/// Apple')]
o += "enum Money {\n" + block(rd('Models.swift'), 'static func number(_ raw') + "\n}\n"
o += block(rd('CostField.swift'), 'enum Currency {') + "\n" + block(rd('PlaceExtras.swift'), 'struct OpeningHours {') + "\n"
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
bill("New York, over a thousand", ["Omakase  1,250.00", "Total  $1,360.94"], total: 1360.94, items: [1250], currency: "$")
bill("Singapore", ["Chilli Crab  98.00", "Subtotal  98.00", "10% Service Charge  9.80", "9% GST  9.70", "TOTAL  S$117.50"], total: 117.5, sub: 98, items: [98], charges: [9.8, 9.7], currency: "S$")
bill("Tokyo", ["Ramen  ¥1,200", "Gyoza  ¥450", "Total  ¥1,650"], total: 1650, items: [1200, 450], currency: "¥")
bill("Lisbon", ["Bacalhau  18,50", "Vinho  1.234,50", "Total  1.253,00"], total: 1253, items: [18.5, 1234.5])
bill("Not money", ["Table 12", "Covers 4", "Tel 04 388 1234", "GSTIN 27AAACT2727Q1ZV", "Latte  22.00", "Croissant  18.00"], total: nil, items: [22, 18])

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
for line in ["4.5", "4.5 (1,234)", "1,234 reviews", "12 places", "10 min", "2.3 km", "9:41", "85%", "7 Dempsey Road", "88 Market St", "24 hours", "20", "2026-12-30", "50 saved", "Open now", "15 mins walk"] { check("not a place: " + line, HistoryImport.clean(line), nil) }
print(failed == 0 ? "all \(n) passed" : "\(failed) of \(n) failed"); exit(failed == 0 ? 0 : 1)
SW
"${SWIFTC:-swiftc}" -swift-version 5 -o "$out/t" "$out/rules.swift" "$out/main.swift" && "$out/t"
