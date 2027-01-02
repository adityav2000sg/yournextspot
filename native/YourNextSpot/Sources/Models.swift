import SwiftUI
import UIKit
import CoreLocation
import os

// MARK: - Three experiences

enum Experience: String, CaseIterable, Identifiable, Hashable, Codable {
    case restaurant, coffee, bar
    var id: String { rawValue }

    var name: String {
        switch self { case .restaurant: String(localized: "Restaurants"); case .coffee: String(localized: "Cafés"); case .bar: String(localized: "Bars") }
    }
    var single: String {
        switch self { case .restaurant: "Restaurant"; case .coffee: "Café"; case .bar: "Bar" }
    }
    var icon: String {
        switch self { case .restaurant: "fork.knife"; case .coffee: "cup.and.saucer.fill"; case .bar: "wineglass.fill" }
    }
    var color: Color {
        switch self { case .restaurant: Theme.restaurant; case .coffee: Theme.coffee; case .bar: Theme.bar }
    }
    /// Text and small icons in the kind's colour, straight on the page: honey and lime are deepened by day so
    /// they read on cream.
    var textColor: Color {
        switch self { case .restaurant: Theme.restaurant; case .coffee: Theme.coffeeText; case .bar: Theme.barText }
    }
    /// The glyph or text colour on a fill of `color`: honey and lime are too bright for white, so they get ink.
    var onColor: Color {
        switch self { case .coffee, .bar: Theme.inkOnLight; case .restaurant: .white }
    }
    /// Tags that make sense anywhere in the world, at any hour, for any kind of spot (drive-thrus and kiosks included).
    var vibes: [String] {
        switch self {
        case .restaurant: ["Date night", "With family", "With friends", "Solo", "Work meal", "Celebration", "Hidden gem", "Worth the wait", "Great service", "Great value", "Splurge", "Takeaway"]
        case .coffee: ["Great coffee", "Good food", "Quiet", "Buzzy", "Good for working", "Grab and go", "Drive-thru", "Outdoor seats", "Open late", "Great value"]
        case .bar: ["Cocktails", "Wine", "Beer", "Alcohol-free options", "Good food", "Rooftop", "Live music", "Buzzy", "Quiet", "Open late", "Great value"]
        }
    }

    struct Question: Hashable {
        let key: String          // stored with the visit
        let label: String
        let placeholder: String
        var legacy: [String] = [] // keys older builds saved this answer under
    }

    /// The two questions every visit asks. Same shape everywhere, so they hold up in any country and any kind of spot.
    var questions: [Question] {
        let cost = Question(key: "cost", label: String(localized: "What did it cost?"), placeholder: String(localized: "Roughly, in whatever you paid in"), legacy: ["The damage"])
        switch self {
        case .restaurant: return [Question(key: "order", label: String(localized: "What did you order?"), placeholder: String(localized: "Margherita pizza, pad thai"), legacy: ["The dish"]), cost]
        case .coffee: return [Question(key: "order", label: String(localized: "What did you order?"), placeholder: String(localized: "Flat white, iced latte, karak"), legacy: ["Your order"]), cost]
        case .bar: return [Question(key: "order", label: String(localized: "What were you drinking?"), placeholder: String(localized: "Negroni, a pint, a soda"), legacy: ["Your poison"]), cost]
        }
    }

    /// A readable label for an answer key, including ones saved by older builds.
    static func answerLabel(_ key: String) -> String {
        switch key {
        case "order": String(localized: "Ordered")
        case "cost": String(localized: "Cost")
        case "costTable": String(localized: "Whole table")
        case "The dish", "Your order", "Your poison": String(localized: "Ordered")
        case "The damage": String(localized: "Cost")
        default: key.hasSuffix("?") ? String(key.dropLast()) : key
        }
    }

    /// Six slots that cover the whole day, 3am included. Restaurants name them by meal.
    var moments: [String] {
        switch self {
        case .restaurant: ["Breakfast", "Brunch", "Lunch", "Afternoon", "Dinner", "Late night"]
        case .coffee, .bar: ["Early morning", "Morning", "Midday", "Afternoon", "Evening", "Late night"]
        }
    }

    /// The moment that matches a time of day: 5–9, 9–12, 12–3, 3–6, 6–10, then late night until 5am.
    func moment(at date: Date) -> String { moment(hour: Calendar.current.component(.hour, from: date)) }

    func moment(hour h: Int) -> String {
        let slot = h >= 5 && h < 9 ? 0 : h >= 9 && h < 12 ? 1 : h >= 12 && h < 15 ? 2 : h >= 15 && h < 18 ? 3 : h >= 18 && h < 22 ? 4 : 5
        return moments[slot]
    }

    /// The moment to preselect, based on the time now.
    var defaultMoment: String { moment(at: .now) }
}

// MARK: - Places and visits

struct Place: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var experience: Experience
    var cuisine: String
    var area: String
    var price: String = ""
    var lat: Double
    var lng: Double
    /// City name as Apple Maps gives it, e.g. "London". Cities group by this.
    var city: String = ""
    /// ISO country code, for the flag.
    var country: String = ""
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
    static func == (a: Place, b: Place) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
    /// A cuisine worth showing (Apple's generic category isn't one).
    var realCuisine: String? {
        let c = cuisine.trimmingCharacters(in: .whitespaces)
        return c.isEmpty || Experience.allCases.contains { $0.single == c } ? nil : c
    }
    var subtitle: String { [realCuisine.map(loc), area.isEmpty ? nil : area].compactMap { $0 }.joined(separator: ", ").ifEmpty(city) }
}

struct Visit: Identifiable, Hashable, Codable {
    var id: String              // our client key, stable across devices
    var place: Place
    /// When it was. Changing it (the date picker) moves `day` with it, in the time zone you're in when you change it.
    var visitDate: Date { didSet { day = Visit.dayKey(visitDate) } }
    var moment: String
    var rating: Rating
    var rank: Int?
    var vibes: [String]
    var answers: [String: String]
    var note: String
    var with: [String]
    var photoFiles: [String] = []
    /// Short clips (720p HEVC, a minute at most), stored like photos: on this phone, backed up to the account.
    var videoFiles: [String] = []
    /// A shared visit: the outing everyone who came is in. Each person keeps their own rating, vibes, dishes and note.
    var outingId: String? = nil
    /// Chili friends tagged on this visit by id (they get a notification). Older visits only have names in `with`.
    var withIds: [String] = []
    /// Who you took off a shared visit, by id and by typed name, until the server has heard. Only they go: anyone else
    /// this phone leaves out is somebody it hasn't heard of, tagged from another phone or before you signed in here.
    var takenOff: [String]? = nil
    var namesOff: [String]? = nil
    /// The table's bill and how it's split, when it was a shared bill.
    var bill: OutingBill? = nil
    /// Set when you took the bill off a shared visit, until the server has heard.
    var clearBill: Bool? = nil
    /// The bill was typed when this phone knew of none on the shared visit: it never replaces one that's there.
    var newBill: Bool? = nil
    /// Who paid it, as picked on the log form (a TheTab.swift key), until the server has heard. "": you each paid.
    var paidBy: String? = nil
    /// The calendar day it was where you were ("2026-12-14"). `visitDate` is an instant, so in another time zone a
    /// visit logged for midnight on the 14th would read as the 13th; this keeps the day, and `visitDate` is moved
    /// onto it (same time of day) wherever you are now. Older visits get theirs from the zone they're first read in.
    var day: String? = nil
    /// "Just me": friends never see this visit or count it anywhere (the server leaves it out). nil: never chosen,
    /// which is the same as friends.
    var justMe: Bool? = nil
    var isJustMe: Bool { justMe == true }
    /// Saved on a form that says everyone on a shared visit sees all of it. Nil: saved before the form said so, and the server
    /// keeps to what it said then.
    var openTable: Bool? = nil
    /// Logging this visit ticked the place off your Hit list: that's what the list's Ticked off section is made from.
    var fromHitList: Bool? = nil
    /// Named while setting Chili up: you'd been, but nobody asked when. Its day is the last one of the year before, so it's in
    /// no count of this year's or this month's, and no screen shows that day as if you'd said it.
    var undated: Bool? = nil
    var isUndated: Bool { undated == true }
    /// When it was written down, which settles two visits on the same day at the same meal. Nil on older visits.
    var loggedAt: Date? = nil

    init(id: String, place: Place, visitDate: Date, moment: String, rating: Rating, rank: Int? = nil, vibes: [String],
         answers: [String: String], note: String, with: [String], photoFiles: [String] = [], videoFiles: [String] = [],
         outingId: String? = nil, withIds: [String] = [], bill: OutingBill? = nil, clearBill: Bool? = nil, day: String? = nil) {
        self.id = id; self.place = place; self.moment = moment; self.rating = rating; self.rank = rank; self.vibes = vibes
        self.answers = answers; self.note = note; self.with = with; self.photoFiles = photoFiles; self.videoFiles = videoFiles
        self.outingId = outingId; self.withIds = withIds; self.bill = bill; self.clearBill = clearBill
        let d = day.flatMap(Visit.validDay) ?? Visit.dayKey(visitDate)
        self.day = d
        self.visitDate = Visit.anchored(visitDate, to: d)
    }

    /// "2026-12-14" for an instant, in the time zone you're in now. Always our own years: a phone set to Thailand calls it
    /// 2569, and that would leave the visit out of this year, and put it centuries away for a friend.
    static func dayKey(_ date: Date) -> String {
        let c = Facts.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The day an undated visit is kept under.
    static var beforeChili: Date {
        let c = Facts.calendar, year = c.component(.year, from: .now) - 1
        return c.date(from: DateComponents(year: year, month: 12, day: 31, hour: 12)) ?? .now
    }

    /// A day key as it was stored, or nil if it isn't one. Nor is one in another calendar's years (2569, 1448), which
    /// versions before 1.3.6 saved: the visit's own moment says the day then.
    static func validDay(_ s: String) -> String? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1900...2200).contains(p[0]), (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        return s
    }

    /// The same time of day, moved onto `day` where you are now. Unchanged when it's already on that day.
    static func anchored(_ date: Date, to day: String) -> Date {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, dayKey(date) != day else { return date }
        var t = Facts.calendar.dateComponents([.hour, .minute, .second], from: date)
        t.year = p[0]; t.month = p[1]; t.day = p[2]
        return Facts.calendar.date(from: t) ?? date
    }

    /// Puts it on this day, keeping the time of day.
    mutating func pin(to d: String) {
        visitDate = Visit.anchored(visitDate, to: d)
        day = d
    }

    /// After a time zone change: back onto its own day. True if it moved.
    mutating func reanchor() -> Bool {
        guard let day else { return false }
        let moved = Visit.anchored(visitDate, to: day)
        guard moved != visitDate else { return false }
        visitDate = moved   // didSet works the day out again: the same day, by construction
        return true
    }

    /// "Sat 6 Dec" this year; "6 Dec 2025" for anything older, so last year's visits don't pass for this year's.
    var date: String {
        isUndated ? String(localized: "Before Chili") : Calendar.current.isDate(visitDate, equalTo: .now, toGranularity: .year)
            ? visitDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : visitDate.formatted(.dateTime.day().month(.abbreviated).year())
    }
    /// "Sat 6 Dec, Dinner", or only the date when there's no time of day.
    var dayAndMeal: String { [date, loc(moment)].filter { !$0.isEmpty }.joined(separator: ", ") }
    /// The answer to one of the experience's questions, wherever an older build may have saved it.
    func answer(_ key: String) -> String? {
        let q = place.experience.questions.first { $0.key == key }
        for k in [key] + (q?.legacy ?? []) {
            if let a = answers[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty { return a }
        }
        return nil
    }
    var order: String? { answer("order") }
    var photos: Int { photoFiles.count }
    /// This edit put onto the visit as it is now: what it left as it was in `base` stays as `now` has it. Photos, tags and
    /// the bill are this copy's; each has its own way of staying in step.
    func edited(since base: Visit, onto now: Visit) -> Visit {
        var v = self
        if PlaceDTO(place).same(as: PlaceDTO(base.place)) { v.place = now.place }
        if visitDate == base.visitDate, day == base.day { v.visitDate = now.visitDate; v.day = now.day; v.undated = now.undated }
        if rating == base.rating { v.rating = now.rating }
        if rank == base.rank { v.rank = now.rank }
        if moment == base.moment { v.moment = now.moment }
        if vibes == base.vibes { v.vibes = now.vibes }
        if note == base.note { v.note = now.note }
        if justMe == base.justMe { v.justMe = now.justMe }
        if outingId == base.outingId { v.outingId = now.outingId }
        if fromHitList == base.fromHitList { v.fromHitList = now.fromHitList }
        // Your part and the table's total go together, as on the server.
        let bill = ["cost", "costTable"], paid = bill.contains { answers[$0] != base.answers[$0] }
        for k in Set(base.answers.keys).union(now.answers.keys) where answers[k] == base.answers[k] && !(paid && bill.contains(k)) { v.answers[k] = now.answers[k] }
        let mine = Set(with), had = Set(base.with), there = Set(now.with)
        v.with = now.with.filter { mine.contains($0) || !had.contains($0) } + with.filter { !had.contains($0) && !there.contains($0) }
        return v
    }

    /// Every field counts: a list only redraws a row when its visit compares unequal, so an edited date, order
    /// or area has to count as a change too.
    static func == (a: Visit, b: Visit) -> Bool {
        guard a.id == b.id, a.rating == b.rating, a.visitDate == b.visitDate, a.day == b.day, a.moment == b.moment, a.rank == b.rank else { return false }
        guard a.note == b.note, a.vibes == b.vibes, a.answers == b.answers, a.with == b.with, a.photoFiles == b.photoFiles,
              a.videoFiles == b.videoFiles, a.fromHitList == b.fromHitList, a.isUndated == b.isUndated else { return false }
        let p = a.place, q = b.place
        return p.id == q.id && p.name == q.name && p.area == q.area && p.city == q.city && p.cuisine == q.cuisine && p.experience == q.experience
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Who a typed name on a visit means. "Anousha", "anousha" and "Anousha Rao" are all your friend Anousha Rao: her
/// full name, or a first name only one friend has. A first name two friends share matches nobody (never a guess).
extension Store {
    func friend(named typed: String) -> Friend? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let f = friends.first(where: { $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(t) == .orderedSame }) { return f }
        let firsts = friends.filter { PastVisits.sameName(t, $0.name) }
        return firsts.count == 1 ? firsts[0] : nil
    }

    /// Everyone on a visit, once each: friends tagged by id or named, then the other names. A friend is keyed by id
    /// and shown by their full name, so "Anousha" typed on one visit and Anousha tagged on another are one person.
    /// (Linking a past visit to a friend takes the typed name off it, so counting names alone missed those.)
    func company(_ v: Visit) -> [(key: String, name: String)] {
        var out: [(key: String, name: String)] = []
        func add(_ k: String, _ n: String) { if !out.contains(where: { $0.key == k }) { out.append((k, n)) } }
        for id in v.withIds { if let f = friends.first(where: { $0.id == id }) { add("u:" + id, f.name) } }
        for raw in v.with {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            if let f = friends.first(where: { v.withIds.contains($0.id) && PastVisits.sameName(t, $0.name) }) ?? friend(named: t) {
                add("u:" + f.id, f.name)
            } else {
                add("n:" + t.lowercased(), t)
            }
        }
        return out
    }

    /// Who came, as names: friends by full name, then the others. Empty when it was just you.
    func companyNames(_ v: Visit) -> [String] { company(v).map(\.name) }

    /// The same, to show: on a shared visit it's whoever is on it now, so a guest a friend added is beside their face.
    func shownCompany(_ v: Visit) -> [String] {
        companyFaces(v, on: v.outingId.flatMap { OutingStore.shared.byId[$0] }).map(\.name)
    }

    /// The names on a visit that aren't a friend: the people to send a link to. A name that is one of the
    /// friends tagged (or any friend at all) is never listed again as "not in your friends yet".
    func guestNames(_ names: [String], tagged ids: [String] = []) -> [String] {
        let tagged = friends.filter { ids.contains($0.id) }
        var out: [String] = []
        for n in names {
            let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            if tagged.contains(where: { PastVisits.sameName(t, $0.name) }) || friend(named: t) != nil { continue }
            if out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { continue }
            out.append(t)
        }
        return out
    }
}

/// What a friend is called: "Ana". Two people you know with that first name are "Ana W" and "Ana L", or by their whole
/// names when that's the same too: with no photos, two faces both called Ana were impossible to tell apart.
/// To show only. A visit keeps whole names, and matching goes by those.
enum FirstName {
    private struct Known { var friends: [String: String] = [:], met: [String: String] = [:] }   // id to name
    private static let known = OSAllocatedUnfairLock(initialState: Known())

    static func know(_ friends: [Friend]) {
        known.withLock { k in
            k.friends = Dictionary(friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            if friends.isEmpty { k.met = [:] }   // signed out: nobody from the last account
        }
    }
    /// People on a visit with you who aren't your friends.
    static func meet(_ people: [Friend]) {
        known.withLock { k in for p in people { k.met[p.id] = p.name } }
    }

    static func of(_ name: String) -> String {
        let all = known.withLock { Set($0.met.merging($0.friends) { _, f in f }.values) }
        return of(name, among: all)
    }
    /// Beside these names too, as on a visit being logged: your friend Ana next to Ana Lim, who isn't one.
    static func of(_ name: String, beside: [String]) -> String {
        of(name, among: known.withLock { Set($0.met.merging($0.friends) { _, f in f }.values) }.union(beside))
    }
    /// The friends who share this first name.
    static func alike(_ name: String) -> [String] {
        let first = name.split(separator: " ").first?.lowercased()
        return known.withLock { k in k.friends.filter { $0.value.split(separator: " ").first?.lowercased() == first }.map(\.key) }
    }
    static func of(_ name: String, among all: Set<String>) -> String {
        let words = name.split(separator: " ")
        guard let first = words.first.map(String.init) else { return name }
        guard words.count > 1, let initial = words.last?.first, initial.isLetter else { return first }
        func same(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        let others = all.map { $0.split(separator: " ").map(String.init) }
            .filter { $0.first.map { same($0, first) } == true && !same($0.joined(separator: " "), words.joined(separator: " ")) }
        if others.isEmpty { return first }
        // The other one goes by a first name alone: this one still says which.
        let taken = others.contains { $0.count > 1 && $0.last?.first.map { same(String($0), String(initial)) } == true }
        return taken ? name : "\(first) \(initial.uppercased())"
    }
}

struct Friend: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    /// Set when they've added a profile photo; changes whenever they change it.
    var avatarVersion: Int64? = nil
    /// On a request only: friends you share, and spots they've logged (absent when they keep their visits private).
    var mutualFriends: Int? = nil
    var spots: Int? = nil
    /// Muted by you: out of your feed, and their alerts stop. They aren't told.
    var muted: Bool? = nil
    /// "@maya", when they've picked one.
    var username: String? = nil
    var initials: String { String(name.prefix(1)).uppercased() }
    /// The same colour every launch, and not one another friend already wears while there are enough to go round.
    var hue: Double { PersonColour.hue(id) }
}

struct FriendVisit: Identifiable, Codable {
    let id: String
    let friend: Friend
    let place: Place
    let visitDate: Date
    let createdAt: Date
    let rating: Rating
    let note: String
    /// A shared visit you were at too.
    var withYou: Bool? = nil
    /// That shared visit, to show everyone's take together.
    var outingId: String? = nil
    /// You were there and haven't rated it: no alert says what they thought before you have.
    var sealed: Bool? = nil
    /// Chilis and comments, as the feed last sent them (Reactions has anything newer from this phone).
    var social: VisitSocial? = nil
    /// "2026-12": somebody who isn't a friend, so only the month is known. The dates above are then the middle of it.
    var month: String? = nil
    var when: String {
        if let month { return VisitMonth.text(month) ?? "" }
        let days = Calendar.current.dateComponents([.day], from: createdAt, to: .now).day ?? 0
        if days < 1 { return createdAt.formatted(.relative(presentation: .named, unitsStyle: .wide)) }
        if days < 7 { return createdAt.formatted(.dateTime.weekday(.abbreviated)) }
        return createdAt.formatted(.dateTime.day().month(.abbreviated))
    }
}

extension FriendVisit {
    private static func spot(_ v: FriendVisit) -> String { v.friend.id + "|" + Outlet.key(v.place) }
    /// Each friend's last visit to each spot: what they think of it now.
    static func latest(_ vs: [FriendVisit]) -> [FriendVisit] {
        var seen = Set<String>()
        return vs.sorted { $0.visitDate != $1.visitDate ? $0.visitDate > $1.visitDate : $0.createdAt > $1.createdAt }
            .filter { seen.insert(spot($0)).inserted }
    }
    /// The visits friends loved, at spots they still love: one they've gone off isn't a recommendation any more.
    static func stillLoved(_ vs: [FriendVisit]) -> [FriendVisit] {
        let loves = Set(latest(vs).filter { $0.rating.rawValue >= Rating.goBack.rawValue }.map(spot))
        return vs.filter { $0.rating.rawValue >= Rating.goBack.rawValue && loves.contains(spot($0)) }
    }
}

/// Your own collections, like saved folders on Instagram.
struct SpotList: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var emoji: String
    var places: [Place]
    var placeIDs: [String] { places.map(\.id) }
    // What the server knows about it (none of it on a list that hasn't synced yet).
    /// The server's own id for the list.
    var serverId: String? = nil
    /// Public: anyone with `shareUrl` sees it on the web, and Chili users can save it all ("Steal my list").
    var shared: Bool? = nil
    var shareUrl: String? = nil
    // R2, lists friends edit together.
    /// "owner" or "editor". An editor's list is someone else's: it's sent by its server id and never deleted, only left.
    var role: String? = nil
    /// Whose list it is (set on lists you edit).
    var owner: Friend? = nil
    /// Friends who can edit it, besides the owner.
    var collaborators: [Friend]? = nil
    /// The server's version of the list this phone last saw, and its spots then. An edit goes up with the version it
    /// started from; if someone changed the list since, both sets of changes are merged against these spots.
    var version: Int64? = nil
    var baseIDs: [String]? = nil
    /// Its name then, so a rename on your other phone isn't taken back by a spot added here.
    var baseName: String? = nil

    var isShared: Bool { shared == true && shareUrl != nil }
    var isEditor: Bool { role == "editor" }
    /// Everyone on it apart from you: the owner (when it isn't you) and the other editors.
    func people(except me: String?) -> [Friend] {
        var seen = Set<String>()
        return ([owner].compactMap { $0 } + (collaborators ?? [])).filter { $0.id != me && seen.insert($0.id).inserted }
    }
    /// "With Priya", "With Priya and Sam", "With Priya and 2 others". Nil for a list only you edit.
    func withLine(except me: String?) -> String? {
        let names = people(except: me).map { FirstName.of($0.name) }
        switch names.count {
        case 0: return nil
        case 1: return String(localized: "With \(names[0])")
        case 2: return String(localized: "With \(names[0]) and \(names[1])")
        default: return String(localized: "With \(names[0]) and \(names.count - 1) others")
        }
    }
}

struct AreaStamp: Identifiable {
    var id: String { city + area }
    let area: String
    let city: String
    let date: String
    let earned: Date
    let spots: Int
    let visits: Int
    let last: Date
    let experience: Experience
}

/// Food and drink spots in a city, from our index (OpenStreetMap counts, cached on the server).
struct CityIndex: Codable, Hashable {
    var restaurant: Int, coffee: Int, bar: Int
    var total: Int { restaurant + coffee + bar }
    func count(_ e: Experience?) -> Int {
        switch e { case nil: total; case .restaurant: restaurant; case .coffee: coffee; case .bar: bar }
    }
}

/// A city you eat in. Cities come from where you've logged spots; search works anywhere Apple Maps does.
struct City: Identifiable, Hashable {
    let id: String
    let name: String
    let flag: String
    let lat: Double, lng: Double
    let span: Double
    var center: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
    static func == (a: City, b: City) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static let anywhere = City(id: "", name: String(localized: "Anywhere"), flag: "", lat: 25, lng: 10, span: 90)

    static func flag(_ code: String) -> String {
        guard code.count == 2 else { return "" }
        return code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }
}

extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
    /// Hyphenated words stay whole at the end of a line: "Amuse-bouche", never "Amuse-" and "bouche".
    var unbroken: String { replacingOccurrences(of: "-", with: "\u{2060}-\u{2060}") }
}

extension Place {
    /// Which city a spot belongs to. Apple sometimes gives no city for a place (a highway service stop, a
    /// private address), and a spot with no city used to belong to no city at all, so it showed up nowhere.
    /// A spot with no city falls back to its area only as a last resort: in a city-state that made Dempsey and
    /// Tiong Bahru look like cities of their own.
    var cityKey: String { cityName.ifEmpty(area.ifEmpty("Elsewhere")) }

    /// The city to show and group by. In a city-state the country is the city, whatever Apple put in the city
    /// field (often nothing, sometimes the neighbourhood).
    var cityName: String {
        if let state = Self.cityState(country: country, lat: lat, lng: lng) { return state }
        // Indonesia's cities come with what kind they are: "Kota Bandung" is Bandung.
        if country.uppercased() == "ID", let kind = ["Kabupaten ", "Kota "].first(where: city.hasPrefix), city.count > kind.count { return String(city.dropFirst(kind.count)) }
        return city
    }

    /// The line under an area's name: its city, or the country where there's no city to name (or the city is
    /// the area). Area cards and the spots they open both go by it.
    var areaCityLine: String {
        let name = cityName
        if !name.isEmpty, name != (areaName ?? area) { return name }
        return country.isEmpty ? "" : (Locale.current.localizedString(forRegionCode: country.uppercased()) ?? "")
    }

    /// Countries that are one city. Apple's answers for these give a neighbourhood or nothing as the city.
    static let cityStates: [String: String] = ["SG": "Singapore", "HK": "Hong Kong", "MO": "Macau", "MC": "Monaco", "VA": "Vatican City", "GI": "Gibraltar"]
    /// Spots saved before the country was kept still need placing, so the two busiest city-states go by map too.
    private static let cityStateBoxes: [(name: String, lat: ClosedRange<Double>, lng: ClosedRange<Double>)] = [
        ("Singapore", 1.15...1.48, 103.59...104.10),
        ("Hong Kong", 22.13...22.57, 113.82...114.45),
    ]
    static func cityState(country: String, lat: Double, lng: Double) -> String? {
        let cc = country.uppercased()
        if let name = cityStates[cc] { return name }
        // Nobody says they went to Kabupaten Badung. Seminyak, Ubud and the rest are Bali.
        if cc == "ID", (-8.95 ... -8.05).contains(lat), (114.43...115.75).contains(lng) { return "Bali" }
        guard cc.isEmpty, lat != 0 || lng != 0 else { return nil }
        return cityStateBoxes.first { $0.lat.contains(lat) && $0.lng.contains(lng) }?.name
    }
}

// MARK: - Reading saved data forgivingly
//
// Everything you've logged sits in one file. If one field is missing or holds a value this build doesn't know
// (a future kind of spot, say), that one value falls back to a default instead of the whole file failing to load.

extension Experience {
    init(from decoder: Decoder) throws {
        self = Experience(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .restaurant
    }
}

extension Rating {
    init(from decoder: Decoder) throws {
        self = Rating(rawValue: try decoder.singleValueContainer().decode(Int.self)) ?? .solid
    }
}

extension Place {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        experience = (try? c.decodeIfPresent(Experience.self, forKey: .experience)) ?? .restaurant
        cuisine = (try? c.decodeIfPresent(String.self, forKey: .cuisine)) ?? ""
        area = (try? c.decodeIfPresent(String.self, forKey: .area)) ?? ""
        price = (try? c.decodeIfPresent(String.self, forKey: .price)) ?? ""
        lat = (try? c.decodeIfPresent(Double.self, forKey: .lat)) ?? 0
        lng = (try? c.decodeIfPresent(Double.self, forKey: .lng)) ?? 0
        city = (try? c.decodeIfPresent(String.self, forKey: .city)) ?? ""
        country = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? ""
    }
}

extension Place {
    /// The same place under another kind. A cuisine that only repeated the old kind changes with it.
    func filed(as e: Experience) -> Place {
        guard e != experience else { return self }
        var p = self
        if p.cuisine == p.experience.single { p.cuisine = e.single }
        p.experience = e
        return p
    }
}

extension Visit {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        place = try c.decode(Place.self, forKey: .place)
        visitDate = try c.decode(Date.self, forKey: .visitDate)
        moment = (try? c.decodeIfPresent(String.self, forKey: .moment)) ?? ""
        rating = (try? c.decodeIfPresent(Rating.self, forKey: .rating)) ?? .solid
        rank = (try? c.decodeIfPresent(Int.self, forKey: .rank)) ?? nil
        vibes = (try? c.decodeIfPresent([String].self, forKey: .vibes)) ?? []
        answers = (try? c.decodeIfPresent([String: String].self, forKey: .answers)) ?? [:]
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        with = (try? c.decodeIfPresent([String].self, forKey: .with)) ?? []
        photoFiles = (try? c.decodeIfPresent([String].self, forKey: .photoFiles)) ?? []
        videoFiles = (try? c.decodeIfPresent([String].self, forKey: .videoFiles)) ?? []
        outingId = (try? c.decodeIfPresent(String.self, forKey: .outingId)) ?? nil
        withIds = (try? c.decodeIfPresent([String].self, forKey: .withIds)) ?? []
        bill = (try? c.decodeIfPresent(OutingBill.self, forKey: .bill)) ?? nil
        clearBill = (try? c.decodeIfPresent(Bool.self, forKey: .clearBill)) ?? nil
        newBill = (try? c.decodeIfPresent(Bool.self, forKey: .newBill)) ?? nil
        paidBy = (try? c.decodeIfPresent(String.self, forKey: .paidBy)) ?? nil
        takenOff = (try? c.decodeIfPresent([String].self, forKey: .takenOff)) ?? nil
        namesOff = (try? c.decodeIfPresent([String].self, forKey: .namesOff)) ?? nil
        justMe = (try? c.decodeIfPresent(Bool.self, forKey: .justMe)) ?? nil
        openTable = (try? c.decodeIfPresent(Bool.self, forKey: .openTable)) ?? nil
        fromHitList = (try? c.decodeIfPresent(Bool.self, forKey: .fromHitList)) ?? nil
        undated = (try? c.decodeIfPresent(Bool.self, forKey: .undated)) ?? nil
        loggedAt = (try? c.decodeIfPresent(Date.self, forKey: .loggedAt)) ?? nil
        // Saved before visits kept their day: take it from the instant, here and now, and keep it from then on.
        let d = ((try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil).flatMap(Visit.validDay) ?? Visit.dayKey(visitDate)
        day = d
        visitDate = Visit.anchored(visitDate, to: d)
    }
}

/// An array where an entry that can't be read is skipped instead of failing the whole array.
struct Lossy<T: Decodable>: Decodable {
    var items: [T]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let x = try? c.decode(T.self) { out.append(x) } else if (try? c.decode(Skip.self)) == nil { break }
        }
        items = out
    }
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
}

// MARK: - The store: local first, synced to the server when signed in

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var visits: [Visit] = [] { didSet { memo.visitsChanged() } }     // newest first
    @Published private(set) var wantToGo: [Place] = [] { didSet { memo.placesChanged() } }
    @Published private(set) var lists: [SpotList] = [] { didSet { memo.placesChanged() } }
    @Published private(set) var friends: [Friend] = [] { didSet { settleColours(); FirstName.know(friends) } }
    @Published private(set) var incoming: [Friend] = [] { didSet { settleColours(); requestsChanged() } }
    /// Whoever is asking has the colour they'll have as a friend: nobody changes colour on a yes.
    func settleColours() {
        let asking = incoming + Follows.shared.asking.map(\.person).filter { p in !incoming.contains { $0.id == p.id } }
        PersonColour.settle(friends + asking.filter { f in !friends.contains { $0.id == f.id } })
    }
    /// Friends is on screen, so a request that arrives now has been seen.
    var friendsOpen = false { didSet { if friendsOpen { requestsChanged(); Task { await ActivityStore.shared.load() } } } }
    private func requestsChanged() {
        if friendsOpen { AppIconBadge.seen(incoming) } else { AppIconBadge.update(incoming) }
    }
    /// Requests you've sent that they haven't said yes to yet.
    @Published private(set) var outgoing: [Friend] = []
    @Published private(set) var friendVisits: [FriendVisit] = []
    @Published private(set) var blocked: [Friend] = []
    /// The last try at your friends list didn't come back: Friends shows Retry instead of "No friends yet".
    @Published private(set) var friendsLoadFailed = false
    /// The server has said who your friends are since Chili opened. Until then an empty list means nothing.
    @Published private(set) var friendsLoaded = false
    @Published private(set) var indexes: [String: CityIndex] = [:]
    /// Cities whose count couldn't be had this launch.
    @Published private(set) var indexUnavailable: Set<String> = []
    @Published private(set) var rankings: [String: [String]] = [:] { didSet { memo.ranked = [:]; memo.overall = nil } }   // experience → place ids, best first

    /// Worked out once per change, not on every read: with thousands of visits, Home, Passport and every list row
    /// asking "been here?" or "which cities?" each render added up to seconds.
    final class Memo {
        var byPlace: [String: [Visit]]?
        var cities: [City]?
        var places: [Place]?
        var placeByID: [String: Place]?
        var ranked: [Experience: [Place]] = [:]
        var stamps: [AreaStamp]?
        var firsts: [Visit]?
        /// Each brand's best verdict, and the country each city is in (for spots saved without one).
        var verdicts: [String: Rating]?
        /// Every kind in one list, best first (Facts).
        var overall: [Facts.Ranked]?
        /// Each brand's latest visit, and each list's spots split into still to do and done.
        var latest: [String: Visit]?
        var progress: [String: ListProgress] = [:]
        var cityCountry: [String: String]?
        func visitsChanged() { verdicts = nil; overall = nil; latest = nil; progress = [:]; cityCountry = nil; firsts = nil; byPlace = nil; cities = nil; places = nil; placeByID = nil; ranked = [:]; stamps = nil }
        func placesChanged() { progress = [:]; cities = nil; places = nil; placeByID = nil }
    }
    let memo = Memo()
    @Published var cityID: String = Launch.value("-city") ?? UserDefaults.standard.string(forKey: "city") ?? "" {
        didSet { UserDefaults.standard.set(cityID, forKey: "city") }
    }
    @Published private(set) var syncing = false
    /// A short message at the top of the screen. A new one replaces the last and gets its own few seconds.
    /// Friends with something in their chat you haven't read: counted on the Friends tab.
    @Published var chatsWaiting = 0
    @Published var banner: String? { didSet { bannerIsError = false } }
    /// The banner is something that went wrong: shown with a warning mark, not a tick.
    @Published private(set) var bannerIsError = false
    func fail(_ message: String) { banner = message; bannerIsError = true }

    // MARK: Couldn't save: one error toast, with Retry, for any change that didn't reach the server

    struct RetryOffer: Equatable {
        let id = UUID(); let text: String
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }
    @Published private(set) var retryOffer: RetryOffer?
    private var retryWork: (@MainActor () async -> Void)?

    /// "Couldn't save. Retry". `again` runs the change once more and says whether it landed; if it didn't, the
    /// toast comes back. Changes that go through the sync queue never need this: the queue keeps trying by itself.
    func couldntSave(_ text: String = String(localized: "Couldn't save."), retry again: @escaping @MainActor () async -> Bool) {
        retryWork = { [weak self] in
            if await again() { self?.banner = String(localized: "Saved.") } else { self?.couldntSave(text, retry: again) }
        }
        retryOffer = RetryOffer(text: text)
    }

    /// Runs a change that talks to the server straight away. On failure it shows "Couldn't save. Retry", and Retry runs
    /// the same change again. Signed out is said plainly instead (Retry wouldn't help). Returns whether it saved.
    @discardableResult
    func saving(_ text: String = String(localized: "Couldn't save."), _ work: @escaping @MainActor () async throws -> Void) async -> Bool {
        do { try await work(); return true }
        catch let e as APIError where !e.retryable { fail(e.localizedDescription); return false }   // signed out, or refused with a reason
        catch {
            couldntSave(text) {
                do { try await work(); return true } catch { return false }
            }
            return false
        }
    }

    func retrySave() {
        guard let w = retryWork else { return }
        retryWork = nil
        retryOffer = nil
        Task { await w() }
    }

    func dropRetry(_ offer: RetryOffer) {
        guard retryOffer == offer else { return }
        retryOffer = nil
        retryWork = nil
    }

    // MARK: Undo: five seconds to take back a log, a delete or a list change

    struct UndoOffer: Equatable { let id = UUID(); let text: String }
    @Published private(set) var undoOffer: UndoOffer?
    private var undoRevert: (() -> Void)?
    /// The Undo for a log while the after-log screen is up: that screen already says it's logged, and the message would
    /// sit over its headline. It's offered when the screen closes, however it closes.
    private var heldUndo: (offer: UndoOffer, revert: () -> Void, onScreen: Bool)?
    /// Visits and lists deleted while Undo is on offer: their deletes stay queued until it goes. Sent straight away, the
    /// server would call off a visit's shared part and drop its photos, or a list's link and the people on it, and Undo
    /// couldn't bring those back.
    private var heldDeletes: Set<String> = []

    /// Holds these back until Undo goes, and lets go of any held for the offer before it. Never for long: if the message
    /// isn't there to take itself down, they go up anyway.
    private func holdDeletes(_ targets: Set<String>) {
        let had = !heldDeletes.isEmpty
        heldDeletes = targets
        if had { Task { await flush() } }
        guard !targets.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if let self, self.heldDeletes == targets { self.holdDeletes([]) }
        }
    }

    /// Leaving Chili with a delete held back: it goes up now, with the time iOS gives for finishing off, and its Undo
    /// goes with it. Closed before it's sent, it's still in the queue and goes at the next opening.
    func sendHeldDeletes() {
        guard !heldDeletes.isEmpty else { return }
        undoOffer = nil; undoRevert = nil
        heldDeletes = []
        // On a very slow connection iOS's time can run out first: ending it then is what keeps iOS from closing Chili.
        // The delete is still queued and goes at the next opening.
        var bg = UIBackgroundTaskIdentifier.invalid
        let end = { @MainActor in
            guard bg != .invalid else { return }
            UIApplication.shared.endBackgroundTask(bg)
            bg = .invalid
        }
        bg = UIApplication.shared.beginBackgroundTask(withName: "deletes") { MainActor.assumeIsolated { end() } }
        Task {
            while syncing { try? await Task.sleep(for: .milliseconds(100)) }   // one already going takes it along
            await flush()
            end()
        }
    }

    private struct Snap { var id = UUID(); let visits: [Visit]; let wantToGo: [Place]; let lists: [SpotList]; let rankings: [String: [String]]
        /// The bill on each shared visit as everyone saw it then; nil inside: it had none.
        var bills: [String: OutingBill?] = [:]
        /// Who was on it then, as everyone saw it: this phone's own copy may not know them all.
        var people: [String: [(id: String, name: String, was: String?)]] = [:]
        var guests: [String: [String]] = [:] }

    /// Runs a change and offers to take it back for five seconds. The newest change is the one Undo takes back.
    /// `held`: the after-log screen comes up next, so the offer waits until it closes (`releaseUndo`).
    @discardableResult
    func undoable<T>(_ text: String, held: Bool = false, _ change: () -> T) -> T {
        // A change of yours still on its way up is newer than what the others see: this phone's copy is the one to go back to.
        let me = Session.shared.user?.id, waiting = Set(visits.filter { sharedPartWaiting($0.id) }.compactMap(\.outingId))
        let seen = OutingStore.shared.byId.filter { !waiting.contains($0.key) }
        let snap = Snap(visits: visits, wantToGo: wantToGo, lists: lists, rankings: rankings, bills: seen.mapValues(\.bill),
                        people: seen.mapValues { o in o.people.filter { $0.id != me }.map { (id: $0.id, name: $0.name, was: $0.was) } }, guests: seen.mapValues { $0.guestNames })
        newestChange = snap.id
        let deleting = queuedDeletes
        let out = change()
        holdDeletes(queuedDeletes.subtracting(deleting))
        let after = Snap(visits: visits, wantToGo: wantToGo, lists: lists, rankings: rankings)
        let revert: () -> Void = { [weak self] in self?.restore(snap, changedTo: after) }
        guard held else { undoRevert = revert; undoOffer = UndoOffer(text: text); return out }
        // Whatever was on offer before this log goes: Undo takes back the newest change.
        undoRevert = nil; undoOffer = nil
        let offer = UndoOffer(text: text)
        heldUndo = (offer, revert, false)
        // The form was closed while its photos were still being saved: no screen came up to wait for.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if let h = self?.heldUndo, h.offer == offer, !h.onScreen { self?.releaseUndo() }
        }
        return out
    }

    /// The after-log screen is up: a held Undo waits for it to close.
    func holdUndo() { heldUndo?.onScreen = true }

    /// The after-log screen closed: the Undo that waited is offered now, for its own five seconds.
    func releaseUndo() {
        guard let h = heldUndo else { return }
        heldUndo = nil
        undoRevert = h.revert
        withAnimation(Weight.settle) { undoOffer = h.offer }
    }

    /// Undo on the after-log screen itself: the log goes, and nothing is offered afterwards.
    func undoHeld() {
        guard let h = heldUndo else { return }
        heldUndo = nil
        undoRevert = h.revert
        undo()
    }

    /// Undo for a change that isn't your visits or lists (a place flagged as closed): `revert` takes it back.
    func offerUndo(_ text: String, revert: @escaping () -> Void) {
        holdDeletes([])
        undoRevert = revert
        undoOffer = UndoOffer(text: text)
    }

    func undo() {
        guard let r = undoRevert else { return }
        undoRevert = nil
        undoOffer = nil
        r()   // takes the held deletes off the queue
        holdDeletes([])
    }

    func dropUndo(_ offer: UndoOffer) {
        guard undoOffer == offer else { return }
        undoOffer = nil
        undoRevert = nil
        holdDeletes([])
    }

    /// The newest change that can be undone, and the ones that were: photos still loading for an undone change stay off.
    private(set) var newestChange = UUID()
    private var undone: Set<UUID> = []
    /// What came in late for the newest change, for Undo to take off again.
    private var lateFiles: (change: UUID, visit: String, files: Set<String>)?

    /// Puts back what the change touched, and syncs only what differs. Anything that arrived since (a visit or a list
    /// from another phone) stays: the offer can wait minutes behind the after-log screen.
    private func restore(_ snap: Snap, changedTo after: Snap) {
        undone.insert(snap.id)
        let late = lateFiles?.change == snap.id ? lateFiles!.files : []
        if let id = lateFiles?.visit, !late.isEmpty, let i = visits.firstIndex(where: { $0.id == id }) {
            visits[i].photoFiles.removeAll(where: late.contains)
            visits[i].videoFiles.removeAll(where: late.contains)
            save()
        }
        let now = Dictionary(visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let then = Dictionary(snap.visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let made = Dictionary(after.visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let touched = Set(then.keys).union(made.keys).filter { then[$0] != made[$0] }
        var retag: Set<String> = []
        let back = snap.visits.filter { touched.contains($0.id) }.map { v -> Visit in
            // Photos that reached it since, from the library or another phone, aren't part of what's undone.
            guard let n = now[v.id], let m = made[v.id] else { return v }
            // Only what the change did goes back: a rating your other phone saved meanwhile isn't part of it.
            var v = v.edited(since: m, onto: n)
            v.photoFiles += n.photoFiles.filter { !m.photoFiles.contains($0) && !v.photoFiles.contains($0) }
            v.videoFiles += n.videoFiles.filter { !m.videoFiles.contains($0) && !v.videoFiles.contains($0) }
            // Right after signing in, this phone's copy knows only some of who came. Whoever the form found on it and kept,
            // or took off, was on it: without them Undo took them off for everyone.
            if !v.isJustMe, let id = v.outingId, let there = snap.people[id] {
                let kept = Set(m.withIds).union(Set(m.takenOff ?? []).subtracting(then[v.id]?.takenOff ?? []))
                let named = Set(m.with).union(Set(m.namesOff ?? []).subtracting(then[v.id]?.namesOff ?? []))
                // Taken off by somebody before that: Undo doesn't invite them again.
                for w in v.withIds where !m.withIds.contains(w) && !there.contains(where: { $0.id == w }) {
                    v.withIds.removeAll { $0 == w }
                    if let f = friends.first(where: { $0.id == w }) { v.with.removeAll { $0 == f.name } }
                }
                for p in there where kept.contains(p.id) && !v.withIds.contains(p.id) {
                    v.withIds.append(p.id)
                    if !v.with.contains(where: { PastVisits.sameName($0, p.name) || $0 == p.was }) { v.with.append(friends.first { $0.id == p.id }?.name ?? p.name) }
                }
                for g in snap.guests[id] ?? [] where named.contains(g) && !v.with.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { v.with.append(g) }
            }
            // Shared by the change: the server has it by now, so what's undone goes to everyone there too.
            guard !v.isJustMe, Set(v.withIds) != Set(n.withIds) || Set(v.with) != Set(n.with) || v.bill != n.bill else { return v }
            if v.outingId == nil { v.outingId = n.outingId }
            guard v.outingId != nil || sharedPartWaiting(v.id) else { return v }
            // Off goes who the change put on, and nobody else.
            v.takenOff = Array(Set(n.takenOff ?? []).union(Set(m.withIds).subtracting(then[v.id]?.withIds ?? [])).subtracting(v.withIds))
            v.namesOff = Array(Set(n.namesOff ?? []).union(Set(m.with).subtracting(then[v.id]?.with ?? [])).subtracting(v.with))
            // The bill it had, as everyone saw it. It only comes off when it's sure there was none.
            var none = then[v.id]?.outingId == nil
            if let id = v.outingId, let was = snap.bills[id] { v.bill = was; none = was == nil }
            v.clearBill = v.bill == nil && (none && n.bill != nil || then[v.id]?.clearBill == true) ? true : nil
            v.newBill = nil
            if v.bill == nil { v.paidBy = nil }
            retag.insert(v.id)
            return v
        }
        visits = (visits.filter { !touched.contains($0.id) } + back).sorted(by: Facts.newer)
        // What the undone change had added goes, on the phone and in the account.
        PhotoSync.shared.leave(late + touched.flatMap { id -> [String] in
            guard let m = made[id] else { return [] }
            let had = Set((then[id]?.photoFiles ?? []) + (then[id]?.videoFiles ?? []))
            return (m.photoFiles + m.videoFiles).filter { !had.contains($0) }
        })
        for id in touched where then[id] == nil && now[id] != nil { enqueue(.deleteVisit(id)) }
        for id in touched { if then[id] != nil, let v = visits.first(where: { $0.id == id }), now[id] != v {
            // Its delete never went up: the account has it as it was.
            enqueueVisit(id, was: now[id] ?? (pending.contains(.deleteVisit(id)) ? v : nil))
        } }
        for id in retag { enqueue(.tagOuting(id)) }
        if snap.wantToGo != after.wantToGo {
            let had = Set(snap.wantToGo.map(\.id)), got = Set(after.wantToGo.map(\.id)), have = Set(wantToGo.map(\.id))
            // In both before and after, but gone now: taken off since, so it stays off.
            let back = wantToGo.filter { !had.contains($0.id) && !got.contains($0.id) }
                + snap.wantToGo.filter { !got.contains($0.id) || have.contains($0.id) }
            if back != wantToGo { wantToGo = back; enqueue(.putList(Self.hitListKey)) }
        }
        let nowL = Dictionary(lists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // The spots and name go back; what the server knows (version, people, link) stays current, or the undo
        // would go up against an old version and be merged away.
        let listsThen = Dictionary(snap.lists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let listsMade = Dictionary(after.lists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let moved = Set(listsThen.keys).union(listsMade.keys).filter { listsThen[$0] != listsMade[$0] }
        let snapLists = lists.filter { listsThen[$0.id] == nil && !moved.contains($0.id) } + snap.lists.compactMap { l -> SpotList? in
            guard moved.contains(l.id) else { return nowL[l.id] }   // not this change's: as it is now
            guard let n = nowL[l.id] else { return l }
            var l = l
            l.serverId = n.serverId; l.shared = n.shared; l.shareUrl = n.shareUrl; l.role = n.role; l.owner = n.owner
            l.collaborators = n.collaborators; l.version = n.version; l.baseIDs = n.baseIDs; l.baseName = n.baseName
            // Changed on another phone or by a friend meanwhile: that stays.
            if let m = listsMade[l.id] {
                if n.name != m.name { l.name = n.name }
                if n.placeIDs != m.placeIDs { l.places = Self.merge(base: m.placeIDs, mine: l.places, theirs: n.places) }
            }
            return l
        }
        let thenL = Dictionary(snapLists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lists = snapLists
        for id in nowL.keys where thenL[id] == nil { enqueue(.deleteList(id)) }
        for (id, l) in thenL where nowL[id] != l { enqueue(.putList(id)) }
        if rankings != snap.rankings { rankings = snap.rankings; enqueue(.putRankings) }
        save()
    }

    @Published private var pending: [PendingOp] = []
    /// How often the server has tripped over each one since the app opened.
    private var failures: [String: Int] = [:]
    /// Changes saved on this phone that the server hasn't got yet.
    var unsynced: Int { pending.count }
    /// Changes the server refused as they were. Kept on this phone (never wiped by a sync) and offered again next launch.
    private var rejected: Set<String> = []
    /// Bumped every time a change is queued, so a send that finishes after a newer edit doesn't clear the newer one.
    private var generation: [String: Int] = [:]
    private var retryDelay: Double = 5
    private var retryTask: Task<Void, Never>?
    /// The account this data belongs to (nil when signed out). Another account signing in gets a clean phone.
    private(set) var owner: String?
    /// The data file exists but can't be read yet (the phone hasn't been unlocked since it restarted). Nothing is
    /// saved until it can be, or an empty store would be written over everything.
    private(set) var loadBlocked = false
    private let demo = AppConfig.demo

    static let hitListKey = "hit-list"

    private init() {
        #if DEBUG
        // -tz America/Los_Angeles: reads everything as if you'd flown there, to check visits keep their day.
        if let id = Launch.value("-tz"), let z = TimeZone(identifier: id) { NSTimeZone.default = z }
        #endif
        if demo { Sample.load(into: self) } else { load() }
        if demo || (visits.isEmpty && wantToGo.isEmpty && lists.isEmpty) { KindRepair.nothingToRepair() }
        // Landed somewhere else: every visit stays on the day it was, wherever you are now.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Store.shared.timeZoneChanged() }
        }
    }

    /// Moves each visit's instant back onto its own day in the new time zone. Nothing to send: the day hasn't changed.
    func timeZoneChanged() {
        var moved = false
        for i in visits.indices where visits[i].reanchor() { moved = true }
        guard moved else { return }
        visits.sort(by: Facts.newer)
        save()
    }

    // MARK: Reading

    var places: [Place] {
        if let p = memo.places { return p }
        var seen = Set<String>(), out: [Place] = []
        for p in visits.map(\.place) + wantToGo + lists.flatMap(\.places) where seen.insert(p.id).inserted { out.append(p) }
        memo.places = out
        return out
    }
    func place(_ id: String) -> Place? {
        if memo.placeByID == nil { memo.placeByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        return memo.placeByID?[id]
    }
    /// Each place's visits, newest first (visits is kept newest first).
    private var byPlace: [String: [Visit]] {
        if let b = memo.byPlace { return b }
        var b: [String: [Visit]] = [:]
        for v in visits { b[v.place.id, default: []].append(v) }
        memo.byPlace = b
        return b
    }
    func visits(at p: Place) -> [Visit] { byPlace[p.id] ?? [] }
    func visited(_ p: Place) -> Bool { byPlace[p.id] != nil }
    func isSaved(_ p: Place) -> Bool { wantToGo.contains(p) || lists.contains { $0.placeIDs.contains(p.id) } }
    /// Spots you've been, counting a brand with several outlets once.
    var spotCount: Int { Set(visits.map { Outlet.key($0.place) }).count }

    /// Cities you've logged or saved spots in, busiest first.
    var cities: [City] {
        if let c = memo.cities { return c }
        let all = visits.map(\.place) + wantToGo
        let groups = Dictionary(grouping: all, by: \.cityKey)
        // Visits per city and the latest one, in one pass (visits is newest first).
        var counts: [String: Int] = [:], latest: [String: Date] = [:]
        for v in visits { counts[v.place.cityKey, default: 0] += 1; if latest[v.place.cityKey] == nil { latest[v.place.cityKey] = v.visitDate } }
        let made = groups.map { name, ps -> (city: City, count: Int, last: Date) in
            let lats = ps.map(\.lat), lngs = ps.map(\.lng)
            let span = max(0.05, min(0.6, max((lats.max()! - lats.min()!), (lngs.max()! - lngs.min()!)) * 1.3))
            let c = City(id: name, name: name, flag: City.flag(ps.first { !$0.country.isEmpty }?.country ?? ""),
                         lat: (lats.max()! + lats.min()!) / 2, lng: (lngs.max()! + lngs.min()!) / 2, span: span)
            return (c, counts[name] ?? 0, latest[name] ?? .distantPast)
        }
        // Busiest first; a tie goes to the one you ate in most recently, then by name, so the order never shuffles
        // between launches (a dictionary has no order of its own).
        let sorted = made.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            if a.last != b.last { return a.last > b.last }
            return a.city.name < b.city.name
        }.map(\.city)
        let out = sorted.isEmpty ? [City.anywhere] : sorted
        memo.cities = out
        return out
    }
    var city: City { cities.first { $0.id == cityID } ?? cities[0] }
    /// The first handful of spots: Home stays down to the map, the four actions and one next step until there's more to
    /// say. A ranking of three, a tally of days or a goal for the year means nothing yet.
    var justStarted: Bool { visits.count < 5 && wantToGo.count < 5 }
    var cityVisits: [Visit] { visits.filter { $0.place.cityKey == city.id } }
    var cityWants: [Place] { wantToGo.filter { $0.cityKey == city.id || city.id.isEmpty } }
    func city(for p: Place) -> City { cities.first { $0.id == p.cityKey } ?? City(id: p.cityKey, name: p.cityKey, flag: City.flag(p.country), lat: p.lat, lng: p.lng, span: 0.1) }
    func spots(in c: City) -> Int { Set(visits.filter { $0.place.cityKey == c.id }.map { Outlet.key($0.place) }).count }

    /// Places first logged this calendar month, a brand with several outlets once. Old visits brought in with their
    /// own dates count for the month they happened, not this one.
    var newThisMonth: Int { firstVisits.filter { $0.isIn(year: Facts.thisYear, month: Facts.thisMonth) }.count }
    /// Your first ever visit to each place, oldest first (the yearly goal counts these).
    var firstVisits: [Visit] {
        if let f = memo.firsts { return f }
        let out = YearGoal.firsts(visits)
        memo.firsts = out
        return out
    }
    /// The cities Home isn't framed on, busiest first: what the strip under the map offers.
    var otherCities: [City] { cities.filter { $0.id != city.id } }
    /// One pin per place, everywhere you've been or want to go: what the maps draw.
    var allPins: (visited: [Place], wants: [Place]) {
        var seen = Set<String>()
        let visited = visits.compactMap { seen.insert($0.place.id).inserted ? $0.place : nil }
        return (visited, wantToGo.filter { !seen.contains($0.id) })
    }
    /// A frame that holds every spot you have, for the whole-world view.
    var worldFrame: (centre: CLLocationCoordinate2D, span: Double) {
        let ps = visits.map(\.place) + wantToGo
        let lngs = ps.map(\.lng).sorted()
        guard let latMin = ps.map(\.lat).min(), let latMax = ps.map(\.lat).max(),
              let west = lngs.first, let east = lngs.last else { return (City.anywhere.center, City.anywhere.span) }
        // Longitude wraps round: Singapore and Los Angeles are closer across the Pacific than across Africa. Frame
        // the shortest arc that holds every spot, which is the whole circle minus the widest empty gap between two.
        var gapStart = east, gap = west + 360 - east
        for (a, b) in zip(lngs, lngs.dropFirst()) where b - a > gap { gapStart = a; gap = b - a }
        let width = 360 - gap
        var mid = gapStart + gap + width / 2
        while mid > 180 { mid -= 360 }
        while mid < -180 { mid += 360 }
        let span = max(0.08, min(140, max(latMax - latMin, width) * 1.4))
        return (.init(latitude: (latMax + latMin) / 2, longitude: mid), span)
    }

    /// Area stamps: earned with your first spot in a neighbourhood.
    var stamps: [AreaStamp] {
        if let s = memo.stamps { return s }
        let s = Self.stamps(visits)
        memo.stamps = s
        return s
    }
    /// The areas you've been to for one kind of spot: a café in a dinner neighbourhood counts for both.
    func stamps(_ e: Experience?) -> [AreaStamp] { e == nil ? stamps : Self.stamps(visits.filter { $0.place.experience == e }) }

    private static func stamps(_ visits: [Visit]) -> [AreaStamp] {
        let groups = Dictionary(grouping: visits.filter { $0.place.areaName != nil }, by: { Facts.Area(city: $0.place.cityKey, name: $0.place.areaName ?? "") })
        return groups.compactMap { area, vs -> AreaStamp? in
            guard let first = vs.min(by: { Facts.newer($1, $0) }) else { return nil }
            // Every area card carries a second line, so the cards come out the same size.
            return AreaStamp(area: area.name, city: first.place.areaCityLine,
                             date: first.visitDate.formatted(.dateTime.month(.abbreviated).year()), earned: first.visitDate,
                             spots: Set(vs.map { Outlet.key($0.place) }).count, visits: vs.count, last: vs.map(\.visitDate).max() ?? first.visitDate,
                             experience: first.place.experience)
        }
        .sorted { $0.earned != $1.earned ? $0.earned > $1.earned : $0.id < $1.id }
    }

    /// Your latest visit to a place, at any of its outlets. Nil when you haven't been.
    func latestVisit(_ p: Place) -> Visit? {
        if memo.latest == nil {
            // Newest first already, so the first one seen of each brand is the latest.
            memo.latest = Dictionary(visits.map { (Outlet.key($0.place), $0) }, uniquingKeysWith: { a, _ in a })
        }
        return byPlace[p.id]?.first ?? memo.latest?[Outlet.key(p)]
    }

    /// A list's spots, the Hit list included: still to do, and done.
    func progress(_ id: String) -> ListProgress {
        if let p = memo.progress[id] { return p }
        let out: ListProgress
        if id == Self.hitListKey {
            // Everything on it is still to do; what you've ticked off is remembered on the visit that did it.
            var seen = Set(wantToGo.map(Outlet.key))
            out = ListProgress(todo: wantToGo, done: visits.filter { $0.fromHitList == true && seen.insert(Outlet.key($0.place)).inserted }.map(\.place))
        } else {
            let all = places(inList: id)
            out = ListProgress(todo: all.filter { latestVisit($0) == nil }, done: all.filter { latestVisit($0) != nil })
        }
        memo.progress[id] = out
        return out
    }

    /// Takes a spot out of the Hit list's Ticked off section. The visits stay.
    func forgetTicked(_ p: Place) {
        for i in visits.indices where visits[i].fromHitList == true && Outlet.same(visits[i].place, p) {
            let was = visits[i]
            visits[i].fromHitList = nil
            enqueueVisit(was.id, was: was)
        }
    }

    /// The country a spot ranks in, as a code ("GB"). A spot saved without one takes it from the map (Singapore, Hong
    /// Kong) or from your other spots in its city; "" when there's no telling, and those rank among themselves.
    func countryKey(_ p: Place) -> String {
        let c = p.country.trimmingCharacters(in: .whitespaces).uppercased()
        if !c.isEmpty { return c }
        if let state = Place.cityState(country: "", lat: p.lat, lng: p.lng), let code = Place.cityStates.first(where: { $0.value == state })?.key { return code }
        if memo.cityCountry == nil {
            memo.cityCountry = Dictionary(visits.filter { !$0.place.country.isEmpty && !$0.place.cityName.isEmpty }
                .map { ($0.place.cityName, $0.place.country.uppercased()) }, uniquingKeysWith: { a, _ in a })
        }
        return p.cityName.isEmpty ? "" : memo.cityCountry?[p.cityName] ?? ""
    }

    /// Your places of one kind, best first: by verdict, then in the order you gave them (see RankOrder). Across
    /// countries this is only a merge; the numbers shown are per country (see `standing`).
    func ranked(_ e: Experience) -> [Place] {
        if let r = memo.ranked[e] { return r }
        let r = workOutRanked(e)
        memo.ranked[e] = r
        return r
    }

    private func workOutRanked(_ e: Experience) -> [Place] {
        // One entry per brand: several outlets of the same place rank once, shown as the one you went to last.
        let mine = visits.filter { $0.place.experience == e }.sorted(by: Facts.newer)
        // The newest visit's place for each place ID: looked up once, not scanned for every ID in the order.
        var latestPlace: [String: Place] = [:]
        for v in mine where latestPlace[v.place.id] == nil { latestPlace[v.place.id] = v.place }
        // Its verdict is the last one you gave it (see Facts).
        var now: [String: (Place, Rating)] = [:]
        for v in mine {
            let k = Outlet.key(v.place)
            if now[k] == nil { now[k] = (v.place, v.rating) }
        }
        let order = rankings[e.rawValue] ?? []
        var placed = Set<String>(), ranked: [Place] = []
        for id in order {
            guard let p = latestPlace[id] else { continue }
            let k = Outlet.key(p)
            if placed.insert(k).inserted, let b = now[k] { ranked.append(b.0) }
        }
        // Same verdict? Then by name, so the order is the same every time (a dictionary has no order of its own).
        let rest = now.filter { !placed.contains($0.key) }.values
            .sorted { $0.1.rawValue != $1.1.rawValue ? $0.1.rawValue > $1.1.rawValue : $0.0.name < $1.0.name }.map(\.0)
        return RankOrder.byVerdict(ranked + rest) { now[Outlet.key($0)]?.1.rawValue ?? 0 }
    }

    /// The year's top five, answered: the picks take the order you chose, and each country keeps its own.
    func settleTopFive(_ e: Experience, picks: [String]) {
        rankings[e.rawValue] = RankOrder.settle(ranked(e).map { (id: $0.id, country: countryKey($0)) }, picks: picks)
        enqueue(.putRankings)
    }

    // MARK: Writing (always local first, then queued for sync)

    /// Saves a visit. Returns facts for the celebration screen. `rankPosition` is its place, from 0, among your other
    /// spots of its kind in its country.
    /// `base`: the visit as the form that edited it opened with. What wasn't changed there stays as it is here now.
    @discardableResult
    func log(_ visit: Visit, rankPosition: Int?, from base: Visit? = nil) -> LogResult {
        let area = visit.place.areaName
        let newArea = area != nil && !visits.contains { $0.place.cityKey == visit.place.cityKey && $0.place.areaName == area && $0.id != visit.id }
        // Another outlet of a place you've been is "back again", at a new location, not a new spot.
        let firstTime = !visits.contains { Outlet.same($0.place, visit.place) && $0.id != visit.id }
        let newOutlet = !firstTime && !visits.contains { $0.place.id == visit.place.id && $0.id != visit.id }
        let old = visits.first { $0.id == visit.id }
        // On your lists before this visit: worked out now, as logging takes it off the Hit list.
        let brand = Outlet.key(visit.place), cityKey = visit.place.cityKey
        func isIt(_ p: Place) -> Bool { p.id == visit.place.id || (p.cityKey == cityKey && Outlet.key(p) == brand) }
        let wanted = old == nil ? wantToGo.filter(isIt) : []
        let onLists = old == nil && firstTime ? lists.filter { $0.places.contains(where: isIt) } : []
        var visit = visit
        if let old, let base { visit = visit.edited(since: base, onto: old) }
        // Been here before: it stays the kind you have it as. Search only knows what Apple calls it, which is
        // "restaurant" for plenty of cafés.
        if old == nil, let known = visits.first(where: { $0.place.id == visit.place.id }) { visit.place = visit.place.filed(as: known.place.experience) }
        // Editing a visit keeps what it ticked off.
        visit.fromHitList = wanted.isEmpty ? old?.fromHitList : true
        visit.loggedAt = old != nil ? old?.loggedAt : visit.loggedAt ?? .now
        let before = verdict(visit.place)
        visits.removeAll { $0.id == visit.id }
        visits.append(visit)
        visits.sort(by: Facts.newer)
        if let rankPosition {
            let e = visit.place.experience, country = countryKey(visit.place)
            let others = ranked(e).filter { !Outlet.same($0, visit.place) }
            let home = others.indices.filter { countryKey(others[$0]) == country }
            // Right before the spot it beat, or right after the last one in its country.
            let at = rankPosition < home.count ? home[max(0, rankPosition)] : home.last.map { $0 + 1 } ?? others.count
            var order = others.map(\.id)
            order.insert(visit.place.id, at: at)
            rankings[e.rawValue] = order
            if let i = visits.firstIndex(where: { $0.id == visit.id }), let s = standing(of: visit.place, e) { visits[i].rank = s.pos + 1 }
        }
        for p in wanted { setHitList(p, on: false) }
        if cityID.isEmpty || !cities.contains(where: { $0.id == cityID }) { cityID = visit.place.cityKey }
        enqueueVisit(visit.id, was: old)
        if rankPosition != nil { enqueue(.putRankings) } else if let before { verdictMoved(visit.place, from: before) }
        Trips.shared.logged(visit.place)
        NudgeBook.logged(visit.place)
        #if !APPCLIP
        if old == nil { OutNow.saved(visit) }
        #endif
        // Logged from anywhere (a place page, a notification): a calendar booking it matches is done too.
        CalendarWatch.shared.sweep(store: self)
        // Visits in the month this visit was in, which isn't always this month (logging last week's dinner on the 1st).
        let (y, m) = (visit.year, visit.month), thisMonth = visits.filter { $0.isIn(year: y, month: m) }.count
        return LogResult(spotNumber: spotCount, newArea: newArea, firstTime: firstTime, visitsThisMonth: thisMonth, newOutlet: newOutlet,
                         ticked: ListTick.line(hitList: !wanted.isEmpty, lists: onLists.map { l in
                             let p = progress(l.id)
                             return ListTick(name: l.name, done: p.done.count, total: p.total)
                         }))
    }

    /// A new verdict without a comparison: the spot gives up its old place and joins the end of its new verdict's group,
    /// until you compare it. Kept where it was, a number one that dropped to Solid would sit above every other Solid spot.
    private func verdictMoved(_ p: Place, from before: Rating) {
        guard let now = verdict(p), now != before else { return }
        let gone = Set(visits.filter { Outlet.same($0.place, p) }.map(\.place.id)), k = p.experience.rawValue
        guard let order = rankings[k], order.contains(where: gone.contains) else { return }
        rankings[k] = order.filter { !gone.contains($0) }
        enqueue(.putRankings)
    }

    /// Makes one of a visit's photos its cover (the first), the one on its card and its poster.
    func setCover(_ file: String, of visitID: String) {
        guard let i = visits.firstIndex(where: { $0.id == visitID }),
              let j = visits[i].photoFiles.firstIndex(of: file), j > 0 else { return }
        visits[i].photoFiles.remove(at: j)
        visits[i].photoFiles.insert(file, at: 0)
        save()
    }

    /// Sends who came along and the bill for a saved visit (after the visit itself). Friends newly tagged get a notification.
    func shareOuting(_ visitID: String) {
        guard visits.contains(where: { $0.id == visitID }) else { return }
        enqueue(.tagOuting(visitID))
    }

    /// Links a visit you logged yourself to the shared visit a friend tagged you on.
    func link(_ visitID: String, toOuting outingId: String) {
        guard let i = visits.firstIndex(where: { $0.id == visitID }) else { return }
        let was = visits[i]
        visits[i].outingId = outingId
        enqueueVisit(visitID, was: was)
    }

    /// The same, taking the shared day and time of day with it (the server does too): otherwise the next thing saved
    /// here, before the server's copy came down, would move everyone else's visit to this one's day.
    func link(_ visitID: String, to o: Outing) {
        guard let i = visits.firstIndex(where: { $0.id == visitID }) else { return }
        visits[i].visitDate = o.visitDate
        visits[i].moment = o.moment ?? ""
        link(visitID, toOuting: o.id)
    }

    /// Somebody you typed in opened their link: on your own copy the typed name becomes them, on the bill too. Without
    /// this, "Zed" stayed next to Cleo, with an invite still to send.
    func nameGuests(from o: Outing) {
        let came = o.people.filter { $0.was != nil }
        guard !came.isEmpty, let i = visits.firstIndex(where: { $0.outingId == o.id }) else { return }
        var with = visits[i].with, ids = visits[i].withIds, bill = visits[i].bill
        for m in came {
            let typed = { (n: String) in n.caseInsensitiveCompare(m.was ?? "") == .orderedSame }
            guard with.contains(where: typed) else { continue }
            with.removeAll { typed($0) || $0 == m.name }
            with.append(m.name)
            if !ids.contains(m.id) { ids.append(m.id) }
            if let j = bill?.parts.firstIndex(where: { $0.userId == nil && typed($0.name ?? "") }), bill?.parts.contains(where: { $0.userId == m.id }) == false {
                bill?.parts[j].userId = m.id
                bill?.parts[j].name = nil
            }
        }
        guard with != visits[i].with || ids != visits[i].withIds else { return }
        visits[i].with = with; visits[i].withIds = ids; visits[i].bill = bill
        // Kept here only: the server put their name on your visit when they opened the link. Sent from here, this phone's
        // copy, which can be older than what your other phone saved, went over the newer one.
        save()
        // Opening the link made you friends: their name and photo come with that.
        if came.contains(where: { m in !friends.contains { $0.id == m.id } }) { Task { await pullFriends() } }
    }

    /// A visit of yours that the server made a shared one, and the people on it by name. Kept here only, like `nameGuests`.
    func nowShared(_ visitID: String, _ o: Outing) {
        if let i = visits.firstIndex(where: { $0.id == visitID }), visits[i].outingId != o.id { visits[i].outingId = o.id; save() }
        nameGuests(from: o)
    }

    /// What you spent is your part of the bill, whoever last changed it. Without this, a friend's new split showed on the
    /// bill and nowhere else: "You spent" and every total kept the old amount until you saved the visit yourself.
    /// An amount you typed that never came from a bill is yours, and stays. `asked`: when the server was asked for `o`.
    func takeShare(from o: Outing, asked: (count: [String: Int], waiting: Set<String>)) {
        guard let bill = o.bill, let mine = o.yourShare, !o.invited, !loadBlocked,
              let i = visits.firstIndex(where: { $0.outingId == o.id }) else { return }
        let v = visits[i], cost = v.answer("cost") ?? "", table = v.answer("costTable") ?? ""
        guard cost.isEmpty || !table.isEmpty else { return }
        // Yours on its way up, or changed since we asked: newer than this answer.
        let newer = changed(since: asked)
        guard !onItsWay(v.id), !sharedPartWaiting(v.id), !newer.contains("v:" + v.id), !newer.contains("o:" + v.id) else { return }
        func same(_ saved: String, _ amount: Double) -> Bool {
            Money.parse(saved).map { $0.symbol == bill.currency && abs($0.value - amount) < 0.005 } ?? false
        }
        guard !same(cost, mine) || !same(table, bill.total) else { return }
        let spent = Money.precise(bill.currency, mine), whole = Money.precise(bill.currency, bill.total)
        guard cost != spent || table != whole else { return }
        visits[i].answers["cost"] = spent
        visits[i].answers["costTable"] = whole
        // Never sent: this phone's copy may be older than what your other phone saved, and every phone works it out itself.
        save()
    }

    /// Links friends to a past visit (PastVisits): they're tagged, alongside whoever was on it already, and their typed
    /// name comes off the visit so nobody shows twice, as a name and as a face. If one of them already tagged you on
    /// the same visit, yours joins theirs rather than starting a second one. False when the visit isn't on this phone.
    @discardableResult
    func tagPastFriends(_ visitID: String, friends: [Friend], joining invite: Outing? = nil) -> Bool {
        guard let i = visits.firstIndex(where: { $0.id == visitID }) else { return false }
        var v = visits[i]
        if let o = invite, v.outingId == nil {
            v.outingId = o.id
            v.visitDate = o.visitDate; v.moment = o.moment ?? ""   // as in link(_:to:)
            let me = Session.shared.user?.id
            for p in o.people where p.id != me && !v.withIds.contains(p.id) { v.withIds.append(p.id) }
            for g in o.guestNames where !v.with.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { v.with.append(g) }
        }
        for f in friends where !v.withIds.contains(f.id) { v.withIds.append(f.id) }
        let named = v.with
        for f in friends {
            func first(_ n: String) -> String { n.split(separator: " ").first.map { $0.lowercased() } ?? "" }
            // You've just said it's them, so a different surname, as your contacts have it, is them too when it's the only one.
            let alike = v.with.filter { first($0) == first(f.name) }
            v.with.removeAll { PastVisits.sameName($0, f.name) || alike == [$0] }
        }
        v.namesOff = Array(Set(v.namesOff ?? []).union(named).subtracting(v.with))
        let was = visits[i]
        visits[i] = v
        enqueueVisit(visitID, was: was)
        enqueue(.tagOuting(visitID))
        return true
    }

    func deleteVisit(_ v: Visit) {
        // It ticked a spot off your Hit list: a later visit keeps the tick, otherwise the spot is still to do.
        if let gone = visits.first(where: { $0.id == v.id }), gone.fromHitList == true {
            if let i = visits.firstIndex(where: { $0.id != gone.id && $0.visitDate >= gone.visitDate && Outlet.same($0.place, gone.place) }) {
                if visits[i].fromHitList != true { let was = visits[i]; visits[i].fromHitList = true; enqueueVisit(was.id, was: was) }
            } else if !wantToGo.contains(where: { Outlet.same($0, gone.place) }) {
                setHitList(gone.place, on: true)
            }
        }
        let before = verdict(v.place)
        visits.removeAll { $0.id == v.id }
        enqueue(.deleteVisit(v.id))
        if let before { verdictMoved(v.place, from: before) }
        // The photos go once Undo has had its chance, and only if the visit didn't come back.
        let files = v.photoFiles, clips = v.videoFiles, id = v.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, !self.visits.contains(where: { $0.id == id }) else { return }
            Photos.delete(files)
            Videos.delete(clips)
        }
    }

    /// Gives a place a better neighbourhood name everywhere it's saved, and syncs what changed.
    func setArea(_ area: String, forPlace id: String) {
        for i in visits.indices where visits[i].place.id == id && visits[i].place.area != area {
            visits[i].place.area = area
            enqueue(.putPlace(visits[i].id))
        }
        if let i = wantToGo.firstIndex(where: { $0.id == id }), wantToGo[i].area != area {
            wantToGo[i].area = area
            enqueue(.putList(Self.hitListKey))
        }
        for i in lists.indices {
            guard let j = lists[i].places.firstIndex(where: { $0.id == id }), lists[i].places[j].area != area else { continue }
            lists[i].places[j].area = area
            enqueue(.putList(lists[i].id))
        }
    }

    /// Gives a place its city (and country, if it had none) everywhere it's saved, and syncs what changed.
    func setCity(_ city: String, country: String, forPlace id: String) {
        func fix(_ p: inout Place) -> Bool {
            var changed = false
            if p.city != city { p.city = city; changed = true }
            if p.country.isEmpty, !country.isEmpty { p.country = country; changed = true }
            return changed
        }
        for i in visits.indices where visits[i].place.id == id {
            if fix(&visits[i].place) { enqueue(.putPlace(visits[i].id)) }
        }
        if let i = wantToGo.firstIndex(where: { $0.id == id }), fix(&wantToGo[i]) { enqueue(.putList(Self.hitListKey)) }
        for i in lists.indices {
            guard let j = lists[i].places.firstIndex(where: { $0.id == id }), fix(&lists[i].places[j]) else { continue }
            enqueue(.putList(lists[i].id))
        }
    }

    /// Re-files a place under another kind everywhere it's saved: it leaves the old ranking and joins the end of the new one.
    func setExperience(_ e: Experience, forPlace id: String) {
        var old: Experience?
        for i in visits.indices where visits[i].place.id == id && visits[i].place.experience != e {
            old = visits[i].place.experience
            if visits[i].place.cuisine == visits[i].place.experience.single { visits[i].place.cuisine = e.single }
            visits[i].place.experience = e
            enqueue(.putPlace(visits[i].id))
        }
        if let i = wantToGo.firstIndex(where: { $0.id == id }), wantToGo[i].experience != e {
            wantToGo[i].experience = e
            enqueue(.putList(Self.hitListKey))
        }
        for i in lists.indices {
            guard let j = lists[i].places.firstIndex(where: { $0.id == id }), lists[i].places[j].experience != e else { continue }
            lists[i].places[j].experience = e
            enqueue(.putList(lists[i].id))
        }
        if let old {
            rankings[old.rawValue]?.removeAll { $0 == id }
            if rankings[e.rawValue] != nil, !(rankings[e.rawValue]!.contains(id)) { rankings[e.rawValue]!.append(id) }
            enqueue(.putRankings)
        }
    }

    func setHitList(_ p: Place, on: Bool) {
        HitSince.set([p.id], on: on)
        if on { if !wantToGo.contains(p) { wantToGo.insert(p, at: 0) } } else { wantToGo.removeAll { $0 == p }; WantReasons.shared.set(p.id, friend: nil) }
        enqueue(.putList(Self.hitListKey))
    }

    func toggle(_ p: Place, in list: SpotList) {
        guard let i = lists.firstIndex(where: { $0.id == list.id }) else { return }
        if let j = lists[i].places.firstIndex(of: p) { lists[i].places.remove(at: j) } else { lists[i].places.append(p) }
        enqueue(.putList(list.id))
    }

    /// A friend's trip, kept as a list.
    func addList(_ name: String, emoji: String, with p: Place) {
        let l = SpotList(id: "list-" + UUID().uuidString.prefix(12).lowercased(), name: name, emoji: emoji, places: [p])
        SavedLists.add(l.id)
        lists.insert(l, at: 0)
        enqueue(.putList(l.id))
    }

    /// A new, empty list (from Home's New list); returns its ID so the app can open it.
    @discardableResult
    func newList(_ name: String, with p: Place? = nil) -> String {
        let l = SpotList(id: "list-" + UUID().uuidString.prefix(12).lowercased(), name: name, emoji: "", places: p.map { [$0] } ?? [])
        lists.insert(l, at: 0)
        enqueue(.putList(l.id))
        return l.id
    }

    /// "Save all to Chili" from someone's shared list: a new list of yours with all of it. Returns its ID.
    @discardableResult
    func newList(_ name: String, places ps: [Place]) -> String {
        var seen = Set<String>()
        let l = SpotList(id: "list-" + UUID().uuidString.prefix(12).lowercased(), name: name, emoji: "",
                         places: ps.filter { seen.insert($0.id).inserted })
        SavedLists.add(l.id)
        lists.insert(l, at: 0)
        enqueue(.putList(l.id))
        return l.id
    }

    /// Several spots onto the Hit list in one change (one sync, not one per spot). Returns how many were new.
    @discardableResult
    func addToHitList(_ ps: [Place]) -> Int {
        var have = Set(wantToGo.map(\.id))
        let more = ps.filter { have.insert($0.id).inserted }
        guard !more.isEmpty else { return 0 }
        wantToGo.insert(contentsOf: more, at: 0)
        HitSince.set(more.map(\.id), on: true)
        enqueue(.putList(Self.hitListKey))
        return more.count
    }

    // MARK: Public lists (G2): a web page anyone can open, and "Save all to Chili" for people with the app

    /// Your shared list with the most spots: the "Steal my list" story card links to it.
    var bestSharedList: SpotList? {
        lists.filter(\.isShared).max { $0.places.count < $1.places.count }
    }

    /// Turns a list's public page on or off. On, the server gives it a link (shareUrl) to send. Shows "Couldn't save.
    /// Retry" when it doesn't land. Returns whether it did.
    @discardableResult
    func setShared(_ id: String, on: Bool) async -> Bool {
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return false }
        if demo {
            lists[i].shared = on
            if on, lists[i].shareUrl == nil { lists[i].shareUrl = AppConfig.apiBase.appending(path: "l/demo-\(id)").absoluteString }
            return true
        }
        guard !lists[i].isEditor else { return false }
        return await saving(on ? String(localized: "Couldn't share the list.") : String(localized: "Couldn't stop sharing it.")) { [weak self] in
            try await self?.putOwnNow(id) { $0.shared = on }
        }
    }

    /// What the server said about a list (its id, link, people and version), kept without touching the spots: an
    /// edit made while this was on its way stays, and goes up next against this version.
    private func adoptServer(_ out: ListDTO.Out, for id: String) {
        if id == Self.hitListKey { hitVersion = out.version; hitBase = out.items.map { $0.place.place.id }; save(); return }
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[i].serverId = out.listId ?? lists[i].serverId
        lists[i].shared = out.shared
        lists[i].shareUrl = out.shareUrl
        lists[i].role = out.role ?? lists[i].role
        lists[i].owner = out.owner ?? lists[i].owner
        lists[i].collaborators = out.collaborators ?? lists[i].collaborators
        if let v = out.version { lists[i].version = v; lists[i].baseIDs = out.items.map { $0.place.place.id }; lists[i].baseName = out.name }
        save()
    }

    /// A refused list change as an error "saving" can show: the server's own words, or busy for a 5xx.
    static func listError(_ status: Int, _ data: Data) -> APIError {
        struct F: Decodable { let error: String? }
        if status >= 500 || status == 429 { return .server(APIError.busy) }
        return .server((try? JSONDecoder().decode(F.self, from: data))?.error ?? String(localized: "That didn't work. Try again."))
    }

    func renameList(_ id: String, to name: String) {
        guard let i = lists.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        lists[i].name = name
        enqueue(.putList(id))
    }

    /// Adds or takes away a spot on any list, the Hit list included.
    func set(_ p: Place, inList id: String, on: Bool) {
        if id == Self.hitListKey { setHitList(p, on: on); return }
        guard let l = lists.first(where: { $0.id == id }) else { return }
        if l.placeIDs.contains(p.id) != on { toggle(p, in: l) }
    }

    /// The spots on a list, the Hit list included.
    func places(inList id: String) -> [Place] {
        id == Self.hitListKey ? wantToGo : (lists.first { $0.id == id }?.places ?? [])
    }

    func deleteList(_ l: SpotList) {
        lists.removeAll { $0.id == l.id }
        enqueue(.deleteList(l.id))
    }

    // MARK: Friends and safety

    /// Sends a friend request by code (or says yes, if they'd already asked you) and says how it went in the banner.
    /// `key` comes with someone's own invite link: with it, saying yes makes you friends at once.
    /// Returns whether it went through; with no connection, an invite that was waiting keeps waiting.
    @discardableResult
    /// `then` hears who it was and whether you're friends already, in place of the banner: the card the invite came on says it.
    func acceptInvite(_ code: String, key: String? = nil, then: ((Friend, Bool) -> Void)? = nil) async -> Bool {
        struct Body: Encodable { let code: String; let key: String? }
        struct R: Decodable { let friend: Friend; let status: String? }
        let ok = await saving {
            let r: R
            do { r = try await API.call("POST", "/friends/invite", body: Body(code: code, key: key)) }
            catch let e as APIError {
                // Refused with a reason: asking again won't change it.
                if case .server = e, !e.retryable { InviteWaiting.clear(code: code) }
                throw e
            }
            InviteWaiting.clear(code: code)
            PersonColour.became(r.friend.id, from: code)
            let name = FirstName.of(r.friend.name), friends = r.status != "requested"
            if friends { await FriendProfiles.shared.meet(r.friend); self.nowFriends(r.friend) } else { Push.askForFriends(); await self.pullFriends() }
            if let then { then(r.friend, friends); return }
            self.banner = friends ? String(localized: "You and \(name) are friends now.")
                                  : String(localized: "Request sent. \(name) gets it in Chili and just says yes.")
        }
        return ok
    }

    /// Asks someone to be friends. "requested", "friends" (they'd already asked you), or nil when it didn't go through.
    func requestFriend(_ id: String) async -> String? {
        struct R: Decodable { let status: String }
        var status: String?
        await saving(String(localized: "Couldn't send the request.")) {
            let r: R = try await API.call("POST", "/friends/\(id)/request", body: [String: String]())
            status = r.status
            if r.status == "requested" { Push.askForFriends() }
            await self.pullFriends()
        }
        return status
    }

    /// "Not now" on a request, or taking back one you sent: the request goes, nobody is told.
    func dropRequest(_ f: Friend) {
        incoming.removeAll { $0.id == f.id }
        outgoing.removeAll { $0.id == f.id }
        enqueue(.unfriend(f.id))
    }

    /// Yes to somebody who asked. Nothing moves until the server has it: the row says it's on its way (FriendYes), then that
    /// you're friends. If it doesn't go through, the request is still where it was.
    @discardableResult
    func acceptRequest(_ f: Friend) async -> Bool {
        guard incoming.contains(where: { $0.id == f.id }), FriendYes.shared.begin(f) else { return false }
        if demo { try? await Task.sleep(for: .milliseconds(500)); FriendYes.shared.done(f); nowFriends(f); return true }
        let ok = await saving {
            _ = try await API.call("POST", "/friends/\(f.id)/accept", as: API.Empty.self)
            await FriendProfiles.shared.meet(f)
            // By Retry, perhaps long after the first tap.
            FriendYes.shared.done(f)
            self.nowFriends(f)
        }
        if !ok {
            FriendYes.shared.failed(f)
            // Refused, most likely because they took it back: what's really waiting.
            Task { await self.pullFriends() }
        }
        return ok
    }

    /// The server says you're friends: this phone knows it too, before it has asked for the whole list again. Their page is
    /// fetched at the same time, so it's ready by the time it's opened.
    func nowFriends(_ f: Friend) {
        // Any list of friends already on its way here was written before this.
        generation["f:" + f.id, default: 0] += 1
        withAnimation(Weight.fade) {
            // Friends first, so their colour is never without an owner in between.
            if !friends.contains(where: { $0.id == f.id }) { friends.append(f) }
            incoming.removeAll { $0.id == f.id }
            outgoing.removeAll { $0.id == f.id }
        }
        save()
        guard !demo else { return }
        Task { if Follows.on { _ = await FriendProfiles.shared.loadPage(f) } else { await FriendProfiles.shared.load(f, force: true) } }
        Task { await pullFriends() }
    }

    #if DEBUG
    /// -requests (demo): two people asking, one you've asked.
    func seedRequests() {
        incoming = [Friend(id: "r-sam", name: "Sam Okafor", mutualFriends: 3, spots: 42), Friend(id: "r-lena", name: "Lena Fischer", mutualFriends: 1),
                    Friend(id: "r-kai", name: "Kai Tan", mutualFriends: 2, spots: 8)]
        outgoing = [Friend(id: "r-noor", name: "Noor Haddad")]
    }
    #endif

    // Removing, blocking and unblocking go through the same queue as visits: done offline, they still reach the
    // server once you're back, and a refresh in the meantime can't quietly bring the person back.
    func removeFriend(_ f: Friend) async {
        enqueue(.unfriend(f.id))
        friendEnded(f)
        Follows.shared.drop(f.id)
    }

    /// Not friends any more: what only friends share goes from this phone.
    func friendEnded(_ f: Friend) {
        friends.removeAll { $0.id == f.id }
        friendVisits.removeAll { $0.friend.id == f.id }
        Leaderboards.shared.drop(f.id)
        Chats.shared.drop(f.id)
        Social.shared.drop(f.id)
    }
    func outgoingEnded(_ f: Friend) { outgoing.removeAll { $0.id == f.id } }

    /// Blocked, or removed and the server hasn't heard yet: what it sends back may still have them.
    var hiddenPeople: Set<String> { Set(pending.compactMap(\.hidesFriend)).union(blocked.map(\.id)) }

    /// Keeps a friend, without their visits in your feed or alerts about them.
    func setMuted(_ f: Friend, _ on: Bool) async {
        await saving {
            let _: API.Empty = try await API.call(on ? "PUT" : "DELETE", "/friends/\(f.id)/mute")
            if let i = self.friends.firstIndex(where: { $0.id == f.id }) { self.friends[i].muted = on }
            let name = TasteMatch.first(f.name)
            if on {
                self.friendVisits.removeAll { $0.friend.id == f.id }
                self.save()
                self.banner = String(localized: "Muted \(name). Their visits stay out of your feed, and they aren't told.")
            } else {
                await self.pullFriends()
                self.banner = String(localized: "\(name) is back in your feed.")
            }
        }
    }

    func block(_ f: Friend) async {
        friends.removeAll { $0.id == f.id }
        incoming.removeAll { $0.id == f.id }
        friendVisits.removeAll { $0.friend.id == f.id }
        if !blocked.contains(where: { $0.id == f.id }) { blocked.append(f) }
        enqueue(.block(f.id))
        FriendProfiles.shared.reset()
        Follows.shared.drop(f.id)
        Leaderboards.shared.drop(f.id)
        Chats.shared.drop(f.id)
        Social.shared.drop(f.id)
        Task { await Social.shared.refresh() }
        banner = String(localized: "Blocked \(f.name). They can't see your visits and you won't see theirs.")
    }

    func unblock(_ f: Friend) async {
        blocked.removeAll { $0.id == f.id }
        enqueue(.unblock(f.id))
    }

    /// Reported from this phone since Chili opened. The feed keeps pages of its own, and the server leaves these out of the next one.
    @Published private(set) var reportedVisits: Set<String> = []
    func report(visit: FriendVisit?, user: Friend?, reason: String) async {
        struct Body: Encodable { let visitId: String?; let userId: String?; let reason: String }
        await saving {
            let _: API.Empty = try await API.call("POST", "/reports", body: Body(visitId: visit?.id, userId: user?.id, reason: reason))
            if let visit { self.reportedVisits.insert(visit.id); self.friendVisits.removeAll { $0.id == visit.id } }
            self.banner = ReportReason.thanks(reason)
        }
    }

    // MARK: City index (how much of a city you've covered)

    func loadIndex(for c: City) async {
        guard !demo, !c.id.isEmpty, indexes[c.id] == nil, !indexUnavailable.contains(c.id) else { return }
        struct R: Decodable { let index: CityIndex }
        if let r: R = try? await API.call("GET", "/index", query: ["name": c.name, "lat": "\(c.lat)", "lng": "\(c.lng)"]),
           r.index.total > 0 {
            indexes[c.id] = r.index
            save()
        } else {
            // No count this time (a village OpenStreetMap barely covers, or the counter is busy). Say so plainly
            // instead of "Counting…" forever; the next launch tries again.
            indexUnavailable.insert(c.id)
        }
    }

    // MARK: Sync
    //
    // Every change is saved here first, then queued and sent. The rules that keep it safe:
    // - A change leaves the queue only once the server has it (a 2xx from our server, not a hotel wifi page).
    // - The server busy or down (5xx, 429): the change stays queued and is tried again with a growing pause.
    // - The server refusing it (400, 403, 413, 422...): it stays on this phone, never wiped by a sync, and is
    //   offered again next launch.
    // - While anything is still on its way up, your copy wins over the server's.

    fileprivate enum PendingOp: Codable, Equatable {
        case putVisit(String), deleteVisit(String), putList(String), deleteList(String)
        case block(String), unblock(String), unfriend(String)
        /// Who came along (friends tagged by id, other names) and the bill, for a visit: sent after the visit itself.
        case tagOuting(String)
        /// Your ranking's order, whole.
        case putRankings
        /// A visit's place tidied (its area, city or kind): only that goes, never the rest of this phone's copy.
        case putPlace(String)
        var target: String {
            switch self {
            case .putVisit(let id), .deleteVisit(let id), .putPlace(let id): "v:" + id
            case .tagOuting(let id): "o:" + id
            case .putRankings: "r:order"
            case .putList(let id), .deleteList(let id): "l:" + id
            case .block(let id), .unblock(let id), .unfriend(let id): "f:" + id
            }
        }
        var isDelete: Bool {
            switch self { case .deleteVisit, .deleteList, .unblock, .unfriend: true; default: false }
        }
        var isPut: Bool {
            switch self { case .putVisit, .putList: true; default: false }
        }
        /// Someone you've blocked or removed while it's still on its way to the server.
        var hidesFriend: String? {
            switch self { case .block(let id), .unfriend(let id): id; default: nil }
        }
    }

    /// Visits changed here and not on the server yet, as they were before: only what's different goes up. The rest of this
    /// phone's copy may be older than what your other phone saved, and used to go over it.
    private var bases: [String: Visit] = [:]
    /// The Hit list as the server last had it, for the same reason: see `SpotList.version`.
    private var hitVersion: Int64?
    private var hitBase: [String]?

    /// A changed visit on its way up. `was`: how it was before; nil for a new one, which goes whole.
    private func enqueueVisit(_ id: String, was: Visit?) {
        if var was, bases[id] == nil, !rejected.contains("v:" + id), !pending.contains(.putVisit(id)) {
            // Its place was tidied and that hasn't gone yet: it goes with this.
            if pending.contains(.putPlace(id)) { was.place.area += " " }
            bases[id] = was
        }
        enqueue(.putVisit(id))
    }

    private func enqueue(_ op: PendingOp) {
        // The whole visit is going up already, or was refused and is offered again whole: the place goes with it.
        var op = op
        if case .putPlace(let id) = op, rejected.contains(op.target) || pending.contains(.putVisit(id)) { op = .putVisit(id) }
        pending.removeAll { $0.target == op.target }
        pending.append(op)
        // The tags on a visit go after the visit itself, or the server hasn't got it to tag.
        if case .putVisit(let id) = op, let i = pending.firstIndex(of: .tagOuting(id)) { pending.append(pending.remove(at: i)) }
        rejected.remove(op.target)
        generation[op.target, default: 0] += 1
        save()
        Task { await flush() }
    }

    /// Visits and lists whose delete is still queued.
    private var queuedDeletes: Set<String> {
        Set(pending.filter { switch $0 { case .deleteVisit, .deleteList: true; default: false } }.map(\.target))
    }

    /// What was changed on this phone since `before` was noted, even if it has gone up in the meantime. An answer the
    /// server was asked for back then may be older than these, so this phone's copy stands.
    func changed(since before: (count: [String: Int], waiting: Set<String>)) -> Set<String> {
        before.waiting.union(generation.filter { before.count[$0.key, default: 0] != $0.value }.keys)
    }
    var changeMark: (count: [String: Int], waiting: Set<String>) { (generation, Set(pending.map(\.target))) }

    /// A visit that isn't on the server yet (still queued, or refused): photo backup waits for it.
    func onItsWay(_ visitID: String) -> Bool {
        let t = "v:" + visitID
        return rejected.contains(t) || pending.contains { $0.target == t }
    }

    /// Pushes queued changes. Safe to call any time; does nothing offline or signed out.
    func flush() async {
        guard !demo, !loadBlocked, API.token != nil, !syncing else { return }
        syncing = true
        let who = owner
        defer { syncing = false; save() }
        while let op = pending.first(where: { !($0.isDelete && heldDeletes.contains($0.target)) }) {
            guard owner == who, API.token != nil else { return }
            let sentAt = generation[op.target, default: 0]
            let status: Int
            do { status = try await send(op) } catch APIError.offline {
                // No answer. iOS only says so when the network itself goes and comes back, which weak signal, a hotel's
                // wifi or a server restarting never does: so it's tried again, every half minute at most.
                retryLater(atMost: 30)
                return
            } catch { return }   // signed out: signing in tries again
            guard owner == who else { return }                    // signed out while it was sending
            if (200..<300).contains(status) || (op.isDelete && (status == 404 || status == 410)) {
                finished(op, sentAt: sentAt)
                switch op {
                case .putVisit(let id) where !pending.contains(op):
                    bases[id] = nil
                    // Your part of the bill, worked out here, on the copy that came back.
                    if let o = visits.first(where: { $0.id == id })?.outingId.flatMap({ OutingStore.shared.byId[$0] }) { nameGuests(from: o); takeShare(from: o, asked: changeMark) }
                case .deleteVisit(let id) where !pending.contains(op): bases[id] = nil
                default: break
                }
            } else if [400, 403, 404, 409, 410, 413, 422].contains(status) {
                // The server won't take it as it is. Keep it here rather than lose it, and offer it again next launch.
                if op.isPut { rejected.insert(op.target) }
                finished(op, sentAt: sentAt)
            } else {
                // 5xx, 429, 408: busy or down. Keep it queued and try again after a pause.
                if status == 500, passOver(op) { continue }
                retryLater()
                return
            }
        }
        retryDelay = 5
        Task { await PhotoSync.shared.run() }
    }

    /// Takes a sent change off the queue, unless it was changed again while it was sending (then the newer copy stays).
    private func finished(_ op: PendingOp, sentAt: Int) {
        failures[op.target] = nil
        guard generation[op.target, default: 0] == sentAt else { return }
        pending.removeAll { $0.target == op.target }
    }

    /// One the server trips over every time (a note with a character it can't store, say) used to hold up everything saved
    /// after it, for good. After three tries it goes to the back, with the tags that need its visit first, and the rest go on.
    private func passOver(_ op: PendingOp) -> Bool {
        failures[op.target, default: 0] += 1
        guard failures[op.target, default: 0] >= 3 else { return false }
        var own = [op]
        if case .putVisit(let id) = op, pending.contains(.tagOuting(id)) { own.append(.tagOuting(id)) }
        guard pending.contains(where: { !own.contains($0) && failures[$0.target, default: 0] < 3 && !($0.isDelete && heldDeletes.contains($0.target)) }) else {
            Task { await PhotoSync.shared.run() }   // photos of the visits that did get there
            return false
        }
        pending.removeAll { own.contains($0) }
        pending += own
        return true
    }

    private func retryLater(atMost longest: Double = 300) {
        guard retryTask == nil else { return }
        let wait = min(retryDelay, longest)
        retryDelay = min(retryDelay * 2, 300)
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            self?.retryTask = nil
            await self?.flush()
        }
    }

    /// Your own visit is still on its way to the server.
    func visitWaiting(_ visitID: String) -> Bool { pending.contains { $0.target == "v:" + visitID } }
    /// Who came or the bill, changed here and not on the server yet.
    func sharedPartWaiting(_ visitID: String) -> Bool { pending.contains { $0.target == "o:" + visitID } }

    private func send(_ op: PendingOp) async throws -> Int {
        switch op {
        case .putVisit(let id):
            guard let v = visits.first(where: { $0.id == id }) else { return 200 }   // gone since; nothing to send
            let base = bases[id]
            let (status, data) = try await API.sendReading("PUT", "/visits/\(id)", body: VisitDTO(v, since: base))
            // What your other phone saved comes back with the answer. Not over anything changed here while it was sending.
            struct R: Decodable { let visit: VisitDTO.Out }
            if (200..<300).contains(status), base != nil, let r = try? JSONDecoder.api.decode(R.self, from: data),
               let i = visits.firstIndex(where: { $0.id == id }), visits[i] == v {
                let l = visits[i]
                var new = Self.fresh(r.visit, over: l, photos: l.photoFiles)
                new.videoFiles = l.videoFiles
                visits[i] = new
                visits.sort(by: Facts.newer)
            }
            return status
        case .putPlace(let id):
            guard let v = visits.first(where: { $0.id == id }) else { return 200 }
            var body = VisitDTO(v)
            body.placeOnly = true
            return try await API.send("PUT", "/visits/\(id)", body: body)
        case .tagOuting(let id):
            // Made Just me since: there's nobody to tag.
            guard let v = visits.first(where: { $0.id == id }), !v.isJustMe else { return 200 }
            // Friends go by id; only the names that aren't a friend go as guests, so nobody shows up twice.
            let body = OutingTagBody(friendIds: v.withIds, guests: guestNames(v.with, tagged: v.withIds), bill: v.bill,
                                     clearBill: v.bill == nil && v.clearBill == true ? true : nil, newBill: v.bill != nil && v.newBill == true ? true : nil,
                                     takenOff: (v.takenOff ?? []).filter { !v.withIds.contains($0) }, namesOff: v.namesOff ?? [])
            let (status, data) = try await API.sendReading("PUT", "/outings/by-visit/\(id)", body: body)
            // The visit now belongs to a shared visit: remember which, so the Together section can show it.
            struct R: Decodable { struct O: Decodable { let id: String; var bill: OutingBill? = nil; var paidBy: String? = nil }; let outing: O?; let billKept: Bool? }
            if (200..<300).contains(status), v.newBill == true, let i = visits.firstIndex(where: { $0.id == id }), visits[i].bill == v.bill {
                visits[i].newBill = nil
                // Somebody had split it already, and this phone hadn't heard: theirs stays, and what you spent follows it.
                if (try? JSONDecoder.api.decode(R.self, from: data))?.billKept == true {
                    visits[i].bill = nil
                    banner = String(localized: "The bill was split already, so that one stays.")
                }
            }
            if (200..<300).contains(status), let i = visits.firstIndex(where: { $0.id == id }), visits[i].clearBill != nil { visits[i].clearBill = nil }
            // Gone from the server: said once, so a friend putting them back later isn't undone from here.
            if (200..<300).contains(status), let i = visits.firstIndex(where: { $0.id == id }), visits[i].takenOff != nil || visits[i].namesOff != nil {
                let ids = Set(visits[i].takenOff ?? []).subtracting(v.takenOff ?? []), names = Set(visits[i].namesOff ?? []).subtracting(v.namesOff ?? [])
                visits[i].takenOff = ids.isEmpty ? nil : Array(ids)
                visits[i].namesOff = names.isEmpty ? nil : Array(names)
            }
            if (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data),
               let i = visits.firstIndex(where: { $0.id == id }), visits[i].outingId != r.outing?.id, let o = r.outing {
                visits[i].outingId = o.id
                OutingStore.shared.forget(o.id)
            }
            if (200..<300).contains(status), let who = v.paidBy, let o = (try? JSONDecoder.api.decode(R.self, from: data)) {
                // Who paid, once the bill is there. Said by somebody already, that stands, unless this is a new bill.
                let fresh = v.newBill == true && o.billKept != true
                if !who.isEmpty, let out = o.outing, out.bill != nil, o.billKept != true, out.paidBy == nil || fresh {
                    struct P: Encodable { let who: String }
                    func later() { if fresh, let i = visits.firstIndex(where: { $0.id == id }) { visits[i].newBill = true } }
                    let said: Int
                    do { said = try await API.send("PUT", "/outings/\(out.id)/payer", body: P(who: who)) } catch { later(); throw error }
                    // Busy or down: the whole of it goes again, which changes nothing that's there already.
                    if said >= 500 || said == 429 || said == 408 || said == 401 { later(); return said }
                }
                if let i = visits.firstIndex(where: { $0.id == id }), visits[i].paidBy == who { visits[i].paidBy = nil }
            }
            // The faces on the visit's card follow who's on it now.
            if (200..<300).contains(status), let shared = visits.first(where: { $0.id == id })?.outingId {
                Task { _ = await OutingStore.shared.get(shared) }
            }
            return status
        case .putRankings:
            return try await API.send("PUT", "/rankings", body: RankingsBody(rankings: rankings))
        case .deleteVisit(let id):
            return try await API.send("DELETE", "/visits/\(id)")
        case .putList(let id):
            return try await sendList(id)
        case .deleteList(let id):
            // Someone else's list isn't yours to delete: you step off it.
            if let sid = Self.editorServerId(id) { return try await API.send("POST", "/lists/by-id/\(sid)/leave") }
            return try await API.send("DELETE", "/lists/\(id)")
        case .block(let id):
            return try await API.send("POST", "/blocks/\(id)")
        case .unblock(let id):
            return try await API.send("DELETE", "/blocks/\(id)")
        case .unfriend(let id):
            return try await API.send("DELETE", "/friends/\(id)")
        }
    }

    /// Photos that came back from the account backup (a new phone or a reinstall).
    func attachPhotos(_ byVisit: [String: [String]]) {
        for (id, files) in byVisit {
            guard let i = visits.firstIndex(where: { $0.id == id }) else { continue }
            visits[i].photoFiles += files.filter { !visits[i].photoFiles.contains($0) }
        }
        save()
    }

    func attachVideos(_ byVisit: [String: [String]]) {
        for (id, files) in byVisit {
            guard let i = visits.firstIndex(where: { $0.id == id }) else { continue }
            visits[i].videoFiles += files.filter { !visits[i].videoFiles.contains($0) }
        }
        save()
    }

    /// Photos and clips that were still coming in when the visit was logged. Undone since: the files go.
    func addLate(photos files: [String], clips: [String], to id: String, change: UUID?) {
        guard !(change.map(undone.contains) ?? false), let i = visits.firstIndex(where: { $0.id == id }) else { Photos.delete(files); Videos.discard(clips); return }
        let room = max(0, 10 - visits[i].photoFiles.count), clipRoom = max(0, Videos.perVisit - visits[i].videoFiles.count)
        visits[i].photoFiles += files.prefix(room)
        visits[i].videoFiles += clips.prefix(clipRoom)
        if let change, change == newestChange {
            lateFiles = (change, id, (lateFiles?.change == change ? lateFiles!.files : []).union(files).union(clips))
        }
        Photos.delete(Array(files.dropFirst(room))); Videos.discard(Array(clips.dropFirst(clipRoom)))
        save()
        Task { await PhotoSync.shared.run() }
    }

    private func listBody(_ id: String) -> ListDTO? {
        if id == Self.hitListKey {
            return ListDTO(name: "Hit list", emoji: "📌", items: wantToGo.map { .init(placeKey: $0.id, place: .init($0)) },
                           baseVersion: hitVersion, checkVersion: hitVersion == nil ? nil : true)
        }
        guard let l = lists.first(where: { $0.id == id }) else { return nil }
        // Always with the version it started from. Not known (an older list, or changed on another phone): 0, which
        // a list with collaborators turns away with the latest, so nothing of theirs is written over.
        return ListDTO(name: l.name, emoji: l.emoji, items: l.places.map { .init(placeKey: $0.id, place: .init($0)) },
                       baseVersion: l.serverId == nil && l.version == nil ? nil : (l.version ?? 0),
                       // One only you edit is checked too: your other phone may have changed it.
                       checkVersion: l.version == nil || l.baseIDs == nil ? nil : true)
    }

    // MARK: Lists friends edit together (R2)

    /// Lists you edit but someone else owns go by "with-<server id>" on this phone.
    static let editorPrefix = "with-"
    static func editorServerId(_ id: String) -> String? {
        id.hasPrefix(editorPrefix) ? String(id.dropFirst(editorPrefix.count)) : nil
    }

    /// The list a push or link names by its server id.
    func list(serverId: String) -> SpotList? { lists.first { $0.serverId == serverId } }

    /// Both sides' changes since `base`: everything either of you added stays; what either of you took off stays off.
    /// Their order first, then your additions. Without a base (never synced), nothing is taken off: it's a union.
    static func merge(base: [String]?, mine: [Place], theirs: [Place]) -> [Place] {
        let mineIDs = Set(mine.map(\.id))
        let baseIDs = base.map(Set.init) ?? mineIDs.intersection(theirs.map(\.id))
        let takenOffByMe = baseIDs.subtracting(mineIDs)
        var out = theirs.filter { !takenOffByMe.contains($0.id) }
        var have = Set(out.map(\.id))
        for p in mine where !baseIDs.contains(p.id) && have.insert(p.id).inserted { out.append(p) }
        return out
    }

    /// A 409: the list as it is now on the server, with this phone's changes laid over it.
    private func mergeConflict(_ id: String, with latest: ListDTO.Out) {
        if id == Self.hitListKey {
            let theirs = latest.items.map { $0.place.place }, ids = Set(theirs.map(\.id))
            let merged = Self.merge(base: hitBase, mine: wantToGo, theirs: theirs)
            // Newest first, as it's added to.
            let list = merged.filter { !ids.contains($0.id) } + merged.filter { ids.contains($0.id) }
            if list.map(\.id) != wantToGo.map(\.id) { wantToGo = list }
            hitVersion = latest.version; hitBase = theirs.map(\.id)
            save()
            return
        }
        guard let i = lists.firstIndex(where: { $0.id == id }) else { return }
        let merged = Self.merge(base: lists[i].baseIDs, mine: lists[i].places, theirs: latest.items.map { $0.place.place })
        if let was = lists[i].baseName, was == lists[i].name { lists[i].name = latest.name }
        adoptServer(latest, for: id)
        lists[i].places = merged
        save()
    }

    /// One list up to the server, from the sync queue. Yours goes by its key; one you edit by its server id. If
    /// someone changed it meanwhile (409), their copy comes back: it's merged with yours and sent once more. Never
    /// written over. Still out of date after that: tried again later, as for a busy server.
    private func sendList(_ id: String) async throws -> Int {
        for attempt in 0..<2 {
            guard let body = listBody(id) else { return 200 }   // gone since; nothing to send
            let editing = Self.editorServerId(id)
            let path = editing.map { "/lists/by-id/\($0)/items" } ?? "/lists/\(id)"
            let (status, data) = try await API.sendReading("PUT", path, body: body)
            if (200..<300).contains(status) {
                if let out = try? JSONDecoder.api.decode(ListDTO.Out.self, from: data) { adoptServer(out, for: id) }
                return status
            }
            if status == 409, let c = try? JSONDecoder.api.decode(ListDTO.Conflict.self, from: data) {
                mergeConflict(id, with: c.list)
                if attempt == 0 { continue }
                return 503
            }
            // Taken off a list you were editing (or it was deleted): it goes from this phone too.
            if editing != nil, status == 404 || status == 403 {
                lists.removeAll { $0.id == id }
                return 200
            }
            return status
        }
        return 503
    }

    /// Owner only: who can edit the list with you (your friends). Shows "Couldn't save. Retry" when it doesn't land.
    @discardableResult
    func setEditors(_ id: String, _ ids: [String]) async -> Bool {
        guard let i = lists.firstIndex(where: { $0.id == id }), !lists[i].isEditor else { return false }
        if demo {
            lists[i].collaborators = friends.filter { ids.contains($0.id) }
            lists[i].role = "owner"
            return true
        }
        return await saving(String(localized: "Couldn't update who edits it.")) { [weak self] in
            try await self?.putOwnNow(id) { $0.collaboratorIds = ids }
        }
    }

    /// Steps off a list someone else owns. It goes from this phone now and from the server when the queue sends it.
    func leaveList(_ l: SpotList) {
        guard l.isEditor else { return }
        lists.removeAll { $0.id == l.id }
        enqueue(.deleteList(l.id))
    }

    /// Your own list, sent now (not queued) with one change to the body: sharing it, or who edits it. A 409 is merged
    /// and sent once more, as in the queue.
    private func putOwnNow(_ id: String, _ change: (inout ListDTO) -> Void) async throws {
        for attempt in 0..<2 {
            guard var body = listBody(id) else { return }
            change(&body)
            let (status, data) = try await API.sendReading("PUT", "/lists/\(id)", body: body)
            if (200..<300).contains(status) {
                if let out = try? JSONDecoder.api.decode(ListDTO.Out.self, from: data) { adoptServer(out, for: id) }
                return
            }
            if status == 409, attempt == 0, let c = try? JSONDecoder.api.decode(ListDTO.Conflict.self, from: data) {
                mergeConflict(id, with: c.list)
                continue
            }
            throw Self.listError(status, data)
        }
    }

    /// Pull to refresh: push what's waiting, take the server's copy, and let photos follow on their own, so the
    /// refresh control lets go as soon as the rows are fresh.
    func refresh() async {
        await pullEverything(waitForPhotos: false)
    }

    /// The server's copy of a visit, with what only this phone knows: who was tagged by id, and the split as you set it.
    private static func fresh(_ o: VisitDTO.Out, over l: Visit?, photos: [String]) -> Visit {
        var v = o.visit(photos: photos)
        guard let l else { return v }
        v.withIds = l.withIds; v.bill = l.bill
        v.takenOff = l.takenOff; v.namesOff = l.namesOff; v.clearBill = l.clearBill; v.newBill = l.newBill; v.paidBy = l.paidBy
        v.loggedAt = l.loggedAt ?? v.loggedAt
        // A server that doesn't say: what you chose on this phone stands.
        if o.justMe == nil { v.justMe = l.justMe }
        v.openTable = l.openTable
        // Logged before the day went up with visits: this phone's day stands over one read from the instant.
        if o.answers?[Visit.dayAnswer] == nil, let d = l.day { v.pin(to: d) }
        return v
    }

    /// When the server's copy last came down.
    private var pulledAt: Date?
    private var pulling = false

    /// Back in Chili after a while: whatever your other phone saved meanwhile comes down before you change anything here.
    func pullIfStale() async {
        guard !pulling, pulledAt.map({ Date.now.timeIntervalSince($0) > 30 }) ?? true else { return }
        await pullEverything(waitForPhotos: false)
    }

    /// Before anything is tidied without being asked: this phone has the server's copy (or nobody's signed in).
    func caughtUp() async -> Bool {
        for _ in 0..<60 {
            if demo || API.token == nil || pulledAt != nil { return true }
            try? await Task.sleep(for: .seconds(1))
        }
        return false
    }

    /// After sign-in and on launch: push local changes, then take the server's copy.
    func pullEverything(waitForPhotos: Bool = true) async {
        guard !demo, !loadBlocked, API.token != nil else { return }
        pulling = true
        defer { pulling = false }
        await flush()
        let who = owner, asked = changeMark
        do {
            struct VR: Decodable { let visits: Lossy<VisitDTO.Out> }
            struct LR: Decodable { let lists: Lossy<ListDTO.Out> }
            let vr: VR = try await API.call("GET", "/visits")
            let lr: LR = try await API.call("GET", "/lists")
            // Not there on an older server: this phone's order stands.
            let order: RankingsBody? = try? await API.call("GET", "/rankings")
            guard owner == who else { return }   // signed out or switched account while this was loading
            // What's still on its way up, worked out now, after the wait, and what went up during it: on a slow
            // connection the server's answer can be from before you logged, so something logged meanwhile is kept.
            let waiting = Set(pending.map(\.target)).union(rejected).union(changed(since: asked))

            let photoIndex = Dictionary(visits.map { ($0.id, $0.photoFiles) }, uniquingKeysWith: { a, _ in a })
            // Kept on this phone only: who was tagged by id, and the split as you set it.
            let localIndex = Dictionary(visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let videoIndex = Dictionary(visits.map { ($0.id, $0.videoFiles) }, uniquingKeysWith: { a, _ in a })
            Reactions.shared.rememberServerIds(vr.visits.items.compactMap { o in o.id.map { (clientKey: o.clientKey, id: $0) } })
            var merged: [Visit] = [], have = Set<String>()
            for o in vr.visits.items where !waiting.contains("v:" + o.clientKey) && have.insert(o.clientKey).inserted {
                var v = Self.fresh(o, over: localIndex[o.clientKey], photos: photoIndex[o.clientKey] ?? PhotoIndex.files(for: o.clientKey))
                v.videoFiles = videoIndex[o.clientKey] ?? PhotoIndex.clips(for: o.clientKey)
                merged.append(v)
            }
            // Yours wins for anything still on its way up (an edit the server hasn't got yet, a visit it refused).
            // A delete on its way up isn't here, so the server's old copy doesn't come back either.
            for v in visits where waiting.contains("v:" + v.id) && have.insert(v.id).inserted { merged.append(v) }
            visits = merged.sorted(by: Facts.newer)
            // Worked out on the phone from the shared visit: again on the fresh copy, so totals don't step back and forth.
            for o in OutingStore.shared.byId.values { nameGuests(from: o); takeShare(from: o, asked: asked) }

            if !waiting.contains("l:" + Self.hitListKey) {
                if let hit = lr.lists.items.first(where: { $0.clientKey == Self.hitListKey && !$0.isEditor }) {
                    wantToGo = hit.items.map { $0.place.place }
                    hitVersion = hit.version; hitBase = hit.items.map { $0.place.place.id }
                }
            }
            // A list with a change still on its way up stays as this phone has it, version and all: the change goes
            // up against the version it was made on, and the server's 409 brings any newer edits to merge.
            let local = lists.filter { waiting.contains("l:" + $0.id) }
            lists = lr.lists.items.filter { !($0.clientKey == Self.hitListKey && !$0.isEditor) && !waiting.contains("l:" + $0.localID) }
                .map(\.spotList) + local
            await pullFriends()
            guard owner == who else { return }   // the same again: what follows is the last person's
            if let order, !waiting.contains(PendingOp.putRankings.target) { takeRankings(order.rankings ?? [:]) }
            rebuildRankings()
            // The server has never had your order (or lost it): it gets this phone's.
            if let order, order.rankings == nil, rankings.values.contains(where: { !$0.isEmpty }) { enqueue(.putRankings) }
            save()
            pulledAt = .now
            if waitForPhotos { await PhotoSync.shared.run(download: true) } else { Task { await PhotoSync.shared.run(download: true) } }
        } catch {}   // signed out on the server: already dealt with (API.raw)
    }

    func pullFriends() async {
        guard !demo, API.token != nil else { return }
        struct FR: Decodable { let friends: [Friend]; let incoming: [Friend]; let outgoing: [Friend]? }
        struct Feed: Decodable { let items: Lossy<FeedItem> }
        struct BR: Decodable { let blocked: [Friend] }
        let who = owner, asked = changeMark
        // All three at once: one after the other, a slow line took three times as long to show who's asking.
        async let friendsAnswer: FR? = try? await API.call("GET", "/friends")
        async let feedAnswer: Feed? = try? await API.call("GET", "/feed")
        async let blocksAnswer: BR? = try? await API.call("GET", "/blocks")
        let fr = await friendsAnswer, feed = await feedAnswer, br = await blocksAnswer
        // Signed out or switched account while these were loading: they belong to someone else now.
        guard owner == who, API.token != nil else { return }
        if fr != nil || !Task.isCancelled { friendsLoadFailed = fr == nil }
        if fr != nil, !friendsLoaded { friendsLoaded = true }
        // Someone you've just blocked or removed stays gone, even if the server hasn't heard yet.
        // Anyone blocked never shows up here either, whatever a feed or friends list sends back.
        // The same for someone blocked, removed or unblocked while this was loading.
        let meanwhile = Set(changed(since: asked).filter { $0.hasPrefix("f:") }.map { String($0.dropFirst(2)) })
        let gone = Set(pending.compactMap(\.hidesFriend)).union((br?.blocked ?? blocked).map(\.id))
            .union(meanwhile.filter { id in !friends.contains { $0.id == id } })
        if let fr {
            // Said yes to while this was on its way: friends already, whatever this older answer says.
            let new = friends.filter { f in meanwhile.contains(f.id) && !fr.friends.contains { $0.id == f.id } }
            let now = fr.friends.filter { !gone.contains($0.id) } + new, already = Set(now.map(\.id))
            let asking = fr.incoming.filter { !gone.contains($0.id) && !already.contains($0.id) }
            let asked = (fr.outgoing ?? []).filter { !gone.contains($0.id) && !already.contains($0.id) }
            friends = now
            // Somebody asking comes in softly instead of pushing the page down under your thumb.
            withAnimation(Weight.fade) {
                if incoming != asking { incoming = asking }
                if outgoing != asked { outgoing = asked }
            }
        }
        if let feed {
            friendVisits = feed.items.items.map(\.friendVisit).filter { !gone.contains($0.friend.id) }
            Reactions.shared.feedArrived()
        }
        if let br {
            let unblocking = Set(pending.compactMap { op -> String? in if case .unblock(let id) = op { return id } else { return nil } })
                .union(meanwhile.filter { id in !blocked.contains { $0.id == id } })
            let blocking = blocked.filter { f in (pending.contains(.block(f.id)) || meanwhile.contains(f.id)) && !br.blocked.contains { $0.id == f.id } }
            blocked = br.blocked.filter { !unblocking.contains($0.id) } + blocking
        }
        save()
        await Follows.shared.loadRequests()
    }

    /// `rankings` is nil when the server has none yet.
    private struct RankingsBody: Codable { var rankings: [String: [String]]? }

    /// The order from the server, from whichever phone you ranked on last. Spots only this phone has placed go on the end.
    private func takeRankings(_ theirs: [String: [String]]) {
        for (k, order) in theirs where !order.isEmpty {
            let known = Set(order)
            let next = order + (rankings[k] ?? []).filter { !known.contains($0) }
            if rankings[k] != next { rankings[k] = next }
        }
    }

    /// An account from before the order was kept: ranks come back as numbers on each visit; turn them into an order.
    private func rebuildRankings() {
        for e in Experience.allCases where rankings[e.rawValue]?.isEmpty ?? true {
            let ranked = visits.filter { $0.place.experience == e && $0.rank != nil }.sorted { $0.rank! < $1.rank! }
            var seen = Set<String>()
            rankings[e.rawValue] = ranked.map(\.place.id).filter { seen.insert($0).inserted }
        }
    }

    // MARK: Whose data this is

    /// On launch, for data saved before builds kept an owner: it belongs to whoever is signed in.
    func claim(_ id: String) {
        guard !demo, owner == nil else { return }
        owner = id
        unpark(id)   // Chili was closed in the middle of signing in: what was put aside still comes back
        save()
    }

    /// Before an account's data comes down. Data from before sign-in (spots you logged first) joins the account;
    /// anything this account hadn't synced when it last signed out comes back.
    func adopt(owner id: String) {
        guard !demo else { return }
        owner = id
        unpark(id)
        save()
    }

    /// Sign-out: forget this account's data on this phone (photos stay, in case you sign back in).
    func wipeLocal() {
        retryTask?.cancel(); retryTask = nil
        // A save still being written belongs to the account going away: let it land, then remove the file.
        Self.writer.sync {}
        // An Undo still on offer belongs to that account too.
        undoOffer = nil; undoRevert = nil; heldUndo = nil; heldDeletes = []
        visits = []; wantToGo = []; lists = []; friends = []; incoming = []; outgoing = []; friendVisits = []; blocked = []
        friendsLoaded = false; friendsLoadFailed = false
        Reactions.shared.reset()
        ClosedPlaces.shared.reset()
        bases = [:]; hitVersion = nil; hitBase = nil
        rankings = [:]; pending = []; rejected = []; generation = [:]; failures = [:]; cityID = ""; owner = nil
        UserDefaults.standard.removeObject(forKey: "home.lastName")   // MapName's
        loadBlocked = false
        try? FileManager.default.removeItem(at: Self.file)
    }

    /// Something here isn't in the account yet, so nothing may say it's backed up.
    var unsent: Bool { !pending.isEmpty || !rejected.isEmpty || PhotoSync.shared.unsent }

    /// Signing out with changes the server hasn't got yet (offline, or it was down): they're put aside for this
    /// account, not deleted, and come back the next time it signs in on this phone.
    func park(for id: String) {
        guard !demo, !loadBlocked, !pending.isEmpty || !rejected.isEmpty else { return }
        if let data = try? JSONEncoder.api.encode(snapshot()) {
            try? data.write(to: Self.parked(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// After deleting the account: nothing of it is kept.
    func discardParked(for id: String) { try? FileManager.default.removeItem(at: Self.parked(id)) }

    private func unpark(_ id: String) {
        let url = Self.parked(id)
        guard let data = try? Data(contentsOf: url), let s = try? JSONDecoder.api.decode(Saved.self, from: data) else { return }
        let targets = Set(s.pending.map(\.target)).union(s.rejected ?? [])
        for v in s.visits where targets.contains("v:" + v.id) {
            visits.removeAll { $0.id == v.id }
            visits.append(v)
            if let b = s.bases?[v.id] { bases[v.id] = b }
        }
        visits.sort(by: Facts.newer)
        if targets.contains(PendingOp.putRankings.target) { rankings = s.rankings }
        if targets.contains("l:" + Self.hitListKey) { wantToGo = s.wantToGo + wantToGo.filter { !s.wantToGo.contains($0) }; hitVersion = s.hitVersion; hitBase = s.hitBase }
        for l in s.lists where targets.contains("l:" + l.id) {
            lists.removeAll { $0.id == l.id }
            lists.append(l)
        }
        for f in s.blocked where s.pending.contains(.block(f.id)) && !blocked.contains(where: { $0.id == f.id }) { blocked.append(f) }
        for op in s.pending where !pending.contains(where: { $0.target == op.target }) {
            pending.append(op)
            generation[op.target, default: 0] += 1
        }
        for t in s.rejected ?? [] where !pending.contains(where: { $0.target == t }) { rejected.insert(t) }
        try? FileManager.default.removeItem(at: url)
    }

    private static func parked(_ id: String) -> URL {
        let safe = String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init)).prefix(64)
        return file.deletingLastPathComponent().appendingPathComponent("parked-\(safe).json")
    }

    // MARK: Persistence (a JSON file, protected by iOS file encryption)

    private struct Saved: Codable {
        var visits: [Visit] = [], wantToGo: [Place] = [], lists: [SpotList] = [], friends: [Friend] = [], incoming: [Friend] = []
        var friendVisits: [FriendVisit] = [], blocked: [Friend] = [], indexes: [String: CityIndex] = [:], rankings: [String: [String]] = [:]
        var pending: [PendingOp] = []
        var owner: String? = nil
        var rejected: [String]? = nil
        var bases: [String: Visit]? = nil, hitVersion: Int64? = nil, hitBase: [String]? = nil

        init() {}
        /// Forgiving: a field this build can't read is left empty instead of losing the whole file.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            visits = (try? c.decode(Lossy<Visit>.self, forKey: .visits))?.items ?? []
            wantToGo = (try? c.decode(Lossy<Place>.self, forKey: .wantToGo))?.items ?? []
            lists = (try? c.decode(Lossy<SpotList>.self, forKey: .lists))?.items ?? []
            friends = (try? c.decode(Lossy<Friend>.self, forKey: .friends))?.items ?? []
            incoming = (try? c.decode(Lossy<Friend>.self, forKey: .incoming))?.items ?? []
            friendVisits = (try? c.decode(Lossy<FriendVisit>.self, forKey: .friendVisits))?.items ?? []
            blocked = (try? c.decode(Lossy<Friend>.self, forKey: .blocked))?.items ?? []
            indexes = (try? c.decode([String: CityIndex].self, forKey: .indexes)) ?? [:]
            rankings = (try? c.decode([String: [String]].self, forKey: .rankings)) ?? [:]
            pending = (try? c.decode(Lossy<PendingOp>.self, forKey: .pending))?.items ?? []
            owner = (try? c.decodeIfPresent(String.self, forKey: .owner)) ?? nil
            rejected = (try? c.decodeIfPresent([String].self, forKey: .rejected)) ?? nil
            bases = (try? c.decodeIfPresent([String: Visit].self, forKey: .bases)) ?? nil
            hitVersion = (try? c.decodeIfPresent(Int64.self, forKey: .hitVersion)) ?? nil
            hitBase = (try? c.decodeIfPresent([String].self, forKey: .hitBase)) ?? nil
        }
    }

    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("store.json")
    }

    private func load() {
        let url = Self.file
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url) else {
            // There, but locked: iOS opened the app in the background before the phone was first unlocked.
            // Don't save over it; read it as soon as the phone is unlocked.
            loadBlocked = true
            NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Store.shared.loadAfterUnlock() }
            }
            return
        }
        guard let s = try? JSONDecoder.api.decode(Saved.self, from: data) else {
            // Damaged beyond reading: keep a copy instead of quietly writing an empty store over it.
            let copy = url.deletingLastPathComponent().appendingPathComponent("store-damaged-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: copy)
            return
        }
        visits = s.visits.sorted(by: Facts.newer); wantToGo = s.wantToGo; lists = s.lists; friends = s.friends; incoming = s.incoming
        friendVisits = s.friendVisits; blocked = s.blocked; indexes = s.indexes; rankings = s.rankings; pending = s.pending
        owner = s.owner; bases = s.bases ?? [:]; hitVersion = s.hitVersion; hitBase = s.hitBase
        // Anything the server refused last time is offered again: a newer build or server may take it now.
        for t in s.rejected ?? [] where !pending.contains(where: { $0.target == t }) {
            let id = String(t.dropFirst(2))
            if t.hasPrefix("v:"), visits.contains(where: { $0.id == id }) { pending.append(.putVisit(id)) }
            else if t.hasPrefix("l:"), id == Self.hitListKey || lists.contains(where: { $0.id == id }) { pending.append(.putList(id)) }
        }
    }

    private func loadAfterUnlock() {
        guard loadBlocked else { return }
        loadBlocked = false
        load()
        Task { await pullEverything() }
    }

    private func snapshot() -> Saved {
        var s = Saved()
        s.visits = visits; s.wantToGo = wantToGo; s.lists = lists; s.friends = friends; s.incoming = incoming
        s.friendVisits = friendVisits; s.blocked = blocked; s.indexes = indexes; s.rankings = rankings; s.pending = pending
        s.owner = owner; s.rejected = rejected.isEmpty ? nil : Array(rejected)
        s.bases = bases.isEmpty ? nil : bases; s.hitVersion = hitVersion; s.hitBase = hitBase
        return s
    }

    /// Several changes in one go (an import, a sync) are written once, at the end of this turn of the run loop, and the
    /// encoding and writing happen off the main thread, in order. With thousands of visits, encoding the whole store on
    /// every tap was a visible hitch.
    func save() {
        guard !demo, !loadBlocked, !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            saveScheduled = false
            guard !demo, !loadBlocked else { return }
            let snap = snapshot(), url = Self.file
            Self.writer.async {
                if let data = try? JSONEncoder.api.encode(snap) {
                    try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
            }
            PhotoIndex.save(visits)
            SpotlightIndex.refresh(self)
        }
    }
    private var saveScheduled = false
    private static let writer = DispatchQueue(label: "chili.store.save", qos: .utility)

    /// The app is going to the background: whatever is waiting is written before iOS suspends it.
    func saveNow() {
        guard !demo, !loadBlocked else { return }
        let snap = snapshot(), url = Self.file
        Self.writer.sync {
            if let data = try? JSONEncoder.api.encode(snap) {
                try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        PhotoIndex.save(visits)
    }

    /// For demo mode only.
    func seedDemo(visits: [Visit], wants: [Place], lists: [SpotList], friends: [Friend], feed: [FriendVisit], indexes: [String: CityIndex]) {
        self.visits = visits.sorted(by: Facts.newer); wantToGo = wants; self.lists = lists
        self.friends = friends; friendVisits = feed; self.indexes = indexes
        if cityID.isEmpty { cityID = DemoSpots.homeCity }
    }

    /// A .chili backup coming back. Visits this phone hasn't got (by client key) are added; a visit already here is left
    /// as it is. Lists are merged by ID (missing spots added), the hit list is joined, and rankings fill in where this
    /// phone has none. Everything is queued for sync in one go and saved once, so 5,000 visits don't mean 5,000 writes.
    func restore(visits new: [Visit], wantToGo wants: [Place], lists incoming: [SpotList], rankings ranks: [String: [String]]) -> (visits: Int, lists: Int, wants: Int) {
        var ops: [PendingOp] = []
        let have = Set(visits.map(\.id))
        var seen = Set<String>()
        let fresh = new.filter { !have.contains($0.id) && seen.insert($0.id).inserted }
        if !fresh.isEmpty {
            visits = (visits + fresh).sorted(by: Facts.newer)
            ops += fresh.map { .putVisit($0.id) }
        }
        let haveW = Set(wantToGo.map(\.id))
        let addW = wants.filter { !haveW.contains($0.id) && !visited($0) }
        if !addW.isEmpty { wantToGo += addW; ops.append(.putList(Self.hitListKey)) }
        var newLists = 0
        // Someone else's list you edited isn't yours to bring back.
        for l in incoming where l.id != Self.hitListKey && (Self.editorServerId(l.id) == nil || lists.contains { $0.id == l.id }) {
            if let i = lists.firstIndex(where: { $0.id == l.id }) {
                let ids = Set(lists[i].placeIDs)
                let more = l.places.filter { !ids.contains($0.id) }
                if !more.isEmpty { lists[i].places += more; ops.append(.putList(l.id)) }
            } else {
                // Comes back as yours alone: the old public link and server id belonged to the list as it was.
                var l = l
                l.serverId = nil; l.shared = nil; l.shareUrl = nil
                l.role = nil; l.owner = nil; l.collaborators = nil; l.version = nil; l.baseIDs = nil; l.baseName = nil
                lists.append(l); newLists += 1; ops.append(.putList(l.id))
            }
        }
        let before = rankings
        for (k, order) in ranks {
            let mine = rankings[k] ?? []
            let known = Set(mine)
            let more = order.filter { !known.contains($0) }
            if !more.isEmpty { rankings[k] = mine + more }
        }
        if rankings != before { ops.append(.putRankings) }
        let targets = Set(ops.map(\.target))
        pending.removeAll { targets.contains($0.target) }
        pending += ops
        for t in targets { rejected.remove(t); generation[t, default: 0] += 1 }
        save()
        Task { await flush() }
        return (fresh.count, newLists, addW.count)
    }

    #if DEBUG
    /// `-wrongArea`: demo visits as they were saved before 30 Dec 2026, with the area Apple Maps led us to.
    func seedWrongArea() {
        guard demo, visits.count > 4 else { return }
        visits[0].place = Place(id: "wrong-1", name: "Lune Lounge", experience: .coffee, cuisine: "Coffee", area: "Bur Dubai", lat: 25.2028826, lng: 55.2505697, city: "Dubai", country: "AE")
        visits[1].place = Place(id: "wrong-2", name: "The Bombay Canteen", experience: .restaurant, cuisine: "Indian", area: "Trade World, Kamla Mills Compound, Lower Parel", lat: 19.003119, lng: 72.828047, city: "Mumbai", country: "IN")
        visits[2].place = Place(id: "wrong-3", name: "Dishoom Shoreditch", experience: .restaurant, cuisine: "Indian", area: "Hackney", lat: 51.5245995, lng: -0.0770893, city: "London", country: "GB")
        // A new id each time: Hong Kong's are looked up once each.
        visits[3].place = Place(id: "wrong-\(UUID().uuidString)", name: "Kam's Roast Goose", experience: .restaurant, cuisine: "Cantonese", area: "Po Wah Commercial Centre", lat: 22.2777, lng: 114.1753, city: "Hong Kong", country: "HK")
        visits[4].place = Place(id: "wrong-5", name: "Naked for Satan", experience: .bar, cuisine: "Bar", area: "Nicholls Ward", lat: -37.7985, lng: 144.9780, city: "Fitzroy", country: "AU")
    }

    /// -seedVisits 5000: synthetic visits for scale testing, on this phone only. Never queued for sync, and only when
    /// signed out or in demo mode, so nothing reaches an account.
    func seedSynthetic(_ n: Int) {
        guard API.token == nil || demo else { banner = "Sign out first: seeded visits stay on this phone."; return }
        let cities: [(String, String, Double, Double)] = [("Singapore", "SG", 1.30, 103.83), ("London", "GB", 51.51, -0.12),
                                                         ("Tokyo", "JP", 35.68, 139.76), ("New York", "US", 40.73, -73.99),
                                                         ("Paris", "FR", 48.86, 2.35), ("Melbourne", "AU", -37.81, 144.96)]
        let areas = ["Old Town", "Riverside", "Market Quarter", "Hill Street", "Harbour", "Garden District", "Station Road", "North End"]
        let cuisines = ["Japanese", "Italian", "Thai", "Mexican", "Korean", "Indian", "French", "Chinese", "Vietnamese", "Spanish"]
        let words = ["Ember", "Salt", "Copper", "Juniper", "Fig", "Olive", "Smoke", "Lantern", "Pepper", "Saffron", "Ivy", "Brass"]
        let ends = ["Kitchen", "House", "Room", "Table", "Bar", "Bakery", "Diner", "Social", "Club", "Canteen"]
        var rng = SystemRandomNumberGenerator()
        // About one place for every three visits, so revisits and rankings are realistic too.
        let placeCount = max(1, n / 3)
        let places: [Place] = (0..<placeCount).map { i in
            let c = cities[i % cities.count]
            let e = Experience.allCases[i % 3]
            return Place(id: "seed-place-\(i)", name: "\(words[i % words.count]) \(ends[(i / words.count) % ends.count]) \(i)",
                         experience: e, cuisine: e == .restaurant ? cuisines[i % cuisines.count] : e.single,
                         area: areas[(i / 7) % areas.count], lat: c.2 + Double.random(in: -0.08...0.08, using: &rng),
                         lng: c.3 + Double.random(in: -0.08...0.08, using: &rng), city: c.0, country: c.1)
        }
        let fiveYears: TimeInterval = 5 * 365 * 86_400
        let seeded: [Visit] = (0..<n).map { i in
            let p = places[Int.random(in: 0..<placeCount, using: &rng)]
            let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-Double.random(in: 0...fiveYears, using: &rng)))
            return Visit(id: "seed-\(i)", place: p, visitDate: day, moment: p.experience.moments.randomElement(using: &rng) ?? "",
                         rating: Rating.allCases.randomElement(using: &rng) ?? .solid, rank: nil, vibes: [], answers: [:], note: "", with: [])
        }
        visits = (visits.filter { !$0.id.hasPrefix("seed-") } + seeded).sorted(by: Facts.newer)
        save()
        banner = "Seeded \(n) visits on this phone."
    }
    #endif

    /// A summary of everything you've logged, for "Export everything".
    func exportFile() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Chili export.json")
        // Its own encoder: changing the shared one's formatting would pretty-print store.json and every request after.
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        struct Export: Encodable { let visits: [Visit]; let hitList: [Place]; let lists: [SpotList] }
        guard let data = try? e.encode(Export(visits: visits, hitList: wantToGo, lists: lists)) else { return nil }
        try? data.write(to: url)
        return url
    }
}

struct LogResult {
    let spotNumber: Int
    let newArea: Bool
    let firstTime: Bool
    let visitsThisMonth: Int
    /// Back at a brand you know, at one of its other locations.
    var newOutlet = false
    /// "Ticked off your Hit list", when the place was on one of your lists.
    var ticked: String? = nil
    /// You placed it yourself, by answering which of two wins.
    var compared = false
}

/// Which photo and video files belong to which visit. Kept apart from the synced data so sign-out doesn't orphan them.
enum PhotoIndex {
    private struct Index {
        let name: String
        var cache: [String: [String]]? = nil
        private var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name) }
        mutating func all() -> [String: [String]] {
            if let cache { return cache }
            let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
            cache = read
            return read
        }
        mutating func save(_ visits: [Visit], _ files: (Visit) -> [String]) {
            let before = all()
            var now = before
            for v in visits { let f = files(v); now[v.id] = f.isEmpty ? nil : f }
            // Nothing new: no write (this runs after every change to the store).
            if now == before { return }
            cache = now
            if let data = try? JSONEncoder().encode(now) { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        }
        mutating func wipe() { cache = [:]; try? FileManager.default.removeItem(at: file) }
    }
    private static var photos = Index(name: "photo-index.json"), videos = Index(name: "video-index.json")
    static func files(for visitID: String) -> [String] { photos.all()[visitID] ?? [] }
    static func clips(for visitID: String) -> [String] { videos.all()[visitID] ?? [] }
    static func save(_ visits: [Visit]) { photos.save(visits, \.photoFiles); videos.save(visits, \.videoFiles) }
    static func wipe() { photos.wipe(); videos.wipe() }
}

// MARK: - Wire formats

struct PlaceDTO: Codable {
    func same(as o: PlaceDTO) -> Bool {
        key == o.key && name == o.name && experience == o.experience && cuisine == o.cuisine && area == o.area && city == o.city
            && country == o.country && lat == o.lat && lng == o.lng
    }
    var key: String, name: String, experience: Experience
    var cuisine: String?, area: String?, city: String?, country: String?
    var lat: Double?, lng: Double?, applePlaceId: String?
    init(_ p: Place) {
        key = p.id; name = p.name; experience = p.experience; cuisine = p.cuisine; area = p.area
        city = p.city; country = p.country; lat = p.lat; lng = p.lng; applePlaceId = p.id
    }
    var place: Place {
        Place(id: applePlaceId ?? key, name: name, experience: experience, cuisine: cuisine ?? experience.single, area: area ?? "",
              lat: lat ?? 0, lng: lng ?? 0, city: city ?? "", country: country ?? "")
    }
}

extension Visit {
    /// The answers key the day travels under to the server and back. Never shown: it's taken out on the way in.
    static let dayAnswer = "_day"
    /// And the one that says it ticked the place off your Hit list. An older app shows it with the visit's other
    /// answers, so it reads as words there: "From: Hit list".
    static let fromAnswer = "From"
    static let fromHitListValue = "Hit list"
    /// An undated visit, which an older app shows as words too: "When: Before Chili".
    static let whenAnswer = "When"
    static let beforeChiliValue = "Before Chili"
}

struct VisitDTO: Encodable {
    let place: PlaceDTO
    let visitDate: Date
    let verdict: Int
    let rank: Int?
    let moment: String?
    let vibes: [String]
    let answers: [String: String]
    let withNames: [String]
    let note: String?
    /// Left out when there isn't one, which keeps whatever the server has: null would mean "leave it".
    let outingId: String?
    /// Left out until it's been chosen, so nothing here can show friends a visit another phone set to Just me.
    let justMe: Bool?
    /// Everyone on the shared visit sees all of this one. Left out until the form has said so.
    let openTable: Bool?
    /// Only the place is new (its area, city or kind): the server leaves the rest of the visit as it has it.
    var placeOnly: Bool? = nil
    /// What's different from the copy it was edited on: the server takes only those. Nil: a new visit, taken whole.
    var changed: [String]? = nil
    var changedAnswers: [String]? = nil
    var baseNames: [String]? = nil

    init(_ v: Visit, since base: Visit?) {
        self.init(v)
        guard let base else { return }
        let b = VisitDTO(base)
        var c: [String] = []
        if !place.same(as: b.place) { c.append("place") }
        if visitDate != b.visitDate { c.append("visitDate") }
        if verdict != b.verdict { c.append("verdict") }
        if rank != b.rank { c.append("rank") }
        if moment != b.moment { c.append("moment") }
        if vibes != b.vibes { c.append("vibes") }
        if (note ?? "") != (b.note ?? "") { c.append("note") }
        if withNames != b.withNames { c.append("withNames"); baseNames = b.withNames }
        if justMe != b.justMe { c.append("justMe") }
        if outingId != b.outingId { c.append("outingId") }
        changed = c
        changedAnswers = Set(answers.keys).union(b.answers.keys).filter { answers[$0] != b.answers[$0] }.sorted()
    }
    init(_ v: Visit) {
        justMe = v.justMe; openTable = v.openTable
        place = .init(v.place); visitDate = v.visitDate; verdict = v.rating.rawValue; rank = v.rank
        // The day rides along in answers (the server keeps them as they are), so another phone or a reinstall
        // gets the day you logged, not the one the instant falls on where it's read.
        moment = v.moment; vibes = v.vibes; withNames = v.with; note = v.note.isEmpty ? nil : v.note
        var a = v.answers
        a[Visit.dayAnswer] = v.day ?? Visit.dayKey(v.visitDate)
        if v.fromHitList == true { a[Visit.fromAnswer] = Visit.fromHitListValue }
        if v.isUndated { a[Visit.whenAnswer] = Visit.beforeChiliValue }
        answers = a
        outingId = v.outingId
    }

    struct Out: Decodable {
        /// The server's id: comments, chilis and their pushes name it.
        let id: String?
        let clientKey: String
        let place: PlaceDTO
        let visitDate: Date
        let verdict: Int
        let rank: Int?
        let moment: String?
        let vibes: [String]
        let answers: [String: String]?
        let withNames: [String]
        let note: String?
        let outingId: String?
        let justMe: Bool?
        let createdAt: Date?
        func visit(photos: [String]) -> Visit {
            var a = answers ?? [:]
            let day = a.removeValue(forKey: Visit.dayAnswer)
            let ticked = a[Visit.fromAnswer] == Visit.fromHitListValue
            if ticked { a[Visit.fromAnswer] = nil }
            let undated = a[Visit.whenAnswer] == Visit.beforeChiliValue
            if undated { a[Visit.whenAnswer] = nil }
            var v = Visit(id: clientKey, place: place.place, visitDate: visitDate, moment: moment ?? "", rating: Rating(rawValue: verdict) ?? .solid,
                         rank: rank, vibes: vibes, answers: a, note: note ?? "", with: withNames, photoFiles: photos, outingId: outingId, day: day)
            v.justMe = justMe; v.loggedAt = createdAt
            if ticked { v.fromHitList = true }
            if undated { v.undated = true }
            return v
        }
    }
}

struct ListDTO: Encodable {
    struct Item: Codable { let placeKey: String; let place: PlaceDTO }
    let name: String
    let emoji: String?
    let items: [Item]
    /// Left out: stays as it is. True gives the list a public page (shareUrl); false takes it down.
    var shared: Bool? = nil
    /// The version the edit started from. On a list with collaborators, a stale one is refused (409, with the latest).
    var baseVersion: Int64? = nil
    /// Refused when it's out of date even if only you edit it.
    var checkVersion: Bool? = nil
    /// Owner only: the friends who can edit it. Left out: unchanged.
    var collaboratorIds: [String]? = nil
    struct Out: Decodable {
        let clientKey: String; let name: String; let emoji: String?; let items: [Item]
        var listId: String? = nil
        var shared: Bool? = nil
        var shareUrl: String? = nil
        var role: String? = nil
        var owner: Friend? = nil
        var collaborators: [Friend]? = nil
        var version: Int64? = nil
        var isEditor: Bool { role == "editor" }
        /// The ID it goes by on this phone: your own by its key, someone else's by theirs (keys only differ per owner).
        var localID: String { isEditor ? Store.editorPrefix + (listId ?? clientKey) : clientKey }
        var spotList: SpotList {
            SpotList(id: localID, name: name, emoji: emoji ?? "✨", places: items.map { $0.place.place },
                     serverId: listId, shared: shared, shareUrl: shareUrl, role: role, owner: owner,
                     collaborators: collaborators, version: version, baseIDs: items.map { $0.place.place.id }, baseName: name)
        }
    }
    /// The 409's body: the list as it is now.
    struct Conflict: Decodable { let list: Out }
}

struct FeedItem: Decodable {
    let visitId: String
    let friend: Friend
    let place: PlaceDTO
    let verdict: Int
    let note: String?
    let visitDate: Date?
    let createdAt: Date?
    /// In place of both dates when you follow them and they don't follow you: "2026-12".
    let month: String?
    let withYou: Bool?
    let outingId: String?
    /// You're tagged on it and haven't rated it yet: it shows like any other, but no alert is made of it.
    let sealed: Bool?
    let chilis: Int?
    let chilied: Bool?
    let comments: Int?
    var friendVisit: FriendVisit {
        let day = visitDate ?? month.flatMap(VisitMonth.date) ?? .now
        return FriendVisit(id: visitId, friend: friend, place: place.place, visitDate: day, createdAt: createdAt ?? day,
                    rating: Rating(rawValue: verdict) ?? .solid, note: note ?? "", withYou: withYou, outingId: outingId, sealed: sealed,
                    social: chilis == nil && comments == nil ? nil : VisitSocial(chilis: chilis ?? 0, chilied: chilied ?? false, comments: comments ?? 0),
                    month: visitDate == nil ? month : nil)
    }
}

// MARK: - Your usual: what you order and spend somewhere, from your own visits

enum Money {
    /// "S$45", "£12.50", "45 sgd", "about 30", "12,50 €", "1.234,50" → the symbol (or code) and the number.
    static func parse(_ s: String) -> (symbol: String, value: Double)? {
        let s = s.figures
        guard let r = s.range(of: #"\d[\d.,]*"#, options: .regularExpression), let v = number(String(s[r])) else { return nil }
        let before = s[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        let after = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
        let sym = before.split(separator: " ").last.map(String.init) ?? after.split(separator: " ").first.map { String($0).uppercased() } ?? ""
        return (sym.lowercased() == "about" || sym.lowercased() == "roughly" ? "" : sym, v)
    }

    /// One number as people write it. A last comma with one or two digits after it is a decimal comma
    /// ("12,50", "1.234,5"); otherwise commas group thousands ("1,234.50"), as do repeated dots ("1.234.567").
    static func number(_ raw: String) -> Double? {
        var t = raw.figures
        while let l = t.last, l == "." || l == "," { t.removeLast() }
        guard !t.isEmpty else { return nil }
        if let comma = t.lastIndex(of: ","), !t[comma...].contains("."),
           (1...2).contains(t.distance(from: comma, to: t.endIndex) - 1) {
            let whole = t[..<comma].replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
            return Double(whole + "." + String(t[t.index(after: comma)...]))
        }
        let plain = t.replacingOccurrences(of: ",", with: "")
        if plain.filter({ $0 == "." }).count > 1 { return Double(plain.replacingOccurrences(of: ".", with: "")) }
        return Double(plain)
    }

    static func format(_ symbol: String, _ v: Double) -> String {
        let n = v >= 100 ? String(Int(v.rounded())) : (v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v))
        return join(symbol, grouped(n))
    }

    /// Money that has to add up (a bill and its shares): always the currency's own decimals, so 30.00 sits over 50.63
    /// and 120.37 isn't 120. `format` is for summaries, where the cents are noise.
    static func exact(_ symbol: String, _ v: Double, country: String = "") -> String {
        var d = Currency.digits(symbol, country: country)
        // "¥" with no country could be yuan, which has cents.
        if d == 0, symbol == "¥", country.isEmpty, v != v.rounded() { d = 2 }
        return join(symbol, grouped(String(format: "%.\(d)f", v)))
    }

    /// What one visit cost, as its own page says it: 425.50 is never 426, and 45 stays 45.
    static func paid(_ symbol: String, _ v: Double) -> String { v == v.rounded() ? format(symbol, v) : exact(symbol, v) }

    /// 21400 → 21,400. `parse` reads it back.
    private static func grouped(_ n: String) -> String {
        let whole = n.prefix { $0 != "." }, sign = whole.hasPrefix("-") ? "-" : "", figures = Array(whole.drop { $0 == "-" })
        guard figures.count > 3 else { return n }
        let out = figures.enumerated().map { i, c in (i > 0 && (figures.count - i) % 3 == 0 ? "," : "") + String(c) }.joined()
        return sign + out + n.dropFirst(whole.count)
    }

    /// A saved cost as it's read: "Rp1500000" is Rp1,500,000. What somebody wrote in words stays as it is.
    static func shown(_ cost: String, country: String) -> String {
        guard let m = parse(cost), precise(m.symbol, m.value) == cost else { return cost }
        return m.value == m.value.rounded() ? join(m.symbol, grouped(String(format: "%.0f", m.value))) : exact(m.symbol, m.value, country: country)
    }

    /// What a cost is saved as: to the cent, and no decimals on a round number.
    static func precise(_ symbol: String, _ v: Double) -> String {
        join(symbol, abs(v - v.rounded()) < 0.005 ? String(format: "%.0f", v) : String(format: "%.2f", v))
    }

    private static func join(_ symbol: String, _ n: String) -> String {
        if symbol.isEmpty { return n }
        return after(symbol) ? "\(n) \(symbol)" : "\(symbol)\(n)"
    }
    /// "260.00 AED" but "$260.00": a currency's letters go behind the figure, also beside a field.
    static func after(_ symbol: String) -> Bool { symbol.count == 3 && symbol == symbol.uppercased() && symbol.allSatisfy(\.isLetter) }
}

struct Usual {
    let topOrder: String?
    let orderCount: Int
    let spend: String?

    init(_ visits: [Visit]) {
        var counts: [String: (name: String, n: Int)] = [:]
        for v in visits {
            for item in v.orderItems {
                let name = item.name.trimmingCharacters(in: .whitespaces)
                guard name.count > 1 else { continue }
                counts[name.lowercased(), default: (name, 0)].n += 1
            }
        }
        let top = counts.values.max { ($0.n, $1.name) < ($1.n, $0.name) }
        topOrder = top?.name
        orderCount = top?.n ?? 0
        // Averaged within one currency only (the one you've paid in most): S$40 and £30 don't make 35 of anything.
        let costs = visits.compactMap { v in v.answer("cost").flatMap(Money.parse) }
        let byCurrency = Dictionary(grouping: costs, by: { $0.symbol.uppercased() })
        let main = byCurrency.max { a, b in
            if a.value.count != b.value.count { return a.value.count < b.value.count }
            if a.key.isEmpty != b.key.isEmpty { return a.key.isEmpty }   // a named currency beats none on a tie
            return a.key > b.key
        }?.value ?? []
        if let sym = main.first?.symbol {
            spend = Money.format(sym, main.map(\.value).reduce(0, +) / Double(main.count))
        } else { spend = nil }
    }
    var isEmpty: Bool { topOrder == nil && spend == nil }
}

extension Date {
    /// "Thursday 1 January", and "1 January 2026" once that could be taken for another year's.
    var dayWords: String {
        let near = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year) || abs(timeIntervalSinceNow) < 180 * 86_400
        return formatted(near ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.day().month(.wide).year())
    }
}
