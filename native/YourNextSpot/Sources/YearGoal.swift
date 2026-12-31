import SwiftUI

// MARK: - "40 in 2027": a goal for new places this year, at a number you pick
// A goal, not a streak: it only ever counts up, and nothing breaks or runs out. A place counts once, in the year of
// your first ever visit. Nobody is handed a number: it asks, and starts from how many you found the year before.

@MainActor
final class YearGoal: ObservableObject {
    static let shared = YearGoal()
    /// Bumped with every change, so cards and pages redraw.
    @Published private var changes = 0
    private let d = UserDefaults.standard

    /// The first year with a goal at all.
    nonisolated static let firstYear = 2027
    nonisolated static let range = 1...366

    // MARK: Which year

    /// This year, or from 26 December the year ahead. Nil before the first one opens.
    nonisolated static func open(on now: Date = .now, calendar: Calendar = .current) -> Int? {
        let c = gregorian(calendar).dateComponents([.year, .month, .day], from: now)
        guard let y = c.year, let m = c.month, let day = c.day else { return nil }
        let year = m == 12 && day >= 26 ? y + 1 : y
        return year >= firstYear ? year : nil
    }
    nonisolated static func current(_ now: Date = .now, calendar: Calendar = .current) -> Int {
        gregorian(calendar).component(.year, from: now)
    }
    /// Visits keep their day as "2027-03-14", so years are counted the same way whatever calendar the phone is on.
    nonisolated private static func gregorian(_ c: Calendar) -> Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = c.timeZone
        return g
    }

    /// The year Home shows: the one you're in while it has a goal (the last week of December included), else the open one.
    var showing: Int? {
        let now = Self.current()
        return goal(now) != nil ? now : Self.open()
    }

    /// Where the picker starts: as many as you found the year before, or one a month when that was next to nothing.
    nonisolated static func start(found: Int) -> Int { found < 5 ? 12 : min(found, range.upperBound) }

    // MARK: The goal, kept per account and year on this phone

    private var account: String { Store.shared.owner ?? "local" }
    private func key(_ year: Int, _ who: String) -> String { "yeargoal.\(who).\(year)" }
    private func noKey(_ year: Int) -> String { "yeargoal.no.\(account).\(year)" }

    func goal(_ year: Int) -> Int? {
        if AppConfig.demo, let n = Launch.value("-goal").flatMap(Int.init), demoGoals[year] == nil { return n }
        if AppConfig.demo { return demoGoals[year].flatMap { $0 > 0 ? $0 : nil } }
        // Set before signing in: it's this account's from then on.
        if account != "local", d.object(forKey: key(year, account)) == nil, let early = d.object(forKey: key(year, "local")) as? Int {
            d.set(early, forKey: key(year, account))
            d.removeObject(forKey: key(year, "local"))
        }
        let n = d.integer(forKey: key(year, account))
        return n > 0 ? n : nil
    }
    /// Demo goals live for one launch. 0: taken off.
    private var demoGoals: [Int: Int] = [:]

    func set(_ n: Int?, for year: Int) {
        let n = n.map { min(max($0, Self.range.lowerBound), Self.range.upperBound) }
        if AppConfig.demo { demoGoals[year] = n ?? 0 }
        else if let n { d.set(n, forKey: key(year, account)) }
        else {
            d.removeObject(forKey: key(year, account))
            // Taken off on purpose: Home doesn't ask again this year.
            d.set(true, forKey: noKey(year))
        }
        changes += 1
    }

    /// By year, for the account (Kept.swift): the number, or "no" once it's been turned down or taken off.
    var kept: [Int: String] {
        guard account != "local", !AppConfig.demo else { return [:] }
        var out: [Int: String] = [:]
        for y in Self.firstYear...max(Self.firstYear, Self.current() + 1) {
            if let n = goal(y) { out[y] = "\(n)" } else if dismissed(y) { out[y] = "no" }
        }
        return out
    }
    func take(_ v: String, for year: Int) -> Bool {
        guard account != "local", !AppConfig.demo, year >= Self.firstYear else { return false }
        if v == "no" {
            d.removeObject(forKey: key(year, account)); d.set(true, forKey: noKey(year))
        } else {
            guard let n = Int(v), Self.range.contains(n) else { return false }
            d.set(n, forKey: key(year, account))
        }
        changes += 1
        return true
    }

    func dismissed(_ year: Int) -> Bool { d.bool(forKey: noKey(year)) }
    func dismiss(_ year: Int) {
        d.set(true, forKey: noKey(year))
        changes += 1
    }

    /// The account was deleted: its goals go too.
    static func forget(_ account: String) {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("yeargoal.\(account).") || k.hasPrefix("yeargoal.no.\(account).") {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    // MARK: The count

    /// Your first ever visit to each place, oldest first. A brand's outlets are one place, as everywhere in Chili.
    nonisolated static func firsts(_ visits: [Visit]) -> [Visit] {
        var keys = Set<String>(), ids = Set<String>()
        return visits.map { (day: $0.day ?? Visit.dayKey($0.visitDate), visit: $0) }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.visit.visitDate < $1.visit.visitDate }
            .compactMap { e in
                let newID = ids.insert(e.visit.place.id).inserted, newKey = keys.insert(Outlet.key(e.visit.place)).inserted
                return newID && newKey ? e.visit : nil
            }
    }

    /// The places that count for a year, by the day it was where you were.
    nonisolated static func spots(_ firsts: [Visit], in year: Int) -> [Visit] {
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
        check("starts from last year's count", start(found: 31) == 31 && start(found: 400) == 366)
        check("or one a month", start(found: 0) == 12 && start(found: 4) == 12)
        print(failed.isEmpty ? "goalCheck: all passed" : "goalCheck FAILED: " + failed.joined(separator: "; "))
    }
    #endif
}

extension Store {
    /// The places that count for a year's goal, oldest first.
    func newSpots(in year: Int) -> [Visit] { YearGoal.spots(firstVisits, in: year) }
}

/// "40 in 2027". The year goes in as text, so it never reads "2,027".
@MainActor private func goalName(_ goal: Int, _ year: Int) -> String { String(localized: "goal.year", defaultValue: "\(goal) in \(String(year))", comment: "40 in 2027: places to try in a year, not in a city.") }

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
    return count == goal ? String(localized: "You did it") : String(localized: "\(count - goal) past your goal")
}

// MARK: - Home: one compact card

struct YearGoalCard: View {
    var onOpen: (Int) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var goals = YearGoal.shared
    @State private var picking = false

    var body: some View {
        if let year = goals.showing {
            if let goal = goals.goal(year) {
                progress(year, goal)
            } else if AppNews.shared.hadChili || AppConfig.demo, !goals.dismissed(year) {
                // Never in someone's first session: they've only just got here.
                ask(year)
            }
        }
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
        .accessibilityHint("Opens your goal")
    }

    /// A question, never a number of ours: the one you pick is the whole point of it.
    private func ask(_ year: Int) -> some View {
        let found = store.newSpots(in: year - 1).count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("How many new spots in \(String(year))?").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    if found >= 5 { Text("You found \(found) in \(String(year - 1)).").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                no(year).padding(.top, -12).padding(.trailing, -12)   // design-ok: the X lines up with the edge, not its tap area
            }
            EmberButton(title: String(localized: "Pick a number")) { picking = true }
        }
        .goalSurface()
        .sheetClearOfPull(isPresented: $picking) { YearGoalSheet(year: year) }
    }

    private func no(_ year: Int) -> some View {
        Button { withAnimation(Weight.fade) { goals.dismiss(year) } } label: {
            Image(systemName: "xmark").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Not this year")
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
    @ObservedObject private var goals = YearGoal.shared
    @State private var changing = Launch.has("-goalSet")
    @State private var sharing = Launch.has("-goalShare")
    @State private var next: Int?

    var body: some View {
        let spots = store.newSpots(in: year)
        let goal = goals.goal(year)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    if let goal {
                        Text("\(spots.count) of \(goal)").typo(.hero).monospacedDigit().foregroundStyle(Ember.ember)
                            .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                        GoalBar(count: spots.count, goal: goal, height: 10)
                        Text(goalNext(spots.count, goal, year)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    } else {
                        Text("How many new spots in \(String(year))?").typo(.large).foregroundStyle(Ember.ink)
                            .padding(.top, 24).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        EmberButton(title: String(localized: "Pick a number")) { changing = true }
                    }
                    Text("A place counts once, the first time you ever go.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !spots.isEmpty { tiles(spots) }
                // The last week of December: next year's is open too.
                if let ahead = YearGoal.open(), ahead > year {
                    Button { next = ahead } label: {
                        EmberRowLabel(icon: "calendar", title: goals.goal(ahead).map { goalName($0, ahead) } ?? String(localized: "New spots in \(String(ahead))"), subtitle: String(localized: "Starts 1 January"))
                    }
                    .buttonStyle(.row)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(goal.map { goalName($0, year) } ?? String(localized: "New spots in \(String(year))"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
        .toolbar {
            if goal != nil { ToolbarItem(placement: .topBarTrailing) { Button("Change") { changing = true }.tint(Ember.link) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if goal != nil {
                VStack(spacing: 0) {
                    EmberButton(title: String(localized: "Share it"), icon: "square.and.arrow.up") { sharing = true }
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                }
                .bottomGround()
            }
        }
        .sheet(isPresented: $changing) { YearGoalSheet(year: year) }
        .sheet(item: Binding(get: { next.map(YearRef.init) }, set: { next = $0?.id })) { YearGoalSheet(year: $0.id) }
        .sheet(isPresented: $sharing) { YearGoalShare(year: year).environmentObject(session) }
    }

    private struct YearRef: Identifiable { let id: Int }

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
        let goal = YearGoal.shared.goal(year) ?? 12
        StoryShareSheet(url: session.user?.inviteUrl.flatMap(URL.init(string:)) ?? ShareLinks.appStore(.story),
                        text: String(localized: "\(goal) new restaurants, cafés and bars in \(String(year)). Who's in?"),
                        title: goalName(goal, year), goalYear: year)
            .presentationDragIndicator(.visible)
    }
}

// MARK: - Pick a number

struct YearGoalSheet: View {
    let year: Int
    @ObservedObject private var goals = YearGoal.shared
    @Environment(\.dismiss) private var dismiss
    /// How many you found the year before.
    private let found: Int
    @State private var typed: String
    /// The number that was there when you tapped it, back if you type nothing.
    @State private var was = ""
    @State private var tall: CGFloat = 360
    @FocusState private var typing: Bool

    init(year: Int) {
        self.year = year
        found = Store.shared.newSpots(in: year - 1).count
        _typed = State(initialValue: "\(YearGoal.shared.goal(year) ?? YearGoal.start(found: found))")
    }

    private var picked: Int? { Int(typed).flatMap { YearGoal.range.contains($0) ? $0 : nil } }
    private var options: [(n: Int, name: String)] {
        let paces = [(n: 12, name: String(localized: "One a month")), (n: 24, name: String(localized: "Two a month")), (n: 36, name: String(localized: "Three a month")),
                     (n: 52, name: String(localized: "One a week")), (n: 104, name: String(localized: "Two a week"))]
        guard found >= 5 else { return [paces[0], paces[1], paces[3]] }
        // The same again, then the next two up from it.
        let up = paces.filter { $0.n > found }.prefix(2)
        return [(n: min(found, YearGoal.range.upperBound), name: String(localized: "Same again"))] + up
    }
    private var pace: String {
        guard let n = picked else { return String(localized: "Anything from 1 to 366.") }
        if found >= 5, n == found { return String(localized: "As many as you found in \(String(year - 1)).") }
        if n < 12 { return String(localized: "Less than one a month.") }
        if n >= 330 { return String(localized: "Nearly one a day.") }
        return n < 52 ? String(localized: "About \(Int((Double(n) / 12).rounded())) a month.") : String(localized: "About \(Int((Double(n) / 52).rounded())) a week.")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            nudge("minus", String(localized: "One fewer"), -1)
                            TextField("Your number", text: $typed, prompt: Text(verbatim: was))
                                .accessibilityLabel("Your number")
                                .typo(.poster).monospacedDigit().foregroundStyle(Ember.ember).tint(Ember.ember)
                                .multilineTextAlignment(.center).keyboardType(.numberPad).focused($typing)
                                .minimumScaleFactor(0.5).frame(maxWidth: .infinity)
                                .onChange(of: typed) { _, t in
                                    let digits = String(t.figures.filter(\.isNumber).prefix(3))
                                    if digits != t { typed = digits }
                                }
                                // Tapping it starts afresh: the cursor lands between two digits otherwise, and 12 became 512.
                                .onChange(of: typing) { _, on in
                                    if on { was = typed; typed = "" } else if typed.isEmpty { typed = was }
                                }
                            nudge("plus", String(localized: "One more"), 1)
                        }
                        Text(pace).font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 0) {
                        ForEach(Array(options.enumerated()), id: \.element.n) { i, o in option(o.n, o.name).lineBelow(i < options.count - 1) }
                    }
                    if goals.goal(year) != nil {
                        TextLink(title: String(localized: "Take the goal off"), chevron: false) { goals.set(nil, for: year); dismiss() }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 24)
                .readableColumn()
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { tall = $0 }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("New spots in \(String(year))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    EmberButton(title: picked.map { String(localized: "Go for \($0)") } ?? String(localized: "Pick a number")) {
                        if let n = picked { withAnimation(Weight.settle) { goals.set(n, for: year) }; dismiss() }
                    }
                    .disabled(picked == nil)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                }
                .bottomGround()
            }
        }
        .asTallAs(tall)
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func nudge(_ icon: String, _ label: String, _ by: Int) -> some View {
        let next = (Int(typed.isEmpty ? was : typed) ?? 0) + by
        return Button { typing = false; typed = "\(next)" } label: {
            Image(systemName: icon).scaledFont(20, .semibold, cap: 1.3).foregroundStyle(Ember.ink)
                .frame(width: 52, height: 52).quiet(Circle()).contentShape(Circle())
        }
        .buttonStyle(.pressable).buttonRepeatBehavior(.enabled)
        .disabled(!YearGoal.range.contains(next)).accessibilityLabel(label)
    }

    private func option(_ n: Int, _ title: String) -> some View {
        let on = picked == n
        return Button { typing = false; typed = "\(n)" } label: {
            HStack(spacing: 8) {
                Text(title).font(.system(.body)).foregroundStyle(Ember.ink)
                Text(verbatim: "\(n)").font(.system(.subheadline)).monospacedDigit().foregroundStyle(Ember.ink2)
                Spacer(minLength: 8)
                if on { Image(systemName: "checkmark").scaledFont(17, .semibold, cap: 1.3).foregroundStyle(Ember.ember) }
            }
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - After logging a new spot

/// "Spot 9 of 27" on the Logged screen. On the goal itself, a card that catches the light, then "Go for 52?".
struct YearGoalMoment: View {
    let visit: Visit
    /// The rest of the screen has landed: the haptic comes after the verdict's own.
    let go: Bool
    @EnvironmentObject var store: Store
    @ObservedObject private var goals = YearGoal.shared
    /// Worked out once, so taking a bigger goal doesn't change what this visit did.
    @State private var hit: (count: Int, goal: Int, year: Int)?
    @State private var bigger: Int?

    private func work() -> (count: Int, goal: Int, year: Int)? {
        let year = YearGoal.current()
        guard let goal = goals.goal(year) else { return nil }
        let spots = store.newSpots(in: year)
        return spots.contains { $0.id == visit.id } ? (spots.count, goal, year) : nil
    }
    private func next(_ goal: Int) -> Int? { goal < 52 ? 52 : goal < 100 ? 100 : goal < 200 ? 200 : goal < 366 ? 366 : nil }

    var body: some View {
        Group {
            // Straight from the visits the first time: waiting for `hit`, nothing was here to appear, so it was never set.
            if let h = hit ?? work() {
                if h.count == h.goal { done(h) } else {
                    Text(h.count < h.goal ? "Spot \(h.count) of \(h.goal)" : "Spot \(h.count), past your goal of \(h.goal)")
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
            Text("You reached your goal of \(h.goal) new places this year.").font(.system(.subheadline, weight: .medium)).opacity(0.85)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let bigger {
                Text("Your goal is \(bigger) places").font(.system(.body, weight: .semibold)).frame(minHeight: 44)
            } else if let n = next(h.goal) {
                Button { goals.set(n, for: h.year); withAnimation(Weight.settle) { bigger = n } } label: {
                    Text("Go for \(n)?")
                }
                .buttonStyle(CreamButtonStyle())
            }
        }
        .foregroundStyle(Ember.cream)
        .padding(20).frame(maxWidth: .infinity)
        .background(Ember.yes, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }
}
