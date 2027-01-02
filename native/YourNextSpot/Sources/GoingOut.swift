import SwiftUI

// MARK: - When you go out: what "You go out most on Thursdays" opens (Boss, 1 Jan 2027)
//
// Days, times of day and months, every bar opening its visits, and where you go on your busiest day.

struct GoingOutView: View {
    @EnvironmentObject var store: Store
    /// One kind of place, when Passport is narrowed to it.
    var filter: Experience? = nil

    private var visits: [Visit] { store.visits.filter { filter == nil || $0.place.experience == filter } }
    /// The week as this phone starts it; 0 is Monday.
    private var week: [Int] { let s = (Calendar.current.firstWeekday + 5) % 7; return (0..<7).map { (s + $0) % 7 } }

    var body: some View {
        let vs = visits, peak = Facts.peak(vs)
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    if let p = peak {
                        Text("You go out most on \(p.often)").typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("\(p.visits) of your \(vs.count) visits").font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Tap a bar to see those visits.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                days(vs, peak)
                if let peak { usual(vs, peak) }
                times(vs)
                months(vs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, Theme.clearTabBar)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("When you go out")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
    }

    private func part<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 16) { EmberTitle(title: title); content() }
    }

    private func days(_ vs: [Visit], _ peak: Facts.Peak?) -> some View {
        let week = week, cal = Facts.calendar, n = Facts.days(vs)
        return part(String(localized: "Visits by day")) {
            CountBars(counts: week.map { n[$0] }, names: week.map { cal.shortStandaloneWeekdaySymbols[($0 + 1) % 7] }, label: String(localized: "Visits by day"),
                      full: week.map(Facts.dayName), on: { peak?.weekdays.contains(week[$0]) == true }, height: 120,
                      open: { .visitsOf(SpotsScope(kind: filter, days: [week[$0]])) })
        }
    }

    /// The places you've been to more than once on your busiest day.
    @ViewBuilder private func usual(_ vs: [Visit], _ peak: Facts.Peak) -> some View {
        let places = Facts.usual(vs, on: peak)
        if !places.isEmpty {
            part(String(localized: "Where you go on \(peak.often)")) {
                VStack(spacing: 0) {
                    ForEach(Array(places.enumerated()), id: \.element.key) { i, r in
                        if i > 0 { Hairline() }
                        NavigationLink(value: Route.place(r.place)) { PlainRowLabel(title: r.place.name, subtitle: String(localized: "\(r.visits) visits")) }.buttonStyle(.row)
                    }
                }
            }
        }
    }

    @ViewBuilder private func times(_ vs: [Visit]) -> some View {
        let n = Facts.times(vs), most = n.max() ?? 0
        if most > 0 {
            part(String(localized: "Visits by time of day")) {
                CountBars(counts: n, names: Facts.timeNames, label: String(localized: "Visits by time of day"), on: { n[$0] == most }, height: 120,
                          open: { .visitsOf(SpotsScope(kind: filter, time: $0)) })
            }
        }
    }

    /// The last six months, this one last.
    @ViewBuilder private func months(_ vs: [Visit]) -> some View {
        let rows = Facts.lastMonths(vs, 6), most = rows.map(\.visits).max() ?? 0
        if most > 0 {
            part(String(localized: "The last six months")) {
                CountBars(counts: rows.map(\.visits), names: rows.map { $0.month.date.formatted(.dateTime.month(.abbreviated)) }, label: String(localized: "The last six months"),
                          full: rows.map { $0.month.date.formatted(.dateTime.month(.wide).year()) }, on: { rows[$0].visits == most }, height: 120,
                          open: { .visitsOf(SpotsScope(kind: filter, year: rows[$0].month.year, month: rows[$0].month.month)) })
            }
        }
    }
}
