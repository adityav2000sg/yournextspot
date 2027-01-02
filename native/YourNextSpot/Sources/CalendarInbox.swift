import SwiftUI
import EventKit

// MARK: - Walking back through your past
//
// What the calendar found, one question at a time: the month, the day in it, what the entry was called, and the place.
// Were you there comes first, and how it was only after a yes. The same place on several days is one question with its days
// side by side. Nothing already known is asked again, and a place you said yes to and put off comes straight to the verdict.

/// A place the calendar found, with every day it was found on, newest first.
struct CalendarFind: Identifiable, Hashable {
    let place: Place
    let bookings: [CalendarWatch.Booking]
    var id: String { place.id }
    var latest: CalendarWatch.Booking { bookings[0] }

    @MainActor static func all(_ bookings: [CalendarWatch.Booking]) -> [CalendarFind] {
        let been = bookings.filter { $0.date < .now && !CalendarWatch.isLogged($0, in: Store.shared) }
        return Dictionary(grouping: been, by: \.place.id).values
            .map { CalendarFind(place: $0[0].place, bookings: $0.sorted { $0.date > $1.date }) }
            .sorted { $0.latest.date > $1.latest.date }
    }
}

struct WalkBackView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var answers = WaitingAnswers.shared
    @State private var access = EKEventStore.authorizationStatus(for: .event)
    /// The question on the page. It stays until it's answered, even when an older find arrives.
    @State private var now: CalendarFind?
    @State private var yes = false
    /// Just said yes: "Rate it later" lands where that button was, so a second touch there mustn't skip the verdict.
    @State private var settling = false
    /// Days of this place you say you weren't there.
    @State private var off: Set<String> = []
    @State private var picked: Rating?
    /// Put off this time: they come back the next time this is opened.
    @State private var later: Set<String> = []
    @State private var last: Answer?
    @State private var days = 0
    /// The visits these answers made, newest answer first, to open once there's nothing left to ask.
    @State private var made: [String] = []
    @State private var list = false

    private enum Answer { case hid([CalendarWatch.Booking]), rated([String], hid: [CalendarWatch.Booking]) }
    private var refused: Bool { !AppConfig.demo && FreeRules.calendar && access != .fullAccess && access != .notDetermined }
    private var finds: [CalendarFind] { CalendarFind.all(watch.unlogged) }
    private var left: [CalendarFind] { finds.filter { !later.contains($0.id) } }

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                ScrollView {
                    Group {
                        if let now { question(now, short: g.size.height < 700 || typeSize.isAccessibilitySize).id(now.id).transition(.opacity) } else { rest }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                    .readableColumn()
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if let now { dock(now) } }
            .background(Theme.ground)
            .navigationTitle(now == nil ? "" : String(localized: "\(left.count) to go"))
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if last != nil { Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }.tint(Ember.ink).accessibilityLabel("Undo") }
                    if refused == false { Button { list = true } label: { Image(systemName: "list.bullet") }.tint(Ember.ink).accessibilityLabel("See them all").accessibilityIdentifier("walk.list") }
                }
            }
            .navigationDestination(isPresented: $list) { PastFindsList(open: { f in list = false; show(f) }) }
            .appDestinations()
        }
        .plainPushes()
        .sessionErrors()
        .presentationBackground(Theme.ground)
        .task {
            // Opened before Chili was ever allowed to look: this is where it asks.
            if access == .notDetermined, !AppConfig.demo, FreeRules.calendar { await watch.connect(store: store); access = EKEventStore.authorizationStatus(for: .event) }
            next()
            await watch.scan(store: store)
        }
        .onAppear { watch.checking = nil }
        // The first find while it's still reading, or this one answered from its own page.
        .onChange(of: watch.unlogged) { _, _ in
            if now == nil || (picked == nil && !finds.contains { $0.id == now?.id }) { next() }
        }
        .onChange(of: store.visits.count) { _, _ in watch.sweep(store: store) }
    }

    // MARK: The question

    @ViewBuilder private func question(_ f: CalendarFind, short: Bool) -> some View {
        if f.bookings.count > 1 { several(f) } else { one(f, short: short) }
    }

    private func one(_ f: CalendarFind, short: Bool) -> some View {
        let b = f.latest
        return VStack(alignment: .leading, spacing: 12) {
            Text(b.when.formatted(.dateTime.month(.wide).year())).typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            // Once they say yes, the verdict has to be on the screen without scrolling: the month makes room for it.
            if !(yes && short) { MonthPage(day: b.when, kind: f.place.experience, short: short || yes) }
            Entry(title: b.title?.trimmingCharacters(in: .whitespaces) ?? "", booking: b)
            #if !APPCLIP
            if !yes { PhotosThatDay(booking: b) }
            #endif
            if yes && short { verdict(String(localized: "How was it?")).padding(.bottom, 12) }
            tile(f)
            if yes && !short { verdict(String(localized: "How was it?")) }
        }
    }

    /// The entry as it sits in the calendar: a coloured edge, its name, its day and time, and which calendar it's in.
    private struct Entry: View {
        let title: String
        let booking: CalendarWatch.Booking
        var body: some View {
            HStack(spacing: 12) {
                Capsule().fill(booking.place.experience.flat).frame(width: 4)
                VStack(alignment: .leading, spacing: 4) {
                    if !title.isEmpty { Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink) }
                    Text(booking.when.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Text(booking.source).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(8).padding(.trailing, 8).frame(minHeight: 44)
            .background(booking.place.experience.flat.opacity(0.13), in: Corner.shape(12))
            .accessibilityElement(children: .combine)
        }
    }

    private func tile(_ f: CalendarFind) -> some View {
        ZoomLink(value: Route.place(f.place)) { SpotTile(place: f.place, line: f.place.kindLine) }
            .buttonStyle(HeavyPressStyle(shrink: false))
            // Logged from its own page instead: on this day, not today's.
            .simultaneousGesture(TapGesture().onEnded { watch.checking = f.latest })
            .accessibilityHint("Opens the spot's page, to check it's the right one")
    }

    private func several(_ f: CalendarFind) -> some View {
        let on = f.bookings.filter { !off.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(f.bookings.count) times at \(f.place.name)?").typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Tap a day you weren't there.").font(.system(.body)).foregroundStyle(Ember.ink2)
                if let s = CalendarWatch.sources(f.bookings) { Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 12) {
                ForEach(f.bookings) { b in
                    let there = !off.contains(b.id)
                    Button { withAnimation(Weight.fade) { if there { off.insert(b.id) } else { off.remove(b.id) } } } label: {
                        DayTile(day: b.when, kind: f.place.experience, big: true, on: there)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(there ? .isSelected : [])
                    .accessibilityHint(b.title ?? "")
                    .sensoryFeedback(.selection, trigger: there)
                }
            }
            if on > 0 {
                verdict(on == f.bookings.count ? String(localized: "Yes to all \(on). How was it?") : String(localized: "Yes to \(on). How was it?"))
            }
            tile(f)
        }
    }

    private func verdict(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: title)
            VerdictButtons(picked: picked, lit: true) { rate($0) }
        }
        .padding(.top, 12)
        .transition(.opacity)
    }

    // MARK: The buttons at the foot

    private func dock(_ f: CalendarFind) -> some View {
        Group {
            if f.bookings.count > 1 {
                if f.bookings.allSatisfy({ off.contains($0.id) }) {
                    EmberButton(title: String(localized: "I wasn't there")) { no(f) }
                } else {
                    Button("Decide later") { putOff(f) }.buttonStyle(QuietButtonStyle(height: 52))
                }
            } else if yes {
                Button("Rate it later") { if !settling { putOff(f) } }.buttonStyle(QuietButtonStyle(height: 52))
            } else {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Button { no(f) } label: { Label("Not there", systemImage: "xmark") }.buttonStyle(QuietButtonStyle(height: 52)).accessibilityIdentifier("walk.no")
                    EmberButton(title: String(localized: "I was here"), icon: "checkmark") {
                        answers.confirm(f.bookings.map(WaitingInbox.rateID))
                        withAnimation(Weight.settle) { yes = true }
                        settling = true
                        Task { try? await Task.sleep(for: .milliseconds(700)); settling = false }
                    }
                    .accessibilityIdentifier("walk.yes")
                }
            }
        }
        .disabled(picked != nil)
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 12)
        .readableColumn()
        .bottomGround()
    }

    // MARK: Nothing to ask

    @ViewBuilder private var rest: some View {
        if refused {
            VStack(alignment: .leading, spacing: 24) {
                Text("Allow calendar access in Settings to find past visits").typo(.title).foregroundStyle(Ember.ink)
                EmberButton(title: String(localized: "Open Settings")) { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            }
            .padding(.top, 24)
        } else if watch.scanning, watch.searchesLeft > 0 {
            CalendarReading()
        } else {
            VStack(alignment: .leading, spacing: 24) {
                Text(days > 0 ? String(localized: "\(days) days added") : later.isEmpty ? String(localized: "All caught up") : String(localized: "You can finish this later"))
                    .typo(.hero).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                let added = made.compactMap { id in store.visits.first { $0.id == id } }
                if !added.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Open one to add photos, who came or what you had.").font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
                        ForEach(added) { v in
                            if v.id != added.first?.id { Hairline() }
                            NavigationLink(value: Route.visit(v.id)) { madeRow(v) }.buttonStyle(.row)
                        }
                    }
                }
                EmberButton(title: String(localized: "Done")) { dismiss() }
            }
            .padding(.top, 48)
        }
    }

    private func madeRow(_ v: Visit) -> some View {
        HStack(spacing: 16) {
            PlaceThumb(place: v.place, size: CGSize(width: 112, height: 112), corner: 14).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(v.place.name).typo(.group).foregroundStyle(Ember.ink)
                Text(v.visitDate.dayWords).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            EmberChevron()
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Answers

    private func show(_ f: CalendarFind) {
        withAnimation(Weight.settle) {
            now = f; off = []; picked = nil
            yes = f.bookings.count == 1 && answers.confirmed.contains(WaitingInbox.rateID(f.latest))
        }
    }
    private func next() {
        if let f = left.first(where: { $0.id != now?.id || picked == nil }) ?? left.first { show(f) } else { withAnimation(Weight.settle) { now = nil; picked = nil } }
    }
    private func no(_ f: CalendarFind) {
        last = .hid(f.bookings)
        f.bookings.forEach(watch.hide)   // the change to `unlogged` brings the next one
    }
    private func putOff(_ f: CalendarFind) {
        later.insert(f.id)
        next()
    }
    /// One tap saves every day that's still on.
    private func rate(_ r: Rating) {
        guard picked == nil, let f = now else { return }
        picked = r
        Haptics.verdictSaved()
        let gone = f.bookings.filter { off.contains($0.id) }, there = f.bookings.filter { !off.contains($0.id) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            // Oldest first, so the latest one is what the place's own page leads with.
            let ids = there.reversed().map { b in Trips.quickRate(f.place, r, on: b.when, notify: false).id }
            there.forEach { watch.finished($0, store: store) }
            gone.forEach(watch.hide)
            days += there.count
            made = Array(ids) + made
            last = .rated(Array(ids), hid: gone)
            picked = nil
            next()
            UIAccessibility.post(notification: .announcement, argument: String(localized: "\(r.word), saved"))
        }
    }
    private func undo() {
        guard let l = last else { return }
        last = nil
        var back: String?
        switch l {
        case .hid(let b): b.forEach(watch.restore); back = b.first?.place.id
        case .rated(let ids, let hid):
            for id in ids { if let v = store.visits.first(where: { $0.id == id }) { back = v.place.id; store.deleteVisit(v) } }
            hid.forEach(watch.restore)
            days -= ids.count
            made.removeAll(where: ids.contains)
            watch.reconcile(store: store)
        }
        if let f = finds.first(where: { $0.id == back }) { show(f) }
    }
}

// MARK: - The calendar being read

/// Where it has got to: the month it's in, the year with the days it has read, the newest find, and how far there is to go.
struct CalendarReading: View {
    @ObservedObject private var watch = CalendarWatch.shared
    var body: some View {
        let day = watch.reading ?? .now
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(day.formatted(.dateTime.month(.wide).year())).typo(.large).foregroundStyle(Ember.ink).contentTransition(.numericText()).accessibilityAddTraits(.isHeader)
                Text("Reading your calendar").font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            YearPage(year: Calendar.current.component(.year, from: day), lit: watch.unlogged.map { LitDay(day: $0.when, kind: $0.place.experience) }, readTo: day)
            VStack(alignment: .leading, spacing: 12) {
                if let f = watch.found {
                    HStack(spacing: 12) {
                        DayLeaf(day: f.when)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.place.name).typo(.group).foregroundStyle(Ember.ink)
                            Text("Found just now").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .id(f.id).transition(.opacity)
                    .accessibilityElement(children: .combine)
                }
                ProgressView(value: Double(min(watch.entriesRead, watch.entries)), total: Double(max(watch.entries, 1))).tint(Ember.ember).scaleEffect(y: 2)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(watch.entriesRead) of \(watch.entries) events").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).monospacedDigit()
                    Spacer(minLength: 0)
                    if watch.minutesLeft > 0 { Text("About \(watch.minutesLeft) min left").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                }
            }
        }
        .animation(Weight.fade, value: watch.found?.id)
        .accessibilityIdentifier("past.reading")
    }
}

// MARK: - All of them

/// Every find still to answer, by year, with a no and a yes on each. A yes goes to its question for the verdict.
struct PastFindsList: View {
    let open: (CalendarFind) -> Void
    @ObservedObject private var watch = CalendarWatch.shared
    @ObservedObject private var store = Store.shared
    @State private var rest = false
    var body: some View {
        let all = CalendarFind.all(watch.unlogged), cal = Calendar.current
        let years = Dictionary(grouping: all) { cal.component(.year, from: $0.latest.when) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(all.isEmpty ? String(localized: "All caught up") : String(localized: "\(all.count) places to check")).typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                if let s = CalendarWatch.sources(all.flatMap(\.bookings)) { Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
                ForEach(years.keys.sorted(by: >), id: \.self) { y in
                    EmberTitle(title: String(y)).padding(.top, 32).padding(.bottom, 4)
                    ForEach(years[y] ?? []) { f in row(f).lineBelow(f.id != years[y]?.last?.id) }
                }
                Button { rest = true } label: { PlainRowLabel(title: String(localized: "Logged and hidden"), subtitle: String(localized: "Search them, or bring one back")) }
                    .buttonStyle(.row).padding(.top, 32)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
            .animation(Weight.settle, value: all.map(\.id))
        }
        .background(Theme.ground)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .sheet(isPresented: $rest) { CalendarFindsView().environmentObject(store) }
    }

    private func row(_ f: CalendarFind) -> some View {
        HStack(spacing: 12) {
            Button { open(f) } label: {
                HStack(spacing: 12) {
                    DayLeaf(day: f.latest.when)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        if let s = under(f) { Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .words()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HeavyPressStyle(shrink: false))
            YesNoButton(yes: false, label: String(localized: "I wasn't there")) { withAnimation(Weight.settle) { f.bookings.forEach(watch.hide) } }
            YesNoButton(yes: true, label: String(localized: "I was there")) {
                if f.bookings.count == 1 { WaitingAnswers.shared.confirm(f.bookings.map(WaitingInbox.rateID)) }
                open(f)
            }
        }
        .padding(.vertical, 8)
    }
    private func under(_ f: CalendarFind) -> String? {
        if f.bookings.count > 1 {
            let days = f.bookings.dropFirst().prefix(2).map { $0.when.formatted(.dateTime.month(.abbreviated).year()) }
            return String(localized: "\(f.bookings.count) times, also \(days.joined(separator: ", "))")
        }
        let t = f.latest.title?.trimmingCharacters(in: .whitespaces) ?? ""
        return t.isEmpty || t.lowercased() == f.place.name.lowercased() ? nil : t
    }
}
