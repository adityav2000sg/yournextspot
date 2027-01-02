import SwiftUI
import StoreKit
import Charts

/// When to ask for an App Store rating: right after a visit someone loved, or when Chili opens and it's the rating's turn
/// (ProNudge). Once they clearly use Chili, never in their first day, never on a day the friends discount was shown, at most once per app version and once every 120 days. Apple decides whether the sheet shows.
@MainActor
enum ReviewAsk {
    static let lastKey = "review.lastAsk", versionKey = "review.lastVersion", firstKey = "review.firstSeen"

    /// The first time this person was signed in on this phone: the first day after that is left alone.
    static func noteSignedIn() {
        if UserDefaults.standard.object(forKey: firstKey) == nil { UserDefaults.standard.set(Date.now, forKey: firstKey) }
    }

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    static func due(rating: Rating, logs: Int) -> Bool { rating.rawValue >= Rating.goBack.rawValue && due(logs: logs) }
    static func due(logs: Int) -> Bool {
        #if !APPCLIP
        if ProNudge.shared.discountToday { return false }
        #endif
        let d = UserDefaults.standard
        guard !AppConfig.demo, logs >= 3, d.bool(forKey: "onboarded") else { return false }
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
                    .padding(.vertical, 8)
                    if let r = s.d7Retention {
                        LabeledContent("Back within 7 days", value: r.formatted(.percent.precision(.fractionLength(0))))
                    }
                }
                if s.firstWeekThreePlus != nil || s.invitesSent7d != nil || s.d28Retention != nil || !(s.sources ?? []).isEmpty {
                    Section("Growth") {
                        if let v = s.firstWeekThreePlus { LabeledContent("3+ spots in their first week", value: v.formatted(.percent.precision(.fractionLength(0)))) }
                        if let sent = s.invitesSent7d {
                            LabeledContent("Invites this week", value: "\(sent) sent, \(s.invitesJoined7d ?? 0) joined")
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
                    Text("Updated \(updated(s.generatedAt))").font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            } else if let failure {
                Text(failure).foregroundStyle(Ember.ink2)
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Chili stats")
        .navigationBarTitleDisplayMode(.inline)
        .pullToRefresh { await load() }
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
        VStack(alignment: .leading, spacing: 4) {
            Text(n.formatted()).typo(.title).foregroundStyle(Theme.ink)
            Text(label).font(Typo.secondary).foregroundStyle(Theme.ink)
            Text(sub).font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.ground, in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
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

/// "Maya wants to be friends on Chili": a request card, not a bare alert. It opens on who it is, never on "Someone" first, and
/// stays until it's settled: "You and Maya are friends now", with the way to Maya's spots.
/// A crew link says which crew: "Aditya wants you in Thursday dinner lot".
struct InviteAskCard: View {
    enum Next { case no, done, open(Friend) }
    let ask: InviteAsk
    /// Joins the crew. The card waits for it.
    var join: () async -> Void
    var next: (Next) -> Void
    private enum Stage: Equatable { case looking, asking, sending, friends(Friend), sent(Friend) }
    @State private var stage = Stage.looking
    @State private var name: String?
    @State private var crew: CrewLinkInfo?

    private var who: String { crew?.first ?? name ?? String(localized: "Someone") }

    var body: some View {
        SnugSheet {
            Group {
                switch stage {
                case .friends(let f): settled(f, title: String(localized: "You and \(FirstName.of(f.name)) are friends now."), text: String(localized: "You can see each other's spots now."), friends: true)
                case .sent(let f): settled(f, title: String(localized: "Request sent"), text: String(localized: "\(FirstName.of(f.name)) gets it in Chili and just says yes."), friends: false)
                default: question
                }
            }
            .transition(.opacity)
            .padding(24)
        }
        .interactiveDismissDisabled(stage == .sending)
        .task {
            if let t = ask.crew {
                crew = await CrewLinkInfo.load(t)
                if crew == nil { name = await Self.inviter(ask.code) }
                shown()
            } else {
                let n = await Self.inviter(ask.code)
                if stage == .looking { name = n; shown() }
            }
        }
        // A slow line: the question, without the name. The words never change once they're up.
        .task {
            try? await Task.sleep(for: .seconds(ask.crew == nil ? 4 : 10))
            if !Task.isCancelled { shown() }
        }
    }

    private func shown() {
        guard stage == .looking else { return }
        if let n = crew?.first ?? name { PersonColour.meet(ask.code, name: n, friends: Store.shared.friends) }
        withAnimation(Weight.fade) { stage = .asking }
    }

    private var question: some View {
        VStack(spacing: 16) {
            Avatar(friend: Friend(id: ask.code, name: crew?.first ?? name ?? "?"), size: 64)
            VStack(spacing: 8) {
                if let c = crew?.crew {
                    Text("\(who) wants you in \(c.name)").typo(.section).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    Text(String(localized: "\(c.count) of you so far.") + " " + String(localized: "You'll be friends with \(who) and share a list, a map and whose turn it is to pick."))
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                } else {
                    Text("\(who) wants to be friends on Chili").typo(.section).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    Text("Say yes and you'll see each other's spots. You can remove a friend any time.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                EmberButton(title: crew == nil ? String(localized: "Accept") : String(localized: "Join the crew"), working: stage == .sending) { yes() }
                Button("Not now") { next(.no) }
                    .font(Typo.headline).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 44)
                    .opacity(stage == .sending ? 0 : 1).disabled(stage == .sending)
            }
        }
        // All of it at once, when it's known who this is.
        .opacity(stage == .looking ? 0 : 1).accessibilityHidden(stage == .looking).allowsHitTesting(stage != .looking)
        .overlay { if stage == .looking { ProgressView() } }
    }

    private func settled(_ f: Friend, title: String, text: String, friends: Bool) -> some View {
        VStack(spacing: 16) {
            if friends {
                HStack(spacing: -12) { MyFace(size: 64); Avatar(friend: f, size: 64) }.accessibilityHidden(true)
            } else {
                Avatar(friend: f, size: 64)
            }
            VStack(spacing: 8) {
                Text(title).typo(.section).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Text(text).font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                if friends {
                    EmberButton(title: String(localized: "See \(FirstName.of(f.name))'s spots")) { next(.open(f)) }
                    Button("Done") { next(.done) }
                        .font(Typo.headline).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    EmberButton(title: String(localized: "Done")) { next(.done) }
                }
            }
        }
    }

    private func yes() {
        guard stage == .asking else { return }
        withAnimation(Weight.fade) { stage = .sending }
        Task {
            if ask.crew != nil { await join(); return }
            let ok = await Store.shared.acceptInvite(ask.code, key: ask.key) { f, friends in
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(Weight.fade) { stage = friends ? .friends(f) : .sent(f) }
            }
            // The message says what went wrong, with Retry. The question is still here to answer.
            if !ok, stage == .sending { withAnimation(Weight.fade) { stage = .asking } }
        }
    }

    /// Who the link is from. The server says it in a few bytes; an older one only on the invite page.
    static func inviter(_ code: String) async -> String? {
        if AppConfig.demo { return "Maya" }
        struct R: Decodable { let name: String? }
        if let enc = code.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
           let r: R = try? await API.call("GET", "/invite/\(enc)", timeout: 3),
           let n = r.name?.split(separator: " ").first { return String(n) }
        return await fromPage(code)
    }

    /// The invite page's title reads "<Name> invited you to Chili".
    private static func fromPage(_ code: String) async -> String? {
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
    #if !APPCLIP
    /// The first time an updated Chili opens: what's new, instead of going straight to Home (WhatsNew.swift).
    @Published private(set) var opening: NewsShow?
    #endif

    private let d = UserDefaults.standard
    /// Had Chili before this launch (finished onboarding): a fresh install isn't told what's "new".
    let hadChili = UserDefaults.standard.bool(forKey: "onboarded")

    init() {
        if d.object(forKey: "install.firstSeen") == nil { d.set(Date.now, forKey: "install.firstSeen") }
        #if !APPCLIP
        #if DEBUG
        // -whatsNew: the opening with all its scenes, -whatsNew small: a small update's.
        if Launch.has("-whatsNew") {
            opening = Launch.value("-whatsNew") == "small" ? NewsShow(features: [], note: .init(title: "Same Chili, faster.", line: "Test words for a small update."))
                : Launch.value("-whatsNew") == "built" ? NewsRelease.latest : NewsShow(features: NewsFeature.allCases)
            return
        }
        #endif
        let seen = d.string(forKey: "whatsnew.seen")
        guard seen != Self.version else { return }
        // Shared to Chili while it was closed: that's what they came for. What's new waits for the next open.
        if hadChili, !AppConfig.demo, let show = NewsRelease.show(since: seen, now: Self.version) {
            if ShareInbox.read().isEmpty { opening = show }
        } else { markSeen() }
        #endif
    }

    private func markSeen() { d.set(Self.version, forKey: "whatsnew.seen") }

    #if !APPCLIP
    /// Played through, skipped or left: not again for this version.
    func sawWhatsNew() { markSeen() }
    func closeWhatsNew() { opening = nil }
    #endif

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
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}

/// Home's top card: an update waiting on the App Store. It fades away when closed.
struct AppNewsCards: View {
    @ObservedObject private var news = AppNews.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 12) {
            if let v = news.available {
                card(icon: "arrow.down.app.fill", title: String(localized: "Chili \(v) is out"), close: { news.dismissUpdate() }) {
                    Text("This update has fixes and new features.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    Button { openURL(AppNews.storeURL) } label: {
                        Text("Update").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 16).frame(height: 34).emberFill(Capsule())
                    }
                    .buttonStyle(.pressable).padding(.top, 4)
                }
            }
        }
        .animation(Weight.fade, value: news.available)
        .task { await news.check() }
    }

    private func card<C: View>(icon: String, title: String, close: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).scaledFont(22, cap: 1.35).foregroundStyle(Ember.link)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(Typo.headline)
                content()
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                    .frame(width: 30, height: 30).glass(Circle(), shadow: false).tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .transition(.opacity)
    }
}

/// When the server says this version is too old to keep working: one screen, one button.
struct UpdateRequiredView: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image("Logo").resizable().scaledToFill().frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            Text("Update Chili to keep going").typo(.title).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            Text("Please update Chili to keep using it. Everything you've logged is saved.")
                .font(Typo.body).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
            Spacer()
            Button { openURL(AppNews.storeURL) } label: {
                Text("Update on the App Store").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .emberFill(Capsule())
            }
            .buttonStyle(.pressable)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground.ignoresSafeArea())
        .interactiveDismissDisabled()
    }
}
