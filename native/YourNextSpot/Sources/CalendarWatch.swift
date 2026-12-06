import SwiftUI
import EventKit
import MapKit
import UserNotifications

// MARK: - Bookings from your calendar, picked up on their own
//
// No "Calendar" button to press: whenever the app opens, Chili reads the last 12 months and the next month of
// every calendar on this iPhone (Apple Calendar, plus Google, Outlook or iCloud accounts added in Settings), on
// the phone, nothing uploaded. It looks at each event's Location (or "Dinner at X" in the title), and only keeps
// it when that names a restaurant, café or bar Apple Maps knows:
// - past ones you haven't logged show on Home as "From your calendar", with one notification to say they're there,
// - upcoming ones go on your hit list, and you get a "how was it?" nudge an hour after the booking ends.
// Each event is looked at once. Ones you hide stay in "Hidden" and can be brought back.

@MainActor
final class CalendarWatch: ObservableObject {
    static let shared = CalendarWatch()

    struct Booking: Identifiable, Codable, Hashable {
        let id: String          // the calendar event
        let place: Place
        let date: Date
        var title: String? = nil   // the event's own name, so you can see why it was picked
    }

    /// Past bookings you haven't logged yet.
    @Published private(set) var unlogged: [Booking] = []
    /// Ones you said weren't visits. Kept so they can be restored.
    @Published private(set) var hidden: [Booking] = []
    /// Calendar never asked yet: Home explains what we'd do with it before iOS asks.
    @Published private(set) var canAsk = false
    @Published private(set) var scanning = false
    @AppStorage("calendar-ask-dismissed") var askDismissed = false

    private let events = EKEventStore()
    private static let seenKey = "calendar-seen", pendingKey = "calendar-unlogged", hiddenKey = "calendar-hidden"
    private static let allowed: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]
    static let monthsBack = 12

    init() {
        let d = UserDefaults.standard
        // v2 matches by name, not just address: look again from scratch with the stricter rule.
        if !d.bool(forKey: "calendar.v2") {
            d.removeObject(forKey: Self.seenKey); d.removeObject(forKey: Self.pendingKey); d.set(true, forKey: "calendar.v2")
        }
        if let x = d.data(forKey: Self.pendingKey), let b = try? JSONDecoder().decode([Booking].self, from: x) { unlogged = b }
        if let x = d.data(forKey: Self.hiddenKey), let b = try? JSONDecoder().decode([Booking].self, from: x) { hidden = b }
    }

    func scan(store: Store) async {
        guard !AppConfig.demo, !scanning else { return }
        scanning = true
        defer { scanning = false }
        let status = EKEventStore.authorizationStatus(for: .event)
        canAsk = status == .notDetermined
        guard status == .fullAccess else { return }

        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        let cal = Calendar.current
        let pred = events.predicateForEvents(withStart: cal.date(byAdding: .month, value: -Self.monthsBack, to: .now)!,
                                             end: cal.date(byAdding: .month, value: 1, to: .now)!, calendars: nil)
        // Newest first; Apple Maps lets us look up about 50 places a minute, so a big calendar is read over a few opens.
        let found = events.events(matching: pred)
            .filter { !$0.isAllDay && !seen.contains($0.eventIdentifier) && (!($0.location ?? "").isEmpty || Self.placeInTitle($0.title) != nil) }
            .sorted { $0.startDate > $1.startDate }
        var newPast: [Booking] = []
        for e in found.prefix(45) {
            seen.insert(e.eventIdentifier)
            guard let place = await resolve(e) else { continue }
            if e.endDate < .now {
                let logged = store.visits.contains { $0.place.id == place.id && abs($0.visitDate.timeIntervalSince(e.startDate)) < 36 * 3600 }
                if !logged { newPast.append(Booking(id: e.eventIdentifier, place: place, date: e.startDate, title: e.title)) }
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

    /// Logged: gone for good.
    func done(_ b: Booking) {
        unlogged.removeAll { $0.id == b.id }
        save()
    }

    /// "Not a visit": moves to Hidden, where it can be restored.
    func hide(_ b: Booking) {
        unlogged.removeAll { $0.id == b.id }
        hidden.removeAll { $0.id == b.id }
        hidden.insert(b, at: 0)
        save()
    }

    func restore(_ b: Booking) {
        hidden.removeAll { $0.id == b.id }
        unlogged = (unlogged + [b]).sorted { $0.date > $1.date }
        save()
    }

    /// "Dinner at Burnt Ends", "Drinks @ Atlas" → the place's name.
    static func placeInTitle(_ title: String?) -> String? {
        guard let t = title else { return nil }
        for sep in [" @ ", "@", " at "] {
            if let r = t.range(of: sep, options: [.caseInsensitive, .backwards]) {
                let name = t[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count >= 3 { return name }
            }
        }
        return nil
    }

    /// The event's place, if it names somewhere to eat or drink. The match has to share the name: an address alone
    /// isn't enough (a building can hold a karaoke bar, a gym and a dentist).
    private func resolve(_ e: EKEvent) async -> Place? {
        let loc = (e.structuredLocation?.title ?? e.location ?? "").components(separatedBy: "\n").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        let fromTitle = Self.placeInTitle(e.title)
        for query in [loc, fromTitle ?? ""] where !query.isEmpty {
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = query
            req.resultTypes = .pointOfInterest
            if let c = e.structuredLocation?.geoLocation?.coordinate {
                req.region = MKCoordinateRegion(center: c, latitudinalMeters: 800, longitudinalMeters: 800)
            }
            guard let items = try? await MKLocalSearch(request: req).start().mapItems else { continue }
            for item in items.prefix(5) {
                guard let name = item.name, let cat = item.pointOfInterestCategory, Self.allowed.contains(cat), !Surprise.isJunk(name) else { continue }
                let sim = max(HistoryImport.similarity(query, name), HistoryImport.similarity(name, query))
                if sim >= 0.6 { return Place(item: item) }
            }
        }
        return nil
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
        let d = UserDefaults.standard
        if let x = try? JSONEncoder().encode(unlogged) { d.set(x, forKey: Self.pendingKey) }
        if let x = try? JSONEncoder().encode(hidden) { d.set(x, forKey: Self.hiddenKey) }
    }
}

/// Home: the meals your calendar remembers and you haven't logged.
struct FromCalendarCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?
    @State private var showAll = false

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
                Button { showAll = true } label: {
                    SectionHeader(title: "From your calendar", action: watch.unlogged.count > 1 ? "\(watch.unlogged.count) to log ›" : "See all ›")
                }
                .buttonStyle(.plain)
                VStack(spacing: 0) {
                    ForEach(watch.unlogged.prefix(4)) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(.snappy) { watch.hide(b) } })
                        if b.id != watch.unlogged.prefix(4).last?.id { Divider().padding(.leading, 72) }
                    }
                    if watch.unlogged.count > 4 {
                        Divider()
                        Button { showAll = true } label: {
                            Text("See all \(watch.unlogged.count)").font(Typo.headline).foregroundStyle(Theme.primaryText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .sheet(item: $logging, onDismiss: nil) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.done(b) }
            }
            .sheet(isPresented: $showAll) { CalendarFindsView() }
        }
    }
}

struct CalendarBookingRow: View {
    let booking: CalendarWatch.Booking
    var log: () -> Void
    var hide: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            PlaceThumb(place: booking.place, size: CGSize(width: 120, height: 120), corner: 12).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(booking.place.name).font(Typo.headline).lineLimit(1)
                Text(subtitle).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button("Log it", action: log)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                .padding(.horizontal, 14).padding(.vertical, 8).background(Theme.primary, in: Capsule())
                .buttonStyle(.plain)
            Button(action: hide) {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not a visit")
        }
        .padding(12)
    }
    private var subtitle: String {
        let d = booking.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty { return "\(d) · \(t)" }
        return d
    }
}

/// Everything the calendar found: to log, and the ones you hid (with Restore).
struct CalendarFindsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if watch.unlogged.isEmpty {
                        Text(watch.scanning ? "Looking through your calendar…" : "Nothing left to log.").font(Typo.secondary).foregroundStyle(.secondary)
                    }
                    ForEach(watch.unlogged) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(.snappy) { watch.hide(b) } })
                            .listRowInsets(EdgeInsets()).listRowBackground(Theme.card)
                    }
                } header: { Text("To log").textCase(nil) }

                if !watch.hidden.isEmpty {
                    Section {
                        ForEach(watch.hidden) { b in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.place.name).font(Typo.body).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(b.date.formatted(.dateTime.day().month(.abbreviated).year())).font(Typo.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") { withAnimation(.snappy) { watch.restore(b) } }
                                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.primaryText).buttonStyle(.plain)
                            }
                            .listRowBackground(Theme.card)
                        }
                    } header: { Text("Hidden").textCase(nil) }
                }

                Section {} footer: {
                    Text("Chili reads the last \(CalendarWatch.monthsBack) months of every calendar on this iPhone: Apple Calendar, plus any Google, Outlook or iCloud account added in Settings > Apps > Calendar > Calendar Accounts. It keeps events whose Location (or a title like \"Dinner at Burnt Ends\") is a restaurant, café or bar on Apple Maps. Nothing leaves your phone. Big calendars are read a bit more each time you open Chili.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await watch.scan(store: store) }
            .sheet(item: $logging) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.done(b) }
            }
        }
    }
}

/// Profile: a way back to the calendar finds, including hidden ones, even when Home has none to show.
struct CalendarFindsRow: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var open = false
    var body: some View {
        if !watch.unlogged.isEmpty || !watch.hidden.isEmpty {
            Button { open = true } label: {
                HStack {
                    Label("From your calendar", systemImage: "calendar").foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(watch.unlogged.count) to log").foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $open) { CalendarFindsView() }
        }
    }
}
