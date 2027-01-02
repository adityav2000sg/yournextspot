import SwiftUI

// MARK: - "27 in 2027": the year's challenge
// 27 new places in 2027, 28 in 2028: the number is the year's, the same for everyone, and nobody picks or changes it.
// One card, earned at the number, and nothing smaller on the way: no bar, no levels, no streak. It only counts up. A place counts once, in the year of your first ever visit.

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
        #if DEBUG
        // -demo -goalCount 11: as if it were 2027, with 11 new places.
        if AppConfig.demo, demoCount != nil { return firstYear }
        #endif
        return gregorian(calendar).component(.year, from: now)
    }
    /// Visits keep their day as "2027-03-14", so years are counted the same way whatever calendar the phone is on.
    private static func gregorian(_ c: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = c.timeZone
        return g
    }

    /// The year Home shows: the one you're in (the last week of December included), else the one about to start.
    static var showing: Int? { goal(current()) != nil ? current() : open() }

    #if DEBUG
    static let demoCount = Launch.value("-goalCount").flatMap(Int.init)
    @MainActor static var demoHad: [Visit]?
    #endif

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
    func newSpots(in year: Int) -> [Visit] {
        #if DEBUG
        // The demo's own places, and any logged since it opened.
        if AppConfig.demo, let n = YearGoal.demoCount {
            let now = firstVisits, had = YearGoal.demoHad ?? now
            YearGoal.demoHad = had
            let ids = Set(had.map(\.id))
            // The demo hasn't 27 places, so they go round again.
            let made: [Visit] = had.isEmpty ? [] : (0..<n).map { i in
                let v = had[i % had.count]
                return i < had.count ? v : Visit(id: "goal-\(i)", place: v.place, visitDate: v.visitDate, moment: "", rating: v.rating, vibes: [], answers: [:], note: "", with: [], day: v.day)
            }
            return made + now.filter { !ids.contains($0.id) }
        }
        #endif
        return YearGoal.spots(firstVisits, in: year)
    }
}

/// "27 in 2027". The year goes in as text, so it never reads "2,027".
@MainActor private func goalName(_ goal: Int, _ year: Int) -> String { String(localized: "goal.year", defaultValue: "\(goal) in \(String(year))", comment: "27 in 2027: places to try in a year, not in a city.") }

/// The day the card was earned: the day of the visit that made the number.
@MainActor private func earnedOn(_ spots: [Visit], _ goal: Int) -> String? {
    guard goal > 0, spots.count >= goal else { return nil }
    return spots[goal - 1].visitDate.formatted(.dateTime.day().month(.wide))
}

/// What it takes, in a line: how many to go, or the day it was earned.
@MainActor private func goalNext(_ spots: [Visit], _ goal: Int) -> String {
    if let day = earnedOn(spots, goal) { return String(localized: "You earned this card on \(day).") }
    if spots.isEmpty { return String(localized: "Go to \(goal) new places and this card is yours.") }
    return String(localized: "\(goal - spots.count) more new places and this card is yours.")
}

/// The year's card, laid out like the Chili card (MetalCard) in its own wine and gold. Your name goes on it once it's yours.
struct YearCard: View {
    let year: Int, goal: Int
    /// Nil until it's earned.
    var name: String?
    private static let finish = CardFinish(top: Ember.bandB, base: Ember.bandA, glow: Ember.honey, ink: Ember.paper, sub: Ember.paper)

    var body: some View {
        Color.clear
            .aspectRatio(MetalCard.ratio, contentMode: .fit)
            .overlay { GeometryReader { g in face(g.size.width / MetalCard.size.width).frame(width: g.size.width, height: g.size.height) } }
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
            .accessibilityHidden(true)
    }

    private func face(_ k: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: MetalCard.corner * k, style: .continuous)
        return ZStack {
            if UIImage(named: "Card-year") != nil { CrispImage(name: "Card-year") } else { Self.finish.background(endRadius: 260) }
            CardPrint(finish: Self.finish, title: goalName(goal, year), corner: "", name: name ?? "", k: k, titleSize: 56, nameSize: 24)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.11), lineWidth: 1))
    }
}

// MARK: - Home: the card, and how many

struct YearGoalCard: View {
    var onOpen: (Int) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var session = Session.shared
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if let year = YearGoal.showing, let goal = YearGoal.goal(year) { row(year, goal) }
    }

    private func row(_ year: Int, _ goal: Int) -> some View {
        let spots = store.newSpots(in: year)
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
        return Button { onOpen(year) } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    // The card has its own name on it: this says what's counted.
                    Text("New places in \(String(year))").typo(.section).foregroundStyle(Ember.ink)
                    Spacer(minLength: 4)
                    EmberChevron()
                }
                layout {
                    YearCard(year: year, goal: goal, name: earnedOn(spots, goal) == nil ? nil : session.user?.displayName ?? "")
                        .frame(width: 150)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(spots.count, format: .number).typo(.hero).monospacedDigit().contentTransition(.numericText())
                        Text("of \(goal)").typo(.section)
                        Text(goalNext(spots, goal)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).padding(.top, 12)
                        if spots.isEmpty, year > YearGoal.current() {
                            Text("Starts 1 January").font(.system(.subheadline)).foregroundStyle(Ember.ink2).padding(.top, 4)
                        }
                    }
                    .foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the challenge")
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
                VStack(alignment: .leading, spacing: 0) {
                    YearCard(year: year, goal: goal, name: earnedOn(spots, goal) == nil ? nil : session.user?.displayName ?? "")
                        .frame(width: 240).frame(maxWidth: .infinity)
                    Text("\(spots.count) of \(goal)").typo(.hero).monospacedDigit().foregroundStyle(Ember.ink)
                        .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 32).accessibilityAddTraits(.isHeader)
                    Text(goalNext(spots, goal)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).padding(.top, 8)
                        .fixedSize(horizontal: false, vertical: true)
                    if spots.isEmpty, year > YearGoal.current() {
                        Text("Starts 1 January").font(.system(.subheadline)).foregroundStyle(Ember.ink2).padding(.top, 4)
                    }
                    Text("A place counts once, the first time you ever go.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).padding(.top, 4)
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
            // Nothing to share before the first one.
            if !spots.isEmpty {
                VStack(spacing: 0) {
                    EmberButton(title: String(localized: "Share it"), icon: "square.and.arrow.up") { sharing = true }
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                }
                .bottomGround()
            }
        }
        .sheet(isPresented: $sharing) { YearGoalShare(year: year).environmentObject(session) }
    }

    private func tiles(_ spots: [Visit]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: String(localized: "So far"), count: "\(spots.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                ForEach(Array(spots.enumerated()), id: \.element.id) { i, v in
                    NavigationLink(value: Route.place(v.place)) {
                        VisitTile(visit: v, from: 0.4, corner: Corner.tile, mark: false) { pictured in
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(i + 1)").typo(.group).monospacedDigit()
                                Text(v.place.name).scaledFont(15, .semibold, cap: 1.4).lineLimit(4).minimumScaleFactor(0.87)
                            }
                            .foregroundStyle(pictured ? Color.white : Ember.ink)
                        }
                        .frame(height: 140)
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

/// On the Logged screen, the 27th new place brings the card itself, and your name comes onto it.
struct YearGoalMoment: View {
    let visit: Visit
    /// The rest of the screen has landed: the haptic comes after the verdict's own.
    let go: Bool
    @EnvironmentObject var store: Store
    @ObservedObject private var session = Session.shared
    /// Worked out once, so what you log next doesn't change what this visit did.
    @State private var hit: (count: Int, goal: Int, year: Int)?
    @State private var named = false

    private static func work(_ visit: Visit, _ store: Store) -> (count: Int, goal: Int, year: Int)? {
        let year = YearGoal.current()
        guard let goal = YearGoal.goal(year) else { return nil }
        let spots = store.newSpots(in: year)
        return spots.contains { $0.id == visit.id } ? (spots.count, goal, year) : nil
    }
    private func work() -> (count: Int, goal: Int, year: Int)? { Self.work(visit, store) }

    /// "9 of 27 new places in 2027", for a line on the Logged screen. Nil on the one that earns the card.
    static func line(_ visit: Visit, _ store: Store) -> String? {
        guard let h = work(visit, store), h.count != h.goal else { return nil }
        return h.count < h.goal ? String(localized: "\(h.count) of \(h.goal) new places in \(String(h.year))") : String(localized: "\(h.count) new places in \(String(h.year))")
    }

    var body: some View {
        Group {
            // Straight from the visits the first time: waiting for `hit`, nothing was here to appear, so it was never set.
            if let h = hit ?? work() {
                if h.count == h.goal { done(h) }
            }
        }
        .onAppear { if hit == nil { hit = work() } }
        .onChange(of: go) { _, now in
            guard now, let h = hit, h.count == h.goal else { return }
            Task { try? await Task.sleep(for: .milliseconds(500)); Haptics.unlocked(); withAnimation(Weight.settle) { named = true } }
        }
    }

    private func done(_ h: (count: Int, goal: Int, year: Int)) -> some View {
        VStack(spacing: 16) {
            YearCard(year: h.year, goal: h.goal, name: named ? session.user?.displayName ?? "" : nil).frame(width: 200)
            Text("You've been to \(h.goal) new places this year. This card is yours.").font(.system(.body, weight: .semibold))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
