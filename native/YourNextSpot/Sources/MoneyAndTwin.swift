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
        if d.costed >= 1, let first = d.pots.first {
            let cal = Calendar.current
            // January, before anything has a price: last year's, not a big zero.
            let years = Set(d.pots.flatMap(\.spends).map(\.visit.year)), now = Facts.thisYear
            let year = years.contains(now) ? now : years.filter { $0 < now }.max() ?? now
            let inYear: (MoneyData.Spend) -> Bool = { $0.visit.year == year }
            let yearCodes = Set(d.pots.filter { $0.spends.contains(where: inYear) && !$0.code.isEmpty }.map(\.code))
            let all = d.converted
            let main = d.pots.first { $0.code == d.home } ?? first
            let total = all.map { $0.spends.filter(inYear).map(\.value).reduce(0, +) } ?? main.spends.filter(inYear).map(\.value).reduce(0, +)
            let sym = all != nil ? Currency.symbol(d.home) : main.symbol
            let approx = all != nil && yearCodes.contains { $0 != d.home }
            let spends = (all?.spends ?? main.spends).filter(inYear)
            let months: [Double] = (1...12).map { m in spends.filter { $0.visit.month == m }.map(\.value).reduce(0, +) }
            let peak = months.indices.max { months[$0] < months[$1] } ?? 0
            let maxM = max(1, months.max() ?? 1)
            let each = spends.isEmpty ? 0 : total / Double(spends.count)
            VStack(alignment: .leading, spacing: 16) {
                EmberTitle(title: String(localized: "Money"))
                HStack(alignment: .center, spacing: 16) {
                    Text((approx ? "≈ " : "") + Money.format(sym, total)).typo(.hero).foregroundStyle(Ember.ember)
                        .lineLimit(1).minimumScaleFactor(0.4)
                    VStack(alignment: .leading, spacing: 4) {
                        if year != now { Text("in \(String(year))") } else { Text(total <= 0 ? "nothing yet" : all != nil && yearCodes.count > 1 ? "this year, \(yearCodes.count) currencies" : "this year") }
                        if each > 0, spends.count > 1 { Text("\(Money.format(sym, each)) a go") }
                    }
                    .scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize()
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(0..<12, id: \.self) { m in
                        VStack(spacing: 8) {
                            Capsule()
                                .fill(m == peak && months[m] > 0 ? Ember.yes : months[m] > 0 ? Ember.yes.opacity(0.4) : Ember.ink.opacity(0.12))
                                .frame(height: 6 + 84 * months[m] / maxM)
                            Text(cal.veryShortStandaloneMonthSymbols[m]).scaledFont(11, m == peak ? .semibold : .regular, cap: 1.3)
                                .foregroundStyle(m == peak ? Ember.mark : Ember.ink2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 110, alignment: .bottom)
                // One month is the whole year's number again.
                if months.filter({ $0 > 0 }).count > 1 {
                    Text("You spent the most in \(cal.standaloneMonthSymbols[peak]): \(Money.format(sym, months[peak])).")
                        .scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    Hairline()
                    NavigationLink(value: Route.money) { PlainRowLabel(title: String(localized: "See all your spending")) }
                        .buttonStyle(.row).accessibilityIdentifier("money.all")
                }
            }
            .task { await fx.load() }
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
    /// Sign-out: your twin is one of your friends, not the next person's.
    func reset() { twin = nil; loaded = .distantPast }
    /// Quietly nothing when the server doesn't have it yet, you're offline, or no friend has three spots in common.
    func load(force: Bool = false) async {
        guard !AppConfig.demo, force || Date.now.timeIntervalSince(loaded) > 600 else { return }
        loaded = .now
        let who = Store.shared.owner
        if let r: TasteTwin = try? await API.call("GET", "/me/taste-twin"), Store.shared.owner == who { twin = r.twin.flatMap { $0.shared >= 3 ? $0 : nil } }
    }
}

struct TasteTwinCard: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    private func twinSpot(_ label: String, _ name: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
            HStack(spacing: 12) {
                if let p = store.visits.first(where: { $0.place.name == name })?.place {
                    PlaceThumb(place: p, size: CGSize(width: 100, height: 100), corner: 12).frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                    Text(line).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2).lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ObservedObject private var twins = TasteTwins.shared
    var body: some View {
        // Nothing at all without a twin, so it leaves no gap: Passport asks for the twin, not this.
        Group {
            if let t = twins.twin {
                let first = FirstName.of(t.friend.name)
                VStack(alignment: .leading, spacing: 16) {
                    EmberTitle(title: String(localized: "Taste twin"))
                    ZoomLink(value: Route.friend(t.friend)) {
                        HStack(alignment: .center, spacing: 16) {
                            HStack(spacing: -16) {
                                MyFace(size: 52).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 3))
                                Avatar(friend: t.friend, size: 52).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 3))
                            }
                            Text("\(t.agreement)%").typo(.poster).foregroundStyle(Ember.ember)
                                .lineLimit(1).minimumScaleFactor(0.5)
                        }
                    }
                    .buttonStyle(.pressable)
                    Text("You and \(first) agree on \(t.agreement)% of the \(t.shared) spots you've both been to.")
                        .scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 16) {
                        if let s = t.bothLoved.first {
                            twinSpot(String(localized: "You both love"), s.name, String(localized: "Obsessed, both"))
                        }
                        if let s = t.splits.max(by: { abs($0.mine - $0.theirs) < abs($1.mine - $1.theirs) }), s.mine != s.theirs,
                           let mine = Rating(rawValue: s.mine), let theirs = Rating(rawValue: s.theirs) {
                            twinSpot(String(localized: "Where you part ways"), s.name, String(localized: "You: \(mine.short). \(first): \(theirs.short)."))
                        }
                    }
                }
            }
        }
    }
}
