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
    @Published private(set) var read: TripCalendar.Read? { didSet { find() } }
    /// Trips it has a flight or a train for and Chili has no plan for, soonest first.
    @Published private(set) var offers: [TripFound] = []

    private static let noKey = "trips.notThis"
    private static func key(_ t: TripFound) -> String { "\(t.country) \(t.first)" }
    func find() {
        guard let read else { offers = []; return }
        let no = Set(UserDefaults.standard.stringArray(forKey: Self.noKey) ?? []), had = BuiltTrips.shared.coming
        offers = TripCalendar.ahead(read, now: .now, home: .current).filter { t in
            !no.contains(Self.key(t)) && TripRules.allows(t.country)
                && !had.contains { $0.country == t.country && $0.first <= (t.last ?? t.first) && $0.last >= t.first }
        }
    }
    /// "Not now": not offered again. It can still be typed.
    func pass(_ t: TripFound) {
        UserDefaults.standard.set(Array(Set(UserDefaults.standard.stringArray(forKey: Self.noKey) ?? []).union([Self.key(t)])), forKey: Self.noKey)
        find()
    }
    static func forget() { UserDefaults.standard.removeObject(forKey: noKey) }

    /// Opening Trips, a trip, or coming back from Settings.
    func look() async {
        access = CalendarWatch.tripAccess
        guard access == .yes else { read = nil; return }
        let events = await CalendarWatch.shared.tripEvents()
        read = TripCalendar.read(events, home: .current, also: BuiltTrips.shared.all.flatMap(\.cities))
    }
    func connect() async {
        // Just got Pro, and iOS had said yes before: nothing left to ask.
        if CalendarWatch.tripAccess == .ask { _ = await CalendarWatch.shared.askForTrip() } else if CalendarWatch.tripAccess == .no, let u = URL(string: UIApplication.openSettingsURLString) { _ = await UIApplication.shared.open(u) }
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
    @ObservedObject private var pro = Pro.shared
    // Again when Pro comes or goes: it opens and closes the calendar.
    func body(content: Content) -> some View { content.task(id: "\(phase) \(pro.works)") { if phase == .active { await TripDiary.shared.look() } } }
}

/// The calendar isn't connected: what it would do here, and the way to it. Gone once it is.
struct TripConnectCard: View {
    @ObservedObject private var diary = TripDiary.shared
    @State private var ask: ProAsk?
    var body: some View {
        if diary.access != .yes {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("Plan around your calendar").font(Typo.headline).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, alignment: .leading)
                        if diary.access == .pro { ProPill() }
                    }
                    Text("Chili sees the flights, hotels and dinners you've booked, and finds somewhere good around them. Your calendar stays on your phone.").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                GlassButton(title: diary.access == .no ? String(localized: "Allow it in Settings") : String(localized: "Use my calendar"), wide: true) { if diary.access == .pro { ask = .calendar(trip: true) } else { Task { await diary.connect() } } }.accessibilityIdentifier("trips.connect")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .plate(Corner.shape(Corner.card))
            .accessibilityElement(children: .contain)
            .proAsk($ask, then: { Task { await diary.connect() } })
        }
    }
}

/// The calendar has a trip and Chili has no plan for it: said first, without anybody having to ask.
struct TripOfferCard: View {
    let trip: TripFound
    var body: some View {
        let to = trip.rides.first { $0.to.country == trip.country }, city = (to?.to ?? trip.cities.first)?.shown ?? TripWords.country(trip.country)
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(to?.kind == .flight ? String(localized: "You're flying to \(city) on \(trip.first.full)") : String(localized: "You're going to \(city) on \(trip.first.full)")).typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trips.offer")
                Text("It's in your calendar. Chili can find you places to eat and drink for each day.").font(Typo.body).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                EmberButton(title: String(localized: "Plan this trip")) { TripDesk.shared.order = TripOrder(sentence: "", offer: TripOffer(country: trip.country, first: trip.first, last: trip.last)) }.accessibilityIdentifier("trips.offer.plan")
                TextLink(title: String(localized: "Not now"), chevron: false) { withAnimation(Weight.fade) { TripDiary.shared.pass(trip) } }.frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .plate(Corner.shape(Corner.hero))
        .accessibilityElement(children: .contain)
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
