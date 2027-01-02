#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - Hot Takes for any year and any city
//
// December's year is on Your years for everyone. This is the rest of the shelf: earlier years, this one before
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
        Dictionary(grouping: store.openVisits.filter { !$0.isUndated }, by: \.year).filter { $0.value.count >= least }.map { Pick(year: $0.key, city: nil, visits: $0.value.count) }.sorted { $0.year > $1.year }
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
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(WrappedData.name).typo(.hero).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text("A recap of a year or a city").font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    if let first = years.first {
                        VStack(spacing: 12) {
                            button(first) { YearTile(year: first.name, line: visits(first), pro: !free(first)) }
                            Pairs(items: Array(years.dropFirst())) { p in button(p) { YearTile(year: p.name, line: visits(p), pro: !free(p), small: true) } }
                        }
                    }
                }
                if let first = cities.first {
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Cities"))
                        button(first) { MapTile(id: first.id, at: points(first), title: first.name, line: visits(first), pro: !free(first), city: true) { PlayDisc() } }
                        Pairs(items: Array(cities.dropFirst())) { p in
                            // One left over has the whole width: it's laid out like the first.
                            let whole = cities.count % 2 == 0 && p.id == cities.last?.id
                            button(p) { MapTile(id: p.id, at: points(p), title: p.name, line: visits(p), step: .section, map: 112, pro: !free(p), city: true, narrow: !whole) { PlayDisc(side: whole ? 44 : 36, onMap: !whole) } }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline).groundBar()
        .toolbar(.hidden, for: .tabBar)
        .proAsk($ask, then: { showing = asked })
        .fullScreenCover(item: $showing) { p in WrappedView(d: WrappedData.make(store: store, year: p.year, city: p.city)) }
    }

    private func free(_ p: Pick) -> Bool { FreeRules.hotTakesFree(year: p.city == nil ? p.year : nil) }
    private func visits(_ p: Pick) -> String { String(localized: "\(p.visits) visits") }
    private func points(_ p: Pick) -> [CLLocationCoordinate2D] { store.openVisits.filter { $0.place.cityKey == p.city }.points }
    private func button(_ p: Pick, @ViewBuilder _ tile: () -> some View) -> some View {
        Button { if free(p) { showing = p } else { asked = p; ask = .hotTakes(p.name) } } label: { tile() }.buttonStyle(.pressable)
    }
}

/// A year to play, on Chili's red.
private struct YearTile: View {
    let year: String, line: String
    var pro = false, small = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: year).typo(small ? .title : .poster)
                Text(line).font(.system(.body, weight: .semibold))
                if pro { ProPill() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PlayDisc(side: small ? 36 : 60)
        }
        .foregroundStyle(Ember.paper).padding(small ? 16 : 20)
        .frame(maxWidth: .infinity, minHeight: small ? 128 : 208, maxHeight: .infinity, alignment: .bottom)
        .background { KindLight(kind: .restaurant) }
        .clipShape(Corner.shape(small ? Corner.card : Corner.hero))
        .accessibilityElement(children: .combine)
    }
}
#endif
