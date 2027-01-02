import SwiftUI

// MARK: - What you order: every dish you've had, grouped across every visit, each with why it's where it is.
// How often you've had it comes first. Had as often as each other: one you starred, then your verdict on the place, then your ranking.
// (It used to be two sections, and a pudding had once stood above a karak had eight times. Boss, 31 December 2026: "Why?")

/// One place you had a dish at.
struct BestDishSpot: Identifiable {
    let id: String          // the brand (outlets of one place count once)
    var place: Place
    var star: Bool
    var rating: Rating
    /// Where the place sits in your ranking of its kind; lower is better, Int.max when unranked.
    var rank: Int
    var last: Date

    /// Best first: starred, then the higher verdict, then your ranking, then the more recent.
    static func better(_ a: BestDishSpot, _ b: BestDishSpot) -> Bool {
        if a.star != b.star { return a.star }
        if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
        if a.rank != b.rank { return a.rank < b.rank }
        if a.last != b.last { return a.last > b.last }
        return a.place.name.localizedCaseInsensitiveCompare(b.place.name) == .orderedAscending
    }
}

/// One dish, however you spelled it, and every place you had it, best first.
struct BestDish: Identifiable {
    let id: String
    var name: String
    var times: Int
    var spots: [BestDishSpot]
    var starred: Bool { spots.contains(where: \.star) }

    /// Why it's here, in words: how often, and where.
    var reason: String {
        guard let first = spots.first else { return "" }
        if times < 2 { return String(localized: "Once, at \(first.place.name)") }
        return spots.count == 1 ? String(localized: "\(times) times at \(first.place.name)") : String(localized: "\(times) times at \(spots.count) places")
    }

    /// The order the list promises: most often first, then what you starred, then the best place.
    static func before(_ a: BestDish, _ b: BestDish) -> Bool {
        if a.times != b.times { return a.times > b.times }
        if let x = a.spots.first, let y = b.spots.first {
            if x.star != y.star { return x.star }
            if x.rating != y.rating { return x.rating.rawValue > y.rating.rawValue }
            if x.rank != y.rank { return x.rank < y.rank }
            if x.last != y.last { return x.last > y.last }
        }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }

    /// Case- and plural-insensitive: "Crab spaghettini" and "crab spaghettinis" are one dish.
    static func key(_ s: String) -> String {
        var words = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard var last = words.last else { return "" }
        if last.count > 3 {
            if last.hasSuffix("s"), !last.hasSuffix("ss") { last.removeLast() }
            // "-es" and a word's own "-e" both drop, so "tomatoes"/"tomato" and "lattes"/"latte" meet.
            if last.count > 3, last.hasSuffix("e") { last.removeLast() }
        }
        words[words.count - 1] = last
        return words.joined(separator: " ")
    }

    /// One typed line into its dishes: split on commas, " + " and new lines. "Mac & cheese" stays one dish.
    static func split(_ line: String) -> [String] {
        line.replacingOccurrences(of: "\n", with: ",")
            .replacingOccurrences(of: " + ", with: ",")
            .replacingOccurrences(of: "+", with: ",")
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @MainActor
    static func make(_ visits: [Visit], store: Store) -> [BestDish] {
        var rankOf: [String: Int] = [:]
        for e in Set(visits.map(\.place.experience)) {
            for (i, p) in store.ranked(e).enumerated() where rankOf[Outlet.key(p)] == nil { rankOf[Outlet.key(p)] = i }
        }
        var spellings: [String: [String: Int]] = [:]
        var times: [String: Int] = [:]
        var spots: [String: [String: BestDishSpot]] = [:]
        // Latest first, so a spot comes with the last verdict you gave it and the outlet you went to last.
        for v in visits.sorted(by: Facts.newer) {
            let brand = Outlet.key(v.place)
            // Twice on one visit's list is still one time you had it.
            var counted = Set<String>()
            for item in v.orderItems {
              // "Tawa Sea Bream, Chicken Lollipop, Okra Fries" typed as one line is three dishes, each on its own row.
              for part in Self.split(item.name) {
                let name = part
                let k = key(name)
                guard !k.isEmpty else { continue }
                spellings[k, default: [:]][name, default: 0] += 1
                if counted.insert(k).inserted { times[k, default: 0] += 1 }
                if var s = spots[k]?[brand] {
                    s.star = s.star || item.star
                    spots[k]?[brand] = s
                } else {
                    spots[k, default: [:]][brand] = BestDishSpot(id: brand, place: v.place, star: item.star, rating: store.verdict(v.place) ?? v.rating,
                                                                rank: rankOf[brand] ?? .max, last: v.visitDate)
                }
              }
            }
        }
        let dishes: [BestDish] = spots.compactMap { k, byBrand in
            // The spelling you use most; a tie goes alphabetically, so it reads the same every time.
            guard let spelled = spellings[k]?.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key else { return nil }
            return BestDish(id: k, name: spelled.prefix(1).uppercased() + spelled.dropFirst(), times: times[k] ?? 0,
                            spots: byBrand.values.sorted(by: BestDishSpot.better))
        }
        return dishes.sorted(by: before)
    }
}

/// The Passport section: what you have most, the first one large, each opening the places you had it, and a way to all of them.
struct EmberDishes: View {
    let dishes: [BestDish]
    var filter: Experience? = nil
    /// Too soon to say what you usually order.
    var early = false
    static let shown = 3
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: early ? String(localized: "What you've had") : String(localized: "What you order")).padding(.bottom, 8)
            DishRows(dishes: Array(dishes.prefix(Self.shown)), filter: filter, lead: !early && (dishes.first?.times ?? 0) > 1)
            if dishes.count > Self.shown {
                Hairline()
                NavigationLink(value: Route.dishes(filter)) { PlainRowLabel(title: String(localized: "See all \(dishes.count) dishes")) }.buttonStyle(.row)
            }
        }
    }
}

/// Dishes under each other with a line between them. The one you have most can lead, in larger type.
struct DishRows: View {
    let dishes: [BestDish]
    var filter: Experience? = nil
    var lead = false
    /// Off in a list that's only favourites.
    var stars = true
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(dishes.enumerated()), id: \.element.id) { i, d in
                if i > 0 { Hairline() }
                // By value, like every page from here: a place opened from a page pushed without one lands underneath it.
                NavigationLink(value: filter.map { Route.dishIn(d.id, $0) } ?? Route.dish(d.id)) { DishRow(dish: d, large: lead && i == 0, stars: stars) }
                    .buttonStyle(.row)
            }
        }
    }
}

/// A dish: its name, how often and where, and that you starred it when you did.
struct DishRow: View {
    let dish: BestDish
    var large = false
    var stars = true
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if large { FullName(dish.name, step: .title).foregroundStyle(Ember.ink) }
                else { Text(dish.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true) }
                Text(dish.reason).font(.system(large ? .body : .subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                if dish.starred, stars { StarredLine() }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The star with its meaning beside it, never on its own.
struct StarredLine: View {
    /// Not one of a friend's.
    var mine = true
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ember).accessibilityHidden(true)
            Text(mine ? "Your favourite" : "Favourite")
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A place and the dishes you've had once, there.
struct OncePlace: Identifiable {
    let id: String
    let place: Place
    var dishes: [String]

    /// In the order the list has the dishes: the place with the first of them first.
    static func make(_ all: [BestDish]) -> [OncePlace] {
        var out: [OncePlace] = [], at: [String: Int] = [:]
        for d in all where d.times < 2 {
            guard let s = d.spots.first else { continue }
            let i = at[s.id] ?? out.count
            if i == out.count { at[s.id] = i; out.append(OncePlace(id: s.id, place: s.place, dishes: [])) }
            out[i].dishes.append(d.name)
        }
        return out
    }
}

/// The place's picture and name, and what you had there.
private struct OnceRow: View {
    let once: OncePlace
    var body: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: once.place, size: CGSize(width: 112, height: 112), corner: 14).frame(width: 56, height: 56).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(once.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(once.dishes.joined(separator: ", ")).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Everything you've had, most often first: all of it, or food, café orders and drinks on their own.
struct DishesView: View {
    @EnvironmentObject var store: Store
    @State var filter: Experience?
    /// Worked out when the kind or your visits change, not while you scroll.
    @State private var list: [BestDish]?
    @State private var query = ""

    init(filter: Experience? = nil) { _filter = State(initialValue: filter) }

    private func name(_ e: Experience) -> String { e == .restaurant ? String(localized: "Food") : e == .coffee ? String(localized: "Café") : String(localized: "Drinks") }
    private func make() -> [BestDish] { BestDish.make(store.visits.filter { filter == nil || $0.place.experience == filter }, store: store) }

    var body: some View {
        let all = list ?? make()
        let shown = query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
        let kinds = Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e && !$0.orderItems.isEmpty } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if kinds.count > 1 {
                    Picker("What to show", selection: $filter) {
                        Text("All").tag(Experience?.none)
                        ForEach(kinds, id: \.self) { Text(name($0)).tag(Experience?.some($0)) }
                    }
                    .pickerStyle(.segmented).padding(.bottom, 16)
                }
                if shown.isEmpty {
                    Text(query.isEmpty ? "Nothing yet. Add what you had when you log a visit." : "Nothing called \"\(query)\".")
                        .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                } else if !query.isEmpty {
                    DishRows(dishes: shown, filter: filter)
                } else {
                    // What you've had again is the list. The rest, each had once, goes under the place it was at: 37 dishes
                    // one under another were "just a massive list" (Boss, 1 Jan 2027).
                    let again = all.filter { $0.times > 1 }, loved = all.filter { $0.times < 2 && $0.starred }, rest = all.filter { $0.times < 2 && !$0.starred }, once = OncePlace.make(rest)
                    if !again.isEmpty {
                        EmberTitle(title: String(localized: "More than once"), count: "\(again.count)").padding(.bottom, 4)
                        DishRows(dishes: again, filter: filter, lead: true)
                    }
                    if !loved.isEmpty {
                        EmberTitle(title: String(localized: "Your favourites"), count: "\(loved.count)").padding(.top, again.isEmpty ? 0 : 32).padding(.bottom, 4)
                        DishRows(dishes: loved, filter: filter, stars: false)
                    }
                    if !once.isEmpty {
                        EmberTitle(title: String(localized: "Had once"), count: "\(rest.count)").padding(.top, again.isEmpty && loved.isEmpty ? 0 : 32).padding(.bottom, 4)
                        ForEach(Array(once.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Hairline() }
                            NavigationLink(value: Route.place(p.place)) { OnceRow(once: p) }.buttonStyle(.row)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.clearTabBar)   // clear of the tab bar
        }
        .background(Theme.ground)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a dish or drink")
        .task(id: "\(filter?.rawValue ?? "all")|\(store.visits.count)") { list = make() }
        .onChange(of: filter) { _, _ in list = nil }
        .navigationTitle("What you order")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
    }
}

/// One dish: every place you had it, best first. Each opens the place.
struct BestDishPlacesView: View {
    let dish: BestDish
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(dish.name).typo(.title).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(dish.times == 1 ? String(localized: "Had once") : String(localized: "Had \(dish.times) times") + ", " + String(localized: "at \(dish.spots.count) places"))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .padding(.top, 4).padding(.bottom, 12)
                ForEach(Array(dish.spots.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Hairline() }
                    NavigationLink(value: Route.place(s.place)) { row(s) }
                        .buttonStyle(.row)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, 48)
        }
        .background(Theme.ground)
        .navigationTitle(dish.name)
        .navigationBarTitleDisplayMode(.inline)
        // The name is right below, big: the bar doesn't say it again.
        .toolbar { ToolbarItem(placement: .principal) { Text(dish.name).opacity(0).accessibilityHidden(true) } }
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
    }

    private func row(_ s: BestDishSpot) -> some View {
        HStack(spacing: 16) {
            PlaceThumb(place: s.place, size: CGSize(width: 112, height: 112), corner: 14)
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Text([s.rating.word, s.place.area].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                if s.star { StarredLine() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
