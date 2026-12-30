#if !APPCLIP
import SwiftUI

// MARK: - The table on screen: its day, time and people, and what to do next

/// Everything under the title. The same in Ask, where it's always dark, and on a place's own page.
struct TableDetails: View {
    @ObservedObject var talk: TableTalk
    @ObservedObject private var count = BookCount.shared
    @ObservedObject private var pro = Pro.shared
    @EnvironmentObject private var store: Store
    @State private var taking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch talk.step {
            case .details: if !talk.ways.walkIns { rows }; send
            case .changing: rows; send; quiet(String(localized: "Cancel the table"), "table.cancel") { talk.cancel() }
            case .cancelling: send; quiet(String(localized: "Keep it"), "table.keep") { talk.back() }
            case .asked: answers
            case .full: others
            case .booked: booked
            case .gone: EmptyView()
            }
        }
        .animation(Weight.settle, value: talk.editing)
        .disabled(taking)
    }

    // MARK: Day, time, people

    private var rows: some View {
        VStack(spacing: 0) {
            row(.day, String(localized: "Day"), talk.want.day.map { TableTalk.day($0) })
            Hairline()
            row(.time, String(localized: "Time"), talk.want.minutes.map(TableTalk.clock))
            Hairline()
            row(.party, String(localized: "People"), talk.want.party > 0 ? "\(talk.want.party)" : nil)
        }
        .padding(.top, 12)
    }

    @ViewBuilder private func row(_ r: TableTalk.Row, _ name: String, _ value: String?) -> some View {
        let open = value == nil || talk.editing == r
        VStack(alignment: .leading, spacing: 0) {
            Button { talk.editing = talk.editing == r ? nil : r } label: {
                HStack(spacing: 16) {
                    Text(name).font(Typo.body).foregroundStyle(Ember.ink2)
                    Spacer(minLength: 8)
                    if let value { Text(value).font(Typo.body.weight(.medium)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(minHeight: 48)
            }
            .buttonStyle(RowStyle()).disabled(value == nil)
            .accessibilityLabel(value.map { "\(name), \($0)" } ?? name).accessibilityHint(value == nil ? "" : String(localized: "Opens the choices"))
            .accessibilityIdentifier("table.\(r)")
            if open { picks(r).padding(.bottom, 12).transition(.opacity) }
        }
    }

    private func picks(_ r: TableTalk.Row) -> some View {
        ScrollViewReader { at in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    switch r {
                    case .day: ForEach(days, id: \.self) { d in pick(name(d), talk.want.day == d, d) { talk.want.day = d } }
                    case .time: ForEach(times, id: \.self) { m in pick(TableTalk.clock(m), talk.want.minutes == m, m) { talk.want.minutes = m } }
                    case .party: ForEach(1...20, id: \.self) { n in pick("\(n)", talk.want.party == n, n) { talk.want.party = n } }
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .padding(.horizontal, -Theme.margin)
            .onAppear {
                switch r {
                case .day: if let d = talk.want.day { at.scrollTo(d, anchor: .center) }
                case .time: at.scrollTo(middle, anchor: .center)
                case .party: if talk.want.party > 0 { at.scrollTo(talk.want.party, anchor: .center) }
                }
            }
        }
    }
    private func pick(_ title: String, _ on: Bool, _ id: some Hashable, _ tap: @escaping () -> Void) -> some View {
        Button { tap(); talk.editing = nil } label: {
            Text(title).scaledFont(15, .medium, cap: 1.6).monospacedDigit().foregroundStyle(on ? Theme.ground : Ember.ink)
                .padding(.horizontal, 16).frame(minWidth: 52, minHeight: 44)
                .background(on ? Ember.ink : Ember.wash, in: Capsule())
        }
        .buttonStyle(.pressable).id(id)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var days: [TripDay] {
        var l = (0..<28).map { talk.today.adding($0) }
        if let d = talk.want.day, !l.contains(d) { l.append(d) }
        return l
    }
    private func name(_ d: TripDay) -> String {
        d == talk.today ? String(localized: "Today") : d == talk.today.adding(1) ? String(localized: "Tomorrow") : TableTalk.day(d, short: true)
    }
    /// Every half hour, today only what's left of it. One they said themselves ("7:15") is in there too.
    private var times: [Int] {
        var l = Array(stride(from: talk.place.experience == .bar ? 12 * 60 : 7 * 60, through: 23 * 60 + 30, by: 30))
        if let m = talk.want.minutes, !l.contains(m) { l = (l + [m]).sorted() }
        guard talk.want.day == talk.today else { return l }
        let left = l.filter { !TableWant(day: talk.today, minutes: $0).isPast(.now, talk.zone) }
        return left.isEmpty ? l : left
    }

    /// Opens on the hour they said, or on when people usually go.
    private var middle: Int {
        let all = times
        if let m = talk.want.minutes, all.contains(m) { return m }
        let usual = talk.place.experience == .coffee ? 600 : 1140
        return all.first(where: { $0 >= usual }) ?? all.last ?? usual
    }

    // MARK: To them

    @ViewBuilder private var send: some View {
        let ways = talk.routes
        VStack(spacing: 12) {
            if talk.isLocked {
                small(String(localized: "You've had this month's free booking. Their number and website are on the spot's page."))
                EmberButton(title: String(localized: "Book with Chili Pro")) { talk.offering = true }.accessibilityIdentifier("table.pro")
            } else {
                if talk.step == .details, talk.isReady, ways.first == .whatsapp { note }
                if let first = ways.first, !(talk.ways.walkIns && talk.ways.phone == nil) {
                    EmberButton(title: talk.words(first)) { talk.go(first) }.disabled(!talk.isReady).accessibilityIdentifier("table.go")
                }
                if talk.isReady, !talk.ways.walkIns { ForEach(ways.dropFirst(), id: \.self) { w in second(talk.words(w), "table.other") { talk.go(w) } } }
                // From the place's own page nobody has to say when first.
                if !talk.isReady, !talk.counts, talk.step == .details, let first = ways.first { second(first == .call ? talk.words(.call) : String(localized: "Skip this and open it"), "table.skip") { talk.go(first, asItIs: true) } }
                if talk.isReady, !talk.footnote.isEmpty { small(talk.footnote) }
                if talk.isReady, talk.isFreeOne { small(String(localized: "One booking a month is free.")) }
            }
        }
        .padding(.top, 20)
    }
    /// What WhatsApp will open with, before it does.
    private var note: some View {
        Text(talk.message).font(Typo.body).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Ember.wash, in: RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            .accessibilityIdentifier("table.message")
    }
    private func small(_ s: String) -> some View {
        Text(s).font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
    }
    private func second(_ title: String, _ id: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).scaledFont(17, .semibold, cap: 1.6).foregroundStyle(Ember.ink).multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 52).background(Ember.wash, in: Capsule())
        }
        .buttonStyle(.pressable).accessibilityIdentifier(id)
    }
    private func quiet(_ title: String, _ id: String, _ tap: @escaping () -> Void) -> some View { second(title, id, tap).padding(.top, 12) }

    // MARK: How it went

    private var answers: some View {
        VStack(spacing: 12) {
            if talk.held == nil {
                EmberButton(title: String(localized: "Yes, it's booked")) { talk.yes(store) }.accessibilityIdentifier("table.yes")
                second(String(localized: "They're full"), "table.full") { talk.full(store) }
                second(String(localized: "Not yet"), "table.notyet") { talk.notYet() }
            } else {
                EmberButton(title: String(localized: "Yes, they did")) { talk.yes(store) }.accessibilityIdentifier("table.yes")
                second(String(localized: "Not yet"), "table.notyet") { talk.notYet() }
            }
        }
        .padding(.top, 20)
    }

    private var others: some View {
        VStack(spacing: 0) {
            ForEach(Array(talk.others.enumerated()), id: \.element.id) { i, o in
                if i > 0 { Hairline() }
                item(o.title, o.line, "table.option.\(i)") { taking = true; Task { await talk.take(o); taking = false } }
            }
            if talk.ways.phone != nil {
                if !talk.others.isEmpty { Hairline() }
                item(String(localized: "Call \(talk.place.name)"), String(localized: "Someone may have cancelled"), "table.call") { talk.ringAgain() }
            }
        }
        .padding(.top, 12)
    }

    private var booked: some View {
        VStack(spacing: 0) {
            item(String(localized: "Tell the others"), String(localized: "Sends the place and the time"), "table.tell") { talk.tellTheOthers() }
            Hairline()
            item(String(localized: "Add to calendar"), String(localized: "With a nudge two hours before"), "table.calendar") { talk.adding = talk.held }
            Hairline()
            item(String(localized: "Change or cancel"), String(localized: "Or just tell Chili"), "table.change") { talk.change() }
        }
        .padding(.top, 12)
    }
    private func item(_ title: String, _ line: String, _ id: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Typo.body.weight(.medium)).foregroundStyle(Ember.ink)
                    Text(line).font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true)
            }
            .padding(.vertical, 12)
        }
        .buttonStyle(RowStyle()).accessibilityElement(children: .combine).accessibilityIdentifier(id)
    }
}

/// Their page, the calendar and the way back from WhatsApp or a call. Kept off the words themselves, which come and go.
struct TableHands: ViewModifier {
    @ObservedObject var talk: TableTalk
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content
            .background { Color.clear.sheet(item: $talk.web, onDismiss: { talk.ask() }) { SafariView(url: $0.url).ignoresSafeArea() } }
            .background { Color.clear.sheet(item: $talk.adding) { TableEvent(table: $0).ignoresSafeArea() } }
            .background { Color.clear.fullScreenCover(isPresented: $talk.offering) { ChiliProView(carriesOn: true, from: .ask) } }
            .onChange(of: phase) { _, p in if p == .active { talk.cameBack() } }
    }
}
extension View {
    /// Behind the page, never around it: a table coming or going must not start the page again.
    func tableHands(_ t: TableTalk?) -> some View { background { if let t { Color.clear.modifier(TableHands(talk: t)).id(t.id) } } }
}

/// On a place's page: the Book button, or the table they have there.
struct TableSheet: View {
    @ObservedObject var talk: TableTalk
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(talk.title).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("table.title")
                    ForEach(talk.lines, id: \.self) { Text($0).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
                    TableDetails(talk: talk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.ground.ignoresSafeArea())
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .modifier(TableHands(talk: talk))
        .onDisappear { if talk.step == .details { Tables.shared.left(talk.place, talk.want) } }
        .presentationDetents([.large]).presentationBackground(Theme.ground)
    }
}
#endif
