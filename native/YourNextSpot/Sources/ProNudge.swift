#if !APPCLIP
import SwiftUI
import StoreKit

// MARK: - What Chili asks for by itself when it opens
//
// One thing each time Chili opens, once there's a page to see and nothing in the way, and never when it was opened for
// something (a link, an alert, a widget) or What's new just played. Opening: a fresh start, or back after five minutes away.
//  - a picture that sells Pro, then the plans (ProPromo, without Pro) and Apple's own rating request taking turns (ProTiming),
//  - in the free time (a month): two days before it ends and one, what it did for them and when it ends (ProFilm).
// See them: -demo -onboarded YES -proNudge offer (or renewing, or leaving), with -proTally full.

@MainActor
final class ProNudge: ObservableObject {
    static let shared = ProNudge()
    /// The price screen, up by itself.
    @Published var offering = false
    /// The free week's reminder.
    @Published var ending: Week?
    struct Week: Identifiable { let ends: Date, renews: Bool; var id: Date { ends } }

    /// This opening of Chili is for something else.
    private var taken = false, looked = false, shown = false
    /// This opening has had its one thing: the others leave it alone.
    private(set) var used = false
    private var left: Date?, tapped = false, opening = 0
    private let d = UserDefaults.standard
    private init() {}

    // MARK: Which opening this is

    /// Went out of sight. Back within five minutes, it's still the same visit.
    func away() { left = .now; taken = false; tapped = false }
    /// Chili was opened for something, or something else has had this opening.
    func take() { taken = true }
    /// Another question Chili asks by itself has come up: that's this opening's one thing.
    func use() { taken = true; used = true }
    /// The alert about the free week, tapped: that's what it was opened for.
    func tappedAlert() { taken = true; tapped = true; Task { await showTapped() } }

    func opened(calm here: @escaping () -> Bool) {
        // Tapped from the background, `taken` can come before this: only a visit that's really over starts a new one.
        if let l = left { left = nil; if Date.now.timeIntervalSince(l) >= ProTiming.away { looked = false; shown = false; used = false; opening += 1 } else { return } }
        guard !looked else { return }
        looked = true
        Task { await look(opening, here) }
    }

    private func look(_ mine: Int, _ here: () -> Bool) async {
        let started = Date.now
        try? await Task.sleep(for: .seconds(1))
        if tapped { await showTapped(); return }
        // The two questions Chili asks once ever go first, or with one of these at every opening they'd never get a turn.
        // (They're only asked on a fresh start.)
        if opening == 0, await onceFirst() { return }
        #if DEBUG
        if let v = Launch.value("-proNudge") {
            guard !taken else { return }
            used = true
            if v == "offer" { await Pro.shared.loadPlans(); offering = true } else { ending = Week(ends: .now + 47 * 3600, renews: v == "renewing") }
            return
        }
        #endif
        guard !AppConfig.demo else { return }
        /// Still that opening, nothing begun, and they haven't been waiting on a slow line for it.
        func calm() -> Bool {
            !taken && mine == opening && here() && Date.now.timeIntervalSince(started) < 8 && UIApplication.shared.applicationState == .active
                && AppNews.shared.opening == nil && GoingPro.shared.opening == nil && !GoingPro.shared.asking && InviteWaiting.ask == nil
                // Sheets on their way up count too; whatever else the router is about to open has already taken this opening.
                && AppRouter.shared.openOuting == nil && AppRouter.shared.fullCard == nil && GoingPro.nothingOpen
        }
        guard calm() else { return }
        await Pro.shared.refresh()
        if let w = week, let n = ProTiming.reminder(ends: w.ends, renews: w.renews, now: .now) {
            guard reminded != mark(w, n) else { return }
            await ByItself.open(if: { calm() }) {
                reminded = mark(w, n)
                used = true
                ending = w
            }
            return
        }
        guard Store.shared.spotCount >= ProTiming.places else { return }
        if turn == .offer {
            // Pro given to the account since it was last open (First Edition, a free month).
            await Session.shared.refresh()
            if !Pro.shared.canBuy { await Pro.shared.loadPlans() }
        }
        guard calm() else { return }
        let now = turn
        switch now {
        case .offer:
            guard Pro.shared.canBuy, await ByItself.open(if: { calm() }, {
                used = true
                offering = true
            }) else { return }
        case .rate:
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
            // Apple decides whether it shows, and never says.
            used = true
            ReviewAsk.asked()
            AppStore.requestReview(in: scene)
        case nil: break
        }
        seen = ProTiming.next(seen, did: now)
    }

    /// "Been out with friends before?" or the photo question is still to come, so this opening is theirs (YourNextSpotApp asks them).
    private func onceFirst() async -> Bool {
        let past = PastVisits.shared
        if past.mayOffer { await past.load(); if !past.open.isEmpty { return true } }
        return !AppConfig.demo && !Store.shared.visits.isEmpty && AccountChoice.due(Session.shared.user)
    }

    // MARK: Offering

    private var seen: ProTiming.Seen {
        get { d.data(forKey: "pro.nudge").flatMap { try? JSONDecoder().decode(ProTiming.Seen.self, from: $0) } ?? ProTiming.Seen() }
        set { if let v = try? JSONEncoder().encode(newValue) { d.set(v, forKey: "pro.nudge") } }
    }
    /// How often, as the server last said. Kept with the account, so it holds without signal too.
    private var every: Int { Session.shared.user?.proAskEvery ?? 1 }
    /// Different days they've logged on. Visits from before Chili kept that go by their own day. The places named in setup don't count.
    private var days: Int { ProTiming.days(Store.shared.visits.filter { !$0.isUndated }.map { $0.loggedAt ?? $0.visitDate }) }
    private var turn: ProTiming.Turn? {
        ProTiming.turn(seen, places: Store.shared.spotCount, days: days, sells: !Pro.shared.active, ratingDue: ReviewAsk.due(logs: Store.shared.visits.count), every: every)
    }
    /// Another place about to put up the price screen without being asked (a good answer in Ask) checks this first: not when
    /// it has been up on this opening, not before their third place or second day, not when the server has switched it off.
    var mayOffer: Bool { !Pro.shared.active && !AppConfig.demo && !shown && every > 0 && Store.shared.spotCount >= ProTiming.places && days >= ProTiming.days }
    /// The price screen is up, asked for or not.
    func priceShown() { shown = true }

    /// The friends discount is on screen: no rating for the rest of the day, so the two never look like a trade.
    func discountShown() { d.set(Date.now, forKey: "pro.discountShown") }
    var discountToday: Bool { (d.object(forKey: "pro.discountShown") as? Date).map { Calendar.current.isDateInToday($0) } ?? false }

    // MARK: The free week's end

    private var week: Week? {
        guard let c = Pro.shared.current, c.trial, let e = c.expires, e > .now else { return nil }
        return Week(ends: e, renews: c.renews)
    }
    private var reminded: String { get { d.string(forKey: "pro.reminded") ?? "" } set { d.set(newValue, forKey: "pro.reminded") } }
    private func mark(_ w: Week, _ n: Int) -> String { "\(Int(w.ends.timeIntervalSince1970))|\(n)" }

    /// Whatever the hour, and even over a page they'd left open: they asked for it.
    private func showTapped() async {
        guard tapped, UIApplication.shared.applicationState != .background else { return }
        await Pro.shared.refresh()
        guard tapped, let w = week else { tapped = false; return }
        tapped = false
        if let n = ProTiming.reminder(ends: w.ends, renews: w.renews, now: .now) { reminded = mark(w, n) }
        if GoingPro.nothingOpen { ending = w }
    }
}

/// On the tabs: starts looking when Chili opens, and holds what comes up.
struct ProNudgeHooks: ViewModifier {
    let tab: String
    @ObservedObject private var nudge = ProNudge.shared
    @Environment(\.scenePhase) private var phase
    @State private var here = Here()
    /// The tab as it is a moment later, not as it was when Chili opened. On Ask they may be halfway through a question.
    private final class Here { var tab = "home"; var calm: Bool { tab != "ask" && tab != "trips" } }

    func body(content: Content) -> some View {
        content
            .onAppear { here.tab = tab; nudge.opened { here.calm } }
            .onChange(of: tab) { _, t in here.tab = t }
            .onChange(of: phase) { _, p in
                if p == .background { nudge.away() }
                if p == .active { nudge.opened { here.calm } }
            }
            // A widget, Siri, a shared screenshot or an alert sending them somewhere.
            .onReceive(AppRouter.shared.objectWillChange) { nudge.take() }
            .onReceive(Trips.shared.$showPlace.compactMap { $0 }) { _ in nudge.take() }
            .onReceive(Trips.shared.$logPlace.compactMap { $0 }) { _ in nudge.take() }
            .fullScreenCover(isPresented: $nudge.offering) { ProOpening() }
            .fullScreenCover(item: $nudge.ending) { ProFilm(ending: .week($0)) }
    }
}

// MARK: - Apple's page

/// Apple's own page for changing or leaving a subscription.
struct ManageProSheet: ViewModifier {
    @Binding var open: Bool
    let group: String?
    func body(content: Content) -> some View {
        if let group { content.manageSubscriptionsSheet(isPresented: $open, subscriptionGroupID: group) }
        else { content.manageSubscriptionsSheet(isPresented: $open) }
    }
}
#endif
