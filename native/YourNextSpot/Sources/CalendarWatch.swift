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
// - upcoming ones go on your hit list, and you get a "how was it?" nudge an hour after the booking ends.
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
    }

    /// Past bookings you haven't logged yet.
    @Published private(set) var unlogged: [Booking] = []
    #if DEBUG
    /// Screenshots: -demo -lastNight puts last night's dinner at a demo place in "to log".
    func seedDemo(_ p: Place) {
        let d = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: .now.addingTimeInterval(-86400)) ?? .now
        unlogged = [Booking(id: "demo-last-night", place: p, date: d, title: "Dinner")]
    }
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
        return b.date
    }
    /// Calendar never asked yet: Home explains what we'd do with it before iOS asks.
    @Published private(set) var canAsk = false
    @Published private(set) var scanning = false
    /// Progress through the chosen range: events checked of all the candidate events in it.
    @Published private(set) var checked = 0
    @Published private(set) var total = 0
    /// Apple Maps searches still to do (each distinct place text once).
    @Published private(set) var searchesLeft = 0

    /// How far back to look, chosen in the calendar sheet. Widening it scans the newly added stretch.
    @Published var monthsBack: Int = UserDefaults.standard.object(forKey: "calendar-months-back") as? Int ?? 12 {
        didSet {
            UserDefaults.standard.set(monthsBack, forKey: "calendar-months-back")
            if let store = lastStore { start(store: store) }
        }
    }
    static let ranges: [(months: Int, label: String)] = [(3, "3 months"), (6, "6 months"), (12, "1 year"), (24, "2 years"), (36, "3 years"), (60, "5 years")]
    var rangeLabel: String { Self.ranges.first { $0.months == monthsBack }?.label ?? "1 year" }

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

    private func candidates() async -> [Candidate] {
        let ek = events, months = monthsBack
        let all = await Task.detached(priority: .utility) { CalendarWatch.fetch(ek, monthsBack: months) }.value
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
        return kept
            .sorted { $0.1.startDate > $1.1.startDate }
            .compactMap { id, e in
                let q = Self.queries(for: e)
                return q.isEmpty ? nil : Candidate(event: e, id: id, queries: q)
            }
    }

    private static let onlineHints = ["zoom.us", "zoom", "meet.google", "google meet", "teams.microsoft", "microsoft teams", "webex", "http://", "https://", "facetime", "skype", "whereby"]

    private static func worthChecking(_ e: EKEvent) -> Bool {
        if e.isAllDay || e.status == .canceled { return false }
        if e.calendar?.type == .birthday { return false }
        if let me = e.attendees?.first(where: \.isCurrentUser), me.participantStatus == .declined { return false }
        let loc = (e.location ?? "").lowercased()
        if onlineHints.contains(where: { loc.contains($0) }) { return false }
        return true
    }

    /// What to look up for an event, most specific first. Each must match the Apple Maps result by `name`.
    private static func queries(for e: EKEvent) -> [(text: String, name: String, region: MKCoordinateRegion?)] {
        let region = e.structuredLocation?.geoLocation.map { MKCoordinateRegion(center: $0.coordinate, latitudinalMeters: 800, longitudinalMeters: 800) }
        let loc = ((e.structuredLocation?.title ?? e.location ?? "").components(separatedBy: "\n").first ?? "")
            .trimmingCharacters(in: .whitespaces)
        var out: [(String, String, MKCoordinateRegion?)] = []
        if let name = placeInTitle(e.title) {
            // "Dinner at X" with an address in Location: the address narrows the search.
            if !loc.isEmpty, similarity(name, loc) < 0.6, region == nil { out.append(("\(name), \(loc)", name, nil)) }
            out.append((name, name, region))
        }
        if !loc.isEmpty, !out.contains(where: { $0.1 == loc }) { out.append((loc, loc, region)) }
        return out
    }

    /// "Dinner at Burnt Ends", "Drinks @ Atlas", "Reservation at X", "Reservation: X", "X reservation" → the place.
    static func placeInTitle(_ title: String?) -> String? {
        guard var t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        func clean(_ s: Substring) -> String? {
            let n = s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            return n.count >= 3 ? n : nil
        }
        for prefix in ["reservation:", "reservation -", "booking:", "booking -", "table at", "table:"] {
            if t.lowercased().hasPrefix(prefix) { return clean(t.dropFirst(prefix.count)).flatMap { placeInTitle("at " + $0) ?? $0 } }
        }
        for suffix in [" reservation", " booking", " table"] {
            if t.lowercased().hasSuffix(suffix) { t = String(t.dropLast(suffix.count)); if !t.lowercased().contains(" at ") && !t.contains("@") { return clean(Substring(t)) } }
        }
        for sep in [" @ ", "@", " at "] {
            if let r = t.range(of: sep, options: [.caseInsensitive, .backwards]) {
                // "Dinner at 8" isn't a place.
                if let n = clean(t[r.upperBound...]), n.rangeOfCharacter(from: .letters) != nil, !n.lowercased().hasSuffix("pm"), !n.lowercased().hasSuffix("am") { return n }
            }
        }
        return nil
    }

    private static func similarity(_ a: String, _ b: String) -> Double {
        max(HistoryImport.similarity(a, b), HistoryImport.similarity(b, a))
    }

    // MARK: The scan

    private enum Lookup { case place(Place), none, retryLater }

    private func run(store: Store) async {
        guard !AppConfig.demo else { return }
        let status = EKEventStore.authorizationStatus(for: .event)
        canAsk = status == .notDetermined
        guard status == .fullAccess else { return }
        let me = UUID()
        runID = me
        scanning = true
        defer { if runID == me { scanning = false } }

        var seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [])
        let all = await candidates()
        guard runID == me, !Task.isCancelled else { return }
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
                if let p = hit, Self.similarity(q.name, p.name) >= 0.6 { handle(c, p, store: store, newPast: &recovered, quiet: true); break }
            }
        }
        if !recovered.isEmpty { unlogged = (recovered + unlogged).sorted { $0.date > $1.date }; save() }
        total = all.count
        var todo = all.filter { !seen.contains($0.id) }
        checked = total - todo.count
        updateSearchesLeft(todo)

        var newPast: [Booking] = []
        var lastSearch = Date.distantPast
        var strikes = 0
        while !todo.isEmpty, !Task.isCancelled {
            let c = todo.removeFirst()
            var found: Place?
            var retry = false
            for q in c.queries {
                let key = Self.cacheKey(q.text, q.region)
                if let hit = cache[key] {
                    if let p = hit, Self.similarity(q.name, p.name) >= 0.6 { found = p; break }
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
            if checked % 20 == 0 { persist(seen: seen); flush(&newPast) }
        }
        persist(seen: seen)
        flush(&newPast, notifyNow: true)
    }

    private func handle(_ c: Candidate, _ place: Place, store: Store, newPast: inout [Booking], quiet: Bool = false) {
        let e = c.event
        if e.endDate < .now {
            let b = Booking(id: c.id, place: place, date: e.startDate, title: e.title, sync: c.sync)
            let known = unlogged.contains { $0.id == b.id } || hidden.contains { $0.id == b.id } || logged.contains { $0.id == b.id }
                || newPast.contains { $0.id == b.id }
            guard !known else { return }
            if Self.isLogged(b, in: store) { logged.insert(b, at: 0); save() }
            else if let k = b.sync, accountHidden.contains(k) { hidden.insert(b, at: 0); save() }   // hidden on another phone
            else { newPast.append(b) }
        } else {
            guard !quiet else { return }
            if !store.visited(place) { store.setHitList(place, on: true) }
            if let json = try? JSONEncoder().encode(place) {
                TripNudge.schedule(name: place.name, placeID: place.id, placeJSON: json, after: e.endDate.timeIntervalSinceNow + 3600)
                // Still not logged the next morning: one more go, opening the log on the booking's date.
                MorningAfter.schedule(place: place, json: json, booked: e.startDate, ended: e.endDate, booking: c.id)
            }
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
                guard let n = item.name, let cat = item.pointOfInterestCategory, Self.allowed.contains(cat), !Surprise.isJunk(n) else { continue }
                if Self.similarity(name, n) >= 0.6 { return .place(Place(item: item)) }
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
        #if APPCLIP
        return
        #else
        guard (try? await events.requestFullAccessToEvents()) == true else { return }
        #endif
        start(store: store)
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
        if changed { save(); persistAccount() }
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
        guard let first = b.first, Notify.enabled(.howWasIt), UserDefaults.standard.bool(forKey: "onboarded") else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        let c = UNMutableNotificationContent()
        c.title = b.count == 1 ? "You went to \(first.place.name)" : "\(b.count) spots from your calendar"
        let names = b.prefix(2).map(\.place.name).joined(separator: " and ")
        c.body = b.count == 1 ? "On \(first.date.formatted(.dateTime.weekday(.wide).day().month())). How was it? Add it to your map."
                              : "\(names)\(b.count > 2 ? " and more" : "") are waiting to go on your map."
        c.threadIdentifier = "calendar"
        // One booking: tapping opens its log screen on the booking's date. Several: the calendar list.
        c.userInfo = ["kind": "calendar"]
        if b.count == 1, let json = try? JSONEncoder().encode(first.place) {
            c.userInfo = ["kind": "calendar", "place": json.base64EncodedString(), "date": first.date.timeIntervalSince1970, "booking": first.id]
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

/// Home: the meals your calendar remembers and you haven't logged.
struct FromCalendarCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?
    @State private var showAll = false

    var body: some View {
        // Asking for the calendar is a step in Home's "Get set up" card.
        if !watch.unlogged.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                Button { showAll = true } label: {
                    SectionHeader(title: "From your calendar", action: watch.unlogged.count > 1 ? "\(watch.unlogged.count) to log ›" : "See all ›")
                }
                .buttonStyle(.plain)
                VStack(spacing: 0) {
                    ForEach(watch.unlogged.prefix(4)) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(.snappy) { watch.hide(b) } })
                        if b.id != watch.unlogged.prefix(4).last?.id { Hairline().padding(.leading, 72) }
                    }
                    if watch.unlogged.count > 4 {
                        Hairline()
                        Button { showAll = true } label: {
                            Text("See all \(watch.unlogged.count)").font(Typo.headline).foregroundStyle(Ember.link)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                }
                .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .sheet(item: $logging, onDismiss: nil) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.finished(b, store: store) }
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
                Text(booking.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1)
                Text(subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            Spacer()
            EmberButton(title: "Log it", height: 36, action: log).fixedSize()
            IconCircle(icon: "xmark", label: "Not a visit", size: 32, action: hide)
        }
        .padding(12)
    }
    private var subtitle: String {
        let d = booking.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty { return "\(d) · \(t)" }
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
            [b.place.name, b.place.area, b.place.city, b.title ?? "", b.date.formatted(.dateTime.day().month(.wide).year())]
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
                            .font(Typo.secondary).foregroundStyle(.secondary)
                    }
                    ForEach(toLog) { b in
                        CalendarBookingRow(booking: b, log: { logging = b }, hide: { withAnimation(.snappy) { watch.hide(b) } })
                            .listRowInsets(EdgeInsets()).listRowBackground(emberRow)
                    }
                } header: { Text("To log").textCase(nil) }

                if !matching(watch.logged).isEmpty {
                    Section {
                        ForEach(matching(watch.logged)) { b in
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Ember.link)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.place.name).font(Typo.body).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(b.date.formatted(.dateTime.day().month(.abbreviated).year())).font(Typo.caption).foregroundStyle(.secondary)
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
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.place.name).font(Typo.body).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(b.date.formatted(.dateTime.day().month(.abbreviated).year())).font(Typo.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") { withAnimation(.snappy) { watch.restore(b) } }
                                    .scaledFont(14, .semibold).foregroundStyle(Ember.link).buttonStyle(.plain)
                            }
                            .listRowBackground(emberRow)
                        }
                    } header: { Text("Hidden").textCase(nil) }
                }

                Section {
                    Picker("Look back", selection: $watch.monthsBack) {
                        ForEach(CalendarWatch.ranges, id: \.months) { Text($0.label).tag($0.months) }
                    }
                    .tint(Ember.link)
                    if watch.scanning && watch.total > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: Double(watch.checked), total: Double(max(watch.total, 1))).tint(Ember.c(0xFF8E5E))
                            Text("Checked \(watch.checked) of \(watch.total) events" + (watch.minutesLeft > 0 ? " · about \(watch.minutesLeft) min left" : ""))
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text("Chili reads the last \(CalendarWatch.ranges.first { $0.months == watch.monthsBack }?.label ?? "year") of every calendar on this iPhone: Apple Calendar, plus any Google, Outlook or iCloud account added in Settings > Apps > Calendar > Calendar Accounts. It keeps events whose Location (or a title like \"Dinner at Burnt Ends\") is a restaurant, café or bar on Apple Maps. Nothing leaves your phone. It skips cancelled events, invites you declined, birthdays and video calls. Apple Maps allows about 45 searches a minute, so a big calendar takes a few minutes; it keeps going while Chili is open.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .searchable(text: $query, prompt: "Search places, dates, event names")
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
            .task { await watch.scan(store: store) }
            .sheet(item: $logging) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.finished(b, store: store) }
            }
        }
    }
}

/// Profile: a way back to the calendar finds, including hidden ones, even when Home has none to show.
struct CalendarFindsRow: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var open = false
    var body: some View {
        if !watch.unlogged.isEmpty || !watch.hidden.isEmpty || !watch.logged.isEmpty {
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

extension CalendarWatch {
    /// Last night's (or today's) meal, if the calendar found one: rated in one tap, details later.
    var fresh: Booking? {
        unlogged.filter { $0.date > .now.addingTimeInterval(-36 * 3600) && $0.date < .now }.max { $0.date < $1.date }
    }
}

/// "Rate last night?": a meal your calendar found, a verdict in one tap. Photos, dishes and who came can come later.
struct RateLastNight: View {
    let booking: CalendarWatch.Booking
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var picked: Rating?

    private var question: String {
        let cal = Calendar.current
        let evening = cal.component(.hour, from: booking.date) >= 17
        if cal.isDateInToday(booking.date) { return evening ? "How was tonight?" : "How was it today?" }
        if cal.isDateInYesterday(booking.date) { return evening ? "Rate last night?" : "How was it yesterday?" }
        return "How was it?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlaceThumb(place: booking.place, size: CGSize(width: 120, height: 120), corner: 12).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(question).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Text(booking.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                ForEach(Rating.allCases.reversed()) { r in
                    Button { rate(r) } label: {
                        VStack(spacing: 5) {
                            RatingMark(rating: r, size: 26)
                            Text(r.short).font(.system(.caption2, weight: .semibold)).foregroundStyle(Ember.ink)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(picked == r ? r.color.opacity(0.18) : Ember.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(r.word)
                    .disabled(picked != nil)
                }
            }
            Text("Photos, dishes and who came can come later.").font(.system(.caption)).foregroundStyle(Ember.ink2)
        }
        .padding(14)
        .emberSurface(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sensoryFeedback(.success, trigger: picked)
    }

    private func rate(_ r: Rating) {
        withAnimation(.easeOut(duration: 0.2)) { picked = r }
        Trips.quickRate(booking.place, r, on: booking.date, notify: false)
        watch.finished(booking, store: store)
        store.banner = "\(booking.place.name): \(r.word). Add photos and dishes any time."
    }
}
