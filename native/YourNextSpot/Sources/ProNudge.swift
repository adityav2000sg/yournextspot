#if !APPCLIP
import SwiftUI
import StoreKit

// MARK: - What Chili asks for by itself when it opens
//
// One thing each time Chili opens, once there's a page to see and nothing in the way, and never when it was opened for
// something (a link, an alert, a widget) or What's new just played. Opening: a fresh start, or back after five minutes away.
//  - the price screen (without Pro) and Apple's own rating request taking turns (ProTiming),
//  - in a free week: on its fifth and sixth day, when it ends and what it did for them.
// See them: -demo -onboarded YES -proNudge offer (or renewing, or leaving), with -proTally 2,14,31,62 for the counts.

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
    private var left: Date?, tapped = false, opening = 0
    private let d = UserDefaults.standard
    private init() {}

    // MARK: Which opening this is

    /// Went out of sight. Back within five minutes, it's still the same visit.
    func away() { left = .now; taken = false; tapped = false }
    /// Chili was opened for something, or something else has had this opening.
    func take() { taken = true }
    /// The alert about the free week, tapped: that's what it was opened for.
    func tappedAlert() { taken = true; tapped = true; Task { await showTapped() } }

    func opened(calm here: @escaping () -> Bool) {
        // Tapped from the background, `taken` can come before this: only a visit that's really over starts a new one.
        if let l = left { left = nil; if Date.now.timeIntervalSince(l) >= ProTiming.away { looked = false; shown = false; opening += 1 } else { return } }
        guard !looked else { return }
        looked = true
        Task { await look(opening, here) }
    }

    private func look(_ mine: Int, _ here: () -> Bool) async {
        let started = Date.now
        try? await Task.sleep(for: .seconds(1))
        if tapped { await showTapped(); return }
        #if DEBUG
        if let v = Launch.value("-proNudge") {
            if v == "offer" { await Pro.shared.loadPlans(); offering = true } else { ending = Week(ends: .now + 47 * 3600, renews: v == "renewing") }
            return
        }
        #endif
        guard !AppConfig.demo else { return }
        /// Still that opening, nothing begun, and they haven't been waiting on a slow line for it.
        func calm() -> Bool {
            !taken && mine == opening && here() && Date.now.timeIntervalSince(started) < 8 && UIApplication.shared.applicationState == .active
                && AppNews.shared.opening == nil && GoingPro.shared.opening == nil && !GoingPro.shared.asking && InviteWaiting.ask == nil
                && GoingPro.nothingOpen
        }
        guard calm() else { return }
        await Pro.shared.refresh()
        if let w = week, let n = ProTiming.reminder(ends: w.ends, renews: w.renews, now: .now) {
            guard reminded != mark(w, n), calm() else { return }
            reminded = mark(w, n)
            ending = w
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
            guard Pro.shared.canBuy else { return }
            offering = true
        case .rate:
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
            // Apple decides whether it shows, and never says.
            ReviewAsk.asked()
            AppStore.requestReview(in: scene)
        case nil: break
        }
        seen = ProTiming.next(seen, did: now)
    }

    // MARK: Offering

    private var seen: ProTiming.Seen {
        get { d.data(forKey: "pro.nudge").flatMap { try? JSONDecoder().decode(ProTiming.Seen.self, from: $0) } ?? ProTiming.Seen() }
        set { if let v = try? JSONEncoder().encode(newValue) { d.set(v, forKey: "pro.nudge") } }
    }
    /// How often, as the server last said. Kept with the account, so it holds without signal too.
    private var every: Int { Session.shared.user?.proAskEvery ?? 1 }
    private var turn: ProTiming.Turn? {
        ProTiming.turn(seen, places: Store.shared.spotCount, sells: !Pro.shared.active, ratingDue: ReviewAsk.due(logs: Store.shared.visits.count), every: every)
    }
    /// Another place about to put up the price screen without being asked (a good answer in Ask) checks this first: not when
    /// it has been up on this opening, not before their third place, not when the server has switched it off.
    var mayOffer: Bool { !Pro.shared.active && !AppConfig.demo && !shown && every > 0 && Store.shared.spotCount >= ProTiming.places }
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
    private final class Here { var tab = "home"; var calm: Bool { tab != "ask" } }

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
            .fullScreenCover(isPresented: $nudge.offering) { ChiliProView(from: .open) }
            .fullScreenCover(item: $nudge.ending) { FreeWeekView(week: $0) }
    }
}

// MARK: - The free week is nearly over

/// When it ends, what it did for them, what stays and what doesn't. Someone it carries on for has nothing to do, and can leave
/// from here; someone who has already left can change their mind.
struct FreeWeekView: View {
    let week: ProNudge.Week
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var tally = ProTally.shared
    @Environment(\.dismiss) private var dismiss
    @State private var managing = false

    private var date: String { week.ends.formatted(.dateTime.day().month(.wide)) }
    /// As it is now: they may have just left, or changed their mind.
    private var renews: Bool { pro.current?.trial == true ? pro.current?.renews == true : week.renews }
    private var price: String? { (pro.plans.first { $0.id == pro.current?.productID } ?? pro.plans.first(where: \.yearly))?.price }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Your free week ends on \(date).").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                line(next).padding(.top, 12)
                let lines = tally.lines
                if !lines.isEmpty {
                    Text("What Pro has done for you").typo(.group).foregroundStyle(Ember.ink).padding(.top, 32).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) { ForEach(lines, id: \.self) { ProTallyRow(line: $0).padding(.vertical, 8); Hairline() } }.padding(.top, 8)
                }
                Text("Without Pro").typo(.group).foregroundStyle(Ember.ink).padding(.top, 32).accessibilityAddTraits(.isHeader)
                line(String(localized: "Your places, map and friends stay exactly as they are. You go back to three picks or questions a month, and one trip.")).padding(.top, 8)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 72).padding(.bottom, 24)
            .readableColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) {
                EmberButton(title: String(localized: "Keep Chili Pro")) { if renews { dismiss() } else { managing = true } }
                    .accessibilityIdentifier("week.keep")
                if renews { TextLink(title: String(localized: "Leave Chili Pro"), chevron: false) { managing = true }.frame(minHeight: 44) }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8).readableColumn().background(Ember.char.ignoresSafeArea())
        }
        .overlay(alignment: .topLeading) {
            IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40) { dismiss() }.padding(.leading, Theme.margin).padding(.top, 8)
        }
        .background(Ember.char.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
        .modifier(ManageProSheet(open: $managing, group: pro.groupID))
        .onChange(of: managing) { _, open in if !open { Task { await pro.refresh() } } }
        .task { tally.read(); if pro.plans.isEmpty { await pro.loadPlans() } }
    }

    private var next: String {
        guard renews else { return String(localized: "You've left, so it stops then and you won't be charged.") }
        let then = price.map { String(localized: "Then it's \($0) a year, and there's nothing you need to do.") } ?? String(localized: "Then it carries on, and there's nothing you need to do.")
        return then + " " + String(localized: "Not for you? Leave at least a day before.")
    }
    private func line(_ s: String) -> some View {
        Text(s).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
    }
}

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
