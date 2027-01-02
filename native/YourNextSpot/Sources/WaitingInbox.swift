import SwiftUI

// MARK: - Waiting on you: one inbox on Home
//
// Everything that wants an answer from you: people first, then this week, newest first. Each is a yes or a no: a cross or a tick.
// Calendar finds older than a week are one row, however many there are: they're answered one by one in WalkBackView.
// - a friend added you to a visit: were you there?
// - a calendar booking or a "How was it?" stay (one row when it's the same place on the same day): were you there?
// - a friend request.
// - a name you typed on a visit, when a new friend may be them: is it?
// - a friend who owed you says they've paid: did it arrive?
// Rating comes second. It opens under the row after a tick, takes one tap, and can wait. The place, the day and who came
// are already known, so they're stated and never asked.
// Two speeds, and no setting: tap a verdict and that's it, on to the next; or open the full card (photos, dishes, the bill)
// from the same row, before you rate or just after. Imported spots to rate and a trip aren't questions: they open.

/// The places you stayed long enough for "How was it?", kept in the app as well as the notification,
/// so Home can ask too. Taken back when you leave quickly, log the place, or say it wasn't a visit.
@MainActor
final class DwellLog: ObservableObject {
    static let shared = DwellLog()
    struct Stay: Codable, Hashable {
        let place: Place
        /// When the question is due: 45 minutes after you got there.
        let at: Date
    }
    @Published private(set) var stays: [Stay] = []
    private static let key = "dwell-stays.v1"
    /// A stay older than this has gone stale: the calendar or the evening check-in can ask instead.
    private static let keep: TimeInterval = 3 * 86400

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode([Stay].self, from: d) { stays = s }
    }

    func record(_ p: Place, at: Date) {
        stays.removeAll { $0.place.id == p.id || Date.now.timeIntervalSince($0.at) > Self.keep }
        stays.insert(Stay(place: p, at: at), at: 0)
        save()
    }

    func remove(_ placeID: String) {
        guard stays.contains(where: { $0.place.id == placeID }) else { return }
        stays.removeAll { $0.place.id == placeID }
        save()
    }

    /// The ones whose question has come up, and not too long ago.
    var due: [Stay] {
        let now = Date.now
        return stays.filter { $0.at <= now && now.timeIntervalSince($0.at) < Self.keep }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(stays) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    #if DEBUG
    /// Screenshots only: not saved, so a demo stay never turns up in a real session.
    func seedDemo(_ s: [Stay]) { stays = s }
    #endif
}

/// One thing waiting on you.
struct WaitingItem: Identifiable {
    enum Kind {
        /// A meal to rate. `bookings` are the calendar events behind it; `stayed` when a "How was it?" stay is too.
        case rate(place: Place, date: Date, bookings: [CalendarWatch.Booking], stayed: Bool)
        case invite(Outing)
        case friend(Friend)
        case who(WhoQuestion)
        /// They owed you and say they've paid: did it arrive? Never what somebody simply owes.
        case paid(TabPerson)
        case imports(Int)
        case trip(Social.Trip)
        /// Rated with no signal: only its name is missing.
        case unnamed(UnnamedLog)
        /// Calendar finds older than a week.
        case past([CalendarFind])
        /// Something was added to this visit and Chili was closed before it was saved (FormDraft).
        case unfinished(Visit)
        /// A new log left half done the same way.
        case half(HalfLog)
    }
    let id: String
    let kind: Kind
    let date: Date?

    /// What it's about, by name.
    var name: String {
        switch kind {
        case .rate(let p, _, _, _): p.name
        case .invite(let o): o.place.name
        case .friend(let f): FirstName.of(f.name)
        case .who(let q): q.who
        case .paid(let p): p.first
        case .imports(let n): String(localized: "\(n) imported spots to rate")
        case .trip(let t): t.city
        case .unnamed: String(localized: "Which place was it?")
        case .past(let f): WaitingRow.pastTitle(f)
        case .unfinished(let v): String(localized: "Finish your visit to \(v.place.name)")
        case .half(let h): String(localized: "Finish your visit to \(h.place.name)")
        }
    }

    /// Answered with a cross or a tick.
    var isQuestion: Bool {
        switch kind {
        case .rate, .invite, .friend, .who, .paid: true
        case .imports, .trip, .unnamed, .past, .unfinished, .half: false
        }
    }

    /// You said yes, and the rating is still to come.
    @MainActor var confirmed: Bool {
        switch kind {
        case .rate: WaitingAnswers.shared.confirmed.contains(id)
        case .invite(let o): o.accepted
        default: false
        }
    }
}

@MainActor
enum WaitingInbox {
    /// How long a calendar find is asked about on its own. After that it's part of your past.
    static let week: TimeInterval = 7 * 86400

    /// The id of the question about this booking, wherever it's asked.
    static func rateID(_ b: CalendarWatch.Booking) -> String { "rate|\(b.place.id)|\(Int(Calendar.current.startOfDay(for: b.when).timeIntervalSince1970))" }

    /// Every pending item in order: people, then this week's meals newest first, then your past, then the ones with no date.
    static func items() -> [WaitingItem] {
        let store = Store.shared, watch = CalendarWatch.shared, cal = Calendar.current
        let invites = OutingStore.shared.invites
        func key(_ id: String, _ d: Date) -> String { "\(id)|\(Int(cal.startOfDay(for: d).timeIntervalSince1970))" }
        // A shared visit at the same place and day is the same meal: answering the invite logs it.
        let invited = Set(invites.map { key($0.place.place.id, $0.visitDate) })

        struct Meal { let place: Place; var date: Date; var bookings: [CalendarWatch.Booking]; var stayed: Bool }
        var meals: [String: Meal] = [:]
        for b in watch.unlogged where b.date < .now && b.date > .now.addingTimeInterval(-Self.week) && !CalendarWatch.isLogged(b, in: store) {
            let k = key(b.place.id, b.when)
            guard !invited.contains(k) else { continue }
            if meals[k] != nil { meals[k]?.bookings.append(b) } else { meals[k] = Meal(place: b.place, date: b.when, bookings: [b], stayed: false) }
        }
        for s in DwellLog.shared.due {
            if store.visits.contains(where: { $0.place.id == s.place.id && abs($0.visitDate.timeIntervalSince(s.at)) < 36 * 3600 }) { continue }
            let k = key(s.place.id, s.at)
            guard !invited.contains(k) else { continue }
            if meals[k] != nil { meals[k]?.stayed = true } else { meals[k] = Meal(place: s.place, date: s.at, bookings: [], stayed: true) }
        }

        var dated: [(item: WaitingItem, rank: Int)] = meals.map { k, m in
            (WaitingItem(id: "rate|" + k, kind: .rate(place: m.place, date: m.date, bookings: m.bookings, stayed: m.stayed), date: m.date), 0)
        }
        dated += invites.map { (WaitingItem(id: "invite|" + $0.id, kind: .invite($0), date: $0.visitDate), 1) }
        dated.sort { a, b in
            let da = cal.startOfDay(for: a.item.date!), db = cal.startOfDay(for: b.item.date!)
            if da != db { return da > db }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.item.date! > b.item.date!
        }

        // The ones you said yes to on another day and never rated wait below the questions. Nothing moves while you're
        // looking: a row ticked since the app opened keeps its place, and one further down opens where it is.
        func putOff(_ i: WaitingItem) -> Bool { i.confirmed && !WaitingAnswers.shared.kept.contains(i.id) }
        let people = dated.filter { $0.rank == 1 }.map(\.item), all = dated.filter { $0.rank == 0 }.map(\.item)
        var out = people.filter { !putOff($0) }
        out += store.incoming.map { WaitingItem(id: "friend|" + $0.id, kind: .friend($0), date: nil) }
        out += OutingStore.shared.who.map { WaitingItem(id: "who|" + $0.id, kind: .who($0), date: nil) }
        #if !APPCLIP
        out += TabStore.shared.people.filter { $0.claimed && $0.owesYou }.map { WaitingItem(id: $0.claimID, kind: .paid($0), date: nil) }
            .filter { !WaitingAnswers.shared.settling.contains($0.id) }
        #endif
        out += all.filter { !putOff($0) }
        out += (people + all).filter(putOff)
        let older = CalendarFind.all(watch.unlogged.filter { $0.date <= .now.addingTimeInterval(-Self.week) })
        if let f = older.first { out.append(WaitingItem(id: "past", kind: .past(older), date: f.latest.when)) }
        let queued = RateQueue.shared.places.count
        if queued > 0 { out.append(WaitingItem(id: "imports", kind: .imports(queued), date: nil)) }
        if let t = Social.shared.trip { out.append(WaitingItem(id: "trip|" + t.city, kind: .trip(t), date: nil)) }
        // Only once it can be looked up.
        if Connectivity.shared.online { out.insert(contentsOf: UnnamedLogs.shared.waiting.map { WaitingItem(id: "unnamed|" + $0.id, kind: .unnamed($0), date: $0.date) }, at: 0) }
        // First: it's half done, and nothing else in Chili says so.
        let half = FormDrafts.unfinished
        if !half.isEmpty { out.insert(contentsOf: store.visits.filter { half.contains($0.id) }.map { WaitingItem(id: "unfinished|" + $0.id, kind: .unfinished($0), date: $0.visitDate) }, at: 0) }
        let new = FormDrafts.halfLogs
        if !new.isEmpty {
            // The booking or the stay it began from isn't asked about as well.
            out.removeAll { i in if case .rate(let p, let d, _, _) = i.kind { new.contains { $0.place.id == p.id && Calendar.current.isDate($0.date, inSameDayAs: d) } } else { false } }
            out.insert(contentsOf: new.map { WaitingItem(id: "half|" + $0.key, kind: .half($0), date: $0.date) }, at: 0)
        }
        // Just rated: still in its place for a few seconds.
        if let s = WaitingAnswers.shared.saved, !out.contains(where: { $0.id == s.item.id }) { out.insert(s.item, at: min(s.index, out.count)) }
        return out
    }

    /// "last night", "tonight", "yesterday", "on Sunday", "on 3 Dec": for the middle of a sentence.
    /// `moment`: the part of the day it was logged under, which goes before the clock. A late lunch at 17:30 was "Afternoon" on the
    /// visit and "tonight" here.
    static func when(_ d: Date, moment: String? = nil) -> String {
        let cal = Calendar.current
        let evening = moment.flatMap { $0.isEmpty ? nil : ["Dinner", "Evening", "Late night"].contains($0) } ?? (cal.component(.hour, from: d) >= 17)
        if cal.isDateInToday(d) { return evening ? String(localized: "tonight") : String(localized: "today") }
        if cal.isDateInYesterday(d) { return evening ? String(localized: "last night") : String(localized: "yesterday") }
        return String(localized: "on \(dayName(d))")
    }

    /// "Sunday" within the last week, "3 Dec" before that.
    private static func dayName(_ d: Date) -> String {
        Date.now.timeIntervalSince(d) < 6 * 86400 ? d.formatted(.dateTime.weekday(.wide)) : d.formatted(.dateTime.day().month(.abbreviated))
    }

    /// The same, to start a line: "Last night", "Sunday", "3 Dec".
    static func whenStart(_ d: Date, moment: String? = nil) -> String {
        let cal = Calendar.current
        let s = cal.isDateInToday(d) || cal.isDateInYesterday(d) ? when(d, moment: moment) : dayName(d)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    #if DEBUG
    /// Screenshots: -demo -pending N puts N things in the inbox, newest first: last night's dinner at the first
    /// hit-list spot (from the calendar and a stay, so one row), the demo shared visit, a stay two days ago,
    /// then calendar finds further back.
    static func seedDemo(_ n: Int, store: Store) async {
        guard AppConfig.demo, n > 0 else { return }
        await OutingStore.shared.load()
        // Never the same place twice: hit-list spots that a shared visit already covers are left out.
        let shared = Set(OutingStore.shared.invites.map { $0.place.name.lowercased() })
        let spots = store.wantToGo.filter { !shared.contains($0.name.lowercased()) }
        guard let first = spots.first else { return }
        let cal = Calendar.current
        func at(_ daysAgo: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        var bookings = [CalendarWatch.Booking(id: "demo-last-night", place: first, date: at(1, 20), title: "Dinner", calendar: "Personal (iCloud)")]
        var stays = [DwellLog.Stay(place: first, at: at(1, 20, 45))]
        if n < 2 { OutingStore.shared.invites = [] }
        var left = n - min(n, 2)
        var i = 1
        if left > 0, spots.count > i {
            stays.append(DwellLog.Stay(place: spots[i], at: at(2, 13, 45)))
            left -= 1; i += 1
        }
        var daysAgo = 3
        while left > 0, spots.count > i {
            bookings.append(CalendarWatch.Booking(id: "demo-pending-\(i)", place: spots[i], date: at(daysAgo, i % 2 == 0 ? 13 : 19, 30),
                                                  title: i % 2 == 0 ? "Lunch" : "Dinner", calendar: i % 2 == 0 ? "Work (Google)" : "Personal (iCloud)"))
            left -= 1; i += 1; daysAgo += 2
        }
        CalendarWatch.shared.seedDemo(bookings)
        DwellLog.shared.seedDemo(stays)
    }
    #endif
}

/// Where each question stands between the tick and the rating.
@MainActor
final class WaitingAnswers: ObservableObject {
    static let shared = WaitingAnswers()
    /// Just ticked: the verdicts are showing under the row.
    @Published private(set) var rating: Set<String> = []
    /// Ticked since the app opened: these keep their place in the list, rated or put off.
    @Published private(set) var kept: Set<String> = []
    /// Just crossed out: a few seconds to take it back before it's final.
    @Published private(set) var leaving: Set<String> = []
    /// Calendar meals and stays you said yes to and haven't rated. A friend's visit keeps this on the server.
    @Published private(set) var confirmed: [String]
    /// Rated a moment ago: the row stays where it was a little longer, with a way into the full card.
    @Published private(set) var saved: Saved?
    struct Saved { let item: WaitingItem; let index: Int; let rating: Rating; let visitID: String }
    /// "I got it" or "Not yet" about money somebody says they've paid, on its way to the server.
    @Published private(set) var settling: Set<String> = []
    /// It was "I got it": what the row says while Undo is there.
    @Published private(set) var got: Set<String> = []
    /// The answer didn't get through, so the question is back, and says why.
    @Published private(set) var missed: Set<String> = []
    private var savedTimer: Task<Void, Never>?
    private var timers: [String: Task<Void, Never>] = [:]
    private static let key = "waiting-confirmed.v1"
    private static let undoFor: Duration = .seconds(4)
    private static let holdFor: Duration = .seconds(6)

    private init() { confirmed = UserDefaults.standard.stringArray(forKey: Self.key) ?? [] }

    /// Going on to the next one: nothing waits on the row you've just finished.
    func openRating(_ item: WaitingItem) { clearSaved(); rating.insert(item.id) }
    func keep(_ id: String) { kept.insert(id) }
    func closeRating(_ item: WaitingItem) { rating.remove(item.id) }

    func confirm(_ item: WaitingItem) {
        confirm([item.id])
    }

    func confirm(_ ids: [String]) {
        confirmed += ids.filter { !confirmed.contains($0) }
        if confirmed.count > 200 { confirmed.removeFirst(confirmed.count - 200) }
        UserDefaults.standard.set(confirmed, forKey: Self.key)
    }

    func hold(_ s: Saved) {
        savedTimer?.cancel()
        saved = s
        savedTimer = Task { @MainActor in
            try? await Task.sleep(for: Self.holdFor)
            guard !Task.isCancelled else { return }
            withAnimation(Weight.settle) { saved = nil }
        }
    }

    func clearSaved() {
        savedTimer?.cancel()
        saved = nil
    }

    /// Crossed out: the row stays with Undo on it, then `final` runs.
    func cross(_ item: WaitingItem, final: @escaping @MainActor () -> Void) {
        clearSaved()
        leaving.insert(item.id)
        timers[item.id]?.cancel()
        timers[item.id] = Task { @MainActor in
            try? await Task.sleep(for: Self.undoFor)
            guard !Task.isCancelled else { return }
            withAnimation(Weight.settle) { final(); leaving.remove(item.id) }
            timers[item.id] = nil
        }
    }

    #if !APPCLIP
    func money(_ item: WaitingItem, _ p: TabPerson, arrived: Bool) {
        missed.remove(item.id)
        if arrived { got.insert(item.id) } else { got.remove(item.id) }
        cross(item) { [self] in
            settling.insert(item.id)
            Task { @MainActor in
                let ok = await TabStore.shared.answer(p, arrived: arrived)
                withAnimation(Weight.settle) {
                    settling.remove(item.id); got.remove(item.id)
                    if !ok { missed.insert(item.id) }
                }
            }
        }
    }
    #endif

    func undo(_ item: WaitingItem) {
        timers[item.id]?.cancel()
        timers[item.id] = nil
        leaving.remove(item.id)
    }

    /// Sign-out: these were the last person's answers, and nothing of theirs may still be on its way.
    func reset() {
        timers.values.forEach { $0.cancel() }
        clearSaved()
        timers = [:]; rating = []; kept = []; leaving = []; confirmed = []; settling = []; got = []; missed = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}

// MARK: - The list

/// Every item as a row straight on the page, a hairline between them.
struct WaitingList: View {
    let items: [WaitingItem]
    /// Home's rows open the spot's page from their photo; the full list is a sheet of its own, so there they don't.
    var opensSpots = true
    /// Runs something that opens another screen; the full list closes itself first.
    var present: (@escaping () -> Void) -> Void = { $0() }
    var onRate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 0) {
                    if i > 0 { Hairline() }
                    WaitingRow(item: item, opensSpots: opensSpots, spelled: true, present: present, onRate: onRate)
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.settle, value: items.map(\.id))
    }
}

/// One question: what it's about, then a cross and a tick. A tick on a visit opens the five verdicts under it.
struct WaitingRow: View {
    let item: WaitingItem
    var opensSpots = true
    /// The answers under the question, in words, each half the width.
    var spelled = false
    var present: (@escaping () -> Void) -> Void
    var onRate: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var answers = WaitingAnswers.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: Rating?
    /// Put off once already: the way out is now Skip, so nothing can wait here for ever.
    @State private var reopened = false

    /// What was there is gone before the next comes in: the two answers and the five verdicts showed through each other.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)),
                                                       removal: .opacity.animation(.linear(duration: 0.01)))

    private enum Stage { case ask, rate, rateLater, saved, leaving }
    private var stage: Stage {
        if answers.saved?.item.id == item.id { return .saved }
        if answers.leaving.contains(item.id) { return .leaving }
        if answers.rating.contains(item.id) { return .rate }
        return item.confirmed ? .rateLater : .ask
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                about
                trailing
            }
            // Room for a two-line question on every row, so they're all the same height.
            .frame(minHeight: spelled ? 56 : 66)
            if spelled, stage == .ask, item.isQuestion { answersInWords.padding(.top, 8).transition(Self.swap) }
            if stage == .rate { verdicts.transition(Self.swap) }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Weight.settle, value: stage)
    }

    // MARK: What it's about

    @ViewBuilder private var about: some View {
        switch item.kind {
        case .invite(let o):
            Button { present { AppRouter.shared.openOuting = OutingRef(id: o.id) } } label: { summary }
                .buttonStyle(HeavyPressStyle(shrink: false))
                .accessibilityHint("Opens the shared visit")
        case .rate(let p, _, _, _) where opensSpots:
            ZoomLink(value: Route.place(p)) { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        case .imports:
            Button { present(onRate) } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        case .trip:
            Button { present { Social.shared.showTrip = true } } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        case .unnamed(let u):
            Button { present { AppRouter.shared.quickLog = QuickLogStart(unnamed: u) } } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        case .past:
            Button { present { AppRouter.shared.openCalendar = true } } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false)).accessibilityIdentifier("waiting.past")
        case .unfinished(let v):
            Button { present { AppRouter.shared.fullCard = .editing(v) } } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        case .half(let h):
            Button { present { AppRouter.shared.fullCard = .logging(h.place, h.booked) } } label: { summary }.buttonStyle(HeavyPressStyle(shrink: false))
        default: summary
        }
    }

    private var summary: some View {
        HStack(spacing: 16) {
            thumb
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(4)
                Text(subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    // Two lines at most: a question is never cut off beside its buttons.
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                if let s = source { Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
            }
            .multilineTextAlignment(.leading)
            .contentTransition(.identity).transaction(value: stage) { $0.animation = nil }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Where Chili got the idea that you were there, while it's still a question.
    private var source: String? {
        if stage == .ask, case .paid = item.kind { return String(localized: "Once you say you got it, you're both settled.") }
        guard stage == .ask, case .rate(_, _, let bookings, let stayed) = item.kind else { return nil }
        // Which of your calendars doesn't help you answer. A table booked in Chili does.
        if let b = bookings.first { return b.id.hasPrefix("table-") ? b.source : String(localized: "From your calendar") }
        return (stayed ? String(localized: "From your location: you stayed a while") : nil)
    }

    static func pastDays(_ f: [CalendarFind]) -> [CalendarWatch.Booking] { f.flatMap(\.bookings).sorted { $0.date > $1.date } }
    static func pastTitle(_ f: [CalendarFind]) -> String { String(localized: "\(pastDays(f).count) past visits found in your calendar") }
    static func pastLine(_ f: [CalendarFind]) -> String {
        String(localized: "The oldest is from \((pastDays(f).last?.when ?? .now).formatted(.dateTime.month(.wide).year()))")
    }

    /// The name never changes as you answer, so the row holds still: only the line under it does.
    private var title: String {
        switch item.kind {
        case .rate(let p, _, _, _): p.name
        case .invite(let o): o.place.name
        case .friend(let f): f.name
        case .who(let q): String(localized: "Is \(q.who) “\(q.name)”?")
        case .paid(let p): String(localized: "\(p.first) says they've paid you")
        case .imports(let n): String(localized: "\(n) imported spots to rate")
        case .trip(let t): String(localized: "In \(t.city)?")
        case .unnamed: String(localized: "Which place was it?")
        case .past(let f): WaitingRow.pastTitle(f)
        case .unfinished(let v): String(localized: "Finish your visit to \(v.place.name)")
        case .half(let h): String(localized: "Finish your visit to \(h.place.name)")
        }
    }

    private var subtitle: String {
        if stage == .leaving {
            if case .friend = item.kind { return String(localized: "Request removed") }
            if case .who = item.kind { return String(localized: "Somebody else") }
            if case .paid = item.kind { return answers.got.contains(item.id) ? String(localized: "You got it") : String(localized: "Not yet") }
            return String(localized: "You weren't there")
        }
        if stage == .saved, let r = answers.saved?.rating { return String(localized: "\(r.word), saved") }
        switch item.kind {
        case .rate(_, let d, let bookings, _):
            if stage == .ask { return String(localized: "Were you there \(WaitingInbox.when(d))?") }
            return bookings.isEmpty ? WaitingInbox.whenStart(d) : String(localized: "\(WaitingInbox.whenStart(d)), from your calendar")
        case .invite(let o):
            if stage == .ask { return String(localized: "\(o.inviterName) added you") + ", " + WaitingInbox.when(o.visitDate, moment: o.moment) }
            // Who came is settled the moment you say yes, so it's stated and never asked.
            return o.names.isEmpty ? WaitingInbox.whenStart(o.visitDate, moment: o.moment) : String(localized: "With \(Outing.list(o.names))")
        case .friend(let f):
            return f.mutualFriends.flatMap { $0 > 0 ? String(localized: "\($0) friends in common") : nil } ?? String(localized: "Wants to be friends")
        case .who(let q): return String(localized: "The name you typed at \(q.place), \(WaitingInbox.when(q.visitDate))")
        case .paid(let p):
            if answers.missed.contains(item.id) { return String(localized: "That didn't go through. Try again.") }
            return p.totals.map(\.words).joined(separator: ", ")
        case .imports: return String(localized: "One tap each and they're on your map")
        case .trip(let t): return String(localized: "\(t.places.count) spots your friends love here")
        case .unnamed(let u): return String(localized: "\(u.rating.word), \(WaitingInbox.when(u.date))")
        case .past(let f): return Self.pastLine(f)
        case .unfinished, .half: return String(localized: "What you added isn't saved yet")
        }
    }

    @ViewBuilder private var thumb: some View {
        switch item.kind {
        case .rate(let p, _, _, _): photo(p)
        case .invite(let o):
            photo(o.place.place).overlay(alignment: .bottomTrailing) {
                if let f = o.invitedBy {
                    Avatar(friend: f, size: 27).padding(4).background(opensSpots ? Theme.card : Theme.ground, in: Circle()).offset(x: 8, y: 8)   // Home's are on a card
                }
            }
        case .friend(let f): Avatar(friend: f, size: 56)
        case .who(let q): Avatar(friend: q.person, size: 56)
        case .paid(let p): Avatar(friend: p.friend, size: 56)
        case .imports: RateQueue.shared.places.first.map { photo($0) }
        case .trip(let t): t.places.first.map { photo($0.place.place) }
        case .unnamed(let u): RatingMark(rating: u.rating, size: 56)
        case .past(let f): if let b = f.first?.latest { DayLeaf(day: b.when) }
        case .unfinished(let v): photo(v.place)
        case .half(let h): photo(h.place)
        }
    }

    private func photo(_ p: Place) -> some View {
        PlaceThumb(place: p, size: CGSize(width: 168, height: 168), corner: Corner.small)
            .frame(width: 56, height: 56).clipShape(Corner.shape(Corner.small))
    }

    // MARK: Yes or no

    @ViewBuilder private var trailing: some View {
        switch stage {
        case .leaving:
            Button("Undo") { withAnimation(Weight.settle) { answers.undo(item) } }.buttonStyle(.textLink).tapTarget()
        case .rateLater:
            Button("Rate") { reopened = true; answers.openRating(item) }.buttonStyle(.textLink).tapTarget()
        case .saved:
            TextLink(title: String(localized: "Add more")) { openSaved() }.tapTarget()
                .accessibilityLabel("Add photos, dishes and the bill")
        case .rate: EmptyView()
        case .ask:
            if item.isQuestion, spelled { EmptyView() } else if item.isQuestion {
                HStack(spacing: 8) {
                    YesNoButton(yes: false, label: noLabel, action: no)
                    YesNoButton(yes: true, label: yesLabel, action: yes)
                }
            } else {
                Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
            }
        }
    }

    private var answersInWords: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { noWords; yesWords }
            VStack(spacing: 12) { yesWords; noWords }
        }
    }
    private var noWords: some View {
        Button(action: no) { Text(noLabel).lineLimit(1) }.buttonStyle(QuietButtonStyle())
    }
    private var yesWords: some View {
        PrimaryButton(title: yesLabel, action: yes)
    }

    private var yesLabel: String {
        switch item.kind {
        case .friend: String(localized: "Say yes")
        case .who: String(localized: "Yes, that's them")
        case .paid: String(localized: "I got it")
        default: String(localized: "I was there")
        }
    }
    private var noLabel: String {
        switch item.kind {
        case .friend: String(localized: "Not now")
        case .who: String(localized: "Somebody else")
        case .paid: String(localized: "Not yet")
        default: String(localized: "I wasn't there")
        }
    }

    private func yes() {
        answers.keep(item.id)
        switch item.kind {
        case .friend(let f): Task { await store.acceptRequest(f) }
        case .who(let q): Task { await OutingStore.shared.answer(q, true) }
        case .paid(let p): money(p, true)
        case .rate:
            answers.confirm(item)
            answers.openRating(item)
        case .invite(let o):
            // Logged it yourself already: the tick joins the two up, and there's nothing left to rate.
            if case .rate = OutingStore.shared.accept(o) { answers.openRating(item) }
        case .imports, .trip, .unnamed, .past, .unfinished, .half: break
        }
    }

    private func money(_ p: TabPerson, _ arrived: Bool) {
        #if !APPCLIP
        withAnimation(Weight.settle) { answers.money(item, p, arrived: arrived) }
        #endif
    }

    private func no() {
        if case .paid(let p) = item.kind { money(p, false); return }
        withAnimation(Weight.settle) {
            answers.cross(item) {
                switch item.kind {
                case .friend(let f): store.dropRequest(f)
                case .who(let q): Task { await OutingStore.shared.answer(q, false) }
                case .rate: drop()
                case .invite(let o):
                    // Your calendar may have the same booking: you've answered it, so it doesn't come up next.
                    for b in CalendarWatch.shared.unlogged where b.place.id == o.place.place.id && Calendar.current.isDate(b.when, inSameDayAs: o.visitDate) {
                        CalendarWatch.shared.hide(b)
                    }
                    Task { await OutingStore.shared.decline(o.id) }
                case .paid, .imports, .trip, .unnamed, .past, .unfinished, .half: break
                }
            }
        }
    }

    /// You were there and don't want to rate it: your yes stands, and it stops waiting.
    private func skip() {
        if case .invite(let o) = item.kind { OutingStore.shared.skip(o.id) } else { drop() }
    }

    /// A calendar meal or a stay: never asked about again.
    private func drop() {
        guard case .rate(let place, _, let bookings, _) = item.kind else { return }
        for b in bookings { CalendarWatch.shared.hide(b) }
        DwellLog.shared.remove(place.id)
    }

    // MARK: The rating, once it's a yes

    /// What you said on the web page your link opened, before you had Chili.
    private var said: Rating? { if case .invite(let o) = item.kind { o.youSaid } else { nil } }

    private var verdicts: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("How was it?").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                Spacer(minLength: 12)
                Button(reopened ? "Skip" : "Later") {
                    if reopened { withAnimation(Weight.settle) { skip() } }
                    answers.closeRating(item)
                }
                    .font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink2)
                    .tapTarget().buttonStyle(.pressable)
                    .opacity(picked == nil ? 1 : 0).disabled(picked != nil)
            }
            VerdictButtons(picked: picked, said: said) { rate($0) }
            TextLink(title: String(localized: "Add photos, dishes and the bill")) { openFull() }
                .frame(maxWidth: .infinity, minHeight: 44)
                .opacity(picked == nil ? 1 : 0).disabled(picked != nil)
        }
        .padding(.top, 12)
    }

    /// The whole card instead of a tap: photos, dishes, the bill, and the moment after.
    private func openFull() {
        switch item.kind {
        case .rate(let place, let date, _, _):
            present { AppRouter.shared.fullCard = .logging(place, date) }
        case .invite(let o): present { AppRouter.shared.fullCard = .joining(o) }
        default: return
        }
        // Closed without saving, it's back to "Rate", in the same place.
        answers.closeRating(item)
    }

    /// Rated with a tap, then wanted the rest: the same card, with the verdict already on it.
    private func openSaved() {
        guard let s = answers.saved, let v = store.visits.first(where: { $0.id == s.visitID }) else { return }
        answers.clearSaved()
        present { AppRouter.shared.fullCard = .editing(v) }
    }

    /// One tap: logged with just the verdict. The pick shows for a moment, then the row goes.
    private func rate(_ r: Rating) {
        guard picked == nil else { return }
        picked = r
        Haptics.verdictSaved()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            let index = WaitingInbox.items().firstIndex { $0.id == item.id } ?? 0
            withAnimation(Weight.settle) {
                var visitID: String?
                switch item.kind {
                case .rate(let place, let date, let bookings, _):
                    visitID = Trips.quickRate(place, r, on: date, notify: false).id
                    for b in bookings { CalendarWatch.shared.finished(b, store: store) }
                    DwellLog.shared.remove(place.id)
                case .invite(let o):
                    OutingStore.shared.rate(o, r)
                    visitID = store.visits.first { $0.outingId == o.id }?.id
                default: break
                }
                answers.closeRating(item)
                if let visitID { answers.hold(.init(item: item, index: index, rating: r, visitID: visitID)) }
            }
            UIAccessibility.post(notification: .announcement, argument: String(localized: "\(r.word), saved"))
        }
    }
}

/// The two answers, side by side: a fine ring for no, solid chili for yes. Flat, with no glow.
struct YesNoButton: View {
    let yes: Bool
    let label: String
    /// Answered, and on its way: the circle stays where it is and turns until the answer is in.
    var working = false
    var action: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 42
    var body: some View {
        Button(action: action) {
            Image(systemName: yes ? "checkmark" : "xmark").scaledFont(16, .semibold, cap: 1.35)
                .foregroundStyle(yes ? Color.white : Ember.ink)
                .opacity(working ? 0 : 1)
                .overlay { if working { ProgressView().tint(yes ? Color.white : Ember.ink) } }
                .frame(width: min(side, 58), height: min(side, 58))
                .background {
                    if yes { Circle().fill(Ember.yes) } else { Circle().strokeBorder(Ember.ring, lineWidth: 1.2) }
                }
                .contentShape(Circle()).tapTarget()
        }
        .buttonStyle(.circle(yes ? .medium : .light))
        .allowsHitTesting(!working)
        .accessibilityLabel(label)
    }
}

/// The cross and the tick for a person who's asking. On yes the cross steps back and the tick turns until it's settled, so
/// nothing around them moves.
struct AnswerButtons: View {
    let name: String
    let working: Bool
    var answer: (Bool) -> Void
    var body: some View {
        HStack(spacing: 12) {
            YesNoButton(yes: false, label: String(localized: "Not now, \(name)")) { answer(false) }
                .accessibilityHint("Hides the request. They aren't told.")
                .opacity(working ? 0 : 1).accessibilityHidden(working).allowsHitTesting(!working)
            YesNoButton(yes: true, label: String(localized: "Accept \(name)"), working: working) { answer(true) }
        }
        .animation(Weight.fade, value: working)
    }
}

// MARK: - Home's section and the full list

/// Home: what's waiting on you, one thing at a time on one card, answered right there; the next one follows. Three rows of
/// crosses and ticks read as a to-do list (Boss, 2 January 2027). The section isn't there at all when nothing is.
struct OnYourPlate: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var dwell = DwellLog.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var social = Social.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var outings = OutingStore.shared
    @ObservedObject private var answers = WaitingAnswers.shared
    @ObservedObject private var unnamed = UnnamedLogs.shared
    #if !APPCLIP
    @ObservedObject private var tab = TabStore.shared
    #endif
    @ObservedObject private var drafts = UnfinishedVisits.shared
    @ObservedObject private var net = Connectivity.shared
    var onRate: () -> Void
    /// "See all": Home opens the full list.
    var onAll: () -> Void
    var body: some View {
        let items = WaitingInbox.items()
        VStack(alignment: .leading, spacing: 0) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    EmberTitle(title: String(localized: "Waiting on you"))
                    VStack(spacing: 0) {
                        ForEach(items.prefix(1)) { item in
                            WaitingRow(item: item, spelled: true, present: { $0() }, onRate: onRate)
                                .padding(.vertical, 4)
                                // The one before is gone when the next comes in: never one question over another.
                                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .opacity.animation(.easeIn(duration: 0.1))))
                        }
                        if items.count > 1 {
                            Hairline()
                            Button(action: onAll) {
                                Text("See all \(items.count)").font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink)
                                    .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                            }
                            .buttonStyle(.row)
                        }
                    }
                    .padding(.horizontal, 16)
                    .clipShape(Corner.shape(Corner.card))
                    .plate(Corner.shape(Corner.card))
                    .animation(Weight.settle, value: items.first?.id)
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: items.isEmpty)
        .task {
            await outings.load()
            #if !APPCLIP
            await TabStore.shared.load()
            #endif
        }
    }
}

/// "See all": everything waiting, as rows.
struct WaitingAllView: View {
    var onRate: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var dwell = DwellLog.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var social = Social.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var outings = OutingStore.shared
    @ObservedObject private var answers = WaitingAnswers.shared
    @ObservedObject private var unnamed = UnnamedLogs.shared
    #if !APPCLIP
    @ObservedObject private var tab = TabStore.shared
    #endif
    @ObservedObject private var drafts = UnfinishedVisits.shared

    var body: some View {
        let items = WaitingInbox.items()
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").scaledFont(34, cap: 1.35).foregroundStyle(Ember.kicker)
                            Text("All caught up").typo(.section).foregroundStyle(Ember.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 48)
                        .transition(.opacity)
                    } else {
                        parts(items).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(Weight.fade, value: items.isEmpty)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8).padding(.bottom, 48)
                .readableColumn()
            }
            // Pulled down: friends' tags, your visits (something logged on another phone answers a row) and the calendar.
            .pullToRefresh {
                await outings.load()
                #if !APPCLIP
                await tab.load()
                #endif
                await store.refresh(); await watch.scan(store: store)
            }
            .background(Theme.ground)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationBackground(Theme.ground)
    }

    // MARK: Its parts

    private enum Part: Int, CaseIterable { case people, week, past, around }
    private static func part(_ i: WaitingItem) -> Part {
        switch i.kind {
        case .invite, .friend, .who, .paid: .people
        case .rate, .unnamed, .unfinished, .half: .week
        case .past, .imports: .past
        case .trip: .around
        }
    }

    private func parts(_ items: [WaitingItem]) -> some View {
        VStack(alignment: .leading, spacing: 32) {
            Text("Waiting on you").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            ForEach(Part.allCases, id: \.self) { p in
                let mine = items.filter { Self.part($0) == p }
                if !mine.isEmpty { section(p, mine).transition(.opacity) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Weight.settle, value: items.map(\.id))
    }

    private func section(_ p: Part, _ mine: [WaitingItem]) -> some View {
        let finds = mine.compactMap { i -> [CalendarFind]? in if case .past(let f) = i.kind { f } else { nil } }.first
        let rows = mine.filter { $0.id != "past" }
        return VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: title(p))
            if let finds { past(finds).padding(.top, 8) }
            if !rows.isEmpty { WaitingList(items: rows, opensSpots: false, present: leave, onRate: onRate) }
        }
    }

    private func title(_ p: Part) -> String {
        switch p {
        case .people: String(localized: "People")
        case .week: String(localized: "This week")
        case .past: String(localized: "Your past")
        case .around: String(localized: "Around you")
        }
    }

    /// The other screen opens from the app's root, so this one gets out of the way first.
    private func leave(_ action: @escaping () -> Void) {
        dismiss()
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(450)); action() }
    }

    /// Four of the days themselves, how many there are, and one way in.
    private func past(_ f: [CalendarFind]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach(WaitingRow.pastDays(f).prefix(4)) { DayTile(day: $0.when, kind: $0.place.experience) }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(WaitingRow.pastTitle(f)).typo(.title).foregroundStyle(Ember.ink)
                Text(WaitingRow.pastLine(f)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                if let s = CalendarWatch.sources(WaitingRow.pastDays(f)) { Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            EmberButton(title: String(localized: "Check past visits")) { leave { AppRouter.shared.openCalendar = true } }.accessibilityIdentifier("waiting.walk")
        }
    }
}

// MARK: - "They say they've paid you"

extension TabPerson {
    /// Said again about another sum, it's another question.
    var claimID: String { "paid|" + key + "|" + totals.map(\.words).joined(separator: "+") }
    /// Demo: they owe you, and say they've paid.
    var saysPaid: TabPerson {
        guard owesYou, key == "u:f-priya" else { return self }
        return .init(key: key, userId: userId, name: name, avatarVersion: avatarVersion, totals: totals, claimed: true, settledAt: nil,
                     bills: bills.map { .init(outingId: $0.outingId, clientKey: $0.clientKey, place: $0.place, country: $0.country, visitDate: $0.visitDate, currency: $0.currency,
                                              amount: $0.amount, left: $0.left, youPaid: $0.youPaid, claimed: true, settled: false) })
    }
}

#if !APPCLIP
extension TabStore {
    /// "I got it" settles everything between you. "Not yet" takes back what they said, so they owe it again.
    func answer(_ p: TabPerson, arrived: Bool) async -> Bool {
        if arrived {
            let ok = await settle(p.key) != nil
            if !ok { problem = nil }   // said on the row itself
            return ok
        }
        for b in p.bills where b.claimed && b.youPaid && b.back != true { await paid(p.key, false, on: b.outingId, sure: true) }
        let ok = problem == nil
        problem = nil
        return ok
    }
}
#endif
