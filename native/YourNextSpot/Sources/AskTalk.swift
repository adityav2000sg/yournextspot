#if !APPCLIP
import SwiftUI
import CoreLocation
import MapKit

// MARK: - Ask Chili: from a question to what's on screen
//
// The server turns the question into filters. The answer comes from your visits, your friends' and real votes
// (AskAnswers.swift, /ask/places). Claude chooses which of Chili's places suit what was said and writes a line to go
// with them, or a word back to a hello; it can never add a place. Everything else is Chili's own words.
//
// It's a conversation: `turns` is everything said. Only what they typed and the names Chili suggested are ever sent back,
// never an answer about their own visits.

/// A place to go, with whose vote it is (server/src/routes/ask.ts).
struct AskSpot: Decodable, Equatable {
    struct Vote: Decodable, Equatable { let kind: String; let line: String; var source: String?; var url: String? }
    struct Spot: Decodable, Equatable { var lat: Double?; var lng: Double? }
    let name: String
    let kind: String
    var place: PlaceDTO?
    var hint: Spot?
    /// Strongest first, never empty.
    let votes: [Vote]
    let been: Bool, priceKnown: Bool
    var vote: Vote { votes.first ?? Vote(kind: "", line: "") }
    /// A list it's on, when a friend's word comes first: both are worth knowing.
    var listed: String? { votes.dropFirst().first { $0.kind == "guide" }?.line }
    static func == (a: AskSpot, b: AskSpot) -> Bool { a.name == b.name && a.votes == b.votes }
}

private extension String { var nonEmpty: String? { isEmpty ? nil : self } }

/// Everything the screen needs for one answer.
struct AskReply {
    enum Do: Equatable { case openVisit(String), addPlace, signIn, plan(String), tryCity(String, String) }
    struct Choice: Identifiable { let id: String; let label: String; let visit: Visit }
    struct Pick: Identifiable { let spot: AskSpot; let place: Place; var id: String { place.id }; var onMaps: Bool { place.lat != 0 || place.lng != 0 } }
    /// One of the places (or cities) an answer about their own visits is made of.
    struct Row: Identifiable { let id: String; let title: String; let line: String; var place: Place?; var visitId: String? }
    struct Face: Identifiable { let friend: Friend; let count: Int; var id: String { friend.id } }

    var pose: AskPose
    var title: String
    var lines: [String] = []
    /// The visit whose photo is the answer.
    var visit: Visit?
    /// "Was it one of these?", "Which night?"
    var choices: [Choice] = []
    /// Said above the picks: whether they or their friends have been, and whose votes these are.
    var before: String?
    /// Somewhere to go, best first.
    var picks: [Pick] = []
    var faces: [Face] = []
    /// Where a number comes from, or everywhere that fits: all of them, most first.
    var rows: [Row] = []
    /// One main thing to do, and its words.
    var action: (Do, String)?
    /// What they might ask next, sent as they are.
    var more: [String] = []
    /// It really answered something, so it can count towards the free three. Finding nothing never counts.
    var counts = false
    /// Something they asked for that Ask can't vouch for.
    var cautious = false
    /// These fit what was asked. Otherwise they're a guess, and "Neither" is an answer too.
    var isSure = false
    /// A table on its way. Its own words are on it, and it changes in place.
    var table: TableTalk?
    /// "Which one?": places to book, or tables they have.
    var options: [Option] = []
    /// Only talk, or a question back: said in everyday size, not as a headline.
    var isTalk = false
    struct Option: Identifiable { enum What { case place(Place), table(BookedTable) }; let id: String; let label: String; let line: String; let what: What }
}

@MainActor
final class AskTalk: ObservableObject {
    /// `consent`: a first question is waiting for a yes or a no to Claude reading it.
    enum Stage { case resting, consent, looking([String]), answered(AskReply) }
    @Published var stage = Stage.resting { didSet { keep() } }
    @Published var question = ""
    /// Everything said so far, oldest first. The last one is on screen as `stage` has it.
    struct Turn: Identifiable {
        let id: Int
        var question: String
        var reply: AskReply?
        /// They wrote it themselves, so it may be sent along with what they say next.
        var isTyped = true
        /// Shown in full, not held behind Pro.
        var isOpen = false
    }
    @Published private(set) var turns: [Turn] = []
    /// One of the free three has gone on this conversation: the rest of it is part of that one, until a new one starts.
    var isPaid = false
    private func keep() {
        guard case .answered(let r) = stage else { return }
        if turns.isEmpty { turns.append(Turn(id: run, question: question, isTyped: false)) }
        turns[turns.count - 1].reply = r
    }
    /// The answer on screen was let through.
    func opened() { if !turns.isEmpty { turns[turns.count - 1].isOpen = true } }
    private func begin(_ q: String) {
        // Asked again after the yes to Claude, it's still the same message.
        if let t = turns.last, t.reply == nil { turns.removeLast() }
        turns.append(Turn(id: run, question: q))
    }

    /// Their own words in this conversation, and the places suggested in it: what a follow-up is understood by. A place out
    /// of their own diary is never in it.
    private func said(besidesLast: Bool) -> [String] {
        guard AskConsent.shared.isYes else { return [] }
        let all = turns.filter(\.isTyped).map(\.question)
        return Array((besidesLast ? all.dropLast() : all[...]).suffix(besidesLast ? 5 : 6))
    }
    private static func suggested(_ r: AskReply?) -> [String] { r?.picks.filter { $0.spot.vote.kind != "own" }.map { String($0.spot.name.prefix(120)) } ?? [] }
    /// The places "the second one" can mean: the last ones, even with a thank you in between.
    private var lastSuggested: [String] { turns.dropLast().suffix(3).reversed().map { Self.suggested($0.reply) }.first { !$0.isEmpty } ?? [] }
    private var suggested: [String] { Array(turns.flatMap { Self.suggested($0.reply) }.suffix(60)) }

    /// Every place suggested in this conversation that they got to see and that suits what they're after now.
    private var shown: [AskReply.Pick] {
        var all: [AskReply.Pick] = []
        for t in turns where t.isOpen {
            for p in t.reply?.picks ?? [] where p.spot.vote.kind != "own" && asked?.suits(p.spot.kind) != false && !all.contains(where: { $0.id == p.id }) { all.append(p) }
        }
        return all
    }
    static var those: String { String(localized: "Show those again") }
    static var anyPrice: String { String(localized: "Any price") }

    /// Goes up when an answer lands.
    @Published var turn = 0
    private var last: AskFilters?
    /// What the answer on screen was asked with, understood or guessed.
    var asked: AskFilters?
    var run = 0
    /// A booking that asked "which place?" or "which one?": what it already knows.
    var halfTable: BookingNote?
    /// The answer that was on screen when this question was asked, for "book it" and "make it 8".
    private(set) var before: AskReply?
    /// The table that question was asked with.
    var lastTable: TableWant? { last?.intent == .book ? last.map { TableWant(day: TableWant.day($0.from), minutes: $0.time.flatMap(TableWant.minutes), party: $0.party) } : nil }
    /// "Make me a food trip", and it asked where: what they say next is the rest of that sentence.
    private var halfTrip: String?
    /// "Book a table", with places on screen: one of those, unless this message asks for something else.
    func meansThose(_ f: AskFilters) -> Bool {
        guard let was = asked, was.intent == .places, before?.picks.isEmpty == false else { return false }
        func same(_ a: String, _ b: String) -> Bool { a.isEmpty || AskDiary.fold(a) == AskDiary.fold(b) }
        return f.dishes == was.dishes && f.cuisines == was.cuisines && f.vibes == was.vibes && same(f.where, was.where) && same(f.occasion ?? "", was.occasion ?? "") && (f.kind == "any" || f.kind == was.kind)
    }
    /// Friends they picked by hand in this question.
    private var chosen: [Friend] = []

    /// "New": forget the question before.
    func clear() { run += 1; isPaid = false; last = nil; asked = nil; halfTrip = nil; halfTable = nil; before = nil; question = ""; turns = []; stage = .resting }

    func ask(_ raw: String, _ friends: [Friend] = []) async {
        let q = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !q.isEmpty else { return }
        // "Try again" under an answer that didn't come: the same message, not a new one.
        if q == Self.again, case .answered(let r) = stage, r.more.contains(Self.again), let t = turns.last { turns.removeLast(); stage = .resting; return await ask(t.question, chosen) }
        run += 1
        let me = run, store = Store.shared, started = Date.now
        // Kept through the yes to Claude: asking again right after must not lose it.
        if case .answered(let r) = stage { if !r.isTalk, !r.more.contains(Self.again) { before = r } } else if case .resting = stage, turns.isEmpty { before = nil }
        question = q; chosen = friends
        begin(q)
        // Offline there's nothing to send, so nothing to ask about yet.
        if AskConsent.shared.said == nil, Self.canSend { stage = .consent; return }
        // The two ways on when a list has run out. Chili wrote these words, so there's nothing to work out.
        if q == Self.those, !shown.isEmpty {
            stage = .answered(AskReply(pose: .holding(.pin), title: q, before: String(localized: "Here's everything I suggested, first to last."), picks: shown))
            turn += 1
            return
        }
        stage = .looking([String(localized: "Reading that")])
        let understood: AskFilters?
        if q == Self.anyPrice, var was = asked, was.intent == .places { was.price = "any"; was.isNew = false; understood = was }
        else { understood = await Self.understand(q, last, said: said(besidesLast: true), shown: lastSuggested) }
        guard me == run else { return }
        var f = understood ?? AskFilters()
        // A day, an hour or a number they plainly said is never lost, whoever read the rest.
        if understood?.intent == .book, f.booking != "show", let b = BookingAsk.read(q, today: TripDay(.now, .current)) {
            if f.from.isEmpty, let d = b.want.day { f.from = d.description; f.to = f.from }
            if f.time?.isEmpty != false { f.time = b.want.clock }
            if f.party == 0 { f.party = b.want.party }
        }
        if understood == nil {
            f.intent = TripRules.isTrip(q) ? .trip : AskGuess.intent(q)
            // An allergy wins over everything, a booking over the rest.
            if f.intent != .safety, Tables.isOn, let b = BookingAsk.read(q, today: TripDay(.now, .current)) { f = Self.filters(b, AskGuess.places(q)) }
            if f.intent == .places { f = AskGuess.places(q) }
            if f.intent == .friends { f.where = AskGuess.city(q) }
            // The ones offered under picks mean the ones on screen, tapped or typed, and so does "with my wife".
            func says(_ s: String) -> Bool { AskDiary.fold(q) == AskDiary.fold(s) }
            if let was = asked, was.intent == .places {
                if says(String(localized: "Cheaper")) { f = was; f.price = "cheap" }
                else if says(String(localized: "Somewhere new")) { f = was; f.isNew = true }
                else if says(String(localized: "Something else")) { f = was }
                else if AskGuess.isCompany(q), f.intent == .memory { f = was; f.party = AskGuess.party(q) }
            }
        }
        // "Dinner with Priya" is a visit when there's one that fits, and otherwise somewhere to go.
        if understood == nil, f.intent == .memory, AskGuess.isOuting(q), HistorySearch.find(q, in: store).isEmpty { f = AskGuess.places(q) }
        // "On my own" is read here: it's about them, so the answer starts from their own places.
        if AskSolo.asks(q) {
            if f.intent == .places { f.party = 1 }
            else if f.intent == .memory, !f.vibes.contains(where: AskSolo.isSolo) { f.vibes.append(AskSolo.tag) }
        }
        // "Zuma", after "Where shall I book?", and "make it 8" while a table is on screen.
        // Only a name, right after Chili asked where, is where: whatever the server made of the name on its own.
        let named = halfTable != nil && f.intent != .book && AskDiary.sameName(f.place, q) && q.split(separator: " ").count <= f.place.split(separator: " ").count + 1
        if Tables.isOn, understood == nil || named { f = heard(q, f) }
        let rest = halfTrip
        halfTrip = nil
        var said = q
        // The other half of a trip, or a word about the one they have.
        if let rest, TripAsk.read(q, today: TripDay(.now, .current)).hasPlace { f.intent = .trip; said = rest + " " + q }
        else if BuiltTrips.shared.next != nil, TripRules.isChange(q) { f.intent = .trip }
        let steps = Self.steps(f, store)
        stage = .looking(steps)
        var reply = await answer(f, said, guessed: understood == nil, store)
        // Searching your own diary by a place's name is free, as it always was.
        if reply.counts, f.intent == .memory, let v = reply.visit ?? reply.choices.first?.visit,
           (!f.place.isEmpty && f.dishes.isEmpty && f.people.isEmpty) || AskDiary.sameName(v.place.name, q) { reply.counts = false; reply.isSure = true }
        // Long enough to be read, never longer than it takes.
        let left = 0.9 * Double(steps.count) - Date.now.timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        guard me == run else { return }
        // A hello or a thank you in between changes nothing: "cheaper" after it still means the places before it.
        // Nor does one that couldn't be read: the dinner they were planning is still the dinner.
        if !reply.isTalk { last = named ? f : understood ?? (f.intent == .book || f.intent == .places ? f : last); if understood != nil || f.intent != .memory { asked = f } }
        stage = .answered(reply)
        turn += 1
    }

    /// Their yes or no, kept, and straight on with the question they had already typed.
    func consent(_ yes: Bool) async {
        AskConsent.shared.say(yes)
        guard case .consent = stage else { return }
        await ask(question, chosen)
    }

    /// "Try Salzburg": the same question, asked of the nearest city with votes. Nothing to understand again.
    func tryCity(_ city: String, _ country: String) async {
        guard var f = asked else { return }
        run += 1
        let me = run, store = Store.shared, started = Date.now
        let was = f.where
        f.where = city; f.nearMe = false
        // "Where to eat in Hallstatt" becomes "Where to eat in Salzburg".
        if let r = question.range(of: was, options: [.caseInsensitive, .diacriticInsensitive]), !was.isEmpty { question.replaceSubrange(r, with: city) } else { question = String(localized: "\(question), in \(city)") }
        begin(question)
        stage = .looking(Self.steps(f, store))
        let reply = await places(f, question, store, country: country)
        let left = 0.9 - Date.now.timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        guard me == run else { return }
        last = f; asked = f
        stage = .answered(reply); turn += 1
    }

    /// "Was it one of these?" It was this one.
    func choose(_ v: Visit) {
        guard case .answered(let was) = stage else { return }
        var r = one(v, mayDiffer: false)
        // Out of a list that was free, this is free as well.
        r.counts = !(was.isSure && !was.counts)
        stage = .answered(r); turn += 1
    }

    /// It was none of them.
    func neither() {
        stage = .answered(AskReply(pose: .holding(.ring), title: String(localized: "I couldn't find that visit."), lines: [String(localized: "It may not be logged. Add it now and I'll have it next time.")],
                                   action: (.addPlace, String(localized: "Log it now"))))
        turn += 1
    }

    static var canSend: Bool { API.token != nil && Session.shared.user != nil && Connectivity.shared.online }
    private struct Understand: Encodable { let question: String, today: String; let previous: AskFilters?; var booking = Tables.isOn; var talk = true; var said: [String]; var shown: [String] }
    /// Nil when the server can't say: offline, slow, or out of allowance. The phone then reads the words itself.
    /// Without their yes to Claude it always is nil: this is the only place a question leaves the phone to be understood.
    private static func understand(_ q: String, _ previous: AskFilters?, said: [String], shown: [String]) async -> AskFilters? {
        guard AskConsent.shared.isYes, canSend else { return nil }
        struct Out: Decodable { let filters: AskFilters? }
        let out: Out? = try? await API.call("POST", "/ask/understand", body: Understand(question: q, today: Visit.dayKey(.now), previous: previous, said: said, shown: shown), timeout: 6)
        return out?.filters
    }

    /// What it's really doing, with the real numbers.
    private static func steps(_ f: AskFilters, _ s: Store) -> [String] {
        let places = Set(s.visits.map(\.place.id)).count
        switch f.intent {
        case .memory, .count, .order: return places == 0 ? [String(localized: "Nothing logged yet")] : [String(localized: "Looking through \(places) places")]
        case .opinion, .friends: return s.friends.isEmpty ? [String(localized: "No friends on Chili yet")] : [String(localized: "Checking your \(s.friends.count) friends' spots")]
        case .places: return [f.where.isEmpty ? String(localized: "What you love, near you") : String(localized: "Looking for recommended places in \(f.where)")]
        case .trip: return [String(localized: "Reading your dates")]
        case .book: return f.booking == "show" || f.booking == "cancel" ? [String(localized: "Looking at your tables")] : [String(localized: "Finding how they take bookings")]
        case .safety, .vague, .offtopic, .chat: return [String(localized: "Reading that")]
        }
    }

    // MARK: The answers

    private func answer(_ f: AskFilters, _ q: String, guessed: Bool, _ s: Store) async -> AskReply {
        switch f.intent {
        case .safety:
            return AskReply(pose: .declining(.drop), title: String(localized: "Please ask them, not me."),
                            lines: [String(localized: "I can't promise a kitchen is safe for you. Call before you go, and tell them again when you sit down.")])
        case .chat:
            return AskReply(pose: .resting, title: f.say?.nonEmpty ?? (AskGuess.isThanks(q) ? String(localized: "Any time. Ask me whenever you're hungry.") : String(localized: "Hello. What do you feel like?")),
                            more: turns.count > 1 ? [] : Self.starters(s), isTalk: true)
        case .offtopic where f.say?.nonEmpty != nil:
            return AskReply(pose: .declining(.drop), title: f.say ?? "", more: Self.starters(s), isTalk: true)
        case .vague where f.say?.nonEmpty != nil:
            return AskReply(pose: .declining(.question), title: f.say ?? "", more: Self.starters(s), isTalk: true)
        case .offtopic:
            return AskReply(pose: .declining(.drop), title: String(localized: "I can't help with that."),
                            lines: [String(localized: "I know food, drinks and everywhere you've been. Ask me about those.")], more: Self.starters(s))
        case .vague:
            return AskReply(pose: .declining(.question), title: String(localized: "Say a little more?"),
                            lines: [String(localized: "A dish, a place, a person or a month is enough for me to go on.")], more: Self.starters(s))
        case .trip:
            let t = TripAsk.read(q, today: TripDay(.now, .current))
            let place = f.where.ifEmpty(t.city?.name ?? t.country.map(TripWords.country) ?? "")
            if place.isEmpty, TripRules.isChange(q), let mine = BuiltTrips.shared.next {
                return AskReply(pose: .holding(.suitcase), title: String(localized: "Back to \(mine.title)."), lines: [String(localized: "I'll plan it again around what you just said.")], action: (.plan(q), String(localized: "Plan the trip")))
            }
            guard !place.isEmpty else {
                halfTrip = q
                return AskReply(pose: .holding(.suitcase), title: String(localized: "Where to?"), lines: [String(localized: "Say the city or the country, and when you're going.")])
            }
            return AskReply(pose: .holding(.suitcase), title: String(localized: "A trip to \(place)"),
                            lines: [String(localized: "I'll plan where to eat and drink each day, only in places somebody recommends.")], action: (.plan(q), String(localized: "Plan the trip")))
        case .places: return await places(f, q, s, guessed: guessed)
        case .friends: return await friends(f, s)
        case .book: return await book(f, q, guessed: guessed, s)
        case .opinion: return opinion(f, s)
        case .memory, .count, .order: return own(f, q, guessed: guessed, s)
        }
    }

    // MARK: Your own visits

    private func own(_ f: AskFilters, _ q: String, guessed: Bool, _ s: Store) -> AskReply {
        let byId = Dictionary(s.visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let diary = AskDiary(visits: s.visits.map { AskVisit($0, friends: s.friends) }, chosen: chosen.map { .init(id: $0.id, name: $0.name) })
        // Without the server, the search you already have matches the words; it's good at it.
        if guessed, f.intent == .memory, !s.visits.isEmpty {
            var seen = Set<String>()
            let hits = HistorySearch.find(q, in: s).map(\.visit)
                .filter { v in chosen.isEmpty || { let there = AskVisit(v, friends: s.friends).peopleIds; return chosen.allSatisfy { there.contains($0.id) } }() }
                .filter { seen.insert($0.place.id).inserted }
            if hits.isEmpty, !AskGuess.remembers(q) { return unread() }
            return hits.isEmpty ? missing(f, diary) : hits.count == 1 ? one(hits[0], mayDiffer: false) : several(hits, total: hits.count, sure: true)
        }
        // A count can't be guessed from loose words.
        if guessed, f.intent == .count {
            return AskReply(pose: .declining(.question), title: String(localized: "I can't count that right now."), lines: [AskConsent.shared.said == false ? String(localized: "Claude has to read your question for that. You can let it in Profile, under Privacy.") : Connectivity.shared.online ? String(localized: "Ask me again in a moment.") : String(localized: "Ask me again when you have a signal.")])
        }
        switch diary.answer(f, question: q) {
        case .nothingLogged:
            return AskReply(pose: .holding(.ring), title: String(localized: "Nothing to remember yet."),
                            lines: [String(localized: "Log the places you go to and I can find them for you later. I can still suggest where to go.")],
                            action: (.addPlace, String(localized: "Add a place you love")), more: [String(localized: "Where should I eat now?")])
        case .one(let v, let differ):
            return byId[v.id].map { one($0, mayDiffer: differ) } ?? missing(f, diary)
        case .several(let l, let total): return several(l.compactMap { byId[$0.id] }, total: total, sure: true)
        case .likely(let l):
            var r = several(l.compactMap { byId[$0.id] }, total: l.count, sure: false)
            if let d = f.dishes.first { r.lines = [String(localized: "No visit mentions \(d), but these come closest.")] }
            return r
        case .missing: return missing(f, diary)
        case .neverBeen:
            return AskReply(pose: .holding(.ring), title: String(localized: "You haven't logged \(f.place)."), lines: [String(localized: "Once you've been, I'll remember what was good.")])
        case .order(let v, let best, let skip):
            guard let first = best.first else {
                return AskReply(pose: .holding(.fork), title: v.dishes.isEmpty ? String(localized: "You didn't write down what you had.") : String(localized: "Try something new."),
                                lines: [skip.first.map { String(localized: "You weren't sold on the \($0).") }].compactMap { $0 }, counts: skip.first != nil)
            }
            let again = String(localized: "Order the \(first) again")
            var lines = [best.count > 1 ? String(localized: "You loved the \(best[1]) too.") : String(localized: "It's the one you loved.")]
            if let k = skip.first { lines.append(String(localized: "You weren't sold on the \(k).")) }
            return AskReply(pose: .holding(AskWords.form(first) ?? .fork), title: again, lines: lines, counts: true)
        case .count(let c):
            // Early in January "this year" is empty, and last year is what they'd like to see.
            if c.number == 0, let was = f.lastYear(today: .now), case .count(let l) = diary.answer(was, question: q), l.number > 0 {
                var r = counted(l, was)
                r.lines.insert(String(localized: "Last year it was \(r.title)."), at: 0)
                r.title = String(localized: "None yet this year."); r.more = []
                return r
            }
            return counted(c, f)
        }
    }

    private static let card = AskPose.photo(width: 320, height: 290, above: -38)

    private func one(_ v: Visit, mayDiffer: Bool) -> AskReply {
        let came = Store.shared.companyNames(v), who = came.isEmpty ? "" : came.formatted(.list(type: .and))
        let when = who.isEmpty ? String(localized: "\(v.date), in \(locCity(v.place.cityKey)).") : String(localized: "\(v.date), in \(locCity(v.place.cityKey)) with \(who).")
        var lines = [when + " " + v.rating.word + "."]
        if !v.note.isEmpty { lines.append("\u{201C}\(v.note)\u{201D}") }
        if mayDiffer { lines.append(String(localized: "The photo is from that visit, so it may show another dish.")) }
        return AskReply(pose: Self.card, title: v.place.name, lines: lines, visit: v, action: (.openVisit(v.id), String(localized: "Open the visit")), counts: true)
    }

    private func several(_ l: [Visit], total: Int, sure: Bool) -> AskReply {
        let three = Array(l.prefix(3))
        if three.count == 1, sure { return one(three[0], mayDiffer: false) }
        // More than a glance can choose from: all of them, each opening its visit.
        if sure, l.count > 3 {
            let kinds = Set(l.map(\.place.experience))
            return AskReply(pose: .holding(kinds.count == 1 ? AskForm(l[0].place.experience) : .pin), title: Self.places(total, kinds.count == 1 ? l[0].place.experience : nil),
                            rows: l.map { .init(id: $0.id, title: $0.place.name, line: "\($0.date). \($0.rating.word).", place: $0.place, visitId: $0.id) }, counts: true)
        }
        return AskReply(pose: Self.card, title: sure ? String(localized: "Which one?") : three.count == 1 ? String(localized: "Was it this one?") : String(localized: "Was it one of these?"),
                        visit: three.first,
                        choices: three.map { .init(id: $0.id, label: "\($0.date), \($0.place.name)", visit: $0) }, counts: sure, isSure: sure)
    }

    private func missing(_ f: AskFilters, _ d: AskDiary) -> AskReply {
        let what = f.dishes.first ?? f.place.ifEmpty(f.people.first ?? "")
        let title = what.isEmpty ? String(localized: "I can't find that one.") : String(localized: "No \(what) in your \(d.places) places.")
        if d.places < 10 {
            return AskReply(pose: .holding(.ring), title: title, lines: [String(localized: "You've logged \(d.places) places. My suggestions get better at around ten.")],
                            action: (.addPlace, String(localized: "Add a few you remember")))
        }
        return AskReply(pose: .holding(.ring), title: title, lines: [String(localized: "It may not be logged. Add it now and I'll have it next time.")],
                        action: (.addPlace, String(localized: "Log it now")))
    }

    private func counted(_ c: AskCount, _ f: AskFilters) -> AskReply {
        if f.measure == .money {
            guard let first = c.money.first else {
                return AskReply(pose: .holding(.ring), title: String(localized: "You haven't written down any prices."), lines: [String(localized: "Add what a visit cost and I'll keep the total.")])
            }
            var lines = c.money.count > 1 ? [String(localized: "And \(c.money.dropFirst().map { Money.format($0.symbol, $0.amount) }.formatted(.list(type: .and))).")] : []
            // Never pass a part off as the whole.
            if c.priced < c.visits { lines.append(String(localized: "From the \(c.priced) of \(c.visits) visits where you wrote the price.")) }
            return AskReply(pose: .holding(.fork), title: Money.format(first.symbol, first.amount), lines: lines, rows: listed(c, f), counts: true)
        }
        let form: AskForm = f.dishes.first.flatMap(AskWords.form) ?? (f.kind == "cafe" ? .cup : f.kind == "bar" ? .coupe : f.measure == .visits || f.measure == .none ? .fork : .pin)
        if c.number == 0 { return AskReply(pose: .holding(.ring), title: String(localized: "None yet."), lines: unsaid(c)) }
        let kind: Experience? = f.kind == "cafe" ? .coffee : f.kind == "bar" ? .bar : f.kind == "restaurant" ? .restaurant : nil
        var lines: [String] = [], title: String
        if let d = f.dishes.first {
            title = "\(c.number) × \(d)"
            if c.places > 1 { lines.append(String(localized: "At \(c.places) different places.")) }
        } else {
            switch f.measure {
            case .cities: title = String(localized: "\(c.number) cities")
            case .countries: title = String(localized: "\(c.number) countries")
            case .places: title = Self.places(c.places, kind)
            // "How many cafés" is how many cafés. The visits come with it, so neither number is left to wonder about.
            case .visits where kind != nil && f.place.isEmpty, .none where kind != nil && f.place.isEmpty: title = Self.places(c.places, kind)
            default:
                title = String(localized: "\(c.number) visits")
                if c.places > 1 { lines.append(String(localized: "At \(c.places) different places.")) }
            }
            if title != String(localized: "\(c.number) visits"), c.visits > c.places || f.measure == .cities || f.measure == .countries { lines.append(String(localized: "\(c.visits) visits in all.")) }
        }
        return AskReply(pose: .holding(form), title: title, lines: lines + unsaid(c), rows: listed(c, f), more: AskConsent.shared.isYes && c.list.count > 1 && f.measure != .cities && f.measure != .countries ? [String(localized: "Which did I love most?")] : [], counts: true)
    }
    private static func places(_ n: Int, _ kind: Experience?) -> String {
        switch kind {
        case .coffee: String(localized: "\(n) cafés")
        case .bar: String(localized: "\(n) bars")
        case .restaurant: String(localized: "\(n) restaurants")
        case nil: String(localized: "\(n) places")
        }
    }
    /// Every place behind the number: how often, and when last. Or the cities and the countries.
    private func listed(_ c: AskCount, _ f: AskFilters) -> [AskReply.Row] {
        // One place answers "how often do I go to Nylon", and it's in the question.
        guard c.list.count > 1 else { return [] }
        let byId = Dictionary(Store.shared.visits.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return c.list.compactMap { l in
            guard let v = byId[l.visit.id] else { return nil }
            let times = String(localized: "\(l.count) visits")
            switch f.measure {
            case .cities: return .init(id: v.place.cityKey, title: locCity(v.place.cityKey), line: times)
            case .countries: return .init(id: v.place.country, title: TripWords.country(v.place.country), line: times)
            default: break
            }
            let line = l.paid.map { String(localized: "\(Money.format($0.symbol, $0.amount)) in all") }
                ?? (f.dishes.isEmpty ? l.count > 1 ? String(localized: "\(times), last on \(v.date)") : v.date : l.count > 1 ? "\(l.count) ×, \(v.date)" : v.date)
            return .init(id: v.place.id, title: v.place.name, line: line, place: v.place, visitId: v.id)
        }
    }
    private func unsaid(_ c: AskCount) -> [String] { c.unsaid > 0 ? [String(localized: "\(c.unsaid) more visits don't say what you had.")] : [] }

    // MARK: Friends

    /// Whose word counts for a city: how many places each friend loves there.
    private func friends(_ f: AskFilters, _ s: Store) async -> AskReply {
        guard !s.friends.isEmpty else { return AskReply(pose: .holding(.ring), title: String(localized: "No friends on Chili yet."), lines: [String(localized: "Add a few and I'll tell you who knows what.")],
                                                          more: [f.where.isEmpty ? String(localized: "Where should I eat now?") : String(localized: "Where should I eat in \(f.where)?")]) }
        guard !f.where.isEmpty else { return AskReply(pose: .declining(.question), title: String(localized: "In which city?"), lines: [String(localized: "Name one and I'll tell you who knows it best.")]) }
        guard Connectivity.shared.online else { return offline() }
        guard let t: Social.Trip = try? await API.call("GET", "/friends/city", query: ["city": f.where]) else { return trouble() }
        let words = f.dishes + f.alsoCalled + f.cuisines
        func fits(_ p: PlaceDTO) -> Bool { words.isEmpty || words.contains { AskDiary.has(p.place.name, $0) || AskDiary.has(p.place.cuisine, $0) } }
        var n: [String: (Friend, Int)] = [:]
        for p in t.places where fits(p.place) { for who in p.friends { n[who.id] = (who.friend, (n[who.id]?.1 ?? 0) + 1) } }
        let top = n.values.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }.prefix(4)
        guard let best = top.first else {
            // Never says a friend keeps their visits private: only that there's nothing to show.
            return AskReply(pose: .holding(.ring), title: String(localized: "Nobody yet."), lines: [String(localized: "I don't have a friend's favourite there. I can go by the big lists and people who eat like you.")],
                            more: [f.dishes.first.map { String(localized: "Best \($0) in \(f.where)") } ?? String(localized: "Where should I eat in \(f.where)?")])
        }
        let most = Float(max(best.1, 1))
        return AskReply(pose: .people(top.map { Float($0.1) / most }), title: String(localized: "Ask \(FirstName.of(best.0.name))."),
                        lines: [String(localized: "\(best.1) places they'd go back to in \(f.where).")], faces: top.map { .init(friend: $0.0, count: $0.1) },
                        more: [String(localized: "Where should I eat in \(f.where)?")], counts: true)
    }

    /// "What did Priya think of Odette?" is about Priya.
    private func isMeant(_ who: Friend, _ f: AskFilters) -> Bool {
        chosen.isEmpty ? f.people.isEmpty || f.people.contains { AskDiary.has(who.name, $0) } : chosen.contains { $0.id == who.id }
    }

    /// What friends made of a place, both sides when they disagree.
    private func opinion(_ f: AskFilters, _ s: Store) -> AskReply {
        var latest: [String: FriendVisit] = [:]
        for v in s.friendVisits where !f.place.isEmpty && AskDiary.sameName(v.place.name, f.place) && isMeant(v.friend, f) {
            if v.visitDate > latest[v.friend.id]?.visitDate ?? .distantPast { latest[v.friend.id] = v }
        }
        let mine = s.visits.filter { !f.place.isEmpty && AskDiary.sameName($0.place.name, f.place) }.max { $0.visitDate < $1.visitDate }
        let yes = latest.values.filter { $0.rating.rawValue >= 4 }.sorted { $0.visitDate > $1.visitDate }, no = latest.values.filter { $0.rating.rawValue <= 2 }.sorted { $0.visitDate > $1.visitDate }
        func says(_ v: FriendVisit) -> String { v.note.isEmpty ? "\(v.friend.name): \(v.rating.word)." : "\(v.friend.name): \u{201C}\(v.note)\u{201D}" }
        let own = mine.map { [String(localized: "You said \($0.rating.word) on \($0.date).")] } ?? []
        if let a = yes.first, let b = no.first {
            let most = Float(max(yes.count, no.count))
            return AskReply(pose: .split(Float(yes.count) / most, Float(no.count) / most), title: String(localized: "They don't agree."), lines: [says(a), says(b)] + own, counts: true)
        }
        if let v = yes.first ?? no.first ?? latest.values.max(by: { $0.visitDate < $1.visitDate }) {
            let title = yes.isEmpty ? no.isEmpty ? String(localized: "It's fine.") : String(localized: "I'd skip it.") : String(localized: "Yes, I'd go.")
            return AskReply(pose: .holding(yes.isEmpty ? .ring : AskForm(v.place.experience)), title: title, lines: [says(v)] + own, counts: true)
        }
        if let m = mine { return one(m, mayDiffer: false) }
        return AskReply(pose: .holding(.ring), title: String(localized: "I don't know that yet."), lines: [s.friends.isEmpty ? String(localized: "You haven't logged it, so I can't say. Ask me again once you've been.") : String(localized: "None of your friends' visits here mention it.")])
    }

    // MARK: Somewhere to go

    private struct PlacesBody: Encodable { let filters: AskFilters, city: String; var country: String?; var lat: Double?, lng: Double?; var not: [String] = [], said: [String] = [], today = "" }
    private struct PlacesOut: Decodable { let spots: [AskSpot]; let total: Int; let unproven: [String]; let nearby: Near?; var say: String? }
    /// The closest city that has an answer, only when this one has none.
    private struct Near: Decodable { let city: String; let country: String }

    func places(_ f: AskFilters, _ q: String, _ s: Store, country: String? = nil, guessed: Bool = false) async -> AskReply {
        // On their own: what they've logged can answer even when nothing else can.
        let solo = f.party == 1 || f.vibes.contains(where: AskSolo.isSolo)
        func theirs() -> AskReply? {
            guard solo, let m = Self.mine(f, q, nil, s) else { return nil }
            return AskReply(pose: .holding(AskForm(m.place.experience)), title: m.place.name, lines: [m.spot.vote.line], picks: [m], counts: true)
        }
        guard Connectivity.shared.online else { return theirs() ?? offline() }
        guard API.token != nil else { return theirs() ?? AskReply(pose: .declining(.drop), title: String(localized: "Sign in first."), lines: [String(localized: "Picks come from your friends and everyone on Chili.")], action: (.signIn, String(localized: "Sign in"))) }
        var f = f
        // A table for one isn't something a list can vouch for, so it isn't asked of them.
        let alone = solo
        if alone { f.vibes.removeAll(where: AskSolo.isSolo); f.party = 0 }
        var body: PlacesBody
        /// Home's city, looked in because the phone wouldn't say where it is.
        var homes: String?
        if f.where.isEmpty {
            // Nowhere named: where they are, once, when they've allowed it. Otherwise the city Home is showing.
            f.nearMe = true
            if let c = await Whereabouts.shared.current(), let at = Whereabouts.shared.here {
                body = PlacesBody(filters: f, city: c.name, country: c.country.isEmpty ? nil : c.country, lat: at.latitude, lng: at.longitude)
            } else if solo, let mine = theirs() {
                return mine
            } else if !s.city.id.isEmpty, s.city.id != Facts.nowhere {
                f.nearMe = false; f.where = s.city.name; homes = locCity(s.city.name)
                body = PlacesBody(filters: f, city: s.city.name, lat: s.city.lat, lng: s.city.lng)
            } else {
                return AskReply(pose: .declining(.question), title: String(localized: "Where are you?"), lines: [String(localized: "Name a city, or let Chili see where you are in Settings.")])
            }
        } else {
            f.nearMe = false
            // On a slow line Apple Maps can take minutes to say no. The server knows most cities by name, so it's asked anyway.
            let named = country.map { "\(f.where), \(TripWords.country($0))" } ?? f.where
            let m = await TripMaker.within(8) { await Self.town(named) }
            // A country has many cities, and one is never picked for them.
            if country == nil, let m, m.locality == nil, m.subLocality == nil, Place.cityStates[m.isoCountryCode ?? ""] == nil, m.administrativeArea == nil || m.areasOfInterest == nil && m.name == m.country {
                return AskReply(pose: .holding(.suitcase), title: String(localized: "Where in \(f.where)?"), lines: [String(localized: "Tell me the city and I'll look for recommended places there.")])
            }
            body = PlacesBody(filters: f, city: f.where, country: country ?? m?.isoCountryCode, lat: m?.location?.coordinate.latitude, lng: m?.location?.coordinate.longitude)
        }
        // None of the places already suggested, and what they said so far, so the three suit it.
        body.not = suggested; body.said = said(besidesLast: false); body.today = Visit.dayKey(.now)
        guard let out: PlacesOut = try? await API.call("POST", "/ask/places", body: body, timeout: 20) else { return theirs() ?? trouble() }
        let mine = alone ? Self.mine(f, q, body, s) : nil
        var picks = [mine].compactMap { $0 }, lost: [AskReply.Pick] = []
        // In order, and only until there are three: each one has to be a real place on the map.
        for spot in out.spots where picks.count < 3 && !spot.votes.isEmpty && f.suits(spot.kind) {
            // One Apple Maps doesn't have keeps its name and its city, and no pin. It's never swapped for another.
            let p = await Self.find(spot, body) ?? Place(id: "listed|\(spot.name)|\(body.city)", name: spot.name, experience: Experience(rawValue: spot.kind) ?? .restaurant, cuisine: "", area: "", lat: 0, lng: 0, city: body.city, country: body.country ?? "")
            guard !picks.contains(where: { $0.place.id == p.id || Outlet.same($0.place, p) }) else { continue }
            let one = AskReply.Pick(spot: spot, place: p)
            if one.onMaps { picks.append(one) } else { lost.append(one) }
        }
        // One that can't be opened only when there aren't three that can.
        picks += lost.prefix(max(0, 3 - picks.count))
        let there = f.where.ifEmpty(body.city)
        guard let best = picks.first else {
            if !body.not.isEmpty, !out.spots.contains(where: { f.suits($0.kind) }) {
                return AskReply(pose: .holding(.ring), title: String(localized: "Those were all I'd vouch for."), lines: [String(localized: "Anything else would be a guess. Try another dish, another area or another city.")],
                                action: out.nearby.map { (.tryCity($0.city, $0.country), String(localized: "Try \($0.city)")) },
                                more: (f.price == "any" ? [] : [Self.anyPrice]) + (shown.isEmpty ? [] : [Self.those]))
            }
            return AskReply(pose: .holding(.ring), title: String(localized: "No recommended places in \(there)."),
                            lines: [f.dishes.first.map { String(localized: "Nobody I'd trust has vouched for \($0) there, so I won't guess.") } ?? String(localized: "Nobody I'd trust has been yet, so I won't guess.")],
                            action: out.nearby.map { (.tryCity($0.city, $0.country), String(localized: "Try \($0.city)")) },
                            more: f.dishes.isEmpty ? [] : [String(localized: "Where should I eat in \(there)?")])
        }
        let say = out.say?.nonEmpty
        var lines = [best.spot.vote.line]
        // Read without Claude, a town it doesn't know could have been in the words: say where these are.
        if let homes { lines.append(String(localized: "I can't see where you are, so I looked in \(homes), the city on Home.")) }
        if guessed, f.nearMe, !there.isEmpty { lines.append(String(localized: "These are around you, in \(there).")) }
        if mine != nil, picks.count == 1 { lines.append(String(localized: "Nobody else I'd trust has vouched for one near here yet.")) }
        else if picks.count < 3, say == nil { lines.append(picks.count == 1 ? String(localized: "Just the one. The rest had no real votes, so I left them out.") : String(localized: "Just two. The rest had no real votes, so I left them out.")) }
        if !out.unproven.isEmpty { lines.append(String(localized: "I can't vouch for \(out.unproven.prefix(3).formatted(.list(type: .and))). Check with them first.")) }
        if f.price != "any", !best.spot.priceKnown { lines.append(String(localized: "I don't know what it costs.")) }
        return AskReply(pose: .holding(f.dishes.first.flatMap(AskWords.form) ?? AskForm(best.place.experience)), title: best.place.name, lines: lines, before: say ?? (mine == nil ? Self.whose(out.spots, picks, there, body, s, friendsSaid: turns.contains { $0.reply?.picks.contains { $0.spot.votes.contains { $0.kind == "friend" } } == true }) : Self.rest(picks)), picks: picks,
                        more: [String(localized: "Something else")] + (f.price == "cheap" ? [] : [String(localized: "Cheaper")]) + (f.isNew ? [] : [String(localized: "Somewhere new")]) + (Tables.isOn && picks.contains(where: \.onMaps) ? [String(localized: "Book a table")] : []) + (s.friends.isEmpty || f.where.isEmpty ? [] : [String(localized: "Who knows \(f.where) best?")]), counts: true, cautious: !out.unproven.isEmpty)
    }

    /// On their own: a place of theirs leads, one they've gone to alone when there is one.
    private static func mine(_ f: AskFilters, _ q: String, _ b: PlacesBody?, _ s: Store) -> AskReply.Pick? {
        // With no place known, the city Home is showing.
        let home = b == nil && f.where.isEmpty && !s.city.id.isEmpty ? s.city.center : nil
        let at = (b?.lat ?? home?.latitude).flatMap { a in (b?.lng ?? home?.longitude).map { CLLocation(latitude: a, longitude: $0) } }
        // Near them, or in the city they named: by the map when it's known, so the city's name in another language still counts.
        var g = f
        if at != nil { g.where = "" } else if g.where.isEmpty { return nil }
        let near = s.visits.filter { v in
            guard let at else { return true }
            return at.distance(from: CLLocation(latitude: v.place.lat, longitude: v.place.lng)) < (f.where.isEmpty ? 15_000 : 40_000)
        }.filter { !ClosedPlaces.shared.isClosed($0.place) && (s.verdict($0.place)?.rawValue ?? 0) >= Rating.goBack.rawValue }
        guard let m = AskSolo.mine(AskDiary(visits: near.map { AskVisit($0, friends: s.friends) }), g, question: q), let v = near.first(where: { $0.id == m.visit.id }) else { return nil }
        let line = switch (m.times, m.allLoved) {
        case (0, _): String(localized: "One you already love.")
        case (1, true): String(localized: "You've been on your own, and loved it.")
        case (2, true): String(localized: "You've been on your own twice, and loved it both times.")
        case (_, true): String(localized: "You've been on your own \(m.times) times, and loved it every time.")
        default: String(localized: "You've been on your own, and you'd go back.")
        }
        return .init(spot: AskSpot(name: v.place.name, kind: v.place.experience.rawValue, votes: [.init(kind: "own", line: line)], been: true, priceKnown: true), place: v.place)
    }
    /// Said above picks that start with one of theirs.
    private static func rest(_ picks: [AskReply.Pick]) -> String? {
        let kinds = Set(picks.dropFirst().compactMap { $0.spot.votes.first?.kind })
        let who = [("friend", String(localized: "your friends")), ("chili", String(localized: "people on Chili")), ("guide", String(localized: "the big lists")), ("crowd", String(localized: "people on Google"))].filter { kinds.contains($0.0) }.map(\.1)
        return who.isEmpty ? nil : String(localized: "The first is yours. The rest come from \(who.formatted(.list(type: .and))).")
    }

    /// Where a city is. Apple's address lookup doesn't know small towns or neighbourhoods (Hallstatt, Shoreditch); its map does.
    static func town(_ name: String) async -> CLPlacemark? {
        if let m = try? await CLGeocoder().geocodeAddressString(name).first { return m }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = name; r.resultTypes = .address
        guard let m = try? await MKLocalSearch(request: r).start().mapItems.first?.placemark else { return nil }
        // Only that town: the map answers a name it doesn't know with something else.
        let asked = name.split(separator: ",").first.map(String.init) ?? name
        return [m.name, m.locality, m.subLocality].compactMap(\.self).contains { HistoryImport.similarity(asked, $0) >= 0.6 } ? m : nil
    }

    /// Somewhere new to them, friends who have or haven't, or no friends at all: said plainly. "Logged", never "been",
    /// because that's all Chili knows, and nothing here can give away a friend who keeps visits private.
    private static func whose(_ spots: [AskSpot], _ picks: [AskReply.Pick], _ city: String, _ b: PlacesBody, _ s: Store, friendsSaid: Bool) -> String? {
        if spots.contains(where: { $0.votes.contains { $0.kind == "friend" } }) {
            guard let lat = b.lat, let lng = b.lng else { return nil }
            let at = CLLocation(latitude: lat, longitude: lng)
            let known = s.visits.contains { CLLocation(latitude: $0.place.lat, longitude: $0.place.lng).distance(from: at) < 40_000 }
            return known ? nil : String(localized: "You haven't logged \(city) yet, but your friends have.")
        }
        let kinds = Set(picks.flatMap { $0.spot.votes.map(\.kind) })
        let who = [("chili", String(localized: "people on Chili")), ("guide", String(localized: "the big lists")), ("crowd", String(localized: "people on Google"))].filter { kinds.contains($0.0) }.map(\.1)
        guard !who.isEmpty else { return nil }
        let from = who.formatted(.list(type: .and))
        // A friend's favourite was among the ones already suggested: saying nobody has one wouldn't be true.
        return s.friends.isEmpty || friendsSaid ? String(localized: "These come from \(from).") : String(localized: "No friend has a favourite in \(city) yet. These come from \(from).")
    }

    private static func find(_ s: AskSpot, _ b: PlacesBody) async -> Place? {
        if let d = s.place, d.place.lat != 0 { return d.place }
        // Looked for around the city, as trips do: "Nicole, Istanbul" finds a Nicol House in another country.
        var found: Place?
        let lat = s.hint?.lat ?? b.lat, lng = s.hint?.lng ?? b.lng
        if let lat, let lng {
            found = await TripMaker.lookup(s.name, b.city, CLLocationCoordinate2D(latitude: lat, longitude: lng), s.hint.flatMap { h in h.lat.flatMap { a in h.lng.map { CLLocationCoordinate2D(latitude: a, longitude: $0) } } })
        }
        if found == nil {
            let name = s.name, city = b.city, kind = s.kind
            found = await TripMaker.within(8) { await GuideProgress.find(.init(name, city, nil, kind)) }
        }
        // The same name in another city is another place.
        if let p = found, let lat, let lng,
           CLLocation(latitude: lat, longitude: lng).distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) > (s.hint?.lat == nil ? 40_000 : 1_000) { return nil }
        guard var p = found else { return nil }
        if let e = Experience(rawValue: s.kind) { p = p.filed(as: e) }
        return p
    }

    static var again: String { String(localized: "Try again") }
    /// Only the words were matched, and nothing logged has them. That's all it knows, so that's all it says.
    private func unread() -> AskReply {
        if !Connectivity.shared.online {
            return AskReply(pose: .declining(.drop), title: String(localized: "You're offline."), lines: [String(localized: "I looked for those words in your visits and found nothing. Ask me again when you have a signal.")], more: [Self.again])
        }
        return AskReply(pose: .declining(.question), title: String(localized: "I couldn't read that one."), lines: [String(localized: "Tell me a dish, a place or a person you remember, or ask me where to eat.")], more: AskConsent.shared.isYes ? [Self.again] : [String(localized: "Where should I eat now?")])
    }
    func offline() -> AskReply {
        AskReply(pose: .declining(.drop), title: String(localized: "You're offline."), lines: [String(localized: "Picks need a signal. Everything you've logged is on your phone, so ask me about that.")], more: [Self.again])
    }
    func trouble() -> AskReply {
        AskReply(pose: .declining(.drop), title: String(localized: "That didn't come through."), lines: [String(localized: "Ask me again in a moment. This one didn't count.")], more: [Self.again])
    }

    /// Questions to start with, made from what's really logged so tapping one always finds something.
    static func starters(_ s: Store) -> [String] {
        var out: [String] = []
        if let d = s.visits.sorted(by: { $0.visitDate > $1.visitDate }).lazy.flatMap(\.orderItems).first(where: { $0.name.count > 3 && $0.name.count < 22 }) { out.append(String(localized: "Where did I have \(d.name.lowercased())?")) }
        out.append(String(localized: "Where should I eat now?"))
        if s.friends.isEmpty { out.append(String(localized: "Somewhere good on my own tonight")) }
        out.append(String(localized: "Make me a food trip"))
        if s.visits.filter({ $0.place.experience == .coffee }).count > 2 { out.append(String(localized: "How many cafés this year?")) }
        return out
    }
}

extension AskForm {
    init(_ e: Experience) { self = switch e { case .coffee: .cup; case .bar: .coupe; case .restaurant: .fork } }
}
extension AskVisit {
    @MainActor init(_ v: Visit, friends: [Friend]) {
        let names = friends.filter { v.withIds.contains($0.id) }.map(\.name)
        // A name typed by hand is a friend's only when it can be nobody else's.
        let typed = v.with.compactMap { w -> String? in
            let fits = friends.filter { AskDiary.fold($0.name) == AskDiary.fold(w) || AskDiary.fold(FirstName.of($0.name)) == AskDiary.fold(w) }
            return fits.count == 1 ? fits[0].id : nil
        }
        let ids = Set(v.withIds + typed)
        self.init(id: v.id, placeId: v.place.id, name: v.place.name, kind: v.place.experience == .coffee ? "cafe" : v.place.experience.rawValue,
                  cuisine: v.place.realCuisine ?? "", area: v.place.area, city: v.place.cityKey, country: v.place.country, day: v.day ?? Visit.dayKey(v.visitDate),
                  rating: v.rating.rawValue, dishes: v.orderItems.map { .init(name: $0.name, count: $0.qty, isStandout: $0.star) }, peopleIds: ids, note: v.note,
                  people: v.with + names, vibes: v.vibes + v.vibes.map(loc), moment: v.moment, hasPhoto: !v.photoFiles.isEmpty,
                  paid: v.answer("cost").flatMap(Money.parse).map { .init(symbol: Currency.apart($0.symbol, country: v.place.country), amount: $0.value) })
    }
}
#endif
