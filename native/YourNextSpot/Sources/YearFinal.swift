import SwiftUI

// MARK: - The year's top five (1 November to 31 December)
// Your rankings stay inside a country all year. Once a year the best of each country meet: tap the one that wins until
// there's a top five. The order it gives is the one Hot Takes uses.

@MainActor
enum YearFinal {
    static func open(_ now: Date = .now) -> Bool {
        if Launch.has("-final") { return true }
        return Calendar.current.component(.month, from: now) >= 11
    }
    static var year: Int { Calendar.current.component(.year, from: .now) }
    static func title(_ year: Int) -> String { String(localized: "Your \(String(year)) top five") }

    /// This year's spots worth a place (Solid or better), each country's best five in your order.
    static func run(_ e: Experience, store: Store) -> FinalRun {
        let cal = Calendar.current, y = year
        let here = Set(store.visits.filter { $0.place.experience == e && cal.component(.year, from: $0.visitDate) == y }.map { Outlet.key($0.place) })
        let spots = store.ranked(e).filter { !store.countryKey($0).isEmpty && here.contains(Outlet.key($0)) && store.bestVerdict($0).rawValue >= Rating.solid.rawValue }
        let shelves = store.rankedCountries(e).map { c in
            spots.filter { store.countryKey($0) == c }.prefix(FinalRun.size).map { FinalRun.Entry(id: $0.id, tier: store.bestVerdict($0).rawValue) }
        }
        return FinalRun(shelves)
    }

    /// The kinds with something to settle. One country, or no two level on verdict: nothing to ask.
    static func kinds(store: Store) -> [Experience] {
        guard open() else { return [] }
        return Experience.allCases.filter { !run($0, store: store).over }
    }
}

/// Passport, under Hot Takes: the way in.
struct YearFinalRow: View {
    @State private var on = false
    var body: some View {
        EmberRowGroup {
            Button { on = true } label: {
                EmberRowLabel(icon: "trophy.fill", title: YearFinal.title(YearFinal.year), subtitle: String(localized: "Your best from each country, head to head."))
            }
            .buttonStyle(.row)
        }
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
        .fullScreenCover(isPresented: $on) { YearFinalView().environmentObject(Store.shared) }
        #if DEBUG
        .task { if Launch.once("-finalOpen") { on = true } }
        #endif
    }
}

struct YearFinalView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var kinds: [Experience] = []
    @State private var at = 0
    @State private var run = FinalRun([])
    /// Every step so far, so a slip can be taken back.
    @State private var history: [(at: Int, run: FinalRun)] = []
    @State private var done: [(kind: Experience, picks: [String])] = []
    @State private var tapped: String?

    private var kind: Experience? { kinds.indices.contains(at) ? kinds[at] : nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let kind { question(kind) } else if !done.isEmpty { result }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
                .readableColumn()
                .animation(.easeInOut(duration: 0.3), value: run)
                .animation(.easeInOut(duration: 0.3), value: at)
            }
            .background(Theme.ground)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if kind != nil, !history.isEmpty {
                        Button { back() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Back")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if kind == nil, !done.isEmpty {
                    PrimaryButton(title: String(localized: "Done")) { dismiss() }
                        .padding(.horizontal, Theme.margin).padding(.bottom, 8).readableColumn()
                }
            }
        }
        .onAppear {
            guard kinds.isEmpty else { return }
            kinds = YearFinal.kinds(store: store)
            if let k = kinds.first { run = YearFinal.run(k, store: store) } else { dismiss() }
        }
    }

    private func title(_ s: String) -> some View {
        Text(s).font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func question(_ e: Experience) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(e.name) · #\(run.picks.count + 1)").kicker().contentTransition(.numericText())
            title(String(localized: "Which one wins?"))
            Text("Your best from each country, head to head.").font(Typo.body).foregroundStyle(Ember.ink2)
        }
        VStack(spacing: 0) {
            ForEach(Array(run.contenders.enumerated()), id: \.element) { i, id in
                if let p = store.place(id) {
                    Button { choose(id, e) } label: {
                        row(p, line: [Store.countryName(store.countryKey(p)), store.bestVerdict(p).word]) {
                            Image(systemName: tapped == id ? "checkmark.circle.fill" : "circle").scaledFont(22, cap: 1.35)
                                .foregroundStyle(tapped == id ? Ember.ember : Ember.ink3).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.row)
                    .disabled(tapped != nil)
                    if i < run.contenders.count - 1 { EmberHairline(inset: 80) }
                }
            }
        }
        .id("\(at)-\(history.count)")
        .transition(.opacity)
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 28) {
            title(YearFinal.title(YearFinal.year))
            ForEach(done, id: \.kind) { d in
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.kind.name).kicker()
                    ForEach(Array(d.picks.enumerated()), id: \.element) { i, id in
                        if let p = store.place(id) {
                            row(p, line: [Store.countryName(store.countryKey(p))]) {
                                Text(verbatim: "\(i + 1)").font(Typo.display(i == 0 ? 40 : 30))
                                    .foregroundStyle(i == 0 ? AnyShapeStyle(Ember.hot) : AnyShapeStyle(Ember.ink3))
                            }
                            if i < d.picks.count - 1 { EmberHairline(inset: 80) }
                        }
                    }
                }
            }
        }
        .transition(.opacity)
    }

    private func row<T: View>(_ p: Place, line: [String], @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 16) {
            PlaceThumb(place: p, size: CGSize(width: 140, height: 140), corner: 16).frame(width: 64, height: 64).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).font(Typo.display(21)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(line.filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func choose(_ id: String, _ e: Experience) {
        guard tapped == nil else { return }
        tapped = id
        Haptics.ranked()
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            tapped = nil
            history.append((at, run))
            run.pick(id)
            guard run.over else { return }
            done.append((e, run.picks))
            at += 1
            if let next = kind { run = YearFinal.run(next, store: store) } else { finish() }
        }
    }

    private func back() {
        guard let last = history.popLast() else { return }
        if last.at < at { done.removeLast() }
        at = last.at
        run = last.run
    }

    /// Nothing is saved until the last answer, so closing halfway changes nothing.
    private func finish() {
        for d in done { store.settleTopFive(d.kind, picks: d.picks) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
