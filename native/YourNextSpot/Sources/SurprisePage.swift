import SwiftUI
import MapKit
import CoreLocation

/// Where the door leads: the spot. Its picture to the very top of the screen, whether anybody you know has been, who vouches
/// for it, what to get, and how far it is and how long it's open. A line only shows when it's known.
struct SurprisePage: View {
    let pick: Surprise.Pick
    /// Straight in through the door: the picture starts as big as the screen and settles to the top.
    var through = false
    /// The door is open. Until then the page is made ready behind it.
    var open = true
    /// Everything that shows as the door opens is here: the photo or the street, how far it is and how long it's open.
    var onReady: () -> Void = {}
    var onGo: () -> Void
    var onOpen: () -> Void
    var onAnother: () -> Void

    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The picture is at the top, and the rows come up under it.
    @State private var settled = false
    /// Its name is on it.
    @State private var named = false
    /// The picture has arrived at the top and handed over to the one with the name on it.
    @State private var arrived = false
    /// No photo, so the street is at the top already: under the words, only how far and how long.
    @State private var street = false
    @State private var bar: CGFloat = 0
    @State private var words: CGFloat = 0
    @State private var dish: (name: String, line: String)?
    @State private var away: String?
    @State private var hours: String?
    @State private var drawn = false
    @State private var learned = false

    private var place: Place { pick.place }
    private static let cream = Ember.cream

    var body: some View {
        GeometryReader { g in
            let top = g.safeAreaInsets.top, full = g.size.height + top + g.safeAreaInsets.bottom
            let room = g.size.height + top - bar
            // The picture is a little under half the screen, and gives way before the map does.
            let below = words + 16 + Self.leastMap + footer + 24
            let hero = street ? max(240, room - words - 16 - footer - 24) : max(240, min(full * 0.45, room - below))
            let map = min(240, max(Self.leastMap, room - hero - words - 16 - footer - 24))
            ZStack(alignment: .top) {
                if through, !arrived {
                    RoomPicture(place: place).frame(width: g.size.width, height: settled ? hero : full).clipped()
                }
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            picture(hero, top: max(20, top))   // the clock's room, also while it's away
                            VStack(alignment: .leading, spacing: 0) { rows }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
                            if !street || footer > 0 { whereabouts(map).modifier(Rise(up: up, place: 2)).padding(.top, 16).padding(.bottom, 24) } else { Color.clear.frame(height: 24) }
                        }
                        .padding(.horizontal, Theme.margin)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    actions.modifier(Rise(up: up, place: 3))
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bar = $0 }
                }
                .padding(.bottom, g.safeAreaInsets.bottom)
                .frame(width: g.size.width, height: full)
            }
            .frame(width: g.size.width, height: full, alignment: .top)
            .ignoresSafeArea()
        }
        .task(id: open) { if open { await arrive() } }
        .task(id: place.id) { await learn(); learned = true }
        .onChange(of: learned && (through || drawn || !place.hasStreet), initial: true) { _, all in if all { onReady() } }
    }

    private var up: Bool { settled || !through }
    private static let leastMap: CGFloat = 120
    /// The line under the map: how far, and until when.
    private var footer: CGFloat { away == nil && hours == nil ? 0 : 46 }

    private func arrive() async {
        guard through, !arrived else { return }
        guard !reduceMotion else { settled = true; named = true; arrived = true; return }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { settled = true }
        try? await Task.sleep(for: .milliseconds(420))
        withAnimation(.easeOut(duration: 0.3)) { named = true }
        try? await Task.sleep(for: .milliseconds(380))
        arrived = true
    }

    // MARK: The picture

    private func picture(_ height: CGFloat, top: CGFloat) -> some View {
        Button(action: onOpen) {
            // Room at the top for the clock and the X.
            SpotHero(place: place, size: RoomPicture.size, detail: place.kindLine, topInset: top + 52, credited: true)
                .overlay(alignment: .top) {
                    // Over a photo, for the clock and the X. The street has its own.
                    if !street { LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom).frame(height: top + 60).allowsHitTesting(false) }
                }
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(HeavyPressStyle(shrink: false))
        .onPreferenceChange(StreetUp.self) { up in Task { @MainActor in withAnimation(Weight.fade) { street = up } } }
        .onPreferenceChange(StreetDrawn.self) { up in Task { @MainActor in drawn = up } }
        .accessibilityHint("Opens the full page")
        .padding(.horizontal, -Theme.margin)
        .opacity(named || !through ? 1 : 0)
    }

    // MARK: The words

    /// The thing to know first: nobody you know has been, or who has.
    private var headline: String {
        if pick.familiar { return pick.reason }
        return pick.unseen ? String(localized: "Nobody you know has been") : String(localized: "New to you")
    }

    @ViewBuilder private var rows: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline).font(Typo.headline).foregroundStyle(Self.cream)
            if !pick.familiar { Text(pick.reason).font(Typo.secondary).foregroundStyle(Self.cream.opacity(0.75)) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("surprise.headline")
        .padding(.top, 16)
        .modifier(Rise(up: up, place: 0))
        if let dish {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(Self.cream.opacity(0.13)).frame(height: 1).padding(.vertical, 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Get the \(dish.name)").font(Typo.headline).foregroundStyle(Self.cream)
                    Text(dish.line).font(Typo.secondary).foregroundStyle(Self.cream.opacity(0.75))
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Rise(up: up, place: 1))
            .transition(.opacity)
        }
        if Pro.shared.wasLastFree(place) || Pro.shared.willBeLastFree(place) {
            Text("That was your last free pick this month.").font(Typo.secondary).foregroundStyle(Self.cream.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                .modifier(Rise(up: up, place: 1))
        }
    }

    // MARK: Where it is

    private func whereabouts(_ height: CGFloat) -> some View {
        Button(action: onGo) {
            VStack(spacing: 0) {
                if !street {
                ZStack {
                    Ember.nightCard
                        Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 700, longitudinalMeters: 700)), interactionModes: []) {
                            Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) { StandingPin(face: .been(place.experience), size: 40) }
                                .annotationTitles(.hidden)
                        }
                        .mapStyle(.standard(pointsOfInterest: .excludingAll))
                }
                .frame(height: height)
                }
                if away != nil || hours != nil {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { facts(spread: true) }
                        VStack(alignment: .leading, spacing: 4) { facts(spread: false) }
                    }
                    .font(Typo.secondary.weight(.semibold)).foregroundStyle(Self.cream)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ember.nightCard)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(HeavyPressStyle(shrink: false))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([String(localized: "Map"), away, hours].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Directions in Maps")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onGo() }
        .accessibilityIdentifier("surprise.map")
    }

    @ViewBuilder private func facts(spread: Bool) -> some View {
        if let away { Text(away) }
        if spread, away != nil { Spacer(minLength: 0) }
        if let hours { Text(hours) }
    }

    /// What takes a moment to find out: the dish, how far it is, and until when it's open.
    private func learn() async {
        if pick.familiar {
            if let d = await FriendDishes.at(place, visits: FriendVisit.stillLoved(store.friendVisits)).first { show(d.name, d.line) }
        } else if let s = pick.signature?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            show(s, String(localized: "What it's known for"))
        }
        async let far: Void = howFar()
        async let open: Void = howLong()
        _ = await (far, open)
    }
    private func show(_ name: String, _ line: String) { withAnimation(Weight.fade) { dish = (name, line) } }

    private func howFar() async {
        // From where you are, never from the middle of town: with no fix there's no telling, so nothing is said.
        let me: CLLocation
        if AppConfig.demo { me = await TotalSurprise.here(store) } else {
            guard let c = await Here.shared.coordinate(ask: false) else { return }
            me = CLLocation(latitude: c.latitude, longitude: c.longitude)
        }
        let metres = me.distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
        guard metres < 60_000 else { return }
        let drive = metres > 1500
        let mins = await Surprise.minutes(from: me, to: place, by: drive ? .automobile : .walking) ?? metres / (drive ? 350 : 65)
        let n = max(1, Int(mins.rounded()))
        withAnimation(Weight.fade) { away = drive ? String(localized: "About \(n) min by car") : String(localized: "About \(n) min on foot") }
    }

    private func howLong() async {
        guard let raw = await PlaceInfoStore.shared.info(for: place)?.hours, let week = OpeningHours(raw),
              let zone = await CityClock.known(place), let now = week.status(in: zone) else { return }
        withAnimation(Weight.fade) { hours = now.text }
    }

    // MARK: What to do about it

    private var actions: some View {
        let saved = store.wantToGo.contains(place)
        return VStack(spacing: 12) {
            Button(action: onGo) {
                Label("Go", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityHint("Directions in Maps")
            .accessibilityIdentifier("surprise.go")
            HStack(spacing: 12) {
                Button { store.setHitList(place, on: !saved) } label: {
                    Label("Hit list", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .contentTransition(.opacity)
                }
                .buttonStyle(HeavyPressStyle())
                .accessibilityLabel(saved ? "On your Hit list" : "Add to Hit list")
                .accessibilityIdentifier("surprise.save")
                Button(action: onAnother) {
                    Label("Another", systemImage: "arrow.clockwise")
                        .font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(HeavyPressStyle())
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 12).padding(.bottom, 8)
        .background(Ember.night)
    }
}

/// One of the page's rows, coming up into place after the picture, each a beat behind the last.
private struct Rise: ViewModifier {
    let up: Bool
    let place: Int
    func body(content: Content) -> some View {
        content.opacity(up ? 1 : 0).offset(y: up ? 0 : 24)
            .animation(.easeOut(duration: 0.42).delay(0.25 + Double(place) * 0.06), value: up)
    }
}
