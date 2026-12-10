import SwiftUI

// MARK: - Money: what you spend, per currency, from your own visits' "What did it cost?"

/// Exchange rates from GET /fx, kept for 12 hours on the phone. No rates (offline, a 503): per-currency only.
@MainActor
final class FXRates: ObservableObject {
    static let shared = FXRates()
    struct Table: Codable {
        let base: String
        let rates: [String: Double]
        let updatedAt: Date?
        let credit: String?
        let creditUrl: String?
    }
    @Published private(set) var table: Table?
    private var fetchedAt: Date?
    private static let key = "fx.table", atKey = "fx.at"

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let t = try? JSONDecoder.api.decode(Table.self, from: d) { table = t }
        fetchedAt = UserDefaults.standard.object(forKey: Self.atKey) as? Date
    }

    func load() async {
        guard API.token != nil, !AppConfig.demo else { return }
        if let fetchedAt, Date.now.timeIntervalSince(fetchedAt) < 12 * 3600, table != nil { return }
        guard let t: Table = try? await API.call("GET", "/fx"), !t.rates.isEmpty else { return }
        table = t; fetchedAt = .now
        UserDefaults.standard.set(try? JSONEncoder.api.encode(t), forKey: Self.key)
        UserDefaults.standard.set(Date.now, forKey: Self.atKey)
    }

    /// amount / rates[from] * rates[to]; nil when either rate is missing.
    func convert(_ v: Double, from: String, to: String) -> Double? {
        if from == to { return v }
        guard let r = table?.rates, let a = r[from], let b = r[to], a > 0 else { return nil }
        return v / a * b
    }
}

struct MoneyData {
    struct Spend: Identifiable { let visit: Visit; let value: Double; var id: String { visit.id } }
    /// One currency's spends, by ISO code ("S$", "SGD" and a "$" in Singapore are all SGD). "" is a cost with no currency.
    struct Pot: Identifiable {
        let code: String
        let spends: [Spend]
        var id: String { code }
        var symbol: String { code.isEmpty ? "" : Currency.symbol(code) }
    }
    let pots: [Pot]
    /// The currency totals are shown in.
    let home: String
    var costed: Int { pots.reduce(0) { $0 + $1.spends.count } }

    /// The currency a cost is in: its own symbol or code, else the place's country.
    static func code(_ symbol: String, _ country: String) -> String {
        if symbol.isEmpty { return Currency.code(forCountry: country) ?? "" }
        return Currency.code(forSymbol: symbol, country: country) ?? symbol
    }

    @MainActor static func make(_ store: Store) -> MoneyData {
        var groups: [String: [Spend]] = [:]
        for v in store.visits {
            guard let raw = v.answer("cost"), let m = Money.parse(raw), m.value > 0 else { continue }
            groups[code(m.symbol, v.place.country), default: []].append(Spend(visit: v, value: m.value))
        }
        let home = homeCurrency(groups)
        let fx = FXRates.shared
        func weight(_ p: Pot) -> Double {
            p.spends.reduce(0) { $0 + (fx.convert($1.value, from: p.code, to: home) ?? 0) }
        }
        let pots = groups.map { Pot(code: $0.key, spends: $0.value) }
            .sorted { a, b in
                let (wa, wb) = (weight(a), weight(b))
                if wa != wb { return wa > wb }
                return a.spends.count != b.spends.count ? a.spends.count > b.spends.count : a.code < b.code
            }
        return MoneyData(pots: pots, home: home)
    }

    /// Your pick in Money; else where most of your costed visits in the last 90 days were (at least 3), so a
    /// two-week trip doesn't flip it; else the phone's own currency.
    @MainActor static func homeCurrency(_ groups: [String: [Spend]]) -> String {
        if let picked = UserDefaults.standard.string(forKey: "money.home"), !picked.isEmpty { return picked }
        let since = Date.now.addingTimeInterval(-90 * 86400)
        var byCountry: [String: Int] = [:]
        for s in groups.values.joined() where s.visit.visitDate >= since && !s.visit.place.country.isEmpty {
            byCountry[s.visit.place.country.uppercased(), default: 0] += 1
        }
        if let top = byCountry.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), top.value >= 3,
           let c = Currency.code(forCountry: top.key) { return c }
        return Currency.home
    }

    /// Everything in the home currency, or nil without rates. Costs with no known rate are left out.
    @MainActor var converted: (spends: [Spend], approx: Bool)? {
        guard FXRates.shared.table != nil else { return nil }
        var out: [Spend] = [], approx = false
        for p in pots where !p.code.isEmpty {
            for s in p.spends {
                guard let v = FXRates.shared.convert(s.value, from: p.code, to: home) else { continue }
                if p.code != home { approx = true }
                out.append(Spend(visit: s.visit, value: v))
            }
        }
        return (out, approx)
    }
}

/// Passport's way in: shown once three visits have a cost.
struct MoneyEntryCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var fx = FXRates.shared
    var body: some View {
        let d = MoneyData.make(store)
        if d.costed >= 3, let first = d.pots.first {
            let cal = Calendar.current
            let year = cal.component(.year, from: .now)
            let inYear: (MoneyData.Spend) -> Bool = { cal.component(.year, from: $0.visit.visitDate) == year }
            let yearCodes = Set(d.pots.filter { $0.spends.contains(where: inYear) && !$0.code.isEmpty }.map(\.code))
            let all = d.converted
            let main = d.pots.first { $0.code == d.home } ?? first
            let total = all.map { $0.spends.filter(inYear).map(\.value).reduce(0, +) } ?? main.spends.filter(inYear).map(\.value).reduce(0, +)
            let sym = all != nil ? Currency.symbol(d.home) : main.symbol
            let approx = all != nil && yearCodes.contains { $0 != d.home }
            NavigationLink { MoneyView() } label: {
                Block(fill: Theme.card) {
                    HStack(alignment: .firstTextBaseline) {
                        Kicker(text: "Money")
                        Spacer()
                        Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).opacity(0.4)
                    }
                    Text((approx ? "≈ " : "") + Money.format(sym, total)).font(Typo.display(40))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(total <= 0 ? "Nothing costed this year yet."
                         : all != nil && yearCodes.count > 1 ? "spent in \(String(year)) across \(yearCodes.count) currencies."
                         : "on food and drink in \(String(year)). Worth every bite. Mostly.")
                        .scaledFont(15).opacity(0.7)
                }
            }
            .buttonStyle(.pressable)
            .task { await fx.load() }
        }
    }
}

struct MoneyView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var fx = FXRates.shared
    /// nil is All (when rates are in), otherwise a currency code.
    @State private var picked: String?
    @State private var choosingHome = false
    @State private var allCountries = false
    /// A month picked in By month (1-12): the whole page narrows to it. nil is the year.
    @State private var month: Int?
    @AppStorage("money.home") private var homePick = ""

    var body: some View {
        let d = MoneyData.make(store)
        let all = d.converted
        let showAll = all != nil && picked == nil
        let cur = picked.flatMap { p in d.pots.first { $0.code == p } } ?? (all == nil ? d.pots.first : nil)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button { choosingHome = true } label: {
                    HStack {
                        Text("Show totals in").font(Typo.body).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(Currency.symbol(d.home)) · \(d.home)").font(Typo.body).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 50)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                if d.pots.count > 1 || all != nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if all != nil {
                                Button { withAnimation(.snappy(duration: 0.5)) { picked = nil } } label: { TagChip(text: "All (\(Currency.symbol(d.home)))", selected: showAll) }
                                    .buttonStyle(.plain)
                            }
                            ForEach(d.pots) { c in
                                Button { withAnimation(.snappy(duration: 0.5)) { picked = c.code } } label: {
                                    TagChip(text: c.code.isEmpty ? "No currency" : c.code, selected: !showAll && c.code == cur?.code)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
                if showAll, let all {
                    page(MoneyData.Pot(code: d.home, spends: all.spends), approx: all.approx)
                    whereItWent(d)
                    if let t = fx.table, let credit = t.credit {
                        let line = credit + (t.updatedAt.map { ", updated \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? "")
                        if let s = t.creditUrl, let u = URL(string: s) {
                            Link(line, destination: u).font(Typo.caption).foregroundStyle(.secondary)
                        } else {
                            Text(line).font(Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if let cur { page(cur, approx: false) }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .background(Theme.ground)
        .navigationTitle("Money")
        .navigationBarTitleDisplayMode(.inline)
        .task { await fx.load() }
        .sheet(isPresented: $choosingHome) {
            CurrencyPicker(selected: Binding(get: { d.home }, set: { homePick = $0 }), local: nil)
                .presentationDetents([.medium, .large])
        }
    }

    /// Per country this year: the local total and, in another currency, about what it came to in yours.
    @ViewBuilder private func whereItWent(_ d: MoneyData) -> some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: .now)
        let rows: [(country: String, local: String, home: Double, needsHome: Bool)] = {
            var by: [String: [String: Double]] = [:]
            for p in d.pots where !p.code.isEmpty {
                for s in p.spends where cal.component(.year, from: s.visit.visitDate) == year
                    && (month == nil || cal.component(.month, from: s.visit.visitDate) == month) {
                    by[s.visit.place.country.uppercased(), default: [:]][p.code, default: 0] += s.value
                }
            }
            return by.map { country, perCode in
                let home = perCode.reduce(0.0) { $0 + (FXRates.shared.convert($1.value, from: $1.key, to: d.home) ?? 0) }
                let local = perCode.sorted { $0.value > $1.value }.map { Money.format(Currency.symbol($0.key), $0.value) }.joined(separator: " + ")
                return (country, local, home, perCode.keys.contains { $0 != d.home })
            }
            .sorted { $0.home > $1.home }
        }()
        if rows.count > 1 {
            Block(fill: Theme.card) {
                Kicker(text: "Where it went")
                VStack(spacing: 0) {
                    let shown = allCountries ? rows : Array(rows.prefix(5))
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, r in
                        if i > 0 { Divider().padding(.vertical, 8) }
                        HStack(spacing: 10) {
                            let flag = City.flag(r.country)
                            Text(flag.isEmpty ? "·" : flag).font(.title3)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Locale.current.localizedString(forRegionCode: r.country) ?? (r.country.isEmpty ? "Somewhere" : r.country))
                                    .font(Typo.headline).lineLimit(1)
                                Text(r.local).font(Typo.caption).opacity(0.6).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            Spacer(minLength: 8)
                            if r.needsHome {
                                Text("≈ " + Money.format(Currency.symbol(d.home), r.home)).font(Typo.headline).monospacedDigit()
                                    .lineLimit(1).fixedSize().contentTransition(.numericText(value: r.home))
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if rows.count > 5 {
                    Button(allCountries ? "Show fewer" : "Show all \(rows.count)") { withAnimation(.snappy) { allCountries.toggle() } }
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText).frame(minHeight: 44)
                }
            }
        }
    }

    @ViewBuilder private func page(_ c: MoneyData.Pot, approx: Bool) -> some View {
        let cal = Calendar.current
        let year = cal.component(.year, from: .now)
        let wholeYear = c.spends.filter { cal.component(.year, from: $0.visit.visitDate) == year }
        // The year, or just the month you tapped in By month.
        let thisYear = month.map { m in wholeYear.filter { cal.component(.month, from: $0.visit.visitDate) == m } } ?? wholeYear
        let total = thisYear.map(\.value).reduce(0, +)
        let pre = approx ? "≈ " : ""
        let scopeName = month.map { cal.monthSymbols[$0 - 1] } ?? String(year)

        Block(fill: Theme.primary, ink: .white) {
            Kicker(text: "Spent in \(scopeName)")
            Text(pre + Money.format(c.symbol, total)).font(Typo.display(48)).lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: total))
            Text("\(thisYear.count) costed \(thisYear.count == 1 ? "visit" : "visits"), \(pre)\(Money.format(c.symbol, thisYear.isEmpty ? 0 : total / Double(thisYear.count))) a go.")
                .scaledFont(15).opacity(0.85).contentTransition(.numericText(value: total))
        }
        .animation(.snappy(duration: 0.5), value: total)

        // Average a visit, by kind.
        Block(fill: Theme.card) {
            Kicker(text: "Average a visit")
            HStack(spacing: 8) {
                ForEach(Experience.allCases) { e in
                    let s = (month == nil ? c.spends : thisYear).filter { $0.visit.place.experience == e }
                    let avg = s.isEmpty ? 0 : s.map(\.value).reduce(0, +) / Double(s.count)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(Typo.caption).opacity(0.6)
                        // Counts up and down when you switch currency or tap a month, like the total.
                        Text(s.isEmpty ? "–" : Money.format(c.symbol, avg))
                            .font(Typo.display(22)).foregroundStyle(s.isEmpty ? Theme.ink.opacity(0.4) : e.color)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .contentTransition(.numericText(value: avg))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }

        // Spend by month, this year.
        let months = (1...12).map { m in wholeYear.filter { cal.component(.month, from: $0.visit.visitDate) == m }.map(\.value).reduce(0, +) }
        if months.contains(where: { $0 > 0 }) {
            let top = months.max() ?? 1
            let now = cal.component(.month, from: .now)
            Block(fill: Theme.card) {
                Kicker(text: "By month")
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<12, id: \.self) { i in
                        let picked = month == i + 1
                        let fill: Double = month != nil ? (picked ? 1 : 0.18) : (i + 1 == now ? 1 : i + 1 > now ? 0.1 : 0.45)
                        Button {
                            withAnimation(.snappy(duration: 0.4)) { month = picked || months[i] == 0 ? nil : i + 1 }
                        } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Theme.primary.opacity(fill))
                                    .frame(height: max(3, 90 * months[i] / max(top, 1)))
                                Text(cal.veryShortMonthSymbols[i]).font(.system(.caption2, weight: picked ? .bold : .medium))
                                    .opacity(picked ? 1 : 0.5)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(months[i] == 0 && !picked)
                        .accessibilityLabel("\(cal.monthSymbols[i]): \(Money.format(c.symbol, months[i]))")
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .frame(height: 110, alignment: .bottom)
                .sensoryFeedback(.selection, trigger: month)
                Group {
                    if let m = month {
                        Text("\(cal.monthSymbols[m - 1]): \(Money.format(c.symbol, months[m - 1])). Tap it again for the year.")
                    } else if let peak = months.indices.max(by: { months[$0] < months[$1] }), months[peak] > 0 {
                        Text("\(cal.monthSymbols[peak]) did the damage: \(Money.format(c.symbol, months[peak])). Tap a month to see it.")
                    }
                }
                .font(.subheadline).opacity(0.7).contentTransition(.opacity)
            }
        }

        // Per place: averaged, so three cheap coffees don't outrank one big dinner.
        let places = Dictionary(grouping: month == nil ? c.spends : thisYear, by: { Outlet.key($0.visit.place) }).map { _, s in
            (place: s[0].visit.place, avg: s.map(\.value).reduce(0, +) / Double(s.count), best: s.map(\.visit.rating.rawValue).max() ?? 0)
        }
        let priciest = places.sorted { $0.avg > $1.avg }.prefix(3)
        list("Priciest", Array(priciest), c.symbol, foot: nil)
        let value = places.filter { $0.best == Rating.obsessed.rawValue }.sorted { $0.avg < $1.avg }.prefix(3)
        if !value.isEmpty {
            list("Best value", Array(value), c.symbol, foot: "Obsessed, and the least it cost you.")
        }
    }

    private func list(_ title: String, _ rows: [(place: Place, avg: Double, best: Int)], _ sym: String, foot: String?) -> some View {
        Block(fill: Theme.card) {
            Kicker(text: title)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider().padding(.vertical, 8) }
                    // A plain link: the zoom source clipped this short row to a rounded card, cutting the
                    // first and last letters ("ampania", "S$12(").
                    NavigationLink(value: Route.place(r.place)) {
                        HStack(spacing: 12) {
                            Text(r.place.name).font(Typo.headline).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 8)
                            Text(Money.format(sym, r.avg)).font(Typo.headline).monospacedDigit().lineLimit(1).fixedSize()
                                .contentTransition(.numericText(value: r.avg))
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let foot { Text(foot).font(Typo.caption).opacity(0.6) }
        }
    }
}

// MARK: - Taste twin: the friend whose verdicts match yours most

struct TasteTwin: Decodable {
    struct Spot: Decodable { let name: String; let city: String? }
    struct Split: Decodable { let name: String; let city: String?; let mine: Int; let theirs: Int }
    struct Twin: Decodable {
        let friend: Friend
        let shared: Int
        let agreement: Int
        let bothLoved: [Spot]
        let splits: [Split]
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            friend = try c.decode(Friend.self, forKey: .friend)
            shared = (try? c.decode(Int.self, forKey: .shared)) ?? 0
            agreement = (try? c.decode(Int.self, forKey: .agreement)) ?? 0
            bothLoved = (try? c.decode([Spot].self, forKey: .bothLoved)) ?? []
            splits = (try? c.decode([Split].self, forKey: .splits)) ?? []
        }
        enum K: String, CodingKey { case friend, shared, agreement, bothLoved, splits }
    }
    let twin: Twin?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        twin = try? c.decodeIfPresent(Twin.self, forKey: .twin)
    }
    enum K: String, CodingKey { case twin }
}

@MainActor
final class TasteTwins: ObservableObject {
    static let shared = TasteTwins()
    @Published private(set) var twin: TasteTwin.Twin?
    private var loaded = Date.distantPast
    /// Quietly nothing when the server doesn't have it yet, you're offline, or no friend has three spots in common.
    func load(force: Bool = false) async {
        guard !AppConfig.demo, force || Date.now.timeIntervalSince(loaded) > 600 else { return }
        loaded = .now
        if let r: TasteTwin = try? await API.call("GET", "/me/taste-twin") { twin = r.twin.flatMap { $0.shared >= 3 ? $0 : nil } }
    }
}

struct TasteTwinCard: View {
    @EnvironmentObject var session: Session
    @ObservedObject private var twins = TasteTwins.shared
    var body: some View {
        Group {
            if let t = twins.twin {
                let first = t.friend.name.split(separator: " ").first.map(String.init) ?? t.friend.name
                ZoomLink(value: Route.friend(t.friend)) {
                    Block(fill: Theme.card) {
                        Kicker(text: "Your taste twin")
                        HStack(spacing: 14) {
                            Avatar(friend: t.friend, size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.friend.name).font(Typo.display(28)).lineLimit(1).minimumScaleFactor(0.7)
                                Text("You agree on \(t.agreement)% of the \(t.shared) spots you've both been to.")
                                    .scaledFont(15).opacity(0.7).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if !t.bothLoved.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("You both love").font(Typo.caption).opacity(0.6)
                                ForEach(Array(t.bothLoved.prefix(3).enumerated()), id: \.offset) { _, s in
                                    HStack(spacing: 8) {
                                        RatingMark(rating: .obsessed, size: 18)
                                        Text(s.name).font(Typo.headline).lineLimit(1)
                                        if let c = s.city, !c.isEmpty { Text(c).font(Typo.caption).opacity(0.6) }
                                    }
                                }
                            }
                        }
                        if let s = t.splits.max(by: { abs($0.mine - $0.theirs) < abs($1.mine - $1.theirs) }), s.mine != s.theirs,
                           let mine = Rating(rawValue: s.mine), let theirs = Rating(rawValue: s.theirs) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Where you part ways: \(s.name)").font(Typo.caption).opacity(0.6)
                                HStack(spacing: 6) {
                                    RatingMark(rating: mine, size: 18)
                                    Text("You: \(mine.word).").font(Typo.headline)
                                    RatingMark(rating: theirs, size: 18).padding(.leading, 6)
                                    Text("\(first): \(theirs.word).").font(Typo.headline)
                                }
                                .lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }
                }
                .buttonStyle(.pressable)
            }
        }
        .task(id: session.user?.id) { if session.user != nil { await twins.load() } }
    }
}
