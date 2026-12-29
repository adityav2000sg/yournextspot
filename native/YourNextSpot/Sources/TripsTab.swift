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
        // Both pages are nearly black in dark: without its edge you'd only see an empty screen.
        .overlay { Opening(t: open).stroke(Theme.primary, lineWidth: 2).opacity(1 - open).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
        .background { if open < 1 { AskShapeView.ground.ignoresSafeArea() } }
        .onChange(of: desk.arrivals, initial: true) { _, n in
            guard n > 0 else { return }
            path = NavigationPath()
            guard !still else { open = 1; return }
            open = 0
            // Fast off the mark: the first frame already shows it.
            withAnimation(.timingCurve(0.16, 0.6, 0.3, 1, duration: 0.7)) { open = 1 }
        }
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
    @State private var sentence = ""
    @FocusState private var typing: Bool

    /// The trip the field is about, when there's one still to come.
    private var next: BuiltTrip? { built.next }
    private var others: [BuiltTrip] { built.all.filter { $0.id != next?.id }.sorted { $0.first > $1.first } }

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
                Text("Trips").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trips.title")
                if let t = next {
                    NextTripCard(trip: t)
                    VStack(alignment: .leading, spacing: 16) {
                        EmberTitle(title: pro.active ? String(localized: "Going somewhere?") : String(localized: "Change of plan?"))
                        say(pro.active ? String(localized: "I'm going to Italy next week. Make me a food trip.") : String(localized: "Make it five days, or start a day later."),
                            pro.active ? String(localized: "Plan my trip") : String(localized: "Change my trip"))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 24) {
                        TripGlobe(isOn: isOn && !typing)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Going somewhere?").typo(.title).foregroundStyle(Ember.ink)
                            Text("Say where and when. Chili plans where to eat and drink each day, with a vote behind every place.").font(Typo.body).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        say(String(localized: "I'm going to Italy next week. Make me a food trip."), String(localized: "Plan my trip"))
                    }
                }
                if !others.isEmpty || !trips.plans.isEmpty { list }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
    }

    private func say(_ hint: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                // The field's own placeholder cuts itself short at big text sizes. This one wraps.
                if sentence.isEmpty { Text(hint).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
                TextField("", text: $sentence, axis: .vertical)
                    .font(Typo.body).foregroundStyle(Ember.ink).lineLimit(1...5).focused($typing)
                    .submitLabel(.go).accessibilityLabel(hint)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .onChange(of: sentence) { _, s in if s.contains("\n") { sentence = s.replacingOccurrences(of: "\n", with: ""); make() } }
            .padding(16).frame(minHeight: 84, alignment: .topLeading)
            .glass(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .contentShape(Rectangle()).onTapGesture { typing = true }
            .accessibilityIdentifier("tripSentence")
            EmberButton(title: title) { make() }
            if !pro.active { Text(rule).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trips.rule") }
        }
    }
    private var rule: String {
        guard let c = TripRules.mine else { return String(localized: "Your first trip is free, and you can change it as often as you like.") }
        return String(localized: "Your free trip is \(TripWords.country(c)). Change it as often as you like. Anywhere else comes with Chili Pro.")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: next == nil ? String(localized: "Your trips") : String(localized: "Your other trips"))
            ForEach(others) { t in
                row(t.title, "\(t.first.short) – \(t.last.short)", .built(t.id)) { built.remove(t.id) }
            }
            ForEach(trips.plans) { p in
                row(p.city.label, p.line, .trip(p.id)) { trips.remove(p.id) }
            }
        }
    }
    private func row(_ title: String, _ line: String, _ to: Route, remove: @escaping () -> Void) -> some View {
        NavigationLink(value: to) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                        Text(line).font(Typo.secondary).foregroundStyle(Ember.ink2)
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
        .contextMenu { Button("Remove trip", systemImage: "trash", role: .destructive) { withAnimation { remove() } } }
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
                TripScene(model: scene).frame(height: 200)
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(when).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link)
                        Text(trip.title).typo(.title).foregroundStyle(Ember.ink)
                        Text("\(trip.first.short) – \(trip.last.short)").font(Typo.body).foregroundStyle(Ember.ink2)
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
        .contextMenu { Button("Remove trip", systemImage: "trash", role: .destructive) { withAnimation { BuiltTrips.shared.remove(trip.id) } } }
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
    private static func at(_ lng: Double) -> MapCamera {
        MapCamera(centerCoordinate: .init(latitude: 18, longitude: (lng + 180).truncatingRemainder(dividingBy: 360) - 180), distance: 26_000_000)
    }
    var body: some View {
        Map(position: $camera, interactionModes: []) {
            ForEach(store.cities.prefix(30)) { c in
                Annotation("", coordinate: c.center, anchor: .center) {
                    Circle().fill(Theme.primary).frame(width: 10, height: 10).overlay(Circle().stroke(.white, lineWidth: 2))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .frame(height: UIScreen.main.bounds.height < 700 ? 160 : 260)
        .clipShape(Corner.shape(Corner.hero))
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: isOn && phase == .active) {
            guard isOn, phase == .active, !still else { return }
            while !Task.isCancelled {
                turned += 30
                withAnimation(.linear(duration: 9)) { camera = .camera(Self.at(turned)) }
                try? await Task.sleep(for: .seconds(9))
            }
        }
    }
}
#endif
