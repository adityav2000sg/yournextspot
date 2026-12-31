import SwiftUI

#if !APPCLIP
// MARK: - The calendar on Trips: asked for where the trips are, and read again whenever they come back to it
//
// Everything in here is read off this phone and stays on it (see TripFit.swift).

@MainActor
final class TripDiary: ObservableObject {
    static let shared = TripDiary()
    @Published private(set) var access = CalendarWatch.tripAccess
    /// Nil until it has been read.
    @Published private(set) var read: TripCalendar.Read?

    /// Opening Trips, a trip, or coming back from Settings.
    func look() async {
        access = CalendarWatch.tripAccess
        guard access == .yes else { read = nil; return }
        let events = await CalendarWatch.shared.tripEvents()
        read = TripCalendar.read(events, home: .current, also: BuiltTrips.shared.all.flatMap(\.cities))
    }
    func connect() async {
        if CalendarWatch.tripAccess == .ask { _ = await CalendarWatch.shared.askForTrip() } else if let u = URL(string: UIApplication.openSettingsURLString) { _ = await UIApplication.shared.open(u) }
        await look()
    }
    /// What's in the calendar on each day of a trip.
    func on(_ t: BuiltTrip) -> [TripDay: [TripFixed]] { read.map { TripFit.live(t.days, $0, placed: TripPlaced.all, home: .current) } ?? [:] }
    /// What a trip doesn't know about yet: a table booked since, or something on top of a meal.
    func news(_ t: BuiltTrip) -> [(day: TripDay, event: TripFixed)] { t.cancelled != nil ? [] : read.map { TripFit.news(t.days, $0, placed: TripPlaced.all, now: .now, home: .current) } ?? [] }
}

extension View {
    /// The calendar as it is now: when this opens, and when they come back to the app.
    func readsCalendar() -> some View { modifier(ReadsCalendar()) }
}
private struct ReadsCalendar: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View { content.task(id: phase) { if phase == .active { await TripDiary.shared.look() } } }
}

/// The calendar isn't connected: what it would do here, and the way to it. Gone once it is.
struct TripConnectCard: View {
    @ObservedObject private var diary = TripDiary.shared
    var body: some View {
        if diary.access != .yes {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Plan around your calendar").font(Typo.headline).foregroundStyle(Ember.ink)
                    Text("Chili sees the flights, hotels and dinners you've booked, and finds somewhere good around them. Your calendar stays on your phone.").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                GlassButton(title: diary.access == .ask ? String(localized: "Use my calendar") : String(localized: "Allow it in Settings"), wide: true) { Task { await diary.connect() } }.accessibilityIdentifier("trips.connect")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .plate(Corner.shape(Corner.card))
            .accessibilityElement(children: .contain)
        }
    }
}

/// Booked since the trip was made: said once, with a way to fit the days to it. It doesn't use up a change.
struct TripNewsCard: View {
    let trip: BuiltTrip
    @ObservedObject private var diary = TripDiary.shared
    var body: some View {
        let news = diary.news(trip)
        if let n = news.first {
            let name = n.event.name, day = n.day.weekdayName
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(news.count == 1 ? String(localized: "\(name) on \(day) is in your calendar too.") : String(localized: "\(name) on \(day) and \(news.count - 1) more are in your calendar too.")).font(Typo.headline).foregroundStyle(Ember.ink)
                    Text(Set(news.map(\.day)).count == 1 ? "Chili can plan that day around it. The rest stays, and it doesn't use up a change." : "Chili can plan those days around them. The rest stays, and it doesn't use up a change.").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                GlassButton(title: String(localized: "Plan around it"), wide: true) { TripDesk.shared.change(trip.id, "", around: true) }.accessibilityIdentifier("trip.around")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .plate(Corner.shape(Corner.card))
            .accessibilityElement(children: .contain)
        }
    }
}
#endif
