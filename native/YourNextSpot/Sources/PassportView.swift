import SwiftUI
import Charts

/// The Passport: your year in food and drink. Sample numbers until the API is wired.
struct PassportView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Experience? = Launch.value("-filter").flatMap(Experience.init(rawValue:))
    @State private var year = 2026
    @State private var showSearch = false
    @State private var showProfile = false

    private var accent: Color { filter?.color ?? Theme.primary }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TopBar(title: "Passport", subtitle: "Collecting since March 2024", showSearch: $showSearch, showProfile: $showProfile)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { filter = nil } label: { TagChip(text: "All", selected: filter == nil) }.buttonStyle(.plain)
                            ForEach(Experience.allCases) { e in
                                Button { filter = e } label: { TagChip(text: e.name, color: e.color, selected: filter == e) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollClipDisabled()

                    YearCard(year: $year, accent: accent, filter: filter)
                    StampBookCard(filter: filter)
                    CitiesCard(accent: accent)
                    TasteCard(accent: accent, filter: filter)
                    RhythmCard(accent: accent, filter: filter)

                    HStack(spacing: 12) {
                        MiniStat(icon: "arrow.triangle.2.circlepath", value: "7", unit: "visits", title: "Your regular", detail: "Atlas Coffeehouse", accent: accent)
                        MiniStat(icon: "face.smiling", value: "😋", unit: "", title: "Your usual verdict", detail: "Would go back", accent: accent)
                    }
                    ScoresCard(accent: accent)
                    RecordsCard(accent: accent)
                    PeopleCard()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            .sheet(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .animation(.snappy, value: filter)
        }
    }
}

// MARK: - Hero

struct YearCard: View {
    @Binding var year: Int
    let accent: Color
    let filter: Experience?

    private var numbers: (visits: Int, spots: Int, areas: Int) {
        switch filter {
        case nil: (77, 58, 9)
        case .restaurant: (42, 33, 4)
        case .coffee: (23, 14, 3)
        case .bar: (12, 11, 2)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                Text(String(year)).font(.system(size: 17, weight: .semibold).monospacedDigit())
                Button { year += 1 } label: { Image(systemName: "chevron.right") }.disabled(year >= 2026)
                Spacer()
                Image(systemName: filter?.icon ?? "globe.asia.australia.fill").font(.system(size: 20))
            }
            .foregroundStyle(.white)
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(numbers.spots)").font(Typo.display(76)).foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(filter == nil ? "spots and counting" : "\(filter!.name.lowercased()) spots, and counting")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            }

            HStack(spacing: 0) {
                HeroNumber(value: "\(numbers.visits)", label: "visits")
                HeroNumber(value: "2", label: "cities")
                HeroNumber(value: "\(numbers.areas)", label: "stamps")
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [accent, accent.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(.white.opacity(0.08)).frame(width: 260).offset(x: 90, y: -110)
                Circle().fill(.white.opacity(0.06)).frame(width: 180).offset(x: 40, y: 120)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: accent.opacity(0.25), radius: 18, y: 8)
    }
}

struct HeroNumber: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Typo.stat).foregroundStyle(.white)
            Text(label).font(Typo.secondary).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Cards

struct PassportCard<Content: View>: View {
    let title: String
    let icon: String
    var accent: Color = Theme.primary
    @ViewBuilder var content: Content
    var body: some View {
        CardBox(padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                Label { Text(title).font(Typo.headline) } icon: { Image(systemName: icon).foregroundStyle(accent) }
                content
            }
        }
    }
}

/// Coverage per city: spots you've been to out of every food and drink spot we know there.
struct CitiesCard: View {
    @EnvironmentObject var store: Store
    let accent: Color
    var body: some View {
        PassportCard(title: "How much of each city you've eaten", icon: "globe.europe.africa", accent: accent) {
            VStack(spacing: 16) {
                ForEach(store.cities) { c in
                    let share = Double(c.lifetimeSpots) / Double(c.indexSize)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(c.flag)  \(c.name)").font(Typo.headline)
                            Spacer()
                            Text(share, format: .percent.precision(.fractionLength(2)))
                                .font(.system(size: 20, weight: .semibold).monospacedDigit()).foregroundStyle(accent)
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.fill)
                                Capsule().fill(accent).frame(width: max(8, g.size.width * share * 40))
                            }
                        }
                        .frame(height: 6)
                        Text("\(c.lifetimeSpots) of \(c.indexSize.formatted()) spots. Long way to go, no rush.")
                            .font(Typo.secondary).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Sample numbers for now.").font(Typo.caption).foregroundStyle(.tertiary)
        }
    }
}

/// The stamp book: one stamp per area, earned with your first spot there.
struct StampBookCard: View {
    @EnvironmentObject var store: Store
    let filter: Experience?
    var body: some View {
        let stamps = store.stamps.filter { filter == nil || $0.experience == filter }
        PassportCard(title: "Stamp book", icon: "seal", accent: filter?.color ?? Theme.primary) {
            Text("First spot in a new area earns a stamp. \(stamps.count) so far.")
                .font(Typo.secondary).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(stamps) { st in
                        StampView(area: st.area, cityName: store.cities.first { $0.id == st.city }?.name ?? "",
                                  date: st.date, experience: st.experience, size: 104)
                    }
                }
                .padding(.vertical, 8).padding(.horizontal, 2)
            }
            .scrollClipDisabled()
        }
    }
}

struct TasteCard: View {
    let accent: Color
    let filter: Experience?
    private var rows: [(String, Int)] {
        switch filter {
        case .coffee: [("Specialty coffee", 9), ("Bakery café", 5), ("Roastery", 3), ("Kopitiam", 2)]
        case .bar: [("Cocktails", 6), ("Craft beer", 2), ("Wine", 2)]
        default: [("Italian", 11), ("Hawker", 9), ("Indian", 7), ("Japanese", 6), ("Peranakan", 3)]
        }
    }
    var body: some View {
        PassportCard(title: "What you crave", icon: "fork.knife", accent: accent) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Can't stop ordering").font(Typo.secondary).foregroundStyle(.secondary)
                Text(rows[0].0).font(Typo.title)
            }
            Chart(rows, id: \.0) { r in
                BarMark(x: .value("Visits", r.1), y: .value("Cuisine", r.0))
                    .foregroundStyle(r.0 == rows[0].0 ? accent : accent.opacity(0.35))
                    .cornerRadius(6)
                    .annotation(position: .trailing) {
                        Text("\(r.1)").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: 15)) } }
            .frame(height: CGFloat(rows.count) * 34)
        }
    }
}

struct RhythmCard: View {
    let accent: Color
    let filter: Experience?
    private let days: [(String, Int)] = [("M", 4), ("T", 6), ("W", 5), ("T", 8), ("F", 13), ("S", 16), ("S", 11)]
    private var favourite: String {
        switch filter { case .coffee: "Morning"; case .bar: "After work"; default: "Dinner" }
    }
    var body: some View {
        PassportCard(title: "When you eat", icon: "clock", accent: accent) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Peak hunger").font(Typo.secondary).foregroundStyle(.secondary)
                    Text(favourite).font(Typo.title)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Busiest day").font(Typo.secondary).foregroundStyle(.secondary)
                    Text("Saturday").font(Typo.title)
                }
            }
            Chart(Array(days.enumerated()), id: \.offset) { i, d in
                BarMark(x: .value("Day", "\(i)"), y: .value("Visits", d.1), width: .ratio(0.6))
                    .foregroundStyle(i == 5 ? accent : accent.opacity(0.3))
                    .cornerRadius(5)
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { v in
                    AxisValueLabel {
                        if let s = v.as(String.self), let i = Int(s) { Text(days[i].0).font(.system(size: 13)) }
                    }
                }
            }
            .frame(height: 120)
        }
    }
}

struct MiniStat: View {
    let icon: String
    let value: String
    let unit: String
    let title: String
    let detail: String
    let accent: Color
    var body: some View {
        CardBox(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(accent)
                Text(title).font(Typo.secondary).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).font(Typo.stat)
                    Text(unit).font(Typo.secondary).foregroundStyle(.secondary)
                }
                Text(detail).font(Typo.secondary).lineLimit(1)
            }
        }
    }
}

struct ScoresCard: View {
    let accent: Color
    private let counts: [Rating: Int] = [.never: 2, .meh: 6, .solid: 17, .goBack: 31, .obsessed: 12]
    var body: some View {
        PassportCard(title: "What kind of critic are you?", icon: "face.smiling", accent: accent) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Rating.allCases) { r in
                    let n = counts[r] ?? 0
                    VStack(spacing: 6) {
                        Text("\(n)").font(.system(size: 15, weight: .semibold).monospacedDigit())
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(r == .goBack ? accent : accent.opacity(0.3))
                            .frame(height: CGFloat(n) * 3.2 + 8)
                        Text(r.emoji).font(.system(size: 22))
                        Text(r.short).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Generous, but not a pushover. Only 12 spots made you Obsessed.").font(Typo.secondary).foregroundStyle(.secondary)
        }
    }
}

struct RecordsCard: View {
    let accent: Color
    var body: some View {
        PassportCard(title: "Personal bests", icon: "trophy", accent: accent) {
            VStack(spacing: 0) {
                RecordRow(title: "Busiest month", value: "October", detail: "14 visits. Legend.")
                Divider().padding(.vertical, 10)
                RecordRow(title: "Rough patch", value: "February", detail: "Average 6.9. Oof.")
                Divider().padding(.vertical, 10)
                RecordRow(title: "Longest streak", value: "6 weeks", detail: "Somewhere new every week")
                Divider().padding(.vertical, 10)
                RecordRow(title: "Most obsessed with", value: "Kiln", detail: "🤤 three visits running")
            }
        }
    }
}

struct RecordRow: View {
    let title: String
    let value: String
    let detail: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Typo.body)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.system(size: 17, weight: .semibold).monospacedDigit())
                Text(detail).font(Typo.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct PeopleCard: View {
    @EnvironmentObject var store: Store
    var body: some View {
        PassportCard(title: "People", icon: "person.2", accent: Theme.primary) {
            HStack(spacing: 14) {
                Avatar(friend: store.friends[1], size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Partner in crime").font(Typo.secondary).foregroundStyle(.secondary)
                    Text("Arjun").font(Typo.title)
                    Text("17 meals together").font(Typo.secondary)
                }
                Spacer()
            }
            Text("You flew solo 22 times, mostly for coffee.").font(Typo.secondary).foregroundStyle(.secondary)
        }
    }
}
