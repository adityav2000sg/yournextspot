import SwiftUI

// MARK: - What did it cost?
// A currency button and a big number pad field. The currency starts as the spot's own (yen in Tokyo, pounds in
// London), but you can switch it, say for a Revolut payment in pounds, and your recent picks stay at the top.
// It still saves the same text as before ("S$23.68", "45 AED"), so stats, the share card and old visits all read it.

extension String {
    /// 0 to 9, whatever the keyboard writes: a number pad in Arabic, Persian or Hindi types ٤٥٫٥ and ४५.
    var figures: String {
        guard !allSatisfy(\.isASCII) else { return self }
        return String(map { c in
            if c == "٫" { return "." }
            if c == "٬" { return "," }
            guard !c.isASCII, c.unicodeScalars.count == 1, c.unicodeScalars.first?.properties.generalCategory == .decimalNumber, let n = c.wholeNumberValue else { return c }
            return Character(String(n))
        })
    }
}

enum Currency {
    /// The symbols people actually write. Anything else shows its ISO code ("45 AED").
    static let symbols: [String: String] = [
        "SGD": "S$", "USD": "$", "GBP": "£", "EUR": "€", "INR": "₹", "JPY": "¥", "CNY": "¥", "HKD": "HK$",
        "AUD": "A$", "NZD": "NZ$", "CAD": "C$", "MYR": "RM", "KRW": "₩", "THB": "฿", "PHP": "₱", "VND": "₫",
        "IDR": "Rp", "TWD": "NT$", "CHF": "CHF", "TRY": "₺", "ILS": "₪", "BRL": "R$", "MXN": "MX$", "ZAR": "R",
        "RUB": "₽", "UAH": "₴", "PLN": "zł", "NGN": "₦", "PKR": "Rs", "LKR": "Rs", "BDT": "৳", "NPR": "Rs",
    ]

    static func symbol(_ code: String) -> String { symbols[code] ?? code }

    /// The currency a country pays in: "SG" → "SGD".
    static func code(forCountry country: String) -> String? {
        guard !country.isEmpty else { return nil }
        return Locale(identifier: "und_\(country.uppercased())").currency?.identifier
    }

    /// Your phone's own currency: the region's (Settings > General > Language & Region), else dollars.
    static var home: String { Locale.current.currency?.identifier ?? code(forCountry: Locale.current.region?.identifier ?? "") ?? "USD" }

    /// What a saved symbol means. "$" depends on where you were, so the spot's country breaks the tie.
    static func code(forSymbol s: String, country: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.count == 3, t.allSatisfy(\.isLetter) { return t.uppercased() }
        let local = code(forCountry: country)
        if let local, symbols[local] == t { return local }
        if t == "$", let local, symbol(local).hasSuffix("$") { return local }
        return symbols.first { $0.value == t && !["CNY", "LKR", "NPR"].contains($0.key) }?.key
    }

    /// How an amount paid in a country is written down, so it reads back as the same money. US dollars in Singapore go down as
    /// "100 USD": as "$100" they came back as Singapore's, on the form, in Money and between friends.
    static func written(_ c: String, in country: String) -> String {
        let s = symbol(c)
        return code(forSymbol: s, country: country) == c ? s : c
    }

    /// One way of writing each kind of money, for sums over many countries: Canada's "$" is C$, "USD" is "$", and yuan, which
    /// share yen's sign, go by their code.
    static func apart(_ s: String, country: String) -> String {
        guard let c = s.isEmpty ? code(forCountry: country) : code(forSymbol: s, country: country) else { return s }
        return ["CNY", "LKR", "NPR"].contains(c) ? c : symbol(c)
    }

    /// The symbol for what a bill prints: "SGD" and Singapore's "$" are S$, India's "Rs." is ₹. Nothing printed, or a word
    /// that's no currency: the spot's own.
    static func printed(_ s: String, country: String) -> String {
        let local = code(forCountry: country), t = s.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let own = symbol(local ?? home)
        switch t.lowercased() {
        case "": return own
        case "rs", "re", "rupees", "₨": return ["INR", "PKR", "LKR", "NPR"].contains(local ?? "") ? own : symbol("INR")
        case "dh", "dhs", "د.إ": return local == "MAD" ? own : symbol("AED")
        default: break
        }
        guard let c = code(forSymbol: t, country: country), symbols[c] != nil || Locale.commonISOCurrencyCodes.contains(c) else { return own }
        return written(c, in: country)
    }

    /// Money nobody pays in fractions of.
    private static let whole: Set<String> = ["JPY", "KRW", "VND", "IDR", "CLP", "ISK", "PYG", "UGX", "XAF", "XOF", "RWF", "KMF",
                                             "DJF", "GNF", "VUV", "XPF", "BIF"]
    static func digits(code: String) -> Int { whole.contains(code) ? 0 : 2 }
    /// How many decimals an amount in this currency shows. With no symbol, the country's own currency.
    static func digits(_ symbol: String, country: String = "") -> Int {
        digits(code: Self.code(forSymbol: symbol, country: country) ?? Self.code(forCountry: country) ?? "")
    }

    static func name(_ code: String) -> String { Locale.current.localizedString(forCurrencyCode: code) ?? code }

    /// Every currency worth listing, by name.
    static let all: [String] = Locale.commonISOCurrencyCodes.sorted { name($0) < name($1) }

    private static let recentKey = "currency.recent"
    static var recent: [String] {
        get { UserDefaults.standard.stringArray(forKey: recentKey) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(4)), forKey: recentKey) }
    }
    static func used(_ code: String) { recent = [code] + recent.filter { $0 != code } }

    /// What you last paid in, per country: pick pounds once in Singapore (a Revolut card, say) and it sticks there.
    static func preferred(for country: String) -> String? {
        guard !country.isEmpty else { return nil }
        return UserDefaults.standard.string(forKey: "currency.for.\(country.uppercased())")
    }
    static func prefer(_ code: String, for country: String) {
        guard !country.isEmpty else { return }
        UserDefaults.standard.set(code, forKey: "currency.for.\(country.uppercased())")
    }
}

/// A number pad is up for the bill. The form's button steps aside for one Done, in its own strip so it never covers a number.
struct NumberPadUp: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct CostField: View {
    @Binding var text: String
    /// The spot's country, so the currency starts right.
    let country: String
    var tint: Color = Theme.primary
    /// Told which currency it's in, also before there's an amount.
    var onCurrency: (String) -> Void = { _ in }
    @State private var code = ""
    @State private var amount = ""
    @State private var choosing = false
    /// What this box last sent out itself.
    @State private var sent: String?
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var composed: String {
        guard let v = Double(amount), v > 0 else { return "" }
        return Money.precise(Currency.written(code, in: country), v)
    }

    var body: some View {
        // In the largest text the amount gets a line of its own: beside the currency it read "100.…".
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        line {
            Button { choosing = true } label: {
                HStack(spacing: 4) {
                    Text(Currency.symbol(code)).scaledFont(17, .semibold, cap: 1.35)
                    // Dirhams have no sign of their own here, and "AED AED" reads as a mistake.
                    if Currency.symbol(code) != code { Text(code).font(.system(.footnote, weight: .semibold)).opacity(0.7).lineLimit(1) }
                    Image(systemName: "chevron.down").scaledFont(10, .bold, cap: 1.35).opacity(0.6)
                }
                .foregroundStyle(Ember.ink)
                .padding(.horizontal, 12).frame(minHeight: 52)
                .quiet(Corner.shape(Corner.small))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Currency, \(Currency.name(code))")

            TextField(Currency.digits(code: code) == 0 ? "0" : "0.00", text: $amount)
                .accessibilityIdentifier("cost")
                .keyboardType(.decimalPad)
                .focused($focused)
                .typo(.section)
                .monospacedDigit()
                .padding(.horizontal, 16).frame(minHeight: 52)
                .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                .onChange(of: amount) { old, new in
                    let clean = Self.entered(new, after: old, decimals: Currency.digits(code: code))
                    if clean != new { amount = clean }
                }
        }
        .preference(key: NumberPadUp.self, value: focused)
        .onAppear(perform: load)
        .onChange(of: amount) { _, _ in push() }
        .onChange(of: code) { _, c in
            amount = Self.clean(amount, decimals: Currency.digits(code: c))   // yen has no cents
            push()
            onCurrency(Currency.written(c, in: country))
        }
        // Something else filled it in (a receipt): show that.
        // Not what this box sent a moment ago: typing may already be past it, and it would come back over the newer number.
        .onChange(of: text) { _, new in if new != composed, new != sent { load() } }
        .sheet(isPresented: $choosing) {
            CurrencyPicker(selected: Binding(get: { code }, set: { code = $0; Currency.prefer($0, for: country) }),
                           local: Currency.code(forCountry: country))
                .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
        }
    }

    private func load() {
        sent = nil
        let local = Currency.preferred(for: country) ?? Currency.code(forCountry: country) ?? Currency.home
        if let m = Money.parse(text) {
            code = Currency.code(forSymbol: m.symbol, country: country) ?? local
            amount = m.value == m.value.rounded() ? String(Int(m.value)) : String(format: "%.2f", m.value)
        } else {
            if code.isEmpty { code = local }
            if text.isEmpty { amount = "" }
        }
    }

    private func push() {
        let c = composed
        if c != text { sent = c; text = c }
    }

    /// The box after a change. Pasted, "1,412.00" is over a thousand, not 1.41. Two quick taps can arrive as one change
    /// too, and those stay as typed: "12" to "120." once became "120.00", and the "50" that followed landed behind it.
    static func entered(_ new: String, after old: String, decimals places: Int) -> String {
        let typed = clean(new, decimals: places)
        guard places > 0, new.count > old.count + 1, let v = Money.parse(new)?.value, abs(v - (Double(typed) ?? 0)) >= 1 else { return typed }
        return clean(String(format: "%.2f", v), decimals: places)
    }

    /// Digits and one decimal point, two places at most (none in yen). A comma counts as the point.
    static func clean(_ s: String, decimals places: Int = 2) -> String {
        var s = s.figures, out = "", dot = false, decimals = 0, figures = 0
        // "45.000" and "1,650" where there are no cents: those separate thousands.
        if places == 0, s.range(of: #"^\D*\d{1,3}(?:[.,]\d{3})+\D*$"#, options: .regularExpression) != nil { s.removeAll { $0 == "." || $0 == "," } }
        for ch in s.replacingOccurrences(of: ",", with: ".") {
            if ch.isNumber, ch.isASCII {
                // Room for billions (rupiah): cut at nine characters, 1,234,567.89 lost its last cent and 1,500,000,000 a zero.
                if dot { guard decimals < places else { continue }; decimals += 1 } else { guard figures < 10 else { continue }; figures += 1 }
                out.append(ch)
            } else if ch == ".", !dot {
                dot = true
                guard places > 0 else { continue }
                out.append(out.isEmpty ? "0." : ".")
            }
        }
        return out
    }
}

/// The spot's currency, your recent ones, then every currency, searchable.
struct CurrencyPicker: View {
    @Binding var selected: String
    let local: String?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var suggested: [String] {
        var out: [String] = []
        for c in [local].compactMap({ $0 }) + Currency.recent + [Currency.home] where !out.contains(c) { out.append(c) }
        return out
    }
    private var matches: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Currency.all }
        return Currency.all.filter { $0.lowercased().contains(q) || Currency.name($0).lowercased().contains(q) || Currency.symbol($0).lowercased() == q }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section("Suggested") { ForEach(suggested, id: \.self) { row($0, note: $0 == local ? String(localized: "Where you ate") : nil) } }
                }
                Section(query.isEmpty ? "All currencies" : "Results") {
                    if matches.isEmpty { Text("No matches.").font(Typo.secondary).foregroundStyle(Ember.ink2).listRowBackground(emberRow) }
                    ForEach(matches, id: \.self) { row($0) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pounds, yen, EUR")
            .navigationTitle("Paid in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }

    private func row(_ c: String, note: String? = nil) -> some View {
        Button {
            selected = c
            Currency.used(c)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(Currency.symbol(c)).scaledFont(17, .bold, design: .rounded, cap: 1.35).frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Currency.name(c)).foregroundStyle(Theme.ink)
                    Text(note.map { "\(c), \($0)" } ?? c).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
                Spacer()
                if c == selected { Image(systemName: "checkmark").foregroundStyle(Ember.link).fontWeight(.semibold) }
            }
        }
        .listRowBackground(emberRow)
    }
}
