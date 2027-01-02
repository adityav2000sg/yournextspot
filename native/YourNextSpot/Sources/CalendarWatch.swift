import SwiftUI
import EventKit
import MapKit
import UserNotifications
import CryptoKit

// MARK: - Bookings from your calendar, picked up on their own
//
// No "Calendar" button to press: whenever the app opens, Chili reads back as far as you chose (1 year unless you
// change it) and a month ahead, in every calendar on this iPhone (Apple Calendar, plus Google, Outlook or iCloud
// accounts added in Settings). All on the phone, nothing uploaded. An event counts only when its title ("Dinner at
// X", "Reservation: X", "X reservation") or its Location names a restaurant, café or bar on Apple Maps, by name:
// - past ones you haven't logged show on Home as "From your calendar", with one notification to say they're there,
// - upcoming ones stay on this phone (your hit list is saved to your account, and a friend who wants to go to the same
//   place is told), with a note two hours before if there's something to add (TableTonight), and one
//   "How was it?" an hour after the booking ends, or the next morning when that's late.
// Each event is looked at once. Ones you hide stay in "Hidden" and can be brought back.
// Apple Maps allows about 50 searches a minute, so the scan paces itself, remembers each search, and keeps going
// in the background of the app (not tied to any screen). A throttled search is retried later, never counted as "no".

@MainActor
final class CalendarWatch: ObservableObject {
    static let shared = CalendarWatch()

    struct Booking: Identifiable, Codable, Hashable {
        let id: String          // the calendar event
        let place: Place
        let date: Date
        var title: String? = nil   // the event's own name, so you can see why it was picked
        /// The same booking on any phone: a hash of the calendar's own id for the event and its start time.
        /// "Not a visit" is kept on your account under this, so every phone hides it.
        var sync: String? = nil
        /// The time zone it was written in: lunch in Singapore is still lunch on a phone in Dubai.
        var zone: String? = nil
        /// The calendar it's in, by the name you gave it, and the account it belongs to: "Work (Google)".
        var calendar: String? = nil
        /// Where Chili found it, in words.
        var source: String {
            if id.hasPrefix("table-") { return String(localized: "You booked it in Chili") }
            // One that's simply called Calendar says nothing twice.
            if let c = calendar, c.caseInsensitiveCompare("Calendar") != .orderedSame { return String(localized: "From your calendar “\(c)”") }
            return String(localized: "From your calendar")
        }
        /// The day and time it was there, on this phone's clock. What's shown and logged; `date` is the instant.
        var when: Date { EventWords.asWritten(date, zone: zone) }
        /// "Lunch with Sam" was lunch, whatever the clock says. Nil when the title names no meal.
        var said: String? {
            guard let i = EventWords.meal(title, at: place.name) else { return nil }
            // Cafés and bars go by the time of day, and a café's breakfast can be at any hour of the morning.
            return place.experience == .restaurant || i > 1 ? place.experience.moments[i] : nil
        }
        var moment: String { said ?? place.experience.moment(at: when) }
    }

    /// Past bookings you haven't logged yet.
    @Published private(set) var unlogged: [Booking] = []
    #if DEBUG
    /// Screenshots: -demo -lastNight puts last night's dinner at a demo place in "to log".
    func seedDemo(_ p: Place) {
        let d = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: .now.addingTimeInterval(-86400)) ?? .now
        unlogged = [Booking(id: "demo-last-night", place: p, date: d, title: "Dinner", calendar: "Personal (iCloud)")]
    }
    /// Screenshots: -demo -pending N puts these in "to log" (not saved).
    func seedDemo(_ bookings: [Booking]) { unlogged = bookings.sorted { $0.date > $1.date } }
    #endif
    /// Ones you said weren't visits. Kept so they can be restored.
    @Published private(set) var hidden: [Booking] = []
    /// Ones you've logged. If the visit is deleted later, the booking goes back to "to log".
    @Published private(set) var logged: [Booking] = []
    /// The booking whose place page you opened to check it ("Check" on its photo). Logging that place from there
    /// takes the booking's date, not today's, so the booking clears.
    @Published var checking: Booking? { didSet { checkedAt = checking == nil ? nil : .now } }
    private var checkedAt: Date?
    /// The booking being checked for this place, if it was picked in the last quarter of an hour.
    func checkingDate(for place: Place) -> Date? {
        guard let b = checking, b.place.id == place.id, let t = checkedAt, Date.now.timeIntervalSince(t) < 15 * 60 else { return nil }
        return b.when
    }
    /// The meal a visit from the calendar was, when it's this booking being logged. Nil: go by the time of day.
    func moment(for place: Place, on day: Date) -> String? {
        (unlogged + logged + hidden).first { $0.place.id == place.id && abs($0.when.timeIntervalSince(day)) < 60 }?.moment
    }
    /// Calendar never asked yet: Home explains what we'd do with it before iOS asks.
    @Published private(set) var canAsk = false
    @Published private(set) var scanning = false
    /// Progress through the chosen range: events checked of all the candidate events in it.
    @Published private(set) var checked = 0
    @Published private(set) var total = 0
    /// Every entry in the range that has been, newest first, and how many of those have been read back through.
    @Published private(set) var entries = 0
    @Published private(set) var entriesRead = 0
    /// The day it has read back to. Nil when it isn't reading.
    @Published private(set) var reading: Date?
    /// The newest find of this run, to show as it comes.
    @Published private(set) var found: Booking?
    private var pastDays: [Date] = []
    private func read(to day: Date?) {
        reading = day
        guard let day else { entriesRead = entries; return }
        // Newest first: how many are at or after this one.
        var lo = 0, hi = pastDays.count
        while lo < hi { let mid = (lo + hi) / 2; if pastDays[mid] >= day { lo = mid + 1 } else { hi = mid } }
        entriesRead = max(entriesRead, lo)
    }
    #if DEBUG
    /// Screenshots: -demo -scanDemo reads a made-up year back, one find now and then.
    func demoScan(_ finds: [Booking]) {
        let cal = Calendar.current
        scanning = true; entries = 936; entriesRead = 0; unlogged = []; searchesLeft = 240
        Task { @MainActor in
            for d in 0..<365 {
                guard let day = cal.date(byAdding: .day, value: -d, to: .now) else { break }
                reading = day; entriesRead = d * 936 / 365; searchesLeft = 240 - d * 240 / 365
                if let f = finds.first(where: { cal.isDate($0.date, inSameDayAs: day) }) { found = f; unlogged = (unlogged + [f]).sorted { $0.date > $1.date } }
                try? await Task.sleep(for: .milliseconds(80))
            }
            entriesRead = entries; reading = nil; searchesLeft = 0; scanning = false
        }
    }
    #endif

    /// Apple Maps searches still to do (each distinct place text once).
    @Published private(set) var searchesLeft = 0

    /// How far back to look, chosen in the calendar sheet. Widening it scans the newly added stretch.
    @Published var monthsBack: Int = UserDefaults.standard.object(forKey: "calendar-months-back") as? Int ?? 12 {
        didSet {
            UserDefaults.standard.set(monthsBack, forKey: "calendar-months-back")
            if let store = lastStore { start(store: store) }
        }
    }
    static let ranges: [(months: Int, label: String)] = [(3, String(localized: "3 months")), (6, String(localized: "6 months")), (12, String(localized: "1 year")), (24, String(localized: "2 years")), (36, String(localized: "3 years")), (60, String(localized: "5 years"))]
    var rangeLabel: String { Self.ranges.first { $0.months == monthsBack }?.label ?? String(localized: "1 year") }
    /// What it reads, as a whole sentence for the range picked.
    var rangeLine: String {
        let months = Self.ranges.contains { $0.months == monthsBack } ? FreeRules.monthsBack(monthsBack) : 12
        return months < 12
            ? String(localized: "Chili reads the last \(months) months of every calendar on this iPhone: Apple Calendar, plus any Google, Outlook or iCloud account added in Settings > Apps > Calendar > Calendar Accounts.")
            : String(localized: "Chili reads the last \(months / 12) years of every calendar on this iPhone: Apple Calendar, plus any Google, Outlook or iCloud account added in Settings > Apps > Calendar > Calendar Accounts.")
    }

    /// Minutes left at about 45 searches a minute.
    var minutesLeft: Int { searchesLeft == 0 ? 0 : max(1, Int((Double(searchesLeft) / 45).rounded(.up))) }

    @AppStorage("calendar-ask-dismissed") var askDismissed = false

    private let events = EKEventStore()
    private var task: Task<Void, Never>?
    private var runID = UUID()
    private weak var lastStore: Store?
    private static let seenKey = "calendar-seen", pendingKey = "calendar-unlogged", hiddenKey = "calendar-hidden", loggedKey = "calendar-logged", cacheKey = "calendar-search-cache"
    private static let allowed: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]
    /// Search text → the place it named (nil: searched, not a food or drink place).
    private var cache: [String: Place?] = [:]

    // What your account remembers you hid (keys only), and hides or restores not sent yet. Per account.
    private static let accountKey = "calendar-account-hidden", queuedKey = "calendar-hides-queued"
    private var accountHidden = Set(UserDefaults.standard.stringArray(forKey: "calendar-account-hidden") ?? [])
    private var queued = (UserDefaults.standard.dictionary(forKey: "calendar-hides-queued") as? [String: Bool]) ?? [:]

    init() {
        let d = UserDefaults.standard
        // v2 matches by name, not just address: look again from scratch with the stricter rule.
        if !d.bool(forKey: "calendar.v2") {
            d.removeObject(forKey: Self.seenKey); d.removeObject(forKey: Self.pendingKey); d.set(true, forKey: "calendar.v2")
        }
        // v3 reads titles like "Zuma 8pm", notes and booking links too, and wants the whole name: old events get one more look.
        // What's waiting, hidden or logged stays as it is.
        if !d.bool(forKey: "calendar.v3") { d.removeObject(forKey: Self.seenKey); d.removeObject(forKey: Self.cacheKey); d.set(true, forKey: "calendar.v3") }
        if let x = d.data(forKey: Self.pendingKey), let b = try? JSONDecoder().decode([Booking].self, from: x) { unlogged = b }
        if let x = d.data(forKey: Self.hiddenKey), let b = try? JSONDecoder().decode([Booking].self, from: x) { hidden = b }
        if let x = d.data(forKey: Self.loggedKey), let b = try? JSONDecoder().decode([Booking].self, from: x) { logged = b }
        if let x = d.data(forKey: Self.cacheKey), let c = try? JSONDecoder().decode([String: Place?].self, from: x) { cache = c }
    }

    /// Starts (or restarts, after the range changes) the scan. It belongs to the app, not to a screen.
    func start(store: Store) {
        lastStore = store
        task?.cancel()
        task = Task { await run(store: store) }
    }

    /// Kept for callers that just want "look now".
    func scan(store: Store) async {
        #if APPCLIP
        return
        #endif
        if task == nil || !scanning { start(store: store) }
    }

    // MARK: Which events

    private struct Candidate {
        let event: EKEvent
        /// The event, or for a repeating one this occurrence of it (every occurrence shares one event id).
        let id: String
        let queries: [(text: String, name: String, region: MKCoordinateRegion?)]
        /// Booking.sync: the same on every phone (this phone's event id isn't).
        var sync: String? {
            guard let ext = event.calendarItemExternalIdentifier, !ext.isEmpty else { return nil }
            let raw = "\(ext)@\(Int(event.startDate.timeIntervalSince1970))"
            return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Reads the calendar off the main thread: years of events can take a moment, and the app shouldn't stutter.
    nonisolated private static func fetch(_ store: EKEventStore, monthsBack: Int) -> [EKEvent] {
        let cal = Calendar.current
        let end = cal.date(byAdding: .month, value: 1, to: .now)!
        var from = cal.date(byAdding: .month, value: -monthsBack, to: .now)!
        var all: [EKEvent] = []
        // EventKit only searches up to 4 years per query: go a year at a time.
        while from < end {
            let to = min(cal.date(byAdding: .year, value: 1, to: from)!, end)
            all += store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            from = to
        }
        return all
    }

    /// `ruledOut`: events that name nowhere to eat or drink, so one found by an older build stops waiting.
    private func candidates() async -> (all: [Candidate], ruledOut: Set<String>) {
        let ek = events, months = FreeRules.monthsBack(monthsBack)
        let all = await Task.detached(priority: .utility) { CalendarWatch.fetch(ek, monthsBack: months) }.value
        pastDays = all.map(\.startDate).filter { $0 < .now }.sorted(by: >)
        entries = pastDays.count
        // A repeating event (a standing Friday lunch) is one event with many occurrences. Keep its latest past one
        // and its next upcoming one, each under its own id, so a new week's lunch shows up without flooding the list.
        var latestPast: [String: EKEvent] = [:], nextUp: [String: EKEvent] = [:], single: [String: EKEvent] = [:]
        for e in all where Self.worthChecking(e) {
            guard let eid = e.eventIdentifier else { continue }
            if !e.hasRecurrenceRules {
                if single[eid] == nil { single[eid] = e }
            } else if e.endDate < .now {
                if latestPast[eid].map({ $0.startDate < e.startDate }) ?? true { latestPast[eid] = e }
            } else if nextUp[eid].map({ $0.startDate > e.startDate }) ?? true {
                nextUp[eid] = e
            }
        }
        let kept: [(String, EKEvent)] = single.map { ($0.key, $0.value) }
            + (Array(latestPast.values) + Array(nextUp.values)).map { e in ("\(e.eventIdentifier ?? "")@\(Int(e.startDate.timeIntervalSince1970))", e) }
        var out: [Candidate] = [], ruledOut = Set<String>()
        for (id, e) in kept.sorted(by: { $0.1.startDate > $1.1.startDate }) {
            let q = Self.queries(for: e)
            if q.isEmpty { ruledOut.insert(id) } else { out.append(Candidate(event: e, id: id, queries: q)) }
        }
        return (out, ruledOut)
    }

    private static let onlineHints = ["zoom.us", "zoom", "meet.google", "google meet", "teams.microsoft", "microsoft teams", "webex", "http://", "https://", "facetime", "skype", "whereby"]

    private static func worthChecking(_ e: EKEvent) -> Bool {
        if e.isAllDay || e.status == .canceled { return false }
        if e.calendar?.type == .birthday { return false }
        if let me = e.attendees?.first(where: \.isCurrentUser), me.participantStatus == .declined { return false }
        let loc = (e.location ?? "").lowercased()
        // A booking site's link in Location is a table, not a video call.
        if onlineHints.contains(where: { loc.contains($0) }) { return !PlainBooking.names(inNotes: e.notes, link: "\(loc) \(e.url?.absoluteString ?? "")").isEmpty }
        return true
    }

    /// What to look up for an event, most specific first. Each must match the Apple Maps result by `name`.
    /// None: the title says it wasn't a meal or a drink (EventWords), or nothing in it names a place.
    private static func queries(for e: EKEvent) -> [(text: String, name: String, region: MKCoordinateRegion?)] {
        let region = e.structuredLocation?.geoLocation.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 800, longitudinalMeters: 800) }
        var loc = ((e.structuredLocation?.title ?? e.location ?? "").components(separatedBy: "\n").first ?? "")
            .trimmingCharacters(in: .whitespaces)
        let link = loc.lowercased().contains("http") ? loc : ""
        if !link.isEmpty { loc = "" }
        let entry = EventWords.Entry(title: e.title, location: loc, pinned: region != nil, notes: e.notes, link: "\(link) \(e.url?.absoluteString ?? "")")
        var out: [(String, String, MKCoordinateRegion?)] = []
        for n in EventWords.names(entry, isSomebody: { isSomebody($0, e) }) {
            // "Dinner at X" with an address in Location: the address narrows the search.
            if !n.isLocation, !loc.isEmpty, !NameMatch.same(loc, n.name), region == nil { out.append(("\(n.name), \(loc)", n.name, nil)) }
            out.append((n.name, n.name, region))
        }
        return Array(out.prefix(4))
    }

    /// "Dinner Ben": who it's with, going by the guests on the event and everyone you've logged a visit with.
    private static func isSomebody(_ name: String, _ e: EKEvent) -> Bool {
        let first = Set(((e.attendees ?? []).compactMap(\.name) + Store.shared.visits.flatMap(\.with)).compactMap { NameMatch.words($0).first })
        return NameMatch.words(name).allSatisfy(first.contains)
    }

    /// The event says this place's whole name. One word in common put the wrong place on the list.
    private static func names(_ said: String, _ p: Place) -> Bool { NameMatch.same(said, p.name, area: [p.city, p.area]) }

    // MARK: The scan

    #if DEBUG && !APPCLIP
    /// Tests, on a simulator with an empty calendar: -demo -calendarCheck writes a few untidy made-up entries, then reads them
    /// the way a real calendar is read, Apple Maps included.
    private func seedCalendar() async {
        guard (try? await events.requestFullAccessToEvents()) == true, let cal = events.defaultCalendarForNewEvents else { return }
        for (n, title, notes) in [(9, "Burnt Ends 8pm", ""), (12, "Catch up", "Your reservation at Zuma is confirmed"), (15, "Dinner with Wilhelmina", ""),
                                  (18, "Dinner Grandpa", ""), (21, "Dentist 9am", ""), (24, "Team sync", "Join https://zoom.us/j/1"),
                                  (27, "Study Corp Finance @ library", ""), (30, "Gym at Zuma", ""), (33, "Lunch with Sam at Burnt Ends", "")] {
            let e = EKEvent(eventStore: events)
            e.title = title; e.notes = notes; e.calendar = cal
            e.startDate = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: .now.addingTimeInterval(-86400 * Double(n))) ?? .now
            e.endDate = e.startDate.addingTimeInterval(7200)
            try? events.save(e, span: .thisEvent)
        }
    }
    #elseif DEBUG
    private func seedCalendar() async {}
    #endif

    private enum Lookup { case place(Place), none, retryLater }

    private func run(store: Store) async {
        #if DEBUG
        let checking = Launch.has("-calendarCheck")
        if Launch.once("-calendarCheck") { await seedCalendar() }
        #else
        let checking = false
        #endif
        guard !AppConfig.demo || checking else { return }
        let status = EKEventStore.authorizationStatus(for: .event)
        // Only for who may connect it: nobody else is asked, and an iPhone that said yes isn't read any more.
        canAsk = status == .notDetermined && FreeRules.calendar
        guard status == .fullAccess else { return }
        guard FreeRules.calendar else { TableTonight.keep([]); return }
        let me = UUID()
        runID = me
        scanning = true
        entriesRead = 0; found = nil
        defer { if runID == me { scanning = false; reading = nil } }

        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        let (all, ruledOut) = await candidates()
        guard runID == me, !Task.isCancelled else { return }
        // Found by an older build, and never a visit: "Study Corp Finance @ library". What you logged or hid stays.
        if unlogged.contains(where: { ruledOut.contains($0.id) }) { unlogged.removeAll { ruledOut.contains($0.id) }; save() }
        reconcile(store: store)
        sweep(store: store)
        // Line up with your account: bookings found before this build get their phone-independent key, hides made
        // on this phone go up, and ones you hid (or brought back) on another phone follow here.
        backfillSync(from: all)
        await pushHides()
        await pullHides()
        guard runID == me, !Task.isCancelled else { return }
        // Events already checked are matched again from the remembered searches (no new Apple Maps calls), so a
        // booking that slipped out of every list (an older build dropped it on Cancel) comes back.
        var recovered: [Booking] = []
        for c in all where seen.contains(c.id) {
            for q in c.queries {
                guard let hit = cache[Self.cacheKey(q.text, q.region)] else { continue }
                if let p = hit, Self.names(q.name, p) { handle(c, p, store: store, newPast: &recovered, quiet: true); break }
            }
        }
        if !recovered.isEmpty { unlogged = (recovered + unlogged).sorted { $0.date > $1.date }; save() }
        TableTonight.keep(Set(all.map(\.id)))
        total = all.count
        var todo = all.filter { !seen.contains($0.id) }
        checked = total - todo.count
        updateSearchesLeft(todo)

        var newPast: [Booking] = []
        var lastSearch = Date.distantPast
        var strikes = 0
        while !todo.isEmpty, !Task.isCancelled {
            let c = todo.removeFirst()
            read(to: c.event.startDate)
            var found: Place?
            var retry = false
            for q in c.queries {
                let key = Self.cacheKey(q.text, q.region)
                if let hit = cache[key] {
                    if let p = hit, Self.names(q.name, p) { found = p; break }
                    continue
                }
                // Pace: about 45 searches a minute.
                let wait = 1.35 - Date.now.timeIntervalSince(lastSearch)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                lastSearch = .now
                switch await lookup(q.text, name: q.name, region: q.region) {
                case .place(let p): cache[key] = .some(p); found = p
                case .none: cache[key] = .some(nil)
                case .retryLater: retry = true
                }
                if found != nil || retry { break }
            }
            if retry {
                // Throttled or offline: don't count this event as checked. Wait a minute, then carry on; after five
                // misses in a row, stop for now (the next app open picks up where this left off).
                strikes += 1
                persist(seen: seen)
                flush(&newPast)
                if strikes >= 5 { break }
                todo.insert(c, at: 0)
                try? await Task.sleep(for: .seconds(60))
                continue
            }
            strikes = 0
            seen.insert(c.id)
            checked += 1
            updateSearchesLeft(todo)
            if let place = found { handle(c, place, store: store, newPast: &newPast) }
            if !newPast.isEmpty { flush(&newPast) }
            if checked % 20 == 0 { persist(seen: seen) }
        }
        if todo.isEmpty { read(to: nil) }
        persist(seen: seen)
        flush(&newPast, notifyNow: true)
    }

    private func handle(_ c: Candidate, _ place: Place, store: Store, newPast: inout [Booking], quiet: Bool = false) {
        let e = c.event
        if e.endDate < .now {
            let b = Booking(id: c.id, place: place, date: e.startDate, title: e.title, sync: c.sync, zone: e.timeZone?.identifier, calendar: Self.name(of: e.calendar))
            let known = unlogged.contains { $0.id == b.id } || hidden.contains { $0.id == b.id } || logged.contains { $0.id == b.id }
                || newPast.contains { $0.id == b.id }
                // The table was booked through Chili and is here already.
                || (unlogged + hidden).contains { $0.id.hasPrefix("table-") && Self.same($0, b) }
            guard !known else { return }
            if Self.isLogged(b, in: store) { logged.insert(b, at: 0); save() }
            else if let k = b.sync, accountHidden.contains(k) { hidden.insert(b, at: 0); save() }   // hidden on another phone
            else { newPast.append(b); if !quiet { found = b } }
        } else {
            TableTonight.plan(place, booking: c.id, event: e.eventIdentifier ?? "", start: e.startDate, end: e.endDate)
            guard !quiet else { return }
            TableTonight.ask(place, booking: c.id, start: e.startDate, end: e.endDate)
        }
    }

    private var foundThisRun: [Booking] = []

    /// Show finds as they come; one notification at the end of a run.
    private func flush(_ newPast: inout [Booking], notifyNow: Bool = false) {
        if !newPast.isEmpty {
            unlogged = (newPast + unlogged).sorted { $0.date > $1.date }
            foundThisRun += newPast
            newPast = []
            save()
        }
        if notifyNow, !foundThisRun.isEmpty {
            let b = foundThisRun
            foundThisRun = []
            Task { await notify(b) }
        }
    }

    private func updateSearchesLeft(_ todo: [Candidate]) {
        var keys = Set<String>()
        for c in todo {
            // Count the first search each event would need that isn't remembered yet.
            if let q = c.queries.first(where: { cache[Self.cacheKey($0.text, $0.region)] == nil }) { keys.insert(Self.cacheKey(q.text, q.region)) }
        }
        searchesLeft = keys.count
    }

    private static func cacheKey(_ text: String, _ region: MKCoordinateRegion?) -> String {
        let t = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard let r = region else { return t }
        return "\(t)|\((r.center.latitude * 100).rounded() / 100),\((r.center.longitude * 100).rounded() / 100)"
    }

    private func lookup(_ text: String, name: String, region: MKCoordinateRegion?) async -> Lookup {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = text
        req.resultTypes = .pointOfInterest
        if let region { req.region = region }
        do {
            let items = try await MKLocalSearch(request: req).start().mapItems
            for item in items.prefix(5) {
                guard let n = item.name, let cat = item.pointOfInterestCategory, Self.allowed.contains(cat) || (cat == .foodMarket && KindHints.serves(n)), !Surprise.isJunk(n) else { continue }
                let p = Place(item: item)
                if Self.names(name, p) { return .place(p) }
            }
            return .none
        } catch let error as MKError where error.code == .placemarkNotFound {
            return .none
        } catch {
            return .retryLater   // throttled (loadingThrottled), offline, server trouble
        }
    }

    private func persist(seen: Set<String>) {
        UserDefaults.standard.set(Array(seen), forKey: Self.seenKey)
        if let x = try? JSONEncoder().encode(cache) { UserDefaults.standard.set(x, forKey: Self.cacheKey) }
    }

    /// After the explainer card: now let iOS ask, then look.
    func connect(store: Store) async {
        canAsk = false
        guard FreeRules.calendar else { return }
        #if APPCLIP
        return
        #else
        guard (try? await events.requestFullAccessToEvents()) == true else { return }
        #endif
        start(store: store)
    }

    // MARK: For a trip: read once, when they plan one

    /// `pro`: it comes with Chili Pro, and they haven't got it.
    enum TripAccess { case yes, ask, no, pro }
    /// Write-only counts as no: there's nothing to read.
    static var tripAccess: TripAccess {
        guard FreeRules.calendar else { return .pro }
        #if DEBUG
        if let s = Launch.value("-tripAccess") { return s == "yes" || tripAllowed ? .yes : s == "ask" ? .ask : .no }
        #endif
        switch EKEventStore.authorizationStatus(for: .event) { case .fullAccess: return .yes; case .notDetermined: return .ask; default: return .no }
    }
    #if DEBUG
    private static var tripAllowed = false
    #endif

    func askForTrip() async -> Bool {
        guard FreeRules.calendar else { return false }
        #if APPCLIP
        return false
        #else
        #if DEBUG
        if Launch.has("-tripAccess") { Self.tripAllowed = true; return true }
        #endif
        canAsk = false
        return (try? await events.requestFullAccessToEvents()) == true
        #endif
    }

    /// Everything from a month ago to a year ahead, copied into plain structs. It goes to TripCalendar and nowhere else.
    func tripEvents() async -> [TripEvent] {
        guard FreeRules.calendar else { return [] }
        #if DEBUG && !APPCLIP
        if let s = Launch.value("-tripCalendar") { return TripMadeUp.events(s) }
        #endif
        let ek = events
        return await Task.detached(priority: .userInitiated) {
            let cal = Calendar.current
            let all = ek.events(matching: ek.predicateForEvents(withStart: cal.date(byAdding: .day, value: -30, to: .now)!, end: cal.date(byAdding: .day, value: 400, to: .now)!, calendars: nil))
            return all.compactMap { e -> TripEvent? in
                if e.status == .canceled || e.calendar?.type == .birthday { return nil }
                let me = e.attendees?.first(where: \.isCurrentUser)
                if me?.participantStatus == .declined { return nil }
                // A holiday calendar or a family one: what's in it may be somebody else's.
                let family = ["family", "familia", "rodzin", "shared", "compartid", "partilhad", "compartilhad"].contains { TripCities.fold(e.calendar?.title ?? "").contains($0) }
                let theirs = e.organizer.map { !$0.isCurrentUser } == true && me?.participantStatus != .accepted
                let pin = e.structuredLocation?.geoLocation?.coordinate
                return TripEvent(id: "\(e.eventIdentifier ?? "")@\(Int(e.startDate.timeIntervalSince1970))", title: e.title ?? "", location: e.structuredLocation?.title.map { t in [t, e.location ?? ""].joined(separator: ", ") } ?? e.location ?? "",
                                 notes: String((e.notes ?? "").prefix(600)), start: e.startDate, end: e.endDate, allDay: e.isAllDay, lat: pin?.latitude, lng: pin?.longitude,
                                 shared: family || theirs || e.calendar?.type == .subscription, free: e.availability == .free, repeats: e.hasRecurrenceRules)
            }
        }.value
    }

    /// A visit at this place within a day and a half of the booking.
    static func isLogged(_ b: Booking, in store: Store) -> Bool {
        store.visits.contains { $0.place.id == b.place.id && abs($0.visitDate.timeIntervalSince(b.date)) < 36 * 3600 }
    }

    /// Any booking that now has its visit moves to Logged, wherever the visit was logged from.
    func sweep(store: Store) {
        let done = unlogged.filter { Self.isLogged($0, in: store) }
        guard !done.isEmpty else { return }
        unlogged.removeAll { b in done.contains { $0.id == b.id } }
        logged = done + logged.filter { b in !done.contains { $0.id == b.id } }
        save()
    }

    /// A table booked through Chili that has been: ready to log, unless the calendar already found the same evening.
    func take(_ b: Booking, store: Store) {
        guard !Self.isLogged(b, in: store), !(unlogged + hidden + logged).contains(where: { Self.same($0, b) }) else { return }
        unlogged = (unlogged + [b]).sorted { $0.date > $1.date }
        save()
    }
    private static func same(_ a: Booking, _ b: Booking) -> Bool { a.id == b.id || (a.place.id == b.place.id && abs(a.date.timeIntervalSince(b.date)) < 6 * 3600) }

    /// The log screen closed. Only a saved visit moves the booking to Logged; Cancel leaves it to log.
    func finished(_ b: Booking, store: Store) {
        guard Self.isLogged(b, in: store) else { return }
        unlogged.removeAll { $0.id == b.id }
        logged.removeAll { $0.id == b.id }
        logged.insert(b, at: 0)
        save()
    }

    /// Logged bookings whose visit has since been deleted go back to "to log".
    func reconcile(store: Store) {
        let gone = logged.filter { !Self.isLogged($0, in: store) }
        guard !gone.isEmpty else { return }
        logged.removeAll { b in gone.contains { $0.id == b.id } }
        unlogged = (unlogged + gone).sorted { $0.date > $1.date }
        save()
    }

    /// "Not a visit": moves to Hidden, where it can be restored.
    func hide(_ b: Booking) {
        unlogged.removeAll { $0.id == b.id }
        hidden.removeAll { $0.id == b.id }
        hidden.insert(b, at: 0)
        save()
        if let k = b.sync { queue(k, hide: true) }
    }

    func restore(_ b: Booking) {
        hidden.removeAll { $0.id == b.id }
        unlogged = (unlogged + [b]).sorted { $0.date > $1.date }
        save()
        if let k = b.sync { queue(k, hide: false) }
    }

    // MARK: Hidden bookings live on your account

    private func queue(_ key: String, hide: Bool) {
        queued[key] = hide
        if hide { accountHidden.insert(key) } else { accountHidden.remove(key) }
        persistAccount()
        Task { await pushHides() }
    }

    /// Bookings found before keys existed: fill their key in from this run's events.
    private func backfillSync(from all: [Candidate]) {
        let keys = Dictionary(all.compactMap { c in c.sync.map { (c.id, $0) } }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for i in unlogged.indices where unlogged[i].sync == nil { if let k = keys[unlogged[i].id] { unlogged[i].sync = k; changed = true } }
        for i in logged.indices where logged[i].sync == nil { if let k = keys[logged[i].id] { logged[i].sync = k; changed = true } }
        for i in hidden.indices where hidden[i].sync == nil {
            guard let k = keys[hidden[i].id] else { continue }
            hidden[i].sync = k
            changed = true
            // Hidden on this phone before your account kept them: send it up.
            if !accountHidden.contains(k), queued[k] == nil { queued[k] = true; accountHidden.insert(k) }
        }
        // And the time zone, for the ones found before it was kept.
        let zones = Dictionary(all.compactMap { c in c.event.timeZone.map { (c.id, $0.identifier) } }, uniquingKeysWith: { a, _ in a })
        for i in unlogged.indices where unlogged[i].zone == nil { if let z = zones[unlogged[i].id] { unlogged[i].zone = z; changed = true } }
        for i in logged.indices where logged[i].zone == nil { if let z = zones[logged[i].id] { logged[i].zone = z; changed = true } }
        for i in hidden.indices where hidden[i].zone == nil { if let z = zones[hidden[i].id] { hidden[i].zone = z; changed = true } }
        // And which calendar, for the same reason.
        let names = Dictionary(all.compactMap { c in Self.name(of: c.event.calendar).map { (c.id, $0) } }, uniquingKeysWith: { a, _ in a })
        for i in unlogged.indices { if let n = names[unlogged[i].id], n != unlogged[i].calendar { unlogged[i].calendar = n; changed = true } }
        if changed { save(); persistAccount() }
    }

    /// "Work (Google)". One name when the account adds nothing: a calendar called after its own address.
    static func name(of c: EKCalendar?) -> String? {
        guard let c else { return nil }
        let title = c.title.trimmingCharacters(in: .whitespacesAndNewlines), account = (c.source?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return account.isEmpty ? nil : account }
        return account.isEmpty || account.caseInsensitiveCompare(title) == .orderedSame || c.source?.sourceType == .local ? title : "\(title) (\(account))"
    }

    /// Every calendar these came from, in one line. Nil when none of them says.
    static func sources(_ all: [Booking]) -> String? {
        let names = Set(all.compactMap(\.calendar)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        if names.isEmpty { return nil }
        if names.count == 1, names[0].caseInsensitiveCompare("Calendar") == .orderedSame { return String(localized: "From your calendar") }
        if names.count == 1 { return String(localized: "From your calendar “\(names[0])”") }
        if names.count > 3 { return String(localized: "From \(names.count) of your calendars") }
        return String(localized: "From your calendars \(names.map { "“\($0)”" }.formatted(.list(type: .and)))")
    }

    /// Sends hides and restores made here. Offline or the server busy: they wait for the next run.
    private func pushHides() async {
        guard !AppConfig.demo, API.token != nil else { return }
        for (key, hide) in queued {
            guard let status = try? await API.send(hide ? "PUT" : "DELETE", "/calendar/hidden/\(key)") else { return }
            if status >= 500 || status == 429 || status == 408 { return }
            // Done, or refused for good: either way it's off the list (unless it changed again meanwhile).
            if queued[key] == hide { queued[key] = nil }
        }
        persistAccount()
    }

    /// Takes your account's list. A booking hidden on another phone hides here; one brought back there comes back here.
    private func pullHides() async {
        guard !AppConfig.demo, API.token != nil else { return }
        struct R: Decodable { let keys: [String] }
        guard let r: R = try? await API.call("GET", "/calendar/hidden") else { return }
        let before = accountHidden
        // Changes still waiting to go up win over the account's copy.
        var now = Set(r.keys)
        for (k, hide) in queued { if hide { now.insert(k) } else { now.remove(k) } }
        accountHidden = now
        let hideHere = unlogged.filter { b in b.sync.map { now.contains($0) } ?? false }
        let bringBack = hidden.filter { b in b.sync.map { before.contains($0) && !now.contains($0) } ?? false }
        if !hideHere.isEmpty || !bringBack.isEmpty {
            unlogged.removeAll { b in hideHere.contains { $0.id == b.id } }
            hidden.removeAll { b in bringBack.contains { $0.id == b.id } }
            hidden = hideHere + hidden
            unlogged = (unlogged + bringBack).sorted { $0.date > $1.date }
            save()
        }
        persistAccount()
    }

    private func persistAccount() {
        UserDefaults.standard.set(Array(accountHidden), forKey: Self.accountKey)
        UserDefaults.standard.set(queued, forKey: Self.queuedKey)
    }

    /// Sign-out or another account: the account's list was theirs. What this phone hid stays hidden here.
    func forgetAccount() {
        accountHidden = []
        queued = [:]
        persistAccount()
    }

    private func notify(_ b: [Booking]) async {
        // Still in onboarding: the finds are on screen as they come, and notifications are asked after the first log.
        guard let first = b.first, NudgeBook.may(.howWasIt), UserDefaults.standard.bool(forKey: "onboarded") else { return }
        // With Chili open they're on the page already, and the question about notifications has its own moment, after a log.
        guard UIApplication.shared.applicationState != .active else { return }
        let c = UNMutableNotificationContent()
        c.title = b.count == 1 ? String(localized: "You went to \(first.place.name)") : String(localized: "\(b.count) spots from your calendar")
        let second = b[min(1, b.count - 1)].place.name
        c.body = b.count == 1 ? String(localized: "On \(first.when.dayWords). How was it? Add it to your map.")
                              : b.count > 2 ? String(localized: "\(first.place.name) and \(second) and more are waiting to go on your map.")
                              : String(localized: "\(first.place.name) and \(second) are waiting to go on your map.")
        c.threadIdentifier = "calendar"
        // One booking: tapping opens its log screen on the booking's date. Several: the calendar list.
        c.userInfo = ["kind": "calendar"]
        if b.count == 1, let json = try? JSONEncoder().encode(first.place) {
            c.userInfo = ["kind": "calendar", "place": json.base64EncodedString(), "date": first.when.timeIntervalSince1970, "booking": first.id]
            c.categoryIdentifier = TripNudge.category   // one booking: rate it straight from the banner
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "calendar-\(first.id)", content: c, trigger: nil))
    }

    private func save() {
        let d = UserDefaults.standard
        if let x = try? JSONEncoder().encode(unlogged) { d.set(x, forKey: Self.pendingKey) }
        if let x = try? JSONEncoder().encode(hidden) { d.set(x, forKey: Self.hiddenKey) }
        if let x = try? JSONEncoder().encode(logged) { d.set(x, forKey: Self.loggedKey) }
    }
}

struct CalendarBookingRow: View {
    let booking: CalendarWatch.Booking
    var log: () -> Void
    var hide: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        Group {
            if size.isAccessibilitySize {
                // Large text: the name keeps the whole width, and Log it sits under it.
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) { words; Spacer(minLength: 0); no }
                    EmberButton(title: String(localized: "Log it"), height: 44, action: log)
                }
            } else {
                HStack(spacing: 12) {
                    PlaceThumb(place: booking.place, size: CGSize(width: 120, height: 120), corner: 12).frame(width: 48, height: 48)
                    words
                    Spacer(minLength: 0)
                    EmberButton(title: String(localized: "Log it"), height: 44, action: log).fixedSize()
                    no
                }
            }
        }
        .padding(12)
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(booking.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            Text(subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var no: some View { IconCircle(icon: "xmark", label: String(localized: "Not a visit"), size: 32, action: hide) }
    private var subtitle: String {
        let d = booking.when.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty { return "\(d), \(t)" }
        return d
    }
}

/// Everything the calendar found: to log, logged, and the ones you hid (with Restore), all searchable, so a booking
/// you only remember months later is still one search away.
struct CalendarFindsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?
    @State private var query = ""

    private func matching(_ list: [CalendarWatch.Booking]) -> [CalendarWatch.Booking] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { b in
            [b.place.name, b.place.area, b.place.city, b.title ?? "", b.when.formatted(.dateTime.day().month(.wide).year())]
                .contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let toLog = matching(watch.unlogged)
                    if toLog.isEmpty {
                        Text(!query.isEmpty ? "No match to log." : watch.scanning ? "Looking through your calendar…" : "Nothing left to log.")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    ForEach(toLog) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(Weight.settle) { watch.hide(b) } })
                            .listRowInsets(EdgeInsets()).listRowBackground(emberRow)
                    }
                } header: { Text("To log").textCase(nil) }

                if !matching(watch.logged).isEmpty {
                    Section {
                        ForEach(matching(watch.logged)) { b in
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Ember.mark)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(b.place.name).font(Typo.body).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                                    Text(b.when.formatted(.dateTime.day().month(.abbreviated).year())).font(Typo.secondary).foregroundStyle(Ember.ink2)
                                }
                                Spacer()
                            }
                            .listRowBackground(emberRow)
                        }
                    } header: { Text("Logged").textCase(nil) } footer: {
                        Text("Delete one of these visits and its booking comes back to log.")
                    }
                }

                if !matching(watch.hidden).isEmpty {
                    Section {
                        ForEach(matching(watch.hidden)) { b in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(b.place.name).font(Typo.body).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                                    Text(b.when.formatted(.dateTime.day().month(.abbreviated).year())).font(Typo.secondary).foregroundStyle(Ember.ink2)
                                }
                                Spacer()
                                Button("Restore") { withAnimation(Weight.settle) { watch.restore(b) } }
                                    .scaledFont(15, .semibold).foregroundStyle(Ember.link).buttonStyle(.plain)
                            }
                            .listRowBackground(emberRow)
                        }
                    } header: { Text("Hidden").textCase(nil) }
                }

                if FreeRules.calendar { Section {
                    LookBackPicker()
                    .tint(Ember.link)
                    if watch.scanning && watch.total > 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: Double(watch.checked), total: Double(max(watch.total, 1))).tint(Ember.ember)
                            Text(String(localized: "Checked \(watch.checked) of \(watch.total) events") + (watch.minutesLeft > 0 ? ", " + String(localized: "about \(watch.minutesLeft) min left") : ""))
                                .font(Typo.caption).foregroundStyle(Ember.ink2)
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text(watch.rangeLine + " " + String(localized: "It keeps events whose Location (or a title like \"Dinner at Burnt Ends\") is a restaurant, café or bar on Apple Maps. Nothing leaves your phone. It skips cancelled events, invites you declined, birthdays and video calls. Apple Maps allows about 45 searches a minute, so a big calendar takes a few minutes; it keeps going while Chili is open."))
                } }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search places, dates, event names")
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .task { await watch.scan(store: store) }
            .sheet(item: $logging) { b in
                QuickLogView(place: b.place, date: b.when).environmentObject(store).onDisappear { watch.finished(b, store: store) }
            }
        }
    }
}

extension CalendarWatch {
    /// Last night's (or today's) meal, if the calendar found one: rated in one tap, details later.
    var fresh: Booking? {
        unlogged.filter { $0.date > .now.addingTimeInterval(-36 * 3600) && $0.date < .now }.max { $0.date < $1.date }
    }
}

