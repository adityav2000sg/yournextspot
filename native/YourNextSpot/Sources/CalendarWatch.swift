import SwiftUI
import EventKit
import MapKit
import UserNotifications

// MARK: - Bookings from your calendar, picked up on their own
//
// No "Calendar" button to press: whenever the app opens, Chili reads the last three months and the next month
// of your calendar (on the phone; nothing is uploaded), finds events at a restaurant, café or bar, and:
// - past ones you haven't logged show on Home as "From your calendar", with one notification to say they're there,
// - upcoming ones go on your hit list, and you get a "how was it?" nudge an hour after the booking ends.
// Each event is handled once.

@MainActor
final class CalendarWatch: ObservableObject {
    static let shared = CalendarWatch()

    struct Booking: Identifiable, Codable, Hashable {
        let id: String          // the calendar event
        let place: Place
        let date: Date
    }

    /// Past bookings you haven't logged yet.
    @Published private(set) var unlogged: [Booking] = []
    /// Calendar never asked yet: Home explains what we'd do with it before iOS asks.
    @Published private(set) var canAsk = false
    @AppStorage("calendar-ask-dismissed") var askDismissed = false

    private let events = EKEventStore()
    private var running = false
    private static let seenKey = "calendar-seen", pendingKey = "calendar-unlogged"
    private static let allowed: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.pendingKey), let b = try? JSONDecoder().decode([Booking].self, from: d) { unlogged = b }
    }

    func scan(store: Store) async {
        guard !AppConfig.demo, !running else { return }
        running = true
        defer { running = false }
        let status = EKEventStore.authorizationStatus(for: .event)
        canAsk = status == .notDetermined
        guard status == .fullAccess else { return }

        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        let cal = Calendar.current
        let pred = events.predicateForEvents(withStart: cal.date(byAdding: .month, value: -3, to: .now)!,
                                             end: cal.date(byAdding: .month, value: 1, to: .now)!, calendars: nil)
        let found = events.events(matching: pred).filter { !$0.isAllDay && !($0.location ?? "").isEmpty && !seen.contains($0.eventIdentifier) }
        var newPast: [Booking] = []
        for e in found.prefix(40) {
            seen.insert(e.eventIdentifier)
            guard let place = await resolve(e) else { continue }
            if e.endDate < .now {
                if !store.visits.contains(where: { $0.place.id == place.id && abs($0.visitDate.timeIntervalSince(e.startDate)) < 36 * 3600 }) {
                    newPast.append(Booking(id: e.eventIdentifier, place: place, date: e.startDate))
                }
            } else {
                if !store.visited(place) { store.setHitList(place, on: true) }
                if let json = try? JSONEncoder().encode(place) {
                    TripNudge.schedule(name: place.name, placeID: place.id, placeJSON: json, after: e.endDate.timeIntervalSinceNow + 3600)
                }
            }
        }
        UserDefaults.standard.set(Array(seen), forKey: Self.seenKey)
        guard !newPast.isEmpty else { return }
        unlogged = (newPast + unlogged).sorted { $0.date > $1.date }
        save()
        await notify(newPast)
    }

    /// After the explainer card: now let iOS ask, then look.
    func connect(store: Store) async {
        canAsk = false
        guard (try? await events.requestFullAccessToEvents()) == true else { return }
        await scan(store: store)
    }

    func done(_ b: Booking) {
        unlogged.removeAll { $0.id == b.id }
        save()
    }

    /// The event's place, if it's somewhere to eat or drink: its map pin when the event has one, else its address text.
    private func resolve(_ e: EKEvent) async -> Place? {
        let text = (e.structuredLocation?.title ?? e.location ?? "").components(separatedBy: "\n").first ?? ""
        guard !text.isEmpty else { return nil }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = text
        req.resultTypes = .pointOfInterest
        if let c = e.structuredLocation?.geoLocation?.coordinate {
            req.region = MKCoordinateRegion(center: c, latitudinalMeters: 500, longitudinalMeters: 500)
        }
        guard let item = (try? await MKLocalSearch(request: req).start().mapItems)?.first,
              let cat = item.pointOfInterestCategory, Self.allowed.contains(cat), !Surprise.isJunk(item.name ?? "") else { return nil }
        return Place(item: item)
    }

    private func notify(_ b: [Booking]) async {
        guard let first = b.first, Notify.enabled(.howWasIt) else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        let c = UNMutableNotificationContent()
        c.title = b.count == 1 ? "You went to \(first.place.name)" : "\(b.count) spots from your calendar"
        let names = b.prefix(2).map(\.place.name).joined(separator: " and ")
        c.body = b.count == 1 ? "On \(first.date.formatted(.dateTime.weekday(.wide).day().month())). How was it? Add it to your map."
                              : "\(names)\(b.count > 2 ? " and more" : "") are waiting to go on your map."
        c.threadIdentifier = "calendar"
        if b.count == 1, let json = try? JSONEncoder().encode(first.place) { c.userInfo = ["place": json.base64EncodedString()] }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "calendar-\(first.id)", content: c, trigger: nil))
    }

    private func save() {
        if let d = try? JSONEncoder().encode(unlogged) { UserDefaults.standard.set(d, forKey: Self.pendingKey) }
    }
}

/// Home: the meals your calendar remembers and you haven't logged.
struct FromCalendarCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?

    var body: some View {
        if watch.canAsk && !watch.askDismissed {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "calendar.badge.clock").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Theme.primary, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Never forget a booking").font(Typo.headline)
                    Text("Chili can spot restaurant and bar bookings in your calendar, then remind you to log them. It all stays on your phone.")
                        .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("Connect calendar") { Task { await watch.connect(store: store) } }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(Theme.primary, in: Capsule())
                        Button("Not now") { withAnimation(.snappy) { watch.askDismissed = true } }
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        } else if !watch.unlogged.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                SectionHeader(title: "From your calendar", action: watch.unlogged.count > 1 ? "\(watch.unlogged.count) to log" : nil)
                VStack(spacing: 0) {
                    ForEach(watch.unlogged.prefix(4)) { b in
                        HStack(spacing: 12) {
                            PlaceThumb(place: b.place, size: CGSize(width: 120, height: 120), corner: 12).frame(width: 48, height: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.place.name).font(Typo.headline).lineLimit(1)
                                Text(b.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                    .font(Typo.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Log it") { logging = b }
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                                .padding(.horizontal, 14).padding(.vertical, 8).background(Theme.primary, in: Capsule())
                            Button { withAnimation(.snappy) { watch.done(b) } } label: {
                                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                                    .frame(width: 30, height: 30)
                            }
                            .accessibilityLabel("Not a visit")
                        }
                        .padding(12)
                        if b.id != watch.unlogged.prefix(4).last?.id { Divider().padding(.leading, 72) }
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .sheet(item: $logging, onDismiss: nil) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.done(b) }
            }
        }
    }
}
