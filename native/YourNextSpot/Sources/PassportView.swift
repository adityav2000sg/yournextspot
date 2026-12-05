import SwiftUI

/// The Passport: type-led colour blocks, not a stack of white cards. Every number comes from your own visits.
struct PassportView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Experience? = Launch.value("-filter").flatMap(Experience.init(rawValue:))
    @State private var showSearch = false
    @State private var showProfile = false

    private var accent: Color { filter?.color ?? Theme.primary }
    private var since: String {
        guard let first = store.visits.map(\.visitDate).min() else { return "Your first stamp is waiting" }
        return "Collecting since " + first.formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TopBar(title: "Passport", subtitle: since, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.bottom, 6)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { filter = nil } label: { TagChip(text: "Everything", selected: filter == nil) }.buttonStyle(.plain)
                            ForEach(Experience.allCases) { e in
                                Button { filter = e } label: { TagChip(text: e.name, color: e.color, selected: filter == e) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollClipDisabled()
                    .padding(.bottom, 6)

                    let d = PassportData.make(filter, store: store)
                    if d.visits == 0 {
                        EmptyPassport(filter: filter, accent: accent) { showSearch = true }
                    } else {
                        HeroBlock(accent: accent, filter: filter, d: d)
                        CriticBlock(d: d, accent: accent)
                        if !d.crave.isEmpty { CraveBlock(d: d, accent: accent) }
                        HungerBlock(d: d, accent: accent)
                        if !d.cities.isEmpty { CitiesBlock(d: d, accent: accent) }
                        if d.areas > 0 { StampsBlock(filter: filter) }
                        if !d.bests.isEmpty { BestsBlock(d: d) }
                        CrewBlock(d: d, accent: accent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 110)
                .animation(.snappy, value: filter)
            }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            .sheet(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
        }
    }
}

// MARK: - Block scaffolding

/// A full-width colour block. The colour does the work; text is big and few.
struct Block<Content: View>: View {
    let fill: Color
    var ink: Color = Theme.ink
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .foregroundStyle(ink)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct Kicker: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 15, weight: .medium)).opacity(0.75) }
}

// MARK: - Blocks

// MARK: - Numbers per category, computed from your visits (every block follows the filter)

struct PassportData {
    var spots: Int, visits: Int, areas: Int
    var critic: [Int]            // never … obsessed
    var criticLine: String
    var craveTitle: String
    var crave: [(String, String)] // (name, detail)
    var hungerTitle: String
    var hungerMoment: String
    var days: [Int]              // Mon … Sun
    var citiesTitle: String
    var cities: [(id: String, spots: Int, index: Int)]
    var bests: [(String, String, String)]
    var crewTitle: String
    var crewName: String
    var crewFriend: Friend?      // nil = you, solo
    var crewDetail: String
    var crewFoot: String

    var topRating: Rating { Rating(rawValue: (critic.indices.max { critic[$0] < critic[$1] } ?? 3) + 1) ?? .goBack }

    @MainActor
    static func make(_ e: Experience?, store: Store) -> PassportData {
        let vs = store.visits.filter { e == nil || $0.place.experience == e }
        let cal = Calendar.current
        let noun = e == .coffee ? "cups" : e == .bar ? "rounds" : "visits"
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(n == 1 ? String(word.dropLast()) : word)" }

        // Critic
        var critic = [0, 0, 0, 0, 0]
        for v in vs { critic[v.rating.rawValue - 1] += 1 }
        let obsessed = critic[4]
        let kind = e?.name.lowercased() ?? "spots"
        let criticLine: String = {
            if vs.isEmpty { return "Log a few and we'll work out what kind of critic you are." }
            if obsessed == 0 { return "Nothing has made you Obsessed yet. Tough crowd." }
            if Double(obsessed) / Double(vs.count) > 0.4 { return "Easily pleased? Or just great taste." }
            return obsessed == 1 ? "Only one of your \(kind) made you Obsessed. Standards!" : "Only \(obsessed) of your \(kind) made you Obsessed. Standards!"
        }()

        // Cravings: cuisines for restaurants, your order for coffee and bars
        func top(_ items: [String]) -> [(String, Int)] {
            Dictionary(grouping: items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, by: { $0.lowercased() })
                .map { ($0.value[0], $0.value.count) }.sorted { $0.1 > $1.1 }
        }
        var crave: [(String, String)] = []
        var craveTitle = "Can't stop ordering"
        switch e {
        case .restaurant:
            let cuisines = top(vs.compactMap(\.place.realCuisine))
            crave = cuisines.prefix(4).map { ($0.0, plural($0.1, "visits")) }
            if crave.isEmpty { crave = top(vs.compactMap { $0.answers[Experience.restaurant.orderQuestion] }).prefix(4).map { ($0.0, plural($0.1, "times")) } }
        case .coffee:
            craveTitle = "Your usual"
            crave = top(vs.compactMap { $0.answers[Experience.coffee.orderQuestion] }).prefix(3).map { ($0.0, plural($0.1, "cups")) }
        case .bar:
            craveTitle = "Your poison"
            crave = top(vs.compactMap { $0.answers[Experience.bar.orderQuestion] }).prefix(3).map { ($0.0, plural($0.1, "rounds")) }
        case nil:
            craveTitle = "Your usuals"
            if let c = top(vs.compactMap(\.place.realCuisine)).first { crave.append((c.0, "Top cuisine · " + plural(c.1, "visits"))) }
            if let c = top(vs.compactMap { $0.answers[Experience.coffee.orderQuestion] }).first { crave.append((c.0, "Top coffee · " + plural(c.1, "cups"))) }
            if let c = top(vs.compactMap { $0.answers[Experience.bar.orderQuestion] }).first { crave.append((c.0, "Top drink · " + plural(c.1, "rounds"))) }
        }

        // Peak hunger
        var days = Array(repeating: 0, count: 7)
        for v in vs { days[(cal.component(.weekday, from: v.visitDate) + 5) % 7] += 1 }
        let peakDay = days.indices.max { days[$0] < days[$1] } ?? 5
        let dayName = cal.standaloneWeekdaySymbols[(peakDay + 1) % 7]
        let peakMoment = top(vs.filter { (cal.component(.weekday, from: $0.visitDate) + 5) % 7 == peakDay }.map(\.moment)).first?.0.lowercased()
        let hungerTitle = e == .coffee ? "Peak caffeine" : e == .bar ? "Peak thirst" : "Peak hunger"

        // Cities
        let verb = e == .coffee ? "sipped" : e == .bar ? "drunk your way through" : e == .restaurant ? "eaten" : "explored"
        let cities = store.cities.filter { !$0.id.isEmpty }.map { c in
            (id: c.id, spots: Set(vs.filter { $0.place.city == c.id }.map(\.place.id)).count, index: store.indexes[c.id]?.count(e) ?? 0)
        }.filter { $0.spots > 0 }

        // Personal bests
        var bests: [(String, String, String)] = []
        let byMonth = Dictionary(grouping: vs, by: { cal.dateComponents([.year, .month], from: $0.visitDate) })
        if let m = byMonth.max(by: { $0.value.count < $1.value.count }), m.value.count > 1, let d = cal.date(from: m.key) {
            bests.append(("Busiest month", d.formatted(.dateTime.month(.wide)), "\(plural(m.value.count, noun)). Legend."))
        }
        let byPlace = Dictionary(grouping: vs, by: \.place.id)
        if let r = byPlace.max(by: { $0.value.count < $1.value.count }), r.value.count > 1 {
            bests.append(("Your regular", r.value[0].place.name, plural(r.value.count, "visits")))
        }
        if let o = byPlace.filter({ $0.value.contains { $0.rating == .obsessed } }).max(by: { a, b in
            a.value.filter { $0.rating == .obsessed }.count < b.value.filter { $0.rating == .obsessed }.count }) {
            let n = o.value.filter { $0.rating == .obsessed }.count
            bests.append(("Most obsessed with", o.value[0].place.name, n > 1 ? "Obsessed \(n) times running" : "Straight to Obsessed"))
        }
        let weeks = Set(vs.map { cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: $0.visitDate) })
        var streak = 0, best = 0
        if let first = vs.map(\.visitDate).min() {
            var d = first
            while d <= .now {
                if weeks.contains(cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)) { streak += 1; best = max(best, streak) } else { streak = 0 }
                d = cal.date(byAdding: .weekOfYear, value: 1, to: d)!
            }
        }
        if best > 1 { bests.append(("Longest streak", "\(best) weeks", "Out every single week")) }

        // Crew
        let withs = top(vs.flatMap(\.with))
        let solo = vs.filter { $0.with.isEmpty }.count
        let crewTitle = e == .coffee ? "Coffee companion" : e == .bar ? "Drinking buddy" : e == .restaurant ? "Dinner date" : "Partner in crime"
        let together = e == .coffee ? "coffees" : e == .bar ? "rounds" : e == .restaurant ? "meals" : "outings"
        let crewName = withs.first?.0 ?? "Just you"
        let crewFriend = withs.first.map { name in store.friends.first { $0.name == name.0 } ?? Friend(id: name.0, name: name.0) }
        let crewDetail = withs.first.map { "\($0.1) \(together) together" } ?? "\(solo) solo \(together)"
        let crewFoot: String = {
            if withs.count > 1 { return "\(withs[1].0) is close behind on \(withs[1].1)." }
            if withs.isEmpty { return vs.isEmpty ? "Add who came along when you log a spot." : "Your me time. Respect." }
            return "You flew solo \(solo) times."
        }()

        return PassportData(
            spots: Set(vs.map(\.place.id)).count, visits: vs.count,
            areas: store.stamps.filter { e == nil || $0.experience == e }.count,
            critic: critic, criticLine: criticLine, craveTitle: craveTitle, crave: crave,
            hungerTitle: hungerTitle, hungerMoment: vs.isEmpty ? "Not sure yet" : [dayName, peakMoment].compactMap { $0 }.joined(separator: " "),
            days: days, citiesTitle: "How much of each city you've \(verb)", cities: cities, bests: bests,
            crewTitle: crewTitle, crewName: crewName, crewFriend: crewFriend, crewDetail: crewDetail, crewFoot: crewFoot)
    }
}

// MARK: - Blocks

struct HeroBlock: View {
    let accent: Color
    let filter: Experience?
    let d: PassportData
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: filter == nil ? "Everything so far" : "Your \(filter!.name.lowercased()) so far")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(d.spots)").font(Typo.display(104)).contentTransition(.numericText())
                Text("spots").font(Typo.display(30))
            }
            .padding(.vertical, -10)
            HStack(spacing: 22) {
                HeroFact(value: "\(d.visits)", label: "visits")
                HeroFact(value: "\(d.cities.count)", label: "cities")
                HeroFact(value: "\(d.areas)", label: "new areas")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct HeroFact: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(Typo.display(26))
            Text(label).font(.system(size: 15)).opacity(0.8)
        }
    }
}

struct CriticBlock: View {
    let d: PassportData
    let accent: Color
    var body: some View {
        let top = d.topRating
        let maxC = max(1, d.critic.max() ?? 1)
        Block(fill: Theme.peach) {
            Kicker(text: "Critic type")
            Text("You're a \u{201C}\(top.word.lowercased())\u{201D} kind of person").font(Typo.display(28))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Rating.allCases) { r in
                    let c = d.critic[r.rawValue - 1]
                    VStack(spacing: 6) {
                        Text("\(c)").font(.system(size: 15, weight: .semibold).monospacedDigit())
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(r == top ? r.color : r.color.opacity(0.3))
                            .frame(height: CGFloat(c) / CGFloat(maxC) * 96 + 8)
                        Text(r.short).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text(d.criticLine).font(.system(size: 15)).opacity(0.75)
        }
    }
}

struct CraveBlock: View {
    let d: PassportData
    let accent: Color
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: d.craveTitle)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(d.crave.enumerated()), id: \.offset) { i, r in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(r.0).font(Typo.display(i == 0 ? 40 : 26))
                            .foregroundStyle(i == 0 ? accent : Theme.ink.opacity(1 - Double(i) * 0.15))
                        Text(r.1).font(.system(size: 15)).opacity(0.55)
                    }
                }
            }
        }
    }
}

struct HungerBlock: View {
    let d: PassportData
    let accent: Color
    private let labels = ["M", "T", "W", "T", "F", "S", "S"]
    var body: some View {
        let peak = d.days.indices.max { d.days[$0] < d.days[$1] } ?? 5
        let maxD = max(1, d.days.max() ?? 1)
        Block(fill: Color(uiColor: UIColor(hex: 0x1E1A16)), ink: .white) {
            Kicker(text: d.hungerTitle)
            Text(d.hungerMoment).font(Typo.display(34))
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 6) {
                        Capsule().fill(i == peak ? accent : .white.opacity(0.18))
                            .frame(width: 22, height: CGFloat(d.days[i]) / CGFloat(maxD) * 80 + 8)
                        Text(labels[i]).font(.system(size: 13)).opacity(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct CitiesBlock: View {
    @EnvironmentObject var store: Store
    let d: PassportData
    let accent: Color
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: d.citiesTitle)
            ForEach(d.cities, id: \.id) { row in
                let c = store.cities.first { $0.id == row.id } ?? .anywhere
                let share = Double(row.spots) / Double(max(row.index, 1))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text([c.flag, c.name].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.display(24))
                        Spacer()
                        if row.index > 0 {
                            Text(share, format: .percent.precision(.fractionLength(share < 0.01 ? 2 : 1)))
                                .font(Typo.display(24)).foregroundStyle(accent)
                        }
                    }
                    Text(row.index > 0 ? "\(row.spots) of \(row.index.formatted()) spots. Long way to go, no rush." : "\(row.spots) spots. Counting the rest of \(c.name)…")
                        .font(.system(size: 15)).opacity(0.6)
                }
                .task { await store.loadIndex(for: c) }
            }
            Text("Counted against every café, bar and restaurant on OpenStreetMap.").font(Typo.caption).opacity(0.45)
        }
    }
}

struct StampsBlock: View {
    @EnvironmentObject var store: Store
    let filter: Experience?
    var body: some View {
        let stamps = store.stamps.filter { filter == nil || $0.experience == filter }
        Block(fill: Theme.peach.opacity(0.55)) {
            HStack(alignment: .firstTextBaseline) {
                Kicker(text: "New areas unlocked")
                Spacer()
                Text("\(stamps.count)").font(Typo.display(24))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(stamps) { st in
                        StampView(area: st.area, cityName: store.cities.first { $0.id == st.city }?.name ?? "",
                                  date: st.date, experience: st.experience, size: 104)
                    }
                }
                .padding(.vertical, 6).padding(.horizontal, 2)
            }
            .scrollClipDisabled()
        }
    }
}

struct BestsBlock: View {
    let d: PassportData
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: "Personal bests")
            VStack(spacing: 0) {
                ForEach(Array(d.bests.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Divider().padding(.vertical, 10) }
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(.system(size: 17)).opacity(0.75)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(r.1).font(Typo.display(20))
                            Text(r.2).font(Typo.caption).opacity(0.6)
                        }
                    }
                }
            }
        }
    }
}

struct CrewBlock: View {
    @EnvironmentObject var store: Store
    let d: PassportData
    let accent: Color
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: d.crewTitle)
            HStack(spacing: 14) {
                Group {
                    if let f = d.crewFriend { Avatar(friend: f, size: 56) }
                    else {
                        Text("A").font(.system(size: 22, weight: .semibold)).foregroundStyle(accent)
                            .frame(width: 56, height: 56).background(.white, in: Circle())
                    }
                }
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.crewName).font(Typo.display(34))
                    Text(d.crewDetail).font(.system(size: 15)).opacity(0.85)
                }
            }
            Text(d.crewFoot).font(.system(size: 15)).opacity(0.85)
        }
    }
}

/// Nothing logged yet (or nothing in this category).
struct EmptyPassport: View {
    let filter: Experience?
    let accent: Color
    var onSearch: () -> Void
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: filter == nil ? "Your Passport" : "Your \(filter!.name.lowercased())")
            Text(filter == nil ? "Blank pages. For now." : filter == .coffee ? "No cups logged yet." : filter == .bar ? "No rounds logged yet." : "No meals logged yet.")
                .font(Typo.display(40)).fixedSize(horizontal: false, vertical: true)
            Text("Log a spot and this fills up: your critic type, peak hunger, how much of each city you've covered, your partner in crime.")
                .font(.system(size: 17)).opacity(0.9)
            Button(action: onSearch) {
                Text("Log your first spot").font(Typo.headline).foregroundStyle(accent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
    }
}
