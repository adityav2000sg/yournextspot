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

                    HeroBlock(accent: accent, filter: filter)
                    CriticBlock()
                    CraveBlock(filter: filter)
                    HungerBlock(filter: filter)
                    CitiesBlock()
                    StampsBlock(filter: filter)
                    BestsBlock()
                    CrewBlock()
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

struct HeroBlock: View {
    let accent: Color
    let filter: Experience?
    private var n: (spots: Int, visits: Int, stamps: Int) {
        switch filter {
        case nil: (58, 77, 9)
        case .restaurant: (33, 42, 4)
        case .coffee: (14, 23, 3)
        case .bar: (11, 12, 2)
        }
    }
    var body: some View {
        Block(fill: accent, ink: .white) {
            Kicker(text: filter == nil ? "Your 2026 so far" : "Your \(filter!.name.lowercased()) so far")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(n.spots)").font(Typo.display(104)).contentTransition(.numericText())
                Text("spots").font(Typo.display(30))
            }
            .padding(.vertical, -10)
            HStack(spacing: 22) {
                HeroFact(value: "\(n.visits)", label: "visits")
                HeroFact(value: "2", label: "cities")
                HeroFact(value: "\(n.stamps)", label: "new areas")
            }
        }
        .overlay(alignment: .topTrailing) {
            PinMark(fill: .white.opacity(0.14), inner: accent, experience: filter ?? .restaurant)
                .frame(width: 120, height: 154)
                .offset(x: 26, y: -30)
                .allowsHitTesting(false)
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
    private let counts: [(Rating, Int)] = [(.never, 2), (.meh, 6), (.solid, 17), (.goBack, 31), (.obsessed, 12)]
    var body: some View {
        Block(fill: Theme.peach) {
            Kicker(text: "Critic type")
            Text("You're a \u{201C}would go back\u{201D} kind of person").font(Typo.display(28)).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(counts, id: \.0) { r, c in
                    VStack(spacing: 6) {
                        Text("\(c)").font(.system(size: 15, weight: .semibold).monospacedDigit())
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(r == .goBack ? Theme.primary : Theme.ink.opacity(0.12))
                            .frame(height: CGFloat(c) * 3 + 10)
                        RatingPlate(value: r.plateValue, paper: .white).frame(width: 34, height: 34)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Only 12 spots made you Obsessed. Standards!").font(.system(size: 15)).opacity(0.75)
        }
    }
}

struct CraveBlock: View {
    let filter: Experience?
    private var rows: [(String, Int)] {
        switch filter {
        case .coffee: [("Flat whites", 9), ("Bakery cafés", 5), ("Roasteries", 3)]
        case .bar: [("Cocktails", 6), ("Craft beer", 2), ("Wine", 2)]
        default: [("Thai", 11), ("Hawker", 9), ("Indian", 7), ("Italian", 6)]
        }
    }
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: "Can't stop ordering")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(Typo.display(i == 0 ? 44 : 26))
                            .foregroundStyle(i == 0 ? Theme.primary : Theme.ink.opacity(1 - Double(i) * 0.2))
                        Spacer()
                        Text("\(r.1)").font(.system(size: 17, weight: .semibold).monospacedDigit()).opacity(0.6)
                    }
                }
            }
        }
    }
}

struct HungerBlock: View {
    let filter: Experience?
    private let days: [(String, Int)] = [("M", 4), ("T", 6), ("W", 5), ("T", 8), ("F", 13), ("S", 16), ("S", 11)]
    private var moment: String {
        switch filter { case .coffee: "Saturday morning"; case .bar: "Friday, after work"; default: "Saturday dinner" }
    }
    var body: some View {
        Block(fill: Color(uiColor: UIColor(hex: 0x1E1A16)), ink: .white) {
            Kicker(text: "Peak hunger")
            Text(moment).font(Typo.display(34))
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 6) {
                        Capsule().fill(i == 5 ? Theme.primary : .white.opacity(0.18))
                            .frame(width: 22, height: CGFloat(d.1) * 5 + 8)
                        Text(d.0).font(.system(size: 13)).opacity(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct CitiesBlock: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: "How much of each city you've eaten")
            ForEach(store.cities) { c in
                let share = Double(c.lifetimeSpots) / Double(c.indexSize)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(c.flag) \(c.name)").font(Typo.display(24))
                        Spacer()
                        Text(share, format: .percent.precision(.fractionLength(2)))
                            .font(Typo.display(24)).foregroundStyle(Theme.primary)
                    }
                    Text("\(c.lifetimeSpots) of \(c.indexSize.formatted()) spots. Long way to go, no rush.")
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
    private let rows: [(String, String, String)] = [
        ("Busiest month", "October", "14 visits. Legend."),
        ("Your regular", "Atlas Coffeehouse", "7 visits"),
        ("Most obsessed with", "Kiln", "Three clean plates running"),
        ("Longest streak", "6 weeks", "Somewhere new every week"),
        ("Rough patch", "February", "Mostly meh. Oof."),
    ]
    var body: some View {
        Block(fill: Theme.card) {
            Kicker(text: "Personal bests")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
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
    var body: some View {
        Block(fill: Theme.primary, ink: .white) {
            Kicker(text: "Partner in crime")
            HStack(spacing: 14) {
                Avatar(friend: store.friends[1], size: 56)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Arjun").font(Typo.display(34))
                    Text("17 meals together").font(.system(size: 15)).opacity(0.85)
                }
            }
            Text("You flew solo 22 times, mostly for coffee.").font(.system(size: 15)).opacity(0.85)
        }
    }
}
