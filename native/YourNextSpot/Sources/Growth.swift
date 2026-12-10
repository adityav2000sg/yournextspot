import SwiftUI
import StoreKit
import Charts

/// When to ask for an App Store rating: right after a visit someone loved, once they clearly use Chili, never in
/// their first day, at most once per app version and once every 120 days. Apple decides whether the sheet shows.
@MainActor
enum ReviewAsk {
    static let lastKey = "review.lastAsk", versionKey = "review.lastVersion", firstKey = "review.firstSeen"

    /// The first time this person was signed in on this phone: the first day after that is left alone.
    static func noteSignedIn() {
        if UserDefaults.standard.object(forKey: firstKey) == nil { UserDefaults.standard.set(Date.now, forKey: firstKey) }
    }

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    static func due(rating: Rating, logs: Int) -> Bool {
        let d = UserDefaults.standard
        guard !AppConfig.demo, rating.rawValue >= Rating.goBack.rawValue, logs >= 3, d.bool(forKey: "onboarded") else { return false }
        guard let first = d.object(forKey: firstKey) as? Date, Date.now.timeIntervalSince(first) >= 86_400 else { return false }
        if d.string(forKey: versionKey) == version { return false }
        if let last = d.object(forKey: lastKey) as? Date, Date.now.timeIntervalSince(last) < 120 * 86_400 { return false }
        return true
    }

    static func asked() {
        UserDefaults.standard.set(Date.now, forKey: lastKey)
        UserDefaults.standard.set(version, forKey: versionKey)
    }

    static func reset() {
        for k in [lastKey, versionKey, firstKey] { UserDefaults.standard.removeObject(forKey: k) }
    }
}


// MARK: - Chili stats: how the app is doing, for editors only

struct ChiliStats: Decodable {
    struct Week: Decodable, Identifiable { let weekStart: String; let newUsers: Int; let activeUsers: Int; let visits: Int; var id: String { weekStart } }
    struct City: Decodable, Identifiable { let city: String; let visits: Int; var id: String { city } }
    let generatedAt: String
    let users: Int, newUsers7d: Int, active7d: Int, active30d: Int
    let visits: Int, visits7d: Int, friendships: Int, publicLists: Int
    let d7Retention: Double?
    let weeks: [Week]
    let topCities: [City]
}

struct ChiliStatsView: View {
    @State private var stats: ChiliStats?
    @State private var failure: String?

    var body: some View {
        List {
            if let s = stats {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile(s.users, "people", sub: "+\(s.newUsers7d) this week")
                        tile(s.active7d, "active this week", sub: "\(s.active30d) this month")
                        tile(s.visits, "spots logged", sub: "+\(s.visits7d) this week")
                        tile(s.friendships, "friendships", sub: "\(s.publicLists) public pages")
                    }
                    .padding(.vertical, 6)
                    if let r = s.d7Retention {
                        LabeledContent("Back within 7 days", value: r.formatted(.percent.precision(.fractionLength(0))))
                    }
                }
                Section("Last 8 weeks") {
                    Chart {
                        ForEach(s.weeks) { w in
                            BarMark(x: .value("Week", short(w.weekStart)), y: .value("People", w.activeUsers))
                                .foregroundStyle(by: .value("Kind", "Active"))
                                .position(by: .value("Kind", "Active"))
                            BarMark(x: .value("Week", short(w.weekStart)), y: .value("People", w.newUsers))
                                .foregroundStyle(by: .value("Kind", "New"))
                                .position(by: .value("Kind", "New"))
                        }
                    }
                    .chartForegroundStyleScale(["Active": Theme.primary, "New": Theme.primary.opacity(0.45)])
                    .frame(height: 200)
                    .padding(.vertical, 8)
                }
                if !s.topCities.isEmpty {
                    Section("Top cities") {
                        ForEach(s.topCities) { c in LabeledContent(c.city, value: c.visits.formatted()) }
                    }
                }
                Section {
                    Text("Updated \(updated(s.generatedAt))").font(Typo.caption).foregroundStyle(.secondary)
                }
            } else if let failure {
                Text(failure).foregroundStyle(.secondary)
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Chili stats")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if stats == nil { await load() } }
    }

    private func load() async {
        do {
            stats = try await API.call("GET", "/admin/stats", as: ChiliStats.self)
            failure = nil
        } catch {
            if case APIError.server(let m) = error, m.localizedCaseInsensitiveContains("editor") || m.localizedCaseInsensitiveContains("forbidden") || m.localizedCaseInsensitiveContains("admin") {
                failure = "Only Chili editors can see this."
            } else {
                failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the numbers. Pull to try again."
            }
        }
    }

    private func tile(_ n: Int, _ label: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n.formatted()).font(Typo.display(28)).foregroundStyle(Theme.ink)
            Text(label).font(Typo.secondary).foregroundStyle(Theme.ink)
            Text(sub).font(Typo.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.ground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func short(_ day: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: day) else { return day }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }

    private func updated(_ iso: String) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        return d?.formatted(.relative(presentation: .named)) ?? iso
    }
}
