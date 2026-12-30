import Foundation

// MARK: - Booking a table: the parts that are only words and links
//
// Plain Foundation on purpose, so it can be tested without an iPhone (UnitTests/BookWordsTests.swift).

/// What a table is asked for with. Nil or zero is what they haven't said yet.
struct TableWant: Codable, Equatable {
    var day: TripDay?
    /// Minutes since midnight, at the place.
    var minutes: Int?
    var party = 0
    var isWhole: Bool { day != nil && minutes != nil && party > 0 }

    /// "19:00", as the server and the booking pages write it.
    var clock: String? { minutes.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } }
    static func minutes(_ clock: String) -> Int? {
        let p = clock.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 && (0..<24).contains(p[0]) && (0..<60).contains(p[1]) ? p[0] * 60 + p[1] : nil
    }
    static func day(_ s: String) -> TripDay? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? TripDay(p[0], p[1], p[2]) : nil
    }
    func date(_ zone: TimeZone) -> Date? { minutes.flatMap { m in day.map { $0.at(Double(m) / 60, zone) } } }
    /// It has already been, or is in the next ten minutes: nobody can book that.
    func isPast(_ now: Date, _ zone: TimeZone) -> Bool {
        if let d = date(zone) { return d < now.addingTimeInterval(600) }
        return day.map { $0 < TripDay(now, zone) } ?? false
    }
}

// MARK: - The booking page, with the details filled in

enum BookingPage {
    /// Whether the page takes the day, time and people from its link. Only companies that say so themselves, or where
    /// another developer has shown it works. Everywhere else the person types them again, and is told so.
    static func fills(_ url: URL) -> Bool { keys(url) != nil }
    /// Resy takes the day and the people, and no time.
    static func takesTime(_ url: URL) -> Bool { keys(url).map { $0.joined || $0.time != nil } ?? false }

    private struct Keys { let day: String, time: String?, party: String; var joined = false }
    private static func keys(_ url: URL) -> Keys? {
        let host = url.host()?.lowercased() ?? "", path = url.path().lowercased()
        func on(_ h: String) -> Bool { host == h || host.hasSuffix("." + h) }
        if host.hasPrefix("opentable.") || host.contains(".opentable.") {
            if path.contains("/restref/") { return Keys(day: "datetime", time: nil, party: "partysize", joined: true) }
            return Keys(day: "dateTime", time: nil, party: "covers", joined: true)
        }
        if on("resy.com") { return Keys(day: "date", time: nil, party: "seats") }
        if on("sevenrooms.com") { return Keys(day: "date", time: "start_time", party: "party_size") }
        // Both of these are in the company's own help pages.
        if on("bookings.zenchef.com") { return Keys(day: "day", time: "slot", party: "pax") }
        if on("resdiary.com") { return Keys(day: "date", time: "time", party: "partySize") }
        return nil
    }

    /// The same page, opened on their day, time and people. A page that doesn't take them comes back as it was.
    static func filled(_ url: URL, _ w: TableWant) -> URL {
        var url = page(url)
        guard let k = keys(url), let day = w.day, w.party > 0 else { return url }
        url = search(url)
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var add = [(k.party, "\(w.party)")]
        if k.joined { add.append((k.day, day.description + "T" + (w.clock ?? "19:00"))) }
        else { add.append((k.day, day.description)); if let t = k.time, let clock = w.clock { add.append((t, clock)) } }
        let mine = Set(add.map { $0.0.lowercased() })
        c.queryItems = (c.queryItems ?? []).filter { !mine.contains($0.name.lowercased()) } + add.map { URLQueryItem(name: $0.0, value: $0.1) }
        return c.url ?? url
    }

    /// SevenRooms has two pages for a place. Tried by hand on 30 Dec 2026: the plain one ignored the details at Cipriani, La Petite
    /// Maison and FOC, and the search page took them at all three. A place still on their old calendar (Sushisamba) drops them
    /// either way. A page for a group of places has no search page we know of, so it stays.
    static func search(_ url: URL) -> URL {
        guard let host = url.host()?.lowercased(), host == "sevenrooms.com" || host.hasSuffix(".sevenrooms.com") else { return url }
        let parts = url.path().split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[0] == "reservations" else { return url }
        let venues = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "venues" }?.value?.split(separator: ",").map(String.init)
        if let venues, !venues.contains(parts[1]) { return url }
        return URL(string: "https://www.sevenrooms.com/explore/\(parts[1])/reservations/create/search/") ?? url
    }

    /// OpenTable's button on a website is a script. The page behind it is the same restaurant's number on another address.
    static func page(_ url: URL) -> URL {
        guard let host = url.host()?.lowercased(), host.contains("opentable."), url.path().contains("/widget/"),
              let rid = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name.lowercased() == "rid" })?.value, Int(rid) != nil else { return url }
        return URL(string: "https://\(host)/restref/client?rid=\(rid)&restref=\(rid)") ?? url
    }
}

// MARK: - WhatsApp

enum BookingChat {
    /// The number a website's own WhatsApp button goes to. A share button has no number, so it isn't one.
    static func number(in html: String) -> String? {
        let text = html.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "%2B", with: "").replacingOccurrences(of: "\\/", with: "/")
        for p in [#"wa\.me/\+?(\d{8,15})\b"#, #"(?:api|web)\.whatsapp\.com/send/?\?(?:[^"'\s<>]*&)?phone=\+?(\d{8,15})\b"#, #"whatsapp://send/?\?(?:[^"'\s<>]*&)?phone=\+?(\d{8,15})\b"#] {
            if let r = try? NSRegularExpression(pattern: p), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let at = Range(m.range(at: 1), in: text) { return String(text[at]) }
        }
        return nil
    }
    /// A number somebody typed on a map: "+971 50 123 4567", or already a wa.me address.
    static func number(typed s: String) -> String? {
        if let n = number(in: s) { return n }
        let d = s.filter { ("0"..."9").contains($0) }
        // Without the country in front it could ring somebody else.
        return s.trimmingCharacters(in: .whitespaces).hasPrefix("+") && (8...15).contains(d.count) ? d : nil
    }

    /// In the language of the place when Chili speaks it, otherwise in English: it's them who read it.
    static func language(country: String, theirs: String) -> String {
        let spoken = ["ES": "es", "MX": "es", "AR": "es", "CO": "es", "CL": "es", "PE": "es", "UY": "es", "BR": "pt", "PT": "pt", "PL": "pl"][country.uppercased()]
        return spoken == String(theirs.prefix(2)) ? spoken! : "en"
    }
    static func message(_ w: TableWant, name: String, also: String = "", language: String) -> String {
        guard let day = w.day, let m = w.minutes else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: ["es": "es_ES", "pt": "pt_PT", "pl": "pl_PL"][language] ?? "en_GB"); f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        let on = f.string(from: day.at(12, f.timeZone)), clock = language == "en" ? english(m) : w.clock ?? ""
        let who = name.trimmingCharacters(in: .whitespacesAndNewlines), n = w.party
        let parts: [String?] = switch language {
        case "es": ["Hola, ¿podría reservar una mesa para \(n) el \(on) a las \(clock)?", who.isEmpty ? nil : "A nombre de \(who).", also.isEmpty ? nil : "Importante: \(also).", "Gracias."]
        case "pt": ["Olá, posso reservar uma mesa para \(n) em \(on), às \(clock)?", who.isEmpty ? nil : "Em nome de \(who).", also.isEmpty ? nil : "Importante: \(also).", "Agradeço desde já."]
        case "pl": ["Dzień dobry, chcę zarezerwować stolik. Liczba osób: \(n). Termin: \(on), \(clock).", who.isEmpty ? nil : "Rezerwacja na: \(who).", also.isEmpty ? nil : "Ważne: \(also).", "Dziękuję."]
        default: ["Hello, could I book a table for \(n) on \(on) at \(clock)?", who.isEmpty ? nil : "The name is \(who).", also.isEmpty ? nil : "Please note: \(also).", "Thank you."]
        }
        return parts.compactMap { $0 }.joined(separator: " ")
    }
    private static func english(_ m: Int) -> String { "\(m / 60 % 12 == 0 ? 12 : m / 60 % 12)\(m % 60 == 0 ? "" : String(format: ":%02d", m % 60)) \(m < 720 ? "am" : "pm")" }
    static func url(_ number: String, _ text: String) -> URL? {
        // Everything but plain letters and digits is escaped: a plus would arrive as a space.
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.intersection(CharacterSet(charactersIn: "a"..."z").union(.init(charactersIn: "A"..."Z")).union(.init(charactersIn: "0"..."9"))))
            .flatMap { URL(string: "https://wa.me/\(number)?text=\($0)") }
    }
}

#if !APPCLIP
// MARK: - "Book Zuma for 4 tomorrow at 7", read on the phone

/// Only used when the server can't read it: offline, no yes to Claude, or slow. In the five languages Chili speaks.
struct BookingAsk: Equatable {
    enum What: String { case new, change, cancel, show }
    var what: What
    var want = TableWant()
    /// The place as they wrote it, or "" when no name could be told apart from the rest.
    var place = ""

    private static let verbs = ["book", "reserve", "reservar", "reserva", "resérvame", "resérvanos", "reservame", "marca mesa", "marcar mesa", "zarezerwuj", "zarezerwować", "rezerwacja", "rezerwację", "rezerwacji"]
    private static let tables = ["table", "booking", "reservation", "mesa", "reserva", "stolik", "rezerwacja", "rezerwację", "rezerwacji"]
    private static let others = ["hotel", "flight", "flights", "taxi", "uber", "train", "ticket", "tickets", "vuelo", "tren", "voo", "comboio", "trem", "lot", "pociąg", "bilet", "recommendation", "recommendations", "book club"]
    private static func says(_ q: String, _ words: [String]) -> Bool {
        let t = " " + TripCities.fold(q) + " "
        return words.contains { t.contains(" " + TripCities.fold($0) + " ") }
    }

    /// Nil when it isn't about booking a table.
    static func read(_ q: String, today: TripDay) -> BookingAsk? {
        guard !says(q, others), !says(q, ["do i need to", "do we need to", "should i", "need to book", "without booking", "without a reservation", "hace falta reservar", "sin reserva", "preciso reservar", "sem reserva", "bez rezerwacji", "booked"]) || says(q, ["what have i booked", "what have we booked"]) else { return nil }
        let table = says(q, tables)
        let what: What
        if table, says(q, ["cancel", "cancela", "cancelar", "anula", "anular", "desmarca", "desmarcar", "odwołaj", "anuluj"]) { what = .cancel }
        else if table, says(q, ["move", "change", "push", "make it", "cambia", "cambiar", "mueve", "muda", "mudar", "altera", "alterar", "zmień", "przesuń", "przełóż"]) { what = .change }
        else if says(q, ["what have i booked", "what have we booked", "my bookings", "my reservations", "mis reservas", "as minhas reservas", "minhas reservas", "moje rezerwacje"]) || (table && says(q, ["when is", "what time is", "cuándo es", "a qué hora es", "quando é", "a que horas é", "kiedy mam", "o której mam"])) { what = .show }
        else if says(q, verbs) || says(q, ["table for", "get a table", "get us a table", "get me a table", "mesa para", "stolik dla", "stolik na"]) { what = .new }
        else { return nil }
        var a = BookingAsk(what: what)
        var rest = " " + q + " "
        a.want.minutes = clock(&rest)
        a.want.party = party(&rest)
        if says(q, ["tonight", "this evening", "esta noche", "hoje à noite", "esta noite", "dziś wieczorem"]) { a.want.day = today }
        else { a.want.day = TripAsk.read(rest, today: today).first }
        a.place = name(rest)
        return a
    }

    private static func take(_ s: inout String, _ pattern: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let whole = Range(m.range, in: s) else { return nil }
        let parts = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
        s.replaceSubrange(whole, with: " | ")
        return parts
    }

    static func clock(_ s: inout String) -> Int? {
        let morning = says(s, ["morning", "breakfast", "am", "desayuno", "mañana por la mañana", "de la mañana", "pequeno-almoço", "da manhã", "café da manhã", "rano", "śniadanie"])
        let brunch = says(s, ["brunch"])
        if take(&s, #"\b(?:at\s+)?(?:noon|midday|mediod[ií]a|meio-dia|w południe)\b"#) != nil { return 720 }
        if let p = take(&s, #"\bhalf (?:past )?(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\d{1,2})\b"#), let h = Int(p[1]) ?? numbers[p[1].lowercased()] { return after(h, 30, morning, brunch) }
        let tail = #"(?!\s*(?:people|persons|of us|guests|personas|pessoas|osób|osoby|os\b|/|\.\d))"#
        // "7pm", "7:30", "19h", "7.30 pm": a number that can only be a time.
        if let p = take(&s, #"(?:\b(?:at|around|for|about|like|by|a las|a la|às|as|pelas|o|około)\s+)?\b(\d{1,2})(?:[:.h](\d{2}))?\s*(a\.?m\.?|p\.?m\.?|h)(?![\p{L}\d])"#), let h = Int(p[1]), h < 25 {
            let half = p[3].lowercased().first, m = Int(p[2]) ?? 0
            if half == "p" { return (h % 12 + 12) * 60 + m }
            if half == "a" { return h % 12 * 60 + m }
            return h > 12 ? h % 24 * 60 + m : after(h, m, morning, brunch)
        }
        if let p = take(&s, #"\b(\d{1,2}):(\d{2})\b"#), let h = Int(p[1]), let m = Int(p[2]), h < 24, m < 60 { return after(h, m, morning, brunch) }
        // "at 7", "a las 9", "às 20", "o 19".
        if let p = take(&s, #"(?<![\p{L}\d])(?:at|around|about|a las|a la|às|as|pelas|o|około)\s+(?:like\s+|around\s+|about\s+)?(\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?![\p{L}\d:])"# + tail), let h = Int(p[1]) ?? numbers[p[1].lowercased()], h < 25 { return after(h, 0, morning, brunch) }
        // "Move my table to 9."
        if let p = take(&s, #"\b(?:make it|to|para las|para as|na)\s+(\d{1,2})(?![\p{L}\d:])"# + tail), let h = Int(p[1]), h < 25 { return after(h, 0, morning, brunch) }
        return nil
    }
    /// "At 7" is dinner. Only a morning, or a late brunch, makes it anything else.
    private static func after(_ h: Int, _ m: Int, _ morning: Bool, _ brunch: Bool) -> Int {
        let h = h % 24
        if h == 0 || h > 12 || morning || (brunch && h > 8) { return h * 60 + m }
        return h == 12 ? 720 + m : (h + 12) * 60 + m
    }

    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "um": 1, "uma": 1, "dois": 2, "duas": 2, "três": 3, "quatro": 4, "sete": 7, "oito": 8,
        "dwóch": 2, "dwojga": 2, "dwie": 2, "trzech": 3, "trojga": 3, "trzy": 3, "czterech": 4, "czworga": 4, "cztery": 4, "pięciu": 5, "sześciu": 6, "jednej": 1]
    static func party(_ s: inout String) -> Int {
        let n = #"(\d{1,2}|"# + numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
        func count(_ x: String) -> Int { let k = Int(x) ?? numbers[x.lowercased()] ?? 0; return (1...50).contains(k) ? k : 0 }
        if let p = take(&s, #"\bme and "# + n + #"\s+(?:friends|others|people|mates)\b"#) { return count(p[1]) + 1 }
        if let p = take(&s, #"(?<![\p{L}\d])(?:for\s+|para\s+|pra\s+|dla\s+|we're\s+|we are\s+|somos\s+)?"# + n + #"\s*(?:people|persons|guests|of us|personas|pessoas|osób|osoby|osobe)(?![\p{L}\d])"#) { return count(p[1]) }
        if let p = take(&s, #"(?<![\p{L}\d])(?:for|para|pra|dla)\s+"# + n + #"(?![\p{L}\d:]|\.\d|\s*(?:pm|am|h\b|days?|nights?|january|february|march|april|may|june|july|august|september|october|november|december))"#) { return count(p[1]) }
        if take(&s, #"\bfor (?:me and my|the two of us|me and \p{Lu}\p{L}+)(?![\p{L}])"#) != nil { return 2 }
        return 0
    }

    private static let small: Set<String> = ["a", "an", "at", "the", "table", "me", "us", "my", "our", "hey", "hi", "chili", "please", "can", "you", "could", "for", "on", "in", "to", "it", "this", "that", "restaurant", "place", "cafe", "bar", "somewhere", "get", "make", "book", "reserve", "reservation", "booking", "cancel", "move", "change", "when", "is", "what", "have", "i", "booked", "tonight", "today", "tomorrow", "next", "evening", "lunch", "dinner", "brunch", "breakfast", "from", "and", "with", "of", "by", "like", "around", "instead", "we", "want", "need", "would", "like", "new", "there", "time", "date", "birthday",
        "una", "un", "mesa", "para", "el", "la", "en", "de", "del", "mi", "por", "favor", "quiero", "reservar", "reserva", "reservame", "reservanos", "cancela", "cancelar", "anula", "cambia", "cambiar", "manana", "hoy", "esta", "noche", "a", "las", "restaurante", "cuando", "es", "uma", "um", "no", "na", "em", "o", "os", "as", "do", "da", "minha", "pra", "marca", "marcar", "hoje", "amanha", "noite", "quero", "muda", "quando", "e",
        "zarezerwuj", "zarezerwowac", "stolik", "w", "we", "na", "dla", "jutro", "dzis", "wieczorem", "moja", "moj", "rezerwacje", "rezerwacja", "rezerwacji", "odwolaj", "anuluj", "zmien", "przesun", "prosze", "chce", "do", "z", "restauracji", "kiedy", "mam",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo", "segunda", "terca", "quarta", "quinta", "sexta", "poniedzialek", "wtorek", "sroda", "srode", "czwartek", "piatek", "sobota", "sobote", "niedziela", "niedziele",
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december", "enero", "febrero", "marzo", "abril", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre", "janeiro", "fevereiro", "marco", "maio", "junho", "julho", "setembro", "outubro", "novembro", "dezembro", "stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "wrzesnia", "pazdziernika", "listopada", "grudnia"]
    /// What's left once the day, the time and the people are taken out: the longest run of words that isn't small talk.
    /// "Bar Cicheti" keeps its "Bar" and "The Coconut Club" its "The", because a small word beside a name is part of it when written big.
    static func name(_ s: String) -> String {
        var runs: [[String]] = [[]], opens = true
        for piece in s.split(separator: "|", omittingEmptySubsequences: false) {
            for raw in piece.split(whereSeparator: \.isWhitespace) {
                let w = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",.?!;:\"\u{201C}\u{201D}")), k = TripCities.fold(w)
                // The first word of a sentence is always written big.
                let first = opens
                if !k.isEmpty { opens = false }
                if k.isEmpty { if w == "&", runs.last?.isEmpty == false { runs[runs.count - 1].append(w) }; continue }
                let big = w.first?.isUppercase == true && !first
                // "at the Ivy", "book a table": small words start nothing unless they're written big.
                if small.contains(k) || Int(k) != nil {
                    let day = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december", "chili", "i"].contains(k)
                    if big, !day { runs[runs.count - 1].append(w) }
                    else if Int(k) != nil, runs.last?.isEmpty == false { runs[runs.count - 1].append(w) }
                    else if runs.last?.isEmpty == false { runs.append([]) }
                } else { runs[runs.count - 1].append(w) }
                if raw.last.map({ ",;?!".contains($0) }) == true, runs.last?.isEmpty == false { runs.append([]) }
            }
            if runs.last?.isEmpty == false { runs.append([]) }
        }
        // Only small words written big ("Bar", "Book") name nothing.
        let real = runs.filter { r in r.contains { !small.contains(TripCities.fold($0)) } }
        return (real.max { $0.count < $1.count } ?? []).joined(separator: " ")
    }
}
#endif
