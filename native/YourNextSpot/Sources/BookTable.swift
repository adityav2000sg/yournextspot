#if !APPCLIP
import SwiftUI
import MapKit
import EventKit
import EventKitUI

// MARK: - A table: asked for, booked with the place itself, and kept until they've been
//
// Chili fills in what it can and opens the place's own booking page, WhatsApp or phone. It never presses their buttons, and
// can't see what happened there, so it asks. Nothing is "booked" until the person says so.

/// A table the person says is theirs.
struct BookedTable: Codable, Identifiable, Equatable {
    /// The request it came from.
    var id: UUID
    var place: Place
    var want: TableWant
    /// The clock on the wall there.
    var zone: String
    var tz: TimeZone { TimeZone(identifier: zone) ?? .current }
    var date: Date { want.date(tz) ?? .distantPast }
    /// Most tables are given two hours.
    var ends: Date { date.addingTimeInterval(2 * 3600) }
    /// It stands in for a meal of a trip: the same place, or that meal's time is spent here.
    @MainActor func takes(_ name: String, at: Date) -> Bool { AskDiary.sameName(place.name, name) || abs(date.timeIntervalSince(at)) < 2 * 3600 }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.want == b.want && a.place.id == b.place.id }
}

/// Every table to come, on this phone, one list per account.
@MainActor
final class Tables: ObservableObject {
    /// The one switch for booking: false, and Ask doesn't take bookings and a place's Book button opens the plain list, as in 1.3.5.
    nonisolated static let isOn = !Launch.has("-noBooking")
    static let shared = Tables()
    /// Soonest first.
    @Published private(set) var all: [BookedTable] = []
    /// Their page, WhatsApp or phone was opened for this one, and they haven't said how it went. `asked`: Chili has asked once.
    struct Open: Codable { var table: BookedTable; var asked = false }
    @Published private(set) var open: Open?
    private var owner: String?
    private struct Kept: Codable { var all: [BookedTable] = []; var open: Open?; var tried: BookedTable? }
    /// The last one opened that isn't theirs yet: asking for the same place again goes on with it, and isn't another booking.
    private(set) var tried: BookedTable?
    /// What was picked on a place's page when it was closed by a slip of the thumb.
    private var draft: (place: Place, want: TableWant)?
    private var key: String { "tables." + (owner ?? "") }

    private init() { load() }
    /// Someone else signed in: their tables, not the last person's.
    func load() {
        owner = Session.shared.user?.id
        let k = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        all = k.all; open = k.open; tried = k.tried; draft = nil
    }
    /// Signed in. Tables kept before there was an account are theirs; otherwise the ones they left here come back.
    func back(for id: String) {
        guard owner != id else { return }
        if owner == nil, !all.isEmpty || open != nil { UserDefaults.standard.removeObject(forKey: key); owner = id; save() } else { load() }
    }
    /// Signed out: put away under their name, or gone with a deleted account. Nothing about their evenings stays on screen.
    func reset(parkFor id: String?) {
        all.forEach(quiet)
        if id == nil { UserDefaults.standard.removeObject(forKey: key) }
        all = []; open = nil; tried = nil; draft = nil; owner = nil
    }
    /// Book was tapped on a trip: this place's page opens its table by itself, once.
    var wanted: String?
    func left(_ p: Place, _ w: TableWant) { draft = w == TableWant() ? nil : (p, w) }
    func begun(_ p: Place) -> TableWant { draft.flatMap { Outlet.same($0.place, p) ? $0.want : nil } ?? TableWant() }
    /// Opened, and never said how it went.
    func waiting(_ p: Place) -> BookedTable? { open.map(\.table).flatMap { Outlet.same($0.place, p) && $0.ends > .now ? $0 : nil } }
    private func save() {
        guard let d = try? JSONEncoder().encode(Kept(all: all, open: open, tried: tried)) else { return }
        UserDefaults.standard.set(d, forKey: key)
    }

    func at(_ p: Place) -> BookedTable? { !Self.isOn ? nil : all.first { Outlet.same($0.place, p) && $0.ends > .now } }
    /// Another table within two hours of this one.
    func clash(_ w: TableWant, _ zone: TimeZone, except id: UUID) -> BookedTable? {
        guard let d = w.date(zone) else { return nil }
        return all.first { $0.id != id && abs($0.date.timeIntervalSince(d)) < 2 * 3600 }
    }

    func opened(_ t: BookedTable) { open = .init(table: t); tried = t; save() }
    func closed() { open = nil; save() }
    func askedOnce() { open?.asked = true; save() }

    /// They have the table.
    func keep(_ t: BookedTable, store: Store) {
        if let old = all.first(where: { $0.id == t.id }) { quiet(old) }
        all = (all.filter { $0.id != t.id } + [t]).sorted { $0.date < $1.date }
        open = nil; draft = nil
        if tried?.id == t.id { tried = nil }
        save()
        guard !AppConfig.demo else { return }
        OutNow.tables()
        if !store.visited(t.place) { store.setHitList(t.place, on: true) }
        guard let json = try? JSONEncoder().encode(t.place) else { return }
        if Notify.enabled(.howWasIt) {
            let ask = Say.howWas(t.place.name)
            TripNudge.schedule(title: ask.title, body: ask.body, placeID: t.place.id, placeJSON: json, after: t.ends.timeIntervalSinceNow + 3600)
        }
        MorningAfter.schedule(place: t.place, json: json, booked: t.date, ended: t.ends, booking: Self.booking(t).id)
    }
    /// They cancelled it with the place.
    func drop(_ id: UUID) {
        if let t = all.first(where: { $0.id == id }) { quiet(t) }
        all.removeAll { $0.id == id }
        if open?.table.id == id { open = nil }
        save()
        OutNow.tables()
    }
    private func quiet(_ t: BookedTable) {
        TripNudge.cancel(placeID: t.place.id)
        MorningAfter.cancel(placeID: t.place.id)
    }

    /// Ones that have been are ready to log, beside the ones from the calendar.
    func turnOver(store: Store) {
        if owner != Session.shared.user?.id { load() }
        // Never answered, and the evening is over: not worth asking about any more.
        if let o = open, o.table.ends < .now { open = nil; save() }
        let done = all.filter { $0.ends < .now }
        guard !done.isEmpty else { return }
        for t in done { CalendarWatch.shared.take(Self.booking(t), store: store) }
        all.removeAll { t in done.contains { $0.id == t.id } }
        save()
    }
    private static func booking(_ t: BookedTable) -> CalendarWatch.Booking { .init(id: "table-" + t.id.uuidString, place: t.place, date: t.date) }
}

/// Booking by asking is Pro's, with one a month for everyone else. The account keeps the count (server/src/routes/ask.ts), so a
/// new phone doesn't start it again; the phone's own copy is for when there's no account or no answer.
@MainActor
final class BookCount: ObservableObject {
    static let shared = BookCount()
    private struct Kept: Codable { var month = "", key: UUID? }
    private static let name = "bookings.free"
    @Published private var kept: Kept
    private init() { kept = UserDefaults.standard.data(forKey: Self.name).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept() }

    static var month: String { let d = TripDay(.now, .current); return String(format: "%04d-%02d", d.y, d.m) }
    private func set(_ k: UUID?) {
        // A clock moved back doesn't give another.
        kept = Kept(month: max(kept.month, Self.month), key: k)
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: Self.name) }
    }
    /// With no plan to buy nothing locks, as for picks.
    private static var free: Bool { Pro.shared.works || PickCount.off || !Pro.shared.canBuy }
    private var used: UUID? { kept.month >= Self.month ? kept.key : nil }
    func reset() { kept = Kept(); UserDefaults.standard.removeObject(forKey: Self.name) }
    /// This month's one has gone to another booking.
    func isGone(for key: UUID) -> Bool { !Self.free && used != nil && used != key }
    /// Theirs to use, and the only one: said on the page before they do.
    func isTheOne(_ key: UUID) -> Bool { !Self.free && (used == nil || used == key) }

    private static var signedIn: Bool { API.token != nil && Session.shared.user != nil && !AppConfig.demo }
    private struct Out: Decodable { var ok: Bool?; var key: String? }
    private struct Body: Encodable { let key: String, month: String }
    func refresh() async {
        guard Self.signedIn, !Pro.shared.works, let o: Out = try? await API.call("GET", "/ask/bookings", query: ["month": Self.month], timeout: 6) else { return }
        // What this phone knows and the account doesn't was used without a signal: it stays used.
        if let k = o.key.flatMap(UUID.init(uuidString:)) { set(k) }
    }
    /// Before their page opens. False: it belongs to Pro.
    func take(_ key: UUID) async -> Bool {
        if Self.free { return true }
        if let used, used != key { return false }
        if Self.signedIn, let o: Out = try? await API.call("POST", "/ask/bookings", body: Body(key: key.uuidString.lowercased(), month: Self.month), timeout: 6) {
            if o.ok == false { set(o.key.flatMap(UUID.init(uuidString:))); return false }
        }
        set(key)
        return true
    }
    /// They were full, so it got nobody a table: it doesn't count.
    func giveBack(_ key: UUID) {
        guard used == key else { return }
        set(nil)
        if Self.signedIn { Task { _ = try? await API.send("DELETE", "/ask/bookings/" + key.uuidString.lowercased()) } }
    }
}

/// The ways this place takes a booking.
struct BookingWays {
    var link: BookingLink?
    var whatsapp: String?
    var phone: String?
    var site: URL?
    var google: URL?
    var walkIns = false
    var hours: OpeningHours?
    var zone: TimeZone?

    @MainActor static func of(_ p: Place) async -> BookingWays {
        var w = BookingWays()
        async let details: PlaceInfo? = TripMaker.within(6) { await PlaceInfoStore.shared.info(for: p) }
        let item = await TripMaker.within(8) { await Self.item(p) }
        let info = await details
        w.zone = item?.timeZone ?? TripCity(name: p.city, country: p.country).zone
        w.phone = item?.phoneNumber ?? info?.phone
        w.hours = info?.hours.flatMap(OpeningHours.init)
        w.walkIns = info?.tags?["reservation"] == "no"
        w.site = item?.url ?? info?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
        let site = w.site
        let found = await TripMaker.within(9) { await TableBooking.read(p, site: site) }
        w.link = found?.link
        w.whatsapp = found?.whatsapp ?? (info?.tags?["contact:whatsapp"] ?? info?.tags?["whatsapp"]).flatMap { BookingChat.number(typed: $0) }
        w.google = TableBooking.google(p, near: p.city)
        return w
    }
    /// Apple's own entry for it, and never a neighbour's.
    private static func item(_ p: Place) async -> MKMapItem? {
        if let id = MKMapItem.Identifier(rawValue: p.id), let exact = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem { return exact }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = p.name; r.resultTypes = .pointOfInterest
        r.region = MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)
        let here = CLLocation(latitude: p.lat, longitude: p.lng)
        return (try? await MKLocalSearch(request: r).start().mapItems)?
            .filter { ($0.placemark.location?.distance(from: here) ?? .infinity) < 300 && HistoryImport.similarity(p.name, $0.name ?? "") >= 0.6 }
            .min { ($0.placemark.location?.distance(from: here) ?? .infinity) < ($1.placemark.location?.distance(from: here) ?? .infinity) }
    }
}

/// One table on its way: asked for, booked, changed or cancelled. Ask and the place's own page both show this.
@MainActor
final class TableTalk: ObservableObject, Identifiable {
    enum Step: Equatable { case details, asked, full, booked, changing, cancelling, gone }
    enum Way: Hashable { case page, whatsapp, call, site, google }
    struct Other: Identifiable { let id: String; let title: String; let line: String; let place: Place; let want: TableWant }

    let id: UUID
    @Published private(set) var place: Place
    @Published var want: TableWant { didSet { if want != oldValue { said() } } }
    @Published private(set) var ways: BookingWays
    @Published private(set) var step: Step { didSet { said() } }
    /// Which line is open, to pick something else in it.
    @Published var editing: Row?
    enum Row { case day, time, party }
    /// The table as it stands, while they change it.
    @Published private(set) var held: BookedTable?
    @Published private(set) var others: [Other] = []
    /// Their page, in Chili.
    @Published var web: WebPage?
    @Published var adding: BookedTable?
    @Published var offering = false
    /// Asked for in Ask, so it's the booking a month that counts. The Book button on a place's page is free.
    let counts: Bool
    /// What they can't or don't eat, as they said it: passed on in the message, never a promise.
    var also: String
    /// Something for the screen around it to follow: a new title, a new pose.
    var onChange: (() -> Void)?
    /// Opened, and gone from Chili: WhatsApp or the phone. Asked about when they come back.
    private var away = false
    private var busy = false

    var zone: TimeZone { ways.zone ?? held?.tz ?? .current }
    private func said() { onChange?() }

    init(place: Place, want: TableWant, ways: BookingWays, counts: Bool, also: String = "", id: UUID = UUID()) {
        self.id = id; self.place = place; self.want = want; self.ways = ways; self.counts = counts; self.also = also; step = .details
        tidy()
    }
    /// One they have already.
    init(_ t: BookedTable, ways: BookingWays, counts: Bool, step: Step = .booked, want: TableWant? = nil) {
        id = t.id; place = t.place; self.want = want ?? t.want; self.ways = ways; self.counts = counts; also = ""; held = t; self.step = step
        if step == .details { held = nil }
    }

    /// A day or a time that has gone by is asked for again, never quietly moved.
    private(set) var wasPast = false
    private func tidy() {
        guard want.isPast(.now, zone) else { return }
        wasPast = true
        // Today is still fine: only the hour has gone.
        if let d = want.day, d >= TripDay(.now, zone) { want.minutes = nil } else { want.day = nil }
    }

    // MARK: What it says

    var clock: String { want.minutes.map(Self.clock) ?? "" }
    static func clock(_ m: Int) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        var f = Date.FormatStyle(date: .omitted, time: .shortened); f.timeZone = c.timeZone
        return c.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: m / 60, minute: m % 60))!.formatted(f)
    }
    private static func style(_ s: Date.FormatStyle) -> Date.FormatStyle { var s = s; s.timeZone = TimeZone(identifier: "UTC")!; return s }
    private static func noon(_ d: TripDay) -> Date { d.at(12, TimeZone(identifier: "UTC")!) }
    static func day(_ d: TripDay, short: Bool = false) -> String { noon(d).formatted(style(short ? Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated) : Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide))) }
    static func weekday(_ d: TripDay) -> String { let s = noon(d).formatted(style(Date.FormatStyle.dateTime.weekday(.wide))); return s.prefix(1).uppercased() + s.dropFirst() }
    static func when(_ t: BookedTable) -> String { t.want.day.map { "\(day($0)), \(clock(t.want.minutes ?? 0))" } ?? "" }
    var today: TripDay { TripDay(.now, zone) }

    /// "table for four" reads like a person in English; elsewhere the figure is always right.
    private var party: String {
        guard Locale.current.language.languageCode?.identifier == "en", want.party <= 10 else { return "\(want.party)" }
        let f = NumberFormatter(); f.numberStyle = .spellOut; f.locale = Locale(identifier: "en"); return f.string(from: want.party as NSNumber) ?? "\(want.party)"
    }

    var title: String {
        switch step {
        case .details:
            if ways.walkIns { return String(localized: "\(place.name) doesn't take bookings.") }
            if want.isWhole { return want.party == 1 ? String(localized: "\(place.name), table for one.") : String(localized: "\(place.name), table for \(party).") }
            switch (want.day == nil, want.minutes == nil, want.party == 0) {
            case (true, true, true): return String(localized: "\(place.name). When, and how many?")
            case (false, false, true): return String(localized: "\(place.name). For how many?")
            case (true, false, false): return String(localized: "\(place.name). Which day?")
            case (false, true, false): return String(localized: "\(place.name). What time?")
            case (_, _, true): return String(localized: "\(place.name). When, and how many?")
            default: return String(localized: "\(place.name). When?")
            }
        case .asked:
            if held == nil { return String(localized: "So, did you get the table?") }
            return leaving ? String(localized: "Did they cancel it?") : String(localized: "Did they change it?")
        case .full:
            guard let m = want.minutes else { return String(localized: "They're full.") }
            if m >= 17 * 60, place.experience == .restaurant { return String(localized: "There's no table at \(clock). Try another time.") }
            if m >= 11 * 60, m < 16 * 60, place.experience == .restaurant { return String(localized: "There's no table at \(clock). Try another time.") }
            return String(localized: "There's no table at \(clock).")
        case .booked:
            guard let d = want.day else { return place.name }
            if d == today { return (want.minutes ?? 0) >= 17 * 60 ? String(localized: "You have a table tonight.") : String(localized: "You have a table today.") }
            return String(localized: "You have a table on \(Self.weekday(d)).")
        case .changing: return String(localized: "What should change?")
        case .cancelling: return String(localized: "Cancel \(place.name)?")
        case .gone: return String(localized: "Cancelled.")
        }
    }

    var lines: [String] {
        switch step {
        case .details:
            var l: [String] = []
            if ways.walkIns { return [String(localized: "Walk in, or call ahead to ask how long the wait is.")] }
            if wasPast, !want.isWhole { l.append(String(localized: "That time has already gone by.")) }
            if let d = want.day, let m = want.minutes, let h = ways.hours, !Self.isOpen(h, d, m) { l.append(String(localized: "They may be closed then. Check with them first.")) }
            if want.isWhole, let c = Tables.shared.clash(want, zone, except: id) { l.append(String(localized: "You also have \(c.place.name) at \(Self.clock(c.want.minutes ?? 0)) that day.")) }
            if !also.isEmpty { l.append(String(localized: "Tell them about this yourself: \(also). I can't promise what a kitchen will do.")) }
            if zone.secondsFromGMT() != TimeZone.current.secondsFromGMT() { l.append(String(localized: "Times are \(locCity(place.city)) time.")) }
            return l
        case .asked: return [String(localized: "\(place.name), \(Self.when(BookedTable(id: id, place: place, want: want, zone: zone.identifier)))")]
        case .full: return []
        case .booked: return [want.party == 1 ? String(localized: "\(place.name), table for one at \(clock).") : String(localized: "\(place.name), table for \(party) at \(clock).")]
        case .changing: return held.map { [String(localized: "You have \(Self.when($0)). It stands until they change it."), String(localized: "The link in their confirmation is usually the quickest way.")] } ?? []
        case .cancelling: return held.map { [Self.when($0), String(localized: "The link in their confirmation is usually the quickest way.")] } ?? []
        case .gone: return [String(localized: "I've taken it out. If you put it in your calendar, delete it there too.")]
        }
    }
    private static func isOpen(_ h: OpeningHours, _ d: TripDay, _ m: Int) -> Bool {
        if h.everyDay24 { return true }
        let i = (d.weekday + 5) % 7
        return h.week[i].contains { $0.contains(m) } || h.week[(i + 6) % 7].contains { $0.contains(m + 1440) }
    }

    /// The best way first. What's there, in the order that gets a table quickest.
    var routes: [Way] {
        var r: [Way] = []
        // Their booking page makes a new table. For one they have it's a person first, so nobody ends up with two.
        if step == .changing || step == .cancelling {
            if ways.phone != nil { r.append(.call) }
            if ways.whatsapp != nil { r.append(.whatsapp) }
            if r.count < 2 { r.append(ways.link != nil ? .page : ways.site != nil ? .site : .google) }
            return Array(r.prefix(2))
        }
        if !ways.walkIns {
            if ways.link != nil { r.append(.page) }
            if ways.whatsapp != nil { r.append(.whatsapp) }
        }
        if ways.phone != nil { r.append(.call) }
        if r.isEmpty || r == [.call], ways.site != nil, ways.link == nil { r.append(.site) }
        if r.isEmpty { r.append(.google) }
        return Array(r.prefix(2))
    }
    func words(_ w: Way) -> String {
        switch (w, step) {
        case (.page, .changing), (.page, .cancelling): String(localized: "Open their page")
        case (.page, _): String(localized: "Open their booking page")
        case (.whatsapp, _): String(localized: "Open in WhatsApp")
        case (.call, _): String(localized: "Call them")
        case (.site, _): String(localized: "Open their website")
        case (.google, _): String(localized: "Find a table on Google")
        }
    }
    /// Under the buttons: what will and won't happen.
    var footnote: String {
        guard step == .details, let first = routes.first, !ways.walkIns else { return "" }
        switch first {
        case .page:
            if let l = ways.link, BookingPage.fills(l.url), !BookingPage.takesTime(l.url), !clock.isEmpty { return String(localized: "Pick \(clock) on their page. It's yours once they confirm.") }
            return ways.link.map { BookingPage.fills($0.url) } == true ? String(localized: "Check the details on their page. It's yours once they confirm.") : String(localized: "Their page may ask for this again. It's yours once they confirm.")
        case .whatsapp: return String(localized: "You press send. It's yours when they say yes.")
        case .call: return String(localized: "It's yours when they say yes.")
        case .site, .google: return String(localized: "They don't list an online booking page we can find.")
        }
    }
    var message: String {
        let lang = BookingChat.language(country: place.country, theirs: Locale.current.language.languageCode?.identifier ?? "en")
        return BookingChat.message(want, name: FirstName.of(Session.shared.user?.displayName ?? ""), also: also, language: lang)
    }
    var isLocked: Bool { counts && held == nil && step == .details && !ways.walkIns && BookCount.shared.isGone(for: id) }
    var isFreeOne: Bool { counts && held == nil && step == .details && !ways.walkIns && BookCount.shared.isTheOne(id) }
    /// Ready to go to them.
    var isReady: Bool {
        switch step {
        case .details: want.isWhole || ways.walkIns
        case .changing: want.isWhole && want != held?.want
        default: true
        }
    }

    // MARK: What they do

    private var leaving = false

    /// `asItIs`: from a place's own page, straight to theirs with nothing filled in.
    func go(_ w: Way, asItIs: Bool = false) {
        guard !busy, isReady || asItIs else { return }
        if !asItIs, want.isPast(.now, zone), step != .cancelling { wasPast = true; tidy(); return }
        if ways.walkIns { ring(); return }
        busy = true
        Task {
            defer { busy = false }
            if counts, held == nil, step == .details, !(await BookCount.shared.take(id)) { said(); offering = true; return }
            leaving = step == .cancelling
            // Known on the phone before it opens, so closing Chili in the middle loses nothing. A change keeps the old table.
            if held == nil, want.isWhole { Tables.shared.opened(.init(id: id, place: place, want: want, zone: zone.identifier)) }
            switch w {
            case .page: if let l = ways.link { web = WebPage(url: held != nil ? l.url : BookingPage.filled(l.url, want)) }
            case .site: if let s = ways.site { web = WebPage(url: s) }
            case .google: if let g = ways.google { leave(g) }
            case .call: ring()
            case .whatsapp: if let n = ways.whatsapp, let u = BookingChat.url(n, chat) { leave(u) }
            }
        }
    }
    /// A change or a goodbye is theirs to word: only a new table is written for them.
    private var chat: String { held == nil ? message : "" }
    /// Full, but someone may have cancelled since.
    func ringAgain() {
        Tables.shared.opened(.init(id: id, place: place, want: want, zone: zone.identifier))
        step = .details
        ring()
    }
    private func ring() {
        guard let p = ways.phone?.filter({ "+0123456789".contains($0) }), let u = URL(string: "tel:\(p)") else { return }
        leave(u)
    }
    private func leave(_ u: URL) {
        away = true
        UIApplication.shared.open(u) { [weak self] ok in Task { @MainActor [weak self] in if !ok { self?.away = false; self?.ask() } } }
    }
    /// Their page was closed, or they're back from WhatsApp or a call.
    func cameBack() { guard away else { return }; away = false; ask() }
    func ask() { if !ways.walkIns, want.isWhole, [.details, .changing, .cancelling].contains(step) { editing = nil; step = .asked } }

    /// It's theirs, or the change is.
    func yes(_ store: Store) {
        if leaving { Tables.shared.drop(id); held = nil; step = .gone; return }
        let t = BookedTable(id: id, place: place, want: want, zone: zone.identifier)
        Tables.shared.keep(t, store: store)
        held = t; step = .booked
    }
    func notYet() {
        if let h = held { want = h.want; leaving = false; step = .booked; return }
        Tables.shared.closed()
        step = .details
    }
    func full(_ store: Store) {
        Tables.shared.closed()
        if let h = held { want = h.want; step = .booked; return }
        BookCount.shared.giveBack(id)
        others = Self.others(place, want, store)
        step = .full
    }
    /// Another time, or another place: the same request, so it's still the same booking.
    func take(_ o: Other) async {
        want = o.want
        if o.place.id != place.id { ways = await BookingWays.of(o.place); place = o.place }
        editing = nil; step = .details
    }
    /// Said in Ask while this is on screen: "make it 8 instead".
    func hear(_ w: TableWant) {
        if step == .booked || step == .cancelling { editing = nil; step = .changing }
        else if step != .changing { step = .details }
        want = TableWant(day: w.day ?? want.day, minutes: w.minutes ?? want.minutes, party: w.party > 0 ? w.party : want.party)
        wasPast = false; tidy()
    }
    func change() { editing = nil; step = .changing }
    func cancel() { want = held?.want ?? want; editing = nil; step = .cancelling }
    func back() { want = held?.want ?? want; editing = nil; step = .booked }

    /// Another hour there, then places they love, saved or have heard of from a friend, close by. Whether they have a table isn't known.
    private static func others(_ p: Place, _ w: TableWant, _ s: Store) -> [Other] {
        var out: [Other] = [], seen: Set<String> = [Outlet.key(p)]
        if let m = w.minutes {
            var x = w
            x.minutes = m + 90 <= 22 * 60 ? m + 90 : m - 90
            out.append(.init(id: "again", title: String(localized: "\(p.name) at \(clock(x.minutes!))"), line: String(localized: "See if they have it"), place: p, want: x))
        }
        func near(_ q: Place) -> Bool { q.experience == p.experience && abs(q.lat - p.lat) < 0.06 && abs(q.lng - p.lng) < 0.08 && !ClosedPlaces.shared.isClosed(q) && q.lat != 0 }
        func add(_ q: Place, _ line: String) {
            guard out.count < 3, near(q), seen.insert(Outlet.key(q)).inserted else { return }
            out.append(.init(id: q.id, title: w.minutes.map { String(localized: "\(q.name) at \(clock($0))") } ?? q.name, line: line, place: q, want: w))
        }
        for v in FriendVisit.latest(s.friendVisits).filter({ $0.rating.rawValue >= Rating.goBack.rawValue }).sorted(by: { $0.rating.rawValue > $1.rating.rawValue }).prefix(200) where out.count < 2 {
            let name = FirstName.of(v.friend.name)
            add(v.place, v.rating == .obsessed ? String(localized: "\(name) is obsessed.") : String(localized: "\(name) would go back."))
        }
        for q in s.wantToGo { add(q, String(localized: "On your hit list")) }
        for v in s.visits.sorted(by: { $0.rating.rawValue > $1.rating.rawValue }) where v.rating.rawValue >= Rating.goBack.rawValue && (s.verdict(v.place)?.rawValue ?? 0) >= Rating.goBack.rawValue { add(v.place, String(localized: "One you already love.")) }
        return out
    }

    func tellTheOthers() {
        guard let t = held else { return }
        let map = URL(string: "https://maps.apple.com/?ll=\(t.place.lat),\(t.place.lng)&q=\(t.place.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")")
        RichShare.present(image: nil, url: map, text: String(localized: "\(t.place.name), \(Self.when(t)). Table for \(t.want.party)."), title: t.place.name)
    }
}

/// Apple's own "New Event" page, filled in. It asks for no permission: Chili never sees the calendar through it.
struct TableEvent: UIViewControllerRepresentable {
    let table: BookedTable
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let c = EKEventEditViewController(), s = EKEventStore(), e = EKEvent(eventStore: s)
        e.title = String(localized: "\(table.place.name), table for \(table.want.party)")
        e.startDate = table.date; e.endDate = table.ends; e.timeZone = table.tz
        let at = EKStructuredLocation(title: table.place.name)
        at.geoLocation = CLLocation(latitude: table.place.lat, longitude: table.place.lng)
        e.structuredLocation = at
        e.addAlarm(EKAlarm(relativeOffset: -2 * 3600))
        c.eventStore = s; c.event = e; c.editViewDelegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: EKEventEditViewController, context: Context) {}
    func makeCoordinator() -> Done { Done { dismiss() } }
    final class Done: NSObject, EKEventEditViewDelegate {
        let close: () -> Void
        init(_ close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(_ c: EKEventEditViewController, didCompleteWith a: EKEventEditViewAction) { close() }
    }
}
#endif
