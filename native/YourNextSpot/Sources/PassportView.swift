import SwiftUI

/// The Passport: type-led colour blocks, not a stack of white cards. Sample numbers until the API is wired.
struct PassportView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Experience? = Launch.value("-filter").flatMap(Experience.init(rawValue:))
    @State private var showSearch = false
    @State private var showProfile = false

    private var accent: Color { filter?.color ?? Theme.primary }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TopBar(title: "Passport", subtitle: "Collecting since March 2024", showSearch: $showSearch, showProfile: $showProfile)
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

                    let d = PassportData.make(filter)
                    HeroBlock(accent: accent, filter: filter, d: d)
                    CriticBlock(d: d, accent: accent)
                    CraveBlock(d: d, accent: accent)
                    HungerBlock(d: d, accent: accent)
                    CitiesBlock(d: d, accent: accent)
                    StampsBlock(filter: filter)
                    BestsBlock(d: d)
                    CrewBlock(d: d, accent: accent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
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

// MARK: - Sample numbers per category (every block follows the filter)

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
    var crewFriend: Int?         // index into store.friends, nil = you, solo
    var crewDetail: String
    var crewFoot: String

    var topRating: Rating { Rating(rawValue: (critic.indices.max { critic[$0] < critic[$1] } ?? 3) + 1) ?? .goBack }

    static func make(_ e: Experience?) -> PassportData {
        switch e {
        case nil: PassportData(
            spots: 58, visits: 77, areas: 9, critic: [2, 6, 17, 31, 12],
            criticLine: "Only 12 spots made you Obsessed. Standards!",
            craveTitle: "Your usuals",
            crave: [("Thai", "Top cuisine · 11 visits"), ("Oat flat white", "Top coffee · 14 cups"), ("Negroni", "Top drink · 8 rounds")],
            hungerTitle: "Peak hunger", hungerMoment: "Saturday dinner", days: [4, 6, 5, 8, 13, 16, 11],
            citiesTitle: "How much of each city you've explored",
            cities: [("sg", 41, 14_200), ("ldn", 17, 23_800)],
            bests: [("Busiest month", "October", "14 visits. Legend."), ("Your regular", "Atlas Coffeehouse", "7 visits"),
                    ("Most obsessed with", "Kiln", "Obsessed three times running"), ("Longest streak", "6 weeks", "Somewhere new every week")],
            crewTitle: "Partner in crime", crewName: "Arjun", crewFriend: 1, crewDetail: "17 outings together",
            crewFoot: "You flew solo 22 times, mostly for coffee.")
        case .restaurant: PassportData(
            spots: 33, visits: 42, areas: 4, critic: [1, 3, 9, 19, 10],
            criticLine: "Ten restaurants made you Obsessed. Kiln did it three times.",
            craveTitle: "Can't stop ordering",
            crave: [("Thai", "11 visits"), ("Hawker", "9 visits"), ("Indian", "7 visits"), ("Italian", "6 visits")],
            hungerTitle: "Peak hunger", hungerMoment: "Saturday dinner", days: [2, 3, 3, 5, 8, 11, 10],
            citiesTitle: "How much of each city you've eaten",
            cities: [("sg", 24, 9_800), ("ldn", 9, 15_000)],
            bests: [("Busiest month", "October", "9 dinners out"), ("Most obsessed with", "Kiln", "Three times running"),
                    ("Furthest for food", "Brat, Shoreditch", "10,800 km from home"), ("Rough patch", "February", "Mostly meh. Oof.")],
            crewTitle: "Dinner date", crewName: "Priya", crewFriend: 0, crewDetail: "9 dinners together",
            crewFoot: "Arjun is close behind on 7.")
        case .coffee: PassportData(
            spots: 14, visits: 23, areas: 3, critic: [0, 2, 10, 8, 3],
            criticLine: "Tough on coffee. Only three cups made you Obsessed.",
            craveTitle: "Your usual",
            crave: [("Oat flat white", "14 cups"), ("Iced long black", "6 cups"), ("Batch brew", "3 cups")],
            hungerTitle: "Peak caffeine", hungerMoment: "Saturday morning", days: [2, 2, 1, 2, 3, 8, 5],
            citiesTitle: "How much of each city you've sipped",
            cities: [("sg", 10, 2_600), ("ldn", 4, 4_600)],
            bests: [("Your regular", "Atlas Coffeehouse", "7 visits"), ("Best laptop spot", "Common Man", "Plugs everywhere"),
                    ("Earliest coffee", "6:48 am", "Monmouth, Borough"), ("Longest streak", "5 days", "A coffee a day")],
            crewTitle: "Coffee companion", crewName: "Just you", crewFriend: nil, crewDetail: "18 solo coffees",
            crewFoot: "Coffee is your me time.")
        case .bar: PassportData(
            spots: 11, visits: 12, areas: 2, critic: [1, 1, 2, 3, 5],
            criticLine: "Bars either win you over or they don't.",
            craveTitle: "Your poison",
            crave: [("Negroni", "8 rounds"), ("Margarita", "4 rounds"), ("Natural wine", "3 glasses")],
            hungerTitle: "Peak thirst", hungerMoment: "Friday, after work", days: [0, 1, 1, 2, 5, 3, 0],
            citiesTitle: "How much of each city you've drunk your way through",
            cities: [("sg", 7, 1_800), ("ldn", 4, 4_200)],
            bests: [("Latest night", "2:40 am", "Jigger & Pony"), ("Most obsessed with", "Bar Termini", "Best negroni yet"),
                    ("Best view", "Level33", "Marina Bay"), ("Busiest month", "October", "5 rounds out")],
            crewTitle: "Drinking buddy", crewName: "Mei", crewFriend: 2, crewDetail: "7 rounds together",
            crewFoot: "Mostly Fridays. Mostly negronis.")
        }
    }
}

// MARK: - Blocks

struct HeroBlock: View {
    let accent: Color
    let filter: Experience?
    let d: PassportData
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: filter == nil ? "Your 2026 so far" : "Your \(filter!.name.lowercased()) so far")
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
                let c = store.cities.first { $0.id == row.id } ?? store.cities[0]
                let share = Double(row.spots) / Double(row.index)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(c.flag) \(c.name)").font(Typo.display(24))
                        Spacer()
                        Text(share, format: .percent.precision(.fractionLength(2)))
                            .font(Typo.display(24)).foregroundStyle(accent)
                    }
                    Text("\(row.spots) of \(row.index.formatted()) spots. Long way to go, no rush.")
                        .font(.system(size: 15)).opacity(0.6)
                }
            }
            Text("Sample numbers for now.").font(Typo.caption).opacity(0.45)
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
                    if let i = d.crewFriend { Avatar(friend: store.friends[i], size: 56) }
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
