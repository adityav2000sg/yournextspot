import SwiftUI

// MARK: - "27 in 2027": the year's challenge
// 27 new places in 2027, 28 in 2028: the number is the year's, the same for everyone, and nobody picks or changes it.
// Never a streak: it only counts up, and nothing breaks or runs out. A place counts once, in the year of your first ever visit.

enum YearGoal {
    /// The first year with a challenge at all.
    static let firstYear = 2027

    /// How many new places a year asks for. Nil for the years before there was one.
    static func goal(_ year: Int) -> Int? { year >= firstYear ? year % 100 : nil }

    // MARK: Which year

    /// This year, or from 26 December the year ahead. Nil before the first one opens.
    static func open(on now: Date = .now, calendar: Calendar = .current) -> Int? {
        let c = gregorian(calendar).dateComponents([.year, .month, .day], from: now)
        guard let y = c.year, let m = c.month, let day = c.day else { return nil }
        let year = m == 12 && day >= 26 ? y + 1 : y
        return year >= firstYear ? year : nil
    }
    static func current(_ now: Date = .now, calendar: Calendar = .current) -> Int {
        gregorian(calendar).component(.year, from: now)
    }
    /// Visits keep their day as "2027-03-14", so years are counted the same way whatever calendar the phone is on.
    private static func gregorian(_ c: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = c.timeZone
        return g
    }

    /// The year Home shows: the one you're in (the last week of December included), else the one about to start.
    static var showing: Int? { goal(current()) != nil ? current() : open() }

    // MARK: The count

    /// Your first ever visit to each place, oldest first. A brand's outlets are one place, as everywhere in Chili.
    static func firsts(_ visits: [Visit]) -> [Visit] {
        var keys = Set<String>(), ids = Set<String>()
        return visits.map { (day: $0.day ?? Visit.dayKey($0.visitDate), visit: $0) }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.visit.visitDate < $1.visit.visitDate }
            .compactMap { e in
                let newID = ids.insert(e.visit.place.id).inserted, newKey = keys.insert(Outlet.key(e.visit.place)).inserted
                return newID && newKey ? e.visit : nil
            }
    }

    /// The places that count for a year, by the day it was where you were.
    static func spots(_ firsts: [Visit], in year: Int) -> [Visit] {
        firsts.filter { $0.year == year }
    }

    #if DEBUG
    /// -goalCheck: the counting rules, checked on made-up visits. Prints what failed, or that nothing did.
    static func selfCheck() {
        func p(_ n: String, id: String? = nil) -> Place { Place(id: id ?? n, name: n, experience: .restaurant, cuisine: "", area: "", lat: 0, lng: 0, city: "London", country: "GB") }
        func v(_ id: String, _ place: Place, _ day: String, at date: Date? = nil) -> Visit {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
            return Visit(id: id, place: place, visitDate: date ?? f.date(from: day + " 20:00")!, moment: "", rating: .solid, vibes: [], answers: [:], note: "", with: [], day: day)
        }
        func n(_ vs: [Visit], _ y: Int = 2027) -> Int { spots(firsts(vs), in: y).count }
        var failed: [String] = []
        func check(_ what: String, _ ok: Bool) { if !ok { failed.append(what) } }
        let a = v("1", p("Kiln"), "2027-02-01"), again = v("2", p("Kiln"), "2027-03-01"), old = v("3", p("Brat"), "2026-05-01"), back = v("4", p("Brat"), "2027-05-01")
        check("a new place counts", n([a]) == 1)
        check("a revisit doesn't", n([again, a]) == 1)
        check("first logged in 2026 doesn't", n([back, old, a]) == 1)
        check("and still counts for 2026", n([back, old, a], 2026) == 1)
        check("a deleted visit un-counts", n([old]) == 0)
        check("deleting the 2026 visit makes 2027's the first", n([back]) == 1)
        check("another outlet of the same place doesn't", n([a, v("5", p("Kiln (Soho)"), "2027-06-01")]) == 1)
        check("a renamed place is the same place", n([a, v("6", p("Kiln Thai", id: "Kiln"), "2027-06-01")]) == 1)
        // 23:30 on 31 December in Los Angeles is already 2027 in London: the day it was there is what counts.
        let nye = ISO8601DateFormatter().date(from: "2027-01-01T07:30:00Z")!
        check("New Year's Eve abroad stays in 2026", n([v("7", p("Den"), "2026-12-31", at: nye)]) == 0)
        let ny = ISO8601DateFormatter().date(from: "2026-12-31T16:30:00Z")!
        check("New Year's Day in Tokyo is 2027", n([v("8", p("Sushi"), "2027-01-01", at: ny)]) == 1)
        func on(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "T12:00:00Z")! }
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        check("closed on 25 December", open(on: on("2026-12-25"), calendar: utc) == nil)
        check("open on 26 December", open(on: on("2026-12-26"), calendar: utc) == 2027)
        check("next year is 2028", open(on: on("2028-01-01"), calendar: utc) == 2028)
        check("27 in 2027, 28 in 2028", goal(2027) == 27 && goal(2028) == 28)
        check("none in 2026", goal(2026) == nil)
        print(failed.isEmpty ? "goalCheck: all passed" : "goalCheck FAILED: " + failed.joined(separator: "; "))
    }
    #endif
}

extension Store {
    /// The places that count for a year's goal, oldest first.
    func newSpots(in year: Int) -> [Visit] { YearGoal.spots(firstVisits, in: year) }
}

/// "27 in 2027". The year goes in as text, so it never reads "2,027".
@MainActor private func goalName(_ goal: Int, _ year: Int) -> String { String(localized: "goal.year", defaultValue: "\(goal) in \(String(year))", comment: "27 in 2027: places to try in a year, not in a city.") }

/// How far along, as a filling ember bar.
private struct GoalBar: View {
    let count: Int, goal: Int
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Ember.wash)
                if count > 0 {
                    Capsule().fill(Ember.yes)
                        .frame(width: max(height, g.size.width * min(1, Double(count) / Double(max(goal, 1)))))
                }
            }
        }
        .frame(height: height)
        .animation(Weight.settle, value: count)
        .accessibilityHidden(true)
    }
}

/// What's next, in a line: when it starts, how many to go, or that it's done.
@MainActor private func goalNext(_ count: Int, _ goal: Int, _ year: Int) -> String {
    if year > YearGoal.current() { return String(localized: "Starts 1 January") }
    if count == 0 { return String(localized: "The next new place you log is number one") }
    if count < goal { return String(localized: "\(goal - count) to go") }
    return count == goal ? String(localized: "You did it") : String(localized: "\(count - goal) past \(goal)")
}

// MARK: - Home: one compact card

struct YearGoalCard: View {
    var onOpen: (Int) -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        if let year = YearGoal.showing, let goal = YearGoal.goal(year) { progress(year, goal) }
    }

    private func progress(_ year: Int, _ goal: Int) -> some View {
        let count = store.newSpots(in: year).count
        return Button { onOpen(year) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(count) of \(goal)").typo(.section).monospacedDigit().foregroundStyle(Ember.ink)
                        .contentTransition(.numericText())
                    Text("new spots in \(String(year))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    Spacer(minLength: 4)
                    EmberChevron()
                }
                GoalBar(count: count, goal: goal)
                Text(goalNext(count, goal, year)).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .goalSurface()
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the challenge")
    }

}

private extension View {
    func goalSurface() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .plate(Corner.shape(Corner.card))
            .contentShape(Rectangle())
    }
}

// MARK: - The goal page

struct YearGoalView: View {
    let year: Int
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var sharing = Launch.has("-goalShare")

    var body: some View {
        let spots = store.newSpots(in: year)
        let goal = YearGoal.goal(year) ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(spots.count) of \(goal)").typo(.hero).monospacedDigit().foregroundStyle(Ember.ember)
                        .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    GoalBar(count: spots.count, goal: goal, height: 10)
                    Text(goalNext(spots.count, goal, year)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text("A place counts once, the first time you ever go.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !spots.isEmpty { tiles(spots) }
                // The last week of December: next year's is open too.
                if let ahead = YearGoal.open(), ahead > year, let n = YearGoal.goal(ahead) {
                    NavigationLink(value: Route.yearGoal(ahead)) {
                        EmberRowLabel(icon: "calendar", title: goalName(n, ahead), subtitle: String(localized: "Starts 1 January"))
                    }
                    .buttonStyle(.row)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(goalName(goal, year))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                EmberButton(title: String(localized: "Share it"), icon: "square.and.arrow.up") { sharing = true }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .bottomGround()
        }
        .sheet(isPresented: $sharing) { YearGoalShare(year: year).environmentObject(session) }
    }

    private func tiles(_ spots: [Visit]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: String(localized: "So far"), count: "\(spots.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                ForEach(Array(spots.enumerated()), id: \.element.id) { i, v in
                    NavigationLink(value: Route.place(v.place)) {
                        ZStack(alignment: .bottomLeading) {
                            Color.clear.overlay(VisitPhoto(visit: v, corner: 0, words: 0.4)).clipped()
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(i + 1)").typo(.group).monospacedDigit()
                                Text(v.place.name).scaledFont(15, .semibold, cap: 1.4).lineLimit(4).minimumScaleFactor(0.87)
                            }
                            .foregroundStyle(.white).padding(12)
                        }
                        .frame(height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        .sameInBothModes()
                    }
                    .buttonStyle(.pressable)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Number \(i + 1), \(v.place.name)")
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

/// The story card and the share sheet. Your invite link goes with it when you're signed in.
struct YearGoalShare: View {
    let year: Int
    @EnvironmentObject var session: Session
    var body: some View {
        let goal = YearGoal.goal(year) ?? 0
        StoryShareSheet(url: session.user?.inviteUrl.flatMap(URL.init(string:)) ?? ShareLinks.appStore(.story),
                        text: String(localized: "\(goal) new restaurants, cafés and bars in \(String(year)). Who's in?"),
                        title: goalName(goal, year), goalYear: year)
            .presentationDragIndicator(.visible)
    }
}

// MARK: - After logging a new spot

/// "Spot 9 of 27" on the Logged screen. On the goal itself, a card that says so.
struct YearGoalMoment: View {
    let visit: Visit
    /// The rest of the screen has landed: the haptic comes after the verdict's own.
    let go: Bool
    @EnvironmentObject var store: Store
    /// Worked out once, so what you log next doesn't change what this visit did.
    @State private var hit: (count: Int, goal: Int, year: Int)?

    private func work() -> (count: Int, goal: Int, year: Int)? {
        let year = YearGoal.current()
        guard let goal = YearGoal.goal(year) else { return nil }
        let spots = store.newSpots(in: year)
        return spots.contains { $0.id == visit.id } ? (spots.count, goal, year) : nil
    }

    var body: some View {
        Group {
            // Straight from the visits the first time: waiting for `hit`, nothing was here to appear, so it was never set.
            if let h = hit ?? work() {
                if h.count == h.goal { done(h) } else {
                    Text(h.count < h.goal ? "Spot \(h.count) of \(h.goal)" : "Spot \(h.count), past \(h.goal)")
                        .font(.system(.subheadline)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { if hit == nil { hit = work() } }
        .onChange(of: go) { _, now in
            guard now, let h = hit, h.count == h.goal else { return }
            Task { try? await Task.sleep(for: .milliseconds(500)); Haptics.unlocked() }
        }
    }

    private func done(_ h: (count: Int, goal: Int, year: Int)) -> some View {
        VStack(spacing: 12) {
            Text(goalName(h.goal, h.year)).typo(.title).multilineTextAlignment(.center)
            Text("You've been to \(h.goal) new places this year.").font(.system(.subheadline, weight: .medium)).opacity(0.85)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Ember.cream)
        .padding(20).frame(maxWidth: .infinity)
        .background(Ember.yes, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }
}
