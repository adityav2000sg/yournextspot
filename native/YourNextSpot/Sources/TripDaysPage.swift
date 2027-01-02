import SwiftUI

#if !APPCLIP
// MARK: - A finished trip: the map, the days, and why each place is where it is

/// The days, all of them open for everyone. What Pro adds is more trips and more changes (TripRules).
struct TripDaysView: View {
    private static var mapHeight: CGFloat { UIScreen.main.bounds.height < 700 ? 220 : 260 }
    /// As it was when the page opened. What's shown is `now`.
    let trip: BuiltTrip
    /// False while it takes the building map's place.
    var solid = true
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var built = BuiltTrips.shared
    @ObservedObject private var store = Store.shared
    @State private var changing = false
    @State private var sending = false
    @ObservedObject private var chats = Chats.shared
    @ObservedObject private var tables = Tables.shared
    @State private var change: String?
    /// One day alone, on the page and on its map. Nil: all of them.
    @State private var only: TripDay?
    /// The days by the hour, one at a time, instead of the list.
    @State private var hours = false
    @State private var swapping: Swapping?
    /// The hours that were missing have been asked for: what's still missing isn't known.
    @State private var asked = false
    @State private var booking: Place?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    private let today = TripDay(.now, .current)
    private struct Swapping: Identifiable { let day: TripDayPlan, meal: TripMeal; var id: String { "\(day.id)|\(meal.id)" } }
    /// As it is now: it may have been called off, brought back or had a place swapped since this page opened.
    private var now: BuiltTrip { built.all.first { $0.id == trip.id } ?? trip }
    private var off: Bool { now.cancelled != nil }

    var body: some View {
        let trip = now, went = Facts.went(trip, store.visits), next = off ? nil : nextStop(trip, went)
        ScrollViewReader { page in
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                TripMap(trip: trip, went: went, showing: $only).frame(height: Self.mapHeight).clipShape(Corner.shape(Corner.card)).padding(.horizontal, Theme.margin)
                VStack(alignment: .leading, spacing: 8) {
                    Text(trip.title).typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text(trip.dates).font(Typo.body).foregroundStyle(Ember.ink2)
                    if off { Text("You cancelled this trip.").font(Typo.body).foregroundStyle(Ember.ink2) }
                    else if !went.isEmpty { Text("You went to \(went.count) of \(Facts.planned(trip)) places.").font(Typo.body).foregroundStyle(Ember.ink).accessibilityIdentifier("trip.went") }
                    else if trip.isOver { Text("Been to any of these? Tap one to log it.").font(Typo.body).foregroundStyle(Ember.ink2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.margin)
                if !off { TripTabRow(trip: trip).padding(.horizontal, Theme.margin) }
                if !off, !trip.isOver { TripNewsCard(trip: trip).padding(.horizontal, Theme.margin); if TripDiary.shared.access != .pro { TripConnectCard().padding(.horizontal, Theme.margin) } }
                if off, !trip.isOver { EmberButton(title: String(localized: "Bring it back")) { withAnimation(Weight.fade) { built.restore(trip.id) } }.padding(.horizontal, Theme.margin) }
                if !trip.days.isEmpty {
                    VStack(alignment: .leading, spacing: 24) {
                        GlassButton(title: hours ? String(localized: "Show as a list") : String(localized: "Show as a calendar"), icon: hours ? "list.bullet" : "calendar", wide: true) { turn(trip) }.accessibilityIdentifier("trip.view").padding(.horizontal, Theme.margin)
                        if trip.days.count > 1 { chips(trip) }
                    }
                }
                if hours, let d = trip.days.first(where: { $0.day == only }) ?? trip.days.first { TripHours(trip: trip, day: d, went: went).padding(.horizontal, Theme.margin) } else {
                    ForEach(trip.days.filter { only == nil || $0.day == only }) { d in
                        day(trip, d, went, next).id(d.id)
                    }
                    .padding(.horizontal, Theme.margin)
                }
                if !off, only == nil { TripAddedByFriends(trip: trip).padding(.horizontal, Theme.margin) }
            }
            .padding(.bottom, 48)
            .readableColumn()
        }
        .task {
            // Under way: it opens on today.
            guard !off, trip.first < today, today <= trip.last, let d = trip.days.first(where: { $0.day == today }) else { return }
            try? await Task.sleep(for: .seconds(0.4))
            withAnimation(Weight.settle) { page.scrollTo(d.id, anchor: .top) }
        }
        }
        .groundTabEdge()
        .background(Theme.ground)
        .readsCalendar()
        // Hours that were slow to come while it was made: with time for them now, and said where nobody knows.
        .task {
            guard !off, !trip.isOver else { return }
            for c in trip.cities {
                let some = now.days.filter { $0.day >= today }.flatMap(\.meals).filter { $0.city == c }.compactMap(\.spot).filter { $0.hours == nil }
                built.learn(trip.id, await TripMaker.hours(some, in: c, within: 8))
                if Task.isCancelled { return }
            }
            withAnimation(Weight.fade) { asked = true }
        }
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(solid ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if !off {
                ToolbarItem(placement: .topBarTrailing) {
                    Group {
                        if Chats.isOn, !chats.partners.isEmpty { Button { sending = true } label: { Image(systemName: "square.and.arrow.up").foregroundStyle(Ember.ink) } }
                        else { ShareLink(item: trip.words { _ in true }) { Image(systemName: "square.and.arrow.up").foregroundStyle(Ember.ink) } }
                    }
                    .accessibilityLabel("Share the plan").accessibilityIdentifier("trip.share")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    MenuItems {
                        if !off, !trip.isOver { Button("Change trip", systemImage: "arrow.triangle.2.circlepath") { changing = true } }
                        TripActions(trip: trip) { dismiss() }
                    }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
                    .accessibilityLabel("More").accessibilityIdentifier("trip.more")
            }
        }
        .sheet(isPresented: $sending) { SendTripSheet(trip: trip) }
        .sheet(isPresented: $changing, onDismiss: { if let s = change { change = nil; TripDesk.shared.change(trip.id, s) } }) {
            TripChangeSheet(trip: trip.id) { change = $0; changing = false }
        }
        .sheet(item: $swapping) { s in
            TripSwapSheet(trip: trip, day: s.day, meal: s.meal) { new in withAnimation(Weight.settle) { built.swap(trip.id, on: s.day.day, meal: s.meal.id, for: new) } }
        }
        .navigationDestination(item: $booking) { PlacePage(place: $0) }
        // All of its days open: that's one Pro planned.
        .task(id: pro.active) { if pro.active { ProTally.planned(trip.id, cities: trip.cities.map(\.name)) } }
    }

    private func turn(_ trip: BuiltTrip) {
        withAnimation(Weight.fade) {
            hours.toggle()
            // One day at a time by the hour: today, or the first with something in it.
            if hours, only == nil { only = trip.upNext?.day ?? trip.days.first?.day } else if !hours { only = nil }
        }
    }
    private func chips(_ trip: BuiltTrip) -> some View {
        ScrollViewReader { row in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !hours { Button { withAnimation(Weight.fade) { only = nil } } label: { Chip(text: String(localized: "All"), selected: only == nil) }.accessibilityIdentifier("trip.day.all") }
                ForEach(trip.days) { d in
                    Button { withAnimation(Weight.fade) { only = only == d.day && !hours ? nil : d.day } } label: { Chip(text: d.day == today ? String(localized: "Today") : d.day.chip, selected: only == d.day) }
                        .accessibilityLabel(d.day.heading).accessibilityIdentifier("trip.day").id(d.day)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.margin)
        }
        // The day picked is whole on the screen, also at the end of the row.
        .onChange(of: only) { _, d in if let d { withAnimation(Weight.fade) { row.scrollTo(d, anchor: .center) } } }
        }
        .padding(.vertical, -8)
    }

    // MARK: A day

    /// A stop, or something from their calendar, in the order of the day.
    private enum Line: Identifiable {
        case meal(TripMeal), event(TripFixed), ahead(Ahead)
        var id: String { switch self { case .meal(let m): m.id; case .event(let e): "e-" + e.id; case .ahead(let a): a.id } }
    }
    private func time(_ m: TripMeal, _ d: TripDay) -> Date {
        if case .booked(_, _, let at) = m.what { return at }
        return m.at ?? d.at(TripFit.window(m.slot).likes, m.city.zone ?? .current)
    }
    /// Booked through Chili for that day, or agreed in a chat.
    private func booked(_ d: TripDayPlan) -> [Ahead] { off ? [] : Ahead.on(d.day) }
    private func zone(_ d: TripDayPlan) -> TimeZone { d.cities.last?.zone ?? .current }
    /// That meal is at a table they've booked or a plan they've made, so that is on the page and the meal isn't. Somewhere they've been stays.
    private func taken(_ m: TripMeal, _ d: TripDayPlan, _ went: [String: Visit]) -> Bool {
        let at = time(m, d.day), name: String
        switch m.what { case .booked(_, let n, _): name = n; case .spot(let s): if went[s.id] != nil { return false }; name = s.name }
        return booked(d).contains { t in if case .booked = m.what { AskDiary.sameName(t.place.name, name) } else { t.takes(name, at: at, zone(d)) } }
    }
    private func lines(_ d: TripDayPlan, _ went: [String: Visit]) -> [Line] {
        let events = (d.fixed ?? []).filter { !$0.table && !$0.stay }
        var timed: [(Date, Line)] = d.meals.filter { !taken($0, d, went) }.map { (time($0, d.day), Line.meal($0)) }
        timed += events.filter { $0.days == nil }.map { ($0.start, Line.event($0)) }
        timed += booked(d).map { ($0.at(zone(d)), Line.ahead($0)) }
        return events.filter { $0.days != nil }.map(Line.event) + timed.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }
    private func point(_ l: Line, _ d: TripDayPlan) -> TripPoint? {
        switch l {
        case .event(let e): e.days == nil ? e.at : nil
        case .ahead(let a): a.place.lat == 0 && a.place.lng == 0 ? nil : TripPoint(lat: a.place.lat, lng: a.place.lng)
        case .meal(let m): if case .booked(let id, _, _) = m.what { d.fixed?.first { $0.id == id }?.at } else { m.spot.map { TripPoint(lat: $0.lat, lng: $0.lng) } }
        }
    }
    /// Minutes on foot from the stop before, when that's how anyone would go.
    private func walk(_ a: Line?, _ b: Line, _ d: TripDayPlan) -> Int? {
        guard let a, let p = point(a, d), let q = point(b, d) else { return nil }
        // The place already says how far it is from the event beside it.
        func event(_ l: Line) -> String? { switch l { case .event(let e): e.id; case .meal(let m): if case .booked(let id, _, _) = m.what { id } else { nil }; case .ahead: nil } }
        func near(_ l: Line) -> String? { if case .meal(let m) = l { m.near?.event } else { nil } }
        if let e = event(a), near(b) == e { return nil }
        if let e = event(b), near(a) == e { return nil }
        let n = Int((TripCalendar.km(p.lat, p.lng, q.lat, q.lng) * 1.3 / 4.8 * 60).rounded())
        return n <= 30 ? max(1, n) : nil
    }
    /// The first place still ahead of them: that one can be booked or swapped right there.
    private func nextStop(_ trip: BuiltTrip, _ went: [String: Visit]) -> String? {
        for d in trip.days where d.day >= today { for m in d.meals where m.spot != nil && ahead(m, d) && !taken(m, d, went) { return "\(d.id)|\(m.id)" } }
        return nil
    }
    private func ahead(_ m: TripMeal, _ d: TripDayPlan) -> Bool { !off && (m.at.map { $0 > .now } ?? (d.day >= today)) }

    private func head(_ trip: BuiltTrip, _ d: TripDayPlan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if d.day == today, !off { Text("Today").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.mark) }
            Text(d.day.heading).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            if trip.cities.count > 1 { Text(d.cities.map(\.shown).formatted(.list(type: .and))).font(Typo.secondary).foregroundStyle(Ember.ink2) }
        }
    }
    private func day(_ trip: BuiltTrip, _ d: TripDayPlan, _ went: [String: Visit], _ next: String?) -> some View {
        let all = lines(d, went)
        return VStack(alignment: .leading, spacing: 8) {
            head(trip, d)
            if all.isEmpty { Text("Nothing planned. You're travelling or busy.").font(Typo.body).foregroundStyle(Ember.ink2) }
            ForEach(Array(all.enumerated()), id: \.element.id) { i, l in
                if let n = walk(i > 0 ? all[i - 1] : nil, l, d) {
                    HStack(spacing: 16) {
                        Image(systemName: "figure.walk").scaledFont(14, .medium, cap: 1.35).frame(width: 52).accessibilityHidden(true)
                        Text("\(n) min walk").font(Typo.caption)
                    }
                    .foregroundStyle(Ember.ink2).accessibilityElement(children: .combine)
                }
                switch l {
                case .event(let e): event(e.name, TripWords.span(e, d.cities.first), "calendar")
                case .ahead(let a): NavigationLink(value: a.route) { ahead(a) }.buttonStyle(.plain).accessibilityIdentifier("trip.table")
                case .meal(let m): meal(trip, d, m, went, next == "\(d.id)|\(m.id)")
                }
            }
            if asked, case let names = unknown(all, d, went), !names.isEmpty {
                Text("Opening hours unknown: \(names.formatted(.list(type: .and)))").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    /// Said once under the day, not on every row.
    private func unknown(_ all: [Line], _ d: TripDayPlan, _ went: [String: Visit]) -> [String] {
        all.compactMap { l in
            guard case .meal(let m) = l, ahead(m, d), case .spot(let s) = m.what, s.hours == nil, went[s.id] == nil else { return nil }
            return s.name
        }
    }
    @ViewBuilder private func meal(_ trip: BuiltTrip, _ d: TripDayPlan, _ m: TripMeal, _ went: [String: Visit], _ first: Bool) -> some View {
        switch m.what {
        case .booked(_, let name, let at):
            event(name, String(localized: "Already booked, \(TripWords.time(at, m.city))"), "calendar", over: TripWords.slot(m.slot, nil))
        case .spot(let s):
            let v = went[s.id], p = v?.place ?? s.place(in: m.city), swaps = v == nil && ahead(m, d) && !(trip.others ?? []).isEmpty
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 4) {
                    NavigationLink(value: Route.place(p)) { row(trip, d, m, s, v) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            MenuItems {
                                if d.day <= today { Button("Log a visit", systemImage: "square.and.pencil") { Trips.shared.logPlace = p } }
                                if swaps { Button("Swap it", systemImage: "arrow.left.arrow.right") { swapping = Swapping(day: d, meal: m) } }
                            }
                        }
                    if swaps, !first {
                        IconCircle(icon: "arrow.left.arrow.right", label: String(localized: "Swap \(s.name)"), size: 44) { swapping = Swapping(day: d, meal: m) }.accessibilityIdentifier("trip.swap")
                    }
                }
                if first, v == nil {
                    let books = Tables.isOn && s.kind != "coffee"
                    if books || swaps {
                        (size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                            if books { GlassButton(title: String(localized: "Book a table"), wide: true) { book(p, d, m) }.accessibilityIdentifier("trip.book") }
                            if swaps { GlassButton(title: String(localized: "Swap it"), wide: true) { swapping = Swapping(day: d, meal: m) }.accessibilityIdentifier("trip.swap") }
                        }
                        .padding(.bottom, 8)
                    }
                }
            }
        }
    }
    /// The place's own page, with its table asked for already: the day and the time are known.
    private func book(_ p: Place, _ d: TripDayPlan, _ m: TripMeal) {
        let minutes = m.at.map { Int($0.timeIntervalSince(d.day.at(0, m.city.zone ?? .current)) / 60) }
        Tables.shared.left(p, TableWant(day: d.day, minutes: minutes)); Tables.shared.wanted = p.id
        booking = p
    }

    private func row(_ trip: BuiltTrip, _ d: TripDayPlan, _ m: TripMeal, _ s: TripSpot, _ v: Visit?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            TripFace(spot: s).overlay(alignment: .bottomTrailing) { if v != nil { tick } }
            VStack(alignment: .leading, spacing: 4) {
                Text(TripWords.when(m)).font(Typo.caption).foregroundStyle(Ember.ink2)
                Text(s.name).font(Typo.headline).foregroundStyle(Ember.ink)
                let why = v.map { String(localized: "You went. \($0.rating.word)") } ?? TripWords.why(s, trip.dishes)
                if !why.isEmpty { Text(why).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                if v == nil {
                    if let n = TripWords.near(m.near, d.fixed) { Text(n).font(Typo.secondary).foregroundStyle(Ember.ink) }
                    if let h = TripWords.hours(s.hours, m.at, m.city) { Text(h).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                    else if ahead(m, d) {
                        if let h = s.hours { if TripMaker.shut(h, d.day, m) { Text("Closed at that time").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink) } }
                    }
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 72).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    /// Their own table or plan: the table opens its place, the plan its chat, and there it can be changed or called off.
    private func ahead(_ a: Ahead) -> some View {
        HStack(alignment: .top, spacing: 16) {
            PlaceThumb(place: a.place, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.label).font(Typo.caption).foregroundStyle(Ember.ink2)
                Text(a.place.name).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(a.when).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            EmberChevron()
        }
        .frame(minHeight: 72).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private func event(_ name: String, _ line: String, _ icon: String, over: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).scaledFont(18, .semibold, cap: 1.2).foregroundStyle(Ember.ink).frame(width: 52, height: 52).background(Ember.deckB, in: Corner.shape(Corner.small)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let over { Text(over).font(Typo.caption).foregroundStyle(Ember.ink2) }
                Text(name).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(line).font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 72)
        .accessibilityElement(children: .combine)
    }
    private var tick: some View {
        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)   // design-ok: a badge as big as its circle
            .frame(width: 20, height: 20).background(Theme.primary, in: Circle()).overlay(Circle().stroke(Theme.ground, lineWidth: 2))
            .offset(x: 4, y: 4).accessibilityHidden(true)
    }
}

/// Three others for the same time, out of what was found when the trip was made. The rest of the trip stays as it is.
private struct TripSwapSheet: View {
    let trip: BuiltTrip
    let day: TripDayPlan
    let meal: TripMeal
    var done: (TripSpot) -> Void
    @State private var offers: [TripSpot]?
    @State private var picked: TripSpot?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let name = meal.spot?.name ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Instead of \(name)").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text(meal.at.map { String(localized: "\(day.day.heading), \(TripWords.time($0, meal.city)). Everything else stays.") } ?? String(localized: "\(day.day.heading). Everything else stays.")).font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let offers {
                    if offers.isEmpty { Text("Nothing else good is open there then. Change the trip, and Chili looks again.").font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
                    VStack(spacing: 0) { ForEach(offers) { row($0) } }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let p = picked { EmberButton(title: String(localized: "Swap to \(p.name)")) { done(p); dismiss() }.accessibilityIdentifier("trip.swap.go").padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8).bottomGround() }
        }
        .background(Theme.ground)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .task {
            let some = Array(TripDays.swaps(meal, on: day.day, in: trip.days, from: trip.others ?? []).prefix(8))
            // A moment for their hours: one that's shut then isn't offered.
            let hours = await TripMaker.hours(some.filter { $0.hours == nil }, in: meal.city, within: 1.5)
            let open = some.compactMap { s -> TripSpot? in
                var s = s; s.hours = s.hours ?? hours[s.id]
                return s.hours.map { TripMaker.shut($0, day.day, meal) } == true ? nil : s
            }
            offers = Array(open.prefix(3)); picked = offers?.first
        }
    }

    private func row(_ s: TripSpot) -> some View {
        Button { picked = s } label: {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 16) {
                    TripFace(spot: s)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.name).font(Typo.headline).foregroundStyle(Ember.ink)
                        let why = TripWords.why(s, trip.dishes)
                        if !why.isEmpty { Text(why).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                        if let w = far(s) { Text(w).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                        if let h = TripWords.hours(s.hours, meal.at, meal.city) { Text(h).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: picked?.id == s.id ? "checkmark.circle.fill" : "circle").scaledFont(22, .regular, cap: 1.3).foregroundStyle(picked?.id == s.id ? Ember.ink : Ember.ink3).accessibilityHidden(true)
                }
                .padding(.vertical, 12).frame(minHeight: 76)
                HStack(spacing: 16) { Color.clear.frame(width: 52, height: 0); Hairline() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(picked?.id == s.id ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("trip.swap.offer")
    }
    /// How far from what it stands beside: their event, or else the place it replaces.
    private func far(_ s: TripSpot) -> String? {
        guard let was = meal.spot else { return nil }
        if let n = meal.near, let e = day.fixed?.first(where: { $0.id == n.event }), let p = e.at {
            let k = TripCalendar.km(p.lat, p.lng, s.lat, s.lng)
            return k <= TripFit.near ? TripWords.near(TripNear(event: e.id, km: k, before: n.before), day.fixed) : nil
        }
        let k = TripCalendar.km(was.lat, was.lng, s.lat, s.lng)
        return TripNear(event: "", km: k, before: true).walk.map { String(localized: "\($0) min walk from \(was.name)") }
    }
}
#endif
