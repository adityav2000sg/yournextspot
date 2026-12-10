import SwiftUI

/// Every spot you've been, one row each. A brand's outlets count once (as the one you went to last), so the number
/// here matches Home and Passport. Filter by kind with the pills, sort and pick a city from the menu, or search.
struct MySpotsView: View {
    @EnvironmentObject var store: Store
    @State private var kind: Experience? = nil
    @State private var order: Order = .ranked
    @State private var city: String? = nil
    @State private var query = ""

    enum Order: String, CaseIterable, Identifiable {
        case ranked, recent, most, name
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ranked: "Your ranking"
            case .recent: "Most recent"
            case .most: "Most visited"
            case .name: "A to Z"
            }
        }
    }

    struct Row: Identifiable {
        let id: String          // the brand (Outlet.key)
        var place: Place
        var rating: Rating      // the best verdict you've given it
        var visits: Int
        var last: Date
    }

    /// One row per spot, with its best verdict, every visit counted, and the outlet you went to last.
    private var all: [Row] {
        var byKey: [String: Row] = [:]
        for v in store.visits {
            let k = Outlet.key(v.place)
            if var r = byKey[k] {
                r.visits += 1
                if v.rating.rawValue > r.rating.rawValue { r.rating = v.rating }
                if v.visitDate > r.last { r.last = v.visitDate; r.place = v.place }
                byKey[k] = r
            } else {
                byKey[k] = Row(id: k, place: v.place, rating: v.rating, visits: 1, last: v.visitDate)
            }
        }
        return Array(byKey.values)
    }

    private var cities: [String] {
        let counts = Dictionary(grouping: all, by: \.place.cityKey).mapValues(\.count)
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
    }

    private var kinds: [Experience] { Experience.allCases.filter { e in all.contains { $0.place.experience == e } } }

    private func shown(_ rows: [Row]) -> [Row] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var list = rows.filter { r in
            (kind == nil || r.place.experience == kind) && (city == nil || r.place.cityKey == city)
                && (q.isEmpty || [r.place.name, r.place.area, r.place.city, r.place.cuisine].contains { $0.localizedCaseInsensitiveContains(q) })
        }
        switch order {
        case .ranked:
            // Your own rankings: one kind reads exactly as its list; All puts the best verdict first, then each
            // list's own order (the same as Your best's Overall on Home).
            var pos: [String: Int] = [:]
            for e in Experience.allCases { for (i, p) in store.ranked(e).enumerated() { pos[Outlet.key(p)] = i } }
            list.sort { a, b in
                if kind == nil, a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
                let pa = pos[a.id] ?? .max, pb = pos[b.id] ?? .max
                return pa != pb ? pa < pb : a.place.name < b.place.name
            }
        case .recent: list.sort { $0.last > $1.last }
        case .most: list.sort { $0.visits != $1.visits ? $0.visits > $1.visits : $0.last > $1.last }
        case .name: list.sort { $0.place.name.localizedCaseInsensitiveCompare($1.place.name) == .orderedAscending }
        }
        return list
    }

    var body: some View {
        let rows = shown(all)
        let lead = kind?.color ?? Theme.primary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if kinds.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { kind = nil } label: { TagChip(text: "All", color: Theme.primary, selected: kind == nil) }
                                .buttonStyle(.pressable)
                                .accessibilityAddTraits(kind == nil ? .isSelected : [])
                            ForEach(kinds) { e in
                                Button { kind = kind == e ? nil : e } label: { TagChip(text: e.name, color: e.color, selected: kind == e) }
                                    .buttonStyle(.pressable)
                                    .accessibilityAddTraits(kind == e ? .isSelected : [])
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
                Text(summary(rows.count)).font(Typo.secondary).foregroundStyle(.secondary)
                if rows.isEmpty {
                    Text(store.visits.isEmpty ? "No spots yet. Log your first one from Search." : "Nothing matches that.")
                        .font(Typo.secondary).foregroundStyle(.secondary).padding(.top, 8)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                            ZoomLink(value: Route.place(r.place)) { row(r, number: order == .ranked ? i + 1 : nil, lead: lead) }
                                .buttonStyle(.pressable)
                            if i < rows.count - 1 { Divider().padding(.leading, order == .ranked ? 106 : 66) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
        }
        .background(Theme.ground)
        .searchable(text: $query, prompt: "Search your spots")
        .navigationTitle("Your spots")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Order", selection: $order) {
                        ForEach(Order.allCases) { Text($0.title).tag($0) }
                    }
                    if cities.count > 1 {
                        Picker("City", selection: $city) {
                            Text("Everywhere").tag(String?.none)
                            ForEach(cities, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .foregroundStyle(city == nil && order == .ranked ? Theme.primaryText : Theme.primary)
                }
                .accessibilityLabel("Sort and filter")
            }
        }
    }

    private func summary(_ n: Int) -> String {
        let spots = n == 1 ? "1 spot" : "\(n) spots"
        return [spots, city, order == .ranked ? nil : order.title].compactMap { $0 }.joined(separator: " · ")
    }

    private func row(_ r: Row, number: Int?, lead: Color) -> some View {
        HStack(spacing: 14) {
            if let number {
                Text("\(number)").font(Typo.display(22)).foregroundStyle(number == 1 ? lead : Theme.ink.opacity(0.35))
                    .frame(width: 30)
            }
            PlaceThumb(place: r.place, size: CGSize(width: 104, height: 104), corner: 12).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                Text([r.place.realCuisine ?? r.place.experience.single, r.place.area.ifEmpty(r.place.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 5) {
                    RatingMark(rating: r.rating, size: 14)
                    Text(r.visits > 1 ? "\(r.rating.word) · \(r.visits) visits" : r.rating.word)
                        .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
