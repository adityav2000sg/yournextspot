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
    @State private var logging: CalendarWatch.Booking?
    @State private var rating = false
    @State private var importing = false
    @State private var adding = false
    @State private var photos = false
    @State private var ask: ProAsk?
    @State private var calendar = EKEventStore.authorizationStatus(for: .event)

    /// The whole calendar has been asked for.
    private var allTheWay: Bool { FreeRules.open && watch.monthsBack >= (CalendarWatch.ranges.last?.months ?? 60) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text("Chili looks through your calendar for the restaurants, cafés and bars you went to, and you say which to keep.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                found
                VStack(spacing: 0) {
                    if calendar == .fullAccess || AppConfig.demo {
                        if !allTheWay {
                            row(String(localized: "Look further back"), String(localized: "Up to five years of your calendar"), pro: !FreeRules.open, id: "past.further") {
                                if FreeRules.open { further() } else { ask = .past(nil) }
                            }
                            Hairline()
                        }
                    } else {
                        row(String(localized: "Look in your calendar"), String(localized: "It's read on this iPhone"), id: "past.calendar") { router.openCalendar = true }
                        Hairline()
                    }
                    if PastFinds.on {
                        row(String(localized: "Start from your photos"), String(localized: "Pick a few and say where they were"), id: "past.photos") { photos = true }
                        Hairline()
                    }
                    if !queue.places.isEmpty {
                        row(String(localized: "Rate the places you brought in"), String(localized: "One tap each"), id: "past.rate") { rating = true }
                        Hairline()
                    }
                    row(String(localized: "Bring in a list"), String(localized: "From Notes, Google Maps, Apple Maps or Beli"), id: "past.list") { importing = true }
                    Hairline()
                    row(String(localized: "Add a place by hand"), String(localized: "However long ago it was"), id: "past.hand") { adding = true }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Your past")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await watch.scan(store: store) }
        .onChange(of: router.openCalendar) { calendar = EKEventStore.authorizationStatus(for: .event) }
        .proAsk($ask, then: further)
        .sheet(item: $logging) { b in LogVisitView(place: b.place, date: b.date).onDisappear { watch.finished(b, store: store) } }
        .sheet(isPresented: $photos) { PastPhotosView().environmentObject(store) }
        .sheet(isPresented: $rating) { QuickRateView() }
        .sheet(isPresented: $importing) { ImportHistoryView() }
        .fullScreenCover(isPresented: $adding) { SearchAddView() }
    }

    private func further() { watch.monthsBack = CalendarWatch.ranges.last?.months ?? 60 }

    @ViewBuilder private var found: some View {
        if !watch.unlogged.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                EmberTitle(title: String(localized: "Were you here?"))
                VStack(spacing: 0) {
                    ForEach(watch.unlogged) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(Weight.settle) { watch.hide(b) } })
                        if b.id != watch.unlogged.last?.id { Hairline().padding(.horizontal, 12) }
                    }
                }
                .plate(Corner.shape(Corner.card))
            }
        }
        if watch.scanning {
            HStack(spacing: 12) {
                ProgressView()
                Text("Looking through your calendar…").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
        }
    }

    private func row(_ title: String, _ sub: String, pro: Bool = false, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { PlainRowLabel(title: title, subtitle: sub, pro: pro) }.buttonStyle(.row).accessibilityIdentifier(id)
    }
}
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
