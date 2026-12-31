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

    /// Nothing the year before (up to the same day): there's nothing to hold this one against.
    var alone: Bool { months.allSatisfy { $0.before == 0 } }

    static func years(_ visits: [Visit]) -> [Int] {
        Array(Set(visits.map(\.year))).sorted(by: >)
    }

    @MainActor static func make(_ store: Store, year: Int, month: Int?) -> HabitCompare {
        let cal = Facts.calendar
        let money = MoneyData.make(store)
        let all = money.converted
        let main = money.pots.first { $0.code == money.home } ?? money.pots.first
        let spends = all?.spends ?? main?.spends ?? []
        var cost: [String: Double] = [:]
        for s in spends { cost[s.visit.id, default: 0] += s.value }
        let firsts = Set(store.firstVisits.map(\.id))

        // This year so far: last year stops at the same day.
        let running = year == Facts.thisYear
        let cut = cal.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
        let mine = store.visits.filter { $0.year == year }
        let theirs = store.visits.filter { $0.year == year - 1 && (!running || $0.visitDate < cut) }
        func inMonth(_ v: Visit) -> Bool { month == nil || v.month == month }

        func span(_ vs: [Visit]) -> HabitSpan {
            var s = HabitSpan()
            s.visits = vs.count
            s.newSpots = vs.filter { firsts.contains($0.id) }.count
            s.spend = vs.reduce(0) { $0 + (cost[$1.id] ?? 0) }
            s.areas = Facts.areaNames(vs).map { .init(name: $0.name, n: $0.visits) }
            s.cuisines = Facts.cuisines(vs).map { .init(name: loc($0.name), n: $0.visits) }
            // The overall order, by the best verdict you gave it in that time. Solid isn't a favourite.
            s.favourites = store.rankedOverall(in: vs).filter { $0.rating.rawValue >= Rating.goBack.rawValue }.map { .init(place: $0.place, visits: $0.visits, rating: $0.rating) }
            return s
        }
        let months = zip(Facts.months(mine), Facts.months(theirs)).map { (now: $0, before: $1) }
        return HabitCompare(year: year, now: span(mine.filter(inMonth)), before: span(theirs.filter(inMonth)), months: months,
                            symbol: spends.isEmpty ? nil : all != nil ? Currency.symbol(money.home) : main?.symbol, approx: all?.approx ?? false)
    }
}

/// Passport's way in.
struct YearHabitsRow: View {
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        ZoomLink(value: Route.yearHabits) {
            PlainRowLabel(title: String(localized: "This year and last year"), subtitle: String(localized: "What changed in how you eat and drink"), pro: !pro.works)
        }
        .buttonStyle(.row)
    }
}

struct YearHabitsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var fx = FXRates.shared
    @Environment(\.dynamicTypeSize) private var size
    @State private var year = Facts.thisYear
    @State private var month: Int?
    @State private var offering = false
    @State private var made: (key: String, d: HabitCompare)?

    private var key: String { "\(year)|\(month ?? 0)|\(store.visits.count)|\(store.visits.first?.id ?? "")|\(fx.table?.updatedAt?.timeIntervalSince1970 ?? 0)" }
    private var last: String { String(year - 1) }
    private var running: Bool { year == Facts.thisYear }

    var body: some View {
        let d = made?.d
        ScrollView {
            // 32 above every part with a heading; the note, the years and the numbers are one part.
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 24) {
                    if let d, d.alone {
                        Text("Nothing from \(last) to compare with.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if running {
                        Text("Both up to \(Date.now.formatted(.dateTime.day().month(.wide))), so it's fair.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    years
                    if let d { facts(d) }
                }
                if let d {
                    if pro.works { rest(d) } else { locked }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(d?.alone == true ? Text(verbatim: String(year)) : Text("\(String(year)) against \(last)"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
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
        if pro.works, ys.count > 1 {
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

    /// Every number at one size on one line: the biggest at which the longest of them still fits.
    private func facts(_ d: HabitCompare) -> some View {
        ViewThatFits(in: .horizontal) {
            row(d, .large, stacked: false)
            row(d, .title, stacked: false)
            row(d, .section, stacked: false)
            row(d, .large, stacked: true)
        }
    }
    private func row(_ d: HabitCompare, _ step: TypoStep, stacked: Bool) -> some View {
        let box = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return box {
            fact(String(localized: "Visits"), "\(d.now.visits)", d.alone ? nil : "\(d.before.visits)", step)
            fact(String(localized: "New spots"), "\(d.now.newSpots)", d.alone ? nil : "\(d.before.newSpots)", step)
            if pro.works, let sym = d.symbol {
                fact(String(localized: "Spent"), (d.approx ? "≈ " : "") + Money.format(sym, d.now.spend), d.alone ? nil : Money.format(sym, d.before.spend), step)
            }
        }
    }
    private func fact(_ title: String, _ now: String, _ before: String?, _ step: TypoStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
            Text(now).typo(step).foregroundStyle(Ember.ember).contentTransition(.numericText())
            if let before { Text(verbatim: "\(last): \(before)").font(.system(.footnote)).foregroundStyle(Ember.ink2) }
        }
        .fixedSize()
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
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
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
                        VStack(spacing: 8) {
                            HStack(alignment: .bottom, spacing: 4) {
                                if !d.alone { Capsule().fill(Ember.ink.opacity(d.months[m].before > 0 ? 0.3 : 0.12)).frame(height: 4 + 86 * CGFloat(d.months[m].before) / top) }
                                Capsule().fill(d.months[m].now > 0 ? AnyShapeStyle(Ember.yes) : AnyShapeStyle(Ember.ink.opacity(0.12))).frame(height: 4 + 86 * CGFloat(d.months[m].now) / top)
                            }
                            .frame(height: 92, alignment: .bottom)
                            Text(cal.veryShortStandaloneMonthSymbols[m]).scaledFont(11, month == m + 1 ? .bold : .regular, cap: 1.3)
                                .foregroundStyle(month == m + 1 ? Ember.mark : Ember.ink2)
                        }
                        .opacity(on ? 1 : 0.4)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(cal.standaloneMonthSymbols[m])
                    .accessibilityValue(d.alone ? "\(d.months[m].now)" : "\(String(year)): \(d.months[m].now). \(last): \(d.months[m].before)")
                    .accessibilityAddTraits(month == m + 1 ? .isSelected : [])
                }
            }
            if !d.alone {
                HStack(spacing: 16) {
                    key(Ember.yes, String(year)); key(Ember.ink.opacity(0.3), last)
                }
                .accessibilityHidden(true)
            }
        }
    }
    private func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 8) {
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
                HStack(spacing: 16) {
                    PlaceThumb(place: f.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                        Text([f.rating.word, String(localized: "\(f.visits) visits")].joined(separator: ", ")).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 0)
                    EmberChevron()
                }
                .padding(.vertical, 12)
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
                HStack(spacing: 12) {
                    Text("The rest of the story").typo(.section).foregroundStyle(Ember.ink)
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
