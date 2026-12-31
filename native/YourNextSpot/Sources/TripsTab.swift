#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - Trips: a tab of its own
//
// Nothing planned: a turning globe with your cities on it, and one place to say where and when. A trip planned: that trip,
// big, and a way to change it. Ask makes them too: its shape falls into this tab and the page opens out of it.

struct TripsTab: View {
    var isOn: Bool
    @ObservedObject private var desk = TripDesk.shared
    /// The trip being made is a page in here like any other, so a place opened from it lies on top of it.
    @State private var path = TripsTab.start(TripDesk.shared.order)
    @State private var making = TripDesk.shared.order?.id
    /// Made for the first time by a trip out of Ask: closed from its very first frame.
    @State private var open: CGFloat = TripDesk.shared.arrivals > 0 ? 0 : 1
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        NavigationStack(path: $path) {
            TripsView(isOn: isOn && path.isEmpty && desk.order == nil)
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
    var isOn = true
    @EnvironmentObject private var session: Session
    @ObservedObject private var trips = TripPlans.shared
    @ObservedObject private var built = BuiltTrips.shared
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var desk = TripDesk.shared
    @EnvironmentObject private var store: Store
    @State private var sentence = ""
    @FocusState private var typing: Bool
    @State private var allComing = false
    @State private var allFinished = false

    /// The trip the field is about, when there's one still to come.
    private var next: BuiltTrip? { built.next }
    /// With nothing planned, the cities they've eaten in the most, each a tap from their spots there.
    private var been: [(city: City, spots: Int)] {
        guard next == nil else { return [] }
        let spots = Dictionary(grouping: store.visits, by: \.place.cityKey)
        return store.cities.compactMap { c in
            guard !c.id.isEmpty, c.id != Facts.nowhere, let vs = spots[c.id] else { return nil }
            return (c, Set(vs.map { Outlet.key($0.place) }).count)
        }
    }

    private func make() {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { typing = true; return }
        typing = false; sentence = ""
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
                    if let t = next {
                        NextTripCard(trip: t)
                        VStack(alignment: .leading, spacing: 12) {
                            EmberTitle(title: pro.works ? String(localized: "Going somewhere?") : String(localized: "Change of plan?"))
                            say(pro.works ? String(localized: "I'm going to Italy next week. Make me a food trip.") : String(localized: "Make it five days, or start a day later."),
                                pro.works ? String(localized: "Plan my trip") : String(localized: "Change my trip"))
                        }
                        .padding(.top, 4)
                    } else {
                        TripGlobe(isOn: isOn && !typing, isAlone: been.isEmpty && built.finished.isEmpty && built.cancelled.isEmpty && trips.plans.isEmpty)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Going somewhere?").typo(.title).foregroundStyle(Ember.ink)
                            Text("Say where and when. Chili plans where to eat and drink each day, with a vote behind every place.").font(Typo.body).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        say(String(localized: "I'm going to Italy next week. Make me a food trip."), String(localized: "Plan my trip"))
                    }
                }
                list
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .scrollDismissesKeyboard(.interactively)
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
            TripField(hint: hint, sentence: $sentence, typing: $typing, go: make).accessibilityIdentifier("tripSentence")
            EmberButton(title: title) { make() }
                .padding(.bottom, 12).id("trips.go").padding(.bottom, -12)
            if !pro.works { Text(TripRules.line).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trips.rule") }
        }
    }
    // MARK: The rest of them, by what they are: still to come, been to, called off

    @ViewBuilder private var list: some View {
        let coming = Array(built.coming.dropFirst()), finished = built.finished, off = built.cancelled
        if let t = next, let d = t.upNext { TripDayAhead(trip: t, day: d) }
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
        let mine = been
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "Your cities"))
                ForEach(mine.prefix(5), id: \.city.id) { b in
                    link(MySpotsView.cityShown(b.city.name), String(localized: "\(b.spots) spots"), .spotsIn(SpotsScope(kind: nil, city: b.city.id))).accessibilityIdentifier("trips.city")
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

/// The next trip's first day (or today, once they're there), under the trip itself: where they're eating, a tap away.
private struct TripDayAhead: View {
    let trip: BuiltTrip
    let day: TripDayPlan
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: day.day == TripDay(.now, .current) ? String(localized: "Today") : day.day.heading)
            ForEach(day.meals.filter { $0.spot != nil }) { m in
                if let s = m.spot {
                    NavigationLink(value: Route.place(place(s, m.city))) {
                        VStack(spacing: 0) {
                            HStack(spacing: 16) {
                                TripFace(spot: s)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(TripWords.when(m)).font(Typo.caption).foregroundStyle(Ember.ink2)
                                    Text(s.name).font(Typo.headline).foregroundStyle(Ember.ink)
                                }
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                EmberChevron()
                            }
                            .frame(minHeight: 76)
                            Hairline()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("trips.ahead")
    }
    private func place(_ s: TripSpot, _ c: TripCity) -> Place {
        let e = Experience(rawValue: s.kind) ?? .restaurant
        return Place(id: s.id, name: s.name, experience: e, cuisine: e.single, area: "", lat: s.lat, lng: s.lng, city: c.name, country: c.country)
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
        .onChange(of: sentence) { _, s in if s.contains("\n") { sentence = s.replacingOccurrences(of: "\n", with: ""); go() } }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .contentShape(Rectangle()).onTapGesture { typing.wrappedValue = true }
    }
}

/// "What's changing?", over the page of the trip it's about.
struct TripChangeSheet: View {
    var done: (String) -> Void
    @State private var sentence = ""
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

/// The world turning slowly, with the cities you've eaten in on it. Only ever yours: none yet, none shown.
/// Drawn here from the outlines on the phone: Apple's map lies flat at this size.
private struct TripGlobe: View {
    var isOn: Bool
    /// Nothing under it but the field: on a tall phone it takes the room that's left.
    var isAlone: Bool
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @State private var world: GlobeLand?
    /// How far it had turned when it last stopped, and since when it's been turning.
    @State private var turned = 0.0
    @State private var since: Date?

    /// With no spots the store answers "Anywhere", which is nowhere on a globe.
    private var cities: [City] { store.cities.filter { !$0.id.isEmpty } }
    private var isTurning: Bool { isOn && phase == .active && !still && world != nil }
    private func angle(_ now: Date) -> Double { turned + (since.map { now.timeIntervalSince($0) * 5 } ?? 0) }

    var body: some View {
        // It starts over the city they eat in most.
        let from = cities.first?.center.longitude ?? 40
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isTurning)) { t in
            Canvas { g, size in draw(&g, size, from - angle(t.date)) }
        }
        .frame(height: UIScreen.main.bounds.height < 700 ? 128 : !isAlone ? 260 : min(360, max(260, UIScreen.main.bounds.height - 600)))
        .frame(maxWidth: .infinity)
        .opacity(world == nil ? 0 : 1)
        .animation(Weight.fade, value: world == nil)
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: isOn) { if isOn, world == nil { world = await GlobeLand.shared.value } }
        .onChange(of: isTurning, initial: true) { _, on in
            if on { since = .now } else { turned = angle(.now); since = nil }
        }
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ middle: Double) {
        guard let world else { return }
        let r = min(size.width, size.height) / 2 - 1, c = CGPoint(x: size.width / 2, y: size.height / 2)
        let eye = GlobeEye(lat: 20, lng: middle)
        let ball = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        g.fill(ball, with: .color(Ember.wash))
        var land = Path()
        for ring in world.rings {
            let p = ring.map { eye.see($0) }
            guard p.contains(where: { $0.z > 0 }) else { continue }
            // What has gone round the back is laid along the edge.
            land.addLines(p.map { q in
                let k = q.z > 0 ? 1 : 1 / max(hypot(q.x, q.y), 0.0001)
                return CGPoint(x: c.x + q.x * k * r, y: c.y - q.y * k * r)
            })
            land.closeSubpath()
        }
        g.fill(land, with: .color(Ember.deckB))
        g.stroke(land, with: .color(Ember.char), lineWidth: 0.5)
        g.stroke(ball, with: .color(Ember.ember), lineWidth: 1.5)
        for city in cities.prefix(30) {
            let q = eye.see(GlobeLand.point(lat: city.center.latitude, lng: city.center.longitude))
            guard q.z > 0.05 else { continue }
            // Smaller as it nears the edge, so it never pops in or out.
            let d = 4 * min(1, 0.3 + q.z * 2), at = CGRect(x: c.x + q.x * r - d, y: c.y - q.y * r - d, width: d * 2, height: d * 2)
            g.fill(Path(ellipseIn: at), with: .color(Ember.ember))
            g.stroke(Path(ellipseIn: at), with: .color(Ember.cream), lineWidth: 1.5)
        }
    }
}

/// Every country as points on a ball, thinned to what a globe this small can show.
struct GlobeLand: Sendable {
    let rings: [[SIMD3<Double>]]
    static let shared = Task.detached(priority: .userInitiated) {
        GlobeLand(Bundle.main.url(forResource: "outlines", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: [[Int]]].self, from: $0) } ?? [:])
    }
    init(_ all: [String: [[Int]]]) {
        rings = all.sorted { $0.key < $1.key }.flatMap(\.value).compactMap { r in
            var kept: [(x: Double, y: Double)] = []
            for i in stride(from: 0, to: r.count - 1, by: 2) {
                let p = (x: Double(r[i]) / 1000, y: Double(r[i + 1]) / 1000)
                if let l = kept.last, hypot((p.x - l.x) * cos(p.y * .pi / 180), p.y - l.y) < 0.8 { continue }
                kept.append(p)
            }
            return kept.count < 4 ? nil : kept.map { Self.point(lat: $0.y, lng: $0.x) }
        }
    }
    static func point(lat: Double, lng: Double) -> SIMD3<Double> {
        let a = lat * .pi / 180, o = lng * .pi / 180
        return [cos(a) * sin(o), sin(a), cos(a) * cos(o)]
    }
}

/// Looking straight at one point of the ball: x to the right, y up, z towards you.
struct GlobeEye {
    private let sinLat: Double, cosLat: Double, sinLng: Double, cosLng: Double
    init(lat: Double, lng: Double) { sinLat = sin(lat * .pi / 180); cosLat = cos(lat * .pi / 180); sinLng = sin(lng * .pi / 180); cosLng = cos(lng * .pi / 180) }
    func see(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let x = p.x * cosLng - p.z * sinLng, z = p.x * sinLng + p.z * cosLng
        return [x, p.y * cosLat - z * sinLat, p.y * sinLat + z * cosLat]
    }
}
#endif
