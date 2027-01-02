#if !APPCLIP
import SwiftUI

// MARK: - The bill, in the chat with whoever you split it with
//
// Nothing of its own: the sums are the tab's (TheTab.swift) and the bill is the shared visit's (Outings.swift). So a bill
// ticked off here is ticked off everywhere, and the other way round.

@MainActor
enum ChatBills {
    static func with(_ friendId: String) -> TabPerson? { TabStore.shared.person("u:" + friendId) }
    static func bill(_ outing: String, _ friendId: String) -> TabPerson.Bill? { with(friendId)?.bills.first { $0.outingId == outing } }

    /// The ones that belong in the chat on their own: not under a place you picked a day for here, and from
    /// since the chat began or just before it: dinner first, then the chat. Older ones still open are in the line above it.
    static func loose(_ friendId: String, cards: [ChatCard], since: Date?) -> [TabPerson.Bill] {
        let shown = Set(cards.compactMap { ChatPlans.visit($0)?.outingId })
        return (with(friendId)?.bills ?? []).filter { b in
            !shown.contains(b.outingId) && b.amount != 0 && (since.map { b.visitDate >= $0.addingTimeInterval(-2 * 86_400) } ?? false)
        }.sorted { $0.visitDate < $1.visitDate }
    }

    /// A crew: dinners several of you were at, with a bill on them, since its chat began. Not the ones under a plan made here.
    static func crew(_ c: CrewChat?, cards: [ChatCard], since: Date?) -> [Outing] {
        guard let c, let since else { return [] }
        let shown = Set(cards.compactMap { ChatPlans.visit($0)?.outingId }), ids = Set(c.others.map(\.id))
        return OutingStore.shared.byId.values.filter { o in
            o.bill != nil && !o.invited && !shown.contains(o.id) && o.visitDate >= since.addingTimeInterval(-2 * 86_400)
                && o.people.filter { ids.contains($0.id) }.count > 1
        }.sorted { $0.visitDate < $1.visitDate }
    }
}

/// Everything open between the two of you, above the chat. Tapping it opens your tab with them.
struct ChatTabLine: View {
    let friend: Friend
    @ObservedObject private var tab = TabStore.shared
    @State private var showing = false
    private var key: String { "u:" + friend.id }

    var body: some View {
        if let p = tab.person(key), let t = p.totals.first {
            let first = FirstName.of(friend.name)
            Button { showing = true } label: {
                HStack(spacing: 8) {
                    Text(p.totals.count > 1 ? "Your tab with \(first)" : t.amount > 0 ? "\(first) owes you \(t.words)" : "You owe \(first) \(t.words)")
                        .font(.system(.subheadline, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    EmberChevron()
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).frame(minHeight: 44).contentShape(Rectangle())
                .readableColumn()
            }
            .buttonStyle(.row).accessibilityIdentifier("chat.tab")
            .background(Theme.ground)
            .overlay(alignment: .bottom) { Hairline() }
            .sheet(isPresented: $showing) {
                NavigationStack { TabPersonView(key: key).toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { showing = false } } } }
                    .presentationBackground(Theme.ground)
            }
        }
    }
}

/// One bill between the two of you: whose turn it is to pay, and the one thing left to do about it.
struct ChatBillState: View {
    let bill: TabPerson.Bill
    let friend: Friend
    @State private var busy = false
    @State private var asking = false

    var body: some View {
        let first = FirstName.of(friend.name)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(words(first)).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(bill.plain).typo(.section).monospacedDigit().foregroundStyle(bill.settled ? Ember.ink2 : Ember.ink).lineLimit(1).fixedSize()
            }
            .accessibilityElement(children: .combine)
            if !bill.settled {
                if bill.youPaid {
                    let done = { tick("u:" + friend.id, true, sure: true) }
                    if bill.claimed {
                        // Side by side, or one under the other when they don't fit.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { got(done); not }
                            VStack(alignment: .leading, spacing: 8) { got(done); not }
                        }
                    } else { Button("\(first) has paid", action: done).buttonStyle(.quiet) }
                } else if bill.claimed {
                    Button("I haven't paid yet") { tick(TabKey.me, false, sure: false) }.buttonStyle(.quiet)
                } else {
                    CreamButton(title: String(localized: "I've paid \(first)")) { tick(TabKey.me, true, sure: false) }
                }
            }
        }
        .disabled(busy)
        .confirmationDialog("Tell \(first) it hasn't come yet?", isPresented: $asking, titleVisibility: .visible) {
            Button("Tell \(first)") {
                busy = true
                Task {
                    if !(await TabStore.shared.notYet("u:" + friend.id, on: bill.outingId)) { Store.shared.fail(String(localized: "That didn't go through. Try again.")) }
                    busy = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(bill.plain) goes back to owed.") }
    }
    private func got(_ done: @escaping () -> Void) -> some View { CreamButton(title: String(localized: "I got it"), action: done) }
    private var not: some View { Button("Not yet") { asking = true }.buttonStyle(.quiet).fixedSize() }

    private func words(_ first: String) -> String {
        if bill.settled { return bill.youPaid ? String(localized: "\(first) paid you back") : String(localized: "You paid \(first) back") }
        if bill.youPaid { return bill.claimed ? String(localized: "\(first) says it's paid.") : String(localized: "\(first) owes you") }
        return bill.claimed ? String(localized: "You've said you've paid") : String(localized: "You owe \(first)")
    }

    private func tick(_ who: String, _ on: Bool, sure: Bool) {
        busy = true
        Task {
            await TabStore.shared.paid(who, on, on: bill.outingId, sure: sure)
            busy = false
            if TabStore.shared.problem == nil { if on { Haptics.verdictSaved() } } else { Store.shared.fail(TabStore.shared.problem ?? ""); TabStore.shared.problem = nil }
        }
    }
}

/// A bill from a visit that wasn't planned here.
struct ChatBillCard: View {
    let bill: TabPerson.Bill
    let friend: Friend
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(bill.place).typo(.section).foregroundStyle(Ember.ink)
                Text("The bill, \(bill.visitDate.formatted(.dateTime.day().month(.wide)))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
            ChatBillState(bill: bill, friend: friend)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .plate(Corner.shape(Corner.card))
        .accessibilityIdentifier("chat.bill")
    }
}

/// A dinner the crew was at: the bill as its visit has it, everyone's share and who has paid.
struct CrewBillCard: View {
    let outing: Outing
    var body: some View {
        if let bill = outing.bill {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(outing.place.name).typo(.section).foregroundStyle(Ember.ink)
                    Text(outing.visitDate.dayWords).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
                OutingBillCard(outing: outing, bill: bill)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .plate(Corner.shape(Corner.card))
            .accessibilityIdentifier("chat.bill")
        }
    }
}

/// Under everyone's verdict on a place the crew went to: its bill, or a way to put one on it.
struct CrewPlaceBill: View {
    let card: ChatCard
    @EnvironmentObject var store: Store
    @ObservedObject private var outings = OutingStore.shared
    @State private var adding: Visit?

    var body: some View {
        if let v = ChatPlans.visit(card), let id = v.outingId, let o = outings.byId[id] {
            VStack(alignment: .leading, spacing: 16) {
                if let bill = o.bill { Hairline(); OutingBillCard(outing: o, bill: bill) } else { Button("Add the bill") { adding = v }.buttonStyle(.quiet) }
            }
            .sheet(item: $adding, onDismiss: { Task { for _ in 0..<3 { try? await Task.sleep(for: .seconds(2)); _ = await outings.get(id); if outings.byId[id]?.bill != nil { return } } } }) { v in
                LogVisitView(place: v.place, editing: v).environmentObject(store).chosenAppearance()
            }
        }
    }
}

/// Under both verdicts on a place you went to together: put the bill on it, say who paid, then who still owes.
struct ChatPlaceBill: View {
    let card: ChatCard
    let friend: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var tab = TabStore.shared
    @ObservedObject private var outings = OutingStore.shared
    @State private var adding: Visit?

    var body: some View {
        if let v = ChatPlans.visit(card), let id = v.outingId, let o = outings.byId[id] {
            VStack(alignment: .leading, spacing: 16) {
                if let b = tab.person("u:" + friend.id)?.bills.first(where: { $0.outingId == id }), b.amount != 0 {
                    Hairline()
                    ChatBillState(bill: b, friend: friend)
                } else if let bill = o.bill {
                    // Two of you, so there are two answers. More people: the visit has everyone.
                    if o.paidBy == nil {
                        Hairline()
                        Text("Who paid the \(Money.exact(bill.currency, bill.total, country: card.place.country))?").font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            Button("I did") { Task { await tab.payer(TabKey.me, on: id) } }.buttonStyle(.quiet)
                            Button("\(FirstName.of(friend.name)) did") { Task { await tab.payer("u:" + friend.id, on: id) } }.buttonStyle(.quiet)
                        }
                    }
                } else {
                    Button("Add the bill") { adding = v }.buttonStyle(.quiet)
                }
            }
            .sheet(item: $adding, onDismiss: {
                // The visit saves on its own; the sums follow it.
                Task { for _ in 0..<3 { try? await Task.sleep(for: .seconds(2)); _ = await outings.get(id); await tab.load(); if outings.byId[id]?.bill != nil { return } } }
            }) { v in
                LogVisitView(place: v.place, editing: v).environmentObject(store).chosenAppearance()
            }
        }
    }
}
#endif
