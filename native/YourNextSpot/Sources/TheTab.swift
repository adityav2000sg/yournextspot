import SwiftUI

// MARK: - The tab: who owes whom, added up over shared bills
//
// A bill counts once somebody has said who paid it. Whoever paid ticks a share off when it arrives; whoever owes can say
// they've paid, and it's still owed until the other one agrees. Chili only keeps the sums: people pay each other however they
// like, outside it. All of it is free, with everyone, whole trips too (Boss, 2 January 2027). Server: server/src/routes/tab.ts.

/// "u:<user id>" for somebody on Chili, "n:<name in small letters>" for a name typed in: the server's own spelling.
enum TabKey {
    static func of(userId: String?, name: String?) -> String {
        if let userId { return "u:" + userId }
        return "n:" + (name ?? "").lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    @MainActor static var me: String { "u:" + (AppConfig.demo ? "me" : Session.shared.user?.id ?? "") }
}

struct TabPerson: Decodable, Identifiable, Hashable {
    struct Total: Decodable, Hashable { let currency: String; let country: String?; let amount: Double
        var words: String { Money.exact(currency, abs(amount), country: country ?? "") }
    }
    struct Bill: Decodable, Hashable, Identifiable {
        let outingId: String; let clientKey: String?; let place: String; let country: String?; let visitDate: Date; let currency: String
        /// + they owe you. `left` is what's still to pay of it.
        let amount: Double; let left: Double
        let youPaid: Bool; let claimed: Bool; let settled: Bool
        /// The bill went down after it was paid back: the difference goes the other way.
        var back: Bool? = nil
        var id: String { outingId }
        var words: String { (amount < 0 ? "−" : "") + plain }
        var plain: String { Money.exact(currency, abs(settled ? amount : left), country: country ?? "") }
    }
    let key: String; let userId: String?; let name: String?; let avatarVersion: Int64?
    let totals: [Total]; let claimed: Bool; let settledAt: Date?; let bills: [Bill]
    /// Their Chili can be sent the tab, and when it was, this week. nil: they're sent the link.
    struct Tell: Decodable, Hashable { let sentAt: Date? }
    var tell: Tell? = nil
    var id: String { key }
    var full: String { name.map(loc) ?? String(localized: "Someone") }
    var first: String { userId == nil ? full : FirstName.of(full) }
    var friend: Friend { Friend(id: userId ?? "contact-" + full, name: full, avatarVersion: avatarVersion) }
    /// Every sum goes one way, or there's nothing left.
    var owesYou: Bool { !totals.isEmpty && totals.allSatisfy { $0.amount > 0 } }
    var youOwe: Bool { !totals.isEmpty && totals.allSatisfy { $0.amount < 0 } }
    var square: Bool { totals.isEmpty }

    /// What somebody has said is paid and nobody has agreed to. + is coming to you: they said it. A dinner from after that isn't in it.
    var said: [Total] { Self.add(bills.filter { $0.claimed && !$0.settled }.map { .init(currency: $0.currency, country: $0.country, amount: $0.left) }) }
    var saidWords: String { said.map(\.words).joined(separator: ", ") }
    /// Yours to answer: "I got it", or "Not yet".
    var theySay: Bool { said.contains { $0.amount > 0 } }
    /// Yours is said, and it's up to them.
    var youSay: Bool { !said.isEmpty && !theySay }
    /// Nothing on it but what's been said.
    var allSaid: Bool { !said.isEmpty && bills.allSatisfy { $0.settled || $0.claimed } }

    /// One sum for each kind of money, biggest first.
    static func add(_ all: [Total]) -> [Total] {
        var by: [String: Total] = [:]
        for t in all {
            // By what the money is, not how it's written: "$" in New York and "USD" in Singapore are one sum, yen and yuan two.
            let k = Currency.code(forSymbol: t.currency, country: t.country ?? "") ?? t.currency
            by[k] = .init(currency: t.currency, country: t.country, amount: (((by[k]?.amount ?? 0) + t.amount) * 100).rounded() / 100)
        }
        return by.values.filter { $0.amount != 0 }.sorted { abs($0.amount) > abs($1.amount) }
    }
}

#if !APPCLIP
@MainActor
final class TabStore: ObservableObject {
    static let shared = TabStore()
    @Published private(set) var people: [TabPerson] = []
    @Published private(set) var loaded = false
    /// Nothing to show and no answer.
    @Published private(set) var failed = false
    @Published var problem: String?
    private var whose = ""

    var unsettled: [TabPerson] { people.filter { !$0.square } }
    var shows: Bool { !people.isEmpty }
    func person(_ key: String) -> TabPerson? { people.first { $0.key == key } }

    /// They say they've paid you, and wait for your answer.
    var toAnswer: [TabPerson] { people.filter(\.theySay) }
    /// You've said you've paid all of it: nothing left for you to do.
    var waiting: [TabPerson] { people.filter { $0.youOwe && $0.youSay && $0.allSaid } }
    /// Still to be paid, one way or the other.
    var open: [TabPerson] { unsettled.filter { p in !waiting.contains { $0.key == p.key } } }
    /// "S$149.10", with the side it's on: everyone together, in the money there's most of.
    var sums: [TabPerson.Total] { TabPerson.add((open.isEmpty ? waiting : open).flatMap(\.totals)) }

    func reset() { people = []; loaded = false; failed = false }

    func load() async {
        let me = Session.shared.user?.id ?? ""
        if whose != me { reset(); whose = me }
        if AppConfig.demo { if !loaded { people = Self.demo; loaded = true }; return }
        guard API.token != nil else { return }
        struct R: Decodable { let people: Lossy<TabPerson> }
        let r: R? = try? await API.call("GET", "/tab")
        guard Session.shared.user?.id == me else { return }
        failed = r == nil && !loaded
        guard let r else { return }
        FirstName.meet(r.people.items.compactMap { $0.userId == nil ? nil : $0.friend })
        people = r.people.items; loaded = true
    }

    // MARK: Changes

    private func change(quietly: Bool = false, _ go: () async throws -> Void) async -> Bool {
        do { try await go(); await load(); return true }
        catch { if quietly { return false }; problem = (error as? APIError)?.errorDescription ?? String(localized: "That didn't go through. Try again."); return false }
    }

    func payer(_ who: String, on outing: String) async {
        struct B: Encodable { let who: String }
        await onBill(outing, { $0.paidBy = who; $0.paid = []; $0.claimed = [] }) {
            let _: Empty = try await API.call("PUT", "/outings/\(outing)/payer", body: B(who: who))
        }
    }
    func paid(_ who: String, _ on: Bool, on outing: String, sure: Bool) async {
        struct B: Encodable { let who: String; let paid: Bool }
        await onBill(outing, { o in
            o.paid = (o.paid ?? []).filter { $0 != who }; o.claimed = (o.claimed ?? []).filter { $0 != who }
            if on { if sure { o.paid?.append(who) } else { o.claimed?.append(who) } }
        }) { let _: Empty = try await API.call("PUT", "/outings/\(outing)/paid", body: B(who: who, paid: on)) }
    }
    /// Shown at once, and saved one after another so two quick taps can't arrive the wrong way round.
    private var saving: Task<Void, Never>?
    private var waiting = 0
    private var saved: [String: Outing] = [:]
    private func onBill(_ outing: String, _ shown: (inout Outing) -> Void, save: @escaping () async throws -> Void) async {
        let bills = OutingStore.shared
        if waiting == 0 { saved = [:] }
        if saved[outing] == nil { saved[outing] = bills.byId[outing] }
        bills.patch(outing, shown)
        guard !AppConfig.demo else { return }
        let before = saving
        waiting += 1
        let mine = Task {
            await before?.value
            // It didn't save: back to what's true, not what was tapped.
            if await change(save) { saved[outing] = await bills.get(outing) }
            else if let was = saved[outing] { bills.patch(outing) { $0.paidBy = was.paidBy; $0.paid = was.paid; $0.claimed = was.claimed } }
            waiting -= 1
        }
        saving = mine
        await mine.value
    }
    struct Empty: Decodable {}
    private struct Settled: Decodable { let batch: String? }
    /// Everything between the two of you, or only what they `said` they'd paid. Gives back what Undo needs.
    func settle(_ key: String, said: Bool = false, quietly: Bool = false) async -> String? {
        struct B: Encodable { let with: String; let said: Bool }
        if AppConfig.demo {
            guard let i = people.firstIndex(where: { $0.key == key }) else { return nil }
            demoBefore = people[i]
            let p = people[i]
            people[i] = TabPerson(key: p.key, userId: p.userId, name: p.name, avatarVersion: nil, totals: p.youOwe ? p.totals : [], claimed: p.youOwe, settledAt: p.youOwe ? nil : .now,
                                  bills: p.bills.map { .init(outingId: $0.outingId, clientKey: $0.clientKey, place: $0.place, country: $0.country, visitDate: $0.visitDate, currency: $0.currency,
                                                             amount: $0.amount, left: p.youOwe ? $0.left : 0, youPaid: $0.youPaid, claimed: p.youOwe, settled: !p.youOwe) })
            return "demo"
        }
        var batch: String?
        _ = await change(quietly: quietly) { let r: Settled = try await API.call("POST", "/tab/settle", body: B(with: key, said: said)); batch = r.batch }
        return batch
    }
    /// "I got it", to what they said they'd paid. Whether it went through: whoever asks says so themselves.
    func gotIt(_ key: String) async -> Bool { await settle(key, said: true, quietly: true) != nil }
    /// "Not yet": it goes back to owed, on every bill or on one, and they're told.
    func notYet(_ key: String, on outing: String? = nil) async -> Bool {
        struct B: Encodable { let with: String; let outingId: String? }
        if AppConfig.demo {
            guard let i = people.firstIndex(where: { $0.key == key }) else { return false }
            let p = people[i]
            people[i] = TabPerson(key: p.key, userId: p.userId, name: p.name, avatarVersion: p.avatarVersion, totals: p.totals, claimed: false, settledAt: p.settledAt,
                                  bills: p.bills.map { .init(outingId: $0.outingId, clientKey: $0.clientKey, place: $0.place, country: $0.country, visitDate: $0.visitDate, currency: $0.currency,
                                                             amount: $0.amount, left: $0.left, youPaid: $0.youPaid, claimed: false, settled: $0.settled, back: $0.back) }, tell: p.tell)
            return true
        }
        return await change(quietly: true) {
            let _: Empty = try await API.call("POST", "/tab/not-yet", body: B(with: key, outingId: outing))
            if let outing { _ = await OutingStore.shared.get(outing) }
        }
    }
    private var demoBefore: TabPerson?
    @discardableResult
    func undo(_ batch: String) async -> Bool {
        struct B: Encodable { let batch: String }
        if AppConfig.demo { if let b = demoBefore, let i = people.firstIndex(where: { $0.key == b.key }) { people[i] = b }; return true }
        return await change { let _: Empty = try await API.call("POST", "/tab/undo", body: B(batch: batch)) }
    }
    /// "Send Priya the tab" to somebody on Chili: an alert that opens theirs, once a week at most.
    func tell(_ key: String) async -> Bool {
        struct B: Encodable { let with: String }
        struct R: Decodable { let sentAt: Date }
        func sent(_ at: Date) { if let i = people.firstIndex(where: { $0.key == key }) { people[i].tell = .init(sentAt: at) } }
        if AppConfig.demo { sent(.now); return true }
        do { let r: R = try await API.call("POST", "/tab/tell", body: B(with: key)); sent(r.sentAt); return true }
        catch {
            // They've paid, or can't be sent it any more: the page catches up, and has the link if there's still something to send.
            await load()
            let can = person(key)?.tell != nil
            if can { problem = String(localized: "That didn't go through. Try again.") }
            return false
        }
    }
    func link(_ key: String) async -> URL? {
        struct B: Encodable { let with: String }
        struct R: Decodable { let url: String }
        if AppConfig.demo { return AppConfig.apiBase.appendingPathComponent("t/demo") }
        let r: R? = try? await API.call("POST", "/tab/link", body: B(with: key))
        return r.flatMap { URL(string: $0.url) }
    }

    /// Made-up friends and dinners, for the demo and its tests.
    private static var demo: [TabPerson] {
        guard !Launch.early else { return [] }
        let c = DemoSpots.money, land = DemoSpots.place("cicheti").country
        func bill(_ id: String, _ days: Int, _ amount: Double, _ mine: Bool) -> TabPerson.Bill {
            .init(outingId: "demo-tab-\(id)-\(days)", clientKey: nil, place: DemoSpots.place(id).name, country: land, visitDate: .now.addingTimeInterval(-86_400 * Double(days)), currency: c, amount: amount, left: amount, youPaid: mine, claimed: Launch.has("-tabSaid") && (id, days) != ("cicheti", 2), settled: false)   // UI tests: some of it's said to be paid
        }
        func who(_ id: String, _ name: String, _ bills: [TabPerson.Bill]) -> TabPerson {
            let sum = (bills.map(\.left).reduce(0, +) * 100).rounded() / 100
            return .init(key: "u:" + id, userId: id, name: name, avatarVersion: nil, totals: sum == 0 ? [] : [.init(currency: c, country: land, amount: sum)], claimed: false, settledAt: nil, bills: bills, tell: id == "f-priya" ? .init(sentAt: nil) : nil)
        }
        return [who("f-arjun", "Arjun", [bill("cicheti", 2, 55.8, true), bill("burnt-ends", 11, 62, true), bill("cicheti", 18, -24.5, false)]),
                who("f-priya", "Priya", [bill("cicheti", 2, 55.8, true), bill("burnt-ends", 20, 28.4, true)]),
                who("f-mei", "Mei", [bill("burnt-ends", 5, -28.4, false)])]
    }
}

// MARK: - Everyone

/// On Friends, while there's anything on it.
struct TabRow: View {
    @ObservedObject private var tab = TabStore.shared
    var body: some View {
        if tab.shows {
            ZoomLink(value: Route.tab) { PlainRowLabel(title: String(localized: "The tab"), subtitle: line) }
                .buttonStyle(.row).accessibilityIdentifier("tab.row")
        }
    }
    private var line: String {
        // What's waiting for your answer first, then what's left to pay, then whoever you're waiting for.
        let says = tab.toAnswer
        if let p = says.first { return says.count == 1 ? String(localized: "\(p.first) says they've paid \(p.saidWords)") : String(localized: "\(says.count) friends say they've paid") }
        if tab.open.isEmpty, let p = tab.waiting.first { return tab.waiting.count == 1 ? String(localized: "Waiting for \(p.first) to agree") : String(localized: "Waiting for \(tab.waiting.count) friends to agree") }
        // One friend on it: who it is says more than a sum.
        if tab.open.count == 1, let p = tab.open.first, p.totals.count == 1, let t = p.totals.first {
            return t.amount > 0 ? String(localized: "\(p.first) owes you \(t.words)") : String(localized: "You owe \(p.first) \(t.words)")
        }
        guard let s = tab.sums.first else { return tab.unsettled.isEmpty ? String(localized: "Everyone is settled up") : String(localized: "What's left from shared bills") }
        return s.amount > 0 ? String(localized: "Friends owe you \(s.words) in all") : String(localized: "You owe \(s.words)")
    }
}

struct TabPage: View {
    @ObservedObject private var tab = TabStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if tab.failed {
                    LoadFailedRow(title: String(localized: "Couldn't add it up.")) { await tab.load() }
                } else if tab.people.isEmpty {
                    Text(tab.loaded ? "Nothing on the tab. Say who paid on a shared bill and what's left adds up here." : "Adding it up…")
                        .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                } else {
                    head
                    group(nil, tab.unsettled.filter { !$0.youOwe })
                    group(String(localized: "You owe"), tab.unsettled.filter(\.youOwe))
                    group(String(localized: "Settled up"), tab.people.filter(\.square))
                    Text("Pay each other however you usually do. Chili only keeps the sums.")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("The tab").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await tab.load() }
        .pullToRefresh { await tab.load() }
        .modifier(TabProblem())
    }

    @ViewBuilder private var head: some View {
        let sums = tab.sums, waiting = tab.open.isEmpty ? tab.waiting : []
        VStack(alignment: .leading, spacing: 4) {
            if !waiting.isEmpty { Text("You've said you've paid").typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true) }
            if sums.isEmpty {
                Text(tab.unsettled.isEmpty ? "Everyone is settled up." : "Nobody owes anything overall.").typo(.title).foregroundStyle(Ember.ink)
            }
            ForEach(Array(sums.enumerated()), id: \.offset) { _, s in
                Text(s.words).typo(.hero).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
                if waiting.isEmpty { Text(s.amount > 0 ? "is coming back to you." : "is yours to pay.").typo(.section).foregroundStyle(Ember.ink) }
            }
            if let p = waiting.first {
                Text(waiting.count == 1 ? "Waiting for \(p.first) to agree" : "Waiting for \(waiting.count) friends to agree")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("tab.sum")
    }

    @ViewBuilder private func group(_ title: String?, _ people: [TabPerson]) -> some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let title { EmberTitle(title: title) }
                VStack(spacing: 0) {
                    ForEach(people) { p in
                        NavigationLink(value: Route.tabPerson(p.key)) { TabPersonRow(p: p) }.buttonStyle(.row)
                        if p.id != people.last?.id { Hairline().padding(.leading, 12) }
                    }
                }
                .clipShape(Corner.shape(Corner.card)).plate(Corner.shape(Corner.card))
            }
        }
    }
}

private struct TabPersonRow: View {
    let p: TabPerson
    var body: some View {
        HStack(spacing: 12) {
            Avatar(friend: p.friend, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(p.full).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(sub).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                ForEach(Array(p.totals.enumerated()), id: \.offset) { _, t in
                    Text((t.amount < 0 && !p.youOwe ? "−" : "") + t.words).font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            EmberChevron()
        }
        .padding(.horizontal, 12).padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private var sub: String {
        if p.theySay { return p.allSaid ? String(localized: "Says they've paid") : String(localized: "Says they've paid \(p.saidWords)") }
        if p.youSay, p.allSaid { return String(localized: "You've said you've paid") }
        if let d = p.settledAt { return String(localized: "Settled on \(d.formatted(.dateTime.day().month(.wide)))") }
        var seen = Set<String>()
        let places = p.bills.filter { !$0.settled }.map(\.place).filter { seen.insert($0).inserted }
        guard let first = places.first else { return "" }
        return places.count == 1 ? first : String(localized: "\(first) and \(places.count - 1) more")
    }
}

// MARK: - One friend

struct TabPersonView: View {
    let key: String
    @ObservedObject private var tab = TabStore.shared
    @State private var link: URL?
    @State private var busy = false
    @State private var undo: String?
    @State private var asking = false

    var body: some View {
        ScrollView {
            if let p = tab.person(key) {
                VStack(alignment: .leading, spacing: 24) {
                    head(p)
                    let left = p.bills.filter { !$0.settled }, done = p.bills.filter(\.settled)
                    if !left.isEmpty { rows(left) }
                    if !p.steps.isEmpty { WhatToDo(steps: p.steps) }
                    if !p.square { actions(p) }
                    if !done.isEmpty {
                        VStack(alignment: .leading, spacing: 12) { EmberTitle(title: String(localized: "Settled")); rows(done) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
                .readableColumn()
                .animation(Weight.settle, value: p)
            } else {
                Group {
                    if tab.failed { LoadFailedRow(title: String(localized: "Couldn't add it up.")) { await tab.load() } }
                    else if tab.loaded { Text("Nothing on the tab.").font(.system(.body)).foregroundStyle(Ember.ink2) }
                    else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.margin).padding(.top, 16).readableColumn()
            }
        }
        .background(Theme.ground)
        .navigationTitle(tab.person(key)?.first ?? "").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            if let b = undo { UndoToast(text: undoWords ?? String(localized: "Marked as paid")) { undo = nil; Task { if !(await tab.undo(b)) { undo = b } } }.padding(.horizontal, Theme.margin).padding(.bottom, 8) }
        }
        .animation(Weight.fade, value: undo)
        .task(id: undo) { if undo != nil { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { undo = nil } } }
        .task {
            if !tab.loaded { await tab.load() }
        }
        .task(id: linked) { if linked, link == nil { link = await tab.link(key) }
        }
        .modifier(TabProblem())
    }

    /// They owe you, and can't be told inside Chili.
    private var linked: Bool { tab.person(key).map { $0.tell == nil && $0.totals.contains { $0.amount > 0 } } ?? false }

    private func head(_ p: TabPerson) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if p.square {
                Text("You and \(p.first) are all square.").typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(p.totals.enumerated()), id: \.offset) { _, t in
                // Once it's said to be paid, that's what the page is about. "You owe Ana" after "I've paid Ana" read as if the tap hadn't counted.
                Text(p.allSaid ? (t.amount > 0 ? "\(p.first) says they've paid you" : "You've said you've paid \(p.first)") : t.amount > 0 ? "\(p.first) owes you" : "You owe \(p.first)")
                    .typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(t.words).typo(.hero).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
            }
            if p.youSay || (p.theySay && !p.allSaid) {
                Text(p.theySay ? "\(p.first) says they've paid \(p.saidWords)" : p.allSaid ? "Waiting for \(p.first) to agree" : "You've said you've paid \(p.saidWords)")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("tab.person")
    }

    private func rows(_ bills: [TabPerson.Bill]) -> some View {
        // A minus only where some go the other way: when it's all yours to pay, the page has said so.
        let mixed = bills.contains { $0.amount > 0 } && bills.contains { $0.amount < 0 }
        return VStack(spacing: 0) {
            ForEach(bills) { b in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(b.place).font(.system(.body)).foregroundStyle(Ember.ink)
                        let day = b.visitDate.formatted(.dateTime.day().month(.wide))
                        let first = tab.person(key)?.first ?? ""
                        Text(b.back == true ? (b.youPaid ? "\(day), \(first) paid too much" : "\(day), you paid too much") : b.youPaid ? "\(day), you paid" : "\(day), \(first) paid").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(mixed ? b.words : b.plain).font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(b.settled ? Ember.ink2 : Ember.ink).lineLimit(1)
                }
                .padding(16).accessibilityElement(children: .combine)
                if b.id != bills.last?.id { Hairline().padding(.leading, 16) }
            }
        }
        .plate(Corner.shape(Corner.card))
    }

    @ViewBuilder private func actions(_ p: TabPerson) -> some View {
        VStack(spacing: 12) {
            if p.theySay {
                EmberButton(title: String(localized: "I got it"), height: 52) { settle(p, said: true) }.accessibilityIdentifier("tab.settle")
                Button("Not yet") { asking = true }.buttonStyle(QuietButtonStyle(height: 52)).accessibilityIdentifier("tab.notyet")
            } else if p.youOwe {
                // Someone without Chili can't agree to it, so there your word settles it.
                if !p.allSaid { EmberButton(title: String(localized: "I've paid \(p.first)"), height: 52) { settle(p) }.accessibilityIdentifier("tab.settle") }
            } else {
                if let t = p.tell {
                    if let d = t.sentAt {
                        Text(Calendar.current.isDateInToday(d) ? String(localized: "Sent today") : String(localized: "Sent on \(d.formatted(.dateTime.day().month(.wide)))"))
                            .font(.system(.body)).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 52).accessibilityIdentifier("tab.sent")
                    } else {
                        EmberButton(title: String(localized: "Send \(p.first) the tab"), height: 52) { send(p) }.accessibilityIdentifier("tab.tell")
                    }
                } else if let link {
                    ShareLink(item: link, message: Text("What's left from our last few bills")) { Text("Send \(p.first) the tab") }
                        .buttonStyle(EmberButtonStyle(height: 52)).accessibilityIdentifier("tab.send")
                }
                Button(p.owesYou ? String(localized: "\(p.first) has paid") : String(localized: "Mark as settled")) { settle(p) }.buttonStyle(QuietButtonStyle(height: 52)).accessibilityIdentifier("tab.settle")
            }
        }
        .disabled(busy)
        // They hear about it, so never on one tap by mistake. Somebody who said so on the web has no Chili to hear it in.
        .confirmationDialog(p.userId == nil ? "Put it back to owed?" : "Tell \(p.first) it hasn't come yet?", isPresented: $asking, titleVisibility: .visible) {
            Button(p.userId == nil ? "Put it back" : "Tell \(p.first)") { notYet(p) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(p.saidWords) goes back to owed.") }
    }

    /// Your word alone isn't the end of it when they're on Chili: the page says so, and so does the message with Undo.
    private var undoWords: String? {
        guard let p = tab.person(key), p.youOwe, p.youSay else { return nil }
        return String(localized: "Waiting for \(p.first) to agree")
    }

    private func send(_ p: TabPerson) {
        busy = true
        Task {
            if await tab.tell(p.key) { Haptics.verdictSaved(); tab.used(p.key) }
            busy = false
        }
    }

    private func notYet(_ p: TabPerson) {
        busy = true
        Task {
            if !(await tab.notYet(p.key)) { tab.problem = String(localized: "That didn't go through. Try again.") }
            busy = false
        }
    }

    private func settle(_ p: TabPerson, said: Bool = false) {
        busy = true
        Task {
            let b = await tab.settle(p.key, said: said)
            busy = false
            if b != nil { Haptics.verdictSaved(); undo = b }
        }
    }
}

private struct TabProblem: ViewModifier {
    @ObservedObject private var tab = TabStore.shared
    func body(content: Content) -> some View {
        content.alert("The tab", isPresented: Binding(get: { tab.problem != nil }, set: { if !$0 { tab.problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(tab.problem ?? "") }
    }
}

// MARK: - On the bill itself

/// Under the shares: who paid, and the way to the tab with whoever it's between.
struct BillTabRows: View {
    let outing: Outing
    @ObservedObject private var tab = TabStore.shared
    @State private var showing: Shown?
    private struct Shown: Identifiable { let id: String }

    /// Everyone with a share, as the tab knows them.
    private var seats: [(key: String, name: String)] {
        (outing.shares ?? []).map { s in
            let k = TabKey.of(userId: s.userId, name: s.name)
            return (k, k == TabKey.me ? String(localized: "You") : outing.seat(s))
        }
    }
    /// The one it's between: whoever paid, or the only one who still owes you.
    private var other: String? {
        guard let by = outing.paidBy else { return nil }
        if by != TabKey.me { return seats.contains { $0.key == TabKey.me } ? by : nil }
        let left = seats.map(\.key).filter { $0 != by && !(outing.paid ?? []).contains($0) }
        return left.count == 1 ? left[0] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Menu {
                MenuItems {
                    ForEach(Array(seats.enumerated()), id: \.offset) { _, s in
                        Button { Task { await tab.payer(s.key, on: outing.id) } } label: { if s.key == outing.paidBy { Label(s.name, systemImage: "checkmark") } else { Text(s.name) } }
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Text("Who paid?").font(.system(.body)).foregroundStyle(Ember.ink)
                    Spacer(minLength: 8)
                    Text(payer ?? String(localized: "Choose")).font(.system(.body, weight: .semibold)).foregroundStyle(payer == nil ? Ember.link : Ember.ink)
                    Image(systemName: "chevron.up.chevron.down").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
                }
                .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48).contentShape(Rectangle())
            }
            .accessibilityIdentifier("bill.payer")
            if let other, let p = tab.person(other) {
                Hairline().padding(.leading, 16)
                Button {
                    showing = Shown(id: other)
                } label: {
                    HStack(spacing: 12) {
                        // Who owes whom, over everything between you: under one bill, a bare amount read as that bill's.
                        if p.totals.count == 1, let t = p.totals.first {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.amount > 0 ? "\(p.first) owes you \(t.words)" : "You owe \(p.first) \(t.words)").font(.system(.body)).monospacedDigit().foregroundStyle(Ember.ink)
                                Text("All your bills together").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                        } else {
                            Text("Your tab with \(p.first)").font(.system(.body)).foregroundStyle(Ember.ink)
                            Spacer(minLength: 8)
                            if p.totals.isEmpty { Text("Settled up").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1) }
                        }
                        EmberChevron()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.row).accessibilityIdentifier("bill.tab")
            }
        }
        .clipShape(Corner.shape(Corner.tile)).emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .task(id: outing.id) { await AskAgain.until { await tab.load(); return tab.loaded } }
        .sheet(item: $showing) { s in
            NavigationStack { TabPersonView(key: s.id).toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { showing = nil } } } }
                .presentationBackground(Theme.ground)
        }
    }
    private var payer: String? {
        guard let by = outing.paidBy else { return nil }
        return seats.first { $0.key == by }?.name ?? outing.people.first { "u:" + $0.id == by }?.first
    }
}

/// Beside a share, in words: "Mark as paid", "I got it" once they say so, then "Paid". A bare circle didn't say what it was for.
struct PaidTick: View {
    let outing: Outing
    let key: String
    let name: String
    var body: some View {
        let paid = outing.paid?.contains(key) == true, said = outing.claimed?.contains(key) == true
        // Whoever paid the bill says it arrived; whoever owes says it's sent. A payer without Chili can't, so anyone can.
        let sure = outing.paidBy == TabKey.me || outing.paidBy?.hasPrefix("n:") == true
        let can = sure || (key == TabKey.me && !paid)
        let title = paid ? String(localized: "Paid") : sure ? (said ? String(localized: "I got it") : String(localized: "Mark as paid")) : said ? String(localized: "Undo") : String(localized: "I've paid")
        if can { Button { Haptics.verdictSaved(); Task { await TabStore.shared.paid(key, sure ? !paid : !said, on: outing.id, sure: sure) } } label: {
            SmallPill(title: title, icon: paid ? "checkmark" : nil).fixedSize()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title + ", " + name)
        .accessibilityAddTraits(paid ? .isSelected : [])
        .accessibilityIdentifier("paid.\(key)") }
    }
}

// MARK: - A whole trip

/// On a trip with shared bills in it.
struct TripTabRow: View {
    let trip: BuiltTrip
    @ObservedObject private var store = Store.shared
    @State private var showing = false
    private var ids: [String] {
        #if DEBUG
        if AppConfig.demo, Launch.has("-tripTab") { return ["demo-outing"] }   // UI tests: a trip with a shared bill in it
        #endif
        var seen = Set<String>()
        return store.visits.filter { v in let d = TripDay(v.visitDate, .current); return v.place.country == trip.country && d >= trip.first && d <= trip.last }.compactMap(\.outingId).filter { seen.insert($0).inserted }
    }
    var body: some View {
        if !ids.isEmpty {
            Button { showing = true } label: {
                PlainRowLabel(title: String(localized: "Settle the trip"), subtitle: String(localized: "Every shared bill, in as few payments as possible"))
            }
            .buttonStyle(.row).accessibilityIdentifier("trip.settle")
            .sheet(isPresented: $showing) { NavigationStack { TripTabView(title: trip.title, ids: ids) }.presentationBackground(Theme.ground) }
        }
    }
}

struct TripTabView: View {
    let title: String, ids: [String]
    private struct Who: Decodable { let key: String; let userId: String?; let name: String?; let avatarVersion: Int64?
        @MainActor var me: Bool { key == TabKey.me }
        @MainActor var shown: String { me ? String(localized: "You") : userId == nil ? (name.map(loc) ?? String(localized: "Someone")) : FirstName.of(name ?? "") }
        var friend: Friend { Friend(id: userId ?? "contact-" + (name ?? ""), name: name ?? "", avatarVersion: avatarVersion) }
    }
    private struct Pay: Decodable { let from: Who; let to: Who; let currency: String; let country: String?; let amount: Double
        var words: String { Money.exact(currency, amount, country: country ?? "") }
        /// Each way round is a sentence of its own, so other languages can say it right.
        @MainActor var line: String { from.me ? String(localized: "You pay \(to.shown)") : to.me ? String(localized: "\(from.shown) pays you") : String(localized: "\(from.shown) pays \(to.shown)") }
        /// For everyone: "you" is nobody in particular there.
        @MainActor func sent(_ my: String) -> String { String(localized: "\(from.me ? my : from.shown) pays \(to.me ? my : to.shown)") + ": " + words }
    }
    private struct R: Decodable { let bills: Int; let batch: String?; let payments: [Pay] }
    @State private var got: R?
    @State private var failed = false
    @State private var busy = false
    @State private var undo: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let r = got {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(r.payments.isEmpty ? "Everyone is settled up." : r.payments.count == 1 ? "One payment and it's settled." : "\(r.payments.count) payments and it's settled.")
                            .typo(.title).foregroundStyle(Ember.ink).accessibilityIdentifier("trip.payments")
                        if r.bills < ids.count { Text("Bills that don't say who paid aren't in it.").font(.system(.body)).foregroundStyle(Ember.ink2) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if !r.payments.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(r.payments.enumerated()), id: \.offset) { i, p in
                                HStack(spacing: 12) {
                                    Avatar(friend: p.from.friend, size: 40)
                                    Text(p.line).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Text(p.words).font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink).lineLimit(1)
                                }
                                .padding(12).accessibilityElement(children: .combine)
                                if i < r.payments.count - 1 { Hairline().padding(.leading, 12) }
                            }
                        }
                        .plate(Corner.shape(Corner.card))
                        let my = FirstName.of(Session.shared.user?.displayName ?? "")
                        ShareLink(item: ([title] + r.payments.map { $0.sent(my) }).joined(separator: "\n")) { Text("Send it to everyone") }.buttonStyle(EmberButtonStyle(height: 52))
                        Button("Everyone has paid") { busy = true; Task { await load(settle: true); busy = false } }.buttonStyle(QuietButtonStyle(height: 52)).disabled(busy).accessibilityIdentifier("trip.settled")
                    }
                } else if failed {
                    LoadFailedRow(title: String(localized: "Couldn't add it up.")) { await load() }
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48).readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
        .safeAreaInset(edge: .bottom) {
            if let b = undo { UndoToast(text: String(localized: "Marked as paid")) { undo = nil; Task { if await TabStore.shared.undo(b) { await load() } else { undo = b } } }.padding(.horizontal, Theme.margin).padding(.bottom, 8) }
        }
        .task { await load() }
        .modifier(TabProblem())
    }

    private func load(settle: Bool = false) async {
        struct B: Encodable { let outingIds: [String]; let settle: Bool }
        if AppConfig.demo {
            let me = Who(key: TabKey.me, userId: "me", name: "You", avatarVersion: nil), arjun = Who(key: "u:f-arjun", userId: "f-arjun", name: "Arjun", avatarVersion: nil), mei = Who(key: "u:f-mei", userId: "f-mei", name: "Mei", avatarVersion: nil)
            got = R(bills: ids.count, batch: nil, payments: settle ? [] : [Pay(from: mei, to: me, currency: "¥", country: "JP", amount: 21_400), Pay(from: arjun, to: mei, currency: "¥", country: "JP", amount: 6_250)])
            return
        }
        failed = false
        guard let r: R = try? await API.call("POST", "/tab/trip", body: B(outingIds: Array(ids.prefix(120)), settle: settle)) else {
            failed = got == nil
            if settle { TabStore.shared.problem = String(localized: "That didn't go through. Try again.") }
            return
        }
        got = r
        if settle { Haptics.verdictSaved(); undo = r.batch; await TabStore.shared.load() }
    }
}
#endif
