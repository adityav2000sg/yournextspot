import SwiftUI

#if !APPCLIP
// MARK: - What's agreed already: a table booked in Chili, or a day picked with a friend in a chat

/// Trips, its month and a trip's own page all show these, the same way. A table opens its place, a plan opens its chat, at its own card.
struct Ahead: Identifiable, Equatable {
    enum What: Equatable { case table(BookedTable), plan(ChatPlan, Friend) }
    let what: What
    let day: TripDay
    /// Minutes into the day. Nil: only the day is picked.
    let minutes: Int?

    var id: String { switch what { case .table(let t): "t-" + t.id.uuidString; case .plan(let p, _): "p-" + p.id } }
    var place: Place { switch what { case .table(let t): t.place; case .plan(let p, _): p.card.place } }
    var route: Route { switch what { case .table(let t): .place(t.place); case .plan(let p, let f): .plan(f, p.card.id) } }
    /// Whose it is, above its name.
    var label: String { switch what { case .table: String(localized: "Your table"); case .plan(_, let f): waiting ? String(localized: "Your plan with \(f.short), no answer yet") : String(localized: "Your plan with \(f.short)") } }
    /// The friend hasn't said yes to it.
    private var waiting: Bool { if case .plan(let p, let f) = what { f.crewId == nil && !p.card.wants.contains(f.id) } else { false } }
    /// "Friday 8 January, 20:00", or the day alone.
    @MainActor var when: String { minutes.map { "\(TableTalk.day(day)), \(TableTalk.clock($0))" } ?? TableTalk.day(day) }
    /// The moment, by the clock on the wall there. With no time picked, when people usually go to a place like that.
    func at(_ zone: TimeZone) -> Date {
        if case .table(let t) = what { return t.date }
        return day.at(minutes.map { Double($0) / 60 } ?? (place.experience == .coffee ? 11 : place.experience == .bar ? 20 : 19), zone)
    }
    /// It stands in for a meal of a trip: the same place, or that meal's time is spent here.
    @MainActor func takes(_ name: String, at then: Date, _ zone: TimeZone) -> Bool { AskDiary.sameName(place.name, name) || abs(at(zone).timeIntervalSince(then)) < 2 * 3600 }

    /// Everything still to come and earlier today, soonest first. A plan with a table booked for it that day is the table.
    @MainActor static var all: [Ahead] {
        let tables = !Tables.isOn ? [] : Tables.shared.all.compactMap { t in t.want.day.map { Ahead(what: .table(t), day: $0, minutes: t.want.minutes) } }
        let plans = !Chats.isOn ? [] : Chats.shared.agreed.compactMap { p -> Ahead? in
            let d = (p.card.day ?? "").split(separator: "-").compactMap { Int($0) }, t = (p.card.time ?? "").split(separator: ":").compactMap { Int($0) }
            guard d.count == 3, let f = Chats.shared.partner(p.chat) else { return nil }
            let day = TripDay(d[0], d[1], d[2])
            guard !tables.contains(where: { $0.day == day && AskDiary.sameName($0.place.name, p.card.place.name) }) else { return nil }
            return Ahead(what: .plan(p, f), day: day, minutes: t.count == 2 ? t[0] * 60 + t[1] : nil)
        }
        return (tables + plans).sorted { ($0.day, $0.minutes ?? 1440, $0.id) < ($1.day, $1.minutes ?? 1440, $1.id) }
    }
    @MainActor static func on(_ day: TripDay) -> [Ahead] { all.filter { $0.day == day } }
    /// Not over yet.
    @MainActor static var coming: [Ahead] {
        all.filter { a in switch a.what { case .table(let t): t.ends > .now; case .plan(let p, _): !ChatDay.over(p.card) } }
    }
}

/// One of them on Trips: its picture, when and with whom, and the name.
struct AheadRow: View {
    let ahead: Ahead
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PlaceThumb(place: ahead.place, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ahead.when).font(Typo.caption).foregroundStyle(Ember.ink2)
                    Text(ahead.place.name).font(Typo.headline).foregroundStyle(Ember.ink)
                    Text(ahead.label).font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                EmberChevron()
            }
            .padding(.vertical, 12)
            HStack(spacing: 16) { Color.clear.frame(width: 52, height: 0); Hairline() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
#endif
