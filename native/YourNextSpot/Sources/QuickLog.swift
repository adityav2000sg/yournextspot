import SwiftUI
import MapKit
import CoreLocation

// MARK: - Log it, in two taps
//
// Log it already knows where you are and when it is, so it opens on the one thing left to say: how it was. The verdict saves
// it, and everything else (who came, what you had, the bill, photos) waits on the finished card, to add or to skip.
// A place is only named when there's no real doubt (WhereYouAre). Otherwise it asks which one, or where you were.

enum QuickLog {
    /// The verdict saves it, with Undo on the finished card. False puts a Log it button under the verdicts instead.
    static let verdictSaves = true
}

/// Opens Log it. With no place it works out where you are.
struct QuickLogStart: Identifiable {
    let id = UUID()
    var place: Place? = nil
    var date: Date? = nil
    /// A verdict given with no signal: the name is all that's missing.
    var unnamed: UnnamedLog? = nil
}

/// A verdict given where nothing could be looked up: how it was, when, and the spot on the map. Kept on this phone until it
/// has a name, and asked for in Waiting on you.
struct UnnamedLog: Codable, Hashable, Identifiable {
    var id = UUID().uuidString.lowercased()
    let rating: Rating
    let date: Date
    let lat: Double
    let lng: Double
}

@MainActor
final class UnnamedLogs: ObservableObject {
    static let shared = UnnamedLogs()
    private static let key = "log.unnamed.v1"
    @Published private(set) var waiting: [UnnamedLog] = []
    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let w = try? JSONDecoder().decode([UnnamedLog].self, from: d) { waiting = w }
    }
    func add(_ l: UnnamedLog) { waiting.removeAll { $0.id == l.id }; waiting.insert(l, at: 0); save() }
    func remove(_ id: String) { waiting.removeAll { $0.id == id }; save() }
    /// Sign-out: a verdict you gave is put aside for you, and asks for its name again when you're back.
    func reset(parkFor id: String? = nil) {
        if !waiting.isEmpty { Parked.putBit(waiting, "unnamed", for: id) }
        waiting = []; save()
    }
    func back(for id: String) {
        guard let w = Parked.takeBit([UnnamedLog].self, "unnamed", for: id) else { return }
        waiting += w.filter { l in !waiting.contains { $0.id == l.id } }
        save()
    }
    private func save() { if let d = try? JSONEncoder().encode(waiting) { UserDefaults.standard.set(d, forKey: Self.key) } }
}

/// Places you asked the way to in the last day and a half: likely answers to "Where were you?". On this phone only.
@MainActor
enum Headed {
    private struct Trip: Codable { let place: Place; let at: Date }
    private static let key = "log.headed.v1"
    private static var all: [Trip] {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Trip].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
    static func note(_ p: Place) { all = Array(([Trip(place: p, at: .now)] + all.filter { $0.place.id != p.id }).prefix(6)) }
    static func forget(_ p: Place) { if all.contains(where: { $0.place.id == p.id }) { all = all.filter { $0.place.id != p.id } } }
    static func reset() { UserDefaults.standard.removeObject(forKey: key) }
    /// Half an hour after setting off at the soonest: before that you're still on your way.
    static var recent: [(place: Place, at: Date)] {
        all.filter { (1800..<36 * 3600).contains(Date.now.timeIntervalSince($0.at)) }.map { ($0.place, $0.at) }
    }
}

// MARK: Where you are

@MainActor
enum PlacesHere {
    struct Found {
        var fix: CLLocation?
        var guess = WhereYouAre.Guess.none
        var places: [String: Place] = [:]
        /// Apple's map couldn't be asked: no signal, or bars on the phone and nothing getting through.
        var unanswered = false
    }

    /// How long Apple's map gets. Bars with nothing behind them (a basement, a packed bar) look online to iOS, and it can wait a minute.
    private static let patience = Duration.seconds(10)
    private struct Heard: @unchecked Sendable { let items: [MKMapItem], whole: Bool }
    private static func ask(_ c: CLLocationCoordinate2D) async -> (items: [MKMapItem], unanswered: Bool) {
        guard Connectivity.shared.online else { return ([], true) }
        let (answers, first) = AsyncStream.makeStream(of: Heard?.self)
        let asked = Task { @MainActor in let r = await PlaceSearch.everything(around: c, radius: 150); first.yield(Heard(items: r.items, whole: r.whole)); first.finish() }
        let clock = Task { try? await Task.sleep(for: patience); first.yield(nil); first.finish() }
        defer { asked.cancel(); clock.cancel() }
        for await a in answers { return (a?.items ?? [], a.map { $0.items.isEmpty && !$0.whole } ?? true) }
        return ([], true)
    }

    static func look() async -> Found {
        let store = Store.shared
        #if DEBUG
        // -here cicheti: as if you were in it. -here cicheti,odette: as if both were on one spot.
        if let ids = Launch.value("-here")?.split(separator: ",").map(String.init) {
            let there = ids.compactMap { id in store.place(id) ?? [DemoSpots.place(id)].first { $0.id == id } }
            // -here nowhere: a fix, and nothing of yours around it.
            if ids == ["nowhere"] { return Found(fix: CLLocation(latitude: 1.2838, longitude: 103.8431), unanswered: !Connectivity.shared.online || Launch.has("-deadLine")) }
            return Found(fix: there.first.map { CLLocation(latitude: $0.lat, longitude: $0.lng) },
                         guess: WhereYouAre.guess(there.map { .init(id: $0.id, metres: 8) }, accuracy: 8),
                         places: Dictionary(there.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
        }
        #endif
        guard let fix = await Here.shared.fix() else { return Found() }
        return await look(at: fix)
    }

    /// What's around a point. Used for where you are, and for a verdict given there with no signal.
    static func look(at fix: CLLocation) async -> Found {
        let store = Store.shared, now = Date.now
        func metres(_ p: Place) -> Double { CLLocation(latitude: p.lat, longitude: p.lng).distance(from: fix) }
        // Apple's, then yours it leaves out (or can't be asked for with no signal). One you have is always your copy of it.
        let (apple, unanswered) = await ask(fix.coordinate)
        let near = store.places.filter { metres($0) <= 150 }
        // Not clearly somewhere to eat or drink: never named, and last among the ones it could be.
        var places: [Place] = [], unlikely: [Place] = []
        for i in PlaceSearch.sure(apple) {
            let mine = near.first { SearchAddView.isSame($0, i) }, p = mine ?? Place(item: i)
            guard !places.contains(p), !unlikely.contains(p) else { continue }
            if mine != nil || PlaceSearch.serves(i) { places.append(p) } else { unlikely.append(p) }
        }
        for p in near where !places.contains(p) { places.append(p) }
        // Booked for about now, or a stay Chili noticed and hasn't asked about yet.
        let booked = CalendarWatch.shared.unlogged.filter { (-3600..<4 * 3600).contains(now.timeIntervalSince($0.date)) }.map(\.place)
        let stayed = DwellLog.shared.stays.filter { abs(now.timeIntervalSince($0.at)) < 2 * 3600 }.map(\.place)
        func expected(_ p: Place) -> Bool { (booked + stayed).contains { $0.id == p.id || (PlaceSearch.sameName($0.name, p.name) && metres($0) < 200) } }
        var guess = WhereYouAre.guess(places.map { p in
            .init(id: p.id, metres: metres(p), known: store.visited(p) || store.wantToGo.contains(p), expected: expected(p))
        }, accuracy: fix.horizontalAccuracy)
        // Apple's map couldn't be asked, so the only one we know of isn't the only one there is.
        if apple.isEmpty, case .sure(let id, let others) = guess, places.first(where: { $0.id == id }).map(expected) != true { guess = .which([id] + others) }
        let rest = unlikely.filter { metres($0) <= 75 }.sorted { metres($0) < metres($1) }.map(\.id)
        switch guess {
        case .sure(let id, let others): guess = .sure(id, others: Array((others + rest).prefix(4)))
        case .which(let ids): guess = .which(Array((ids + rest).prefix(6)))
        case .none: if !rest.isEmpty { guess = .which(Array(rest.prefix(6))) }
        }
        return Found(fix: fix, guess: guess, places: Dictionary((places + unlikely).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), unanswered: unanswered)
    }
}

// MARK: - How was it?

/// The slider, as everywhere else a visit is rated: tap where you mean, or slide and let go. Either one is the answer, there's
/// nothing to press after it. With VoiceOver or the largest text it's a button for each verdict: a slider can't be let go of
/// without a finger, and five rows can be read.
private struct HowWasItSlider: View {
    /// The answer, once it's given: nothing here can change it after that.
    var picked: Rating?
    var said: Rating? = nil
    /// The question over the buttons. The slider asks it itself.
    var title = true
    var pick: (Rating) -> Void
    /// Where the finger is now.
    @State private var now: Rating?
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken
    @Environment(\.accessibilitySwitchControlEnabled) private var switches

    var body: some View {
        if size.isAccessibilitySize || spoken || switches {
            if title { Text("So, how was it?").typo(.section).foregroundStyle(Ember.ink).padding(.horizontal, 8).accessibilityAddTraits(.isHeader) }
            VerdictButtons(picked: picked, said: said, pick: pick)
        } else {
            RatingSlider(rating: Binding(get: { now ?? said ?? picked }, set: { now = $0 }), onSettle: { if let now { pick(now) } }, corner: Corner.tile)
                .allowsHitTesting(picked == nil)
                // Undone: back to the question, with nothing said.
                .onChange(of: picked) { _, p in if p == nil { withAnimation(Weight.fade) { now = nil } } }
        }
    }
}

// MARK: - The sheet

struct QuickLogView: View {
    var start = QuickLogStart()
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var net = Connectivity.shared

    private enum Step: Equatable { case finding, ask, which, earlier, search }
    @State private var step = Step.finding
    /// Where the search goes back to.
    @State private var before: Step?
    @State private var place: Place?
    @State private var near: [Place] = []
    @State private var fix: CLLocation?
    /// The map couldn't be asked, whatever iOS says about the signal.
    @State private var unanswered = false
    /// You're at it now, so the day is today.
    @State private var there = false
    @State private var date = Date.now
    @State private var moment = ""
    @State private var momentTouched = false
    @State private var pickingDate = false
    @State private var picked: Rating?
    /// Already logged here that day, and you want a second one.
    @State private var separate = false
    /// Saved, with the rest of the form on the way: a second tap never makes a second visit.
    @State private var logged = false
    /// Home's city before this visit moved it, for Undo.
    @State private var cityBefore: String?
    /// When you left Chili with the question still open.
    @State private var left: Date?
    @Environment(\.scenePhase) private var phase
    @State private var editing: Visit?
    /// The visit its verdict made: the form carries on from it.
    @State private var saved: Visit?
    @State private var result: LogResult?
    @State private var loaded = false
    /// Where you are came in while you were searching for it yourself: shown if you close the search.
    @State private var late: PlacesHere.Found?

    init(start: QuickLogStart = QuickLogStart()) { self.start = start }
    init(place: Place, date: Date? = nil) { start = QuickLogStart(place: place, date: date) }

    /// The kind you have it as: Apple files plenty of cafés as restaurants.
    private var spot: Place? {
        guard let place else { return nil }
        return place.filed(as: store.visits(at: place).first?.place.experience ?? place.experience)
    }

    var body: some View {
        // One view for both, so what's presented over it stays put when they swap.
        ZStack {
            if step == .search {
                SearchAddView(pick: { p in
                    there = false
                    choose(p, on: nil)
                }, onClose: {
                    guard let before else { dismiss(); return }
                    self.before = nil
                    withAnimation(Weight.fade) { step = before }
                    if let late { self.late = nil; land(late, searched: true) }
                })
            } else if let saved {
                // The same sheet, and the form it always was: the visit is saved, and what else there is to say goes here.
                LogVisitView(place: saved.place, editing: saved, fresh: .init(result: result, undo: undo))
                    .id(saved.id).transition(.opacity)
            } else { page }
        }
        .task { await begin() }
        .sensoryFeedback(.selection, trigger: picked)
        .onChange(of: phase) { _, p in
            if p == .background { left = .now }
            else if p == .active, let l = left { left = nil; if Date.now.timeIntervalSince(l) > 10 * 60 { lookAgain() } }
        }
        .sheet(item: $editing, onDismiss: { dismiss() }) { v in LogVisitView(place: v.place, editing: v).environmentObject(store) }
        .presentationBackground(Theme.ground)
    }

    private var page: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch step {
                    case .finding: finding
                    case .ask: if let spot { ask(spot) }
                    case .which: which
                    case .earlier: earlier
                    case .search: EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
                .readableColumn()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.ground)
            .navigationTitle("Log it")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sessionErrors()
    }

    // MARK: Which place

    private var finding: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                ProgressView()
                Text("Finding where you are").font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            .frame(minHeight: 44)
            findAnother
        }
    }

    @ViewBuilder private var which: some View {
        if !near.isEmpty || start.unnamed != nil {
            title(start.unnamed == nil ? String(localized: "Which one are you at?") : String(localized: "Which one was it?"))
            rows(near)
        }
        if start.unnamed == nil, fix != nil, near.isEmpty || !net.online || unanswered {
            // No signal: how it was can't wait, its name can.
            VStack(alignment: .leading, spacing: 8) {
                Text("You're offline, but you can still log").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Text("Say how it was. Once you're back online, Chili asks which place.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            HowWasItSlider(picked: picked, title: false) { r in keepForLater(r) }
        }
        findAnother
        if let u = start.unnamed {
            Button("Forget it") { UnnamedLogs.shared.remove(u.id); dismiss() }.buttonStyle(.textLink).frame(minHeight: 44)
        }
    }

    @ViewBuilder private var earlier: some View {
        title(String(localized: "Where were you?"))
        earlierRows(earlierSpots)
        findAnother
    }

    private func title(_ t: String) -> some View {
        Text(t).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func rows(_ places: [Place]) -> some View {
        VStack(spacing: 0) {
            ForEach(places) { p in
                Button { there = start.unnamed == nil; choose(p, on: start.unnamed?.date) } label: {
                    row(p, line: store.wantToGo.contains(p) ? String(localized: "On your Hit list") : p.kindLine)
                }
                .buttonStyle(.row)
            }
        }
    }

    private struct Earlier: Identifiable { let place: Place; let date: Date; let line: String; var id: String { place.id + "\(date.timeIntervalSince1970)" } }

    /// The stays and bookings Waiting on you has, then the places you asked the way to.
    private var earlierSpots: [Earlier] {
        var out = WaitingInbox.items().compactMap { i -> Earlier? in
            guard case .rate(let p, let d, let bookings, _) = i.kind else { return nil }
            return Earlier(place: p, date: d, line: bookings.isEmpty ? WaitingInbox.whenStart(d) : String(localized: "\(WaitingInbox.whenStart(d)), from your calendar"))
        }
        for h in Headed.recent where !out.contains(where: { $0.place.id == h.place.id }) && !store.visits.contains(where: { $0.place.id == h.place.id && $0.visitDate > h.at.addingTimeInterval(-3600) }) {
            out.append(Earlier(place: h.place, date: h.at, line: String(localized: "\(WaitingInbox.whenStart(h.at)), you asked the way")))
        }
        return Array(out.sorted { $0.date > $1.date }.prefix(5))
    }

    private func earlierRows(_ list: [Earlier]) -> some View {
        VStack(spacing: 0) {
            ForEach(list) { e in
                Button { there = false; choose(e.place, on: e.date) } label: { row(e.place, line: e.line) }.buttonStyle(.row)
            }
        }
    }

    private func row(_ p: Place, line: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PlaceThumb(place: p, size: CGSize(width: 168, height: 168), corner: Corner.small)
                    .frame(width: 56, height: 56).clipShape(Corner.shape(Corner.small))
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink)
                    Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            Hairline()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var findAnother: some View {
        Button { before = step; withAnimation(Weight.fade) { step = .search } } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").scaledFont(17, .medium, cap: 1.35)
                Text("Find another place").font(.system(.body)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Ember.ink2)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
            .quiet(Corner.shape(Corner.tile))
            .contentShape(Corner.shape(Corner.tile))
        }
        .buttonStyle(.pressable)
    }

    // MARK: How was it?

    @ViewBuilder private func ask(_ spot: Place) -> some View {
        VStack(spacing: 0) {
            PlaceHero(place: spot, title: spot.name, subtitle: spot.kindLine, height: (UIScreen.main.bounds.height < 700 ? 176 : 240) + (typeSize > .xLarge ? 40 : 0)) { EmptyView() }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(spot.name). \(spot.kindLine)")
            VStack(alignment: .leading, spacing: 12) {
                day(spot)
                if let v = sameDay(spot), !separate, picked == nil, !logged { again(v) } else {
                    HowWasItSlider(picked: QuickLog.verdictSaves ? picked : nil, said: picked) { r in say(r) }
                    if !QuickLog.verdictSaves, let picked {
                        PrimaryButton(title: String(localized: "Log it")) { log(picked) }.transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 16)
        }
        .questionPlate(behind: 0)
        // Only when it was Chili's guess: a place you picked yourself is the right one.
        if there, start.place == nil, near.contains(where: { $0.id != spot.id }) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Not there?").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                rows(near.filter { $0.id != spot.id })
            }
        }
        if start.place == nil { findAnother }
    }

    /// The day and the part of it, always written out. Change opens both.
    private func day(_ spot: Place) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(whenLine).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(pickingDate ? "Done" : "Change") { withAnimation(Weight.settle) { pickingDate.toggle() } }
                    .buttonStyle(.textLink).tapTarget()
                    .accessibilityLabel(pickingDate ? "Done" : "Change the day")
            }
            if pickingDate {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: [.date])
                    .datePickerStyle(.graphical).tint(spot.experience.color)
                    .onChange(of: date) { _, d in
                        there = there && Calendar.current.isDateInToday(d)
                        separate = false
                    }
                FlowLayout(spacing: 8) {
                    ForEach(spot.experience.moments, id: \.self) { m in
                        Button { momentTouched = true; moment = m } label: { TagChip(text: loc(m), selected: moment == m) }.buttonStyle(.pressable)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
    }

    /// "Today, afternoon", "Last night, dinner".
    private var whenLine: String {
        let m = loc(moment).lowercased(), d = dayWord
        return m.isEmpty ? d : String(localized: "log.when", defaultValue: "\(d), \(m)", comment: "Today, afternoon: a day, then a time of day")
    }
    private var dayWord: String {
        let cal = Calendar.current
        // The words are about the day here, never "tonight, dinner".
        if cal.isDateInToday(date) { return String(localized: "Today") }
        if cal.isDateInYesterday(date) { return String(localized: "Yesterday") }
        return WaitingInbox.whenStart(date)
    }

    private func sameDay(_ spot: Place) -> Visit? {
        store.visits.first { $0.place.id == spot.id && Calendar.current.isDate($0.visitDate, inSameDayAs: date) }
    }

    /// Logged here that day already: before a verdict, so nobody rates it twice by accident.
    private func again(_ v: Visit) -> some View {
        let on = v.visitDate.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let ask = Calendar.current.isDateInToday(v.visitDate) ? String(localized: "You logged this today. Add to that visit?")
            : Calendar.current.isDateInYesterday(v.visitDate) ? String(localized: "You logged this yesterday. Add to that visit?")
            : String(localized: "You logged this on \(on). Add to that visit?")
        return VStack(alignment: .leading, spacing: 12) {
            Text(ask).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: String(localized: "Add to that visit")) {
                if let u = start.unnamed { UnnamedLogs.shared.remove(u.id) }
                editing = v
            }
            Button("Log separately") { withAnimation(Weight.settle) { separate = true } }.buttonStyle(.textLink).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    // MARK: What happens

    private func begin() async {
        guard !loaded else { return }
        loaded = true
        if let p = start.place {
            // Came from checking a booking's page: it's that booking being logged, on its date.
            choose(p, on: start.date ?? CalendarWatch.shared.checkingDate(for: p) ?? .now)
            return
        }
        let found: PlacesHere.Found
        if let u = start.unnamed {
            found = await PlacesHere.look(at: CLLocation(coordinate: .init(latitude: u.lat, longitude: u.lng), altitude: 0, horizontalAccuracy: 100, verticalAccuracy: -1, timestamp: u.date))
        } else {
            found = await PlacesHere.look()
        }
        fix = found.fix
        // You went to look for it yourself meanwhile, or closed this.
        guard !Task.isCancelled else { return }
        guard step == .finding else { late = found; return }
        land(found)
    }

    /// `searched`: back from a search that was closed, so it never opens by itself again.
    private func land(_ found: PlacesHere.Found, searched: Bool = false) {
        withAnimation(Weight.fade) {
            unanswered = found.unanswered
            switch found.guess {
            case .sure(let id, let others) where start.unnamed == nil:
                near = ([id] + others).compactMap { found.places[$0] }
                there = true
                if let p = found.places[id] { choose(p, on: nil) }
            case .sure, .which:
                near = names(found)
                step = .which
            case .none:
                if start.unnamed != nil || (!net.online || found.unanswered) && found.fix != nil { step = .which }
                else if !earlierSpots.isEmpty { step = .earlier }
                // Nothing to offer: the search is the screen, and closing it closes Log it.
                else if searched { dismiss() }
                else { step = .search }
            }
        }
    }

    /// Back in Chili a good while later: you may be somewhere else by now. Nothing you picked yourself is touched.
    private func lookAgain() {
        guard start.place == nil, start.unnamed == nil, !logged, picked == nil, there || step == .which else { return }
        withAnimation(Weight.fade) { step = .finding; there = false; place = nil; near = []; pickingDate = false; momentTouched = false }
        Task {
            let found = await PlacesHere.look()
            fix = found.fix
            guard step == .finding else { late = found; return }
            land(found)
        }
    }

    private func names(_ f: PlacesHere.Found) -> [Place] {
        switch f.guess {
        case .sure(let id, let others): ([id] + others).compactMap { f.places[$0] }
        case .which(let ids): ids.compactMap { f.places[$0] }
        case .none: []
        }
    }

    private func choose(_ p: Place, on day: Date?) {
        place = p
        let kind = (spot ?? p).experience
        date = min(.now, day ?? start.unnamed?.date ?? WhereYouAre.day(now: .now, there: there, evenings: kind != .coffee))
        if !momentTouched || !kind.moments.contains(moment) { moment = day.flatMap { CalendarWatch.shared.moment(for: p, on: $0) } ?? kind.moment(at: date) }
        separate = false; picked = nil; before = nil
        // Said already, with no signal: a name was all it needed.
        if let u = start.unnamed, let spot, sameDay(spot) == nil { log(u.rating); return }
        withAnimation(Weight.fade) { step = .ask }
    }

    private func say(_ r: Rating) {
        guard !logged, picked == nil || !QuickLog.verdictSaves else { return }
        withAnimation(Weight.fade) { picked = r }
        if QuickLog.verdictSaves { log(r, card: .milliseconds(520)) }
    }

    /// Saved at the tap, so closing this or leaving Chili right after still counts. The form waits long enough to see which one you tapped.
    private func log(_ r: Rating, card wait: Duration = .zero) {
        guard let spot, !logged else { return }
        logged = true
        let v = Visit(id: UUID().uuidString.lowercased(), place: spot, visitDate: min(date, .now), moment: moment, rating: r,
                      vibes: [], answers: [:], note: "", with: [])
        result = store.undoable(String(localized: "Logged \(spot.name)"), held: true) { store.log(v, rankPosition: nil) }
        Haptics.verdictSaved()
        if let u = start.unnamed { UnnamedLogs.shared.remove(u.id) }
        Headed.forget(spot)
        // Logged today in another city: you're there, so Home follows you.
        if Calendar.current.isDateInToday(v.visitDate), store.city.id != spot.cityKey { cityBefore = store.cityID; store.cityID = spot.cityKey }
        Task { try? await Task.sleep(for: wait); if logged { withAnimation(Weight.fade) { saved = v } } }
    }

    /// Back to the question, as it was before the verdict.
    private func undo() {
        store.undoHeld()
        if let u = start.unnamed { UnnamedLogs.shared.add(u) }
        if let cityBefore { store.cityID = cityBefore }
        saved = nil; result = nil; logged = false; cityBefore = nil
        withAnimation(Weight.fade) { picked = nil; step = .ask }
    }

    private func keepForLater(_ r: Rating) {
        guard let fix, picked == nil else { return }
        picked = r
        UnnamedLogs.shared.add(UnnamedLog(rating: r, date: .now, lat: fix.coordinate.latitude, lng: fix.coordinate.longitude))
        Haptics.verdictSaved()
        store.banner = String(localized: "\(r.word), saved. Chili asks which place once you're back online.")
        Task { try? await Task.sleep(for: .milliseconds(420)); dismiss() }
    }
}
