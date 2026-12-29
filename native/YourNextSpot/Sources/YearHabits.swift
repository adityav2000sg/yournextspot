#if !APPCLIP
import SwiftUI

// MARK: - Your habits, year on year (Chili Pro): spend, areas, cuisines and favourites, by year and month

/// One stretch of time, counted: a year (or a month of it).
struct HabitSpan {
    struct Count: Identifiable { let name: String; let n: Int; var id: String { name } }
    struct Favourite: Identifiable { let place: Place; let visits: Int; let rating: Rating; var id: String { place.id } }
    var visits = 0
    var newSpots = 0
    var spend = 0.0
    var areas: [Count] = []
    var cuisines: [Count] = []
    var favourites: [Favourite] = []

    func count(_ name: String, in list: KeyPath<HabitSpan, [Count]>) -> Int { self[keyPath: list].first { $0.name == name }?.n ?? 0 }
}

/// A year next to the one before it. This year is held against last year up to the same day, so it's a fair race.
struct HabitCompare {
    let year: Int
    let now: HabitSpan
    let before: HabitSpan
    /// Visits in each month of both years, January first.
    let months: [(now: Int, before: Int)]
    /// The symbol costs are in; nil when nothing has a cost.
    let symbol: String?
    /// Some costs were changed from another currency.
    let approx: Bool

    static func years(_ visits: [Visit]) -> [Int] {
        Array(Set(visits.map { Calendar.current.component(.year, from: $0.visitDate) })).sorted(by: >)
    }

    @MainActor static func make(_ store: Store, year: Int, month: Int?) -> HabitCompare {
        let cal = Calendar.current
        let money = MoneyData.make(store)
        let all = money.converted
        let main = money.pots.first { $0.code == money.home } ?? money.pots.first
        let spends = all?.spends ?? main?.spends ?? []
        var cost: [String: Double] = [:]
        for s in spends { cost[s.visit.id, default: 0] += s.value }
        let firsts = Set(store.firstVisits.map(\.id))

        func start(_ y: Int) -> Date { cal.date(from: DateComponents(year: y)) ?? .distantPast }
        // This year so far: last year stops at the same day.
        let running = year == cal.component(.year, from: .now)
        let cut = running ? cal.date(byAdding: .year, value: -1, to: .now) ?? start(year) : start(year)
        let mine = store.visits.filter { $0.visitDate >= start(year) && $0.visitDate < start(year + 1) }
        let theirs = store.visits.filter { $0.visitDate >= start(year - 1) && $0.visitDate < min(cut, start(year)) }
        func inMonth(_ v: Visit) -> Bool { month == nil || cal.component(.month, from: v.visitDate) == month }

        func span(_ vs: [Visit]) -> HabitSpan {
            func tally(_ names: [String]) -> [HabitSpan.Count] {
                Dictionary(grouping: names.filter { !$0.isEmpty }, by: { $0 }).map { .init(name: $0.key, n: $0.value.count) }
                    .sorted { $0.n != $1.n ? $0.n > $1.n : $0.name < $1.name }
            }
            var s = HabitSpan()
            s.visits = vs.count
            s.newSpots = vs.filter { firsts.contains($0.id) }.count
            s.spend = vs.reduce(0) { $0 + (cost[$1.id] ?? 0) }
            s.areas = tally(vs.map(\.place.area))
            s.cuisines = tally(vs.compactMap { ($0.place.realCuisine ?? PlaceInfoStore.shared.cached($0.place)?.cuisineName).map(loc) })
            // Loved first, then how often: the rating that counts is the best you gave it in that time.
            s.favourites = Dictionary(grouping: vs, by: { Outlet.key($0.place) }).values.compactMap { g in
                guard let best = g.max(by: { $0.rating.rawValue < $1.rating.rawValue }), best.rating.rawValue >= Rating.goBack.rawValue else { return nil }
                return .init(place: best.place, visits: g.count, rating: best.rating)
            }
            .sorted { a, b in
                if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
                return a.visits != b.visits ? a.visits > b.visits : a.place.name < b.place.name
            }
            return s
        }
        var months = Array(repeating: (now: 0, before: 0), count: 12)
        for v in mine { months[cal.component(.month, from: v.visitDate) - 1].now += 1 }
        for v in theirs { months[cal.component(.month, from: v.visitDate) - 1].before += 1 }
        return HabitCompare(year: year, now: span(mine.filter(inMonth)), before: span(theirs.filter(inMonth)), months: months,
                            symbol: spends.isEmpty ? nil : all != nil ? Currency.symbol(money.home) : main?.symbol, approx: all?.approx ?? false)
    }
}

/// Passport's way in.
struct YearHabitsRow: View {
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        ZoomLink(value: Route.yearHabits) {
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Year on year").font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink)
                        Text("What changed in how you eat and drink").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if !pro.active { ProPill() }
                    EmberChevron()
                }
                .padding(.vertical, 16)
                Hairline()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }
}

struct YearHabitsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var fx = FXRates.shared
    @Environment(\.dynamicTypeSize) private var size
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var month: Int?
    @State private var offering = false
    @State private var made: (key: String, d: HabitCompare)?

    private var key: String { "\(year)|\(month ?? 0)|\(store.visits.count)|\(store.visits.first?.id ?? "")|\(fx.table?.updatedAt?.timeIntervalSince1970 ?? 0)" }
    private var last: String { String(year - 1) }
    private var running: Bool { year == Calendar.current.component(.year, from: .now) }

    var body: some View {
        let d = made?.d
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(String(year)) against \(last)").font(Typo.display(34)).tracking(-1).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if running {
                        Text("Both up to \(Date.now.formatted(.dateTime.day().month(.wide))), so it's fair.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    years
                }
                if let d {
                    facts(d)
                    if pro.active { rest(d) } else { locked }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 40)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            // Early January, or a gap: open on a year that has something in it.
            let ys = HabitCompare.years(store.visits)
            if made == nil, let first = ys.first, !ys.contains(year) { year = first; return }
            made = (key, HabitCompare.make(store, year: year, month: month))
        }
        .task { await fx.load() }
        .sensoryFeedback(.selection, trigger: month)
        .sensoryFeedback(.selection, trigger: year)
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true) }
    }

    /// Every year with something in it. One year needs no choosing.
    @ViewBuilder private var years: some View {
        let ys = HabitCompare.years(store.visits)
        if pro.active, ys.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ys, id: \.self) { y in
                        Button { month = nil; year = y } label: { Chip(text: String(y), selected: y == year) }.buttonStyle(.pressable)
                            .accessibilityAddTraits(y == year ? .isSelected : [])
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: The headline numbers

    private func facts(_ d: HabitCompare) -> some View {
        let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return row {
            fact(String(localized: "Visits"), "\(d.now.visits)", "\(d.before.visits)")
            fact(String(localized: "New spots"), "\(d.now.newSpots)", "\(d.before.newSpots)")
            if pro.active, let sym = d.symbol {
                fact(String(localized: "Spent"), (d.approx ? "≈ " : "") + Money.format(sym, d.now.spend), Money.format(sym, d.before.spend))
            }
        }
    }
    private func fact(_ title: String, _ now: String, _ before: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker)
            Text(now).font(Typo.display(36)).tracking(-1).hotText().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
            Text(verbatim: "\(last): \(before)").font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: With Pro

    @ViewBuilder private func rest(_ d: HabitCompare) -> some View {
        months(d)
        if d.now.visits == 0, d.before.visits == 0 {
            Text("Nothing logged in either year here.").font(.system(.body)).foregroundStyle(Ember.ink2)
        }
        list(String(localized: "Areas"), \.areas, d)
        list(String(localized: "Cuisines"), \.cuisines, d)
        if !d.now.favourites.isEmpty || !d.before.favourites.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "Favourites"))
                ForEach(d.now.favourites.prefix(5)) { f in favourite(f) }
                if !d.before.favourites.isEmpty {
                    let names = d.before.favourites.prefix(3).map(\.place.name).formatted(.list(type: .and))
                    Text("In \(last): \(names).").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                }
            }
        }
    }

    /// Two bars a month, last year's quiet behind this one's. Tap one to narrow the page to it.
    private func months(_ d: HabitCompare) -> some View {
        let cal = Calendar.current
        let top = CGFloat(max(1, d.months.map { max($0.now, $0.before) }.max() ?? 1))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                EmberTitle(title: month.map { cal.standaloneMonthSymbols[$0 - 1] } ?? String(localized: "Month by month"))
                Spacer(minLength: 8)
                if month != nil { TextLink(title: String(localized: "Whole year"), chevron: false) { withAnimation(Weight.fade) { month = nil } } }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<12, id: \.self) { m in
                    let on = month == nil || month == m + 1
                    Button { withAnimation(Weight.fade) { month = month == m + 1 ? nil : m + 1 } } label: {
                        VStack(spacing: 6) {
                            HStack(alignment: .bottom, spacing: 2) {
                                Capsule().fill(Ember.ink.opacity(d.months[m].before > 0 ? 0.3 : 0.12)).frame(height: 4 + 86 * CGFloat(d.months[m].before) / top)
                                Capsule().fill(d.months[m].now > 0 ? AnyShapeStyle(Ember.yes) : AnyShapeStyle(Ember.ink.opacity(0.12))).frame(height: 4 + 86 * CGFloat(d.months[m].now) / top)
                            }
                            .frame(height: 92, alignment: .bottom)
                            Text(cal.veryShortStandaloneMonthSymbols[m]).scaledFont(11, month == m + 1 ? .bold : .regular, cap: 1.3)
                                .foregroundStyle(month == m + 1 ? Ember.link : Ember.ink3)
                        }
                        .opacity(on ? 1 : 0.4)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(cal.standaloneMonthSymbols[m])
                    .accessibilityValue("\(String(year)): \(d.months[m].now). \(last): \(d.months[m].before)")
                    .accessibilityAddTraits(month == m + 1 ? .isSelected : [])
                }
            }
            HStack(spacing: 16) {
                key(Ember.ember, String(year)); key(Ember.ink.opacity(0.3), last)
            }
            .accessibilityHidden(true)
        }
    }
    private func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 9, height: 9)
            Text(t).font(.system(.footnote)).foregroundStyle(Ember.ink2)
        }
    }

    @ViewBuilder private func list(_ title: String, _ path: KeyPath<HabitSpan, [HabitSpan.Count]>, _ d: HabitCompare) -> some View {
        let now = d.now[keyPath: path], before = d.before[keyPath: path]
        // Nothing this year: last year's, so the page still says what you used to do.
        let shown = Array((now.isEmpty ? before : now).prefix(5))
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: title)
                ForEach(shown) { c in
                    VStack(spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(c.name).font(.system(.body)).foregroundStyle(Ember.ink)
                            Spacer(minLength: 8)
                            Text("\(d.now.count(c.name, in: path))").font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink)
                            if d.before.visits > 0 { Text(verbatim: "\(last): \(d.before.count(c.name, in: path))").font(.system(.subheadline).monospacedDigit()).foregroundStyle(Ember.ink2) }
                        }
                        .padding(.vertical, 12)
                        Hairline()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func favourite(_ f: HabitSpan.Favourite) -> some View {
        ZoomLink(value: Route.place(f.place)) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    PlaceThumb(place: f.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                        Text([f.rating.word, String(localized: "\(f.visits) visits")].joined(separator: " · ")).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 0)
                    EmberChevron()
                }
                .padding(.vertical, 10)
                Hairline()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    // MARK: Without Pro

    /// The two numbers above are free. What's behind them, said plainly, with one way in.
    private var locked: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("The rest of the story").font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    ProPill()
                }
                Text("What you spent, the areas and cuisines you moved on to, and your favourites, for every year and month you've logged.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            EmberButton(title: String(localized: "See it all with Pro")) { offering = true }
        }
    }
}
#endif
