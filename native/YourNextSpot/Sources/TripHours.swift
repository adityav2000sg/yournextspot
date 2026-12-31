import SwiftUI

#if !APPCLIP
// MARK: - One day of a trip by the hour, the way a calendar shows it: where they're eating beside what's already in it

struct TripHours: View {
    let trip: BuiltTrip
    let day: TripDayPlan
    var went: [String: Visit] = [:]
    @ObservedObject private var diary = TripDiary.shared
    @ObservedObject private var tables = Tables.shared
    @ObservedObject private var chats = Chats.shared
    /// An hour, taller with bigger text so a name still fits in its place.
    @ScaledMetric(relativeTo: .headline) private var hour: CGFloat = 64
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 52

    private enum What { case spot(TripMeal, TripSpot), event, ahead(Ahead) }
    private struct Block: Identifiable { let id: String, name: String, line: String, from: Double, to: Double, what: What }
    private var zone: TimeZone { day.cities.last?.zone ?? .current }
    /// As the calendar is now, or as it was when the trip was made.
    private var events: [TripFixed] { (diary.on(trip)[day.day] ?? day.fixed ?? []).filter { !$0.stay } }
    private func clock(_ d: Date) -> Double { d.timeIntervalSince(day.day.at(0, zone)) / 3600 }

    private var blocks: [Block] {
        // Booked through Chili, or agreed in a chat. The same table in their calendar isn't a second one, and the meal it takes the place of goes.
        let mine = trip.cancelled != nil ? [] : Ahead.on(day.day)
        let known = Set(self.events.map(\.id)), city = day.cities.last
        let events = self.events.filter { e in !(e.table && mine.contains { AskDiary.sameName($0.place.name, e.name) }) }
        var out = events.filter { $0.days == nil }.map { e in
            Block(id: "e-" + e.id, name: e.name, line: "\(TripWords.time(e.start, city)) – \(TripWords.time(e.end, city))", from: clock(e.start), to: clock(e.end), what: .event)
        }
        for m in day.meals {
            switch m.what {
            case .booked(let id, let name, let at): if !known.contains(id), !mine.contains(where: { AskDiary.sameName($0.place.name, name) }) { out.append(Block(id: "e-" + id, name: name, line: TripWords.time(at, m.city), from: clock(at), to: clock(at) + 2, what: .event)) }
            case .spot(let s):
                let w = TripFit.window(m.slot), a = m.at.map(clock) ?? w.likes
                if went[s.id] == nil, mine.contains(where: { $0.takes(s.name, at: m.at ?? day.day.at(w.likes, zone), zone) }) { continue }
                out.append(Block(id: m.id, name: s.name, line: TripWords.when(m), from: a, to: a + w.length, what: .spot(m, s)))
            }
        }
        for a in mine { out.append(Block(id: a.id, name: a.place.name, line: a.label, from: clock(a.at(zone)), to: clock(a.at(zone)) + 2, what: .ahead(a))) }
        return out.map { b in Block(id: b.id, name: b.name, line: b.line, from: max(0, min(23.5, b.from)), to: max(0.5, min(24, b.to)), what: b.what) }.sorted { ($0.from, $0.id) < ($1.from, $1.id) }
    }

    var body: some View {
        let blocks = self.blocks, whole = events.filter { $0.days != nil }
        let first = Int(min(9, blocks.map(\.from).min() ?? 9)), last = Int(max(22, blocks.map(\.to).max() ?? 22).rounded(.up))
        // Nothing thinner than its own name.
        let least = Double(44 / hour), lanes = TripFit.lanes(blocks.map { ($0.from, max($0.to, $0.from + least)) })
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(day.day.heading).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                ForEach(whole) { e in Text(e.name).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                if blocks.isEmpty { Text("Nothing planned. You're travelling or busy.").font(Typo.body).foregroundStyle(Ember.ink2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            GeometryReader { g in
                let room = max(80, g.size.width - side - 8)
                ZStack(alignment: .topLeading) {
                    ForEach(first...last, id: \.self) { h in
                        HStack(spacing: 8) {
                            Text(name(h)).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).frame(width: side, alignment: .leading)
                            Hairline()
                        }
                        .frame(height: 16).offset(y: CGFloat(h - first) * hour).accessibilityHidden(true)
                    }
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { i, b in
                        let l = lanes[i], w = room / CGFloat(l.of)
                        block(b).frame(width: w - (l.lane < l.of - 1 ? 4 : 0), height: max(44, CGFloat(b.to - b.from) * hour - 4))
                            .offset(x: side + 8 + w * CGFloat(l.lane), y: CGFloat(b.from - Double(first)) * hour + 10)
                    }
                }
            }
            .frame(height: CGFloat(last - first) * hour + 24)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("trip.hours")
    }

    private func name(_ h: Int) -> String {
        var f = Date.FormatStyle.dateTime.hour(); f.timeZone = TimeZone(identifier: "UTC")!
        return Date(timeIntervalSince1970: Double(h % 24) * 3600).formatted(f)
    }
    @ViewBuilder private func block(_ b: Block) -> some View {
        switch b.what {
        case .spot(let m, let s): NavigationLink(value: Route.place(went[s.id]?.place ?? s.place(in: m.city))) { face(b, mine: false) }.buttonStyle(.plain).accessibilityIdentifier("trip.hours.spot")
        case .ahead(let a): NavigationLink(value: a.route) { face(b, mine: true) }.buttonStyle(.plain).accessibilityIdentifier("trip.hours.table")
        case .event: face(b, mine: true).accessibilityIdentifier("trip.hours.event")
        }
    }
    /// Chili's picks are filled. What was theirs already is only outlined.
    private func face(_ b: Block, mine: Bool) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(mine ? Ember.ink3 : Ember.ember).frame(width: 4)
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 0) { Text(b.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1); Text(b.line).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1) }
                Text(b.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        // Solid under the wash, or the hour lines run through the words.
        .background(mine ? Ember.wash : Ember.deckB)
        .background(Theme.ground)
        .clipShape(Corner.shape(Corner.small))
        .contentShape(Corner.shape(Corner.small))
        .accessibilityElement(children: .combine)
    }
}
#endif
