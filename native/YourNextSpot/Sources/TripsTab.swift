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
    @State private var path = NavigationPath()
    /// Made for the first time by a trip out of Ask: closed from its very first frame.
    @State private var open: CGFloat = TripDesk.shared.arrivals > 0 ? 0 : 1
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        NavigationStack(path: $path) {
            TripsView(isOn: isOn && path.isEmpty && desk.order == nil)
                .toolbarVisibility(.hidden, for: .navigationBar)
                .appDestinations()
                .navigationDestination(item: $desk.order) { TripMakeView(order: $0).id($0.id) }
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
            path = NavigationPath()
            guard !still else { open = 1; return }
            open = 0
            // Fast off the mark: the first frame already shows it.
            withAnimation(.timingCurve(0.16, 0.6, 0.3, 1, duration: 0.7)) { open = 1 }
        }
        .onChange(of: desk.closes) { _, _ in path = NavigationPath() }
        .task(id: Session.shared.user?.id) { await TripRules.sync() }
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

    private func make() {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { typing = true; return }
        typing = false; sentence = ""
        // Free, everything said here is about the one trip. With Pro it's a new one, unless it says it changes something.
        desk.order = TripOrder(sentence: s, changes: !pro.active || TripRules.isChange(s) ? next?.id : nil, goes: next != nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Trips").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trips.title")
                    if let t = next {
                        NextTripCard(trip: t)
                        VStack(alignment: .leading, spacing: 12) {
                            EmberTitle(title: pro.active ? String(localized: "Going somewhere?") : String(localized: "Change of plan?"))
                            say(pro.active ? String(localized: "I'm going to Italy next week. Make me a food trip.") : String(localized: "Make it five days, or start a day later."),
                                pro.active ? String(localized: "Plan my trip") : String(localized: "Change my trip"))
                        }
                        .padding(.top, 4)
                    } else {
                        TripGlobe(isOn: isOn && !typing)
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
        .background(Theme.ground)
        // Nothing scrolls up under the clock.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.ground, ignoresSafeAreaEdges: .top) }
    }

    private func say(_ hint: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TripField(hint: hint, sentence: $sentence, typing: $typing, go: make).accessibilityIdentifier("tripSentence")
            EmberButton(title: title) { make() }
            if !pro.active { Text(rule).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trips.rule") }
        }
    }
    private var rule: String {
        guard let c = TripRules.mine else { return String(localized: "Your first trip is free, and you can change it as often as you like.") }
        return String(localized: "Your free trip is \(TripWords.country(c)). Change it as often as you like. Anywhere else comes with Chili Pro.")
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
                    row(p.city.label, p.line, .trip(p.id)) { Button("Remove city", systemImage: "trash", role: .destructive) { withAnimation { trips.remove(p.id) } } }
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
        .contextMenu { menu() }
    }
}

extension BuiltTrip {
    var isOver: Bool { last < TripDay(.now, .current) }
    /// "3 – 8 Mar", and the year once it isn't this one.
    var dates: String {
        let y = TripDay(.now, .current).y
        return first == last ? first.short + (last.y == y ? "" : " \(String(last.y))") : "\(first.short) – \(last.short)" + (last.y == y ? "" : " \(String(last.y))")
    }
    /// The plan as words, to send to whoever is coming along. Only the days that are open.
    func words(_ shows: (TripDayPlan) -> Bool) -> String {
        var out = ["\(title), \(dates)"]
        for d in days where shows(d) && !d.meals.isEmpty {
            out.append(([d.day.full] + d.meals.map { m in
                switch m.what { case .spot(let s): "\(TripWords.slot(m.slot, s.kind)): \(s.name)"; case .booked(_, let n, _): "\(TripWords.slot(m.slot, nil)): \(n)" }
            }).joined(separator: "\n"))
        }
        return (out + [String(localized: "Planned with Chili")]).joined(separator: "\n\n")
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
        }
    }
    private var delete: some View { Button("Delete trip", systemImage: "trash", role: .destructive) { gone(); withAnimation { built.remove(trip.id) } } }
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
            }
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
        return n < 0 ? String(localized: "You're there now") : n == 0 ? String(localized: "It starts today") : n == 1 ? String(localized: "It starts tomorrow") : String(localized: "\(n) days to go")
    }
    var body: some View {
        NavigationLink(value: Route.built(trip.id)) {
            VStack(alignment: .leading, spacing: 0) {
                TripScene(model: scene).frame(height: UIScreen.main.bounds.height < 700 ? 140 : 200)
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(when).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link)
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
        .contextMenu { TripActions(trip: trip) }
        .task(id: trip.id) { scene.show(trip) }
    }
}

/// The world turning slowly, with the cities you've eaten in on it. Only ever yours: none yet, none shown.
private struct TripGlobe: View {
    var isOn: Bool
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @State private var camera: MapCameraPosition = .camera(TripGlobe.at(40))
    @State private var turned = 40.0
    /// Built the first time it's looked at. A trip out of Ask opens this tab with the globe behind it, and a map takes half a second.
    @State private var seen = false
    private static func at(_ lng: Double) -> MapCamera {
        MapCamera(centerCoordinate: .init(latitude: 18, longitude: (lng + 180).truncatingRemainder(dividingBy: 360) - 180), distance: (Launch.value("-globeKm").flatMap(Double.init) ?? 26_000) * 1000)
    }
    var body: some View {
        ZStack { if seen { globe.transition(.opacity) } else { Theme.ground } }
        .frame(height: UIScreen.main.bounds.height < 700 ? 128 : 260)
        .clipShape(Corner.shape(Corner.hero))
        .allowsHitTesting(false).accessibilityHidden(true)
        .onChange(of: isOn, initial: true) { _, on in if on { seen = true } }
        .task(id: isOn && phase == .active) {
            guard isOn, phase == .active, !still else { return }
            while !Task.isCancelled {
                turned += 30
                withAnimation(.linear(duration: 9)) { camera = .camera(Self.at(turned)) }
                try? await Task.sleep(for: .seconds(9))
            }
        }
    }
    /// A map this low won't show the whole world: it's laid out bigger and made smaller.
    private var by: CGFloat { Launch.value("-globeBy").flatMap(Double.init).map { CGFloat($0) } ?? 2.5 }
    private var globe: some View {
        GeometryReader { g in
            map.frame(width: g.size.width * by, height: g.size.height * by).scaleEffect(1 / by).frame(width: g.size.width, height: g.size.height)
        }
    }
    private var map: some View {
        Map(position: $camera, interactionModes: []) {
            ForEach(store.cities.prefix(30)) { c in
                Annotation("", coordinate: c.center, anchor: .center) {
                    Circle().fill(Theme.primary).frame(width: 8 * by, height: 8 * by).overlay(Circle().stroke(.white, lineWidth: 1.5 * by))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
    }
}
#endif
