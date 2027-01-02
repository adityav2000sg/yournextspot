import SwiftUI

// MARK: - Money: what you spent in a week, a month, a year or dates of your own
// -demo -costs -tab passport, then See all under Money. Which days a period holds and how it's split: Periods.swift.

/// A period and its days, in words.
enum PeriodWords {
    static func date(_ d: TripDay) -> Date { d.at(12, .current) }
    private static func style(_ f: Date.FormatStyle) -> Date.FormatStyle { var f = f; f.calendar = Facts.calendar; return f }
    /// "4 Nov", or "4 – 11 Nov" in the phone's language.
    static func range(_ p: Period) -> String {
        if p.first == p.last { return date(p.first).formatted(style(.dateTime.day().month(.abbreviated))) }
        var f = Date.IntervalFormatStyle().day().month(.abbreviated)
        f.calendar = Facts.calendar
        return (date(p.first)..<date(p.last)).formatted(f)
    }
    static func month(_ d: TripDay) -> String { Facts.calendar.standaloneMonthSymbols[d.m - 1] }
    static func day(_ d: TripDay) -> String { date(d).formatted(style(.dateTime.weekday(.wide).day().month(.wide))) }
    static func weekday(_ d: TripDay) -> String { Facts.calendar.standaloneWeekdaySymbols[d.weekday - 1] }

    static func title(_ p: Period, today: TripDay) -> String {
        switch p.by {
        case .week: p.holds(today) ? String(localized: "This week") : p == Period.week(today).stepped(-1) ? String(localized: "Last week") : range(p)
        case .month: month(p.first)
        case .year: String(p.first.y)
        case .dates: range(p)
        }
    }
    static func line(_ p: Period, today: TripDay) -> String {
        switch p.by {
        case .week: p.holds(today) || p == Period.week(today).stepped(-1) ? range(p) : String(p.last.y)
        case .month: p.holds(today) ? String(localized: "This month") : String(p.first.y)
        case .year: p.holds(today) ? String(localized: "So far") : String(localized: "The whole year")
        case .dates: String(localized: "\(p.count) days")
        }
    }
    /// Under a bar.
    static func short(_ part: Period.Part, in p: Period) -> String {
        let a = part.days.first, b = part.days.last
        switch part.size {
        case .day: return p.count <= 7 ? Facts.calendar.shortStandaloneWeekdaySymbols[a.weekday - 1] : "\(a.d)"
        case .week: return p.count > 31 ? "\(a.d)" : a == b ? "\(a.d)" : "\(a.d)–\(b.d)"
        case .month: return Facts.calendar.veryShortStandaloneMonthSymbols[a.m - 1]
        }
    }
    /// The same bar said in full.
    static func full(_ part: Period.Part, in p: Period) -> String {
        switch part.size {
        case .day: p.count <= 7 ? weekday(part.days.first) : range(part.days)
        case .week: range(part.days)
        case .month: part.days.by == .month ? month(part.days.first) : range(part.days)
        }
    }
}

struct MoneyView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var fx = FXRates.shared
    /// nil is All (when rates are in), otherwise a currency code.
    @State private var currency: String?
    @State private var choosingHome = false
    @State private var choosingDates = false
    @State private var allCountries = false
    @State private var period: Period?
    /// A bar you tapped: the list under it narrows to those days.
    @State private var bar: String?
    @AppStorage("money.home") private var homePick = ""
    /// The one you used last, so it opens the way you left it. Your own dates start again as a month.
    @AppStorage("money.by") private var lastBy = Period.By.month.rawValue

    var body: some View {
        let d = MoneyData.make(store)
        let all = d.converted
        let showAll = all != nil && currency == nil
        let cur = currency.flatMap { p in d.pots.first { $0.code == p } } ?? (all == nil ? d.pots.first : nil)
        let pot = showAll ? all.map { MoneyData.Pot(code: d.home, spends: $0.spends) } : cur
        let today = Facts.today
        let p = period ?? Self.start(lastBy, today, pot?.spends.map(\.visit.ownDay) ?? [])
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pills(p, today)
                stepper(p, today, first: pot?.spends.map(\.visit.ownDay).min())
                if let pot {
                    let mine = pot.spends.filter { p.holds($0.visit.ownDay) }
                    let approx = showAll && d.pots.contains { c in c.code != d.home && !c.code.isEmpty && c.spends.contains { p.holds($0.visit.ownDay) } }
                    total(pot, mine, p, today, approx: approx)
                    if mine.isEmpty { nothing(pot, p) } else {
                        went(pot, mine, p)
                        if mine.count > 1 { kinds(pot, mine) }   // the average of one bill is that bill
                        if showAll { countries(d, p) }
                        value(pot, mine)
                    }
                    if showAll { credit }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Money")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar { ToolbarItem(placement: .topBarTrailing) { currencies(d, rates: all != nil, showAll: showAll, cur: cur) } }
        .task { await fx.load() }
        .sheet(isPresented: $choosingHome) {
            CurrencyPicker(selected: Binding(get: { d.home }, set: { homePick = $0 }), local: nil)
                .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
        }
        .sheet(isPresented: $choosingDates) {
            DatesSheet(today: today, now: p, trips: trips(d), everything: d.pots.flatMap(\.spends).map(\.visit.ownDay).min().map { .dates(min($0, today), today) }) { show($0) }
        }
    }

    /// This month (or week, or year) once it has a bill in it. On the first days of one it opens on the last that had any:
    /// a page that opens on nothing looks broken. The arrow goes on to now.
    private static func start(_ by: String, _ today: TripDay, _ days: [TripDay]) -> Period {
        var by = Period.By(rawValue: by) ?? .month
        if by == .dates { by = .month }
        let now = Period.of(by, today)
        guard !days.contains(where: now.holds), let last = days.filter({ $0 <= today }).max() else { return now }
        return .of(by, last)
    }
    private func show(_ p: Period) {
        withAnimation(Weight.settle) { period = p; bar = nil }
        if p.by != .dates { lastBy = p.by.rawValue }
    }

    // MARK: Which currency

    private func currencies(_ d: MoneyData, rates: Bool, showAll: Bool, cur: MoneyData.Pot?) -> some View {
        Menu {
            MenuItems {
                if d.pots.count > 1 {
                    Picker("Currency", selection: Binding(get: { showAll ? "all" : cur?.code ?? "" }, set: { c in withAnimation(Weight.settle) { currency = c == "all" ? nil : c; bar = nil } })) {
                        if rates { Text("All (\(Currency.symbol(d.home)))").tag("all") }
                        ForEach(d.pots) { c in Text(c.code.isEmpty ? String(localized: "No currency") : c.code).tag(c.code) }
                    }
                    .pickerStyle(.inline)
                }
                Button("Show totals in", systemImage: "arrow.left.arrow.right") { choosingHome = true }
            }
        } label: {
            HStack(spacing: 4) {
                Text(showAll ? Currency.symbol(d.home) : cur.map { $0.code.isEmpty ? "–" : $0.symbol } ?? Currency.symbol(d.home)).font(.system(.body, weight: .medium))
                Image(systemName: "chevron.down").scaledFont(11, .bold, cap: 1.35)
            }
            .foregroundStyle(Ember.link).frame(minHeight: 44)
        }
        .accessibilityLabel("Currency")
        .accessibilityValue(showAll ? d.home : cur?.code ?? "")
    }

    // MARK: Which days

    /// Four in one row, the same width. Where the words are longer they run on sideways, and none is cut.
    private func pills(_ p: Period, _ today: TripDay) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { ForEach(Period.By.allCases, id: \.self) { pill($0, p, today, wide: true) } }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(Period.By.allCases, id: \.self) { pill($0, p, today, wide: false) } }
            }
            .scrollClipDisabled()
        }
    }
    private func pill(_ by: Period.By, _ p: Period, _ today: TripDay, wide: Bool) -> some View {
        let on = p.by == by
        return Button {
            if by == .dates { choosingDates = true } else if !on {
                // From a month to its last week, or a week to its month: you stay where you were looking.
                show(.of(by, min(p.last, today)))
            }
        } label: {
            Text(name(by)).font(.system(.subheadline, weight: .semibold)).lineLimit(1).fixedSize()
                .padding(.horizontal, wide ? 8 : 16)
                .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .foregroundStyle(on ? Ember.selectedText : Ember.ink)
                .background(on ? Ember.selectedFill : Ember.wash, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("money.\(by.rawValue)")
        .sensoryFeedback(.selection, trigger: on) { _, new in new }
    }
    private func name(_ by: Period.By) -> String {
        switch by {
        case .week: String(localized: "period.week", defaultValue: "Week", comment: "A filter: show one week.")
        case .month: String(localized: "period.month", defaultValue: "Month", comment: "A filter: show one month.")
        case .year: String(localized: "period.year", defaultValue: "Year", comment: "A filter: show one year.")
        case .dates: String(localized: "period.dates", defaultValue: "Dates", comment: "A filter: pick the first and last day yourself.")
        }
    }

    private func stepper(_ p: Period, _ today: TripDay, first: TripDay?) -> some View {
        HStack(spacing: 8) {
            if p.by != .dates { arrow("chevron.left", String(localized: "Earlier"), off: first.map { $0 >= p.first } ?? true) { show(p.stepped(-1)) } }
            let named = VStack(spacing: 4) {
                Text(PeriodWords.title(p, today: today)).typo(.group).foregroundStyle(Ember.ink)
                Text(PeriodWords.line(p, today: today)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityIdentifier("money.period")
            if p.by == .dates { Button { choosingDates = true } label: { named }.buttonStyle(.plain).accessibilityHint("Pick your dates") } else { named }
            if p.by != .dates { arrow("chevron.right", String(localized: "Later"), off: p.last >= today) { show(p.stepped(1)) } }
        }
    }
    private func arrow(_ icon: String, _ label: String, off: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(off).opacity(off ? 0.25 : 1).accessibilityLabel(label)
    }

    // MARK: The total and its bars

    private func total(_ pot: MoneyData.Pot, _ mine: [MoneyData.Spend], _ p: Period, _ today: TripDay, approx: Bool) -> some View {
        let sum = mine.map(\.value).reduce(0, +), pre = approx ? "≈ " : ""
        let parts = p.parts.map { part in (part: part, value: mine.filter { part.days.holds($0.visit.ownDay) }.map(\.value).reduce(0, +)) }
        let top = parts.map(\.value).max() ?? 0
        let peak = parts.first { $0.value == top }?.part.id
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(pre + (mine.count == 1 ? Money.paid(pot.symbol, sum) : Money.format(pot.symbol, sum))).typo(.hero).foregroundStyle(Ember.ember)
                    .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText(value: sum))
                VStack(alignment: .leading, spacing: 4) {
                    if mine.isEmpty { Text("No bills logged for these days.") } else {
                        if mine.count == 1 { Text("One visit with a price.") } else { Text("\(mine.count) visits with a price, \(pre + Money.format(pot.symbol, sum / Double(mine.count))) a go.") }
                        if let c = compared(pot, sum, p, today) { Text(c) }
                    }
                }
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            if top > 0, parts.count > 1 {
                HStack(alignment: .bottom, spacing: parts.count > 10 ? 4 : 8) {
                    ForEach(parts, id: \.part.id) { x in
                        barButton(x.part, x.value, top, on: x.part.id == (bar ?? peak), pot, p)
                    }
                }
                .sensoryFeedback(.selection, trigger: bar)
                // With one bar, the dearest one only says the total again.
                if bar != nil || parts.filter({ $0.value > 0 }).count > 1 {
                    Text(under(parts, peak, pot, p)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).contentTransition(.opacity)
                        .fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
            }
        }
        .padding(Theme.cardPad).frame(maxWidth: .infinity, alignment: .leading)
        .plate(Corner.shape(Corner.card))
        .animation(Weight.settle, value: sum)
    }

    private func barButton(_ part: Period.Part, _ v: Double, _ top: Double, on: Bool, _ pot: MoneyData.Pot, _ p: Period) -> some View {
        Button {
            // A whole month in a year opens that month. Anything smaller narrows the list below, and again puts it back.
            guard v > 0 else { return }
            if part.days.by == .month { show(part.days) } else { withAnimation(Weight.settle) { bar = bar == part.id ? nil : part.id } }
        } label: {
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(v == 0 ? Ember.line : on ? Ember.yes : Ember.yes.opacity(0.4))
                    .frame(height: v == 0 ? 4 : max(8, 96 * v / top))
                Text(PeriodWords.short(part, in: p)).scaledFont(13, on && v > 0 ? .semibold : .regular, cap: 1.2)
                    .foregroundStyle(on && v > 0 ? Ember.ink : Ember.ink2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .bottom).contentShape(Rectangle())
        }
        .buttonStyle(.pressable).allowsHitTesting(v > 0)   // not disabled, which fades the empty days' names
        .accessibilityLabel(Text(verbatim: "\(PeriodWords.full(part, in: p)): \(Money.format(pot.symbol, v))"))
        .accessibilityAddTraits(bar == part.id ? .isSelected : [])
    }

    private func under(_ parts: [(part: Period.Part, value: Double)], _ peak: String?, _ pot: MoneyData.Pot, _ p: Period) -> String {
        guard let x = parts.first(where: { $0.part.id == (bar ?? peak) }) else { return "" }
        let name = PeriodWords.full(x.part, in: p), much = Money.format(pot.symbol, x.value)
        if bar != nil { return "\(name): \(much)" }
        if x.part.days.by == .month { return String(localized: "You spent the most in \(name): \(much).") }
        return String(localized: "money.peak", defaultValue: "Most spent: \(name), \(much).", comment: "The dearest day or week: “Most spent: Tuesday, S$88.”")
    }

    /// Against the one before it, over the same number of days while this one is still running.
    private func compared(_ pot: MoneyData.Pot, _ sum: Double, _ p: Period, _ today: TripDay) -> String? {
        guard let old = p.before(today: today) else { return nil }
        let was = pot.spends.filter { old.days.holds($0.visit.ownDay) }.map(\.value).reduce(0, +)
        guard was > 0 else { return nil }
        let when: String = switch p.by {
        case .week: old.running ? String(localized: "this point last week") : String(localized: "the week before")
        case .month: old.running ? String(localized: "this point in \(PeriodWords.month(old.days.first))") : PeriodWords.month(old.days.first)
        default: old.running ? String(localized: "this point in \(String(old.days.first.y))") : String(old.days.first.y)
        }
        let gap = Money.format(pot.symbol, abs(sum - was))
        // Said to be the same when it would read as nothing.
        if gap == Money.format(pot.symbol, 0) { return String(localized: "The same as \(when).") }
        return sum > was ? String(localized: "\(gap) more than \(when).") : String(localized: "\(gap) less than \(when).")
    }

    private func nothing(_ pot: MoneyData.Pot, _ p: Period) -> some View {
        Group {
            if let last = pot.spends.map(\.visit.ownDay).filter({ $0 < p.first }).max() ?? pot.spends.map(\.visit.ownDay).filter({ $0 <= Facts.today }).max() {
                let to = Period.of(p.by == .dates ? .month : p.by, last)
                Button("See \(PeriodWords.title(to, today: Facts.today))") { show(to) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    // MARK: Under it

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { EmberTitle(title: title); content() }.padding(.top, 16)
    }

    /// A handful: each visit. More than that: the spots that took the most.
    @ViewBuilder private func went(_ pot: MoneyData.Pot, _ mine: [MoneyData.Spend], _ p: Period) -> some View {
        let part = bar.flatMap { b in p.parts.first { $0.id == b } }
        let here = part.map { x in mine.filter { x.days.holds($0.visit.ownDay) } } ?? mine
        if here.count <= 8 {
            let rows = here.sorted { Facts.newer($0.visit, $1.visit) }
            section(part.map { PeriodWords.full($0, in: p) } ?? String(localized: "Every visit")) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, s in
                        row(s.visit.place, PeriodWords.day(s.visit.ownDay), Money.paid(pot.symbol, s.value), to: .visit(s.visit.id)).lineBelow(i < rows.count - 1)
                    }
                }
            }
        } else {
            let spots = Array(Self.perSpot(here).sorted { $0.sum != $1.sum ? $0.sum > $1.sum : $0.name < $1.name }.prefix(5))
            section(part.map { PeriodWords.full($0, in: p) } ?? String(localized: "Where it went")) {
                VStack(spacing: 0) {
                    ForEach(Array(spots.enumerated()), id: \.element.id) { i, s in
                        row(s.place, String(localized: "\(s.n) visits"), Money.format(pot.symbol, s.sum)).lineBelow(i < spots.count - 1)
                    }
                }
            }
        }
    }

    /// One spot's visits added up. A brand's outlets are one spot, as everywhere in Chili.
    private struct Spot: Identifiable {
        let place: Place, n: Int, sum: Double
        var id: String { place.id }
        var each: Double { sum / Double(n) }
        /// For ties: always the same order.
        var name: String { place.name + place.id }
    }
    private static func perSpot(_ spends: [MoneyData.Spend]) -> [Spot] {
        var by: [String: Spot] = [:]
        for s in spends {
            let key = Outlet.key(s.visit.place), was = by[key]
            by[key] = Spot(place: was?.place ?? s.visit.place, n: (was?.n ?? 0) + 1, sum: (was?.sum ?? 0) + s.value)
        }
        return Array(by.values)
    }

    /// Opens the place, or the one visit it's about.
    private func row(_ place: Place, _ line: String?, _ much: String, to: Route? = nil) -> some View {
        NavigationLink(value: to ?? .place(place)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name).font(.system(.body)).foregroundStyle(Ember.ink)
                    if let line { Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(much).font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink).lineLimit(1).fixedSize()
                EmberChevron()
            }
            .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    private func kinds(_ pot: MoneyData.Pot, _ mine: [MoneyData.Spend]) -> some View {
        section(String(localized: "Average a visit")) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(Experience.allCases) { e in
                    let s = mine.filter { $0.visit.place.experience == e }
                    let avg = s.isEmpty ? 0 : s.map(\.value).reduce(0, +) / Double(s.count)
                    VStack(spacing: 4) {
                        Text(s.isEmpty ? "–" : Money.format(pot.symbol, avg)).typo(.section).foregroundStyle(s.isEmpty ? Ember.ink2 : Ember.ink)
                            .lineLimit(1).minimumScaleFactor(0.55).contentTransition(.numericText(value: avg))
                        Text(e.name).font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 12)
        }
    }

    /// Per country: the local total and, in another currency, about what it came to in yours.
    @ViewBuilder private func countries(_ d: MoneyData, _ p: Period) -> some View {
        let rows: [(country: String, local: String, home: Double, needsHome: Bool)] = {
            var by: [String: [String: Double]] = [:]
            for pot in d.pots where !pot.code.isEmpty {
                for s in pot.spends where p.holds(s.visit.ownDay) { by[s.visit.place.country.uppercased(), default: [:]][pot.code, default: 0] += s.value }
            }
            let all: [(country: String, local: String, home: Double, needsHome: Bool)] = by.map { country, perCode in
                let home = perCode.reduce(0.0) { $0 + (fx.convert($1.value, from: $1.key, to: d.home) ?? 0) }
                let local = perCode.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { Money.format(Currency.symbol($0.key), $0.value) }.joined(separator: " + ")
                return (country: country, local: local, home: home, needsHome: perCode.keys.contains { $0 != d.home })
            }
            return all.sorted { $0.home != $1.home ? $0.home > $1.home : $0.country < $1.country }
        }()
        if rows.count > 1 {
            let shown = allCountries ? rows : Array(rows.prefix(5))
            section(String(localized: "By country")) {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.country) { i, r in
                        HStack(spacing: 12) {
                            let flag = City.flag(r.country)
                            Text(flag.isEmpty ? "·" : flag).font(.body).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(Locale.current.localizedString(forRegionCode: r.country) ?? (r.country.isEmpty ? String(localized: "Somewhere") : r.country))
                                    .font(.system(.body)).foregroundStyle(Ember.ink)
                                if r.needsHome { Text(r.local).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                            }
                            .fixedSize(horizontal: false, vertical: true).words()
                            Spacer(minLength: 8)
                            Text((r.needsHome ? "≈ " : "") + Money.format(Currency.symbol(d.home), r.home)).font(.system(.body, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(Ember.ink).lineLimit(1).fixedSize()
                        }
                        .padding(.vertical, 12).frame(minHeight: 60).lineBelow(i < shown.count - 1)
                        .accessibilityElement(children: .combine)
                    }
                }
                if rows.count > 5 {
                    TextLink(title: allCountries ? String(localized: "Show fewer") : String(localized: "Show all \(rows.count)"), chevron: false) { withAnimation(Weight.settle) { allCountries.toggle() } }
                        .frame(minHeight: 44)
                }
            }
        }
    }

    /// Averaged, so three cheap coffees don't count against one big dinner.
    @ViewBuilder private func value(_ pot: MoneyData.Pot, _ mine: [MoneyData.Spend]) -> some View {
        let loved = Self.perSpot(mine).filter { store.verdictOrNever($0.place) == .obsessed }
        let best = Array(loved.sorted { $0.each != $1.each ? $0.each < $1.each : $0.name < $1.name }.prefix(3))
        // One spot isn't a comparison.
        if best.count > 1 {
            section(String(localized: "Best value")) {
                Text("The cheapest place you rated Obsessed.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(best.enumerated()), id: \.element.id) { i, r in
                        row(r.place, nil, Money.format(pot.symbol, r.each)).lineBelow(i < best.count - 1)
                    }
                }
            }
        }
    }

    @ViewBuilder private var credit: some View {
        if let t = fx.table, let credit = t.credit {
            let line = t.updatedAt.map { String(localized: "\(credit), updated \($0.formatted(.dateTime.day().month(.abbreviated)))") } ?? credit
            Group {
                if let s = t.creditUrl, let u = URL(string: s) { Link(line, destination: u) } else { Text(line) }
            }
            .font(.system(.footnote)).foregroundStyle(Ember.ink2).padding(.top, 16)
        }
    }

    /// Trips Chili made for you that have something with a price in them, latest first.
    private func trips(_ d: MoneyData) -> [(name: String, dates: Period)] {
        #if APPCLIP
        return []
        #else
        let today = Facts.today, days = d.pots.flatMap(\.spends).map(\.visit.ownDay)
        var out: [(name: String, dates: Period)] = []
        for t in BuiltTrips.shared.all.sorted(by: { $0.first > $1.first }) where t.cancelled == nil && t.first <= today {
            let dates = Period.dates(t.first, min(t.last, today))
            if days.contains(where: { dates.holds($0) }) { out.append((name: t.title, dates: dates)) }
        }
        return Array(out.prefix(3))
        #endif
    }
}

// MARK: - Dates of your own

/// The first day and the last, on one month at a time, with the ones you'd reach for on top.
struct DatesSheet: View {
    let today: TripDay
    let trips: [(name: String, dates: Period)]
    let everything: Period?
    let done: (Period) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tall: CGFloat = 480
    @State private var month: Period
    @State private var from: TripDay
    /// Nil after the first tap, until the second.
    @State private var to: TripDay?

    init(today: TripDay, now: Period, trips: [(name: String, dates: Period)], everything: Period?, done: @escaping (Period) -> Void) {
        self.today = today; self.trips = trips; self.everything = everything; self.done = done
        let last = min(now.last, today)
        _from = State(initialValue: now.first); _to = State(initialValue: last)
        _month = State(initialValue: .month(last))
    }

    private var quick: [(name: String, dates: Period)] {
        trips + [(String(localized: "Last 7 days"), .dates(today.adding(-6), today)), (String(localized: "Last 30 days"), .dates(today.adding(-29), today)),
                 (String(localized: "Last 90 days"), .dates(today.adding(-89), today))] + (everything.map { [(String(localized: "Everything"), $0)] } ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(quick.enumerated()), id: \.offset) { _, q in
                                Button { done(q.dates); dismiss() } label: { Chip(text: q.name, inset: 16) }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Theme.margin)
                    }
                    .padding(.horizontal, -Theme.margin)
                    HStack(spacing: 8) {
                        arrow("chevron.left", String(localized: "Earlier"), off: everything.map { month.first <= $0.first } ?? false, -1)
                        Text(PeriodWords.date(month.first).formatted(.dateTime.month(.wide).year())).typo(.group).foregroundStyle(Ember.ink)
                            .multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                        arrow("chevron.right", String(localized: "Later"), off: month.last >= today, 1)
                    }
                    grid
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { tall = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.ground)
            .navigationTitle("Pick your dates")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    let p = Period.dates(from, to ?? from)
                    EmberButton(title: String(localized: "See \(PeriodWords.range(p))")) { done(p); dismiss() }
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                }
                .bottomGround()
            }
        }
        .asTallAs(tall)
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.selection, trigger: from)
        .sensoryFeedback(.selection, trigger: to)
    }

    private func arrow(_ icon: String, _ label: String, off: Bool, _ n: Int) -> some View {
        Button { withAnimation(Weight.fade) { month = month.stepped(n) } } label: {
            Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(off).opacity(off ? 0.25 : 1).accessibilityLabel(label)
    }

    private var grid: some View {
        let lead = (month.first.weekday + 5) % 7
        let cells: [TripDay?] = Array(repeating: nil, count: lead) + (0..<month.count).map { month.first.adding($0) }
        let names = Facts.calendar.shortStandaloneWeekdaySymbols
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
            ForEach(0..<7, id: \.self) { i in
                Text(names[(i + 1) % 7]).scaledFont(13, cap: 1.2).foregroundStyle(Ember.ink2).fixedSize().accessibilityHidden(true)
            }
            // Always six weeks tall, so the button under it never jumps.
            ForEach(0..<42, id: \.self) { i in
                if i < cells.count, let d = cells[i] { cell(d) } else { Color.clear.frame(height: 44).accessibilityHidden(true) }
            }
        }
    }

    private func cell(_ d: TripDay) -> some View {
        let last = to ?? from, end = d == from || d == last, inside = d >= from && d <= last
        return Button { tap(d) } label: {
            Text("\(d.d)").scaledFont(17, end ? .semibold : .regular, cap: 1.3).monospacedDigit()
                .foregroundStyle(end ? Ember.cream : d > today ? Ember.ink2.opacity(0.5) : Ember.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if inside {
                        ZStack {
                            // The band runs from the middle of the first day to the middle of the last.
                            HStack(spacing: 0) {
                                Ember.yes.opacity(d == from ? 0 : 0.16)
                                Ember.yes.opacity(d == last ? 0 : 0.16)
                            }
                            if end { Circle().fill(Ember.yes).frame(width: 44, height: 44) }
                        }
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(d > today)
        .accessibilityLabel(PeriodWords.day(d))
        .accessibilityAddTraits(inside ? .isSelected : [])
    }

    private func tap(_ d: TripDay) {
        withAnimation(Weight.fade) {
            if to == nil, d >= from { to = d } else { from = d; to = nil }
        }
    }
}
