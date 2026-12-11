import SwiftUI

/// The master list: every spot you've been (one row each), or every visit you've logged, day by day. Kind pills,
/// a Filter sheet (verdict, city, when, vibes, who with, been back, photos), search, and sorting in the menu.
struct MySpotsView: View {
    enum Mode: String, CaseIterable, Identifiable { case spots = "Spots", visits = "Visits"; var id: String { rawValue } }

    @EnvironmentObject var store: Store
    @State private var mode: Mode
    @State private var kind: Experience?
    @State private var order: Order
    @State private var visitOrder: VisitOrder = .recent
    @State private var filter = SpotFilter()
    @State private var filtering = false
    @State private var query = ""
    @State private var group: GroupBy = .none

    /// Spots broken down by one thing at a time, each section with its count.
    enum GroupBy: String, CaseIterable, Identifiable {
        case none, verdict, kind, city, area, cuisine, month
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: "No groups"
            case .verdict: "Verdict"
            case .kind: "Restaurant, café, bar"
            case .city: "City"
            case .area: "Area"
            case .cuisine: "Cuisine"
            case .month: "Month you last went"
            }
        }
    }

    /// Opened from your spots count: newest first. Opened from Your best: the full ranking, of the kind you picked.
    init(mode: Mode = .spots, order: Order = .recent, kind: Experience? = nil, scope: SpotsScope? = nil) {
        _mode = State(initialValue: mode); _order = State(initialValue: order); _kind = State(initialValue: kind)
        var f = SpotFilter()
        f.city = scope?.city; f.area = scope?.area; f.areaCity = scope?.areaCity
        _filter = State(initialValue: f)
    }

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

    enum VisitOrder: String, CaseIterable, Identifiable {
        case recent, oldest, best
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recent: "Newest first"
            case .oldest: "Oldest first"
            case .best: "Best verdict first"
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

    // MARK: Working out what shows

    /// Visits that pass the pills, the filter sheet and the search.
    private func matching() -> [Visit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var counts: [String: Int] = [:]
        for v in store.visits { counts[Outlet.key(v.place), default: 0] += 1 }
        return store.visits.filter { v in
            guard kind == nil || v.place.experience == kind else { return false }
            guard filter.admits(v, visitsHere: counts[Outlet.key(v.place)] ?? 1) else { return false }
            if q.isEmpty { return true }
            return [v.place.name, v.place.area, v.place.city, v.place.cuisine, v.note].contains { $0.localizedCaseInsensitiveContains(q) }
                || v.vibes.contains { $0.localizedCaseInsensitiveContains(q) }
                || v.with.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    /// One row per spot: its best verdict, every visit counted, and the outlet you went to last.
    private func rows(_ visits: [Visit]) -> [Row] {
        var byKey: [String: Row] = [:]
        for v in visits {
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
        var list = Array(byKey.values)
        switch order {
        case .ranked:
            // One kind reads exactly as its list; All puts the best verdict first, then each list's own order.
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

    struct Day: Identifiable { let id: String; let title: String; let visits: [Visit] }

    /// Visits by day (Today, Yesterday, then the date), or one block when sorted by verdict.
    private func days(_ visits: [Visit]) -> [Day] {
        if visitOrder == .best {
            return [Day(id: "all", title: "", visits: visits.sorted { $0.rating != $1.rating ? $0.rating.rawValue > $1.rating.rawValue : $0.visitDate > $1.visitDate })]
        }
        let cal = Calendar.current
        let newest = visitOrder == .recent
        let grouped = Dictionary(grouping: visits) { cal.startOfDay(for: $0.visitDate) }
        return grouped.keys.sorted { newest ? $0 > $1 : $0 < $1 }.map { d in
            Day(id: d.ISO8601Format(), title: Self.dayTitle(d),
                visits: grouped[d]!.sorted { newest ? $0.visitDate > $1.visitDate : $0.visitDate < $1.visitDate })
        }
    }

    /// "Last 12 Nov", with the year only when it isn't this one.
    static func lastLine(_ d: Date) -> String {
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return "Last " + d.formatted(sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
    }

    static func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        let sameYear = cal.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted(sameYear ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.weekday(.abbreviated).day().month(.wide).year())
    }

    private var kinds: [Experience] { Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e } } }

    // MARK: The screen

    var body: some View {
        let visits = matching()
        let lead = kind?.color ?? Theme.primary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if kinds.count > 1 { pills }
                verdictBar
                if !filter.isEmpty { activeChips }

                if mode == .spots {
                    let list = rows(visits)
                    Text(summary(list.count, one: "spot", many: "spots")).font(Typo.secondary).foregroundStyle(.secondary)
                    if list.isEmpty { empty }
                    else if group == .none { spotList(list, lead: lead) }
                    else {
                        ForEach(sections(list), id: \.title) { s in
                            HStack(alignment: .firstTextBaseline) {
                                Text(s.title).font(Typo.headline)
                                Spacer()
                                Text(s.rows.count == 1 ? "1 spot" : "\(s.rows.count) spots").font(Typo.caption).foregroundStyle(.secondary)
                            }
                            .padding(.top, 6)
                            spotList(s.rows, lead: lead)
                        }
                    }
                } else {
                    Text(summary(visits.count, one: "visit", many: "visits")).font(Typo.secondary).foregroundStyle(.secondary)
                    if visits.isEmpty { empty } else { visitList(visits) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
        }
        .background(Theme.ground)
        .searchable(text: $query, prompt: mode == .spots ? "Search your spots" : "Search your visits")
        .navigationTitle(mode == .spots ? "Your spots" : "Your visits")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { filtering = true } label: {
                    Image(systemName: filter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .foregroundStyle(filter.isEmpty ? Theme.primaryText : Theme.primary)
                }
                .accessibilityLabel(filter.isEmpty ? "Filter" : "Filter, \(filter.count) on")
                Menu {
                    if mode == .spots {
                        Picker("Order", selection: $order) { ForEach(Order.allCases) { Text($0.title).tag($0) } }
                        Picker("Group by", selection: $group) { ForEach(GroupBy.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.menu)
                    } else {
                        Picker("Order", selection: $visitOrder) { ForEach(VisitOrder.allCases) { Text($0.title).tag($0) } }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle").foregroundStyle(Theme.primaryText)
                }
                .accessibilityLabel("Sort")
            }
        }
        .sheet(isPresented: $filtering) {
            SpotFilterSheet(filter: $filter, visits: store.visits.filter { kind == nil || $0.place.experience == kind })
        }
    }

    /// Every verdict, on screen with its count: tap to show only those, tap more to add them.
    private var verdictBar: some View {
        var counts: [Rating: Int] = [:]
        for r in rows(store.visits.filter { kind == nil || $0.place.experience == kind }) { counts[r.rating, default: 0] += 1 }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(Rating.allCases.reversed())) { r in
                    let on = filter.ratings.contains(r)
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { if on { filter.ratings.remove(r) } else { filter.ratings.insert(r) } }
                    } label: {
                        HStack(spacing: 5) {
                            RatingMark(rating: r, size: 13)
                            Text("\(r.word) \(counts[r] ?? 0)").font(Typo.caption.weight(.medium)).monospacedDigit()
                        }
                        .foregroundStyle(on ? Theme.onPrimary : Theme.ink)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(on ? Theme.primary : Ember.solidGlass, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }

    struct Section_: Identifiable { var id: String { title }; let title: String; let rows: [Row] }

    private func sections(_ list: [Row]) -> [Section_] {
        func key(_ r: Row) -> String {
            switch group {
            case .none: ""
            case .verdict: r.rating.word
            case .kind: r.place.experience.name
            case .city: r.place.cityKey
            case .area: (r.place.areaName ?? r.place.area).ifEmpty(r.place.cityKey)
            case .cuisine: r.place.realCuisine ?? r.place.experience.single
            case .month: r.last.formatted(.dateTime.month(.wide).year())
            }
        }
        var order: [String] = [], by: [String: [Row]] = [:]
        for r in list { let k = key(r); if by[k] == nil { order.append(k) }; by[k, default: []].append(r) }
        switch group {
        case .verdict:
            let rank = Dictionary(uniqueKeysWithValues: Rating.allCases.map { ($0.word, $0.rawValue) })
            order.sort { (rank[$0] ?? 0) > (rank[$1] ?? 0) }
        case .month:
            let latest = Dictionary(uniqueKeysWithValues: order.map { k in (k, by[k]!.map(\.last).max()!) })
            order.sort { latest[$0]! > latest[$1]! }
        case .kind:
            let pos = Dictionary(uniqueKeysWithValues: Experience.allCases.enumerated().map { ($1.name, $0) })
            order.sort { (pos[$0] ?? 9) < (pos[$1] ?? 9) }
        default:
            order.sort { by[$0]!.count != by[$1]!.count ? by[$0]!.count > by[$1]!.count : $0 < $1 }
        }
        return order.map { Section_(title: $0, rows: by[$0]!) }
    }

    private var pills: some View {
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

    /// What's on, as chips you can knock off one by one.
    private var activeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(filter.chips) { c in
                    Button { withAnimation(.easeOut(duration: 0.2)) { filter.remove(c.id) } } label: {
                        HStack(spacing: 4) {
                            Text(c.label).font(Typo.caption.weight(.medium))
                            Image(systemName: "xmark").scaledFont(10, .bold, cap: 1.35)
                        }
                        .foregroundStyle(Theme.primaryText)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .glass(Capsule(), shadow: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove filter: \(c.label)")
                }
                Button("Clear all") { withAnimation(.easeOut(duration: 0.2)) { filter = SpotFilter() } }
                    .font(Typo.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).frame(minHeight: 30)
            }
        }
        .scrollClipDisabled()
        .transition(.opacity)
    }

    private var empty: some View {
        Text(store.visits.isEmpty ? "No spots yet. Log your first one from Search." : "Nothing matches that. Loosen a filter or two.")
            .font(Typo.secondary).foregroundStyle(.secondary).padding(.top, 8)
    }

    private func summary(_ n: Int, one: String, many: String) -> String {
        let count = n == 1 ? "1 \(one)" : "\(n) \(many)"
        let sort: String? = mode == .spots ? (order == .ranked ? nil : order.title) : (visitOrder == .recent ? nil : visitOrder.title)
        return [count, sort].compactMap { $0 }.joined(separator: " · ")
    }

    private func spotList(_ rows: [Row], lead: Color) -> some View {
        let numbered = order == .ranked && filter.isEmpty && query.isEmpty
        return LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                ZoomLink(value: Route.place(r.place)) { row(r, number: numbered ? i + 1 : nil, lead: lead) }
                    .buttonStyle(.pressable)
                if i < rows.count - 1 { Divider().padding(.leading, numbered ? 106 : 66) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func visitList(_ visits: [Visit]) -> some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(days(visits)) { day in
                if !day.title.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text(day.title).font(Typo.headline)
                        Spacer()
                        if day.visits.count > 1 { Text("\(day.visits.count) visits").font(Typo.caption).foregroundStyle(.secondary) }
                    }
                    .padding(.top, 8)
                }
                ForEach(day.visits) { v in
                    ZoomLink(value: Route.place(v.place)) { VisitCard(visit: v) }.buttonStyle(.pressable)
                }
            }
        }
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
                    Text([r.rating.word, r.visits > 1 ? "\(r.visits) visits" : nil, Self.lastLine(r.last)].compactMap { $0 }.joined(separator: " · "))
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

// MARK: - Filters

struct SpotFilter: Equatable {
    enum When: String, CaseIterable, Identifiable {
        case all, week, month, year
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All time"
            case .week: "This week"
            case .month: "This month"
            case .year: "This year"
            }
        }
    }

    var ratings: Set<Rating> = []
    var city: String? = nil
    /// One area (as Passport names it), in one city.
    var area: String? = nil
    var areaCity: String? = nil
    var when: When = .all
    var vibes: Set<String> = []
    var with: Set<String> = []
    var beenBack = false
    var hasPhotos = false
    var cuisines: Set<String> = []
    var areas: Set<String> = []
    var prices: Set<String> = []
    var withNotes = false

    var isEmpty: Bool { self == SpotFilter() }
    var count: Int { chips.count }

    func admits(_ v: Visit, visitsHere: Int) -> Bool {
        if !ratings.isEmpty, !ratings.contains(v.rating) { return false }
        if let city, v.place.cityKey != city { return false }
        if let area, (v.place.areaName ?? v.place.area) != area || (areaCity.map { !$0.isEmpty && v.place.areaCityLine != $0 } ?? false) { return false }
        if when != .all {
            let unit: Calendar.Component = when == .week ? .weekOfYear : when == .month ? .month : .year
            if !Calendar.current.isDate(v.visitDate, equalTo: .now, toGranularity: unit) { return false }
        }
        if !vibes.isEmpty, vibes.isDisjoint(with: v.vibes) { return false }
        if !with.isEmpty, with.isDisjoint(with: v.with) { return false }
        if beenBack, visitsHere < 2 { return false }
        if hasPhotos, v.photos == 0 { return false }
        if !cuisines.isEmpty, !cuisines.contains(v.place.realCuisine ?? v.place.experience.single) { return false }
        if !areas.isEmpty, !areas.contains(v.place.areaName ?? v.place.area) { return false }
        if !prices.isEmpty, !prices.contains(v.place.price) { return false }
        if withNotes, v.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return true
    }

    enum Chip: Hashable { case rating(Rating), city, area, when, vibe(String), with(String), beenBack, photos, cuisine(String), areaPick(String), price(String), notes }
    struct Shown: Identifiable { let id: Chip; let label: String }

    var chips: [Shown] {
        var out: [Shown] = Rating.allCases.reversed().filter { ratings.contains($0) }.map { Shown(id: .rating($0), label: $0.word) }
        if let city { out.append(Shown(id: .city, label: city)) }
        if let area { out.append(Shown(id: .area, label: area)) }
        if when != .all { out.append(Shown(id: .when, label: when.title)) }
        out += vibes.sorted().map { Shown(id: .vibe($0), label: $0) }
        out += with.sorted().map { Shown(id: .with($0), label: "With \($0)") }
        if beenBack { out.append(Shown(id: .beenBack, label: "Been back")) }
        if hasPhotos { out.append(Shown(id: .photos, label: "Has photos")) }
        out += cuisines.sorted().map { Shown(id: .cuisine($0), label: $0) }
        out += areas.sorted().map { Shown(id: .areaPick($0), label: $0) }
        out += prices.sorted { $0.count < $1.count }.map { Shown(id: .price($0), label: $0) }
        if withNotes { out.append(Shown(id: .notes, label: "Has a note")) }
        return out
    }

    mutating func remove(_ c: Chip) {
        switch c {
        case .rating(let r): ratings.remove(r)
        case .city: city = nil
        case .area: area = nil; areaCity = nil
        case .when: when = .all
        case .vibe(let v): vibes.remove(v)
        case .with(let w): with.remove(w)
        case .beenBack: beenBack = false
        case .photos: hasPhotos = false
        case .cuisine(let c): cuisines.remove(c)
        case .areaPick(let a): areas.remove(a)
        case .price(let p): prices.remove(p)
        case .notes: withNotes = false
        }
    }
}

struct SpotFilterSheet: View {
    @Binding var filter: SpotFilter
    let visits: [Visit]
    @Environment(\.dismiss) private var dismiss

    /// Most-used first, so the long tail doesn't crowd out what you actually use.
    private static func top(_ values: [String], _ n: Int) -> [String] {
        let counts = Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
        return Array(counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }.prefix(n))
    }

    var body: some View {
        let cities = Self.top(visits.map(\.place.cityKey).filter { !$0.isEmpty }, 30)
        let vibes = Self.top(visits.flatMap(\.vibes), 24)
        let people = Self.top(visits.flatMap(\.with), 24)
        let cuisines = Self.top(visits.map { $0.place.realCuisine ?? $0.place.experience.single }, 30)
        let areas = Self.top(visits.filter { filter.city == nil || $0.place.cityKey == filter.city }.map { $0.place.areaName ?? $0.place.area }.filter { !$0.isEmpty }, 30)
        let prices = Array(Set(visits.map(\.place.price).filter { !$0.isEmpty })).sorted { $0.count < $1.count }
        let verdicts = Array(Rating.allCases.reversed())
        NavigationStack {
            Form {
                Section("Verdict") {
                    chips(verdicts.map(\.word), on: { filter.ratings.contains(verdicts[$0]) }) { i in
                        let r = verdicts[i]
                        if filter.ratings.contains(r) { filter.ratings.remove(r) } else { filter.ratings.insert(r) }
                    }
                }
                Section("When") {
                    Picker("When", selection: $filter.when) { ForEach(SpotFilter.When.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                }
                if cities.count > 1 {
                    Section("City") {
                        Picker("City", selection: $filter.city) {
                            Text("Everywhere").tag(String?.none)
                            ForEach(cities, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }
                }
                if areas.count > 1 {
                    Section("Area") {
                        chips(areas, on: { filter.areas.contains(areas[$0]) }) { i in
                            if filter.areas.contains(areas[i]) { filter.areas.remove(areas[i]) } else { filter.areas.insert(areas[i]) }
                        }
                    }
                }
                if cuisines.count > 1 {
                    Section("Cuisine") {
                        chips(cuisines, on: { filter.cuisines.contains(cuisines[$0]) }) { i in
                            if filter.cuisines.contains(cuisines[i]) { filter.cuisines.remove(cuisines[i]) } else { filter.cuisines.insert(cuisines[i]) }
                        }
                    }
                }
                if prices.count > 1 {
                    Section("Price") {
                        chips(prices, on: { filter.prices.contains(prices[$0]) }) { i in
                            if filter.prices.contains(prices[i]) { filter.prices.remove(prices[i]) } else { filter.prices.insert(prices[i]) }
                        }
                    }
                }
                if !vibes.isEmpty {
                    Section("Vibes") {
                        chips(vibes, on: { filter.vibes.contains(vibes[$0]) }) { i in
                            if filter.vibes.contains(vibes[i]) { filter.vibes.remove(vibes[i]) } else { filter.vibes.insert(vibes[i]) }
                        }
                    }
                }
                if !people.isEmpty {
                    Section("Who you went with") {
                        chips(people, on: { filter.with.contains(people[$0]) }) { i in
                            if filter.with.contains(people[i]) { filter.with.remove(people[i]) } else { filter.with.insert(people[i]) }
                        }
                    }
                }
                Section {
                    Toggle("Been back (2+ visits)", isOn: $filter.beenBack).tint(Theme.primary)
                    Toggle("Has photos", isOn: $filter.hasPhotos).tint(Theme.primary)
                    Toggle("Has a note", isOn: $filter.withNotes).tint(Theme.primary)
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear all") { filter = SpotFilter() }.disabled(filter.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { CloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }

    private func chips(_ labels: [String], on: @escaping (Int) -> Bool, toggle: @escaping (Int) -> Void) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(labels.indices, id: \.self) { i in
                Button { toggle(i) } label: { TagChip(text: labels[i], color: Theme.primary, selected: on(i)) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on(i) ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Where Passport sends you into your spots: a kind, a city or an area.
struct SpotsScope: Hashable {
    var kind: Experience? = nil
    var city: String? = nil
    var area: String? = nil
    var areaCity: String? = nil
}
