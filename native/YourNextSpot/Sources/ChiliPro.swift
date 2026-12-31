import SwiftUI
import StoreKit
import UserNotifications

// MARK: - Chili Pro: who has it, buying it, and what the card wears
//
// Pro adds: picks after the three free ones (Picks.swift), more than one planned trip, every card finish, the six app
// icons and habits year on year. Everything else in Chili is free for good. The App Store is what says you have it, on this phone and offline; the account's copy
// (`pro` on /me) covers a phone signed in to a different Apple Account. App Clips can't sell anything: never Pro there.

@MainActor
final class Pro: ObservableObject {
    static let shared = Pro()

    nonisolated static let yearlyID = "com.adityavaidya.chili.pro.yearly", monthlyID = "com.adityavaidya.chili.pro.monthly",
        lifetimeID = "com.adityavaidya.chili.pro.lifetime"
    static let ids = [yearlyID, monthlyID, lifetimeID]

    @Published private(set) var active: Bool

    /// What the App Store said last, so the card doesn't flash back to the type's finish at launch.
    private var fromStore: Bool {
        get { UserDefaults.standard.bool(forKey: "pro.store") }
        set { UserDefaults.standard.set(newValue, forKey: "pro.store") }
    }
    /// The card's finish changed here and the account hasn't heard yet.
    private var finishWaiting: Bool {
        get { UserDefaults.standard.bool(forKey: "pro.finishWaiting") }
        set { UserDefaults.standard.set(newValue, forKey: "pro.finishWaiting") }
    }
    private var iconToReset: Bool {
        get { UserDefaults.standard.bool(forKey: "pro.iconToReset") }
        set { UserDefaults.standard.set(newValue, forKey: "pro.iconToReset") }
    }

    private init() {
        active = UserDefaults.standard.bool(forKey: "pro.active")
        notSold = UserDefaults.standard.bool(forKey: Pro.notSoldKey)
        #if DEBUG
        if Launch.has("-pro") || Launch.has("-proWelcome") { active = true }
        if Launch.has("-notSold") { notSold = true }
        #endif
        #if APPCLIP
        active = false
        #endif
    }

    // MARK: Where Pro isn't on sale

    nonisolated static let notSoldKey = "pro.notSold"
    /// The App Store answered and had nothing to sell to this Apple Account's country (TN3188: a plan that's off sale in a
    /// country isn't returned there). Not answering at all is something else, and changes nothing. Remembered, for a launch
    /// with no signal.
    @Published private(set) var notSold: Bool
    /// Everything Chili does is open: you have Pro, or there's no way to get it here. How things look (metal, finishes,
    /// icons) still goes by `active`, and what can't be had isn't shown.
    var works: Bool { active || notSold }
    private func sold(_ on: Bool) {
        guard notSold == on else { return }
        notSold = !on
        UserDefaults.standard.set(!on, forKey: Self.notSoldKey)
    }

    /// Pro on or off, from the App Store and the account together. Turning off puts the finish and the icon back;
    /// nothing you've logged, and no trip, is touched.
    private func settle() {
        #if !APPCLIP
        var now = fromStore || Session.shared.user?.pro == true
        #if DEBUG
        if Launch.has("-pro") || Launch.has("-proWelcome") || demoBought { now = true }
        #endif
        let was = active
        guard now != was else { return }
        active = now
        UserDefaults.standard.set(now, forKey: "pro.active")
        if was {
            if CardFinish.palette[CardWear.choice] != nil { wear("") }
            if UIApplication.shared.alternateIconName != nil { iconToReset = true }
        } else {
            iconToReset = false
        }
        #endif
    }

    // MARK: The card's finish

    /// Puts a finish on the card: a type's key (Pro), "scoville" (earned by inviting), or "" for your type's own.
    /// With First Edition, "" is First Edition and "type" is your type's own (CardWear.choice(for:own:) gives the right one).
    func wear(_ key: String) {
        guard key != CardWear.choice else { return }
        UserDefaults.standard.set(key, forKey: InviteLadder.finishKey)
        finishWaiting = true
        Task { await sendFinish() }
    }

    /// Tells the account, so the Wallet card matches. Kept and tried again later when it doesn't land.
    private func sendFinish() async {
        guard finishWaiting, !AppConfig.demo, API.token != nil, let me = Session.shared.user?.id else { return }
        /// null has to be sent as null: a missing key would mean "leave it".
        struct Body: Encodable {
            let cardFinish: String?
            enum K: CodingKey { case cardFinish }
            func encode(to e: Encoder) throws { var c = e.container(keyedBy: K.self); try c.encode(cardFinish, forKey: .cardFinish) }
        }
        struct R: Decodable { let user: MeUser }
        let choice = CardWear.choice
        let key = choice == CardWear.type || (active && CardFinish.palette[choice] != nil) ? choice : nil
        guard let (status, data) = try? await API.sendReading("PATCH", "/me", body: Body(cardFinish: key)),
              (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data),
              r.user.pro != nil,   // a server from before Pro says yes and forgets it
              Session.shared.user?.id == me else { return }
        // Changed again while that was on its way: the newer one goes next.
        guard CardWear.choice == choice else { await sendFinish(); return }
        finishWaiting = false
        Session.shared.save(r.user)
        await WalletCard.shared.refreshIfNeeded(spots: Store.shared.spotCount)
    }

    /// The account changed (sign-in, sign-out, a fresh /me): its Pro, and the finish picked on another phone.
    func accountSaid(_ u: MeUser?) {
        if let u, u.pro != nil, !finishWaiting {
            let theirs = u.cardFinish.flatMap { CardWear.onAccount($0) ? $0 : nil }
            // Scoville lives on the phone: only another finish replaces it.
            if theirs != nil || CardWear.onAccount(CardWear.choice) {
                UserDefaults.standard.set(theirs ?? "", forKey: InviteLadder.finishKey)
            }
        }
        settle()
    }

    /// Sign-out: the finish belonged to that account. A subscription belongs to the Apple Account, so it stays.
    func forgetAccount() {
        finishWaiting = false
        UserDefaults.standard.removeObject(forKey: "pro.sent")
        if CardWear.onAccount(CardWear.choice) { UserDefaults.standard.set("", forKey: InviteLadder.finishKey) }
        settle()
    }

    #if APPCLIP
    func start() {}
    func refresh() async {}
    var canBuy: Bool { false }
    var loadingPlans: Bool { false }
    #else

    // MARK: Plans

    /// How long Pro is free for to begin with, and what Chili says about it.
    enum FreeTime {
        case week, month
        /// When something started now would first be charged.
        var ends: Date { Calendar.current.date(byAdding: self == .week ? .day : .month, value: self == .week ? 7 : 1, to: .now) ?? .now }
        var button: String { self == .week ? String(localized: "Try a week free") : String(localized: "Try a month free") }
        var note: String { self == .week ? String(localized: "First week free.") : String(localized: "First month free.") }
        /// The film's last words and the alert's title, just before it's over.
        var over: String { self == .week ? String(localized: "Your free week is ending") : String(localized: "Your free month is ending") }
    }
    /// How long the free time they're in is, by the plan it leads to.
    var freeNow: FreeTime { plans.first { $0.id == current?.productID }?.free ?? .month }

    /// One way to pay. The price is always the App Store's own words.
    struct Plan: Identifiable {
        let id: String
        let price: String
        /// The yearly price spread over twelve months.
        var aMonth: String? = nil
        /// What a year saves against twelve months of monthly, in whole percent, rounded down.
        var saves: Int? = nil
        /// Free first, for someone who hasn't had a trial.
        var trial = false
        /// How long free is, as the App Store has it now: everything Chili says about it follows this.
        var free: FreeTime = .month
        var product: Product? = nil
        var yearly: Bool { id == Pro.yearlyID }
        var lifetime: Bool { id == Pro.lifetimeID }
    }
    /// What you have now, for the Chili Pro page.
    struct Current: Equatable {
        var expires: Date?; var renews: Bool; var trial: Bool; var productID: String
        /// Bought for good while a subscription still renews: that one has to be cancelled, or it goes on charging.
        var stillPaying = false
        var lifetime: Bool { productID == Pro.lifetimeID }
    }
    enum Outcome { case bought, waiting, cancelled, failed(String) }

    @Published private(set) var plans: [Plan] = []
    @Published private(set) var loading = false
    /// Which question to the App Store is the latest.
    private var asked = 0
    @Published private(set) var current: Current?
    @Published private(set) var groupID: String?
    private var updates: Task<Void, Never>?
    #if DEBUG
    /// -demo without the StoreKit test file: sample prices, and buying just works.
    private var demoBought = false
    #endif

    /// From launch, before any screen: renewals, refunds, an Ask to Buy yes, and purchases made on another device.
    func start() {
        guard updates == nil else { return }
        updates = Task {
            for await r in StoreKit.Transaction.updates {
                guard case .verified(let t) = r else { continue }
                handed[t.productID] = r
                let was = active
                await refresh()
                await t.finish()
                if !was, active, UserDefaults.standard.bool(forKey: "pro.asked") { GoingPro.shared.owe() }
                if active {
                    if !was, UserDefaults.standard.bool(forKey: "pro.asked") { count(t, from: ProFrom(rawValue: UserDefaults.standard.string(forKey: "pro.askedFrom") ?? "") ?? .other) }
                    UserDefaults.standard.removeObject(forKey: "pro.asked")
                }
            }
        }
        Task { await refresh() }
        // Screenshots leave the App Store alone, unless they're about picks.
        if !AppConfig.demo || Launch.has("-picks") || Launch.has("-proBanner") || Launch.has("-freeRules") || Launch.has("-notSold") { Task { await loadPlans() } }
    }

    /// The App Store has at least one plan to sell.
    var canBuy: Bool { !plans.isEmpty }
    var loadingPlans: Bool { loading }

    /// Asked at launch, and again each time Chili comes to the front until there are prices. Only ever called without any.
    func loadPlans() async {
        guard !loading else { return }
        loading = true
        asked += 1
        let mine = asked
        // The App Store can leave a question open for minutes on a bad connection: after a while the screen says so and
        // offers another try. An answer that comes later still counts.
        let limit = Task { try? await Task.sleep(for: .seconds(12)); if !Task.isCancelled, asked == mine { loading = false } }
        defer { limit.cancel(); if asked == mine { loading = false } }
        #if DEBUG
        // -proSlow 25: the first answer takes that long.
        if mine == 1, let s = Launch.value("-proSlow").flatMap(Double.init) { try? await Task.sleep(for: .seconds(s)) }
        #endif
        let answer: [Product]? = Launch.has("-notSold") ? [] : Launch.has("-proFail") ? nil : try? await Product.products(for: Self.ids)
        let products = answer ?? []
        var out: [Plan] = []
        let monthly = products.first { $0.id == Self.monthlyID }
        for id in Self.ids {
            guard let p = products.first(where: { $0.id == id }) else { continue }
            guard let sub = p.subscription else {
                if id == Self.lifetimeID { out.append(Plan(id: id, price: p.displayPrice, product: p)) }
                continue
            }
            let free = sub.introductoryOffer?.paymentMode == .freeTrial
            var eligible = free ? await sub.isEligibleForIntroOffer : false
            #if DEBUG
            if Launch.has("-noTrial") { eligible = false }
            #endif
            out.append(Plan(id: id, price: p.displayPrice, aMonth: id == Self.yearlyID ? (p.price / 12).formatted(p.priceFormatStyle) : nil,
                            saves: id == Self.yearlyID ? monthly.flatMap { Self.saving(year: p.price, month: $0.price) } : nil, trial: eligible, free: sub.introductoryOffer?.period.unit == .month ? .month : .week, product: p))
            groupID = sub.subscriptionGroupID
        }
        #if DEBUG
        if out.isEmpty, AppConfig.demo, !Launch.has("-proFail"), !Launch.has("-notSold"), !Launch.has("-picks") {
            out = [Plan(id: Self.yearlyID, price: "US$49.99", aMonth: "US$4.17", saves: 30, trial: !Launch.has("-noTrial")), Plan(id: Self.monthlyID, price: "US$5.99", trial: !Launch.has("-noTrial")), Plan(id: Self.lifetimeID, price: "US$149.99")]
        }
        // Long prices, to see they fit: -longPrice.
        if AppConfig.demo, Launch.has("-longPrice") { out = [Plan(id: Self.yearlyID, price: "AED 4,499.99", aMonth: "AED 374.99", saves: 30, trial: true), Plan(id: Self.monthlyID, price: "₹12,999.00", trial: true), Plan(id: Self.lifetimeID, price: "Rp 1.499.000")] }
        #endif
        // A late, empty answer never takes away prices a second try already brought.
        if !out.isEmpty || plans.isEmpty { plans = out }
        if !plans.isEmpty { sold(true) } else if answer != nil { sold(false) }
    }

    /// 49.99 against 12 × 5.99 is 30. Nothing when a year saves nothing worth saying.
    nonisolated static func saving(year: Decimal, month: Decimal) -> Int? {
        guard year > 0, month > 0 else { return nil }
        let n = Int(floor(NSDecimalNumber(decimal: (1 - year / (month * 12)) * 100).doubleValue + 0.000001))
        return n >= 1 ? n : nil
    }

    private func count(_ t: StoreKit.Transaction, from: ProFrom) {
        ProSeen.count(t.offer?.paymentMode == .freeTrial ? .trial : .bought, from: from)
    }

    /// Your account's id goes with the purchase, so the server can tell whose it is.
    var purchaseOptions: Set<Product.PurchaseOption> {
        Session.shared.user.flatMap { UUID(uuidString: $0.id) }.map { [.appAccountToken($0)] } ?? []
    }

    func finish(_ result: Product.PurchaseResult, from: ProFrom = .other) async -> Outcome {
        switch result {
        case .success(let r):
            guard case .verified(let t) = r else { return .failed(String(localized: "The App Store couldn't confirm that purchase. Try Restore.")) }
            handed[t.productID] = r
            // A check already running was asked before this purchase: its answer mustn't switch Pro off again.
            if running != nil { again = true }
            fromStore = true
            settle()
            await t.finish()
            count(t, from: from)
            await refresh()
            return .bought
        case .pending:
            UserDefaults.standard.set(true, forKey: "pro.asked")
            UserDefaults.standard.set(from.rawValue, forKey: "pro.askedFrom")
            return .waiting
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    #if DEBUG
    func buyDemo() { demoBought = true; settle() }
    #endif

    /// nil when it worked or you backed out, else what to say.
    func restore() async -> String? {
        var said = String(localized: "There's no Chili Pro on this Apple Account.")
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { return nil } catch {
            said = String(localized: "Couldn't reach the App Store. Try again in a moment.")
        }
        // Even when that failed: this phone may know about the purchase already.
        await refresh()
        return active ? nil : said
    }

    // MARK: What the App Store says

    private var running: Task<Void, Never>?, telling: Task<Void, Never>?, again = false
    /// The last signed purchase the App Store gave us for each plan. Its list can take a moment to catch up with one just
    /// made, and nobody who has paid should be without it meanwhile. A refund comes the same way, and takes its place.
    private var handed: [String: VerificationResult<StoreKit.Transaction>] = [:]
    /// Asked for while one is running (you bought it mid-check): that one starts over, so an answer from before the
    /// purchase never switches Pro off. Everyone who asked waits for the last answer: coming back early made Restore
    /// say there was no Pro to someone who had just paid.
    func refresh() async {
        if let running { again = true; await running.value; return }
        let t = Task {
            repeat { again = false; await check() } while again
            running = nil
        }
        running = t
        await t.value
    }

    private func check() async {
        var best: VerificationResult<StoreKit.Transaction>?
        var plan: StoreKit.Transaction?   // the subscription, kept apart: lifetime wins, but this one may still renew
        func consider(_ r: VerificationResult<StoreKit.Transaction>) {
            guard case .verified(let t) = r, Self.ids.contains(t.productID), t.revocationDate == nil, !t.isUpgraded else { return }
            if t.productID != Self.lifetimeID { plan = t }
            if case .verified(let b)? = best, (b.expirationDate ?? .distantFuture) >= (t.expirationDate ?? .distantFuture) { return }
            best = r
        }
        // Includes a billing grace period, when the expiry date has already passed.
        for await r in StoreKit.Transaction.currentEntitlements { consider(r) }
        // Nothing there can also be the App Store having a moment: a paid-up latest purchase still counts, unless Apple
        // says that subscription is over.
        // Pro for good is always asked for by name: with a subscription in the list, one just bought could be missing from it,
        // and the page offered to sell it again.
        let missing = best == nil ? Self.ids : plan != nil && best?.unsafePayloadValue.productID != Self.lifetimeID ? [Self.lifetimeID] : []
        if !missing.isEmpty {
            for id in missing {
                let listed = await StoreKit.Transaction.latest(for: id)
                // The same purchase in both: the list's copy is the one that knows about a refund.
                let mine = handed[id].flatMap { $0.unsafePayloadValue.id == listed?.unsafePayloadValue.id ? nil : $0 }
                for r in [listed, mine].compactMap({ $0 }) {
                    guard case .verified(let t) = r, id == Self.lifetimeID || (t.expirationDate ?? .distantPast) > .now else { continue }
                    if let state = await t.subscriptionStatus?.state, state == .expired || state == .revoked { continue }
                    consider(r)
                }
            }
        }
        if let best, case .verified(let t) = best {
            var renews = true, stillPaying = false
            if let s = await plan?.subscriptionStatus, case .verified(let info) = s.renewalInfo { renews = info.willAutoRenew }
            if t.productID == Self.lifetimeID { stillPaying = plan != nil && renews; renews = false }
            guard !again else { return }
            let trial = t.offer?.type == .introductory
            current = Current(expires: t.expirationDate, renews: renews, trial: trial, productID: t.productID, stillPaying: stillPaying)
            groupID = t.subscriptionGroupID ?? groupID
            fromStore = true
        } else {
            guard !again else { return }
            current = nil
            fromStore = false
        }
        settle()
        resetIcon()
        // On its own, one after another: nobody waits on Chili's server to get what they paid for.
        let before = telling, sold = best
        telling = Task {
            await before?.value
            if let sold { await sendPurchase(sold) }
            await sendFinish()
            // Last: iOS can be slow to answer about alerts, and the account mustn't wait on that to hear of a purchase.
            await remind()
        }
    }

    /// The signed purchase, to the account once per renewal, so Wallet and other phones know. Not there yet: next time.
    private func sendPurchase(_ r: VerificationResult<StoreKit.Transaction>) async {
        guard !AppConfig.demo, API.token != nil, let me = Session.shared.user?.id, case .verified(let t) = r else { return }
        let mark = "\(t.id)|\(me)"
        guard UserDefaults.standard.string(forKey: "pro.sent") != mark else { return }
        struct Body: Encodable { let transaction: String }
        struct R: Decodable { let pro: Bool }
        guard let (status, data) = try? await API.sendReading("POST", "/me/pro", body: Body(transaction: r.jwsRepresentation)),
              (200..<300).contains(status), let answer = try? JSONDecoder.api.decode(R.self, from: data),
              var u = Session.shared.user, u.id == me else { return }
        UserDefaults.standard.set(mark, forKey: "pro.sent")
        u.pro = answer.pro
        Session.shared.save(u)
    }

    /// iOS shows its own alert when an icon changes, so only while Chili is open.
    private func resetIcon() {
        guard iconToReset, !active, UIApplication.shared.applicationState == .active else { return }
        iconToReset = false
        if UIApplication.shared.alternateIconName != nil { UIApplication.shared.setAlternateIconName(nil) }
    }

    // MARK: Before a free week ends

    private static let reminderIDs = ["pro.trial", "pro.trial.2"]
    #if DEBUG
    /// The free week's alerts iOS is holding, one a line: when, then the title and the words. For `-proAlerts`.
    static func waitingAlerts() async -> [String] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().filter { reminderIDs.contains($0.identifier) }.compactMap { r in
            guard let at = (r.trigger as? UNCalendarNotificationTrigger).flatMap({ Calendar.current.date(from: $0.dateComponents) }) else { return nil }
            return "\(Int(at.timeIntervalSince1970))|\(r.content.title)|\(r.content.body)"
        }.sorted()
    }
    #endif
    static func canRemind() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
    }
    /// Two days before and one day before. Set again on every check, so they follow someone who leaves or comes back, and
    /// survive signing out.
    private func remind() async {
        // Already shown is fine to leave; one still waiting is for a trial that's over, or says what's no longer so.
        let ids = Self.reminderIDs
        AlertLine.remove(ids)
        guard let c = current, c.trial, let ends = c.expires, await Self.canRemind() else { return }
        let n = UNMutableNotificationContent()
        n.title = freeNow.over
        n.body = ProFilm.goesOn(ends: ends, renews: c.renews, plan: plans.first { $0.id == c.productID })
        n.sound = .default
        n.userInfo = ["kind": "trial"]
        for (id, at) in zip(ids, ProTiming.alerts(ends: ends)) where at > .now {
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            AlertLine.add(UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
    #endif
}

#if DEBUG && !APPCLIP
/// `-proAlerts`: asks to be allowed alerts, then keeps the free week's waiting ones on screen as a line the UI tests can read.
struct ProAlertsLine: View {
    @State private var line = "asking"
    var body: some View {
        Text(verbatim: line).font(.caption2).lineLimit(1).allowsHitTesting(false).accessibilityIdentifier("pro.alerts")
            .task {
                // Once Home is up: asked for during launch, iOS's question didn't show on a slow Mac.
                try? await Task.sleep(for: .seconds(4))
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                line = "reading"
                while !Task.isCancelled {
                    let now = await Pro.waitingAlerts().joined(separator: "\n"), allowed = await Pro.canRemind()
                    line = !allowed ? "not allowed" : now.isEmpty ? "none" : now
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}
#endif

// MARK: - What the card is wearing

@MainActor
enum CardWear {
    /// First Edition's art. Only the people the server gives it to can wear it, and for them it's the card they start with.
    static let first = "first"
    /// The choice of someone with First Edition who'd rather wear their eating type's own card. It follows their type.
    static let type = "type"
    static var hasFirst: Bool {
        #if DEBUG
        if Launch.has("-firstEdition") { return true }   // With -demo, for screenshots.
        #endif
        return Session.shared.user?.edition != nil
    }

    /// What to save when this finish is picked.
    static func choice(for key: String, own: String?) -> String {
        if key == first { return "" }
        return key == own ? (hasFirst ? type : "") : key
    }
    /// The choices the account keeps; Scoville lives on the phone.
    static func onAccount(_ choice: String) -> Bool { choice == type || CardFinish.palette[choice] != nil }

    /// "" is your type's own finish (or First Edition); "scoville" is the invite reward; anything else is another
    /// type's key, with Pro.
    static var choice: String { UserDefaults.standard.string(forKey: InviteLadder.finishKey) ?? "" }

    /// The key that shows: the choice when you may wear it, else your type's own.
    static func worn(_ choice: String, own: String) -> String {
        if choice == type { return own }
        let usual = hasFirst ? first : own
        if choice == "scoville" { return InviteLadder.hasScoville ? choice : usual }
        return Pro.shared.active && CardFinish.palette[choice] != nil ? choice : usual
    }
    /// `solid`: the metal one that comes with Pro. The quieter words are darker on the three pale cards, whose metal is deeper.
    static func finish(_ key: String, own: String?, card: Archetype.Card?, solid: Bool = false) -> CardFinish {
        if key == first { return .firstEdition }
        if key == "scoville" { return .scoville }
        let f = CardFinish.of(key, card: key == own ? card : nil)
        guard solid, let sub = CardFinish.solidSub[key] else { return f }
        return CardFinish(top: f.top, base: f.base, glow: f.glow, ink: f.ink, sub: Color(uiColor: UIColor(hex: sub)))
    }
    static func name(_ key: String) -> String {
        key == first ? "First Edition" : key == "scoville" ? String(localized: "Scoville") : CardFinish.types[key]?.finish ?? ""
    }
    /// The light the card throws on the page.
    static func light(_ key: String) -> Color {
        key == first ? CardFinish.firstEdition.top : key == "scoville" ? CardFinish.scoville.glow : CardFinish.dot(key)
    }
}

extension ArchetypeStore.Archetype.Card {
    /// The same art in another type's finish. The server names every type's the same way.
    @MainActor func wearing(_ key: String, own: String) -> Self {
        guard key != own, CardFinish.palette[key] != nil else { return self }
        func swap(_ s: String?) -> String? { s?.replacingOccurrences(of: "/\(own)-hero", with: "/\(key)-hero") }
        return .init(name: CardWear.name(key), background: nil, foreground: nil, label: nil, hero: swap(hero), heroLight: swap(heroLight))
    }
}
