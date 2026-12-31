import Foundation

// MARK: - What a calendar says about a trip. Pure functions over plain structs (UnitTests/TripCalendarTests.swift).
// Nothing in this file talks to a server, to Apple or to the calendar itself: TripCalendarAsk hands it the events.

/// One calendar event, copied off EKEvent.
struct TripEvent {
    var id: String
    var title: String
    var location = ""
    var notes = ""
    var start: Date
    var end: Date
    var allDay = false
    /// Where it happens, when the event has a map pin.
    var lat: Double? = nil, lng: Double? = nil
    /// On a calendar other people write in too, or an invitation somebody else made: the flight may be theirs.
    var shared = false
    /// Marked "free" in the calendar: it's a note, not somewhere to be.
    var free = false
    /// Comes back every week or month.
    var repeats = false
}

/// A flight or a train.
struct TripRide: Hashable {
    enum Kind { case flight, train }
    var id: String
    var kind: Kind
    var from: TripCity?
    var to: TripCity
    var leaves: Date
    var lands: Date
    /// False for one written as an all-day event: the day is known, the hour isn't.
    var timed: Bool
    /// Whose it is isn't clear, so it's asked about.
    var maybeNotYours: Bool
}
struct TripStay: Hashable {
    var id: String
    var title: String
    /// nil: a hotel whose city the event doesn't say.
    var city: TripCity?
    /// First night, and the morning they leave. `checkOut` nil: only the check-in is in the calendar.
    var checkIn: TripDay
    var checkOut: TripDay?
    var lat: Double? = nil, lng: Double? = nil
    /// A place to sleep by its words. "Web Summit, Lisbon" for three days places the nights too, but it's where they spend the days.
    var sleeps = true
}
struct TripTable: Hashable { var id: String; var name: String; var start: Date; var end: Date; var city: TripCity?; var lat: Double?; var lng: Double? }
struct TripBusy: Hashable { var id: String; var start: Date; var end: Date; var name = ""; var lat: Double? = nil; var lng: Double? = nil
    /// Set when it has no hours: the days it's on.
    var days: [TripDay]? = nil
}

/// A day with no time and no zone: "2027-01-03".
struct TripDay: Hashable, Comparable, Codable, CustomStringConvertible {
    var y: Int, m: Int, d: Int
    init(_ y: Int, _ m: Int, _ d: Int) { self.y = y; self.m = m; self.d = d }
    init(_ date: Date, _ zone: TimeZone) {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day], from: date)
        self.init(p.year!, p.month!, p.day!)
    }
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private var noon: Date { Self.utc.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    func adding(_ n: Int) -> TripDay { TripDay(Self.utc.date(byAdding: .day, value: n, to: noon)!, Self.utc.timeZone) }
    func days(to o: TripDay) -> Int { Int((o.noon.timeIntervalSince(noon) / 86_400).rounded()) }
    /// 1 Sunday … 7 Saturday.
    var weekday: Int { Self.utc.component(.weekday, from: noon) }
    func at(_ hour: Double, _ zone: TimeZone) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        // Rounded: 8:20 as a part of an hour is a hair under, and came out as 8:19.
        let mins = Int((hour * 60).rounded())
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: mins / 60, minute: mins % 60))!
    }
    static func < (a: TripDay, b: TripDay) -> Bool { (a.y, a.m, a.d) < (b.y, b.m, b.d) }
    var description: String { String(format: "%04d-%02d-%02d", y, m, d) }
}

/// A trip as the calendar tells it. Nights it can't place are in `gaps`, to be asked about, never filled in.
struct TripFound: Equatable {
    var country: String
    var first: TripDay
    /// nil: a one-way flight, or nothing that says when it ends. Asked.
    var last: TripDay?
    /// When they land and when they take off again, if the calendar has the hours.
    var lands: Date?
    var leaves: Date?
    /// The city each night is in, keyed by the day the night starts.
    var nights: [TripDay: TripCity] = [:]
    /// Runs of nights nobody can place.
    var gaps: [[TripDay]] = []
    /// Every city the calendar puts them in, in the order they get there.
    var cities: [TripCity] = []
    var rides: [TripRide] = []
    var stays: [TripStay] = []
    var tables: [TripTable] = []
    var busy: [TripBusy] = []
    /// Where an event is, when they said so themselves because the event doesn't. By the event's id, and never off this phone.
    var placed: [String: TripPoint] = [:]
    var maybeNotYours: Bool { rides.contains(where: \.maybeNotYours) }
    /// Everything with a time in it: what the days are planned around.
    var fixed: [TripFixed] {
        func at(_ id: String, _ a: Double?, _ b: Double?) -> TripPoint? { placed[id] ?? a.flatMap { a in b.map { TripPoint(lat: a, lng: $0) } } }
        return tables.map { TripFixed(id: $0.id, name: $0.name, start: $0.start, end: $0.end, at: at($0.id, $0.lat, $0.lng), table: true) }
            + busy.map { TripFixed(id: $0.id, name: $0.name, start: $0.start, end: $0.end, at: at($0.id, $0.lat, $0.lng), days: $0.days) }
            + stays.compactMap { s in
                // Woken up there: from the morning after the first night to the morning they leave.
                guard s.sleeps, let p = at(s.id, s.lat, s.lng) else { return nil }
                let n = max(1, s.checkIn.days(to: s.checkOut ?? s.checkIn.adding(1)))
                return TripFixed(id: s.id, name: s.title, start: .distantPast, end: .distantPast, at: p, days: (1...n).map { s.checkIn.adding($0) }, stay: true)
            }
    }
}

enum TripCalendar {
    struct Read { var rides: [TripRide] = [], stays: [TripStay] = [], tables: [TripTable] = [], busy: [TripBusy] = [] }

    // MARK: Reading one event

    private static let flightWords: Set<String> = ["flight", "fly", "flying", "vuelo", "vuelos", "voo", "voos", "volo", "samolot", "flights"]
    private static let trainWords: Set<String> = ["train", "tren", "trem", "comboio", "treno", "pociag", "frecciarossa", "trenitalia", "italo", "eurostar", "renfe", "ave", "tgv", "shinkansen", "thalys", "intercity", "pendolino"]
    private static let stayWords: Set<String> = ["hotel", "airbnb", "hostel", "resort", "booking.com", "apartment", "apartamento", "alojamiento", "alojamento", "hospedagem", "hospedaje", "estancia", "estadia", "pousada", "hostal", "pensao", "agriturismo", "ryokan", "riad", "albergo", "nocleg", "villa"]
    private static let stayPhrases = ["stay at", "staying at", "stay in", "staying in", "check in", "checkin", "check out", "checkout"]
    private static let mealWords: Set<String> = ["dinner", "lunch", "brunch", "breakfast", "supper", "drinks", "cena", "almuerzo", "comida", "desayuno", "copas", "jantar", "almoco", "pequeno almoco", "obiad", "kolacja", "sniadanie", "aperitivo", "pranzo", "coffee", "table", "mesa", "tavolo", "stolik", "reservation", "reserva", "rezerwacja", "prenotazione", "restaurant", "restaurante", "ristorante", "trattoria", "osteria", "opentable", "resy", "thefork", "sevenrooms"]
    private static let checkOutWords = ["check out", "checkout", "salida del hotel", "saida do hotel", "wymeldowanie"]

    static func read(_ events: [TripEvent], home: TimeZone, also: [TripCity] = []) -> Read {
        var r = Read()
        var outs: [(day: TripDay, city: TripCity?, title: String)] = []
        for e in events {
            if let ride = ride(e, home: home, also: also) { r.rides.append(ride); continue }
            if isCheckOut(e) { outs.append((TripDay(e.start, e.allDay ? home : (cityOf(e, also: also)?.zone ?? home)), cityOf(e, also: also), TripCities.fold(e.title))); continue }
            if let s = stay(e, home: home, also: also) {
                r.stays.append(s)
                if !s.sleeps, e.allDay, !e.shared, let d = wholeDays(e, home) { r.busy.append(d) }
                continue
            }
            // A conference with no hours says where they'll be. Phones mark every all-day event "free", so that isn't read here;
            // one with no pin is a birthday or a note.
            if e.allDay, !e.shared, let d = wholeDays(e, home) { r.busy.append(d); continue }
            guard !e.allDay, !e.free, e.end > e.start, e.end.timeIntervalSince(e.start) < 16 * 3600 else { continue }
            // Drinks and coffee leave the meal beside them open; dinner is dinner.
            if let name = tableName(e), !isDrinks(e.title) {
                // "Lunch with Sam" every Friday, with no word of where: that's at home, and nobody has it in Lisbon.
                if e.repeats, e.lat == nil, cityOf(e, also: also) == nil { continue }
                r.tables.append(TripTable(id: e.id, name: name, start: e.start, end: e.end, city: cityOf(e, also: also), lat: e.lat, lng: e.lng))
            } else if !e.shared {
                // The match on a fixtures calendar and a partner's dentist don't take up this person's lunch.
                r.busy.append(TripBusy(id: e.id, start: e.start, end: e.end, name: tableName(e) ?? e.title.trimmingCharacters(in: .whitespaces), lat: e.lat, lng: e.lng))
            }
        }
        // "Check out" is its own event for some hotels: it closes the latest stay still open.
        for o in outs.sorted(by: { $0.day < $1.day }) {
            let open = r.stays.indices.filter { r.stays[$0].checkOut == nil && r.stays[$0].checkIn < o.day && (o.city == nil || r.stays[$0].city == nil || o.city == r.stays[$0].city) }
            if let i = open.max(by: { r.stays[$0].checkIn < r.stays[$1].checkIn }) { r.stays[i].checkOut = o.day }
        }
        // The same flight on two calendars is one flight.
        var seen = Set<String>()
        r.rides.sort { ($0.leaves, $0.maybeNotYours ? 1 : 0) < ($1.leaves, $1.maybeNotYours ? 1 : 0) }
        r.rides = r.rides.filter { seen.insert("\($0.to.key)|\(Int($0.leaves.timeIntervalSince1970 / 900))").inserted }
        r.stays.sort { $0.checkIn < $1.checkIn }
        return r
    }

    private static func wholeDays(_ e: TripEvent, _ home: TimeZone) -> TripBusy? {
        guard e.lat != nil, e.lng != nil else { return nil }
        let a = TripDay(e.start, home), b = max(a, TripDay(e.end.addingTimeInterval(-1), home)), n = min(30, a.days(to: b))
        return TripBusy(id: e.id, start: e.start, end: e.end, name: e.title.trimmingCharacters(in: .whitespaces), lat: e.lat, lng: e.lng, days: (0...n).map { a.adding($0) })
    }

    private static func words(_ s: String) -> [String] { TripCities.fold(s).split(separator: " ").map(String.init) }

    /// Where an event is, from its place and then its title. A pin is matched to the nearest city we have a position for.
    private static func cityOf(_ e: TripEvent, also: [TripCity]) -> TripCity? {
        // An address reads from the street to the country, so the last city in it is the city.
        if let c = TripCities.find(in: e.location, also: also).last { return c.city }
        if let c = TripCities.find(in: e.title, also: also).last(where: \.sure) { return c.city }
        guard let lat = e.lat, let lng = e.lng else { return nil }
        let near = also.compactMap { c -> (TripCity, Double)? in
            guard let a = c.lat, let b = c.lng else { return nil }
            return (c, km(lat, lng, a, b))
        }.min { $0.1 < $1.1 }
        return near.flatMap { $0.1 < 25 ? $0.0 : nil }
    }

    static func km(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let r = Double.pi / 180, x = (d - b) * r * cos((a + c) / 2 * r), y = (c - a) * r
        return 6371 * (x * x + y * y).squareRoot()
    }

    private static func ride(_ e: TripEvent, home: TimeZone, also: [TripCity]) -> TripRide? {
        let title = words(e.title), set = Set(title)
        let codes = TripCities.codes(in: e.title)
        let number = e.title.range(of: "\\b([A-Z]{2}|[A-Z][0-9]|[0-9][A-Z]) ?[0-9]{1,4}\\b", options: .regularExpression) != nil
        let plane = e.title.contains("✈") || !set.isDisjoint(with: flightWords) || (title.first == "lot" && title.dropFirst().first == "do")
        // "Leg day / train" isn't a train: it needs to name a city too.
        let train = !set.isDisjoint(with: trainWords)
        // A check-in reminder isn't the flight, and "delayed flight claim" names no route.
        guard plane || train || (codes.count >= 2) || (number && (!codes.isEmpty || TripCities.codes(in: e.notes).count >= 2)) else { return nil }
        if TripCities.fold(e.title).contains("check in") || TripCities.fold(e.title).contains("checkin") { return nil }

        var from: TripCity?, to: TripCity?
        if codes.count >= 2 { from = codes[0]; to = codes[1] }
        else {
            let hits = TripCities.find(in: e.title, also: also)
            let marks: Set<String> = ["to", "a", "para", "do", "till", "until"], sources: Set<String> = ["from", "de", "desde", "da", "z", "ze"]
            for h in hits {
                let before = h.range.lowerBound > 0 ? title[safe: h.range.lowerBound - 1] ?? "" : ""
                if sources.contains(before) { from = from ?? h.city } else if marks.contains(before) { to = h.city }
            }
            // "Milan - Rome", "Dubai Milan EK 91": first is from, second is to.
            let rest = hits.map(\.city).filter { $0 != from && $0 != to }
            if to == nil, from == nil, rest.count >= 2 { from = rest[0]; to = rest[1] }
            else if to == nil, let c = rest.last { to = c }
            else if from == nil, let c = rest.first { from = c }
            if to == nil, let c = codes.first { to = c }
        }
        // What the title leaves out is often in the place ("Dubai (DXB)") or the notes ("DXB 08:55 – MXP 12:40").
        if from == nil || to == nil {
            let more = TripCities.codes(in: e.notes)
            if more.count >= 2 { from = from ?? more[0]; to = to ?? more.dropFirst().first { $0 != from } }
            let place = TripCities.codes(in: e.location) + TripCities.find(in: e.location, also: also).map(\.city)
            if from == nil, let c = place.first(where: { $0 != to }) { from = c }
            if to == nil, let c = place.first(where: { $0 != from }), from != nil { to = c }
        }
        guard let to, to != from else { return nil }
        let timed = !e.allDay && e.end > e.start && e.end.timeIntervalSince(e.start) < 24 * 3600
        return TripRide(id: e.id, kind: train && !plane ? .train : .flight, from: from, to: to, leaves: e.start, lands: timed ? e.end : e.start, timed: timed,
                        maybeNotYours: e.shared || someoneElse(e.title))
    }

    /// "Ana's flight to Milan", "Vuelo de Ana a Milán", "Mum lands": named after somebody.
    private static func someoneElse(_ t: String) -> Bool {
        if t.range(of: "\\p{L}['’]s? (flight|train|hotel|trip)\\b", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if let r = t.range(of: "\\b(?:[Vv]uelo|[Vv]oo|[Tt]ren|[Tt]rem|[Cc]omboio|[Ll]ot|[Vv]olo) (?:de|do|da|di) (\\p{Lu}\\p{L}+)", options: .regularExpression) {
            let name = t[r].split(separator: " ").last.map(String.init) ?? ""
            return TripCities.named(name) == nil && TripCities.find(in: t).first?.range.lowerBound != 2
        }
        let who: Set<String> = ["mum", "mom", "dad", "mama", "papa", "mae", "pai", "tata"]
        return words(t).first.map(who.contains) ?? false
    }

    private static func isCheckOut(_ e: TripEvent) -> Bool {
        let t = TripCities.fold(e.title)
        return checkOutWords.contains { t.contains($0) } && !(t.contains("check in") || t.contains("checkin"))
    }

    private static func stay(_ e: TripEvent, home: TimeZone, also: [TripCity]) -> TripStay? {
        let t = TripCities.fold(e.title), set = Set(words(e.title))
        // "Online check-in, flight EK 91" is for the plane, and dinner at a hotel is dinner.
        if !set.isDisjoint(with: flightWords) || t.contains("online check in") { return nil }
        let named = !set.isDisjoint(with: stayWords) || stayPhrases.contains { t.hasPrefix($0) || t.contains(" " + $0) }
        let long = e.end.timeIntervalSince(e.start) > 16 * 3600
        if !long, !set.isDisjoint(with: mealWords) { return nil }
        let city = cityOf(e, also: also)
        // Two days or more in a city, whatever it's called: "Milan", "Rome offsite". One all-day event isn't a night there.
        let nightsAway = e.allDay ? e.end.timeIntervalSince(e.start) > 36 * 3600 : long
        guard named || (nightsAway && city != nil && TripCities.find(in: e.title + " " + e.location, also: also).contains { $0.sure }) else { return nil }
        // All-day events carry no zone: they're the days as written, in the phone's own.
        let zone = e.allDay ? home : (city?.zone ?? home)
        let first = TripDay(e.start, zone)
        var last: TripDay?
        if e.allDay {
            // EventKit ends an all-day event just before midnight on its last day. A stay written as "3 to 6 January" is left on the 6th.
            let l = TripDay(e.end.addingTimeInterval(-1), zone)
            last = l > first ? l : (named && !t.contains("check") ? first.adding(1) : nil)
        } else if long { last = TripDay(e.end, zone) }
        return TripStay(id: e.id, title: e.title, city: city, checkIn: first, checkOut: last, lat: e.lat, lng: e.lng, sleeps: named)
    }

    private static let drinkWords: Set<String> = ["drinks", "copas", "coffee", "cafe", "drinki", "kawa", "aperitivo"]
    private static let sitDownWords: Set<String> = ["dinner", "lunch", "brunch", "breakfast", "supper", "cena", "almuerzo", "comida", "desayuno", "jantar", "almoco", "obiad", "kolacja", "sniadanie", "pranzo",
        // "Table at Café Kitsuné" is a table.
        "table", "mesa", "tavolo", "stolik", "reservation", "reserva", "rezerwacja", "prenotazione", "restaurant", "restaurante", "ristorante"]
    static func isDrinks(_ title: String) -> Bool { let w = Set(words(title)); return !w.isDisjoint(with: drinkWords) && w.isDisjoint(with: sitDownWords) }

    /// A table: a meal word, or a place in the title the way booking emails write it.
    private static func tableName(_ e: TripEvent) -> String? {
        guard !Set(words(e.title)).isDisjoint(with: mealWords) else { return nil }
        if let n = placeInTitle(e.title) ?? tableIn(e.title) { return n }
        // "Dinner" with the restaurant in its place.
        let first = (e.location.components(separatedBy: CharacterSet(charactersIn: "\n,")).first ?? "").trimmingCharacters(in: .whitespaces)
        return first.isEmpty ? e.title.trimmingCharacters(in: .whitespaces) : first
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
    /// The same in Spanish, Portuguese and Italian: "Cena en Roscioli", "Jantar no Belcanto".
    static func tableIn(_ title: String) -> String? {
        guard let r = title.range(of: "^(?:cena|almuerzo|comida|jantar|almoço|pranzo|mesa|reserva)\\s+(?:en|em|no|na|da|a)\\s+", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let n = title[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return n.count >= 3 && n.rangeOfCharacter(from: .letters) != nil ? n : nil
    }

    // MARK: Putting a trip together

    /// Every trip to a country (or to one city of it) that isn't over, soonest first. Two of them means asking which.
    static func trips(_ r: Read, country: String, city: TripCity? = nil, now: Date, home: TimeZone) -> [TripFound] {
        let rides = r.rides.filter { $0.to.country == country || $0.from?.country == country }.sorted { $0.leaves < $1.leaves }
        let stays = r.stays.filter { $0.city?.country == country }
        var out: [TripFound] = []
        var open: TripFound?
        func close() { if let t = open { out.append(t) }; open = nil }
        for x in rides {
            if x.to.country == country, x.from?.country != country {
                // Landing while already there: the way home isn't in the calendar, so that one ended somewhere before this.
                // Two people's flights on one day are one trip, asked about.
                if let o = open, let l = o.rides.first, x.leaves.timeIntervalSince(l.leaves) < 36 * 3600 { open?.rides.append(x); continue }
                close()
                let z = x.to.zone ?? home
                open = TripFound(country: country, first: TripDay(x.lands, x.timed ? z : home), last: nil, lands: x.timed ? x.lands : nil, rides: [x])
            } else if x.from?.country == country, x.to.country != country {
                let z = x.from?.zone ?? home, day = TripDay(x.leaves, x.timed ? z : home)
                if open == nil {
                    // Only the way home is there. The stays before it say when it began, or it's asked.
                    let before = stays.filter { $0.checkIn < day && $0.checkIn.days(to: day) < 60 }
                    open = TripFound(country: country, first: before.first?.checkIn ?? day, last: nil)
                }
                open?.last = day; open?.leaves = x.timed ? x.leaves : nil; open?.rides.append(x)
                close()
            } else { open == nil ? (open = TripFound(country: country, first: TripDay(x.leaves, x.timed ? (x.from?.zone ?? home) : home), last: nil, rides: [x])) : open?.rides.append(x) }
        }
        close()
        // Stays with no flight: driving there, or the flight is in an email. Ones close together are one trip.
        for s in stays {
            if let i = out.firstIndex(where: { t in
                guard !t.rides.isEmpty else { return false }
                let to = t.last ?? out.map(\.first).filter { $0 > t.first }.min()?.adding(-1) ?? t.first.adding(45)
                return s.checkIn.adding(1) >= t.first && s.checkIn <= to
            }) {
                out[i].stays.append(s)
                if out[i].lands == nil, !out[i].rides.contains(where: { $0.to.country == country && $0.from?.country != country }) { out[i].first = min(out[i].first, s.checkIn) }
            } else if let i = out.firstIndex(where: { $0.rides.isEmpty && ($0.last ?? $0.first).days(to: s.checkIn) <= 4 }) {
                out[i].stays.append(s); out[i].last = s.checkOut.map { max(out[i].last ?? $0, $0) } ?? out[i].last
            } else {
                out.append(TripFound(country: country, first: s.checkIn, last: s.checkOut, stays: [s]))
                if s.checkOut == nil { out[out.count - 1].last = nil }
            }
        }
        out = out.filter { t in (t.last ?? t.stays.compactMap(\.checkOut).max() ?? t.first.adding(1)) >= TripDay(now, home) }
        out = out.map { t in
            var t = t
            // A one-way flight with a hotel after it: the hotel says when it ends only as far as it goes, so it's still asked.
            let until = t.last ?? t.stays.map { $0.checkOut ?? $0.checkIn.adding(1) }.max()
            let zone = t.rides.first?.to.zone ?? t.stays.first?.city?.zone ?? home
            func inside(_ d: Date) -> Bool { let x = TripDay(d, zone); return x >= t.first && x <= (until ?? t.first.adding(60)) }
            t = around(t, r, inside)
            place(&t, home: home)
            return t
        }
        if let city { out = out.filter { $0.cities.contains(city) || $0.cities.isEmpty } }
        return out.sorted { $0.first < $1.first }
    }

    /// Trips the calendar has a flight or a train for, soonest first: to somewhere they don't live. Flying home isn't a trip.
    static func ahead(_ r: Read, now: Date, home: TimeZone) -> [TripFound] {
        let today = TripDay(now, home), rides = r.rides.sorted { $0.leaves < $1.leaves }
        // Where the phone's own clock is.
        let here = Set(rides.flatMap { [$0.from, $0.to] }.compactMap { $0 }.filter { $0.zone?.identifier == home.identifier }.map(\.country))
        // They flew here lately: they live where that flight left from, and going back there isn't a trip either.
        let from = rides.last { $0.leaves <= now && here.contains($0.to.country) && $0.from.map { !here.contains($0.country) } ?? false }?.from?.country
        let lives = here.union([from].compactMap { $0 })
        return Set(rides.filter { $0.leaves > now }.map(\.to.country)).subtracting(lives).flatMap { c in
            trips(r, country: c, now: now, home: home).filter { t in t.first >= today && t.rides.contains { $0.to.country == c && $0.from?.country != c } }
        }.sorted { $0.first < $1.first }
    }

    private static func around(_ t: TripFound, _ r: Read, _ inside: (Date) -> Bool) -> TripFound {
        var t = t
        t.tables = r.tables.filter { inside($0.start) && ($0.city == nil || $0.city?.country == t.country) }
        t.busy = r.busy.filter { b in b.days.map { $0.contains { $0 >= t.first && $0 <= (t.last ?? t.first.adding(60)) } } ?? inside(b.start) }
        return t
    }
    /// A trip whose days they said themselves, with what the calendar has on those days. "Delhi and Mumbai this weekend" has
    /// no flight to find it by, and Friday's dinner is still on Friday.
    static func attach(_ r: Read, to t: TripFound, home: TimeZone) -> TripFound {
        guard let last = t.last else { return t }
        let zone = t.nights.sorted { $0.key < $1.key }.first?.value.zone ?? t.cities.first?.zone ?? home
        var t = around(t, r) { let x = TripDay($0, zone); return x >= t.first && x <= last }
        // Their hotel, when it has a pin: the nights are as they said, and the mornings start from there.
        if t.stays.isEmpty { t.stays = r.stays.filter { s in s.sleeps && s.lat != nil && s.checkIn < last && (s.checkOut ?? s.checkIn.adding(1)) > t.first && (s.city.map { t.nights.values.contains($0) } ?? true) } }
        return t
    }

    /// The nights in a row, each city with its first night and how many.
    static func legs(_ t: TripFound) -> [(city: TripCity, from: TripDay, nights: Int)] {
        var out: [(city: TripCity, from: TripDay, nights: Int)] = []
        for d in t.nights.keys.sorted() {
            guard let c = t.nights[d] else { continue }
            if let l = out.last, l.city == c, l.from.adding(l.nights) == d { out[out.count - 1].nights += 1 } else { out.append((c, d, 1)) }
        }
        return out
    }
    /// The night a city gives to the next one, or takes from it: nobody loses their last night.
    static func move(_ t: TripFound, after i: Int, by n: Int) -> TripFound {
        let l = legs(t)
        guard l.indices.contains(i), l.indices.contains(i + 1), n != 0 else { return t }
        let n = max(1 - l[i].nights, min(l[i + 1].nights - 1, n)), edge = l[i + 1].from
        var t = t
        if n > 0 { for k in 0..<n { t.nights[edge.adding(k)] = l[i].city } } else if n < 0 { for k in 1...(-n) { t.nights[edge.adding(-k)] = l[i + 1].city } }
        return t
    }

    /// Which city each night is in, by what the calendar says and nothing else.
    static func place(_ t: inout TripFound, home: TimeZone) {
        t.nights = [:]; t.gaps = []; t.cities = []
        /// Being somewhere: from a day, and (for a hotel) until one. `by` is how we know.
        struct Mark { let day: TripDay; let city: TripCity; let arrives: Bool; let at: Date }
        var marks: [Mark] = []
        for x in t.rides {
            if x.to.country == t.country { marks.append(Mark(day: TripDay(x.lands, x.timed ? (x.to.zone ?? home) : home), city: x.to, arrives: true, at: x.lands)) }
            if let f = x.from, f.country == t.country { marks.append(Mark(day: TripDay(x.leaves, x.timed ? (f.zone ?? home) : home), city: f, arrives: false, at: x.leaves)) }
        }
        marks.sort { $0.at < $1.at }
        for s in t.stays {
            guard let c = s.city else { continue }
            var d = s.checkIn
            // Only the check-in is known: one night, or on to the next thing that says they're still in that city.
            let next = marks.filter { !$0.arrives && $0.day > s.checkIn }.first
            let out = s.checkOut ?? (next?.city == c && !t.stays.contains { $0.checkIn > s.checkIn && $0.checkIn < next!.day } ? next!.day : s.checkIn.adding(1))
            while d < out { if t.last.map({ d < $0 }) ?? true { t.nights[d] = c }; d = d.adding(1) }
        }
        let end = t.last ?? t.nights.keys.max()?.adding(1) ?? t.first
        // With no hotel at all, arriving in a city and leaving from the same one places the nights between.
        // A hotel that covers only some of the nights doesn't place the others: those are asked about.
        for (a, b) in zip(marks, marks.dropFirst()) where a.arrives && !b.arrives && a.city == b.city {
            let between = stride(from: 0, to: max(0, a.day.days(to: b.day)), by: 1).map { a.day.adding($0) }
            if between.allSatisfy({ t.nights[$0] == nil }) { for d in between { t.nights[d] = a.city } }
        }
        // The last thing it says is that they get somewhere, and no hotel says otherwise: that's where they are from then on.
        if let l = marks.last, l.arrives, t.last != nil, !t.stays.contains(where: { $0.city != nil && $0.checkIn >= l.day.adding(-1) }) {
            var d = l.day
            while d < end { if t.nights[d] == nil { t.nights[d] = l.city }; d = d.adding(1) }
        }
        var run: [TripDay] = [], d = t.first
        while d < end {
            if t.nights[d] == nil { run.append(d) } else if !run.isEmpty { t.gaps.append(run); run = [] }
            d = d.adding(1)
        }
        if !run.isEmpty { t.gaps.append(run) }
        let seen = marks.map { ($0.day, $0.city) } + t.nights.map { ($0.key, $0.value) } + t.tables.compactMap { b in b.city.map { (TripDay(b.start, $0.zone ?? home), $0) } }
        for (_, c) in seen.sorted(by: { $0.0 < $1.0 }) where !t.cities.contains(c) { t.cities.append(c) }
    }

    /// Their answer to "Where are you on Thursday and Friday?".
    static func answer(_ t: TripFound, _ days: [TripDay], _ city: TripCity) -> TripFound {
        var t = t
        for d in days { t.nights[d] = city }
        t.gaps = t.gaps.flatMap { g -> [[TripDay]] in
            g.reduce(into: [[TripDay]]()) { r, d in
                if t.nights[d] != nil { return }
                if let l = r.last?.last, l.adding(1) == d { r[r.count - 1].append(d) } else { r.append([d]) }
            }
        }
        if !t.cities.contains(city) { t.cities.append(city) }
        return t
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
