#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - Your habits, year on year (Chili Pro): spend, areas, cuisines and favourites, by year and month

/// One stretch of time, counted: a year (or a month of it).
struct HabitSpan {
    struct Count: Identifiable {
        let name: String, n: Int
        /// Areas: the city, and the visits there, for its map and its picture.
        var city = "", visits: [Visit] = []
        var id: String { name }
    }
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
            // The two lists are in the same order: one has the names as they're said, the other the city behind each.
            let byArea = Dictionary(grouping: vs.filter { $0.place.areaName != nil }) { Facts.Area(city: $0.place.cityKey, name: $0.place.areaName ?? "") }
            s.areas = zip(Facts.areaNames(vs), Facts.areas(vs)).map { .init(name: $0.name, n: $0.visits, city: $1.key.city, visits: byArea[$1.key] ?? []) }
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
    /// Visits from before this year, so there is something to compare it with.
    var both = true
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        ZoomLink(value: Route.yearHabits) {
            PlainRowLabel(title: both ? String(localized: "This year and last year") : String(localized: "Your habits this year"),
                          subtitle: both ? String(localized: "What changed in how you eat and drink") : nil, pro: !pro.works)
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
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: String(year)).typo(.hero).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                        if let d, !d.alone {
                            Text(running ? "Compared with \(last), both up to \(Date.now.formatted(.dateTime.day().month(.wide)))" : "Compared with \(last)")
                                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    years
                    if let d { facts(d) }
                }
                if let d {
                    if pro.works { rest(d) } else { locked }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline).groundBar()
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
            // The visits it counts, for the year or the month picked.
            NavigationLink(value: Route.visitsOf(SpotsScope(year: d.year, month: month))) {
                fact(countLabel(String(localized: "\(d.now.visits) visits")), "\(d.now.visits)", d.alone ? nil : "\(d.before.visits)", step).contentShape(Rectangle())
            }
            .buttonStyle(.pressable).disabled(d.now.visits == 0).accessibilityIdentifier("habits.visits")
            fact(countLabel(String(localized: "\(d.now.newSpots) new spots")), "\(d.now.newSpots)", d.alone ? nil : "\(d.before.newSpots)", step)
            if pro.works, let sym = d.symbol {
                fact(d.approx ? String(localized: "spent, about") : String(localized: "spent"), Money.format(sym, d.now.spend), d.alone ? nil : Money.format(sym, d.before.spend), step)
            }
        }
    }
    private func fact(_ title: String, _ now: String, _ before: String?, _ step: TypoStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(now).typo(step).foregroundStyle(Ember.ink).contentTransition(.numericText())
            Text(title).font(.system(.body)).foregroundStyle(Ember.ink2)
            if let before { Text(verbatim: "\(last): \(before)").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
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
        areas(d)
        cuisines(d)
        if !d.now.favourites.isEmpty || !d.before.favourites.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "Favourites"))
                if let f = d.now.favourites.first {
                    ZoomLink(value: Route.place(f.place)) { SpotTile(place: f.place, line: said(f), height: 224) }.buttonStyle(.pressable).padding(.top, 8)
                }
                ForEach(d.now.favourites.dropFirst().prefix(4)) { f in favourite(f) }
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
        let top = max(1, d.months.map { max($0.now, $0.before) }.max() ?? 1), most = d.months.map(\.now).max() ?? 0
        // Three figures are nearly as wide as a month: every number steps down together.
        let size: CGFloat = most > 99 ? 13 : 15, tall: CGFloat = 160
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                EmberTitle(title: month.map { cal.standaloneMonthSymbols[$0 - 1] } ?? String(localized: "Visits by month"))
                Spacer(minLength: 8)
                if month != nil { TextLink(title: String(localized: "Whole year"), chevron: false) { withAnimation(Weight.fade) { month = nil } } }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<12, id: \.self) { m in
                    let on = month == nil || month == m + 1
                    Button { withAnimation(Weight.fade) { month = month == m + 1 ? nil : m + 1 } } label: {
                        VStack(spacing: 8) {
                            Text(verbatim: d.months[m].now > 0 ? "\(d.months[m].now)" : " ").scaledFont(size, .semibold, cap: 1).monospacedDigit().foregroundStyle(Ember.ink).fixedSize()
                            HStack(alignment: .bottom, spacing: d.alone ? 0 : 4) {
                                if !d.alone { CountBar(n: d.months[m].before, top: top, tint: Ember.ink.opacity(0.3), height: tall, corner: 4) }
                                CountBar(n: d.months[m].now, top: top, tint: d.months[m].now == most || !d.alone ? Ember.yes : CountBar.quiet, height: tall, corner: d.alone ? 8 : 4)
                            }
                            Text(cal.veryShortStandaloneMonthSymbols[m]).scaledFont(13, month == m + 1 ? .bold : .regular, cap: 1.2)
                                .foregroundStyle(month == m + 1 ? Ember.ink : Ember.ink2)
                        }
                        .frame(minHeight: tall + 56, alignment: .bottom)
                        .accessibilityHidden(true)   // the button says the month and its number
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

    /// Nothing this year: last year's, so the page still says what you used to do.
    private func shown(_ path: KeyPath<HabitSpan, [HabitSpan.Count]>, _ d: HabitCompare) -> [HabitSpan.Count] {
        let now = d.now[keyPath: path]
        return Array((now.isEmpty ? d.before[keyPath: path] : now).prefix(5))
    }

    /// The area you went to most on its map, then the others two by two.
    @ViewBuilder private func areas(_ d: HabitCompare) -> some View {
        let all = shown(\.areas, d)
        if let first = all.first {
            VStack(alignment: .leading, spacing: 12) {
                EmberTitle(title: String(localized: "Areas"))
                opens(first, d) {
                    MapTile(id: "\(first.city)|\(first.name)", at: first.visits.points, title: first.name, line: under(first, \.areas, d)) {
                        Text(verbatim: "\(d.now.count(first.name, in: \.areas))").typo(.large).monospacedDigit()
                    }
                }
                Pairs(items: Array(all.dropFirst())) { a in
                    opens(a, d) { MapTile(id: "\(a.city)|\(a.name)", at: a.visits.points, title: a.name, line: ([String(localized: "\(d.now.count(a.name, in: \.areas)) visits")] + (d.before.visits > 0 ? ["\(last): \(d.before.count(a.name, in: \.areas))"] : [])).joined(separator: ", "),
                            step: .section, map: 112, narrow: true) { EmptyView() } }
                }
            }
        }
    }
    /// An area's tile opens the visits it counts. With none this year (last year's are shown), there's nothing to open.
    @ViewBuilder private func opens(_ a: HabitSpan.Count, _ d: HabitCompare, @ViewBuilder _ tile: () -> some View) -> some View {
        if d.now.count(a.name, in: \.areas) > 0, let p = a.visits.first?.place {
            NavigationLink(value: Route.visitsOf(SpotsScope(city: a.city, area: p.areaName, year: d.year, month: month))) { tile() }.buttonStyle(.pressable)
        } else {
            tile()
        }
    }
    /// The city, and last year's number when there was a last year.
    private func under(_ c: HabitSpan.Count, _ path: KeyPath<HabitSpan, [HabitSpan.Count]>, _ d: HabitCompare) -> String? {
        var parts = c.city.isEmpty || c.city == c.name || c.name.hasSuffix(c.city) ? [] : [locCity(c.city)]
        if d.before.visits > 0 { parts.append("\(last): \(d.before.count(c.name, in: path))") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Each cuisine with a bar as long as its share of the first one.
    @ViewBuilder private func cuisines(_ d: HabitCompare) -> some View {
        let all = shown(\.cuisines, d), top = max(1, all.map { d.now.count($0.name, in: \.cuisines) }.max() ?? 1)
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                EmberTitle(title: String(localized: "Cuisines"))
                VStack(spacing: 16) {
                    ForEach(all) { c in
                        let n = d.now.count(c.name, in: \.cuisines)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(c.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, alignment: .leading)
                                if let line = under(c, \.cuisines, d) { Text(line).font(.system(.subheadline).monospacedDigit()).foregroundStyle(Ember.ink2) }
                                Text(verbatim: "\(n)").font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink)
                            }
                            GeometryReader { g in Capsule().fill(Ember.wash).overlay(alignment: .leading) { if n > 0 { Capsule().fill(Ember.yes).frame(width: max(8, g.size.width * CGFloat(n) / CGFloat(top))) } } }
                                .frame(height: 8).accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func said(_ f: HabitSpan.Favourite) -> String { [f.rating.word, String(localized: "\(f.visits) visits")].joined(separator: ", ") }
    private func favourite(_ f: HabitSpan.Favourite) -> some View {
        ZoomLink(value: Route.place(f.place)) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    PlaceThumb(place: f.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                        Text(said(f)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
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
                    Text("More with Chili Pro").typo(.section).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Your spending, areas, cuisines and favourites, for every year and month.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            EmberButton(title: String(localized: "See Chili Pro")) { offering = true }
        }
    }
}
#endif
