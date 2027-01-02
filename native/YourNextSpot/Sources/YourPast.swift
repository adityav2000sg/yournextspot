#if !APPCLIP
import SwiftUI
import EventKit

// MARK: - Your past
//
// Where you ate and drank before Chili, from your own calendar and the lists you bring in. The last twelve months are looked
// through for everyone; further back is Pro (FreeRules.pastIsFree). Whatever has been found stays, and adding a place by hand is
// free however old it is. It never says how many it might find: it doesn't know until it has looked.

struct YourPastRow: View {
    var body: some View {
        ZoomLink(value: Route.yourPast) {
            PlainRowLabel(title: String(localized: "Your past"), subtitle: String(localized: "Places you went to before Chili"))
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("yourPast")
    }
}

struct YourPastView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var router = AppRouter.shared
    /// Nil until a year is picked: the newest one with a day in it.
    @State private var picked: Int?
    @State private var walking = false
    /// A lit day tapped that's on your map already.
    @State private var opened: Place?
    @State private var rating = false
    @State private var importing = false
    @State private var adding = false
    @State private var photos = false
    @State private var ask: ProAsk?
    @State private var calendarAsked = false
    @State private var calendar = EKEventStore.authorizationStatus(for: .event)

    /// The whole calendar has been asked for.
    private var allTheWay: Bool { FreeRules.open && watch.monthsBack >= (CalendarWatch.ranges.last?.months ?? 60) }
    private var allowed: Bool { FreeRules.calendar && (calendar == .fullAccess || AppConfig.demo) }
    private var reading: Bool { watch.scanning && watch.searchesLeft > 0 }

    /// Every day you went somewhere: the visits on your map and what the calendar found.
    private var lit: [LitDay] {
        Array(Set(store.visits.map { LitDay(day: Calendar.current.startOfDay(for: $0.visitDate), kind: $0.place.experience) }
            + watch.unlogged.filter { $0.date < .now }.map { LitDay(day: Calendar.current.startOfDay(for: $0.when), kind: $0.place.experience) }))
    }

    var body: some View {
        let lit = lit, finds = CalendarFind.all(watch.unlogged), cal = Calendar.current
        let this = cal.component(.year, from: .now)
        let years = Set(lit.map { cal.component(.year, from: $0.day) }).union([this]).sorted(by: >)
        let year = picked ?? years.first { y in lit.contains { cal.component(.year, from: $0.day) == y } } ?? this
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if reading { CalendarReading() } else {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Your past").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                            chips(years, year, days: Set(lit.filter { cal.component(.year, from: $0.day) == year }.map(\.day)).count)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            YearPage(year: year, lit: lit) { open($0) }
                            let on = Set(lit.filter { cal.component(.year, from: $0.day) == year }.map(\.kind))
                            if !on.isEmpty { YearKey(kinds: Experience.allCases.filter(on.contains)) }
                        }
                    }
                }
                if !finds.isEmpty || !allowed {
                    VStack(alignment: .leading, spacing: 24) {
                        if let f = finds.first { lead(finds.count, f) }
                        if !allowed { ways(first: true) }
                    }
                }
                ways(first: false)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
            .animation(Weight.settle, value: reading)
        }
        .background(Theme.ground)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline).groundBar()
        .toolbar(.hidden, for: .tabBar)
        .task { await watch.scan(store: store) }
        .onChange(of: router.openCalendar) { calendar = EKEventStore.authorizationStatus(for: .event) }
        .proAsk($ask, other: { calendarAsked = false; adding = true }, then: bought)
        .navigationDestination(item: $opened) { PlacePage(place: $0) }
        .fullScreenCover(isPresented: $walking) { WalkBackView().environmentObject(store) }
        .sheet(isPresented: $photos) { PastPhotosView().environmentObject(store) }
        .sheet(isPresented: $rating) { QuickRateView() }
        .sheet(isPresented: $importing) { ImportHistoryView() }
        .fullScreenCover(isPresented: $adding) { SearchAddView() }
        #if DEBUG
        .task { if Launch.once("-scanDemo") { watch.demoScan(PastDemo.finds(store)) } else if Launch.once("-pastFinds") { watch.seedDemo(PastDemo.finds(store)); if Launch.has("-walk") { walking = true } } }
        #endif
    }

    /// The last ask was about connecting the calendar, not about going further back.
    private func bought() { if calendarAsked { calendarAsked = false; router.openCalendar = true } else { further() } }
    private func further() { watch.monthsBack = CalendarWatch.ranges.last?.months ?? 60 }

    private func open(_ d: LitDay) {
        let cal = Calendar.current
        if watch.unlogged.contains(where: { cal.isDate($0.when, inSameDayAs: d.day) }) { walking = true }
        else if let v = store.visits.first(where: { cal.isDate($0.visitDate, inSameDayAs: d.day) }) { opened = v.place }
    }

    private func chips(_ years: [Int], _ year: Int, days: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(years, id: \.self) { y in
                        Button { picked = y } label: { Chip(text: String(y), selected: y == year, inset: 16) }.buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -Theme.margin)
            Text(days == 0 ? String(localized: "No visits this year") : String(localized: "Visits on \(days) days")).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
        }
    }

    /// What there is to do here, in the colour of the first one.
    private func lead(_ n: Int, _ f: CalendarFind) -> some View {
        Button { walking = true } label: {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(n) places to check").typo(.title)
                    Text("Next: \(f.place.name)").font(.system(.subheadline)).opacity(0.88)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").scaledFont(17, .bold, cap: 1.2).foregroundStyle(Theme.inkOnLight)
                    .frame(width: 44, height: 44).background(Ember.paper, in: Circle())
            }
            .foregroundStyle(Ember.paper).padding(16)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .bottom)
            .background { KindLight(kind: f.place.experience) }
            .clipShape(Corner.shape(Corner.card))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("past.walk")
    }

    /// `first`: only the calendar, while it hasn't been allowed. It leads until it is.
    @ViewBuilder private func ways(first: Bool) -> some View {
        if first {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Text("Chili can find past visits in your calendar. It's read on this iPhone and stays here.").font(.system(.body)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if !FreeRules.calendar { ProPill() }
                }
                EmberButton(title: String(localized: "Look in your calendar")) {
                    if FreeRules.calendar { router.openCalendar = true } else { calendarAsked = true; ask = .calendar(trip: false, other: String(localized: "Add a place by hand")) }
                }
                .accessibilityIdentifier("past.calendar")
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "Other ways to add visits"))
                VStack(spacing: 0) {
                    if allowed, !allTheWay {
                        row("clock.arrow.circlepath", String(localized: "Look further back"), String(localized: "Up to five years of your calendar"), pro: !FreeRules.open, id: "past.further") {
                            if FreeRules.open { further() } else { calendarAsked = false; ask = .past(nil) }
                        }
                    }
                    if !queue.places.isEmpty {
                        row("checkmark.circle", String(localized: "Rate the places you brought in"), String(localized: "One tap each"), id: "past.rate") { rating = true }
                    }
                    row("map", String(localized: "Bring in a list"), String(localized: "From Notes, Google Maps or Apple Maps"), id: "past.list") { importing = true }
                    if PastFinds.on {
                        row("camera", String(localized: "Start from your photos"), String(localized: "Pick a few and say where they were"), id: "past.photos") { photos = true }
                    }
                    row("plus", String(localized: "Add a place by hand"), String(localized: "Choose any date"), id: "past.hand", last: true) { adding = true }
                }
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ sub: String, pro: Bool = false, id: String, last: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) { IconTile(icon: icon, glyph: 20); PlainRowLabel(title: title, subtitle: sub, pro: pro).words() }
                .lineBelow(!last)
        }
        .buttonStyle(.row).accessibilityIdentifier(id)
    }
}

#if DEBUG
/// Screenshots: finds made up from the demo's own places, one of them on three days.
@MainActor enum PastDemo {
    static func finds(_ store: Store) -> [CalendarWatch.Booking] {
        let cal = Calendar.current, spots = Array((store.wantToGo + store.visits.map(\.place)).reduce(into: [Place]()) { a, p in if !a.contains(where: { $0.id == p.id }) { a.append(p) } }.prefix(6))
        let days: [(Int, Int, String)] = [(40, 0, "Lunch with Sam"), (75, 1, "Catch up"), (120, 1, ""), (200, 1, "Coffee"), (160, 2, "Dinner with the team"), (240, 3, "Birthday"), (300, 4, "Drinks")]
        return days.enumerated().compactMap { i, d in
            guard d.1 < spots.count, let day = cal.date(byAdding: .day, value: -d.0, to: .now) else { return nil }
            return .init(id: "demo-past-\(i)", place: spots[d.1], date: cal.date(bySettingHour: 13, minute: 0, second: 0, of: day) ?? day, title: d.2,
                         calendar: i % 3 == 2 ? "Work (Google)" : "Personal (iCloud)")
        }
    }
}
#endif
#endif

import SwiftUI

/// How far back the calendar is read. Past a year is Pro for someone new.
struct LookBackPicker: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var ask: ProAsk?
    @State private var wanted = 12
    var body: some View {
        Picker("Look back", selection: Binding(get: { FreeRules.monthsBack(watch.monthsBack) }, set: { m in
            if FreeRules.monthsBack(m) == m { watch.monthsBack = m } else { wanted = m; ask = .past(nil) }
        })) {
            ForEach(CalendarWatch.ranges, id: \.months) { Text($0.label).tag($0.months) }
        }
        .proAsk($ask, then: { watch.monthsBack = wanted })
    }
}
