import SwiftUI
import Charts

// MARK: - Growth, for Chili's editors: GET /api/native/admin/growth
// People over time, who's active, where new people came from, who comes back, how many each person brings in,
// and what's crashing. Plus "Chili in numbers", a 1080 x 1350 picture for the founder story.

struct GrowthReport: Decodable {
    struct Day: Decodable, Identifiable {
        let day: String
        let users, newUsers, dau, wau, mau, visits, newVisits, friendships: Int
        let bySource: [String: Int]
        var id: String { day }
        var date: Date { GrowthReport.date(day) ?? .distantPast }

        init(day: String, users: Int, newUsers: Int, dau: Int, wau: Int, mau: Int, visits: Int, newVisits: Int, friendships: Int, bySource: [String: Int] = [:]) {
            self.day = day; self.users = users; self.newUsers = newUsers; self.dau = dau; self.wau = wau; self.mau = mau
            self.visits = visits; self.newVisits = newVisits; self.friendships = friendships; self.bySource = bySource
        }
        enum K: String, CodingKey { case day, users, newUsers, dau, wau, mau, visits, newVisits, friendships, bySource }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func n(_ k: K) -> Int { (try? c.decodeIfPresent(Int.self, forKey: k)) ?? 0 }
            day = try c.decode(String.self, forKey: .day)
            users = n(.users); newUsers = n(.newUsers); dau = n(.dau); wau = n(.wau); mau = n(.mau)
            visits = n(.visits); newVisits = n(.newVisits); friendships = n(.friendships)
            bySource = (try? c.decodeIfPresent([String: Int].self, forKey: .bySource)) ?? [:]
        }
    }
    struct Cohort: Decodable, Identifiable {
        let week: String
        let size: Int
        /// Share of the cohort seen again 1, 7 and 30 days after joining (0...1); nil until the whole week has had the time.
        let d1, d7, d30: Double?
        var id: String { week }
    }
    struct Diagnostic: Decodable, Identifiable {
        let signature: String
        let kind: String
        let count: Int
        let lastSeen: String?
        let appVersion: String?
        var id: String { kind + signature }
    }

    /// How many phones reached each screen of a setup flow in the last 30 days. Missing on older servers.
    struct Setup: Decodable, Identifiable {
        struct Step: Decodable, Identifiable { let step: String; let count: Int; var id: String { step } }
        let flow: String
        let steps: [Step]
        var id: String { flow }
    }

    /// Cards shared in one Monday-to-Sunday week. Missing on older servers.
    struct Shares: Decodable, Identifiable {
        let week: String
        /// `people` shared at least one card, `active` opened Chili that week.
        let people, active: Int
        let percent: Int?
        let sent, saved, alertOpened, alertSent: Int
        var id: String { week }
    }

    var shares: [Shares] = []
    var setup30d: [Setup] = []
    var generatedAt: String?
    var days: [Day]
    var cohorts: [Cohort]
    var kFactor30d: Double
    var sources30d: [String: Int]
    var diagnostics: [Diagnostic]

    enum K: String, CodingKey { case generatedAt, days, cohorts, kFactor30d, sources30d, diagnostics, setup30d, shares }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        generatedAt = try? c.decodeIfPresent(String.self, forKey: .generatedAt)
        days = (try? c.decodeIfPresent([Day].self, forKey: .days)) ?? []
        cohorts = (try? c.decodeIfPresent([Cohort].self, forKey: .cohorts)) ?? []
        kFactor30d = (try? c.decodeIfPresent(Double.self, forKey: .kFactor30d)) ?? 0
        sources30d = (try? c.decodeIfPresent([String: Int].self, forKey: .sources30d)) ?? [:]
        diagnostics = (try? c.decodeIfPresent([Diagnostic].self, forKey: .diagnostics)) ?? []
        setup30d = (try? c.decodeIfPresent([Setup].self, forKey: .setup30d)) ?? []
        shares = (try? c.decodeIfPresent([Shares].self, forKey: .shares)) ?? []
    }
    init(days: [Day], cohorts: [Cohort], kFactor30d: Double, sources30d: [String: Int], diagnostics: [Diagnostic]) {
        self.days = days; self.cohorts = cohorts; self.kFactor30d = kFactor30d; self.sources30d = sources30d; self.diagnostics = diagnostics
        generatedAt = ISO8601DateFormatter().string(from: .now)
    }

    var latest: Day? { days.last }
    /// New people in the last seven days on record.
    var newThisWeek: Int { days.suffix(7).reduce(0) { $0 + $1.newUsers } }
    var newVisitsThisWeek: Int { days.suffix(7).reduce(0) { $0 + $1.newVisits } }
    var firstDate: Date? { days.first?.date }
    /// Biggest first.
    var sources: [(name: String, count: Int)] {
        sources30d.map { (GrowthReport.sourceName($0.key), $0.value) }.filter { $0.count > 0 }.sorted { $0.count > $1.count }
    }

    static func sourceName(_ s: String) -> String {
        switch s {
        case "invite": "Invites"
        case "guest": "Guest links"
        case "list": "Shared lists"
        case "city": "City pages"
        case "hottakes": "Hot Takes"
        case "venue": "Venue stickers"
        case "showdown": "Showdown"
        case "clip": "App Clip"
        case "appstore": "App Store"
        case "other": "Other"
        case "unknown": "Not told"
        default: s.prefix(1).uppercased() + s.dropFirst()
        }
    }

    static func date(_ day: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Singapore")
        return f.date(from: day)
    }

    /// DEBUG screenshots: 90 days of believable numbers.
    static var demo: GrowthReport {
        let cal = Calendar(identifier: .gregorian)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        var users = 40, visits = 260, friends = 30
        var days: [Day] = []
        for i in 0..<90 {
            let d = cal.date(byAdding: .day, value: i - 89, to: .now) ?? .now
            let new = 3 + i / 6 + (i % 7 == 5 ? 9 : 0) + (i % 4)
            users += new; visits += new * 4 + i / 3; friends += new / 2 + 1
            let mau = Int(Double(users) * 0.46), wau = Int(Double(users) * 0.27), dau = Int(Double(users) * 0.11) + (i % 7 == 5 ? 12 : 0)
            days.append(Day(day: f.string(from: d), users: users, newUsers: new, dau: dau, wau: wau, mau: mau,
                            visits: visits, newVisits: new * 4 + i / 3, friendships: friends))
        }
        let cohorts: [Cohort] = (0..<8).map { w in
            let d = cal.date(byAdding: .day, value: -7 * (7 - w), to: .now) ?? .now
            let old = 7 - w
            return Cohort(week: f.string(from: d), size: 40 + w * 11, d1: old >= 1 ? 0.62 - Double(w) * 0.01 : nil,
                          d7: old >= 2 ? 0.41 + Double(w) * 0.01 : nil, d30: old >= 5 ? 0.24 + Double(w) * 0.01 : nil)
        }
        var out = GrowthReport(days: days, cohorts: cohorts, kFactor30d: 0.38,
                            sources30d: ["invite": 141, "appstore": 96, "list": 38, "hottakes": 27, "guest": 19, "clip": 8, "unknown": 22],
                            diagnostics: [
                                Diagnostic(signature: "EXC_BREAKPOINT · Store.flush() + 412", kind: "crash", count: 14, lastSeen: ISO8601DateFormatter().string(from: .now.addingTimeInterval(-7200)), appVersion: "1.3.2"),
                                Diagnostic(signature: "Main thread hang · PassportView.body", kind: "hang", count: 9, lastSeen: ISO8601DateFormatter().string(from: .now.addingTimeInterval(-86_400)), appVersion: "1.3.2"),
                                Diagnostic(signature: "Slow launch · 4.1 s", kind: "launch", count: 5, lastSeen: ISO8601DateFormatter().string(from: .now.addingTimeInterval(-3 * 86_400)), appVersion: "1.3.1"),
                            ])
        out.setup30d = [Setup(flow: "first-open", steps: zip(["opening", "places", "verdicts", "reveal", "keep", "done"], [400, 372, 341, 336, 330, 322]).map { .init(step: $0, count: $1) })]
        out.shares = cohorts.suffix(4).enumerated().map { i, c in
            Shares(week: c.week, people: 9 + i * 4, active: 96 + i * 14, percent: [9, 12, 14, 15][i], sent: 12 + i * 6, saved: 3 + i, alertOpened: i, alertSent: i / 2)
        }
        return out
    }
}

/// The admin screen's colours: Ember only, no blue or purple.
private enum GrowthInk {
    static let users = Ember.ember
    static let dau = Ember.ember
    static let wau = Theme.amber
    static let mau = Ember.wine
}

/// No. 0001: who holds it now, and a button to take it (GET and POST /admin/founder).
private struct FounderSection: View {
    struct Info: Decodable {
        struct Holder: Decodable { let you: Bool; let name: String?; let memberSince: Date?; let visits: Int? }
        let yourNo: Int?; let founder: Bool?; let holder: Holder?
    }
    @State private var info: Info?
    @State private var failed = false
    @State private var asking = false
    @State private var taking = false

    private static func no(_ n: Int?) -> String { n.map { String(format: "No. %04d", $0) } ?? "no number" }
    private var done: Bool { info?.founder == true && info?.holder?.you == true }
    private var line: String {
        guard let i = info else { return "" }
        if done { return "It's yours, with every invite reward." }
        guard let h = i.holder else { return "Nobody has it. You're \(Self.no(i.yourNo))." }
        if h.you { return "You have the number. Tap to mark your account as the founder's." }
        let since = h.memberSince.map { ", joined " + $0.formatted(.dateTime.day().month(.abbreviated).year()) } ?? ""
        return "Held by \(h.name ?? "someone with no name")\(since), \(h.visits ?? 0) visits. You're \(Self.no(i.yourNo))."
    }

    var body: some View {
        EmberSection(title: "No. 0001", footer: done ? "" : "Taking it makes you Chili's founder: No. 0001, the Host seal and every card finish. Whoever has the number now gets yours.") {
            if info != nil {
                VStack(alignment: .leading, spacing: 16) {
                    Text(line).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                    if !done { EmberButton(title: taking ? "Taking it…" : "Take No. 0001") { asking = true }.disabled(taking) }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if failed {
                LoadFailedRow(title: "Couldn't load who has it.") { await load() }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .task { await load() }
        .confirmationDialog("Take No. 0001? \(line)", isPresented: $asking, titleVisibility: .visible) {
            Button("Take No. 0001") { take() }
        }
    }

    private func load() async {
        guard !GrowthAdminView.demoData else { info = Info(yourNo: 7, founder: false, holder: nil); return }
        do { info = try await API.call("GET", "/admin/founder", as: Info.self); failed = false } catch { failed = info == nil }
    }

    private func take() {
        guard !taking, !GrowthAdminView.demoData else { return }
        taking = true
        Task {
            let _: API.Empty? = try? await API.call("POST", "/admin/founder")
            await load()
            await Session.shared.refresh()
            taking = false
            Store.shared.banner = done ? "You're No. 0001." : "That didn't work. Try again."
        }
    }
}

/// First Edition: type someone's friend code, see who it is, give it (GET, POST and DELETE /admin/editions).
private struct EditionsSection: View {
    struct Person: Decodable, Identifiable {
        let id: String; let name: String; let username: String?; let spots: Int; let has: Bool; let canTakeBack: Bool
        var detail: String { [username.map { "@" + $0 }, "\(spots) \(spots == 1 ? "spot" : "spots")"].compactMap { $0 }.joined(separator: " · ") }
    }
    struct Given: Decodable { let people: [Person] }
    struct One: Decodable { let person: Person }

    @State private var given: Given?
    @State private var failed = false
    @State private var who = ""
    @State private var problem: String?
    @State private var found: Person?
    @State private var asking = false
    @State private var takingBack: Person?
    @State private var busy = false

    var body: some View {
        EmberSection(title: "First Edition", footer: "They get the First Edition card, every invite reward and a year of Chili Pro. It shows from version 1.3.6. Nobody gets a message, so tell them yourself.") {
            if let given {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Friend code or @username", text: $who)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.search)
                        .font(.system(.body)).foregroundStyle(Ember.ink)
                        .frame(minHeight: 44)
                        .onSubmit { find() }
                    if let problem {
                        Text(problem).font(.system(.footnote)).foregroundStyle(Ember.ember).fixedSize(horizontal: false, vertical: true)
                    }
                    EmberButton(title: busy ? "One moment…" : "Find them") { find() }
                        .disabled(busy || who.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(given.people) { p in
                    EmberRowLabel(icon: "sparkles", title: p.name, subtitle: p.detail) {
                        if p.canTakeBack {
                            Button("Take back") { takingBack = p }.buttonStyle(.glass(height: 44)).disabled(busy)
                        }
                    }
                }
            } else if failed {
                LoadFailedRow(title: "Couldn't load who has one.") { await load() }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .task { await load() }
        .confirmationDialog(found.map { "\($0.name)\n\($0.detail)" } ?? "", isPresented: $asking, titleVisibility: .visible, presenting: found) { p in
            Button("Give \(p.name) First Edition") { give(p) }
        }
        .confirmationDialog(takingBack.map { "Take First Edition back from \($0.name)?" } ?? "", isPresented: Binding(get: { takingBack != nil }, set: { if !$0 { takingBack = nil } }), titleVisibility: .visible, presenting: takingBack) { p in
            Button("Take it back", role: .destructive) { takeBack(p) }
        }
    }

    private func load() async {
        guard !GrowthAdminView.demoData else {
            given = Given(people: [Person(id: "1", name: "Mei Tan", username: "mei.eats", spots: 24, has: true, canTakeBack: false),
                                   Person(id: "2", name: "Omar Haddad", username: nil, spots: 1, has: true, canTakeBack: true)])
            return
        }
        do { given = try await API.call("GET", "/admin/editions", as: Given.self); failed = false } catch { failed = given == nil }
    }

    /// One request at a time; what went wrong is said under the field.
    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy, !GrowthAdminView.demoData else { return }
        busy = true; problem = nil
        Task {
            do { try await work() } catch { problem = (error as? LocalizedError)?.errorDescription ?? "That didn't work. Try again." }
            busy = false
        }
    }

    private func find() {
        let typed = who.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        run {
            let p = try await API.call("POST", "/admin/editions/find", body: ["who": typed], as: One.self).person
            if p.has { problem = "\(p.name) already has one." } else { found = p; asking = true }
        }
    }

    private func give(_ p: Person) {
        run {
            _ = try await API.call("POST", "/admin/editions/\(p.id)", as: One.self)
            who = ""
            await load()
            Store.shared.banner = "\(p.name) has First Edition."
        }
    }

    private func takeBack(_ p: Person) {
        run {
            _ = try await API.call("DELETE", "/admin/editions/\(p.id)", as: API.Empty.self)
            await load()
        }
    }
}

struct GrowthAdminView: View {
    @State private var report: GrowthReport?
    @State private var failure: String?
    @State private var forbidden = false
    @State private var range = 90

    /// DEBUG `-growthAdmin` with `-demo`: sample numbers, no network.
    static var demoData: Bool {
        #if DEBUG
        return AppConfig.demo && Launch.has("-growthAdmin")
        #else
        return false
        #endif
    }

    private var shown: [GrowthReport.Day] {
        guard let r = report else { return [] }
        return range == 0 ? r.days : Array(r.days.suffix(range))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let r = report {
                    headline(r)
                    rangePicker
                    usersChart
                    activeChart
                    sources(r)
                    firstOpen(r)
                    shares(r)
                    retention(r)
                    viral(r)
                    crashes(r)
                    EditionsSection()
                    FounderSection()
                    EmberSection(title: "Chili in numbers", footer: "A 1080 × 1350 picture of the totals, for posts and the founder story.") {
                        Button { share(r) } label: {
                            EmberRowLabel(icon: "square.and.arrow.up", title: "Share Chili in numbers", subtitle: "People, spots, friendships and who's active")
                        }
                        .buttonStyle(.row)
                    }
                    if let at = r.generatedAt {
                        Text("Updated \(updated(at))").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                    }
                } else if let failure {
                    EmberRowGroup {
                        if forbidden {
                            EmberRowLabel(icon: "lock.fill", title: "Only Chili's editors can see this", subtitle: "Sign in with an editor account.") { EmptyView() }
                        } else {
                            LoadFailedRow(title: "Couldn't load the numbers.", subtitle: failure) { await load() }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .plate(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 48)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .animation(Weight.fade, value: report == nil)
        }
        .background(Theme.ground)
        .solidTopEdge()
        .navigationTitle("Growth")
        .navigationBarTitleDisplayMode(.inline)
        .pullToRefresh { await load() }
        .task { if report == nil { await load() } }
    }

    private func load() async {
        if Self.demoData { report = .demo; return }
        do {
            report = try await API.call("GET", "/admin/growth", as: GrowthReport.self)
            failure = nil
        } catch {
            if case APIError.server(let m) = error, m.localizedCaseInsensitiveContains("editor") || m.localizedCaseInsensitiveContains("admin") {
                forbidden = true
            }
            failure = (error as? LocalizedError)?.errorDescription ?? "Pull down to try again."
        }
    }

    // MARK: Pieces

    private func headline(_ r: GrowthReport) -> some View {
        let l = r.latest
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            tile((l?.users ?? 0).formatted(), "people", "+\(r.newThisWeek) this week")
            tile((l?.mau ?? 0).formatted(), "active this month", "\(l?.wau ?? 0) this week · \(l?.dau ?? 0) today")
            tile((l?.visits ?? 0).formatted(), "spots logged", "+\(r.newVisitsThisWeek) this week")
            tile((l?.friendships ?? 0).formatted(), "friendships", stickiness(l))
        }
    }

    private func stickiness(_ d: GrowthReport.Day?) -> String {
        guard let d, d.mau > 0 else { return "No one active yet" }
        return "\((Double(d.dau) / Double(d.mau)).formatted(.percent.precision(.fractionLength(0)))) DAU / MAU"
    }

    private func tile(_ value: String, _ label: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).typo(.title).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
            Text(sub).font(.system(.footnote)).foregroundStyle(Ember.ink2).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .plate(Corner.shape(Corner.card))
        .accessibilityElement(children: .combine)
    }

    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            Text("30 days").tag(30)
            Text("90 days").tag(90)
            Text("All").tag(0)
        }
        .pickerStyle(.segmented)
        .sensoryFeedback(.selection, trigger: range)
    }

    private func chartCard<C: View>(_ title: String, footer: String? = nil, @ViewBuilder _ chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            chart()
                .padding(16)
                .plate(Corner.shape(Corner.card))
            if let footer { Text(footer).font(.system(.footnote)).foregroundStyle(Ember.ink2) }
        }
    }

    private var usersChart: some View {
        chartCard("People over time") {
            Chart(shown) { d in
                AreaMark(x: .value("Day", d.date), y: .value("People", d.users))
                    .foregroundStyle(LinearGradient(colors: [GrowthInk.users.opacity(0.35), GrowthInk.users.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Day", d.date), y: .value("People", d.users))
                    .foregroundStyle(GrowthInk.users)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Ember.line); AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .chartYAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(Ember.line); AxisValueLabel() } }
            .frame(height: 200)
            .accessibilityLabel("People over time")
        }
    }

    private var activeChart: some View {
        chartCard("Active people", footer: "Opened Chili or logged a spot: that day, the 7 days to it, the 30 days to it.") {
            Chart {
                ForEach(shown) { d in
                    LineMark(x: .value("Day", d.date), y: .value("People", d.mau), series: .value("Kind", "MAU"))
                        .foregroundStyle(by: .value("Kind", "MAU"))
                    LineMark(x: .value("Day", d.date), y: .value("People", d.wau), series: .value("Kind", "WAU"))
                        .foregroundStyle(by: .value("Kind", "WAU"))
                    LineMark(x: .value("Day", d.date), y: .value("People", d.dau), series: .value("Kind", "DAU"))
                        .foregroundStyle(by: .value("Kind", "DAU"))
                }
                .lineStyle(StrokeStyle(lineWidth: 2.2))
                .interpolationMethod(.monotone)
            }
            .chartForegroundStyleScale(["DAU": GrowthInk.dau, "WAU": GrowthInk.wau, "MAU": GrowthInk.mau])
            .chartLegend(position: .top, alignment: .leading)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Ember.line); AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
            .chartYAxis { AxisMarks { _ in AxisGridLine().foregroundStyle(Ember.line); AxisValueLabel() } }
            .frame(height: 220)
        }
    }

    @ViewBuilder private func sources(_ r: GrowthReport) -> some View {
        let s = r.sources
        if !s.isEmpty {
            let total = max(1, s.reduce(0) { $0 + $1.count })
            chartCard("Where new people came from", footer: "Sign-ups in the last 30 days, by the link that first opened Chili.") {
                // Plain rows, not a chart: a chart put each name inside its bar's own band, on top of the bar above.
                let most = max(1, s.map(\.count).max() ?? 1)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(s, id: \.name) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(item.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text("\(item.count) · \((Double(item.count) / Double(total)).formatted(.percent.precision(.fractionLength(0))))")
                                    .font(.system(.footnote, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink2)
                            }
                            Capsule().fill(Ember.ember).frame(height: 8)
                                .scaleEffect(x: max(0.02, CGFloat(item.count) / CGFloat(most)), anchor: .leading)
                                .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// How many people share a card each week, newest first.
    @ViewBuilder private func shares(_ r: GrowthReport) -> some View {
        if !r.shares.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Who shares a card").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("Week of").gridColumnAlignment(.leading)
                        Text("People"); Text("Cards"); Text("Of active")
                    }
                    .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink2)
                    ForEach(r.shares.reversed()) { s in
                        GridRow {
                            Text(short(s.week)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                            Text(s.people.formatted()).font(.system(.subheadline, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink)
                            Text((s.sent + s.saved).formatted()).font(.system(.subheadline).monospacedDigit()).foregroundStyle(Ember.ink2)
                            cell(s.percent.map { Double($0) / 100 })
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .plate(Corner.shape(Corner.card))
                Text("People who sent or saved at least one card that week, Monday to Sunday, out of everyone who opened Chili. The weekly note over these weeks: \(r.shares.reduce(0) { $0 + $1.alertOpened }) opened, \(r.shares.reduce(0) { $0 + $1.alertSent }) shared.")
                    .font(.system(.footnote)).foregroundStyle(Ember.ink2)
            }
        }
    }

    @ViewBuilder private func retention(_ r: GrowthReport) -> some View {
        if !r.cohorts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Who comes back").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        Text("Week of").gridColumnAlignment(.leading)
                        Text("People"); Text("Day 1"); Text("Day 7"); Text("Day 30")
                    }
                    .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink2)
                    ForEach(r.cohorts.reversed()) { c in
                        GridRow {
                            Text(short(c.week)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                                .gridColumnAlignment(.leading)
                            Text("\(c.size)").font(.system(.subheadline).monospacedDigit()).foregroundStyle(Ember.ink2)
                            cell(c.d1); cell(c.d7); cell(c.d30)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .plate(Corner.shape(Corner.card))
                Text("Share of each week's sign-ups seen again after 1, 7 and 30 days. Blank until the whole week has had the time.")
                    .font(.system(.footnote)).foregroundStyle(Ember.ink2)
            }
        }
    }

    @ViewBuilder private func cell(_ v: Double?) -> some View {
        if let v {
            Text(v.formatted(.percent.precision(.fractionLength(0))))
                .font(.system(.subheadline, weight: .semibold).monospacedDigit())
                .foregroundStyle(v > 0.45 ? Color.white : Ember.ink)
                .frame(minWidth: 52, maxWidth: .infinity, minHeight: 32)
                .background(Ember.ember.opacity(0.12 + 0.8 * min(1, v)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Text("–").font(.system(.subheadline)).foregroundStyle(Ember.ink2).frame(minWidth: 52, maxWidth: .infinity, minHeight: 32)
                .accessibilityLabel("Not yet")
        }
    }

    /// Each screen of the first open, how many phones reached it, and the share lost since the one before.
    @ViewBuilder private func firstOpen(_ r: GrowthReport) -> some View {
        if let steps = r.setup30d.first(where: { $0.flow == "first-open" })?.steps.filter({ $0.count > 0 }), let top = steps.map(\.count).max(), top > 0 {
            chartCard("First open", footer: "Phones that reached each screen in 30 days, counted once each and never tied to a person. Someone who skips naming places, or already has an account, jumps ahead.") {
                VStack(spacing: 16) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { i, s in
                        let before = i > 0 ? steps[i - 1].count : 0
                        let lost = before > 0 ? max(0, 1 - Double(s.count) / Double(before)) : 0
                        VStack(spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(Self.screenName(s.step)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                Spacer(minLength: 8)
                                if i > 0, before > 0 {
                                    Text(lost > 0 ? "\(lost.formatted(.percent.precision(.fractionLength(0)))) lost" : "None lost")
                                        .font(.system(.footnote)).foregroundStyle(lost >= 0.1 ? Ember.ember : Ember.ink2)
                                }
                                Text(s.count.formatted()).font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Ember.ink.opacity(0.08))
                                    Capsule().fill(Ember.ember).frame(width: g.size.width * Double(s.count) / Double(top))
                                }
                            }
                            .frame(height: 6)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
    private static func screenName(_ s: String) -> String {
        switch s {
        case "opening": "Opening"
        case "places": "Name three places"
        case "verdicts": "Verdicts"
        case "reveal": "First card"
        case "picks": "Places to try"
        case "keep": "Account"
        case "username": "Username"
        case "share": "Add friends"
        case "shared": "Invited someone"
        case "alerts": "Alerts"
        case "friends": "Their friend's places"
        case "done": "Reached Home"
        default: s
        }
    }

    private func viral(_ r: GrowthReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Viral factor").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(r.kFactor30d.formatted(.number.precision(.fractionLength(2))))
                    .typo(.hero).foregroundStyle(Ember.ember)
                VStack(alignment: .leading, spacing: 4) {
                    Text(kLine(r.kFactor30d)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text("People who joined through someone's invite, list, guest link, Hot Takes, Showdown or App Clip in 30 days, per person active this month.")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .plate(Corner.shape(Corner.card))
            .accessibilityElement(children: .combine)
        }
    }

    private func kLine(_ k: Double) -> String {
        if k >= 1 { return "Every person brings in more than one. It spreads on its own." }
        if k >= 0.3 { return "Healthy word of mouth. Each \(Int((1 / max(k, 0.01)).rounded())) people bring one more." }
        if k > 0 { return "Some word of mouth. Most people still find Chili by themselves." }
        return "No one has come in through a friend yet."
    }

    @ViewBuilder private func crashes(_ r: GrowthReport) -> some View {
        EmberSection(title: "Top crashes", footer: "Reports from MetricKit in the last 7 days, most common first.") {
            if r.diagnostics.isEmpty {
                EmberRowLabel(icon: "checkmark.seal.fill", title: "Nothing reported", subtitle: "No crashes, hangs or slow launches this week.") { EmptyView() }
            }
            ForEach(r.diagnostics.prefix(10)) { d in
                EmberRowLabel(icon: icon(d.kind), title: d.signature, subtitle: diagLine(d)) {
                    Text("\(d.count)").font(.system(.headline).monospacedDigit()).foregroundStyle(Ember.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "crash": "exclamationmark.triangle.fill"
        case "hang": "hourglass"
        case "launch": "timer"
        case "disk": "internaldrive.fill"
        default: "cpu.fill"
        }
    }

    private func diagLine(_ d: GrowthReport.Diagnostic) -> String {
        var bits = [d.kind.prefix(1).uppercased() + d.kind.dropFirst()]
        if let v = d.appVersion { bits.append("Chili \(v)") }
        if let s = d.lastSeen { bits.append("last \(updated(s))") }
        return bits.joined(separator: " · ")
    }

    private func short(_ day: String) -> String {
        GrowthReport.date(day)?.formatted(.dateTime.day().month(.abbreviated)) ?? day
    }

    private func updated(_ iso: String) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        return d?.formatted(.relative(presentation: .named)) ?? iso
    }

    @MainActor private func share(_ r: GrowthReport) {
        let renderer = ImageRenderer(content: ChiliInNumbersCard(report: r))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        RichShare.present(image: image, url: nil, text: "", title: "Chili in numbers")
    }
}

/// "Chili in numbers": 1080 x 1350 (360 x 450 at 3x), for a feed post. Night colours whatever the phone's setting.
struct ChiliInNumbersCard: View {
    let report: GrowthReport
    private let ink = Ember.cream
    private let bg = Ember.night
    private let card = Ember.nightCard

    var body: some View {
        let l = report.latest
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image("Logo").resizable().scaledToFill().frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("chili").font(Typo.fixedDisplay(20)).foregroundStyle(ink)   // design-ok: share poster
                Spacer()
                Text(Date.now.formatted(.dateTime.day().month(.wide).year())).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
            }
            Text("Chili in numbers").font(Typo.fixedDisplay(34)).foregroundStyle(Ember.cream)   // design-ok: share poster
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                stat(l?.users ?? 0, "people")
                stat(l?.visits ?? 0, "spots logged")
                stat(l?.friendships ?? 0, "friendships")
                stat(l?.mau ?? 0, "active this month")
            }
            if report.days.count > 1 {
                Chart(report.days) { d in
                    AreaMark(x: .value("Day", d.date), y: .value("People", d.users))
                        .foregroundStyle(LinearGradient(colors: [Ember.ember.opacity(0.55), Ember.ember.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", d.date), y: .value("People", d.users))
                        .foregroundStyle(Ember.emberHi).lineStyle(StrokeStyle(lineWidth: 2.5)).interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .frame(maxHeight: .infinity)
                if let first = report.firstDate {
                    Text("People on Chili since \(first.formatted(.dateTime.month(.wide).year()))")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
                }
            } else {
                Spacer(minLength: 0)
            }
            Text("Restaurants, cafés and bars worth going back to.")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(ink.opacity(0.75))
        }
        .padding(24)
        .frame(width: 360, height: 450, alignment: .topLeading)
        .background(
            ZStack(alignment: .topTrailing) {
                bg
                Circle().fill(Ember.ember.opacity(0.30)).frame(width: 300).blur(radius: 90).offset(x: 120, y: -60)
                Circle().fill(Ember.wine.opacity(0.35)).frame(width: 280).blur(radius: 100).offset(x: -200, y: 360)
            }
        )
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private func stat(_ v: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v.formatted()).font(Typo.fixedDisplay(28)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.5)   // design-ok: share poster
            Text(label).font(.system(size: 13)).foregroundStyle(ink.opacity(0.65)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card, in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
    }
}
