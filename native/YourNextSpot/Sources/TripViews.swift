import SwiftUI
import MapKit

#if !APPCLIP
// MARK: - Making a trip: one thing asked at a time, then the build, then the days

extension TripDay {
    /// Noon in UTC, and every label below is written in UTC, so a day never slips.
    private var label: Date { at(12, TimeZone(identifier: "UTC")!) }
    private func say(_ f: Date.FormatStyle) -> String { var f = f; f.timeZone = TimeZone(identifier: "UTC")!; return label.formatted(f) }
    var short: String { say(.dateTime.day().month(.abbreviated)) }
    var chip: String { say(.dateTime.weekday(.abbreviated).day()) }
    var weekdayName: String { say(.dateTime.weekday(.wide)) }
    /// "January 2027", standing alone.
    var monthName: String { say(.dateTime.month(.wide).year()).lineStart }
    var full: String { say(.dateTime.weekday(.wide).day().month(.wide)) }
    /// "3–8 Mar", with the year when it isn't this one.
    func through(_ last: TripDay) -> String {
        let y = TripDay(.now, .current).y
        let style = Date.IntervalFormatStyle(calendar: Calendar(identifier: .gregorian), timeZone: .current).day().month(.abbreviated)
        return (last.y == y && self.y == y ? style : style.year()).format(at(12, .current)..<last.at(12, .current))
    }
    /// A line of its own. Spanish, Portuguese and Polish write days with a small letter, but not at the start of one.
    var heading: String { full.lineStart }
}

extension String {
    var lineStart: String { prefix(1).uppercased() + dropFirst() }
}

/// Only when it's taking a while. Most sentences are read at once, and then it would only flash.
private struct LateSpinner: View {
    @State private var late = false
    var body: some View {
        ZStack { Color.clear; if late { ProgressView().transition(.opacity) } }
            .task { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { withAnimation(Weight.fade) { late = true } } }
    }
}

struct TripMakeView: View {
    let order: TripOrder
    @ObservedObject private var pro = Pro.shared
    @EnvironmentObject private var session: Session
    @State private var offering = false
    @State private var calendarAsk: ProAsk?
    @Environment(\.dismiss) private var dismiss
    @StateObject private var maker = TripMaker()
    @State private var picking = false
    @State private var picked = Set<TripDay>()
    @State private var asking = false
    /// The days have taken the map's place.
    @State private var there = false
    var body: some View {
        ZStack {
            if !Switches.trips.isOn {
                ScrollView {
                    ask(String(localized: "Planning trips is off for now."), String(localized: "We're fixing something. Trips you've already made are still here.")) { EmptyView() }
                        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48).readableColumn()
                }
            } else if maker.needsAccount {
                ScrollView {
                    ask(String(localized: "Sign in first."), String(localized: "Picks come from your friends and everyone on Chili.")) { SignInButtons() }
                        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48).readableColumn()
                }
                .transition(.opacity)
            } else if maker.step == .building || maker.step == .done || (maker.step == .reading && maker.early) {
                TripBuildView(maker: maker, scene: maker.scene, solid: there).transition(.opacity)
            } else {
                ScrollView { question.padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48).readableColumn() }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        // Always in reach, however much there is above it.
                        if maker.step == .ready { EmberButton(title: String(localized: "Build my trip")) { maker.build() }.padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8).readableColumn().bottomGround() }
                    }
                    .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: maker.step)
        .animation(Weight.fade, value: maker.needsAccount)
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        // The days never run under the back button; the map does.
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(mapping ? .hidden : .visible, for: .navigationBar)
        .onAppear { if Switches.trips.isOn, maker.step == .reading, !maker.started { maker.start(order) } }
        // Back stops it. Another tab doesn't: it's still being built when they return.
        .onDisappear { if TripDesk.shared.order?.id != order.id, maker.trip == nil { maker.stop() } }
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .trip) }
        .proAsk($calendarAsk, then: { Task { await maker.unlocked() } })
        .onChange(of: pro.active) { _, on in if on { Task { await maker.carryOn() } } }
        .onChange(of: session.user?.id) { _, id in if id != nil { maker.signedIn() } }
        .onChange(of: maker.step) { _, s in
            asking = s == .calendar
            there = false
            // The bar turns solid once the map has faded: sooner, it cuts a dark strip off its top.
            if s == .done { Task { try? await Task.sleep(for: .seconds(0.5)); if maker.step == .done { there = true } } }
            if case .nights(let d) = s { picked = Set(d) }
        }
        .sheet(isPresented: $picking) { CityPicker(title: String(localized: "Where to?"), current: nil) { c in await pick(c) } }
        .sheet(isPresented: $asking, onDismiss: { if maker.step == .calendar { Task { await maker.useCalendar(false) } } }) {
            TripCalendarSheet(dated: maker.saidWhen) { yes in asking = false; await maker.useCalendar(yes) }
        }
    }

    private var mapping: Bool { !maker.needsAccount && (maker.step == .building || (maker.step == .done && !there) || (maker.step == .reading && maker.early)) }

    private func pick(_ c: HereCity) async {
        if case .nights = maker.step { await maker.answer(picked.sorted(), TripCity(name: c.name, country: c.country.uppercased(), lat: c.lat, lng: c.lng)) } else { await maker.place(c) }
    }

    @ViewBuilder private var question: some View {
        switch maker.step {
        case .reading, .calendar, .building, .done:
            LateSpinner().frame(maxWidth: .infinity, minHeight: 320).accessibilityLabel("Reading your trip")
        case .pro:
            let mine = TripWords.country(TripRules.mine ?? ""), there = TripWords.country(maker.country ?? "")
            let again = TripRules.mine == maker.country
            ask(again ? String(localized: "You've already changed this trip") : String(localized: "Your free trip is \(mine)."),
                again ? String(localized: "Your plan stays as it is. With Chili Pro, change it as often as you like.") : String(localized: "It stays yours. \(there) comes with Chili Pro.")) {
                VStack(spacing: 8) {
                    EmberButton(title: again ? String(localized: "Change it with Pro") : String(localized: "See Chili Pro")) { offering = true }
                    TextLink(title: String(localized: "Not now"), chevron: false) { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        case .place:
            TripPlaceQuestion(sentence: maker.said?.sentence ?? "", go: maker.again) { picking = true }
        case .which:
            ask(String(localized: "Which trip?"), String(localized: "Your calendar has more than one.")) {
                rows(maker.choices.map { t in (t.cities.map(\.shown).formatted(.list(type: .and)), TripWords.span(t.first, t.last), { await maker.choose(t) }) }
                     + [(String(localized: "Another one"), String(localized: "I'll pick the dates"), { await maker.choose(nil) })])
            }
        case .yours:
            if let t = maker.found, let r = t.rides.first(where: \.maybeNotYours) {
                ask(String(localized: "Is this your flight?"), String(localized: "\(r.to.shown), \(TripDay(r.leaves, r.from?.zone ?? .current).full)")) {
                    VStack(spacing: 12) {
                        EmberButton(title: String(localized: "Yes, it's mine")) { Task { await maker.mine(true) } }
                        GlassButton(title: String(localized: "No, someone else's"), height: 52, wide: true) { Task { await maker.mine(false) } }
                    }
                }
            }
        case .dates:
            let back = maker.found != nil && maker.fromCalendar
            ask(back ? String(localized: "When do you leave?") : String(localized: "When are you there?"),
                back ? String(localized: "Your calendar has the way there, on \(maker.found!.first.full), and nothing after.") : nil) {
                VStack(spacing: 0) {
                    if !back { DatePicker("First day", selection: $maker.first, in: Date.now..., displayedComponents: .date).frame(minHeight: 56); Hairline() }
                    DatePicker("Last day", selection: $maker.last, in: maker.first..., displayedComponents: .date).frame(minHeight: 56)
                }
                .font(Typo.body).foregroundStyle(Ember.ink).tint(Ember.ember)
                EmberButton(title: String(localized: "Continue")) { Task { await maker.setDates() } }
                if maker.locked {
                    Button { calendarAsk = .calendar(trip: true, other: String(localized: "I'll pick the dates")) } label: {
                        HStack(spacing: 12) {
                            Text("Your calendar could fill this in.").font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading)
                            ProPill()
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("trip.calendar.pro")
                }
                if maker.refused {
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: {
                        Text("Your calendar could fill this in. Allow it in Settings.").font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
            }
        case .nights(let days):
            ask(where_(days), maker.fromCalendar ? String(localized: "Your calendar doesn't say.") : nil) {
                if days.count > 1 {
                    // Not all in one place: leave some out, and they're asked about next.
                    FlowLayout(spacing: 8) {
                        ForEach(days, id: \.self) { d in
                            Button { if picked.contains(d) { if picked.count > 1 { picked.remove(d) } } else { picked.insert(d) } } label: { Chip(text: d.chip, selected: picked.contains(d)) }.buttonStyle(.plain)
                        }
                    }
                }
                rows(maker.offers.map { c in (c.shown, nil, { await maker.answer(days.filter(picked.contains), c) }) } + [(String(localized: "Somewhere else"), nil, { picking = true })])
            }
        case .ready:
            ask(maker.fromCalendar ? String(localized: "Here's your trip.") : String(localized: "Is this right?"), maker.fromCalendar ? String(localized: "From the calendar on your phone.") : nil) { TripReady(maker: maker) }
        }
    }

    private func ask<C: View>(_ title: String, _ line: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                if let line { Text(line).font(Typo.body).foregroundStyle(Ember.ink2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func rows(_ r: [(String, String?, () async -> Void)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(r.enumerated()), id: \.offset) { _, x in
                Button { Task { await x.2() } } label: {
                    VStack(spacing: 0) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(x.0).font(Typo.headline).foregroundStyle(Ember.ink)
                                if let s = x.1 { Text(s).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 8); EmberChevron()
                        }
                        .frame(minHeight: 56)
                        Hairline()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
    private func where_(_ d: [TripDay]) -> String {
        guard d.count > 3, let a = d.first, let b = d.last else { return String(localized: "Where are you on \(d.map(\.weekdayName).formatted(.list(type: .and)))?") }
        return String(localized: "Where are you from \(a.short) to \(b.short)?")
    }
}

/// No city found in what they wrote: their own words, ready to put right, and a list to choose from.
private struct TripPlaceQuestion: View {
    @State var sentence: String
    let go: (String) -> Void
    let pick: () -> Void
    @FocusState private var typing: Bool
    private func plan() {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { typing = true } else { typing = false; go(s) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Which city?").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Text("Chili couldn't tell from what you wrote. Change it here, or pick the city.").font(Typo.body).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            TripField(hint: String(localized: "I'm going to Italy next week. Make me a food trip."), sentence: $sentence, typing: $typing, go: plan).accessibilityIdentifier("trip.said")
            VStack(spacing: 12) {
                EmberButton(title: String(localized: "Plan my trip")) { plan() }
                GlassButton(title: String(localized: "Pick a city"), height: 52, wide: true) { pick() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The one time the calendar is asked for: while planning, never in setup.
private struct TripCalendarSheet: View {
    /// They've said when already: then it's only about what's booked.
    var dated = false
    var done: (Bool) async -> Void
    @Environment(\.dynamicTypeSize) private var size
    @State private var tall: CGFloat = 300
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(dated ? "Anything booked already?" : "Look for bookings in your calendar").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text("Chili looks for flights, hotels and tables you've already booked. Your calendar stays on your phone.").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    EmberButton(title: String(localized: "Use my calendar")) { Task { await done(true) } }
                    TextLink(title: dated ? String(localized: "Not now") : String(localized: "I'll pick the dates"), chevron: false) { Task { await done(false) } }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
            // As tall as its words, which run longer in some languages.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = max(300, $0) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
        .presentationDetents(size.isAccessibilitySize ? [.large] : size > .xLarge ? [.medium, .large] : [.height(tall), .large])
        .presentationDragIndicator(.visible)
    }
}

enum TripWords {
    static func country(_ c: String) -> String { Locale.current.localizedString(forRegionCode: c) ?? c }
    private static let adjective = ["IT": "Italian", "JP": "Japanese", "FR": "French", "ES": "Spanish", "PT": "Portuguese", "GR": "Greek", "TR": "Turkish", "MX": "Mexican", "IN": "Indian", "TH": "Thai", "VN": "Vietnamese", "KR": "Korean", "CN": "Chinese", "LB": "Lebanese", "MA": "Moroccan", "PE": "Peruvian"]
    /// How much of a country's food they know, in real numbers. Nothing logged: nothing said.
    static func taste(_ t: TripTaste, country c: String) -> (title: String, line: String)? {
        let food = adjective[c].map { a in let t = loc(a); return t == a ? a : t.lowercased() }, cities = t.cities.prefix(3).map { $0 }.formatted(.list(type: .and)), dishes = t.dishes.prefix(2).map { $0.lowercased() }.formatted(.list(type: .and))
        let spots = t.count == 1 ? (cities.isEmpty ? String(localized: "One spot.") : String(localized: "One spot, in \(cities).")) : cities.isEmpty ? String(localized: "\(t.count) spots.") : String(localized: "\(t.count) spots in \(cities).")
        switch t.level {
        case .none: return nil
        case .deep:
            return (c == "IT" ? String(localized: "You've been to a lot of Italian places.") : food.map { String(localized: "You know your \($0) food inside out.") } ?? String(localized: "You know this food inside out."),
                    spots + " " + String(localized: "So we'll pick places that locals go to."))
        case .some:
            return (food.map { String(localized: "You know your \($0) food.") } ?? String(localized: "You know this food."), spots + (dishes.isEmpty ? "" : " " + String(localized: "You love the \(dishes).")))
        case .taste:
            return (food.map { String(localized: "You've eaten \($0) before.") } ?? String(localized: "You've eaten this before."), spots + (dishes.isEmpty ? "" : " " + String(localized: "You loved the \(dishes).")))
        }
    }
    static func slot(_ s: TripSlot, _ kind: String?) -> String {
        switch s {
        case .morning, .afternoon: String(localized: "Coffee")
        case .lunch: String(localized: "Lunch")
        case .evening: kind == "bar" ? String(localized: "Drinks") : String(localized: "Dinner")
        case .late: String(localized: "Drinks")
        }
    }
    static func time(_ d: Date, _ c: TripCity?) -> String { var f = Date.FormatStyle.dateTime.hour().minute(); f.timeZone = c?.zone ?? .current; return d.formatted(f) }
    /// "Coffee, 9:30 AM". Trips from before there were times say only what it is.
    static func when(_ m: TripMeal) -> String {
        let s = slot(m.slot, m.spot?.kind)
        return m.at.map { "\(s), \(time($0, m.city))" } ?? s
    }
    static func span(_ a: TripDay, _ b: TripDay?) -> String { b.map { $0 <= a ? a.full : a.through($0) } ?? String(localized: "From \(a.short)") }
    /// "4 min walk from Board dinner": why this place and not another. Too far to walk isn't close, so nothing says it is.
    static func near(_ n: TripNear?, _ fixed: [TripFixed]?) -> String? {
        guard let n, let e = fixed?.first(where: { $0.id == n.event }) else { return nil }
        if e.stay { return n.walk.map { String(localized: "\($0) min walk from your hotel") } }
        return n.walk.map { String(localized: "\($0) min walk from \(e.name)") }
    }
    /// The best reason for a place, in one line.
    static func why(_ s: TripSpot, _ dishes: [TripDish]) -> String { dish(s, dishes) ?? s.votes.first { $0.kind != "crowd" }?.line ?? "" }
    /// "Open until 11 PM", on the day they'd be there. Nothing when its hours aren't known.
    static func hours(_ raw: String?, _ at: Date?, _ c: TripCity) -> String? {
        guard let at, let h = raw.flatMap(OpeningHours.init), let x = h.status(now: at, in: c.zone), x.open else { return nil }
        return x.text
    }
    /// When something in the calendar is.
    static func span(_ e: TripFixed, _ c: TripCity?) -> String {
        e.days != nil ? String(localized: "All day, from your calendar") : String(localized: "\(time(e.start, c)) to \(time(e.end, c)), from your calendar")
    }
}

extension TripPoint { var at: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) } }
extension TripWords {
    static func dish(_ s: TripSpot, _ all: [TripDish]) -> String? {
        guard let d = s.dish else { return nil }
        guard let n = all.first(where: { $0.dish == d }), n.times > 1 else { return String(localized: "Great \(d.lowercased())") }
        if n.loved == n.times { return String(localized: "Great \(d.lowercased()). You've loved it every time.") }
        return String(localized: "Great \(d.lowercased()). You've loved it \(n.loved) of the \(n.times) times you had it.")
    }
}

// MARK: - The build, and the photos landing in their days

struct TripBuildView: View {
    @ObservedObject var maker: TripMaker
    @ObservedObject var scene: TripSceneModel
    var solid = true
    @State private var landed = false
    @State private var foot: CGFloat = 220
    @State private var slow = false
    @State private var bar = 0.02

    var body: some View {
        ZStack {
            if landed, let t = maker.trip {
                TripDaysView(trip: t, solid: solid).transition(scene.still ? .opacity : .opacity.combined(with: .offset(y: 32)))
            } else {
                GeometryReader { g in
                    ZStack(alignment: .bottom) {
                        TripBuildMap(model: scene, foot: foot + g.safeAreaInsets.bottom, top: g.safeAreaInsets.top).ignoresSafeArea()
                        panel
                    }
                }
                .transition(.opacity)
            }
        }
        .onChange(of: maker.step, initial: true) { _, s in if s == .done { withAnimation(.smooth(duration: scene.still ? 0.2 : 0.45)) { landed = true } } }
    }

    /// What it's doing, always in words, how far it is, and a way out.
    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            words
            if maker.problem == nil {
                Capsule().fill(Ember.ink.opacity(0.12)).frame(height: 4)
                    .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Ember.ember).frame(width: max(4, g.size.width * bar)) } }
                    .accessibilityHidden(true)
                if maker.step == .building {
                    TextLink(title: String(localized: "Cancel"), chevron: false) { maker.cancel() }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            // Its licence asks for this wherever an outline shows. Its line is kept while the trip has one, so the words never jump.
            if !scene.shapes.isEmpty {
                Text("City outline © OpenStreetMap contributors").scaledFont(11, cap: 1.35).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trip.outline." + (scene.at?.name ?? ""))
                    .opacity(scene.outline == nil ? 0 : 1).accessibilityHidden(scene.outline == nil).animation(Weight.fade, value: scene.outline == nil)
            }
        }
        .readableColumn()
        .padding(.horizontal, Theme.margin).padding(.top, 48).padding(.bottom, maker.problem == nil ? 8 : 24)
        .frame(maxWidth: .infinity)
        .background {
            // Full by the first words: a city's name on the map never runs into them.
            LinearGradient(stops: [.init(color: Theme.ground.opacity(0), location: 0), .init(color: Theme.ground.opacity(0.94), location: 0.14), .init(color: Theme.ground, location: 0.25)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
        // Quickly to where it is, then slowly on towards the next part: it never stands still.
        .task(id: stage) {
            slow = false
            guard maker.problem == nil else { return }
            let (a, b) = reach
            if scene.still { bar = a } else {
                withAnimation(.smooth(duration: 0.6)) { bar = max(bar, a) }
                try? await Task.sleep(for: .seconds(0.6))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 14)) { bar = max(bar, b) }
            }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation(Weight.fade) { slow = true } }
        }
        .onChange(of: scene.began) { bar = 0.02 }
    }
    /// Changes with every part of the work, not with every place.
    private var stage: String { [scene.at?.key ?? "", scene.leg?.to.key ?? "", scene.routed ? "r" : "", maker.problem ?? "", scene.kept > 0 ? "k" : scene.count > 0 ? "c" : ""].joined(separator: "/") }
    /// Where the bar is at this part, and how far it may creep before the next.
    private var reach: (Double, Double) {
        guard !scene.routed else { return (0.95, 1) }
        guard let c = scene.leg?.to ?? scene.at, let i = scene.cities.firstIndex(of: c) else { return (0.02, 0.12) }
        let one = 0.8 / Double(max(1, scene.cities.count)), from = 0.12 + one * Double(i)
        return scene.kept > 0 ? (from + one * 0.8, from + one) : scene.count > 0 ? (from + one * 0.2, from + one * 0.75) : (from, from + one * 0.2)
    }

    @ViewBuilder private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = maker.problem {
                Text(maker.sparse ? scene.cities.map(\.shown).formatted(.list(type: .and)) : String(localized: "That didn't finish.")).typo(.title).foregroundStyle(Ember.ink)
                Text(p).font(Typo.body).foregroundStyle(Ember.ink2)
                EmberButton(title: maker.sparse ? String(localized: "Change it") : String(localized: "Try again")) { if maker.sparse { maker.cancel(); maker.change() } else { maker.build() } }.padding(.top, 12)
            } else {
              Text("Building your trip").font(Typo.secondary).foregroundStyle(Ember.ink2)
              if scene.routed {
                Text(scene.cities.map(\.shown).formatted(.list(type: .and))).typo(.title).foregroundStyle(Ember.ink)
                Text("Putting your days in order.").font(Typo.body).foregroundStyle(Ember.ink2)
              } else if let l = scene.leg {
                Text(l.to.shown).typo(.title).foregroundStyle(Ember.ink)
                Text("Finding places in the next city.").font(Typo.body).foregroundStyle(Ember.ink2)
              } else if let c = scene.at {
                Text(c.shown).typo(.title).foregroundStyle(Ember.ink)
                Text(scene.kept > 0 ? "Chose \(scene.kept) of \(scene.count) places." : slow ? "Still looking. This can take a minute." : scene.count > 1 ? "\(scene.count) recommended places." : "Looking for good places here.")
                    .font(Typo.body).foregroundStyle(Ember.ink2).monospacedDigit().contentTransition(.numericText(value: Double(scene.count)))
            } else {
                Text(scene.country.isEmpty ? " " : TripWords.country(scene.country)).typo(.title).foregroundStyle(Ember.ink)
                Text(scene.cities.count > 1 ? "Finding your cities." : "Looking for good places here.").font(Typo.body).foregroundStyle(Ember.ink2)
              }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A new city's name replaces the last one at once: fading, the two sat on top of each other.
        .id(stage)
        .transition(.identity)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

#endif
