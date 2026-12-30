import SwiftUI
import MapKit

#if !APPCLIP
// MARK: - Making a trip: one thing asked at a time, then the build, then the days

extension TripDay {
    /// Noon in UTC, and every label below is written in UTC, so a day never slips.
    private var label: Date { at(12, TimeZone(identifier: "UTC")!) }
    private func say(_ f: Date.FormatStyle) -> String { var f = f; f.timeZone = TimeZone(identifier: "UTC")!; return label.formatted(f) }
    var short: String { say(.dateTime.day().month(.abbreviated)) }
    var weekdayName: String { say(.dateTime.weekday(.wide)) }
    var full: String { say(.dateTime.weekday(.wide).day().month(.wide)) }
    /// "3–8 Mar", with the year when it isn't this one.
    func through(_ last: TripDay) -> String {
        let y = TripDay(.now, .current).y
        let style = Date.IntervalFormatStyle(calendar: Calendar(identifier: .gregorian), timeZone: .current).day().month(.abbreviated)
        return (last.y == y && self.y == y ? style : style.year()).format(at(12, .current)..<last.at(12, .current))
    }
    var chip: String { say(.dateTime.weekday(.abbreviated).day()) }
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
    @Environment(\.dismiss) private var dismiss
    @StateObject private var maker = TripMaker()
    @State private var picking = false
    @State private var picked = Set<TripDay>()
    @State private var asking = false
    var body: some View {
        ZStack {
            if maker.needsAccount {
                ScrollView {
                    ask(String(localized: "Sign in first."), String(localized: "Picks come from your friends and everyone on Chili.")) { SignInButtons() }
                        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48).readableColumn()
                }
                .transition(.opacity)
            } else if maker.step == .building || maker.step == .done || (maker.step == .reading && maker.early) {
                TripBuildView(maker: maker, scene: maker.scene).transition(.opacity)
            } else {
                ScrollView { question.padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48).readableColumn() }
                    .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: maker.step)
        .animation(Weight.fade, value: maker.needsAccount)
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)   // The days never run under the back button.
        .onAppear { if maker.step == .reading, !maker.started { maker.start(order) } }
        // Back stops it. Another tab doesn't: it's still being built when they return.
        .onDisappear { if TripDesk.shared.order?.id != order.id, maker.trip == nil { maker.stop() } }
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .trip) }
        .onChange(of: pro.active) { _, on in if on { Task { await maker.carryOn() } } }
        .onChange(of: session.user?.id) { _, id in if id != nil { maker.signedIn() } }
        .onChange(of: maker.step) { _, s in
            asking = s == .calendar
            if case .nights(let d) = s { picked = Set(d) }
        }
        .sheet(isPresented: $picking) { CityPicker(title: String(localized: "Where to?"), current: nil) { c in await pick(c) } }
        .sheet(isPresented: $asking, onDismiss: { if maker.step == .calendar { Task { await maker.useCalendar(false) } } }) {
            TripCalendarSheet(dated: maker.saidWhen) { yes in asking = false; await maker.useCalendar(yes) }
        }
    }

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
            ask(again ? String(localized: "Third time's the charm.") : String(localized: "Your free trip is \(mine)."),
                again ? String(localized: "Your plan stays as it is. With Chili Pro, change it as often as you like.") : String(localized: "It stays yours. \(there) comes with Chili Pro.")) {
                VStack(spacing: 8) {
                    EmberButton(title: again ? String(localized: "Change it with Pro") : String(localized: "See Chili Pro")) { offering = true }
                    TextLink(title: String(localized: "Not now"), chevron: false) { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        case .place:
            ask(String(localized: "Where are you going?")) {
                EmberButton(title: String(localized: "Pick a city")) { picking = true }
            }
        case .which:
            ask(String(localized: "Which trip?"), String(localized: "Your calendar has more than one.")) {
                rows(maker.choices.map { t in (t.cities.map(\.shown).formatted(.list(type: .and)), span(t.first, t.last), { await maker.choose(t) }) }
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
            if let t = maker.found {
                ask(maker.fromCalendar ? String(localized: "Here's your trip.") : String(localized: "Is this right?"), maker.fromCalendar ? String(localized: "From the calendar on your phone.") : nil) {
                    VStack(spacing: 0) {
                        ForEach(Array(legs(t).enumerated()), id: \.offset) { _, l in line(l.city, span(l.from, l.to)) }
                        ForEach(t.tables, id: \.id) { b in line(b.name, String(localized: "Already booked, \(TripDay(b.start, b.city?.zone ?? t.cities.first?.zone ?? .current).weekdayName)")) }
                    }
                    .accessibilityIdentifier("understood")
                    let k = TripWords.taste(TripTaste.read(TripMaker.history(.shared), country: t.country), country: t.country)
                    if let k {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(k.title).font(Typo.headline).foregroundStyle(Ember.ink)
                            Text(k.line).font(Typo.body).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 8) {
                        EmberButton(title: String(localized: "Build my trip")) { maker.build() }
                        TextLink(title: String(localized: "Change it"), chevron: false) { maker.change() }.frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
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
    private func line(_ a: String, _ b: String) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(a).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(b).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            Hairline()
        }
        .accessibilityElement(children: .combine)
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
    private func span(_ a: TripDay, _ b: TripDay?) -> String { b.map { $0 <= a ? a.full : a.through($0) } ?? String(localized: "From \(a.short)") }
    private func legs(_ t: TripFound) -> [(city: String, from: TripDay, to: TripDay)] {
        var out: [(city: String, from: TripDay, to: TripDay)] = []
        for d in t.nights.keys.sorted() {
            guard let c = t.nights[d]?.shown else { continue }
            if out.last?.city == c, out.last?.to == d { out[out.count - 1].to = d.adding(1) } else { out.append((c, d, d.adding(1))) }
        }
        // Flying home from a city they don't sleep in.
        if let c = t.cities.last, let l = t.last, !out.contains(where: { $0.city == c.shown }) { out.append((c.shown, l, l)) }
        if let l = t.last, let e = out.last, e.to > l { out[out.count - 1].to = l }
        return out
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
                    Text(dated ? "Anything booked already?" : "Your calendar knows when.").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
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
            return (c == "IT" ? String(localized: "You're basically Italian already.") : food.map { String(localized: "You know your \($0) food inside out.") } ?? String(localized: "You know this food inside out."),
                    spots + " " + String(localized: "So we'll skip the tourist menus and eat where people there eat."))
        case .some:
            return (food.map { String(localized: "You know your \($0) food.") } ?? String(localized: "You know this food."), spots + (dishes.isEmpty ? "" : " " + String(localized: "You love the \(dishes).")))
        case .taste:
            return (String(localized: "You've had a taste of \(country(c))."), spots + (dishes.isEmpty ? "" : " " + String(localized: "You loved the \(dishes).")))
        }
    }
    static func slot(_ s: TripSlot, _ kind: String?) -> String {
        switch s { case .morning: String(localized: "Coffee"); case .lunch: String(localized: "Lunch"); case .evening: kind == "bar" ? String(localized: "Drinks") : String(localized: "Dinner") }
    }
    static func dish(_ s: TripSpot, _ all: [TripDish]) -> String? {
        guard let d = s.dish else { return nil }
        guard let n = all.first(where: { $0.dish == d }), n.times > 1 else { return String(localized: "Great \(d.lowercased())") }
        if n.loved == n.times { return String(localized: "Great \(d.lowercased()). You've loved it all \(n.times) times you had it.") }
        return String(localized: "Great \(d.lowercased()). You've loved it \(n.loved) of the \(n.times) times you had it.")
    }
}

// MARK: - The build, and the photos landing in their days

struct TripBuildView: View {
    @ObservedObject var maker: TripMaker
    @ObservedObject var scene: TripSceneModel
    @State private var landed = false
    @State private var leaving = false
    @State private var flying = false
    @State private var settled = false
    @State private var spots: [String: CGRect] = [:]
    @State private var slow = false
    @State private var bar = 0.02

    var body: some View {
        GeometryReader { g in
            let tall = max(260, g.size.height * 0.64)
            ZStack(alignment: .top) {
                if landed, let t = maker.trip {
                    TripDaysView(trip: t, facesShown: settled, mapShown: settled, scene: scene).transition(.opacity)
                }
                // One map all the way: it shrinks and flattens into the top of the days, and only then scrolls with them.
                if !settled {
                    VStack(spacing: 0) {
                        TripScene(model: scene, ends: TripDaysView.mapHeight).frame(height: tall)
                        panel.padding(.horizontal, Theme.margin).opacity(leaving ? 0 : 1)
                        Spacer(minLength: 0)
                    }
                    .allowsHitTesting(!landed)
                }
                if landed, !settled, let t = maker.trip { flight(t, g.size) }
            }
            .coordinateSpace(name: "trip")
            .onPreferenceChange(TripFaceFrames.self) { spots = $0 }
            .onChange(of: maker.step) { _, s in if s == .done { Task { await land() } } }
        }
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
        }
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
    private var stage: String { [scene.at?.key ?? "", scene.routed ? "r" : "", maker.problem ?? "", scene.kept > 0 ? "k" : scene.count > 0 ? "c" : ""].joined(separator: "/") }
    /// Where the bar is at this part, and how far it may creep before the next.
    private var reach: (Double, Double) {
        guard !scene.routed else { return (0.95, 1) }
        guard let c = scene.at, let i = scene.cities.firstIndex(of: c) else { return (0.02, 0.12) }
        let one = 0.8 / Double(max(1, scene.cities.count)), from = 0.12 + one * Double(i)
        return scene.kept > 0 ? (from + one * 0.8, from + one) : scene.count > 0 ? (from + one * 0.2, from + one * 0.75) : (from, from + one * 0.2)
    }

    @ViewBuilder private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = maker.problem {
                Text("That didn't finish.").typo(.title).foregroundStyle(Ember.ink)
                Text(p).font(Typo.body).foregroundStyle(Ember.ink2)
                EmberButton(title: String(localized: "Try again")) { maker.build() }.padding(.top, 12)
            } else {
              Text("Building your trip").font(Typo.secondary).foregroundStyle(Ember.ink2)
              if scene.routed {
                Text(TripWords.country(scene.country)).typo(.title).foregroundStyle(Ember.ink)
                Text("Putting your days in order.").font(Typo.body).foregroundStyle(Ember.ink2)
            } else if let c = scene.at {
                Text(c.shown).typo(.title).foregroundStyle(Ember.ink)
                Text(scene.kept > 0 ? "\(scene.kept) made it, out of \(scene.count)." : slow ? "Still looking. This can take a minute." : scene.count > 1 ? "\(scene.count) places with a vote behind them." : "Reading who loves what here.")
                    .font(Typo.body).foregroundStyle(Ember.ink2).monospacedDigit().contentTransition(.numericText(value: Double(scene.count)))
            } else {
                Text(scene.country.isEmpty ? " " : TripWords.country(scene.country)).typo(.title).foregroundStyle(Ember.ink)
                Text(scene.cities.count > 1 ? "Finding your cities." : "Reading who loves what here.").font(Typo.body).foregroundStyle(Ember.ink2)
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

    private func land() async {
        // The words go first, so the days never fade in through them.
        withAnimation(.easeOut(duration: 0.2)) { leaving = true }
        scene.flatten()
        if scene.still { withAnimation(Weight.fade) { landed = true; settled = true }; return }
        try? await Task.sleep(for: .seconds(0.45))
        withAnimation(.easeOut(duration: 0.4)) { landed = true }
        try? await Task.sleep(for: .seconds(0.45))
        flying = true
        try? await Task.sleep(for: .seconds(0.95 + 0.09 * Double(min(8, spots.count))))
        settled = true
    }

    /// Each photo lifts off the city it's in and lands in its day.
    private func flight(_ t: BuiltTrip, _ size: CGSize) -> some View {
        let head = CGSize(width: size.width, height: TripDaysView.mapHeight)
        let meals = t.days.flatMap(\.meals).filter { spots[$0.id].map { $0.minY < size.height } ?? false }
        return ForEach(Array(meals.enumerated()), id: \.element.id) { i, m in
            if let s = m.spot, let to = spots[m.id], let c = t.cities.first(where: { $0 == m.city }) {
                // Off the city's map, or off the city's dot in its country.
                let from = scene.mapped != nil ? CGPoint(x: head.width / 2, y: head.height / 2) : scene.point(c, head)
                TripFace(spot: s, size: 52)
                    .scaleEffect(flying ? 1 : 0.4)
                    .position(x: flying ? to.midX : from.x, y: flying ? to.midY : from.y)
                    .opacity(flying ? 1 : 0)
                    .animation(.spring(response: 0.7, dampingFraction: 0.84).delay(Double(i) * 0.09), value: flying)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct TripFaceFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { a, _ in a } }
}

/// The days, all of them open for everyone. What Pro adds is more trips and more changes (TripRules).
struct TripDaysView: View {
    static let mapHeight: CGFloat = 220
    let trip: BuiltTrip
    var facesShown = true
    var mapShown = true
    @StateObject private var own = TripSceneModel()
    private let given: TripSceneModel?
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var built = BuiltTrips.shared
    @ObservedObject private var store = Store.shared
    @State private var changing = false
    @State private var change: String?
    @Environment(\.dismiss) private var dismiss
    private let today = TripDay(.now, .current)
    /// As it is now: it may have been called off, or brought back, since this page opened.
    private var now: BuiltTrip { built.all.first { $0.id == trip.id } ?? trip }
    private var off: Bool { now.cancelled != nil }
    init(trip: BuiltTrip, facesShown: Bool = true, mapShown: Bool = true, scene: TripSceneModel? = nil) { self.trip = trip; self.facesShown = facesShown; self.mapShown = mapShown; given = scene }

    var body: some View {
        let went = Facts.went(now, store.visits)
        ScrollViewReader { page in
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TripScene(model: given ?? own).frame(height: Self.mapHeight).opacity(mapShown ? 1 : 0)
                VStack(alignment: .leading, spacing: 8) {
                    Text(trip.title).typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text(trip.dates).font(Typo.body).foregroundStyle(Ember.ink2)
                    if off { Text("You cancelled this trip.").font(Typo.body).foregroundStyle(Ember.ink2) }
                    else if !went.isEmpty { Text("You went to \(went.count) of \(Facts.planned(trip)) places.").font(Typo.body).foregroundStyle(Ember.ink).accessibilityIdentifier("trip.went") }
                    else if trip.isOver { Text("Been to any of these? Tap one to log it.").font(Typo.body).foregroundStyle(Ember.ink2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.margin)
                if !off { TripTabRow(trip: now).padding(.horizontal, Theme.margin) }
                if off, !trip.isOver { EmberButton(title: String(localized: "Bring it back")) { withAnimation(Weight.fade) { built.restore(trip.id) } }.padding(.horizontal, Theme.margin) }
                ForEach(trip.days) { d in
                    day(d, went).id(d.id)
                }
                .padding(.horizontal, Theme.margin)
            }
            .padding(.bottom, 48)
            .readableColumn()
        }
        .task {
            guard given == nil else { return }
            own.show(trip)
            // Under way: it opens on today.
            guard !off, trip.first < today, today <= trip.last, let d = trip.days.first(where: { $0.day == today }) else { return }
            try? await Task.sleep(for: .seconds(0.4))
            withAnimation(Weight.settle) { page.scrollTo(d.id, anchor: .top) }
        }
        }
        .background(Theme.ground)
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    MenuItems {
                        if !off, !trip.isOver { Button("Change trip", systemImage: "arrow.triangle.2.circlepath") { changing = true } }
                        if !off { ShareLink(item: trip.words { _ in true }) { Label("Share the plan", systemImage: "square.and.arrow.up") } }
                        TripActions(trip: now) { dismiss() }
                    }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
                    .accessibilityLabel("More").accessibilityIdentifier("trip.more")
            }
        }
        .sheet(isPresented: $changing, onDismiss: { if let s = change { change = nil; TripDesk.shared.change(trip.id, s) } }) {
            TripChangeSheet { change = $0; changing = false }
        }
        // All of its days open: that's one Pro planned.
        .task(id: pro.active) { if pro.active { ProTally.planned(trip.id, cities: trip.cities.map(\.name)) } }
    }

    private func head(_ d: TripDayPlan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if d.day == today, !off { Text("Today").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link) }
            Text(d.day.heading).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            if trip.cities.count > 1 { Text(d.cities.map(\.shown).formatted(.list(type: .and))).font(Typo.secondary).foregroundStyle(Ember.ink2) }
        }
    }
    private func day(_ d: TripDayPlan, _ went: [String: Visit]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            head(d)
            if d.meals.isEmpty { Text("Nothing planned. You're travelling or busy.").font(Typo.body).foregroundStyle(Ember.ink2) }
            ForEach(d.meals) { m in
                switch m.what {
                case .booked(_, let name, let at):
                    row(m, name, String(localized: "Already booked, \(time(at, m.city))"), nil)
                case .spot(let s):
                    let v = went[s.id], p = v?.place ?? place(s, m.city)
                    NavigationLink(value: Route.place(p)) {
                        row(m, s.name, v.map { String(localized: "You went. \($0.rating.word)") } ?? TripWords.dish(s, trip.dishes) ?? s.votes.first { $0.kind != "crowd" }?.line ?? "", s, went: v != nil)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { if d.day <= today { MenuItems { Button("Log a visit", systemImage: "square.and.pencil") { Trips.shared.logPlace = p } } } }
                }
            }
        }
    }
    private func row(_ m: TripMeal, _ name: String, _ why: String, _ s: TripSpot?, went: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Group {
                if let s { TripFace(spot: s).overlay(alignment: .bottomTrailing) { if went { tick } }.opacity(facesShown ? 1 : 0) }
                else { Image(systemName: "checkmark").scaledFont(18, .semibold, cap: 1.2).foregroundStyle(Ember.ink).frame(width: 52, height: 52).background(Ember.deckB, in: Circle()).accessibilityHidden(true) }
            }
            .background(GeometryReader { g in Color.clear.preference(key: TripFaceFrames.self, value: [m.id: g.frame(in: .named("trip"))]) })
            VStack(alignment: .leading, spacing: 4) {
                Text(TripWords.slot(m.slot, s?.kind)).font(Typo.caption).foregroundStyle(Ember.ink2)
                Text(name).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(why).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 72).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private var tick: some View {
        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)   // design-ok: a badge as big as its circle
            .frame(width: 20, height: 20).background(Theme.primary, in: Circle()).overlay(Circle().stroke(Theme.ground, lineWidth: 2))
            .offset(x: 4, y: 4).accessibilityHidden(true)
    }
    private func time(_ d: Date, _ c: TripCity) -> String { var f = Date.FormatStyle.dateTime.hour().minute(); f.timeZone = c.zone ?? .current; return d.formatted(f) }
    private func place(_ s: TripSpot, _ c: TripCity) -> Place {
        let e = Experience(rawValue: s.kind) ?? .restaurant
        return Place(id: s.id, name: s.name, experience: e, cuisine: e.single, area: "", lat: s.lat, lng: s.lng, city: c.name, country: c.country)
    }
}
#endif
