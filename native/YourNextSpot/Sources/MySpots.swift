import SwiftUI

/// The master list: every spot you've been (one row each), or every visit you've logged, day by day. Kind pills,
/// search, and one Filter sheet for everything else (sort, group, country, verdict, when, vibes, who with, and more).
struct MySpotsView: View {
    enum Mode: String, CaseIterable, Identifiable { case spots = "Spots", visits = "Visits"; var id: String { rawValue } }

    @EnvironmentObject var store: Store
    @State private var mode: Mode
    @State private var kind: Experience?
    @State private var order: Order
    @State private var visitOrder: VisitOrder = .recent
    @State private var filter = SpotFilter()
    /// What it was opened with, from Passport: a city or a cuisine. It doesn't use up the free one.
    private let openedWith: Set<SpotFilter.Kind>
    @State private var filtering = false
    @State private var query = ""
    /// Logging a first one, from an empty page.
    @State private var adding = false
    /// Friends picked from the bubbles: two can share a name.
    @State private var named: [Friend] = []
    @State private var group: GroupBy = .none
    @FocusState private var searching: Bool
    /// Bumped by every chip tap, for its haptic.
    @State private var taps = 0
    /// The ranking cut to one occasion ("Date night"): only spots you tagged with it, still in your order.
    @State private var occasion: String?
    /// The ranking's country: nil until you pick (it opens on the one you're in), "" for everywhere.
    @State private var countryPick: String?
    /// Swiped: the spot going onto a list, or the card being shared.
    @State private var saving: Place?
    @State private var sharing: ShareCardContent?
    /// Select mode: tick spots (or visits), then put them on a list or delete them. `-selectSpots` starts in it.
    @State private var selecting = Launch.has("-selectSpots")
    @State private var ticked: Set<String> = []
    @State private var moving = false

    /// Spots broken down by one thing at a time, each section with its count.
    enum GroupBy: String, CaseIterable, Identifiable {
        case none, verdict, kind, city, area, cuisine, month
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: String(localized: "No groups")
            case .verdict: String(localized: "Verdict")
            case .kind: String(localized: "Restaurant, café, bar")
            case .city: String(localized: "City")
            case .area: String(localized: "Area")
            case .cuisine: String(localized: "Cuisine")
            case .month: String(localized: "Month you last went")
            }
        }
    }

    /// Opened from your spots count: newest first. Opened from Your best: the full ranking, of the kind you picked.
    init(mode: Mode = .spots, order: Order = .recent, kind: Experience? = nil, scope: SpotsScope? = nil, cuisine: String? = nil) {
        _mode = State(initialValue: mode); _order = State(initialValue: order); _kind = State(initialValue: kind)
        var f = SpotFilter()
        f.city = scope?.city; f.area = scope?.area; f.areaCity = scope?.areaCity; f.with = scope?.with ?? []; f.onlyYear = scope?.year; f.onlyMonth = scope?.month; f.onlyDays = scope?.days ?? []; f.onlyTime = scope?.time; f.ratings = scope?.ratings ?? []; f.vibes = scope?.vibes ?? []
        _group = State(initialValue: scope?.byArea == true ? .area : .none)
        if let cuisine { f.cuisines = [cuisine] }
        _filter = State(initialValue: f)
        openedWith = f.kinds
    }

    enum Order: String, CaseIterable, Identifiable {
        case ranked, recent, most, name
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ranked: String(localized: "Your ranking")
            case .recent: String(localized: "Most recent")
            case .most: String(localized: "Most visited")
            case .name: String(localized: "A to Z")
            }
        }
    }

    enum VisitOrder: String, CaseIterable, Identifiable {
        case recent, oldest, best
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recent: String(localized: "Newest first")
            case .oldest: String(localized: "Oldest first")
            case .best: String(localized: "Best verdict first")
            }
        }
    }

    struct Row: Identifiable {
        let id: String          // the brand (Outlet.key)
        var place: Place
        var rating: Rating      // the last verdict you gave it
        var visits: Int
        var last: Date
        /// Its last visit has no day of its own.
        var undated = false
    }

    // MARK: Working out what shows

    /// A list of spots goes by what you think of each one now; a list of visits, by what each visit said.
    private func verdict(of v: Visit) -> Rating { mode == .spots ? store.verdict(v.place) ?? v.rating : v.rating }

    /// Visits that pass the pills, the filter sheet and the search.
    private func matching() -> [Visit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var counts: [String: Int] = [:]
        for v in store.visits { counts[Outlet.key(v.place), default: 0] += 1 }
        let pool = store.visits.filter { v in
            (kind == nil || v.place.experience == kind) && filter.admits(v, verdict: verdict(of: v), visitsHere: counts[Outlet.key(v.place)] ?? 1)
        }
        // "that ramen in Tokyo", "the bar with Sam", "cocktails last month"
        let found = HistorySearch.matching(q, pool, names: Dictionary(store.friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }))
        // Picked by hand, and another friend has the same name: only the one they meant.
        let meant = named.filter { f in
            FriendTyping.fold(q).contains(FriendTyping.fold(f.name)) && store.friends.contains { $0.id != f.id && FriendTyping.fold($0.name) == FriendTyping.fold(f.name) }
        }
        return meant.isEmpty ? found : found.filter { v in meant.allSatisfy { v.withIds.contains($0.id) } }
    }

    /// One row per spot: its verdict, every visit counted, and the outlet you went to last.
    private func rows(_ visits: [Visit]) -> [Row] {
        var byKey: [String: Row] = [:]
        for v in visits.sorted(by: Facts.newer) {
            let k = Outlet.key(v.place)
            if var r = byKey[k] {
                r.visits += 1
                byKey[k] = r
            } else {
                byKey[k] = Row(id: k, place: v.place, rating: store.verdict(v.place) ?? v.rating, visits: 1, last: v.visitDate, undated: v.isUndated)
            }
        }
        var list = Array(byKey.values)
        // A dictionary has no order of its own: level rows go by name, or they swapped places while you looked.
        func named(_ a: Row, _ b: Row) -> Bool {
            let c = a.place.name.localizedCaseInsensitiveCompare(b.place.name)
            return c == .orderedSame ? a.id < b.id : c == .orderedAscending
        }
        switch order {
        case .ranked:
            // One kind reads exactly as its list; All goes by verdict first, then each list's own order.
            var pos: [String: Int] = [:]
            if let kind { for (i, p) in store.ranked(kind).enumerated() { pos[Outlet.key(p)] = i } }
            else { for (i, r) in store.rankedOverall.enumerated() { pos[r.key] = i } }
            list.sort { a, b in
                if kind == nil, a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
                let pa = pos[a.id] ?? .max, pb = pos[b.id] ?? .max
                return pa != pb ? pa < pb : named(a, b)
            }
        case .recent: list.sort { $0.last != $1.last ? $0.last > $1.last : named($0, $1) }
        case .most: list.sort { $0.visits != $1.visits ? $0.visits > $1.visits : $0.last != $1.last ? $0.last > $1.last : named($0, $1) }
        case .name: list.sort(by: named)
        }
        return list
    }

    struct Day: Identifiable { let id: String; let title: String; let visits: [Visit] }

    /// Visits by day (Today, Yesterday, then the date), or one block when sorted by verdict.
    private func days(_ visits: [Visit]) -> [Day] {
        if visitOrder == .best {
            return [Day(id: "all", title: "", visits: visits.sorted { $0.rating != $1.rating ? $0.rating.rawValue > $1.rating.rawValue : Facts.newer($0, $1) })]
        }
        let cal = Calendar.current
        let newest = visitOrder == .recent
        let grouped = Dictionary(grouping: visits.filter { !$0.isUndated }) { cal.startOfDay(for: $0.visitDate) }
        // No day to put them under: together, at the old end.
        let before = visits.filter(\.isUndated), undated = before.isEmpty ? [] : [Day(id: "before", title: String(localized: "Before Chili"), visits: before.sorted(by: Facts.newer))]
        return (newest ? [] : undated) + grouped.keys.sorted { newest ? $0 > $1 : $0 < $1 }.map { d in
            Day(id: d.ISO8601Format(), title: Self.dayTitle(d),
                visits: grouped[d]!.sorted { newest ? Facts.newer($0, $1) : Facts.newer($1, $0) })
        } + (newest ? undated : [])
    }

    /// "Last 12 Nov", with the year only when it isn't this one.
    static func lastLine(_ d: Date) -> String {
        return String(localized: "Last \(shortDay(d))")
    }
    /// "12 Nov", with the year only when it isn't this one.
    static func shortDay(_ d: Date) -> String {
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted(sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
    }

    /// A city as it's shown: its name in your language ("Singapur"), or "Elsewhere".
    static func cityShown(_ key: String) -> String { locCity(key) }

    static func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return String(localized: "Today") }
        if cal.isDateInYesterday(d) { return String(localized: "Yesterday") }
        let sameYear = cal.isDate(d, equalTo: .now, toGranularity: .year)
        return d.formatted(sameYear ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.weekday(.abbreviated).day().month(.wide).year())
    }

    private var kinds: [Experience] { Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e } } }

    struct Occasion: Identifiable { var id: String { word }; let word: String; let spots: Set<String> }

    /// Occasions you've tagged on spots of the kind showing, each with those spots (by brand). The standard words
    /// first, in the log screen's order, then your own; an occasion with no spots here isn't offered.
    private var occasionsHere: [Occasion] {
        var spots: [String: Set<String>] = [:]
        for v in store.visits where kind == nil || v.place.experience == kind {
            for w in v.vibes where VibeWords.isOccasion(w) { spots[w, default: []].insert(Outlet.key(v.place)) }
        }
        let own = spots.keys.filter { !VibeWords.occasionWords.contains($0) }.sorted()
        return (VibeWords.occasionWords + own).compactMap { w in spots[w].map { Occasion(word: w, spots: $0) } }
    }

    /// The occasion cutting the ranking, if it still has spots of this kind. Only the ranking is cut.
    private var picked: Occasion? {
        guard mode == .spots, order == .ranked, let occasion else { return nil }
        return occasionsHere.first { $0.word == occasion }
    }

    /// The country the ranking shows. A ranking is per country, so with spots in several it opens on where you are.
    /// Nil: everywhere (one country only, or a city or area is already picked).
    private var country: String? {
        guard mode == .spots, order == .ranked, filter.city == nil, filter.area == nil else { return nil }
        let all = store.rankedCountries(kind)
        guard all.count > 1, countryPick != "" else { return nil }
        if let countryPick, all.contains(countryPick) { return countryPick }
        let here = store.visits.first { $0.place.cityKey == store.city.id }.map { store.countryKey($0.place) }
        return here.flatMap { all.contains($0) ? $0 : nil } ?? all[0]
    }

    /// "Best for date night", "Best with friends", "Best solo".
    static func bestFor(_ word: String) -> String {
        // The words everyone has are whole phrases, so each can be translated as one.
        switch word {
        case "Date night": return String(localized: "Best for date night")
        case "With friends": return String(localized: "Best with friends")
        case "With family": return String(localized: "Best with family")
        case "Work": return String(localized: "Best for work")
        case "Work meal": return String(localized: "Best for work meal")
        default: break
        }
        let first = String(word.split(separator: " ").first ?? "")
        let shouted = first.count > 1 && first == first.uppercased()
        let w = shouted ? word : word.prefix(1).lowercased() + word.dropFirst()
        if w.hasPrefix("with ") { return String(localized: "Best \(w)") }
        if w == "solo" { return String(localized: "Best solo") }
        if w == "celebration" { return String(localized: "Best for a celebration") }
        return String(localized: "Best for \(w)")
    }

    /// "Best restaurants", on the ranking of one kind.
    private var heading: String {
        mode == .spots ? picked.map { Self.bestFor($0.word) } ?? bestTitle ?? String(localized: "Your spots") : String(localized: "Your visits")
    }
    private var bestTitle: String? {
        guard order == .ranked, let kind else { return nil }
        return switch kind {
        case .restaurant: String(localized: "Best restaurants")
        case .coffee: String(localized: "Best cafés")
        case .bar: String(localized: "Best bars")
        }
    }

    // MARK: The screen

    var body: some View {
        let visits = matching()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Nothing yet: nothing to search, sort or count.
                if !store.visits.isEmpty { searchField }
                if searching {
                    // Edge to edge, so names slide off the side of the screen and not off the margin.
                    FriendBubbles(text: $query, beenOutWith: true) { f in
                        named.removeAll { FriendTyping.fold($0.name) == FriendTyping.fold(f.name) }; named.append(f)
                    }.padding(.horizontal, -Theme.margin)
                }
                if kinds.count > 1 { pills }
                if !filter.isEmpty || picked != nil { activeChips }

                if mode == .spots {
                    let cut = picked
                    let country = self.country
                    let list = rows(visits).filter { r in (cut?.spots.contains(r.id) ?? true) && (country == nil || store.countryKey(r.place) == country) }
                    if !store.visits.isEmpty { header(summary(list.count)) }
                    if let cut {
                        Text(Self.bestFor(cut.word))
                            .typo(.title).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .transition(.opacity)
                            .id(cut.word)
                    }
                    if list.isEmpty { empty }
                    else if group == .none { spotList(list) }
                    else {
                        ForEach(sections(list), id: \.title) { s in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(s.title).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Text("\(s.rows.count) spots").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                                .padding(.top, 8)
                                spotList(s.rows)
                            }
                        }
                    }
                } else {
                    if !store.visits.isEmpty { header(summary(visits.count, spots: Set(visits.map { Outlet.key($0.place) }).count)) }
                    if visits.isEmpty { empty } else { visitList(visits) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .animation(Weight.fade, value: mode)
            .animation(Weight.fade, value: picked?.word)
            .animation(Weight.fade, value: country)
            .readableColumn()
        }
        .groundTabEdge()
        .pullToRefresh { await store.refresh() }
        // Out here, where it outlives the empty page: the first log ends that one.
        .fullScreenCover(isPresented: $adding) { SearchAddView().environmentObject(store).chosenAppearance() }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.ground)
        .sensoryFeedback(.selection, trigger: taps)
        .navigationTitle(heading)
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting {
                SelectBar(count: ticked.count, noun: mode == .spots ? ("spot", "spots") : ("visit", "visits"), moveTitle: String(localized: "Add to list"),
                          onMove: { moving = true }, onDelete: deletePicked)
                    .readableColumn()
            }
        }
        .sensoryFeedback(.selection, trigger: ticked)
        .sensoryFeedback(.impact(weight: .light), trigger: selecting)
        .onChange(of: mode) { _, _ in ticked = [] }
        .sheet(isPresented: $moving) {
            let n = pickedPlaces().count
            ListPickerSheet(title: String(localized: "Add \(n) spots to…")) { id, name in addPicked(to: id, named: name) }
        }
        .toolbar {
            // "Best restaurants" in large text gets a little smaller instead of losing its end.
            ToolbarItem(placement: .principal) { Text(heading).font(.system(.headline)).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.77).accessibilityAddTraits(.isHeader) }
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("Done") { endSelecting() }.fontWeight(.semibold)
                } else {
                    Button("Select") { withAnimation(Weight.fade) { selecting = true } }.tint(Ember.ink)
                        .disabled(store.visits.isEmpty)
                }
            }
        }
        .sheet(isPresented: $filtering) {
            SpotFilterSheet(filter: $filter, openedWith: openedWith, visits: store.visits.filter { kind == nil || $0.place.experience == kind }, spots: mode == .spots,
                            order: $order, group: $group, visitOrder: $visitOrder, occasion: $occasion, occasions: occasionsHere.map(\.word),
                            countries: store.rankedCountries(kind), country: Binding(get: { country ?? "" }, set: { countryPick = $0 }))
                .sensoryFeedback(.selection, trigger: order).sensoryFeedback(.selection, trigger: group).sensoryFeedback(.selection, trigger: visitOrder)
        }
        .sheet(item: $saving) { p in
            SaveToListSheet(place: p).presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
    }

    // MARK: Select mode

    private func toggle(_ id: String) {
        withAnimation(Weight.fade) { if ticked.contains(id) { ticked.remove(id) } else { ticked.insert(id) } }
    }

    private func endSelecting() {
        withAnimation(Weight.fade) { selecting = false; ticked = [] }
    }

    /// The visits ticked: themselves, or every visit to a ticked spot.
    private func pickedVisits() -> [Visit] {
        mode == .visits ? store.visits.filter { ticked.contains($0.id) } : store.visits.filter { ticked.contains(Outlet.key($0.place)) }
    }

    /// One place per ticked spot or visit: the outlet you went to last.
    private func pickedPlaces() -> [Place] {
        var seen = Set<String>()
        return pickedVisits().compactMap { seen.insert(Outlet.key($0.place)).inserted ? $0.place : nil }
    }

    private func addPicked(to id: String, named name: String) {
        let places = pickedPlaces()
        guard !places.isEmpty else { return }
        withAnimation(Weight.settle) {
            store.undoable(places.count == 1 ? String(localized: "Added \(places[0].name) to \(name)") : String(localized: "Added \(places.count) spots to \(name)")) {
                for p in places { store.set(p, inList: id, on: true) }
            }
        }
        endSelecting()
    }

    /// Ticked visits go, or every visit to the ticked spots. One Undo brings them all back.
    private func deletePicked() {
        let gone = pickedVisits()
        guard !gone.isEmpty else { return }
        let spots = Set(gone.map { Outlet.key($0.place) }).count
        let place = gone[0].place.name
        let text: String
        if mode == .visits {
            text = gone.count == 1 ? String(localized: "Deleted your visit to \(place)") : String(localized: "Deleted \(gone.count) visits")
        } else if spots == 1 {
            text = gone.count > 1 ? String(localized: "Deleted \(place) and its \(gone.count) visits") : String(localized: "Deleted \(place)")
        } else {
            let deleted = String(localized: "Deleted \(spots) spots")
            text = gone.count > spots ? String(localized: "\(deleted) and their \(gone.count) visits") : deleted
        }
        withAnimation(Weight.settle) { store.undoable(text) { for v in gone { store.deleteVisit(v) } } }
        endSelecting()
    }

    /// Search, as a glass capsule like Home's.
    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                .accessibilityHidden(true)
            TextField("", text: $query)
                .hint(mode == .spots ? "Try \u{201C}the bar with Sam\u{201D}" : "Try \u{201C}dinner last month\u{201D}", empty: query.isEmpty)
                .font(.system(.body)).foregroundStyle(Ember.ink).tint(Ember.ember)
                .focused($searching).submitLabel(.search).autocorrectionDisabled()
            if !query.isEmpty {
                Button { withAnimation(Weight.fade) { query = "" } } label: {
                    Image(systemName: "xmark.circle.fill").scaledFont(17, cap: 1.35).foregroundStyle(Ember.ink3)
                        .frame(width: 30, height: 30).contentShape(Circle()).tapTarget()
                }
                .buttonStyle(.circle)
                .transition(.opacity)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 8).frame(minHeight: 46)
        .quiet(Capsule())
        .contentShape(Capsule())
        .onTapGesture { searching = true }
        .sensoryFeedback(.impact(weight: .light), trigger: searching) { _, new in new }
    }

    /// Spots or visits, the filters, then how many.
    private func header(_ count: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Large text: the filters go under the switch.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) { modes; Spacer(minLength: 8); filterChip }
                VStack(alignment: .leading, spacing: 8) { modes; filterChip }
            }
            howMany(count)
        }
        .padding(.top, 4)
    }

    /// The same button as on Find a spot, with its name on it. Three lines alone in the corner said nothing.
    private var filterChip: some View {
        let on = !filter.isEmpty || picked != nil
        return Button { filtering = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease").scaledFont(12, .bold, cap: 1.35)
                Text("Filters").lineLimit(1)
            }
            .font(.system(.subheadline, weight: .semibold))
            .padding(.horizontal, 16).frame(minHeight: 34)
            .foregroundStyle(on ? Ember.selectedText : Ember.ink)
            .background(on ? Ember.selectedFill : Ember.wash, in: Capsule())
            .contentShape(Capsule()).tapTarget()
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(weight: .light), trigger: filtering) { _, new in new }
        .accessibilityLabel(on ? "Filter and sort, \(filter.count + (picked == nil ? 0 : 1)) on" : "Filter and sort")
        .accessibilityIdentifier("spots.filters")
    }

    private var modes: some View { Segment(options: Mode.allCases.map { ($0, loc($0.rawValue)) }, selection: $mode) }

    private func howMany(_ count: String) -> some View {
        Text(count).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            .contentTransition(.numericText())
    }

    struct Section_: Identifiable { var id: String { title }; let title: String; let rows: [Row] }

    private func sections(_ list: [Row]) -> [Section_] {
        func key(_ r: Row) -> String {
            switch group {
            case .none: ""
            case .verdict: r.rating.word
            case .kind: r.place.experience.name
            case .city: Self.cityShown(r.place.cityKey)
            case .area: (r.place.areaName ?? r.place.area).ifEmpty(Self.cityShown(r.place.cityKey))
            case .cuisine: loc(r.place.realCuisine ?? r.place.experience.single)
            case .month: r.undated ? String(localized: "Before Chili") : r.last.formatted(.dateTime.month(.wide).year())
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

    /// Every kind in full: tighter first, then onto a second line, never off the edge.
    private var pills: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pillButtons(inset: 14) }.fixedSize()
            HStack(spacing: 8) { pillButtons(inset: 11) }.fixedSize()
            FlowLayout(spacing: 8) { pillButtons(inset: 14) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func pillButtons(inset: CGFloat) -> some View {
        Button { withAnimation(Weight.settle) { kind = nil } } label: { Chip(text: String(localized: "All"), selected: kind == nil, inset: inset) }
            .buttonStyle(.pressable)
            .accessibilityAddTraits(kind == nil ? .isSelected : [])
        ForEach(kinds) { e in
            Button { withAnimation(Weight.settle) { kind = kind == e ? nil : e } } label: { Chip(text: e.name, selected: kind == e, inset: inset) }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(kind == e ? .isSelected : [])
        }
    }

    /// What's on, as chips you can knock off one by one.
    private var activeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let picked { onChip(loc(picked.word)) { occasion = nil } }
                ForEach(filter.chips) { c in onChip(c.label) { filter.remove(c.id) } }
                Button("Clear all") { taps += 1; withAnimation(Weight.fade) { filter = SpotFilter(); occasion = nil } }
                    .buttonStyle(.textLink)
                    .padding(.horizontal, 8).frame(minHeight: 34)
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .padding(.horizontal, -Theme.margin)
        .transition(.opacity)
    }

    private func onChip(_ label: String, off: @escaping () -> Void) -> some View {
        Button { taps += 1; withAnimation(Weight.fade) { off() } } label: {
            HStack(spacing: 8) {
                Text(label)
                Image(systemName: "xmark").scaledFont(10, .bold, cap: 1.35)
            }
            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.selectedText)
            .padding(.horizontal, 16).frame(minHeight: 34)
            .background(Ember.selectedFill, in: Capsule())
            .contentShape(Capsule()).tapTarget()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Remove filter: \(label)")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(store.visits.isEmpty ? "No spots yet. The first one takes about 20 seconds." : !query.isEmpty && filter.isEmpty ? "Nothing of yours matches \u{201C}\(query)\u{201D}." : "Nothing matches that. Loosen a filter or two.")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if store.visits.isEmpty { EmberButton(title: String(localized: "Log your first spot")) { adding = true } }
            else if !query.isEmpty, filter.isEmpty { TextLink(title: String(localized: "Clear search")) { query = "" } }
        }
        .padding(.top, 4)
    }

    /// "3 spots in Singapore": how many, and which country's ranking this is.
    private func summary(_ n: Int, spots: Int = 0) -> String {
        // "13 visits to 12 spots": what the two sides of the switch are.
        if mode == .visits { return n > 1 && spots > 1 ? String(localized: "\(n) visits to \(spots) spots") : String(localized: "\(n) visits") }
        return country.map { String(localized: "\(n) spots in \(Store.countryName($0))") } ?? String(localized: "\(n) spots")
    }

    /// Rows straight on the page, hairlines between. Ranked: a hot No. 1, the rest ghost numerals, like Home's Your best.
    private func spotList(_ rows: [Row]) -> some View {
        let numbered = order == .ranked && filter.isEmpty && query.isEmpty
        let gutter: CGFloat = numbered ? Self.numeral(rows.count) : 0
        return LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                if selecting {
                    SelectableRow(on: ticked.contains(r.id), toggle: { toggle(r.id) }) { row(r, number: numbered ? i + 1 : nil, gutter: gutter) }
                        .lineBelow(i < rows.count - 1)
                        .transition(.opacity)
                } else {
                ZoomLink(value: Route.place(r.place)) { row(r, number: numbered ? i + 1 : nil, gutter: gutter) }
                    .buttonStyle(.row)
                    .lineBelow(i < rows.count - 1)
                    // A spot is every visit to it, so there's no delete here: that lives on each visit.
                    .swipeRow("spot-\(r.id)", [
                        .share { sharing = ShareCardContent.make(place: r.place, visit: store.visits(at: r.place).first, store: store) },
                        .addToList { saving = r.place },
                    ])
                }
            }
        }
    }

    /// Wide enough for the longest numeral in the list.
    private static func numeral(_ n: Int) -> CGFloat { n >= 100 ? 58 : n >= 10 ? 42 : 26 }

    private func visitList(_ visits: [Visit]) -> some View {
        let all = days(visits)
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(all) { day in
                if !day.title.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(day.title).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if day.visits.count > 1 { Text("\(day.visits.count) visits").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                    }
                    .padding(.top, day.id == all.first?.id ? 0 : 16).padding(.bottom, 4)
                }
                ForEach(Array(day.visits.enumerated()), id: \.element.id) { i, v in
                    if selecting {
                        SelectableRow(on: ticked.contains(v.id), toggle: { toggle(v.id) }) { visitRow(v, dated: day.title.isEmpty) }
                            .lineBelow(i < day.visits.count - 1)
                            .transition(.opacity)
                    } else {
                    ZoomLink(value: Route.visit(v.id)) { visitRow(v, dated: day.title.isEmpty) }.buttonStyle(.row)
                        .lineBelow(i < day.visits.count - 1)
                        .swipeRow("visit-\(v.id)", [
                            .share { sharing = ShareCardContent.make(place: v.place, visit: v, store: store) },
                            .addToList { saving = v.place },
                            .delete { withAnimation(Weight.settle) { store.undoable(String(localized: "Deleted your visit to \(v.place.name)")) { store.deleteVisit(v) } } },
                        ])
                    }
                }
            }
        }
    }

    /// Under a day heading the date would only repeat it, so it shows only in the one undated block.
    private func visitRow(_ v: Visit, dated: Bool) -> some View {
        HStack(spacing: 16) {
            VisitPhoto(visit: v).frame(width: 56, height: 56)
                .overlay(alignment: .bottomTrailing) {
                    if v.photos > 1 {
                        Text("\(v.photos)").font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.4), in: Capsule()).padding(4)
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(v.place.name).typo(.group).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    VisitFaces(visit: v, size: 24, ring: Theme.ground)
                }
                Text([dated ? v.date : "", Self.momentLine(v)].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RatingMark(rating: v.rating, size: 15).onFirstLine()
                    Text(([v.rating.word] + v.vibes.prefix(2).map { loc($0) }).joined(separator: ", "))
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "Dinner in Keong Saik".
    static func momentLine(_ v: Visit) -> String {
        let m = loc(v.moment), at = v.place.area.ifEmpty(v.place.city)
        if m.isEmpty || at.isEmpty { return m + at }
        return String(localized: "moment.where", defaultValue: "\(m) in \(at)", comment: "Dinner in Keong Saik")
    }

    private func row(_ r: Row, number: Int?, gutter: CGFloat) -> some View {
        HStack(spacing: 16) {
            if let number {
                Group {
                    if number == 1 {
                        Text("1").typo(.title).foregroundStyle(Ember.ember)
                    } else {
                        Text("\(number)").typo(.title).foregroundStyle(Ember.ink2)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: gutter)
                .accessibilityLabel("Number \(number)")
            }
            HStack(spacing: 16) {
                PlaceThumb(place: r.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.place.name).typo(.group).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(r.place.kindLine)
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        RatingMark(rating: r.rating, size: 15).onFirstLine()
                        Text([r.rating.word, r.visits > 1 ? String(localized: "\(r.visits) visits") : nil, r.undated ? nil : String(localized: "last went \(Self.shortDay(r.last))")].compactMap { $0 }.joined(separator: ", "))
                            .font(.system(.footnote)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).words()
                EmberChevron()
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Filters

struct SpotFilter: Equatable {
    enum When: String, CaseIterable, Identifiable {
        case all, week, month, year
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: String(localized: "All time")
            case .week: String(localized: "This week")
            case .month: String(localized: "This month")
            case .year: String(localized: "This year")
            }
        }
    }

    var ratings: Set<Rating> = []
    var city: String? = nil
    /// One area (as Passport names it), in one city.
    var area: String? = nil
    var areaCity: String? = nil
    var when: When = .all
    /// One year, opened from Your years.
    var onlyYear: Int? = nil
    /// One month of it, January is 1, opened from Your habits.
    var onlyMonth: Int? = nil
    /// Days of the week, 0 for Monday, opened from Passport's busiest day.
    var onlyDays: Set<Int> = []
    /// A time of day, its place in Facts.timeNames.
    var onlyTime: Int? = nil
    var vibes: Set<String> = []
    var with: Set<String> = []
    var beenBack = false
    var hasPhotos = false
    var cuisines: Set<String> = []
    var areas: Set<String> = []
    var prices: Set<String> = []
    var withNotes = false

    var isEmpty: Bool { self == SpotFilter() }

    /// The kinds of filter: two cuisines are still one. Free is one kind at a time.
    enum Kind: CaseIterable { case verdict, place, when, vibes, with, beenBack, photos, cuisine, price, notes }
    var kinds: Set<Kind> { Set(Kind.allCases.filter { self[has: $0] }) }
    private subscript(has k: Kind) -> Bool {
        switch k {
        case .verdict: !ratings.isEmpty
        case .place: city != nil || area != nil || !areas.isEmpty
        case .when: when != .all || onlyYear != nil || onlyMonth != nil || !onlyDays.isEmpty || onlyTime != nil
        case .vibes: !vibes.isEmpty
        case .with: !with.isEmpty
        case .beenBack: beenBack
        case .photos: hasPhotos
        case .cuisine: !cuisines.isEmpty
        case .price: !prices.isEmpty
        case .notes: withNotes
        }
    }
    private mutating func clear(_ k: Kind) {
        switch k {
        case .verdict: ratings = []
        case .place: city = nil; area = nil; areaCity = nil; areas = []
        case .when: when = .all; onlyYear = nil; onlyMonth = nil; onlyDays = []; onlyTime = nil
        case .vibes: vibes = []
        case .with: with = []
        case .beenBack: beenBack = false
        case .photos: hasPhotos = false
        case .cuisine: cuisines = []
        case .price: prices = []
        case .notes: withNotes = false
        }
    }
    /// The one just turned on, by itself. `keep` is what the page was opened with (a city from Passport): never theirs to lose.
    func only(_ k: Kind?, keep: Set<Kind>) -> SpotFilter {
        var f = self
        for other in kinds where other != k && !keep.contains(other) { f.clear(other) }
        return f
    }
    var count: Int { chips.count }

    @MainActor func admits(_ v: Visit, verdict: Rating, visitsHere: Int) -> Bool {
        if !ratings.isEmpty, !ratings.contains(verdict) { return false }
        if let city, v.place.cityKey != city { return false }
        if let area, (v.place.areaName ?? v.place.area) != area || (areaCity.map { !$0.isEmpty && v.place.areaCityLine != $0 } ?? false) { return false }
        if let onlyYear, v.year != onlyYear { return false }
        if v.isUndated, onlyMonth != nil || !onlyDays.isEmpty || when != .all { return false }
        if let onlyMonth, v.month != onlyMonth { return false }
        if !onlyDays.isEmpty, !onlyDays.contains(v.weekday) { return false }
        if let onlyTime, Facts.time(v) != onlyTime { return false }
        if when != .all {
            let unit: Calendar.Component = when == .week ? .weekOfYear : when == .month ? .month : .year
            if !Calendar.current.isDate(v.visitDate, equalTo: .now, toGranularity: unit) { return false }
        }
        if !vibes.isEmpty, vibes.isDisjoint(with: v.vibes) { return false }
        if !with.isEmpty, with.isDisjoint(with: Store.shared.companyNames(v)) { return false }
        if beenBack, visitsHere < 2 { return false }
        if hasPhotos, v.photos == 0 { return false }
        if !cuisines.isEmpty, !cuisines.contains(v.place.realCuisine ?? v.place.experience.single) { return false }
        if !areas.isEmpty, !areas.contains(v.place.areaName ?? v.place.area) { return false }
        if !prices.isEmpty, !prices.contains(v.place.price) { return false }
        if withNotes, v.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return true
    }

    enum Chip: Hashable { case rating(Rating), city, area, when, onlyYear, onlyMonth, onlyDays, onlyTime, vibe(String), with(String), beenBack, photos, cuisine(String), areaPick(String), price(String), notes }
    struct Shown: Identifiable { let id: Chip; let label: String }

    var chips: [Shown] {
        var out: [Shown] = Rating.allCases.reversed().filter { ratings.contains($0) }.map { Shown(id: .rating($0), label: $0.word) }
        if let city { out.append(Shown(id: .city, label: MySpotsView.cityShown(city))) }
        if let area { out.append(Shown(id: .area, label: area)) }
        if let onlyMonth { out.append(Shown(id: .onlyMonth, label: Calendar.current.standaloneMonthSymbols[onlyMonth - 1])) }
        if let onlyYear { out.append(Shown(id: .onlyYear, label: String(onlyYear))) }
        if !onlyDays.isEmpty { out.append(Shown(id: .onlyDays, label: onlyDays.sorted().map(Facts.dayName).formatted(.list(type: .and)))) }
        if let onlyTime { out.append(Shown(id: .onlyTime, label: Facts.timeNames[onlyTime])) }
        if when != .all { out.append(Shown(id: .when, label: when.title)) }
        out += vibes.sorted().map { Shown(id: .vibe($0), label: loc($0)) }
        out += with.sorted().map { Shown(id: .with($0), label: String(localized: "With \($0)")) }
        if beenBack { out.append(Shown(id: .beenBack, label: String(localized: "Been back"))) }
        if hasPhotos { out.append(Shown(id: .photos, label: String(localized: "Has photos"))) }
        out += cuisines.sorted().map { Shown(id: .cuisine($0), label: loc($0)) }
        out += areas.sorted().map { Shown(id: .areaPick($0), label: $0) }
        out += prices.sorted { $0.count < $1.count }.map { Shown(id: .price($0), label: $0) }
        if withNotes { out.append(Shown(id: .notes, label: String(localized: "Has a note"))) }
        return out
    }

    mutating func remove(_ c: Chip) {
        switch c {
        case .rating(let r): ratings.remove(r)
        case .city: city = nil
        case .area: area = nil; areaCity = nil
        case .when: when = .all
        case .onlyYear: onlyYear = nil
        case .onlyMonth: onlyMonth = nil
        case .onlyDays: onlyDays = []
        case .onlyTime: onlyTime = nil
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
    let openedWith: Set<SpotFilter.Kind>
    let visits: [Visit]
    /// Spots or visits: they sort differently, and only spots are grouped and ranked.
    let spots: Bool
    @Binding var order: MySpotsView.Order
    @Binding var group: MySpotsView.GroupBy
    @Binding var visitOrder: MySpotsView.VisitOrder
    /// What you went for, on the ranking only.
    @Binding var occasion: String?
    let occasions: [String]
    /// The countries you've ranked in, and the one showing ("" for everywhere).
    let countries: [String]
    @Binding var country: String
    @Environment(\.dismiss) private var dismiss
    /// Both of these, once they have Pro: what a second filter took the place of.
    @State private var tall: PresentationDetent = .medium
    @State private var both: (filter: SpotFilter, occasion: String?)?
    @State private var ask = false

    /// Free is one filter at a time: a second one takes the first one's place, and a row says both together come with Pro.
    private func oneAtATime(_ old: SpotFilter, _ new: SpotFilter) {
        guard !FreeRules.open else { return }
        let count = new.kinds.subtracting(openedWith).count + (occasion == nil ? 0 : 1)
        guard count > 1, let on = new.kinds.subtracting(old.kinds).first else { if count == 0 { both = nil }; return }
        both = (new, occasion)
        occasion = nil
        filter = new.only(on, keep: openedWith)
    }
    private func oneAtATime(occasion new: String?) {
        guard !FreeRules.open, new != nil, !filter.kinds.subtracting(openedWith).isEmpty else { return }
        both = (filter, new)
        filter = filter.only(nil, keep: openedWith)
    }

    /// Most-used first, so the long tail doesn't crowd out what you actually use.
    private static func top(_ values: [String], _ n: Int) -> [String] {
        let counts = Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
        return Array(counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }.prefix(n))
    }

    var body: some View {
        let cities = Self.top(visits.map(\.place.cityKey).filter { !$0.isEmpty }, 30)
        let vibes = Self.top(visits.flatMap(\.vibes), 24)
        let people = Self.top(visits.flatMap { Store.shared.companyNames($0) }, 24)
        let cuisines = Self.top(visits.map { $0.place.realCuisine ?? $0.place.experience.single }, 30)
        let areas = Self.top(visits.filter { filter.city == nil || $0.place.cityKey == filter.city }.map { $0.place.areaName ?? $0.place.area }.filter { !$0.isEmpty }, 30)
        let prices = Array(Set(visits.map(\.place.price).filter { !$0.isEmpty })).sorted { $0.count < $1.count }
        let verdicts = Array(Rating.allCases.reversed())
        NavigationStack {
            Form {
                Group {
                Section {
                    if spots {
                        Picker("Sort by", selection: $order) { ForEach(MySpotsView.Order.allCases) { Text($0.title).tag($0) } }
                        if order == .ranked, countries.count > 1, filter.city == nil, filter.area == nil {
                            Picker("Country", selection: $country) {
                                ForEach(countries, id: \.self) { Text(Store.countryName($0)).tag($0) }
                                Text("Everywhere").tag("")
                            }
                        }
                        Picker("Group by", selection: $group) { ForEach(MySpotsView.GroupBy.allCases) { Text($0.title).tag($0) } }
                    } else {
                        Picker("Sort by", selection: $visitOrder) { ForEach(MySpotsView.VisitOrder.allCases) { Text($0.title).tag($0) } }
                    }
                }
                if spots, order == .ranked, !occasions.isEmpty {
                    Section("Best for") {
                        chips(occasions.map { loc($0) }, on: { occasion == occasions[$0] }) { i in occasion = occasion == occasions[i] ? nil : occasions[i] }
                    }
                }
                Section("Verdict") {
                    chips(verdicts.map { r in "\(r.word) \(spots ? Set(visits.filter { Store.shared.verdict($0.place) == r }.map { Outlet.key($0.place) }).count : visits.count { $0.rating == r })" }, on: { filter.ratings.contains(verdicts[$0]) }) { i in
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
                            ForEach(cities, id: \.self) { Text(MySpotsView.cityShown($0)).tag(Optional($0)) }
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
                        chips(cuisines.map { loc($0) }, on: { filter.cuisines.contains(cuisines[$0]) }) { i in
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
                        chips(vibes.map { loc($0) }, on: { filter.vibes.contains(vibes[$0]) }) { i in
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
                    Toggle("Been back (2+ visits)", isOn: $filter.beenBack).tint(Ember.ember)
                    Toggle("Has photos", isOn: $filter.hasPhotos).tint(Ember.ember)
                    Toggle("Has a note", isOn: $filter.withNotes).tint(Ember.ember)
                }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden).background(Theme.ground)
            .navigationTitle("Filter and sort")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear all") { filter = SpotFilter(); occasion = nil }.disabled(filter.isEmpty && occasion == nil)
                }
                ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } }
            }
        }
        .onChange(of: filter) { oneAtATime($0, $1) }
        .onChange(of: occasion) { _, o in oneAtATime(occasion: o) }
        #if !APPCLIP
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if both != nil { MoreFiltersRow { ask = true }.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(Weight.settle, value: both != nil)
        .fullScreenCover(isPresented: $ask, onDismiss: {
            guard Pro.shared.active, let b = both else { return }
            both = nil; occasion = b.occasion; filter = b.filter
        }) { ChiliProView(carriesOn: true, from: .filter) }
        #endif
        // Room for the offer under the filter they just picked.
        .onChange(of: both != nil) { _, on in if on { tall = .large } }
        .presentationDetents([.medium, .large], selection: $tall).presentationBackground(Theme.ground)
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

#if !APPCLIP
/// Under the filters, when a second one has just taken the first one's place.
private struct MoreFiltersRow: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Use them together").font(Typo.headline).foregroundStyle(Ember.ink)
                    Text("One filter at a time is free. Pro combines as many as you like.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ProPill()
                EmberChevron()
            }
            .padding(16).contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .clipShape(Corner.shape(Corner.card)).plate(Corner.shape(Corner.card))
        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
        .accessibilityIdentifier("moreFilters")
    }
}
#endif

/// Where Passport sends you into your spots: a kind, a city or an area.
struct SpotsScope: Hashable {
    var kind: Experience? = nil
    var city: String? = nil
    var area: String? = nil
    var areaCity: String? = nil
    var with: Set<String> = []
    var year: Int? = nil
    /// January is 1.
    var month: Int? = nil
    /// 0 is Monday.
    var days: Set<Int> = []
    /// Its place in Facts.timeNames.
    var time: Int? = nil
    var ratings: Set<Rating> = []
    /// A word you gave them: "Date night", "Loud".
    var vibes: Set<String> = []
    /// A section for each area.
    var byArea = false
}
