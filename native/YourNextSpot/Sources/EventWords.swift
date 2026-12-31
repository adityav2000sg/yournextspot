import Foundation

// MARK: - What a calendar entry says it was, with nothing of the phone's in it
//
// "Study Corp Finance @ library" became a meal at a restaurant called The Library, because the only question asked was
// whether some restaurant has that name. An entry is read in this order:
//  1. What were you doing? The words before "at" or "@". A meal or a drink is a yes, whatever else is said ("Client dinner").
//  2. Studying, the gym, a flight, the dentist, the cinema: never a visit, wherever it was. Only a booking site's link says otherwise.
//  3. A meeting or an interview: a visit only when its place was picked on a map, because people do meet in cafés.
//  4. A plain word for a room ("library", "office", "home") isn't a restaurant's name. "Dinner at The Library" is.
enum EventWords {
    enum Doing { case meal, meeting, errand, unsaid }

    private static let meals: Set<String> = [
        "breakfast", "brunch", "lunch", "lunches", "luncheon", "dinner", "dinners", "supper", "meal", "drinks", "drink", "cocktails", "cocktail", "aperitif", "aperitivo",
        "beer", "beers", "pint", "pints", "wine", "coffee", "coffees", "tea", "dessert", "bbq", "buffet", "omakase", "tapas", "sushi", "ramen", "pizza", "iftar", "suhoor", "sehri",
        "desayuno", "almuerzo", "comida", "cena", "copas", "cerveza", "cervezas", "almoco", "jantar", "cerveja", "sniadanie", "obiad", "kolacja", "kawa", "piwo", "drinki", "colazione", "pranzo",
    ]
    /// Getting food ready, or paying for it, isn't going out for it.
    private static let chores = ["cook", "cooking", "prep", "preparation", "make", "buy", "order", "pay", "plan", "deliver", "delivery", "machine", "leftovers"]

    private static let errands: [String] = [
        // Learning
        "study", "studying", "reading", "read", "tuition", "practice", "rehearsal", "recital", "hackathon", "podcast", "revision", "revise", "homework", "coursework", "assignment", "assignments", "lecture", "lectures", "seminar", "tutorial", "tutoring", "tutor", "class", "classes", "lesson",
        "lessons", "exam", "exams", "midterm", "midterms", "finals", "quiz", "thesis", "dissertation", "group project", "webinar", "workshop", "training", "orientation", "graduation",
        "estudiar", "clase", "clases", "examen", "estudar", "aula", "exame", "nauka", "zajecia", "egzamin", "wyklad", "lezione", "esame",
        // Moving
        "gym", "pt session", "training session", "workout", "dance", "yoga", "pilates", "crossfit", "hyrox", "spin class", "run", "running", "parkrun", "marathon", "swim", "swimming", "tennis", "padel", "pickleball", "football", "soccer", "basketball",
        "cricket", "golf", "badminton", "squash", "boxing", "climbing", "hike", "gimnasio", "academia", "silownia", "trening", "palestra",
        // Health and looks
        "dentist", "doctor", "doctors", "gp", "physio", "physiotherapy", "clinic", "hospital", "checkup", "check up", "vaccine", "vaccination", "blood test", "mri", "therapy", "therapist", "optician", "vet",
        "massage", "haircut", "hair cut", "barber", "hairdresser", "salon", "nails", "manicure", "facial", "dentista", "medico", "peluqueria", "cabeleireiro", "lekarz", "dentysta", "fryzjer", "parrucchiere",
        // Getting about
        "flight", "flights", "fly", "flying", "boarding", "check in", "checkin", "check out", "checkout", "train to", "bus to", "taxi", "uber", "airport", "pick up", "pickup", "drop off", "dropoff", "visa", "passport",
        "vuelo", "voo", "volo", "wylot",
        // Out, but not to eat
        "movie", "cinema", "film", "concert", "theatre", "theater", "musical", "museum", "church", "mass", "mosque", "prayer", "prayers", "funeral", "cine", "kino",
        // Life
        "groceries", "grocery", "laundry", "cleaning", "cleaner", "rent", "rent due", "bill due", "renew", "renewal", "viewing", "movers", "moving", "dry cleaning", "repair", "repairs", "plumber", "electrician", "maintenance",
        "car service", "bank", "errands", "delivery", "parents evening", "school run",
        // Work with no table in it
        "call", "conference", "career fair", "offsite", "presentation", "deadline", "shift", "standup", "stand up", "all hands", "town hall", "townhall", "sprint", "retro", "demo", "zoom",
    ]
    private static let meetings: [String] = [
        "meeting", "meetings", "mtg", "sync", "interview", "review", "kickoff", "kick off", "networking", "discussion", "1 1", "121", "one on one", "office hours", "appointment", "viewings",
        "reuniao", "entrevista", "spotkanie", "riunione", "lunch and learn", "lunch learn",
    ]
    /// Bars and restaurants whose names sound like something else.
    private static let names = ["flight club", "the gym kitchen", "swingers crazy golf", "the exam room"]

    /// A room or a building, and which one isn't said.
    private static let rooms: Set<String> = [
        "library", "gym", "office", "home", "house", "school", "college", "university", "uni", "campus", "classroom", "class", "studio", "lab", "work", "hotel", "airport", "station", "hospital", "clinic", "church",
        "mosque", "temple", "park", "beach", "pool", "mall", "cinema", "theatre", "theater", "museum", "bank", "salon", "club", "clubhouse", "lobby", "reception", "canteen", "kitchen", "garden", "terrace", "rooftop",
        "mine", "yours", "ours", "town", "city", "downtown", "tbc", "tbd", "biblioteca", "casa", "oficina", "escritorio", "escuela", "escola", "biblioteka", "dom", "biuro", "szkola", "ufficio", "scuola",
    ]

    /// "a cafe", "wine bar": a kind of place, and which one isn't said.
    private static let kinds: Set<String> = ["cafe", "caffe", "coffee", "shop", "restaurant", "restaurante", "ristorante", "bar", "pub", "bistro", "bakery", "wine", "cocktail", "hawker", "centre", "center", "food", "court", "place"]

    /// Lower case, no accents, one space between words, one at each end.
    private static func plain(_ s: String) -> String {
        " " + NameMatch.words(s.replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "Ł", with: "l")).joined(separator: " ") + " "
    }
    private static func has(_ text: String, _ any: [String]) -> Bool { any.contains { text.contains(" \($0) ") } }

    /// The part that says what you were doing: "Study Corp Finance @ library" is "Study Corp Finance".
    static func activity(_ title: String) -> String {
        guard let r = title.range(of: #"(\s@\s?|@|\sat\s)(?!.*(@|\sat\s))"#, options: [.regularExpression, .caseInsensitive]) else { return title }
        return String(title[..<r.lowerBound])
    }

    /// "Reservation: The Study" says a table, then its name.
    private static func isTable(_ title: String) -> Bool {
        title.range(of: #"^\s*(reservation|table|booking)\s*[:\-]\s*\S|^\s*table (at|for)\b|\bfor \d{1,2}( people| pax)?\s*$|\b\d{1,2} ?(pax|covers)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func doing(_ title: String?) -> Doing {
        guard let title, !title.isEmpty else { return .unsaid }
        var t = plain(activity(title))
        for n in names { t = t.replacingOccurrences(of: " \(n) ", with: " ") }
        if has(t, ["lunch and learn", "lunch learn"]) { return .meeting }
        let eats = t.split(separator: " ").contains { meals.contains(String($0)) }
        if eats { return has(t, chores) ? .errand : .meal }
        // "Booking: Haircut" books a haircut, not a table.
        if let c = title.firstIndex(of: ":"), errands.contains(plain(String(title[title.index(after: c)...])).trimmingCharacters(in: .whitespaces)) { return .errand }
        if has(t, errands) { return isTable(title) && !has(t, ["flight", "flights", "vuelo", "voo", "volo", "airport", "class", "taxi"]) ? .unsaid : .errand }
        return has(t, meetings) && !isTable(title) ? .meeting : .unsaid
    }

    /// "library", "the office", "Meeting room 4": somewhere, but not a name. "The Library" with capitals is one, after a meal.
    static func isRoom(_ said: String, after doing: Doing) -> Bool {
        // "Library, Main Street" is still only a library.
        let said = said.split(separator: ",").first.map(String.init) ?? said
        let w = NameMatch.words(said).filter { !["the", "my", "our", "a", "in", "at"].contains($0) }
        if w.isEmpty { return true }
        let numbered = ["room", "level", "floor", "gate", "terminal", "block", "seat", "building"]
        if w.count <= 4, w.contains(where: numbered.contains), w.contains(where: { $0.first?.isNumber == true }) || w.last == "room" { return true }
        guard w.count == 1 && rooms.contains(w[0]) || w.allSatisfy(kinds.contains) else { return false }
        let named = said.trimmingCharacters(in: .whitespaces).range(of: #"^(The|the) \p{Lu}"#, options: .regularExpression) != nil
        return !(named && doing == .meal)
    }

    // MARK: Which meal

    /// The meal the title names, as a place in Experience.moments: 0 breakfast, 1 brunch, 2 lunch, 3 afternoon, 4 dinner.
    /// Nil when it names none, or two ("Lunch or dinner?"). `place` is where it was: "Breakfast Club, 8pm" doesn't name a meal.
    static func meal(_ title: String?, at place: String = "") -> Int? {
        guard let title, !title.isEmpty else { return nil }
        var t = plain(activity(title))
        let name = NameMatch.words(place).filter { $0 != "the" }.joined(separator: " ")
        if !name.isEmpty { t = t.replacingOccurrences(of: " \(name) ", with: " ") }
        var said: Set<Int> = []
        for (words, slot) in [(["pequeno almoco", "cafe da manha"], 0), (["afternoon tea", "high tea"], 3)] {
            for w in words where t.contains(" \(w) ") { said.insert(slot); t = t.replacingOccurrences(of: " \(w) ", with: " ") }
        }
        for (words, slot) in [(["breakfast", "desayuno", "sniadanie", "colazione"], 0), (["brunch"], 1), (["lunch", "luncheon", "almuerzo", "comida", "almoco", "obiad", "pranzo"], 2),
                              (["dinner", "supper", "cena", "jantar", "kolacja"], 4)] where has(t, words) { said.insert(slot) }
        return said.count == 1 ? said.first : nil
    }

    // MARK: The names to look up

    /// What an entry says, copied out of the calendar.
    struct Entry {
        var title: String? = nil
        /// The first line of its Location.
        var location = ""
        /// Its place was picked on a map.
        var pinned = false
        var notes: String? = nil
        /// Any links it carries, in its Location or its own link.
        var link = ""
    }

    /// The names worth looking up, most likely first. None: it wasn't somewhere to eat or drink, or it doesn't say where.
    /// `isSomebody`: "Dinner Ben" is who, not where.
    static func names(_ e: Entry, isSomebody: (String) -> Bool = { _ in false }) -> [(name: String, isLocation: Bool)] {
        let what = doing(e.title)
        var out: [(name: String, isLocation: Bool)] = []
        func add(_ n: String, location: Bool = false) {
            guard !out.contains(where: { $0.name.lowercased() == n.lowercased() }) else { return }
            out.append((n, location))
        }
        let sites = { PlainBooking.names(inNotes: nil, link: "\(e.link) \(e.notes ?? "")").forEach { add($0) } }
        switch what {
        case .errand: sites()
        case .meeting:
            if e.pinned, !isRoom(e.location, after: what) { add(e.location, location: true) }
            sites()
        case .meal, .unsaid:
            let tidy = TripCalendar.placeInTitle(e.title)
            if let tidy, !isRoom(tidy, after: what) { add(tidy) }
            if !e.location.isEmpty, !isRoom(e.location, after: what) { add(e.location, location: true) }
            // Less tidy ones: "Zuma 8pm", then what a booking site wrote in the notes or the link.
            if tidy == nil, let n = PlainBooking.name(inTitle: e.title), !isSomebody(n), !isRoom(n, after: what) { add(n) }
            PlainBooking.names(inNotes: e.notes, link: e.link).filter { !isRoom($0, after: what) }.forEach { add($0) }
        }
        return out
    }

    // MARK: When, where you were

    /// The time as it was written, on this phone's clock. Lunch at 12:30 in Singapore is 8:30 on a phone in Dubai, and a late
    /// dinner in New York is the next day: both kept the wrong meal or the wrong day.
    static func asWritten(_ date: Date, zone: String?, in here: TimeZone = .current) -> Date {
        // An entry sent in universal time doesn't say where it was.
        guard let zone, !["UTC", "GMT", "Etc/UTC", "Etc/GMT", "GMT+0000"].contains(zone), let there = TimeZone(identifier: zone) else { return date }
        guard there.secondsFromGMT(for: date) != here.secondsFromGMT(for: date) else { return date }
        var a = Calendar(identifier: .gregorian), b = Calendar(identifier: .gregorian)
        a.timeZone = there; b.timeZone = here
        return b.date(from: a.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)) ?? date
    }
}
