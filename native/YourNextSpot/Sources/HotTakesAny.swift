#if !APPCLIP
import SwiftUI

// MARK: - Hot Takes for any year and any city
//
// December's year stays on Passport for everyone (HotTakesBand). This is the rest of the shelf: earlier years, this one before
// December, and every city with enough in it. Part of Pro, except what December makes free (FreeRules.hotTakesFree).

struct HotTakesRow: View {
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        ZoomLink(value: Route.hotTakes) {
            PlainRowLabel(title: String(localized: "More Hot Takes"), subtitle: String(localized: "Any year, and every city you know well"), pro: !FreeRules.open)
        }
        .buttonStyle(.row)
        .accessibilityIdentifier("moreHotTakes")
    }
}

struct HotTakesShelf: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var pro = Pro.shared
    @State private var showing: Pick?
    @State private var asked: Pick?
    @State private var ask: ProAsk?
    /// Fewer visits than this and there's nothing to say.
    static let least = 5

    struct Pick: Identifiable, Hashable {
        let year: Int, city: String?, visits: Int
        var id: String { city ?? String(year) }
        var name: String { city.map { locCity($0) } ?? String(year) }
    }
    static func years(_ store: Store) -> [Pick] {
        Dictionary(grouping: store.openVisits, by: \.year).filter { $0.value.count >= least }.map { Pick(year: $0.key, city: nil, visits: $0.value.count) }.sorted { $0.year > $1.year }
    }
    static func cities(_ store: Store) -> [Pick] {
        Dictionary(grouping: store.openVisits.filter { $0.place.cityKey != Facts.nowhere }, by: \.place.cityKey).filter { $0.value.count >= least }
            .map { Pick(year: Facts.thisYear, city: $0.key, visits: $0.value.count) }.sorted { ($0.visits, $1.name) > ($1.visits, $0.name) }
    }
    static func available(_ store: Store) -> Bool { !years(store).isEmpty || !cities(store).isEmpty }

    var body: some View {
        let years = Self.years(store), cities = Self.cities(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if !years.isEmpty { shelf(String(localized: "By year"), years) }
                if !cities.isEmpty { shelf(String(localized: "By city"), cities) }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(WrappedData.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .proAsk($ask, then: { showing = asked })
        .fullScreenCover(item: $showing) { p in WrappedView(d: WrappedData.make(store: store, year: p.year, city: p.city)) }
    }

    private func shelf(_ title: String, _ picks: [Pick]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            EmberTitle(title: title)
            VStack(spacing: 0) {
                ForEach(picks) { p in
                    let free = FreeRules.hotTakesFree(year: p.city == nil ? p.year : nil)
                    Button {
                        if free { showing = p } else { asked = p; ask = .hotTakes(p.name) }
                    } label: {
                        PlainRowLabel(title: p.name, subtitle: String(localized: "\(p.visits) visits"), pro: !free)
                    }
                    .buttonStyle(.row)
                    if p != picks.last { Hairline() }
                }
            }
        }
    }
}
#endif
