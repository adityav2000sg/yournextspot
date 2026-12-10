import SwiftUI

/// "Your eating type", opened from Passport's card: the type, why, and the habits behind it, from your own visits.
struct EatingTypeView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var profiles = FriendProfiles.shared
    @State private var shown = false

    private var visits: [Visit] { store.visits }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let a = types.current { ArchetypeFace(a: a, allFacts: true) }
                WalletPromo()
                why
                mix
                when
                goesFor
                company
                friendsTypes
            }
            .padding(.horizontal, 16).padding(.bottom, 32)
            .opacity(shown ? 1 : 0)
        }
        .background(Theme.ground)
        .navigationTitle("Your eating type")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            withAnimation(.easeOut(duration: 0.3)) { shown = true }
            await types.load()
            if WalletCard.shared.pass == nil { await WalletCard.shared.load() }
            await profiles.loadAll(store.friends)
        }
    }

    // MARK: Why

    @ViewBuilder private var why: some View {
        if let facts = types.current?.facts, !facts.isEmpty {
            section("Why you're this") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(facts, id: \.self) { f in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Theme.primary).frame(width: 6, height: 6)
                            Text(f).font(Typo.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Worked out from your own visits: the kinds of spot you go to, when you go, and how you rate them. It changes as you do.")
                        .font(Typo.caption).foregroundStyle(.secondary).padding(.top, 4)
                }
            }
        }
    }

    // MARK: Mix

    @ViewBuilder private var mix: some View {
        if !visits.isEmpty {
            let counts = Experience.allCases.map { e in (e, visits.filter { $0.place.experience == e }.count) }
            let total = max(1, visits.count)
            let cal = Calendar.current
            let months: [Date] = (0..<6).reversed().compactMap { cal.date(byAdding: .month, value: -$0, to: cal.startOfMonth(.now)) }
            let byMonth = months.map { m in Experience.allCases.map { e in visits.filter { cal.isDate($0.visitDate, equalTo: m, toGranularity: .month) && $0.place.experience == e }.count } }
            let top = max(1, byMonth.map { $0.reduce(0, +) }.max() ?? 1)
            section("Your mix") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        ForEach(counts, id: \.0) { e, n in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(n)").font(Typo.display(26)).foregroundStyle(e.color)
                                Text(e.name).font(Typo.caption).foregroundStyle(.secondary)
                                Text("\(Int((Double(n) / Double(total) * 100).rounded()))%").font(Typo.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if byMonth.joined().contains(where: { $0 > 0 }) {
                        HStack(alignment: .bottom, spacing: 10) {
                            ForEach(months.indices, id: \.self) { i in
                                VStack(spacing: 4) {
                                    VStack(spacing: 2) {
                                        ForEach(Array(Experience.allCases.enumerated().reversed()), id: \.offset) { j, e in
                                            if byMonth[i][j] > 0 {
                                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(e.color)
                                                    .frame(height: 90 * CGFloat(byMonth[i][j]) / CGFloat(top))
                                            }
                                        }
                                    }
                                    .frame(height: 92, alignment: .bottom)
                                    Text(months[i].formatted(.dateTime.month(.abbreviated))).font(.system(.caption2, weight: .medium)).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(months[i].formatted(.dateTime.month(.wide))): " + Experience.allCases.enumerated().map { "\(byMonth[i][$0.offset]) \($0.element.name.lowercased())" }.joined(separator: ", "))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: When

    private static let slots = ["Breakfast", "Lunch", "Afternoon", "Dinner", "Late"]
    private static func slot(_ moment: String) -> Int? {
        switch moment.lowercased() {
        case "breakfast", "brunch", "early morning", "morning": 0
        case "lunch", "midday": 1
        case "afternoon": 2
        case "dinner", "evening": 3
        case "late night": 4
        default: nil
        }
    }

    @ViewBuilder private var when: some View {
        let bySlot = Self.slots.indices.map { i in visits.filter { Self.slot($0.moment) == i }.count }
        if bySlot.contains(where: { $0 > 0 }) {
            let cal = Calendar.current
            // Monday first.
            let days = (0..<7).map { d in visits.filter { (cal.component(.weekday, from: $0.visitDate) + 5) % 7 == d }.count }
            let peakSlot = bySlot.indices.max { bySlot[$0] < bySlot[$1] } ?? 0
            let peakDay = days.indices.max { days[$0] < days[$1] } ?? 0
            let dayNames = cal.weekdaySymbols.indices.map { cal.weekdaySymbols[($0 + 1) % 7] }
            section("When you go") {
                VStack(alignment: .leading, spacing: 14) {
                    strip(Self.slots, bySlot, peak: peakSlot)
                    strip(cal.veryShortWeekdaySymbols.indices.map { cal.shortWeekdaySymbols[($0 + 1) % 7] }, days, peak: peakDay)
                    Text("Most often: \(Self.slots[peakSlot].lowercased()) on \(dayNames[peakDay])s.")
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                }
            }
        }
    }

    private func strip(_ labels: [String], _ counts: [Int], peak: Int) -> some View {
        let top = max(1, counts.max() ?? 1)
        return HStack(spacing: 6) {
            ForEach(labels.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.primary.opacity(counts[i] == 0 ? 0.08 : 0.2 + 0.8 * Double(counts[i]) / Double(top)))
                        .frame(height: 34)
                        .overlay(Text("\(counts[i])").font(.system(.caption, weight: .semibold)).foregroundStyle(i == peak ? Theme.onPrimary : Theme.ink))
                    Text(labels[i]).font(.system(.caption2, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(labels[i]): \(counts[i])")
            }
        }
    }

    // MARK: What you go for

    private func tally(_ keys: [String]) -> [(String, Int)] {
        let groups = Dictionary(grouping: keys.filter { !$0.isEmpty }, by: { $0 })
        return groups.map { ($0.key, $0.value.count) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    @ViewBuilder private var goesFor: some View {
        let cuisines = tally(visits.compactMap(\.place.realCuisine)).prefix(5)
        let areas = tally(visits.map { $0.place.areaName ?? $0.place.area }).prefix(5)
        let cities = tally(visits.map(\.place.city)).prefix(5)
        if !cuisines.isEmpty || !areas.isEmpty || !cities.isEmpty {
            section("What you go for") {
                VStack(alignment: .leading, spacing: 14) {
                    if !cuisines.isEmpty { ranked("Cuisines", Array(cuisines)) }
                    if !areas.isEmpty { ranked("Areas", Array(areas)) }
                    if cities.count > 1 { ranked("Cities", Array(cities)) }
                }
            }
        }
    }

    private func ranked(_ title: String, _ rows: [(String, Int)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Typo.caption.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(rows, id: \.0) { name, n in
                    Text("\(name) · \(n)").font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.ground, in: Capsule())
                }
            }
        }
    }

    // MARK: Who with

    @ViewBuilder private var company: some View {
        let solo = visits.filter { $0.with.isEmpty }.count
        let withPeople = visits.count - solo
        var counts: [String: (n: Int, last: Date)] = [:]
        let _ = visits.forEach { v in
            for n in Set(v.with) where !n.isEmpty {
                let c = counts[n] ?? (0, .distantPast)
                counts[n] = (c.n + 1, max(c.last, v.visitDate))
            }
        }
        // Same order as Passport's crew: most outings, then most recent, then name.
        let top = counts.sorted { $0.value.n != $1.value.n ? $0.value.n > $1.value.n : $0.value.last != $1.value.last ? $0.value.last > $1.value.last : $0.key < $1.key }.prefix(5)
        if !visits.isEmpty {
            section("Who with") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(withPeople) with people, \(solo) on your own").font(Typo.body).foregroundStyle(Theme.ink)
                    if !top.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(top.enumerated()), id: \.offset) { i, c in
                                if i > 0 { Divider() }
                                let tied = top.filter { $0.value.n == c.value.n }.count > 1
                                HStack {
                                    Avatar(friend: store.friends.first { $0.name == c.key } ?? Friend(id: c.key, name: c.key), size: 32)
                                    Text(c.key).font(Typo.body).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text("\(c.value.n)\(tied ? " (tied)" : "")").font(Typo.secondary).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Friends' types

    @ViewBuilder private var friendsTypes: some View {
        let typed = store.friends.compactMap { f in profiles.loaded[f.id]?.type.map { (f, $0) } }
        if !typed.isEmpty {
            section("Friends' types") {
                VStack(spacing: 0) {
                    ForEach(Array(typed.enumerated()), id: \.element.0.id) { i, pair in
                        if i > 0 { Divider() }
                        ZoomLink(value: Route.friend(pair.0)) {
                            HStack(spacing: 12) {
                                Avatar(friend: pair.0, size: 36)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pair.0.name).font(Typo.headline).foregroundStyle(Theme.ink)
                                    Text(pair.1.name).font(Typo.secondary).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: title)
            c().padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }
}

private extension Calendar {
    func startOfMonth(_ d: Date) -> Date { date(from: dateComponents([.year, .month], from: d)) ?? d }
}
