import SwiftUI

// MARK: - Your best dishes: what you've had, grouped across every visit, best first.
// Best means: a dish you starred as a standout, then your verdict on the place, then where the place sits in your ranking.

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

    var detail: String {
        guard let first = spots.first else { return "" }
        let more = spots.count - 1
        return more == 0 ? String(localized: "At \(first.place.name)") : String(localized: "At \(first.place.name) and \(more) more")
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
            for item in v.orderItems {
              // "Tawa Sea Bream, Chicken Lollipop, Okra Fries" typed as one line is three dishes, each on its own row.
              for part in Self.split(item.name) {
                let name = part
                let k = key(name)
                guard !k.isEmpty else { continue }
                spellings[k, default: [:]][name, default: 0] += 1
                times[k, default: 0] += 1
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
        return dishes.sorted { a, b in
            // Each dish by its best place: starred, then verdict, then your ranking; then how often you've had it.
            if let x = a.spots.first, let y = b.spots.first {
                if x.star != y.star { return x.star }
                if x.rating != y.rating { return x.rating.rawValue > y.rating.rawValue }
                if x.rank != y.rank { return x.rank < y.rank }
            }
            if a.times != b.times { return a.times > b.times }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

/// The Passport section: your top dishes, each opening the places you had it.
struct EmberBestDishes: View {
    let dishes: [BestDish]
    /// Too soon to call one the best.
    var early = false
    static let shown = 5
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: early ? String(localized: "What you've had") : String(localized: "Your best dishes")).padding(.bottom, 8)
            VStack(spacing: 0) {
                ForEach(Array(dishes.prefix(Self.shown).enumerated()), id: \.element.id) { i, d in
                    if i > 0 { Hairline() }
                    NavigationLink { BestDishPlacesView(dish: d) } label: { BestDishRow(dish: d, rank: i + 1) }
                        .buttonStyle(.row)
                }
            }
            if dishes.count > Self.shown {
                NavigationLink { AllBestDishesView(dishes: dishes) } label: {
                    LinkLabel(title: String(localized: "See all \(dishes.count)"))
                }
                .buttonStyle(.textLink)
                .padding(.top, 4)
            }
        }
    }
}

/// A dish: the standout mark when you starred it, its name, where you had it best, and a chevron.
struct BestDishRow: View {
    let dish: BestDish
    /// Its place on the list (1 is your best), drawn in the poster face; nil hides it.
    var rank: Int? = nil
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let rank {
                Text("\(rank)").typo(.section).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(rank <= 3 ? Ember.ember : Ember.ink2)
                    .frame(width: 36, alignment: .leading)
                    .accessibilityLabel("Number \(rank)")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // The name first, so every name starts on the same line down the page.
                    Text(dish.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                    if dish.starred {
                        Image(systemName: "star.fill").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ember)
                            .accessibilityLabel("Standout dish")
                    }
                }
                Text(dish.detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let best = dish.spots.first {
                // The verdict as its mark, the same one the place page and shared visits use, not a grey word.
                RatingMark(rating: best.rating, size: 24).accessibilityLabel(best.rating.word)
            }
            EmberChevron()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Every dish you've had, best first.
struct AllBestDishesView: View {
    let dishes: [BestDish]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Poster(line: String(localized: "What you'd order again"))
                    Text("\(dishes.count) dishes, best first").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                    .padding(.bottom, 16)
                ForEach(Array(dishes.enumerated()), id: \.element.id) { i, d in
                    if i > 0 { Hairline() }
                    NavigationLink { BestDishPlacesView(dish: d) } label: { BestDishRow(dish: d, rank: i + 1) }
                        .buttonStyle(.row)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.clearTabBar)   // clear of the tab bar
        }
        .background(Theme.ground)
        .navigationTitle("Your best dishes")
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
                HStack(spacing: 8) {
                    Text([s.rating.word, s.place.area].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    if s.star {
                        Image(systemName: "star.fill").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ember)
                            .accessibilityLabel("Standout dish")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
