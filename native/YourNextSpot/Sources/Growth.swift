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
    // Growth numbers, shown when the server sends them.
    struct Source: Decodable, Identifiable { let source: String; let users: Int; var id: String { source } }
    var firstWeekThreePlus: Double? = nil   // new people who logged 3+ spots in their first week
    var invitesSent7d: Int? = nil
    var invitesJoined7d: Int? = nil
    var d28Retention: Double? = nil
    var sources: [Source]? = nil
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
                if s.firstWeekThreePlus != nil || s.invitesSent7d != nil || s.d28Retention != nil || !(s.sources ?? []).isEmpty {
                    Section("Growth") {
                        if let v = s.firstWeekThreePlus { LabeledContent("3+ spots in their first week", value: v.formatted(.percent.precision(.fractionLength(0)))) }
                        if let sent = s.invitesSent7d {
                            LabeledContent("Invites this week", value: "\(sent) sent · \(s.invitesJoined7d ?? 0) joined")
                        }
                        if let r = s.d28Retention { LabeledContent("Still active after 4 weeks", value: r.formatted(.percent.precision(.fractionLength(0)))) }
                        ForEach(s.sources ?? []) { src in LabeledContent("From \(src.source)", value: src.users.formatted()) }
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

// MARK: - Someone's invite link, opened

struct InviteAsk: Identifiable, Hashable {
    let code: String
    let key: String?
    /// The crew this link leads into, if it's a crew link.
    var crew: String? = nil
    var id: String { code + (crew ?? "") }
}

/// "Maya wants to be friends on Chili": a request card, not a bare alert. The name comes from the invite page.
/// A crew link says which crew: "Aditya wants you in Thursday dinner lot".
struct InviteAskCard: View {
    let ask: InviteAsk
    var done: (Bool) -> Void
    @State private var name: String?
    @State private var crew: CrewLinkInfo?
    /// A crew link shows nothing until it's known which crew, so the words don't change under you.
    @State private var looking: Bool

    init(ask: InviteAsk, done: @escaping (Bool) -> Void) {
        self.ask = ask
        self.done = done
        _looking = State(initialValue: ask.crew != nil)
    }

    private var who: String { crew?.first ?? name ?? String(localized: "Someone") }

    var body: some View {
        // Scrolls when the text is large, so the buttons are never cut off.
        ScrollView {
        VStack(spacing: 16) {
            Avatar(friend: Friend(id: ask.code, name: crew?.first ?? name ?? "?"), size: 64)
            VStack(spacing: 6) {
                if let c = crew?.crew {
                    Text("\(who) wants you in \(c.name)").font(Typo.display(24)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    Text(String(localized: "\(c.count) of you so far.") + " " + String(localized: "You'll be friends with \(who) and share a list, a map and whose turn it is to pick."))
                        .font(Typo.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    Text("\(who) wants to be friends on Chili").font(Typo.display(24)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    Text("Say yes and you'll see each other's spots. You can remove a friend any time.")
                        .font(Typo.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .opacity(looking ? 0 : 1)
            .overlay { if looking { ProgressView().tint(Ember.ink3) } }
            VStack(spacing: 8) {
                Button { done(true) } label: {
                    Text(crew == nil ? "Accept" : "Join the crew").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .emberFill(Capsule())
                }
                .buttonStyle(.pressable)
                .disabled(looking)
                Button("Not now") { done(false) }
                    .font(Typo.headline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(ask.crew == nil ? [.height(360), .large] : [.height(400), .large])
        .presentationBackground(Theme.ground)
        .task {
            if let t = ask.crew {
                crew = await CrewLinkInfo.load(t)
                if crew == nil { name = await Self.inviter(ask.code) }
                withAnimation(.easeOut(duration: 0.2)) { looking = false }
            } else {
                name = await Self.inviter(ask.code)
            }
        }
    }

    /// The invite page's title reads "<Name> invited you to Chili".
    static func inviter(_ code: String) async -> String? {
        guard let enc = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        let url = AppConfig.apiBase.appendingPathComponent("invite/\(enc)")
        guard let (data, resp) = try? await URLSession.shared.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8),
              let r = html.range(of: "og:title\" content=\""),
              let end = html[r.upperBound...].firstIndex(of: "\"") else { return nil }
        let title = String(html[r.upperBound..<end])
        guard let cut = title.range(of: " invited you to Chili") else { return nil }
        let n = String(title[..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
        let decoded = n.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
        return decoded.isEmpty ? nil : decoded.split(separator: " ").first.map(String.init)
    }
}

// MARK: - Updates: "Chili 1.4 is out", what's new, and a hard minimum

@MainActor
final class AppNews: ObservableObject {
    static let shared = AppNews()
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var storeURL: URL { ShareLinks.appStorePage }

    /// The newer version on the App Store, when there is one you haven't waved away.
    @Published private(set) var available: String?
    /// This version's highlights, the first time someone who already had Chili opens it.
    @Published private(set) var whatsNew: [String] = []

    private let d = UserDefaults.standard
    /// Had Chili before this launch (finished onboarding): a fresh install isn't told what's "new".
    let hadChili = UserDefaults.standard.bool(forKey: "onboarded")

    /// The best two or three changes in each version, written for people who'll skim them.
    /// By version: "1.4": [String(localized: "…")]. Translate each line; a version with none shows no card.
    private static let notes: [String: [String]] = [
        "1.3.6": [String(localized: "Crew links: drop one link in the group chat and everyone's in."),
                  String(localized: "27 in 2027: pick how many new places you'll try, and watch it fill."),
                  String(localized: "Clink: hold two phones together and you're friends.")],
    ]

    init() {
        if d.object(forKey: "install.firstSeen") == nil { d.set(Date.now, forKey: "install.firstSeen") }
        let v = Self.version
        if d.string(forKey: "whatsnew.seen") != v {
            if hadChili, !AppConfig.demo, let n = Self.notes[v] { whatsNew = n } else { d.set(v, forKey: "whatsnew.seen") }
        }
    }

    func dismissWhatsNew() {
        d.set(Self.version, forKey: "whatsnew.seen")
        whatsNew = []
    }

    func dismissUpdate() {
        if let available { d.set(available, forKey: "update.dismissed") }
        available = nil
    }

    /// At most once a day: what the App Store has, compared with this build.
    func check() async {
        guard !AppConfig.demo else { return }
        if let first = d.object(forKey: "install.firstSeen") as? Date, Date.now.timeIntervalSince(first) < 86_400 { return }
        if let last = d.object(forKey: "update.checked") as? Date, Date.now.timeIntervalSince(last) < 86_400 {
            if let v = d.string(forKey: "update.latest"), Self.newer(v, than: Self.version), d.string(forKey: "update.dismissed") != v { available = v }
            return
        }
        let country = (Locale.current.region?.identifier ?? "us").lowercased()
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=6843389615&country=\(country)") else { return }
        struct R: Decodable { struct App: Decodable { let version: String }; let results: [App] }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let v = (try? JSONDecoder().decode(R.self, from: data))?.results.first?.version else { return }
        d.set(Date.now, forKey: "update.checked")
        d.set(v, forKey: "update.latest")
        if Self.newer(v, than: Self.version), d.string(forKey: "update.dismissed") != v { available = v }
    }

    /// "1.10" is newer than "1.9".
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

/// Home's top cards: an update waiting on the App Store, then what's new in this one. Each fades away when closed.
struct AppNewsCards: View {
    @ObservedObject private var news = AppNews.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 10) {
            if let v = news.available {
                card(icon: "arrow.down.app.fill", title: String(localized: "Chili \(v) is out"), close: { news.dismissUpdate() }) {
                    Text("Fresh fixes and a few new tricks.").font(Typo.secondary).foregroundStyle(.secondary)
                    Button { openURL(AppNews.storeURL) } label: {
                        Text("Update").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 16).frame(height: 34).emberFill(Capsule())
                    }
                    .buttonStyle(.pressable).padding(.top, 4)
                }
            }
            if !news.whatsNew.isEmpty {
                card(icon: "sparkles", title: String(localized: "New in Chili \(AppNews.version)"), close: { news.dismissWhatsNew() }) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(news.whatsNew, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Theme.primary).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                                Text(line).font(Typo.secondary).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.3), value: news.available)
        .animation(.easeOut(duration: 0.3), value: news.whatsNew)
        .task { await news.check() }
    }

    private func card<C: View>(icon: String, title: String, close: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).scaledFont(22, cap: 1.35).foregroundStyle(Theme.primaryText)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Typo.headline)
                content()
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.secondary)
                    .frame(width: 30, height: 30).glass(Circle(), shadow: false).tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .transition(.opacity)
    }
}

/// When the server says this version is too old to keep working: one screen, one button.
struct UpdateRequiredView: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image("Logo").resizable().scaledToFill().frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("Update Chili to keep going").font(Typo.display(30)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            Text("This version's had a good run. The new one has everything you've logged, waiting where you left it.")
                .font(Typo.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
            Button { openURL(AppNews.storeURL) } label: {
                Text("Update on the App Store").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .emberFill(Capsule())
            }
            .buttonStyle(.pressable)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground.ignoresSafeArea())
        .interactiveDismissDisabled()
    }
}

/// Asked once (1.3.2 on): a public account, so friends see your visit photos and your friends list? Off until you say yes.
struct PhotoShareAsk: View {
    var done: (Bool) -> Void
    var body: some View {
        // Scrolls when the text is large, so the buttons are never cut off.
        ScrollView {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .scaledFont(30, .semibold, cap: 1.2).foregroundStyle(Ember.ember)
                .frame(width: 64, height: 64).background(Ember.ember.opacity(0.12), in: Circle())
            VStack(spacing: 6) {
                Text("Make your account public?").font(Typo.display(24)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text("Friends would see the photos and videos on your visits, and could open your friends list. You can change this any time in Privacy.")
                    .font(Typo.secondary).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(spacing: 8) {
                Button { done(true) } label: {
                    Text("Yes").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .emberFill(Capsule())
                }
                .buttonStyle(.pressable)
                Button("Not now") { done(false) }
                    .font(Typo.headline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(380), .large])
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.selection, trigger: true)
    }

    static let askedKey = "asked.sharePhotos"
    /// Once, signed in, while visits are shared at all and photos aren't yet.
    static func due(_ u: MeUser?) -> Bool {
        guard let u, !AppConfig.demo || Launch.has("-askPhotos"), u.shareVisits, !u.isPublic else { return false }
        return !UserDefaults.standard.bool(forKey: askedKey)
    }
}
