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
        f.city = scope?.city; f.area = scope?.area; f.areaCity = scope?.areaCity
        if let cuisine { f.cuisines = [cuisine] }
        _filter = State(initialValue: f)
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
        let pool = store.visits.filter { v in
            (kind == nil || v.place.experience == kind) && filter.admits(v, visitsHere: counts[Outlet.key(v.place)] ?? 1)
        }
        // "that ramen in Tokyo", "the bar with Sam", "cocktails last month"
        return HistorySearch.matching(q, pool, names: Dictionary(store.friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }))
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
        let day = d.formatted(sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
        return String(localized: "Last \(day)")
    }

    /// A city as it's shown: its name, or "Elsewhere" in your language.
    static func cityShown(_ key: String) -> String { key == "Elsewhere" ? loc(key) : key }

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

    // MARK: The screen

    var body: some View {
        let visits = matching()
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                searchField
                if kinds.count > 1 { pills }
                verdictBar
                if !filter.isEmpty { activeChips }
                if mode == .spots, order == .ranked, filter.city == nil, filter.area == nil, store.rankedCountries(kind).count > 1 { countryRow }
                if mode == .spots, order == .ranked, !occasionsHere.isEmpty { occasionRow }

                if mode == .spots {
                    let cut = picked
                    let country = self.country
                    let list = rows(visits).filter { r in (cut?.spots.contains(r.id) ?? true) && (country == nil || store.countryKey(r.place) == country) }
                    header(summary(list.count))
                    if let cut {
                        Text(Self.bestFor(cut.word))
                            .font(Typo.display(28)).tracking(-0.8).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .transition(.opacity)
                            .id(cut.word)
                    }
                    if list.isEmpty { empty }
                    else if group == .none { spotList(list) }
                    else {
                        ForEach(sections(list), id: \.title) { s in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(s.title).font(Typo.display(22)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text("\(s.rows.count) spots").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                                .padding(.top, 6)
                                spotList(s.rows)
                            }
                        }
                    }
                } else {
                    header(summary(visits.count))
                    if visits.isEmpty { empty } else { visitList(visits) }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .animation(Weight.fade, value: mode)
            .animation(Weight.fade, value: picked?.word)
            .animation(Weight.fade, value: country)
            .readableColumn()
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.ground)
        .sensoryFeedback(.selection, trigger: taps)
        .navigationTitle(mode == .spots ? (picked.map { Self.bestFor($0.word) } ?? String(localized: "Your spots")) : String(localized: "Your visits"))
        .navigationBarTitleDisplayMode(.inline)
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
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("Done") { endSelecting() }.fontWeight(.semibold)
                } else {
                    Button("Select") { withAnimation(Weight.fade) { selecting = true } }
                        .disabled(store.visits.isEmpty)
                }
            }
            if !selecting {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { filtering = true } label: {
                    Image(systemName: filter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .foregroundStyle(filter.isEmpty ? Ember.ink : Ember.kicker)
                }
                .sensoryFeedback(.impact(weight: .light), trigger: filtering) { _, new in new }
                .accessibilityLabel(filter.isEmpty ? "Filter" : "Filter, \(filter.count) on")
                Menu {
                    if mode == .spots {
                        Picker("Sort by", selection: $order) { ForEach(Order.allCases) { Text($0.title).tag($0) } }
                        Picker("Group by", selection: $group) { ForEach(GroupBy.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.menu)
                    } else {
                        Picker("Sort by", selection: $visitOrder) { ForEach(VisitOrder.allCases) { Text($0.title).tag($0) } }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle").foregroundStyle(Ember.ink)
                }
                .sensoryFeedback(.selection, trigger: order)
                .sensoryFeedback(.selection, trigger: group)
                .sensoryFeedback(.selection, trigger: visitOrder)
                .accessibilityLabel("Sort")
            }
            }
        }
        .sheet(isPresented: $filtering) {
            SpotFilterSheet(filter: $filter, visits: store.visits.filter { kind == nil || $0.place.experience == kind })
        }
        .sheet(item: $saving) { p in
            SaveToListSheet(place: p).presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
        .refreshable { await store.refresh() }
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
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                .accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(mode == .spots ? "Try \u{201C}the bar with Sam\u{201D}" : "Try \u{201C}dinner last month\u{201D}").foregroundStyle(Ember.ink2))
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
        .glass(Capsule(), shadow: false)
        .contentShape(Capsule())
        .onTapGesture { searching = true }
        .sensoryFeedback(.impact(weight: .light), trigger: searching) { _, new in new }
    }

    /// Spots or visits, then how many: the segment on the left, the count on the right.
    private func header(_ count: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Segment(options: Mode.allCases.map { ($0, loc($0.rawValue)) }, selection: $mode)
            Spacer(minLength: 8)
            Text(count).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.8)
                .contentTransition(.numericText())
        }
        .padding(.top, 2)
    }

    /// Every verdict, on screen with its count: tap to show only those, tap more to add them.
    private var verdictBar: some View {
        var counts: [Rating: Int] = [:]
        for r in rows(store.visits.filter { kind == nil || $0.place.experience == kind }) { counts[r.rating, default: 0] += 1 }
        // All five fit across, none cut off at the edge, in the logging card's order: Never on the left, Obsessed on the right.
        return HStack(alignment: .top, spacing: 8) {
            ForEach(Rating.allCases) { r in
                let on = filter.ratings.contains(r), n = counts[r] ?? 0
                Button {
                    taps += 1
                    withAnimation(Weight.fade) { if on { filter.ratings.remove(r) } else { filter.ratings.insert(r) } }
                } label: {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            RatingMark(rating: r, size: 18)
                            Text(verbatim: "\(n)").font(.system(.subheadline, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                                .foregroundStyle(on ? Ember.selectedText : Ember.ink)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background { if on { Capsule().fill(Ember.selectedFill) } else { GlassFill(shape: Capsule(), dark: true, shadow: false) } }
                        Text(r.short).scaledFont(12.5, on ? .semibold : .regular, cap: 1.2).foregroundStyle(on ? Ember.ink : Ember.ink2)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .opacity(n == 0 && !on ? 0.5 : 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(r.word), \(n)"))
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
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
                Button { withAnimation(Weight.settle) { kind = nil } } label: { Chip(text: String(localized: "All"), selected: kind == nil) }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(kind == nil ? .isSelected : [])
                ForEach(kinds) { e in
                    Button { withAnimation(Weight.settle) { kind = kind == e ? nil : e } } label: { Chip(text: e.name, selected: kind == e) }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(kind == e ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .padding(.horizontal, -Theme.margin)
    }

    /// One country's ranking at a time, or everywhere.
    private var countryRow: some View {
        let on = country
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.rankedCountries(kind), id: \.self) { c in
                    Button { countryPick = c } label: { Chip(text: Store.countryName(c), selected: on == c) }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(on == c ? .isSelected : [])
                }
                Button { countryPick = "" } label: { Chip(text: String(localized: "Everywhere"), selected: on == nil) }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(on == nil ? .isSelected : [])
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .padding(.horizontal, -Theme.margin)
        .transition(.opacity)
    }

    /// What you went for: tap one to see only the spots you tagged with it, in your ranking's order; tap it again for all.
    private var occasionRow: some View {
        let on = picked?.word
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(occasionsHere) { o in
                    Button {
                        taps += 1
                        withAnimation(Weight.fade) { occasion = on == o.word ? nil : o.word }
                    } label: { Chip(text: loc(o.word), selected: on == o.word) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(loc(o.word)), \(String(localized: "\(o.spots.count) spots"))")
                    .accessibilityHint(on == o.word ? "Shows your whole ranking again" : "Shows only spots you tagged with it")
                    .accessibilityAddTraits(on == o.word ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .padding(.horizontal, -Theme.margin)
        .transition(.opacity)
    }

    /// What's on, as chips you can knock off one by one.
    private var activeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filter.chips) { c in
                    Button { taps += 1; withAnimation(Weight.fade) { filter.remove(c.id) } } label: {
                        HStack(spacing: 6) {
                            Text(c.label)
                            Image(systemName: "xmark").scaledFont(10, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                        }
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                        .padding(.horizontal, 14).frame(minHeight: 34)
                        .glass(Capsule(), shadow: false)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Remove filter: \(c.label)")
                }
                Button("Clear all") { taps += 1; withAnimation(Weight.fade) { filter = SpotFilter() } }
                    .buttonStyle(.textLink)
                    .padding(.horizontal, 6).frame(minHeight: 34)
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
        .padding(.horizontal, -Theme.margin)
        .transition(.opacity)
    }

    private var empty: some View {
        Text(store.visits.isEmpty ? "No spots yet. Log your first one from Search." : "Nothing matches that. Loosen a filter or two.")
            .font(.system(.body)).foregroundStyle(Ember.ink2).padding(.top, 4)
    }

    private func summary(_ n: Int) -> String {
        let count = mode == .spots ? String(localized: "\(n) spots") : String(localized: "\(n) visits")
        let sort: String? = mode == .spots ? (order == .ranked ? nil : order.title) : (visitOrder == .recent ? nil : visitOrder.title)
        return [count, sort].compactMap { $0 }.joined(separator: " · ")
    }

    /// Rows straight on the page, hairlines between. Ranked: a hot No. 1, the rest ghost numerals, like Home's Your best.
    private func spotList(_ rows: [Row]) -> some View {
        let numbered = order == .ranked && filter.isEmpty && query.isEmpty
        let gutter: CGFloat = numbered ? Self.numeral(rows.count) : 0
        return LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                if selecting {
                    SelectableRow(on: ticked.contains(r.id), toggle: { toggle(r.id) }) { row(r, number: numbered ? i + 1 : nil, gutter: gutter) }
                        .transition(.opacity)
                } else {
                ZoomLink(value: Route.place(r.place)) { row(r, number: numbered ? i + 1 : nil, gutter: gutter) }
                    .buttonStyle(.row)
                    // A spot is every visit to it, so there's no delete here: that lives on each visit.
                    .swipeRow("spot-\(r.id)", [
                        .share { sharing = ShareCardContent.make(place: r.place, visit: store.visits(at: r.place).first, store: store) },
                        .addToList { saving = r.place },
                    ])
                }
                if i < rows.count - 1 { EmberHairline(inset: (numbered ? gutter + 14 : 0) + 56 + 16 + (selecting ? 42 : 0)) }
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
                        Text(day.title).font(Typo.display(22)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                        Spacer(minLength: 8)
                        if day.visits.count > 1 { Text("\(day.visits.count) visits").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                    }
                    .padding(.top, day.id == all.first?.id ? 0 : 18).padding(.bottom, 2)
                }
                ForEach(Array(day.visits.enumerated()), id: \.element.id) { i, v in
                    if selecting {
                        SelectableRow(on: ticked.contains(v.id), toggle: { toggle(v.id) }) { visitRow(v, dated: day.title.isEmpty) }
                            .transition(.opacity)
                    } else {
                    ZoomLink(value: Route.place(v.place)) { visitRow(v, dated: day.title.isEmpty) }.buttonStyle(.row)
                        .swipeRow("visit-\(v.id)", [
                            .share { sharing = ShareCardContent.make(place: v.place, visit: v, store: store) },
                            .addToList { saving = v.place },
                            .delete { withAnimation(Weight.settle) { store.undoable(String(localized: "Deleted your visit to \(v.place.name)")) { store.deleteVisit(v) } } },
                        ])
                    }
                    if i < day.visits.count - 1 { EmberHairline(inset: 64 + 16 + (selecting ? 42 : 0)) }
                }
            }
        }
    }

    /// Under a day heading the date would only repeat it, so it shows only in the one undated block.
    private func visitRow(_ v: Visit, dated: Bool) -> some View {
        HStack(spacing: 16) {
            VisitPhoto(visit: v).frame(width: 64, height: 64)
                .overlay(alignment: .bottomTrailing) {
                    if v.photos > 1 {
                        Text("\(v.photos)").font(.system(.caption, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.4), in: Capsule()).padding(4)
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(v.place.name).font(Typo.display(21)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    VisitFaces(visit: v, size: 24, ring: Theme.ground)
                }
                Text([dated ? v.date : "", loc(v.moment), v.place.area].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                HStack(spacing: 6) {
                    RatingMark(rating: v.rating, size: 15)
                    Text(([v.rating.word] + v.vibes.prefix(2).map { loc($0) }).joined(separator: " · "))
                        .font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ink2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func row(_ r: Row, number: Int?, gutter: CGFloat) -> some View {
        HStack(spacing: 14) {
            if let number {
                Group {
                    if number == 1 {
                        Text("1").font(Typo.display(40)).tracking(-1.2).hotText()
                    } else {
                        Text("\(number)").font(Typo.display(number >= 100 ? 30 : 40)).tracking(-1.2).foregroundStyle(Ember.ink.opacity(0.3))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: gutter)
                .accessibilityLabel("Number \(number)")
            }
            HStack(spacing: 16) {
                PlaceThumb(place: r.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.place.name).font(Typo.display(21)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                    Text([loc(r.place.realCuisine ?? r.place.experience.single), r.place.area.ifEmpty(r.place.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                    HStack(spacing: 6) {
                        RatingMark(rating: r.rating, size: 15)
                        Text([r.rating.word, r.visits > 1 ? String(localized: "\(r.visits) visits") : nil, Self.lastLine(r.last)].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                EmberChevron()
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A verdict as an Ember chip: its mark, its word and how many. Selected is the solid chip look.
private struct VerdictChip: View {
    let rating: Rating
    let count: Int
    let selected: Bool
    var body: some View {
        HStack(spacing: 6) {
            RatingMark(rating: rating, size: 16)
            Text("\(rating.word) \(count)").monospacedDigit()
        }
        .font(.system(.subheadline, weight: .semibold))
        .padding(.leading, 9).padding(.trailing, 14)
        .frame(minHeight: 34)
        .foregroundStyle(selected ? Ember.selectedText : Ember.ink)
        .background {
            if selected {
                Capsule().fill(Ember.selectedFill).shadow(color: Ember.shadow.opacity(0.22), radius: 6, y: 3)
            } else {
                GlassFill(shape: Capsule(), dark: true, shadow: false)
            }
        }
        .contentShape(Capsule())
        .animation(Weight.fade, value: selected)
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

    @MainActor func admits(_ v: Visit, visitsHere: Int) -> Bool {
        if !ratings.isEmpty, !ratings.contains(v.rating) { return false }
        if let city, v.place.cityKey != city { return false }
        if let area, (v.place.areaName ?? v.place.area) != area || (areaCity.map { !$0.isEmpty && v.place.areaCityLine != $0 } ?? false) { return false }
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

    enum Chip: Hashable { case rating(Rating), city, area, when, vibe(String), with(String), beenBack, photos, cuisine(String), areaPick(String), price(String), notes }
    struct Shown: Identifiable { let id: Chip; let label: String }

    var chips: [Shown] {
        var out: [Shown] = Rating.allCases.reversed().filter { ratings.contains($0) }.map { Shown(id: .rating($0), label: $0.word) }
        if let city { out.append(Shown(id: .city, label: MySpotsView.cityShown(city))) }
        if let area { out.append(Shown(id: .area, label: area)) }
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
        let people = Self.top(visits.flatMap { Store.shared.companyNames($0) }, 24)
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
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear all") { filter = SpotFilter() }.disabled(filter.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } }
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
