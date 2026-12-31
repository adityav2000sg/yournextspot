#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - Trips: a tab of its own
//
// Nothing planned: a map with your cities on it, and one place to say where and when. A trip planned: that trip,
// big, and a way to change it. Ask makes them too: its shape falls into this tab and the page opens out of it.

struct TripsTab: View {
    @ObservedObject private var desk = TripDesk.shared
    /// The trip being made is a page in here like any other, so a place opened from it lies on top of it.
    @State private var path = TripsTab.start(TripDesk.shared.order)
    @State private var making = TripDesk.shared.order?.id
    /// Made for the first time by a trip out of Ask: closed from its very first frame.
    @State private var open: CGFloat = TripDesk.shared.arrivals > 0 ? 0 : 1
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        NavigationStack(path: $path) {
            TripsView()
                .toolbarVisibility(.hidden, for: .navigationBar)
                .appDestinations()
                .navigationDestination(for: TripOrder.self) { TripMakeView(order: $0).id($0.id) }
        }
        .clipShape(Opening(t: open))
        .background {
            if open < 1 {
                AskShapeView.ground.overlay { if let p = desk.behind { Image(uiImage: p).resizable() } }.ignoresSafeArea().accessibilityHidden(true)
            }
        }
        // Its edge, in chili: on a dark page the circle would open unseen.
        .overlay { Opening(t: open).stroke(Ember.ember, lineWidth: 3).opacity(open < 1 ? Double(1 - open) : 0).allowsHitTesting(false) }
        .onChange(of: desk.arrivals, initial: true) { _, n in
            guard n > 0 else { return }
            make(desk.order)
            guard !still else { open = 1; return }
            open = 0
            // Fast off the mark: the first frame already shows it.
            withAnimation(.timingCurve(0.16, 0.6, 0.3, 1, duration: 0.7)) { open = 1 }
        }
        .onChange(of: desk.order) { _, o in make(o) }
        // Back out of it: it's gone, and that stops the build.
        .onChange(of: path.isEmpty) { _, none in if none, making != nil { making = nil; desk.order = nil } }
        .onChange(of: desk.closes) { _, _ in path = NavigationPath() }
        .task(id: Session.shared.user?.id) { await TripRules.sync() }
    }

    private static func start(_ o: TripOrder?) -> NavigationPath { var p = NavigationPath(); if let o { p.append(o) }; return p }
    private func make(_ o: TripOrder?) {
        guard o?.id != making else { return }
        making = o?.id
        // Out of Ask it's already open when the circle opens: nothing slides in inside it.
        var t = Transaction(); t.disablesAnimations = desk.behind != nil
        withTransaction(t) { path = Self.start(o) }
    }
}

/// A circle growing out of the tab bar's middle, where this tab is, until it's the whole page and past its edges.
private struct Opening: Shape {
    var t: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in r: CGRect) -> Path {
        if t >= 1 { return Path(r.insetBy(dx: -400, dy: -400)) }
        let d = 2 * hypot(r.width / 2, r.height + 160) * t
        return Path(ellipseIn: CGRect(x: r.midX - d / 2, y: r.maxY + 24 - d / 2, width: d, height: d))
    }
}

struct TripsView: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var trips = TripPlans.shared
    @ObservedObject private var built = BuiltTrips.shared
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var desk = TripDesk.shared
    @ObservedObject private var diary = TripDiary.shared
    @EnvironmentObject private var store: Store
    @FocusState private var typing: Bool
    @State private var allComing = false
    /// A trip is offered, and they'd rather say one of their own: the field opens.
    @State private var another = false
    @State private var allFinished = false

    /// The trip the field is about, when there's one still to come.
    private var next: BuiltTrip? { built.next }

    private func make() {
        let s = desk.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { typing = true; return }
        typing = false
        // Free, everything said here is about the one trip. With Pro it's a new one, unless it says it changes something.
        let said = TripAsk.read(s, today: TripDay(.now, .current))
        // "A day later", "in February instead": than the one they have.
        let moves = !said.hasPlace && (said.shift != nil || said.grow != nil || ((said.around != nil || said.first != nil) && TripRules.isInstead(s)))
        desk.order = TripOrder(sentence: s, changes: !pro.works || moves || TripRules.isChange(s) ? next?.id : nil, goes: next != nil)
    }

    var body: some View {
        ScrollViewReader { page in
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Trips").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trips.title")
                    ComingTables()
                    let offer = diary.offers.first
                    if next == nil, let offer { TripOfferCard(trip: offer) }
                    if let t = next {
                        NextTripCard(trip: t)
                        if let offer { TripOfferCard(trip: offer) }
                        TripMonth().padding(.top, 12)
                        TripConnectCard()
                        VStack(alignment: .leading, spacing: 12) {
                            EmberTitle(title: pro.works ? String(localized: "Going somewhere?") : String(localized: "Change your trip"))
                            say(pro.works ? String(localized: "I'm going to Italy next week. Make me a food trip.") : String(localized: "Make it five days, or start a day later."),
                                pro.works ? String(localized: "Plan my trip") : String(localized: "Change my trip"))
                        }
                        .padding(.top, 4)
                    } else {
                        if offer == nil { WorldMap(cities: WorldMap.been(store)).frame(height: UIScreen.main.bounds.height < 700 ? 184 : 300) }
                        if offer != nil, !another, desk.draft.isEmpty {
                            // One thing to do here is the trip that's offered. A second red button lay half behind the tab bar on a small phone.
                            Button { withAnimation(Weight.fade) { another = true }; Task { try? await Task.sleep(for: .milliseconds(300)); typing = true } } label: { PlainRowLabel(title: String(localized: "Going somewhere else?")) }
                                .buttonStyle(.row).accessibilityIdentifier("trips.another")
                        } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(offer == nil ? "Going somewhere?" : "Going somewhere else?").typo(.title).foregroundStyle(Ember.ink)
                            if offer == nil { Text("Say where and when. Chili plans where to eat and drink each day, only in places somebody recommends.").font(Typo.body).foregroundStyle(Ember.ink2) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        say(String(localized: "I'm going to Italy next week. Make me a food trip."), String(localized: "Plan my trip"))
                        }
                    }
                }
                if next == nil { TripMonth(); TripConnectCard() }
                list
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .scrollDismissesKeyboard(.interactively)
        .readsCalendar()
        .task(id: session.user?.id) { desk.recall() }
        // Another line of words pushes the button down: it stays in sight.
        .onChange(of: desk.draft) { if typing { page.scrollTo("trips.go", anchor: .bottom) } }
        // Once the keyboard is up, the button under the field stands clear of it.
        .task(id: typing) {
            guard typing else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            withAnimation(Weight.settle) { page.scrollTo("trips.go", anchor: .bottom) }
        }
        }
        .background(Theme.ground)
        // Nothing scrolls up under the clock.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.ground, ignoresSafeAreaEdges: .top) }
    }

    private func say(_ hint: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TripField(hint: hint, sentence: $desk.draft, typing: $typing, go: make).accessibilityIdentifier("tripSentence")
            EmberButton(title: title) { make() }
                .padding(.bottom, 12).id("trips.go").padding(.bottom, -12)
            if !pro.works { Text(TripRules.line).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trips.rule") }
        }
    }
    // MARK: The rest of them, by what they are: still to come, been to, called off

    @ViewBuilder private var list: some View {
        let coming = Array(built.coming.dropFirst()), finished = built.finished, off = built.cancelled
        if !coming.isEmpty {
            section(String(localized: "Coming up"), coming, first: 5, all: $allComing) { t in
                let n = TripDay(.now, .current).days(to: t.first)
                return n > 1 ? String(localized: "\(t.dates), \(n) days to go") : t.dates
            }
            .accessibilityIdentifier("trips.coming")
        }
        if !finished.isEmpty {
            section(String(localized: "Finished"), finished, first: 3, all: $allFinished) { t in
                let n = Facts.went(t, store.visits).count
                return n == 0 ? t.dates : String(localized: "\(t.dates). You went to \(n) of \(Facts.planned(t)).")
            }
            .accessibilityIdentifier("trips.finished")
        }
        if !off.isEmpty {
            section(String(localized: "Cancelled"), off, first: 3, all: .constant(true)) { $0.dates }.accessibilityIdentifier("trips.cancelled")
        }
        if !trips.plans.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "Cities you saved"))
                ForEach(trips.plans) { p in
                    row(p.city.label, p.line, .trip(p.id)) { Button("Remove city", systemImage: "trash", role: .destructive) { withAnimation { trips.remove(p.id) } }.tint(.red) }
                }
            }
        }
    }
    private func section(_ title: String, _ ts: [BuiltTrip], first n: Int, all: Binding<Bool>, line: @escaping (BuiltTrip) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: title, count: ts.count > 1 ? "\(ts.count)" : nil)
            ForEach(all.wrappedValue || ts.count <= n + 1 ? ts : Array(ts.prefix(n))) { t in
                row(t.title, line(t), .built(t.id)) { TripActions(trip: t) }
            }
            if !all.wrappedValue, ts.count > n + 1 {
                Button { withAnimation(Weight.fade) { all.wrappedValue = true } } label: {
                    Text("See all \(ts.count)").font(Typo.headline).foregroundStyle(Ember.link).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
    }
    private func row<M: View>(_ title: String, _ line: String, _ to: Route, @ViewBuilder menu: @escaping () -> M) -> some View {
        link(title, line, to).contextMenu { MenuItems { menu() } }
    }
    private func link(_ title: String, _ line: String, _ to: Route) -> some View {
        NavigationLink(value: to) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                        Text(line).font(Typo.secondary).foregroundStyle(Ember.ink2).monospacedDigit()
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    EmberChevron()
                }
                .frame(minHeight: 64)
                Hairline()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension BuiltTrip {
    var isOver: Bool { last < TripDay(.now, .current) }
    /// "3–8 Mar", and the year once it isn't this one. The phone's region decides the order: "Mar 3 – 8" in the US.
    var dates: String {
        first < last ? first.through(last) : first.short + (last.y == TripDay(.now, .current).y ? "" : " \(String(last.y))")
    }
    /// The plan as words, to send to whoever is coming along. What a table in their calendar is stays with them.
    func words(_ shows: (TripDayPlan) -> Bool) -> String {
        var out = ["\(title), \(dates)"]
        for d in days where shows(d) && !d.meals.isEmpty {
            out.append(([d.day.heading] + d.meals.map { m in
                switch m.what { case .spot(let s): "\(TripWords.slot(m.slot, s.kind)): \(s.name)"; case .booked: "\(TripWords.slot(m.slot, nil)): " + String(localized: "Already booked") }
            }).joined(separator: "\n"))
        }
        return (out + [String(localized: "Planned with Chili")]).joined(separator: "\n\n")
    }
}

extension BuiltTrip {
    /// The day to look at now: today once they're there, else the first with somewhere to go.
    var upNext: TripDayPlan? {
        let today = TripDay(.now, .current)
        return days.first { $0.day >= today && $0.meals.contains { $0.spot != nil } }
    }
}

/// What can be done to a whole trip, wherever it's held down.
struct TripActions: View {
    let trip: BuiltTrip
    /// The trip's own page closes when its trip goes.
    var gone: () -> Void = {}
    private var built: BuiltTrips { .shared }
    var body: some View {
        if trip.cancelled != nil {
            if !trip.isOver { Button("Bring it back", systemImage: "arrow.uturn.backward") { withAnimation { built.restore(trip.id) } } }
            delete
        } else if trip.isOver { delete } else {
            Button("Cancel trip", systemImage: "xmark.circle", role: .destructive) {
                withAnimation { built.cancel(trip.id) }
                Store.shared.banner = String(localized: "Trip cancelled. You can bring it back from Trips.")
                gone()
            }
            .tint(.red)
        }
    }
    private var delete: some View { Button("Delete trip", systemImage: "trash", role: .destructive) { gone(); withAnimation { built.remove(trip.id) } }.tint(.red) }
}

/// One sentence, on glass: where and when, or what's changing.
struct TripField: View {
    let hint: String
    @Binding var sentence: String
    var typing: FocusState<Bool>.Binding
    var go: () -> Void
    var body: some View {
        ZStack(alignment: .topLeading) {
            // The field's own placeholder cuts itself short at big text sizes. This one wraps.
            if sentence.isEmpty { Text(hint).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
            TextField("", text: $sentence, axis: .vertical)
                .font(Typo.body).foregroundStyle(Ember.ink).lineLimit(1...5).focused(typing)
                .submitLabel(.go).accessibilityLabel(hint)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.trailing, sentence.isEmpty ? 0 : 32)
        // What they wrote stays until they take it out, so there's one tap for that.
        .overlay(alignment: .topTrailing) {
            if !sentence.isEmpty {
                Button { sentence = ""; typing.wrappedValue = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Clear").offset(x: 12, y: -11)
            }
        }
        .onChange(of: sentence) { _, s in if s.contains("\n") { sentence = s.replacingOccurrences(of: "\n", with: ""); go() } }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { typing.wrappedValue = true }
    }
}

/// "What's changing?", over the page of the trip it's about.
struct TripChangeSheet: View {
    let trip: String
    var done: (String) -> Void
    /// Half a sentence, and the sheet put away: it's still there next time.
    @State private var sentence: String
    init(trip: String, done: @escaping (String) -> Void) { self.trip = trip; self.done = done; _sentence = State(initialValue: TripDesk.shared.changes[trip] ?? "") }
    @FocusState private var typing: Bool
    private func go() {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { typing = true } else { typing = false; done(s) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What's changing?").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text("Chili plans it again and keeps everything you don't mention.").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                TripField(hint: String(localized: "Make it five days, or start a day later."), sentence: $sentence, typing: $typing, go: go).accessibilityIdentifier("tripChange")
                EmberButton(title: String(localized: "Change my trip")) { go() }
                if !Pro.shared.works { Text(TripRules.line).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trips.left") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .onAppear { typing = true }
        .onChange(of: sentence) { _, s in TripDesk.shared.changes[trip] = s }
    }
}

/// On Passport, once a trip has sent them somewhere.
struct SentLine: View {
    let places: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: String(localized: "Good trips"))
            Text(places == 1 ? String(localized: "Your trips have sent you to one place.") : String(localized: "Your trips have sent you to \(places) places."))
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityIdentifier("passport.trips")
    }
}

/// The trip to come: its own map, and how long to go.
/// The tables they've booked, soonest first. Each opens its place, where the table can be changed or cancelled.
private struct ComingTables: View {
    @ObservedObject private var tables = Tables.shared
    var body: some View {
        let soon = Tables.isOn ? tables.all.filter { $0.ends > .now } : []
        if !soon.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your tables").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                ForEach(soon.prefix(3)) { t in
                    NavigationLink(value: Route.place(t.place)) { TableRow(table: t) }.buttonStyle(.plain)
                }
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("trips.tables")
        }
    }
}

/// One booked table: its picture, when, and the name.
struct TableRow: View {
    let table: BookedTable
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PlaceThumb(place: table.place, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(TableTalk.when(table)).font(Typo.caption).foregroundStyle(Ember.ink2)
                    Text(table.place.name).font(Typo.headline).foregroundStyle(Ember.ink)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                EmberChevron()
            }
            .frame(minHeight: 76)
            HStack(spacing: 16) { Color.clear.frame(width: 52, height: 0); Hairline() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct NextTripCard: View {
    let trip: BuiltTrip
    @StateObject private var scene = TripSceneModel()
    private var when: String {
        let n = TripDay(.now, .current).days(to: trip.first)
        return n < 0 ? String(localized: "You're there now") : n == 0 ? String(localized: "It starts today") : n == 1 ? String(localized: "It starts tomorrow") : String(localized: "\(n) days to go").lineStart
    }
    var body: some View {
        NavigationLink(value: Route.built(trip.id)) {
            VStack(alignment: .leading, spacing: 0) {
                TripScene(model: scene, onCard: true).frame(height: UIScreen.main.bounds.height < 700 ? 140 : 200)
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(when).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.mark)
                        Text(trip.title).typo(.title).foregroundStyle(Ember.ink)
                        Text(trip.dates).font(Typo.body).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    EmberChevron()
                }
                .padding(20)
            }
            .plate(Corner.shape(Corner.hero))
            .contentShape(Corner.shape(Corner.hero))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityIdentifier("trips.next")
        .contextMenu { MenuItems { TripActions(trip: trip) } }
        .task(id: trip.id) { scene.show(trip) }
    }
}
#endif
