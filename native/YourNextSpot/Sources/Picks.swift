import SwiftUI

// MARK: - Free picks: the one place that counts them
//
// Recommend's top pick and Surprise share three picks on the house; after that they're part of Chili Pro. Opening Recommend
// is one pick however much you change in it, and each Another is one. A pick is used
// when a real place with a vote behind it is on screen, never for an empty answer or while you're offline, and the same
// place again the same day is the same pick. Kept on the phone, through signing out. App Clips never count.

extension Pro {
    nonisolated static let freePicks = 3
    /// The offer, once, straight after setup. False here switches it off everywhere.
    nonisolated static let offersAfterSetup = true

    /// Another pick can be shown. With no plan to buy (the App Store returned none, or hasn't answered), nothing locks:
    /// picks go on counting, and the lock starts once there are prices.
    var canPick: Bool { active || PickCount.shared.used < Self.freePicks || PickCount.off || !canBuy }
    /// The free ones are gone and the prices are still on their way: worth a moment's wait before choosing.
    var worthWaiting: Bool { !active && !canBuy && loadingPlans && !PickCount.off && PickCount.shared.used >= Self.freePicks }
    /// This one can: you've already had it today, or there's one left.
    func canPick(_ p: Place) -> Bool { canPick || PickCount.shared.had(p) }
    /// It's on screen, with its vote.
    func usedPick(_ p: Place) { if !active { PickCount.shared.use(p) } }
    /// Asking Chili shares the same three. The same question again the same day is the same one.
    func canAsk(_ q: String) -> Bool { canPick || PickCount.shared.had(asking: q) }
    func usedAsk(_ q: String) { if !active { PickCount.shared.use(asking: q) } }
    /// The one that used up the last of them: say so on it.
    func wasLastFree(_ p: Place) -> Bool { !active && !canPick && PickCount.shared.isLast(p) }
}

@MainActor
final class PickCount: ObservableObject {
    static let shared = PickCount()
    private struct Kept: Codable { var used = 0; var day = ""; var today: [String] = []; var last: [String] = [] }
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

    private init() {
        kept = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        #if DEBUG
        // UI tests: `-picks 2` starts with two already used. `-picks` with anything else leaves what's kept.
        if let n = Launch.value("-picks").flatMap(Int.init) { kept = Kept(used: n) }
        #endif
    }

    var used: Int { kept.used }

    /// One place can come from Apple, a guide or a friend under different ids, so its name counts too.
    private static func keys(_ p: Place) -> [String] { [p.id, p.name.lowercased()] }
    private static var day: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    func had(_ p: Place) -> Bool { kept.day == Self.day && Self.keys(p).contains { kept.today.contains($0) } }
    private static func keys(_ q: String) -> [String] { ["ask|" + q.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)] }
    func had(asking q: String) -> Bool { kept.day == Self.day && kept.today.contains(Self.keys(q)[0]) }
    func isLast(_ p: Place) -> Bool { kept.day == Self.day && Self.keys(p).contains { kept.last.contains($0) } }

    fileprivate func use(_ p: Place) { use(Self.keys(p), had(p)) }
    fileprivate func use(asking q: String) { use(Self.keys(q), had(asking: q)) }
    private func use(_ keys: [String], _ had: Bool) {
        guard !Self.off, Connectivity.shared.online, !Launch.has("-offline"), !had, kept.used < Pro.freePicks else { return }
        if kept.day != Self.day { kept.day = Self.day; kept.today = [] }
        kept.today += keys
        kept.used += 1
        if kept.used == Pro.freePicks { kept.last = keys }
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

#if !APPCLIP
/// Where Recommend's top pick would be, once the free ones are used: one quiet row. Everything under it is as it was.
struct MorePicksRow: View {
    @State private var offering = false
    var body: some View {
        Button { offering = true } label: {
            VStack(spacing: 0) {
                Hairline()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("As many picks as you like").font(Typo.headline).foregroundStyle(Ember.ink)
                        Text("You've had your three free ones.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    ProPill()
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true)
                }
                .padding(.vertical, 14)
                Hairline()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("morePicks")
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .picks) }
    }
}
#endif
