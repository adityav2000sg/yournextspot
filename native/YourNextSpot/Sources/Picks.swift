import SwiftUI

// MARK: - Free picks: the one place that counts them
//
// Recommend's top pick and Surprise share three picks a month on the house; after that they're part of Chili Pro until
// the next calendar month, on the phone's own clock. Opening Recommend
// is one pick however much you change in it, and each Another is one. A pick is used
// when a real place with a vote behind it is on screen, never for an empty answer or while you're offline, and the same
// place again the same day is the same pick. Kept on the phone, through signing out. App Clips never count.

extension Pro {
    nonisolated static let freePicks = 3
    /// The offer, once, straight after setup. False here switches it off everywhere.
    nonisolated static let offersAfterSetup = true

    /// Another pick can be shown. With no plan to buy (the App Store returned none, or hasn't answered), nothing locks:
    /// picks go on counting, and the lock starts once there are prices.
    var canPick: Bool { works || PickCount.shared.used < Self.freePicks || PickCount.off || !canBuy }
    /// The free ones are gone and the prices are still on their way: worth a moment's wait before choosing.
    var worthWaiting: Bool { !works && !canBuy && loadingPlans && !PickCount.off && PickCount.shared.used >= Self.freePicks }
    /// This one can: you've already had it today, or there's one left.
    func canPick(_ p: Place) -> Bool { canPick || PickCount.shared.had(p) }
    /// It's on screen, with its vote.
    func usedPick(_ p: Place) { if active { ProTally.picked(p) } else if !notSold { PickCount.shared.use(p) } }
    /// Asking Chili shares the same three, one for each conversation however long it goes on (AskTalk.isPaid). The same
    /// question again the same day is the same one.
    func canAsk(_ q: String) -> Bool { canPick || PickCount.shared.had(asking: q) }
    /// True when one of the free ones really went on it.
    @discardableResult func usedAsk(_ q: String) -> Bool {
        if active { ProTally.asked(q); return false }
        return !notSold && PickCount.shared.use(asking: q)
    }
    /// The one that will use up the last of them, for a page that's made ready before it's on screen. Offline nothing is used.
    func willBeLastFree(_ p: Place) -> Bool {
        !works && canBuy && !notSold && !PickCount.off && PickCount.counts && PickCount.shared.used == Self.freePicks - 1 && !PickCount.shared.had(p)
    }
    /// The one that used up the last of them: say so on it.
    func wasLastFree(_ p: Place) -> Bool { !works && !canPick && PickCount.shared.isLast(p) }
}

@MainActor
final class PickCount: ObservableObject {
    static let shared = PickCount()
    /// `month` is the latest one a pick was used in, as months since year 0. Only a later one starts again, so moving the
    /// clock back gives nothing.
    private struct Kept: Codable { var used = 0; var day = ""; var today: [String] = []; var last: [String] = []; var month: Int? }
    private static let key = "picks.free"
    @Published private var kept: Kept

    /// The Clip can't sell anything, and screenshots have no account: neither counts (unless `-picks` says to).
    static let off: Bool = {
        #if APPCLIP
        return true
        #else
        return AppConfig.demo && !Launch.has("-picks")
        #endif
    }()

    /// Not while you're offline.
    static var counts: Bool { Connectivity.shared.online && !Launch.has("-offline") }

    private init() {
        kept = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        // Counted before picks came back each month: they belong to the month of the last one.
        if kept.month == nil, kept.used > 0 {
            let d = kept.day.split(separator: "-").compactMap { Int($0) }
            // (No later than now: that date was written in the phone's own calendar.)
            kept.month = d.count == 3 ? min(d[0] * 12 + d[1], Self.month) : Self.month
        }
        #if DEBUG
        // UI tests: `-picks 2` starts with two already used. `-picks` with anything else leaves what's kept.
        if let n = Launch.value("-picks").flatMap(Int.init) { kept = Kept(used: n, month: Self.month) }
        #endif
    }

    var used: Int { newMonth ? 0 : kept.used }
    private var newMonth: Bool { kept.month.map { Self.month > $0 } ?? false }

    /// One place can come from Apple, a guide or a friend under different ids, so its name counts too.
    private static func keys(_ p: Place) -> [String] { [p.id, p.name.lowercased()] }
    private static var day: String {
        let c = date
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    static var month: Int { (date.year ?? 0) * 12 + (date.month ?? 0) }
    /// Always the Gregorian calendar, so switching the phone's calendar doesn't look like another month.
    private static var date: DateComponents {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        var now = Date.now
        #if DEBUG
        // UI tests: `-monthsOn 1` is next month, `-monthsOn -1` a clock moved back.
        if let n = Launch.value("-monthsOn").flatMap(Int.init) { now = cal.date(byAdding: .month, value: n, to: now) ?? now }
        #endif
        return cal.dateComponents([.year, .month, .day], from: now)
    }
    func had(_ p: Place) -> Bool { kept.day == Self.day && Self.keys(p).contains { kept.today.contains($0) } }
    private static func keys(_ q: String) -> [String] { ["ask|" + q.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)] }
    func had(asking q: String) -> Bool { kept.day == Self.day && kept.today.contains(Self.keys(q)[0]) }
    func isLast(_ p: Place) -> Bool { !newMonth && kept.day == Self.day && Self.keys(p).contains { kept.last.contains($0) } }

    fileprivate func use(_ p: Place) { use(Self.keys(p), had(p)) }
    /// Looked at in passing on the way to Surprise me, which counts its own: the one just used isn't.
    func giveBack(_ p: Place) {
        guard !Self.off, !newMonth, kept.used > 0, had(p) else { return }
        let gone = Set(Self.keys(p))
        kept.today.removeAll { gone.contains($0) }
        kept.last.removeAll { gone.contains($0) }
        kept.used -= 1
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
    fileprivate func use(asking q: String) -> Bool { use(Self.keys(q), had(asking: q)) }
    @discardableResult private func use(_ keys: [String], _ had: Bool) -> Bool {
        guard !Self.off, Self.counts, !had, used < Pro.freePicks else { return false }
        if newMonth { kept.used = 0; kept.last = [] }
        kept.month = max(kept.month ?? 0, Self.month)
        if kept.day != Self.day { kept.day = Self.day; kept.today = [] }
        kept.today += keys
        kept.used += 1
        if kept.used == Pro.freePicks { kept.last = keys }
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: Self.key) }
        return true
    }
}

#if !APPCLIP
/// Where Recommend's top pick would be, once the free ones are used: one quiet row. Everything under it is as it was.
/// The page puts up the offer, not this row: the row goes the moment you're Pro, and would take the going-Pro moment with it.
struct MorePicksRow: View {
    @Binding var offering: Bool
    var body: some View {
        Button { offering = true } label: {
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("As many picks as you like").font(Typo.headline).foregroundStyle(Ember.ink)
                        Text("You've had your three free ones this month.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    ProPill()
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true)
                }
                .padding(.vertical, 16)
                Hairline()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("morePicks")
    }
}
#endif
