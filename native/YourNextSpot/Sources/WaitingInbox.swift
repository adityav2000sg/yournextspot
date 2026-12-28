import SwiftUI

// MARK: - Waiting on you: one inbox on Home
//
// Everything that wants an answer from you, one question at a time on Home, newest first:
// - meals to rate: a calendar booking, a "How was it?" stay and last night's dinner at the same place on the same day
//   are one row, and its subtitle says where it came from,
// - shared visits a friend logged with you,
// - friend requests, imported spots still to rate, a trip and a spot you and a friend both want.
// Home shows the first as a card with its photo and its answer right there (five verdicts for a meal); the others wait
// behind it and the next comes up when you answer. "See all" opens the whole list as rows, to answer out of order.

/// The places you stayed long enough for "How was it?", kept in the app as well as the notification,
/// so Home can ask too. Taken back when you leave quickly, log the place, or say it wasn't a visit.
@MainActor
final class DwellLog: ObservableObject {
    static let shared = DwellLog()
    struct Stay: Codable, Hashable {
        let place: Place
        /// When the question is due: 45 minutes after you got there.
        let at: Date
    }
    @Published private(set) var stays: [Stay] = []
    private static let key = "dwell-stays.v1"
    /// A stay older than this has gone stale: the calendar or the evening check-in can ask instead.
    private static let keep: TimeInterval = 3 * 86400

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode([Stay].self, from: d) { stays = s }
    }

    func record(_ p: Place, at: Date) {
        stays.removeAll { $0.place.id == p.id || Date.now.timeIntervalSince($0.at) > Self.keep }
        stays.insert(Stay(place: p, at: at), at: 0)
        save()
    }

    func remove(_ placeID: String) {
        guard stays.contains(where: { $0.place.id == placeID }) else { return }
        stays.removeAll { $0.place.id == placeID }
        save()
    }

    /// The ones whose question has come up, and not too long ago.
    var due: [Stay] {
        let now = Date.now
        return stays.filter { $0.at <= now && now.timeIntervalSince($0.at) < Self.keep }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(stays) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    #if DEBUG
    /// Screenshots only: not saved, so a demo stay never turns up in a real session.
    func seedDemo(_ s: [Stay]) { stays = s }
    #endif
}

/// One thing waiting on you.
struct WaitingItem: Identifiable {
    enum Kind {
        /// A meal to rate. `bookings` are the calendar events behind it; `stayed` when a "How was it?" stay is too.
        case rate(place: Place, date: Date, bookings: [CalendarWatch.Booking], stayed: Bool)
        case invite(Outing)
        case friend(Friend)
        case imports(Int)
        case trip(Social.Trip)
        case match(Social.Want)
    }
    let id: String
    let kind: Kind
    let date: Date?

    /// In the middle of a sentence: "Then Odette and Mei".
    var name: String {
        switch kind {
        case .rate(let p, _, _, _): p.name
        case .invite(let o): o.place.name
        case .friend(let f): f.name.split(separator: " ").first.map(String.init) ?? f.name
        case .imports(let n): String(localized: "\(n) imported spots to rate")
        case .trip(let t): t.city
        case .match(let m): m.place.name
        }
    }
}

@MainActor
enum WaitingInbox {
    /// Every pending item, merged and in order: dated ones newest day first (on the same day, a meal to rate
    /// before a shared visit, then latest first), then the ones with no date.
    static func items() -> [WaitingItem] {
        let store = Store.shared, watch = CalendarWatch.shared, cal = Calendar.current
        let invites = OutingStore.shared.invites
        func key(_ id: String, _ d: Date) -> String { "\(id)|\(Int(cal.startOfDay(for: d).timeIntervalSince1970))" }
        // A shared visit at the same place and day is the same meal: answering the invite logs it.
        let invited = Set(invites.map { key($0.place.place.id, $0.visitDate) })

        struct Meal { let place: Place; var date: Date; var bookings: [CalendarWatch.Booking]; var stayed: Bool }
        var meals: [String: Meal] = [:]
        for b in watch.unlogged where b.date < .now && !CalendarWatch.isLogged(b, in: store) {
            let k = key(b.place.id, b.date)
            guard !invited.contains(k) else { continue }
            if meals[k] != nil { meals[k]?.bookings.append(b) } else { meals[k] = Meal(place: b.place, date: b.date, bookings: [b], stayed: false) }
        }
        for s in DwellLog.shared.due {
            if store.visits.contains(where: { $0.place.id == s.place.id && abs($0.visitDate.timeIntervalSince(s.at)) < 36 * 3600 }) { continue }
            let k = key(s.place.id, s.at)
            guard !invited.contains(k) else { continue }
            if meals[k] != nil { meals[k]?.stayed = true } else { meals[k] = Meal(place: s.place, date: s.at, bookings: [], stayed: true) }
        }

        var dated: [(item: WaitingItem, rank: Int)] = meals.map { k, m in
            (WaitingItem(id: "rate|" + k, kind: .rate(place: m.place, date: m.date, bookings: m.bookings, stayed: m.stayed), date: m.date), 0)
        }
        dated += invites.map { (WaitingItem(id: "invite|" + $0.id, kind: .invite($0), date: $0.visitDate), 1) }
        dated.sort { a, b in
            let da = cal.startOfDay(for: a.item.date!), db = cal.startOfDay(for: b.item.date!)
            if da != db { return da > db }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.item.date! > b.item.date!
        }

        var out = dated.map(\.item)
        out += store.incoming.map { WaitingItem(id: "friend|" + $0.id, kind: .friend($0), date: nil) }
        let queued = RateQueue.shared.places.count
        if queued > 0 { out.append(WaitingItem(id: "imports", kind: .imports(queued), date: nil)) }
        if let t = Social.shared.trip { out.append(WaitingItem(id: "trip|" + t.city, kind: .trip(t), date: nil)) }
        if let m = Social.shared.bothWant.first { out.append(WaitingItem(id: "match|" + m.id, kind: .match(m), date: nil)) }
        return out
    }

    /// "last night", "tonight", "yesterday", "on Sunday", "on 3 Dec": for the middle of a sentence.
    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        let evening = cal.component(.hour, from: d) >= 17
        if cal.isDateInToday(d) { return evening ? String(localized: "tonight") : String(localized: "today") }
        if cal.isDateInYesterday(d) { return evening ? String(localized: "last night") : String(localized: "yesterday") }
        return String(localized: "on \(dayName(d))")
    }

    /// "Sunday" within the last week, "3 Dec" before that.
    private static func dayName(_ d: Date) -> String {
        Date.now.timeIntervalSince(d) < 6 * 86400 ? d.formatted(.dateTime.weekday(.wide)) : d.formatted(.dateTime.day().month(.abbreviated))
    }

    /// The same, to start a line: "Last night", "Sunday", "3 Dec".
    static func whenStart(_ d: Date) -> String {
        let cal = Calendar.current
        let s = cal.isDateInToday(d) || cal.isDateInYesterday(d) ? when(d) : dayName(d)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    #if DEBUG
    /// Screenshots: -demo -pending N puts N things in the inbox, newest first: last night's dinner at the first
    /// hit-list spot (from the calendar and a stay, so one row), the demo shared visit, a stay two days ago,
    /// then calendar finds further back.
    static func seedDemo(_ n: Int, store: Store) async {
        guard AppConfig.demo, n > 0 else { return }
        await OutingStore.shared.load()
        // Never the same place twice: hit-list spots that a shared visit already covers are left out.
        let shared = Set(OutingStore.shared.invites.map { $0.place.name.lowercased() })
        let spots = store.wantToGo.filter { !shared.contains($0.name.lowercased()) }
        guard let first = spots.first else { return }
        let cal = Calendar.current
        func at(_ daysAgo: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        var bookings = [CalendarWatch.Booking(id: "demo-last-night", place: first, date: at(1, 20), title: "Dinner")]
        var stays = [DwellLog.Stay(place: first, at: at(1, 20, 45))]
        if n < 2 { OutingStore.shared.invites = [] }
        var left = n - min(n, 2)
        var i = 1
        if left > 0, spots.count > i {
            stays.append(DwellLog.Stay(place: spots[i], at: at(2, 13, 45)))
            left -= 1; i += 1
        }
        var daysAgo = 3
        while left > 0, spots.count > i {
            bookings.append(CalendarWatch.Booking(id: "demo-pending-\(i)", place: spots[i], date: at(daysAgo, i % 2 == 0 ? 13 : 19, 30),
                                                  title: i % 2 == 0 ? "Lunch" : "Dinner"))
            left -= 1; i += 1; daysAgo += 2
        }
        CalendarWatch.shared.seedDemo(bookings)
        DwellLog.shared.seedDemo(stays)
    }
    #endif
}

// MARK: - Home's deck and the full list's rows

/// Home: the first question on a card, the next ones waiting behind it.
struct WaitingDeck: View {
    let items: [WaitingItem]
    var onRate: () -> Void

    var body: some View {
        if let first = items.first {
            VStack(spacing: 14) {
                WaitingRow(item: first, expanded: true, front: true, behind: items.count - 1, expand: {}, present: { $0() }, onRate: onRate)
                    .id(first.id)
                    .transition(.nextCard)
                if let next = nextLine {
                    Text(next).font(.system(.footnote)).foregroundStyle(Ember.ink2)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity)
                        .contentTransition(.opacity)
                }
            }
            .animation(Weight.settle, value: first.id)
        }
    }

    /// "Then Odette and Atlas": what's behind, by name.
    private var nextLine: String? {
        let names = items.dropFirst().prefix(2).map(\.name)
        guard let a = names.first else { return nil }
        return names.count > 1 ? String(localized: "Then \(a) and \(names[1])") : String(localized: "Then \(a)")
    }
}

/// Every item as rows straight on the page: the first open (or the one you tapped), the rest slim.
struct WaitingRows: View {
    let items: [WaitingItem]
    /// Runs something that opens another screen; the full list closes itself first.
    var present: (@escaping () -> Void) -> Void = { $0() }
    var onRate: () -> Void
    @State private var open: String?

    private var current: String? { items.contains { $0.id == open } ? open : items.first?.id }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Hairline().padding(.leading, 70).transition(.opacity) }
                WaitingRow(item: item, expanded: item.id == current, expand: { open = item.id }, present: present, onRate: onRate)
                    .transition(.opacity)
            }
        }
        .animation(Weight.settle, value: current)
        .animation(Weight.settle, value: items.map(\.id))
    }
}

/// One thing waiting. As a row: open, with its answer underneath (five verdicts for a meal), or slim, with a small
/// capsule on the right. As Home's `front` card: its photo, its name on the shade, and the answer.
struct WaitingRow: View {
    let item: WaitingItem
    let expanded: Bool
    var front = false
    /// How many more are waiting behind the front card.
    var behind = 0
    var expand: () -> Void
    var present: (@escaping () -> Void) -> Void
    var onRate: () -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: Rating?
    @State private var taps = 0

    var body: some View {
        if front { card.sensoryFeedback(.selection, trigger: taps) } else { row }
    }

    // MARK: Home's card

    @ViewBuilder private var card: some View {
        if let place = photoPlace {
            QuestionCard(place: place, title: title, subtitle: subtitle, behind: behind, openPhoto: openPhoto) {
                if case .invite(let o) = item.kind, let f = o.invitedBy { face(f, 44) }
                else if case .match(let m) = item.kind, let f = m.friends.first { face(f.friend, 44) }
            } answer: {
                if case .rate = item.kind { QuestionLine(decline: String(localized: "I wasn't there"), hidden: picked != nil) { notAVisit() } }
                actions
            }
        } else {
            // A person, not a place: their face leads.
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    if case .friend(let f) = item.kind { Avatar(friend: f, size: 88).padding(.bottom, 8) }
                    Text(title).font(Typo.display(30)).tracking(-0.9).foregroundStyle(Ember.ink).lineLimit(2).multilineTextAlignment(.center)
                    Text(subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)
                actions
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18).padding(.top, 28).padding(.bottom, 18)
            .questionPlate(behind: behind)
        }
    }

    private func face(_ f: Friend, _ size: CGFloat) -> some View {
        Avatar(friend: f, size: size).overlay(Circle().strokeBorder(.white, lineWidth: 2.5).padding(-2.5))
    }

    /// The spot whose photo leads the card.
    private var photoPlace: Place? {
        switch item.kind {
        case .rate(let p, _, _, _): p
        case .invite(let o): o.place.place
        case .match(let m): m.place.place
        case .imports: RateQueue.shared.places.first
        case .trip(let t): t.places.first?.place.place
        case .friend: nil
        }
    }

    /// The photo opens what the card is about: the shared visit, the rating pass, the trip. Otherwise the spot's page.
    private var openPhoto: (() -> Void)? {
        switch item.kind {
        case .invite(let o): return { AppRouter.shared.openOuting = OutingRef(id: o.id) }
        case .imports: return { onRate() }
        case .trip: return { Social.shared.showTrip = true }
        default: return nil
        }
    }

    // MARK: A row

    private var row: some View {
        VStack(alignment: .leading, spacing: 12) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { taps += 1; tapRow() } label: {
                    HStack(spacing: 12) {
                        thumb.frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2).multilineTextAlignment(.leading)
                            Text(subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(expanded ? "" : (isInvite ? "Opens the shared visit" : "Shows the answers"))
                trailing
            }
            if expanded {
                actions.transition(.opacity)
            }
        }
        .padding(.vertical, expanded ? 16 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.selection, trigger: taps)
    }

    // MARK: What it says

    private var isInvite: Bool { if case .invite = item.kind { return true } else { return false } }

    private var title: String {
        switch item.kind {
        case .rate(let p, _, _, _): p.name
        case .invite(let o): o.place.name
        case .friend(let f): f.name
        case .imports(let n): String(localized: "\(n) imported spots to rate")
        case .trip(let t): String(localized: "In \(t.city)?")
        case .match(let m): m.place.name
        }
    }

    private var subtitle: String {
        switch item.kind {
        case .rate(_, let d, let bookings, _):
            bookings.isEmpty ? String(localized: "\(WaitingInbox.whenStart(d)), you were there")
                : String(localized: "\(WaitingInbox.whenStart(d)), from your calendar")
        case .invite(let o): String(localized: "\(o.inviterName) logged it with you \(WaitingInbox.when(o.visitDate))")
        case .friend: String(localized: "Wants to be friends")
        case .imports: String(localized: "One tap each and they're on your map")
        case .trip(let t): String(localized: "\(t.places.count) spots your friends love here")
        case .match(let m): m.friends.first.map { String(localized: "You and \($0.first) both want to try it") } ?? String(localized: "You and a friend both want to try it")
        }
    }

    @ViewBuilder private var thumb: some View {
        switch item.kind {
        case .rate(let p, _, _, _):
            PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 12)
                .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        case .invite(let o):
            if let f = o.invitedBy { Avatar(friend: f, size: 44) }
            else { PlaceThumb(place: o.place.place, size: CGSize(width: 120, height: 120), corner: 12).clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous)) }
        case .friend(let f): Avatar(friend: f, size: 44)
        case .imports: tile("hand.thumbsup.fill")
        case .trip: tile("airplane.arrival")
        case .match(let m):
            PlaceThumb(place: m.place.place, size: CGSize(width: 120, height: 120), corner: 12)
                .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        }
    }

    private func tile(_ icon: String) -> some View {
        Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.kicker)
            .frame(width: 44, height: 44)
            .background(Ember.wash, in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            .accessibilityHidden(true)
    }

    // MARK: Trailing: a capsule when slim, "Not a visit" when a meal is open

    @ViewBuilder private var trailing: some View {
        if expanded {
            if case .rate = item.kind {
                Button { notAVisit() } label: {
                    Image(systemName: "xmark").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                        .frame(width: 36, height: 36).background(Ember.wash, in: Circle())
                        .contentShape(Circle()).tapTarget()
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("I wasn't there")
                .transition(.opacity)
            }
        } else {
            capsule.transition(.opacity)
        }
    }

    @ViewBuilder private var capsule: some View {
        switch item.kind {
        case .match(let m):
            ShareLink(item: Social.planMessage(m)) { pill(String(localized: "Plan it")) }
                .simultaneousGesture(TapGesture().onEnded { taps += 1 })
        default:
            Button { capsuleTap() } label: { pill(capsuleTitle) }
                .buttonStyle(.pressable)
        }
    }

    private var capsuleTitle: String {
        switch item.kind {
        case .rate, .imports: String(localized: "Rate")
        case .invite: String(localized: "Add yours")
        case .friend: String(localized: "Say yes")
        case .trip: String(localized: "See it")
        case .match: String(localized: "Plan it")
        }
    }

    private func pill(_ t: String) -> some View {
        Text(t).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(minHeight: 36)
            .well(Capsule())
    }

    // MARK: Open: the answer

    @ViewBuilder private var actions: some View {
        switch item.kind {
        case .rate:
            VerdictButtons(picked: picked) { r in rate(r) }
        case .invite(let o):
            // Logged it yourself already: linking is one tap in the sheet, not a second rating.
            primary(o.yourMatch != nil ? String(localized: "Link my visit") : String(localized: "Add your rating")) { present { AppRouter.shared.openOuting = OutingRef(id: o.id) } }
        case .friend(let f):
            HStack(spacing: 10) {
                secondary(String(localized: "Not now")) { withAnimation(Weight.settle) { store.dropRequest(f) } }
                primary(String(localized: "Say yes")) { Task { await store.acceptRequest(f) } }
            }
        case .imports:
            primary(String(localized: "Rate them")) { present(onRate) }
        case .trip:
            primary(String(localized: "See your friends' picks")) { present { Social.shared.showTrip = true } }
        case .match(let m):
            ShareLink(item: Social.planMessage(m)) { primaryLabel(m.friends.first.map { String(localized: "Plan it with \($0.first)") } ?? String(localized: "Plan it with them")) }
                .simultaneousGesture(TapGesture().onEnded { taps += 1 })
        }
    }

    private func primary(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(t) }.buttonStyle(.ember)
    }

    private func primaryLabel(_ t: String) -> some View {
        Text(t).scaledFont(17, .semibold, cap: 1.6).foregroundStyle(Theme.onPrimary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, 12)
            .emberFill(Capsule())
    }

    private func secondary(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(t) }.buttonStyle(.well)
    }

    // MARK: Doing it

    private func tapRow() {
        if case .invite(let o) = item.kind { present { AppRouter.shared.openOuting = OutingRef(id: o.id) } } else if !expanded { expand() }
    }

    private func capsuleTap() {
        switch item.kind {
        case .rate: expand()
        case .invite(let o): present { AppRouter.shared.openOuting = OutingRef(id: o.id) }
        case .friend(let f): Task { await store.acceptRequest(f) }
        case .imports: present(onRate)
        case .trip: present { Social.shared.showTrip = true }
        case .match: break
        }
    }

    /// One tap: logged with just the verdict. The pick shows for a moment, then the row fades and the next moves up.
    private func rate(_ r: Rating) {
        guard picked == nil, case .rate(let place, let date, let bookings, _) = item.kind else { return }
        withAnimation(Weight.fade) { picked = r }
        Haptics.verdictSaved()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(Weight.settle) {
                Trips.quickRate(place, r, on: date, notify: false)
                for b in bookings { CalendarWatch.shared.finished(b, store: store) }
                DwellLog.shared.remove(place.id)
            }
            store.banner = String(localized: "\(place.name): \(r.word). Add photos and dishes any time.")
        }
    }

    private func notAVisit() {
        guard case .rate(let place, _, let bookings, _) = item.kind else { return }
        withAnimation(Weight.settle) {
            for b in bookings { CalendarWatch.shared.hide(b) }
            DwellLog.shared.remove(place.id)
        }
    }
}

// MARK: - Home's section and the full list

/// Home: things waiting on you, one question at a time. The section isn't there at all when nothing is.
struct OnYourPlate: View {
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var dwell = DwellLog.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var social = Social.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var outings = OutingStore.shared
    var onRate: () -> Void
    @State private var showAll = false

    var body: some View {
        let items = WaitingInbox.items()
        // Always a stack, even an empty one: the full list hangs on it and must outlive the last answer.
        VStack(alignment: .leading, spacing: 0) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        EmberTitle(title: String(localized: "Waiting on you"))
                        Spacer(minLength: 8)
                        if items.count > 1 {
                            TextLink(title: String(localized: "See all \(items.count)")) { showAll = true }
                                .monospacedDigit()
                        }
                    }
                    WaitingDeck(items: items, onRate: onRate)
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: items.isEmpty)
        .sheet(isPresented: $showAll) { WaitingAllView(onRate: onRate).environmentObject(store) }
        .task { await outings.load() }
    }
}

/// "See all": everything waiting, as rows.
struct WaitingAllView: View {
    var onRate: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var dwell = DwellLog.shared
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var social = Social.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var outings = OutingStore.shared

    var body: some View {
        let items = WaitingInbox.items()
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").scaledFont(34, cap: 1.35).foregroundStyle(Ember.kicker)
                            Text("All caught up").font(Typo.title).foregroundStyle(Ember.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80)
                        .transition(.opacity)
                    } else {
                        WaitingRows(items: items, present: { action in
                            // The other screen opens from the app's root, so this one gets out of the way first.
                            dismiss()
                            Task { @MainActor in try? await Task.sleep(for: .milliseconds(450)); action() }
                        }, onRate: onRate)
                        .transition(.opacity)
                    }
                }
                .animation(Weight.fade, value: items.isEmpty)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 16)
            }
            // Pulled down: friends' tags, your visits (something logged on another phone answers a row) and the calendar.
            .refreshable { await outings.load(); await store.refresh(); await watch.scan(store: store) }
            .background(Theme.ground)
            .navigationTitle("Waiting on you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationBackground(Theme.ground)
    }
}
