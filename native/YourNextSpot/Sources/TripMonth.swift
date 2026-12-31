import SwiftUI

#if !APPCLIP
// MARK: - The month on Trips: the trips and what's booked, and any day a tap away

struct TripMonth: View {
    @ObservedObject private var diary = TripDiary.shared
    @ObservedObject private var built = BuiltTrips.shared
    @ObservedObject private var tables = Tables.shared
    /// The first day of the month on show, once they've turned the page.
    @State private var turned: TripDay?
    @State private var tapped: TripDay?
    @Environment(\.dynamicTypeSize) private var size
    private let today = TripDay(.now, .current)

    private var trips: [BuiltTrip] { built.all.filter { $0.cancelled == nil }.sorted { $0.first < $1.first } }
    /// Until a day is tapped: the next trip's first day with somewhere to go, or today.
    private var picked: TripDay { tapped ?? built.next.map { $0.upNext?.day ?? max($0.first, today) } ?? tables.all.first { $0.ends > .now }?.want.day ?? today }
    private var month: TripDay { turned ?? TripDay(picked.y, picked.m, 1) }

    var body: some View {
        // Nothing to show in it: no page of empty days.
        if !built.coming.isEmpty || diary.read != nil || !tables.all.isEmpty {
            let trips = self.trips, marks = self.marks
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(month.monthName).typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trips.month")
                        Spacer(minLength: 0)
                        turn("chevron.left", String(localized: "The month before"), -1).accessibilityIdentifier("trips.month.back")
                        turn("chevron.right", String(localized: "The month after"), 1).accessibilityIdentifier("trips.month.on")
                    }
                    HStack(spacing: 0) {
                        ForEach(Array(TripFit.weekdays(Calendar.current.firstWeekday).enumerated()), id: \.offset) { _, d in
                            Text(Calendar.current.veryShortStandaloneWeekdaySymbols[d - 1]).font(Typo.caption).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity)
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1).accessibilityHidden(true)
                    VStack(spacing: 4) {
                        ForEach(Array(TripFit.weeks(month, from: Calendar.current.firstWeekday).enumerated()), id: \.offset) { _, w in
                            HStack(spacing: 0) {
                                ForEach(0..<7, id: \.self) { i in
                                    if let d = w[i] { cell(d, trips.first { $0.first <= d && d <= $0.last }, marks.contains(d), first: i == 0 || w[i - 1] == nil, last: i == 6 || w[i + 1] == nil) } else { Color.clear.frame(maxWidth: .infinity).frame(height: 44) }
                                }
                            }
                        }
                    }
                    // Seven side by side: past this size the numbers don't fit, and every day says itself in full to VoiceOver.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                // Another month on show: the day picked isn't in it.
                if picked.y == month.y, picked.m == month.m { TripMonthDay(day: picked, trip: trips.first { $0.first <= picked && picked <= $0.last }) }
            }
            .accessibilityElement(children: .contain)
        }
    }

    /// Days with something booked, or most of the day taken.
    private var marks: Set<TripDay> {
        var out = Set(tables.all.compactMap(\.want.day))
        if let r = diary.read {
            for t in r.tables { out.insert(TripDay(t.start, t.city?.zone ?? .current)) }
            // A conference or a workshop, but not every half-hour call.
            for b in r.busy where b.days != nil || b.end.timeIntervalSince(b.start) >= 3 * 3600 { for d in b.days ?? [TripDay(b.start, trips.first { t in let d = TripDay(b.start, .current); return t.first <= d && d <= t.last }?.cities.first?.zone ?? .current)] { out.insert(d) } }
            for x in r.rides where !x.maybeNotYours { out.insert(TripDay(x.leaves, x.timed ? (x.from?.zone ?? .current) : .current)) }
        }
        return out
    }
    private func turn(_ icon: String, _ label: String, _ by: Int) -> some View {
        IconCircle(icon: icon, label: label, size: 44) { withAnimation(Weight.fade) { turned = TripFit.month(month, by) } }
    }
    private func cell(_ d: TripDay, _ trip: BuiltTrip?, _ booked: Bool, first: Bool, last: Bool) -> some View {
        let on = d == picked, r: CGFloat = 22, starts = trip?.first == d || first, ends = trip?.last == d || last
        let ink: Color = on ? Ember.selectedText : d < today ? Ember.ink2 : Ember.ink
        return Button { withAnimation(Weight.fade) { tapped = d; turned = month } } label: {
            Text("\(d.d)").font(Typo.body.weight(d == today ? .bold : .regular)).monospacedDigit().foregroundStyle(ink)
                .frame(maxWidth: .infinity).frame(height: 44)
                .overlay(alignment: .bottom) { if booked { Circle().fill(on ? Ember.selectedText : Ember.ember).frame(width: 4, height: 4).padding(.bottom, 4) } }
                .background { if on { Circle().fill(Ember.selectedFill) } else if d == today { Circle().strokeBorder(Ember.ink2, lineWidth: 1.5) } }
                // The trip runs through its days as one band.
                .background { if trip != nil { UnevenRoundedRectangle(topLeadingRadius: starts ? r : 0, bottomLeadingRadius: starts ? r : 0, bottomTrailingRadius: ends ? r : 0, topTrailingRadius: ends ? r : 0, style: .continuous).fill(Ember.deckB) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([d.heading, trip?.title, booked ? String(localized: "Something in your calendar") : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("trips.month.\(d)")
    }
}

/// The day tapped: where they're eating, what's booked, in the order of the day. A place opens.
private struct TripMonthDay: View {
    let day: TripDay
    let trip: BuiltTrip?
    @ObservedObject private var diary = TripDiary.shared
    @ObservedObject private var tables = Tables.shared

    private enum What { case meal(TripMeal, TripSpot), event(String, String, String), table(BookedTable) }
    private struct Item: Identifiable { let id: String, at: Date, what: What }
    private var items: [Item] {
        var out: [Item] = [], ids = Set<String>()
        let plan = trip?.days.first { $0.day == day }, city = plan?.cities.last, zone = city?.zone ?? .current
        // Booked through Chili. The same table in their calendar isn't a second one.
        let mine = tables.all.filter { $0.want.day == day }
        for m in plan?.meals ?? [] {
            switch m.what {
            case .spot(let s):
                // That place is booked now, or that meal is somewhere else: the table takes the plan's row.
                let at = m.at ?? day.at(TripFit.window(m.slot).likes, zone)
                if mine.contains(where: { AskDiary.sameName($0.place.name, s.name) || abs($0.date.timeIntervalSince(at)) < 2 * 3600 }) { continue }
                out.append(Item(id: m.id, at: at, what: .meal(m, s)))
            case .booked(let id, let name, let at): ids.insert(id); out.append(Item(id: id, at: at, what: .event(name, String(localized: "Already booked, \(TripWords.time(at, m.city))"), "calendar")))
            }
        }
        for t in mine { out.append(Item(id: "table-" + t.id.uuidString, at: t.date, what: .table(t))) }
        guard let r = diary.read else { return out.sorted { $0.at < $1.at } }
        for t in r.tables where TripDay(t.start, t.city?.zone ?? zone) == day && !mine.contains(where: { AskDiary.sameName($0.place.name, t.name) }) && ids.insert(t.id).inserted {
            out.append(Item(id: t.id, at: t.start, what: .event(t.name, String(localized: "Already booked, \(TripWords.time(t.start, t.city ?? city))"), "calendar")))
        }
        for x in r.rides where TripDay(x.leaves, x.timed ? (x.from?.zone ?? .current) : .current) == day && ids.insert(x.id).inserted {
            out.append(Item(id: x.id, at: x.leaves, what: .event(x.kind == .train ? String(localized: "Train to \(x.to.shown)") : String(localized: "Flight to \(x.to.shown)"), x.timed ? TripWords.time(x.leaves, x.from) : String(localized: "From your calendar"), x.kind == .train ? "tram.fill" : "airplane")))
        }
        for b in r.busy where !b.name.isEmpty && (b.days?.contains(day) ?? (TripDay(b.start, zone) == day)) && ids.insert(b.id).inserted {
            out.append(Item(id: b.id, at: b.days == nil ? b.start : day.at(0, zone), what: .event(b.name, b.days == nil ? String(localized: "\(TripWords.time(b.start, city)) to \(TripWords.time(b.end, city)), from your calendar") : String(localized: "All day, from your calendar"), "calendar")))
        }
        return out.sorted { $0.at < $1.at }
    }

    var body: some View {
        let items = self.items
        VStack(alignment: .leading, spacing: 4) {
            Text(day == TripDay(.now, .current) ? String(localized: "Today") : day.heading).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            if let trip { Text(trip.title).font(Typo.secondary).foregroundStyle(Ember.ink2) }
            if items.isEmpty { Text(trip == nil ? "Nothing booked." : "Nothing planned. You're travelling or busy.").font(Typo.body).foregroundStyle(Ember.ink2).padding(.top, 4) }
            ForEach(items) { i in
                switch i.what {
                case .meal(let m, let s): NavigationLink(value: Route.place(s.place(in: m.city))) { row(TripWords.when(m), s.name, more: true) { TripFace(spot: s) } }.buttonStyle(.plain)
                case .table(let t): NavigationLink(value: Route.place(t.place)) { TableRow(table: t) }.buttonStyle(.plain)
                case .event(let name, let line, let icon):
                    row(line, name, more: false) { Image(systemName: icon).scaledFont(18, .semibold, cap: 1.2).foregroundStyle(Ember.ink).frame(width: 52, height: 52).background(Ember.deckB, in: Corner.shape(Corner.small)) }
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("trips.ahead")
    }
    private func row<V: View>(_ over: String, _ name: String, more: Bool, @ViewBuilder face: () -> V) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                face().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(over).font(Typo.caption).foregroundStyle(Ember.ink2)
                    Text(name).font(Typo.headline).foregroundStyle(Ember.ink)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if more { EmberChevron() }
            }
            .frame(minHeight: 76)
            HStack(spacing: 16) { Color.clear.frame(width: 52, height: 0); Hairline() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
#endif
