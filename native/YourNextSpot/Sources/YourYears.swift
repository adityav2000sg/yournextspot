#if !APPCLIP
import SwiftUI

// MARK: - Your years
//
// Everything that looks back, in one place: the newest year you've logged in, what Chili made of it, then the years before.
// Passport had six ways into the past, one under the other.

/// Passport's one way in.
struct YourYearsRow: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if let y = YourYearsView.years(store.visits).first {
            ZoomLink(value: Route.yourYears) {
                LinkRow(title: String(localized: "Your years"), line: line(y)) {
                    if let p = YourYearsView.best(y, store) {
                        PlaceThumb(place: p, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.row)
            .accessibilityIdentifier("yourYears")
        }
    }
    private func line(_ y: Int) -> String {
        if WrappedData.season, YourYearsView.recapReady(store) { return String(localized: "Your \(String(WrappedData.wrappedYear)) Hot Takes are ready") }
        return "\(y): \(YourYearsView.counts(store.visits.filter { $0.year == y }))"
    }
}

struct YourYearsView: View {
    @EnvironmentObject var store: Store
    @State private var showWrapped = false
    @State private var finalOpen = false

    static func years(_ vs: [Visit]) -> [Int] { Set(vs.map(\.year)).sorted(by: >) }
    /// The one you put first that year.
    @MainActor static func best(_ year: Int, _ store: Store) -> Place? { store.rankedOverall(in: store.visits.filter { $0.year == year }).first?.place }
    @MainActor static func recapReady(_ store: Store) -> Bool {
        // Just me visits are never in Hot Takes, so they can't open it either.
        store.openVisits.filter { $0.isIn(year: WrappedData.wrappedYear) }.count >= 5
    }
    static func counts(_ vs: [Visit]) -> String {
        [String(localized: "\(vs.count) visits"), String(localized: "\(Facts.spots(vs).count) spots"), String(localized: "\(Facts.cities(vs).count) cities")].joined(separator: ", ")
    }
    /// Another year to hold this one against, or enough of this one to be worth reading.
    private var yearsToCompare: Bool { store.visits.count >= 10 || store.visits.contains { $0.year < Facts.thisYear } }

    private struct Year: Identifiable { let id: Int }

    var body: some View {
        let years = Self.years(store.visits)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Your years").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                if let y = years.first { cover(y) }
                VStack(spacing: 0) {
                    if WrappedData.season, Self.recapReady(store) {
                        Button { showWrapped = true } label: { PlainRowLabel(title: WrappedData.title(WrappedData.wrappedYear), subtitle: String(localized: "A look back at everywhere you went this year.")) }
                            .buttonStyle(.row).accessibilityIdentifier("years.hotTakes")
                        Hairline()
                    } else if WrappedData.teaser, store.visits.count >= 3 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(WrappedData.title(Facts.thisYear)).font(Typo.headline).foregroundStyle(Ember.ink)
                            Text("Ready on 1 December, in \(WrappedData.daysToGo) days. Every spot you log until then counts.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                        Hairline()
                    }
                    if finalOpen { YearFinalRow() }
                    // The newest year with enough in it: in January that's still last year's.
                    if let y = years.first(where: { y in store.visits.count { $0.year == y } >= 5 && YearVideo.available(store: store, year: y) }) { YearVideoRow(year: y); Hairline() }
                    if yearsToCompare { YearHabitsRow(both: store.visits.contains { $0.year < Facts.thisYear }); Hairline() }
                    if HotTakesShelf.available(store) { HotTakesRow(); Hairline() }
                    YourPastRow()
                }
                if years.count > 1 {
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Earlier years"))
                        Pairs(items: years.dropFirst().map(Year.init)) { y in tile(y.id, height: 128, step: .title) }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).groundBar()
        .toolbar(.hidden, for: .tabBar)
        .task(id: store.visits.count) { finalOpen = !YearFinal.kinds(store: store).isEmpty }
        .fullScreenCover(isPresented: $showWrapped) { WrappedView(d: WrappedData.make(store: store, year: WrappedData.wrappedYear)) }
    }

    private func cover(_ y: Int) -> some View { tile(y, height: 240, step: .poster) }

    /// A year, over the place you put first in it. Tapped: every visit of that year.
    private func tile(_ y: Int, height: CGFloat, step: TypoStep) -> some View {
        let vs = store.visits.filter { $0.year == y }
        return ZoomLink(value: Route.visitsIn(y)) {
            ZStack(alignment: .bottomLeading) {
                Color.clear.overlay {
                    if let p = Self.best(y, store) { PlaceThumb(place: p, size: CGSize(width: 780, height: 520), corner: 0, hero: true, words: 0.4) } else { KindLight(kind: .restaurant) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: String(y)).typo(step)
                    Text(height > 200 ? Self.counts(vs) : String(localized: "\(vs.count) visits")).font(Typo.secondary.weight(.semibold))
                }
                .foregroundStyle(Ember.paper).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .padding(16)
            }
            .frame(maxWidth: .infinity).frame(minHeight: height)
            .clipShape(Corner.shape(Corner.card)).contentShape(Corner.shape(Corner.card))
            .sameInBothModes()
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("years.\(y)")
    }
}
#endif
