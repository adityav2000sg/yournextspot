import SwiftUI
import MapKit
import CoreLocation

// MARK: - Log it
//
// Log it already knows where you are and when it is, so it opens on the whole form with both filled in (LogVisitView): how it
// was at the top, then who came, photos, what you had and the bill, all there to add or to skip, and one button that saves it.
// A place is only named when there's no real doubt (WhereYouAre). Otherwise it asks which one, or where you were.

/// Opens Log it. With no place it works out where you are.
struct QuickLogStart: Identifiable {
    let id = UUID()
    var place: Place? = nil
    var date: Date? = nil
    /// A verdict given with no signal: the name is all that's missing.
    var unnamed: UnnamedLog? = nil
    /// An earlier stop with several places around (Stops.swift): which one it was is asked, never guessed.
    var stop: Stop? = nil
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

    /// What's around a stop Chili asked about. It was asked because one place couldn't be told from the next.
    static func look(stop s: Stop) async -> Found {
        #if DEBUG
        // -stop cicheti,odette: as if the alert had been tapped with both on one spot.
        if let ids = Launch.value("-stop")?.split(separator: ",").map(String.init) {
            let there = ids.compactMap { id in Store.shared.place(id) ?? [DemoSpots.place(id)].first { $0.id == id } }
            return Found(fix: there.first.map { CLLocation(latitude: $0.lat, longitude: $0.lng) }, guess: there.isEmpty ? .none : .which(there.map(\.id)),
                         places: Dictionary(there.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
        }
        #endif
        return await look(at: CLLocation(coordinate: .init(latitude: s.lat, longitude: s.lng), altitude: 0, horizontalAccuracy: 65, verticalAccuracy: -1, timestamp: s.at))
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

/// Comes in by itself when it's there, while what was on the page stays put.
private struct Arrives: ViewModifier {
    @State private var here = false
    func body(content: Content) -> some View {
        content.opacity(here ? 1 : 0).onAppear { withAnimation(.easeOut(duration: 0.18)) { here = true } }
    }
}

struct QuickLogView: View {
    var start = QuickLogStart()
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var net = Connectivity.shared

    /// `ask`: there's a visit here that day already. `form`: everything there is to say.
    private enum Step: Equatable { case finding, ask, form, which, earlier, search }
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
    /// The answer given with no signal, when only the name has to wait.
    @State private var picked: Rating?
    /// A verdict already on the form when the place was changed.
    @State private var said: Rating?
    /// Already logged here that day, and you want a second one.
    @State private var separate = false
    /// When you left Chili with the question still open.
    @State private var left: Date?
    @Environment(\.scenePhase) private var phase
    @State private var editing: Visit?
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
            } else if step == .form, let spot {
                LogVisitView(place: spot, opening: .init(date: date, moment: moment, rating: said, separate: separate, change: start.place == nil && start.unnamed == nil ? other : nil) {
                    if let u = start.unnamed { UnnamedLogs.shared.remove(u.id) }
                })
                .id(spot.id).transition(.opacity)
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
                    case .search, .form: EmptyView()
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
            // The search first, where it stays when the places near you come in: most visits are logged later, from home.
            title(String(localized: "Which place?"))
            search
            HStack(spacing: 12) {
                ProgressView()
                Text("Finding what's near you").font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            .frame(minHeight: 44)
        }
    }

    /// Asked about somewhere you've been and gone from, not where you are.
    private var past: Bool { start.unnamed != nil || start.stop != nil }

    @ViewBuilder private var which: some View {
        title(!past ? String(localized: "Which place?") : String(localized: "Which one was it?"))
        search
        if !near.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(!past ? "Near you now" : "Near where you were").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                rows(near)
            }
            .modifier(Arrives())
        }
        if !past { hitList(besides: near.map(\.id)) }
        if start.unnamed == nil, start.stop == nil, fix != nil, near.isEmpty || !net.online || unanswered {
            // No signal: how it was can't wait, its name can.
            VStack(alignment: .leading, spacing: 8) {
                Text("You're offline, but you can still log").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Text("Say how it was. Once you're back online, Chili asks which place.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            HowWasItSlider(picked: picked, title: false) { r in keepForLater(r) }
        }
        if let u = start.unnamed {
            Button("Forget it") { UnnamedLogs.shared.remove(u.id); dismiss() }.buttonStyle(.textLink).frame(minHeight: 44)
        }
        if let s = start.stop { notOut(s) }
    }

    /// The way out when the alert was wrong, and what it changes: a button like "Find another place", with its note on it.
    private func notOut(_ s: Stop) -> some View {
        Button { Stops.leaveAlone(s); dismiss() } label: {
            HStack(spacing: 12) {
                Image(systemName: "xmark").scaledFont(17, .medium, cap: 1.35).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("I wasn't at any of them").font(.system(.body)).foregroundStyle(Ember.ink)
                    Text("Chili won't ask at this spot again.").font(.system(.subheadline))
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Ember.ink2)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
            .quiet(Corner.shape(Corner.tile))
            .contentShape(Corner.shape(Corner.tile))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("notOut")
    }

    @ViewBuilder private var earlier: some View {
        title(String(localized: "Where were you?"))
        search
        earlierRows(earlierSpots).modifier(Arrives())
        if let s = start.stop { notOut(s) } else { hitList(besides: earlierSpots.map(\.place.id)) }
    }

    /// Where you meant to go, in the city you're in: the next likeliest thing to log after where you are and where you've been.
    @ViewBuilder private func hitList(besides shown: [String]) -> some View {
        let wants = Array(store.cityWants.filter { !shown.contains($0.id) }.prefix(4))
        if !wants.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("On your Hit list").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(wants) { p in
                        Button { there = false; choose(p, on: nil) } label: { row(p, line: p.kindLine) }.buttonStyle(.row)
                    }
                }
            }
            .modifier(Arrives())
        }
    }

    private func title(_ t: String) -> some View {
        Text(t).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func rows(_ places: [Place]) -> some View {
        VStack(spacing: 0) {
            ForEach(places) { p in
                Button { there = start.unnamed == nil && start.stop == nil; choose(p, on: start.unnamed?.date ?? start.stop?.at) } label: {
                    // What it is and where, for every one: that's what tells two places apart.
                    row(p, line: p.kindLine)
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
                Image(systemName: "chevron.right").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            Hairline()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var findAnother: some View { field(String(localized: "Find another place")) }
    private var search: some View { field(String(localized: "Search for a place")) }
    private func field(_ words: String) -> some View {
        Button { before = step; withAnimation(Weight.fade) { step = .search } } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").scaledFont(17, .medium, cap: 1.35)
                Text(words).font(.system(.body)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Ember.ink2)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
            .quiet(Corner.shape(Corner.tile))
            .contentShape(Corner.shape(Corner.tile))
        }
        .buttonStyle(.pressable)
    }

    // MARK: Logged there already

    /// Before the form, so nobody fills it in twice by accident.
    @ViewBuilder private func ask(_ spot: Place) -> some View {
        VStack(spacing: 0) {
            PlaceHero(place: spot, title: spot.name, subtitle: spot.kindLine, height: (UIScreen.main.bounds.height < 700 ? 176 : 240) + (typeSize > .xLarge ? 40 : 0)) { EmptyView() }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(spot.name). \(spot.kindLine)")
            if let v = sameDay(spot) { again(v).padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 16) }
        }
        .questionPlate(behind: 0)
        if start.place == nil { findAnother }
    }

    /// Not this place: the others around you, the ones you may have been to, or the search.
    private func other(_ r: Rating?) {
        said = r
        withAnimation(Weight.fade) {
            if near.count > 1 { step = .which }
            else if !there, !earlierSpots.isEmpty { step = .earlier }
            else { before = .form; step = .search }
        }
    }

    private func sameDay(_ spot: Place) -> Visit? {
        store.visits.first { $0.place.id == spot.id && Calendar.current.isDate($0.visitDate, inSameDayAs: date) }
    }

    /// Logged here that day already: add to that one, or start another.
    private func again(_ v: Visit) -> some View {
        let on = v.visitDate.dayWords
        let ask = Calendar.current.isDateInToday(v.visitDate) ? String(localized: "You logged this today. Add to that visit?")
            : Calendar.current.isDateInYesterday(v.visitDate) ? String(localized: "You logged this yesterday. Add to that visit?")
            : String(localized: "You logged this on \(on). Add to that visit?")
        return VStack(alignment: .leading, spacing: 12) {
            Text(ask).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: String(localized: "Add to that visit")) {
                if let u = start.unnamed { UnnamedLogs.shared.remove(u.id) }
                editing = v
            }
            Button("Log separately") { withAnimation(Weight.settle) { separate = true; step = .form } }.buttonStyle(.textLink).frame(minHeight: 44)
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
        } else if let s = start.stop {
            found = await PlacesHere.look(stop: s)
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
        // No animation: the old page stayed at full strength under the new one until it ended, words over words. The search stays
        // where it is and only the list comes in (Arrives).
        unanswered = found.unanswered
        switch found.guess {
        case .sure(let id, let others) where !past:
            near = ([id] + others).compactMap { found.places[$0] }
            there = true
            if let p = found.places[id] { choose(p, on: nil) }
        case .sure, .which:
            near = names(found)
            step = .which
        case .none:
            if start.unnamed != nil || start.stop == nil && (!net.online || found.unanswered) && found.fix != nil { step = .which }
            else if !earlierSpots.isEmpty { step = .earlier }
            // Nothing to offer: the search is the screen, and closing it closes Log it.
            else if searched { dismiss() }
            else { step = .search }
        }
    }

    /// Back in Chili a good while later: you may be somewhere else by now. Nothing you picked yourself is touched.
    private func lookAgain() {
        guard start.place == nil, start.unnamed == nil, start.stop == nil, picked == nil, there || step == .which, step != .search, step != .form || !OpenLog.unfinished else { return }
        withAnimation(Weight.fade) { step = .finding; there = false; place = nil; near = [] }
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
        moment = day.flatMap { CalendarWatch.shared.moment(for: p, on: $0) } ?? kind.moment(at: date)
        separate = false; before = nil
        // Said already, with no signal: a name was all it needed.
        if let u = start.unnamed { said = u.rating }
        let again = spot.flatMap(sameDay) != nil
        withAnimation(step == .finding ? nil : Weight.fade) { step = again ? .ask : .form }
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
