#if !APPCLIP
import SwiftUI

// MARK: - You against the critics
//
// For anyone with nobody to compare with: your verdict goes in first, then you see which published best lists name the
// place. The server gets the names, never what you thought of them (POST /critics). The sums are in CriticsMath.swift.

@MainActor
final class Critics: ObservableObject {
    static let shared = Critics()

    struct Book: Decodable, Hashable, Identifiable { let id: String; let title: String }
    struct Answer: Decodable, Equatable { let lists: [Book]; let covered: Bool }

    @Published private(set) var known: [String: Answer] = [:]
    /// The last ask didn't come through, so an empty page can say so.
    @Published private(set) var failed = false
    /// Asks go one after another, and outlive the page that started one.
    private var going: Task<Void, Never>?
    private var since = Date.now

    /// Sign-out: these were the last person's places.
    func reset() { known = [:]; going = nil; failed = false }

    private static func key(_ p: Place) -> String { Outlet.key(p) + "|" + p.experience.rawValue }
    func answer(_ p: Place) -> Answer? { known[Self.key(p)] }

    private struct Ask: Encodable { struct P: Encodable { let name, kind, city: String }; let places: [P] }
    private struct Out: Decodable { let places: [Answer] }

    /// Asks about the places it doesn't know yet. The lists change once a year, so a day is fresh enough.
    func learn(_ places: [Place]) async {
        let before = going
        let mine = Task { await before?.value; await ask(places) }
        going = mine
        await mine.value
    }
    private func ask(_ places: [Place]) async {
        if Date.now.timeIntervalSince(since) > 86_400 { known = [:]; since = .now }
        var new: [String: Place] = [:]
        for p in places where known[Self.key(p)] == nil { new[Self.key(p)] = p }
        guard !new.isEmpty else { if places.allSatisfy({ known[Self.key($0)] != nil }) { failed = false }; return }
        #if DEBUG
        if AppConfig.demo { for (k, p) in new { known[k] = Self.demo(p) }; return }
        #endif
        guard API.token != nil else { return }
        let who = Store.shared.owner
        // The server takes 500 at a time.
        let all = Array(new.keys)
        for start in stride(from: 0, to: all.count, by: 500) {
            let keys = Array(all[start..<min(start + 500, all.count)])
            let body = Ask(places: keys.map { k in let p = new[k]!; return .init(name: String(p.name.prefix(160)), kind: p.experience.rawValue, city: String(p.cityKey.prefix(100))) })
            let out: Out? = try? await API.call("POST", "/critics", body: body, timeout: 12)
            // Somebody else is signed in now.
            guard Store.shared.owner == who else { return }
            guard let out, out.places.count == keys.count else { failed = true; return }
            for (k, a) in zip(keys, out.places) { known[k] = a }
        }
        failed = false
    }

    /// Your places once each, with your latest verdict.
    func spots(_ s: Store) -> [CriticsSpot] {
        Facts.spots(s.visits).map { r in
            let a = answer(r.place)
            return CriticsSpot(key: r.key, name: r.place.name, kind: r.place.experience.rawValue, rating: r.rating.rawValue, lists: a?.lists.count, covered: a?.covered ?? false)
        }
    }

    func say(_ v: Visit) -> CriticsSay? { answer(v.place).flatMap { CriticsSay.of(rating: v.rating.rawValue, lists: $0.lists.count, covered: $0.covered) } }

    /// "On 2 best lists", or that none has it yet.
    static func guides(_ n: Int) -> String {
        n == 0 ? String(localized: "Not on a list yet") : n == 1 ? String(localized: "On 1 best list") : String(localized: "On \(n) best lists")
    }

    #if DEBUG
    /// Made up for the demo, from the same lists its guide pages show.
    private static func demo(_ p: Place) -> Answer {
        let bars = Book(id: "asia-bars-2026", title: "Asia's 50 Best Bars 2026"), tables = Book(id: "asia-restaurants-2026", title: "Asia's 50 Best Restaurants 2026")
        let world = Book(id: "world-bars-2026", title: "The World's 50 Best Bars 2026"), coffee = Book(id: "sg-coffee-2026", title: "Singapore's best coffee 2026")
        let lists: [String: [Book]] = ["atlas-bar": [world, bars], "jigger": [bars], "odette": [tables], "burnt-ends": [tables], "common-man": [coffee], "atlas-coffee": [coffee], "chye-seng": [coffee], "tiong-bahru": [coffee]]
        return Answer(lists: lists[p.id] ?? [], covered: p.city == "Singapore" || p.city == "London")
    }
    #endif
}

/// Where a critics page opens from: a visit just logged, or everything so far.
struct CriticsView: View {
    var visit: Visit?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var session: Session
    @ObservedObject private var critics = Critics.shared
    @State private var sharing = false
    @State private var loaded = false

    var body: some View {
        let score = CriticsScore(critics.spots(store))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("critics.title")
                    Text(under).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                if let visit, let a = critics.answer(visit.place) {
                    versus(visit, a).padding(.top, 24)
                    ForEach(a.lists) { b in
                        NavigationLink(value: Route.guide(GuideProgress.shared.book(for: .init(id: b.id, title: b.title, been: 1)))) {
                            PlainRowLabel(title: b.title)
                        }
                        .buttonStyle(.row)
                        if b.id != a.lists.last?.id { Hairline() }
                    }
                    .padding(.top, a.lists.isEmpty ? 0 : 8)
                }
                soFar(score).padding(.top, 32)
                if visit == nil, score.been > 0 { theirs.padding(.top, 32) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, visit == nil ? Theme.clearTabBar : 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .safeAreaInset(edge: .bottom) {
            // Just me stays just you.
            if let visit, !visit.isJustMe {
                EmberButton(title: String(localized: "Share my verdict")) { sharing = true }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12).readableColumn().background(Theme.ground)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $sharing) {
            if let visit { ShareComposer(content: .make(place: visit.place, visit: visit, store: store)).environmentObject(session).chosenAppearance() }
        }
        .task {
            await critics.learn(store.visits.map(\.place) + [visit?.place].compactMap { $0 })
            await GuideProgress.shared.load()
            loaded = true
        }
    }

    // MARK: The verdict on their verdict

    private var title: String {
        guard let visit, let say = critics.say(visit) else { return String(localized: "You against the critics") }
        return switch say {
        case .wrong: String(localized: "The critics are wrong.")
        case .agree: String(localized: "You and the critics agree.")
        case .close: String(localized: "The critics like it more.")
        case .first: String(localized: "The critics missed one.")
        }
    }

    private var under: String {
        guard let visit else { return String(localized: "Your verdicts beside the published best lists.") }
        let day = visit.visitDate.formatted(.dateTime.day().month(.wide)), m = loc(visit.moment)
        let at = m.isEmpty ? "\(visit.place.name), \(day)." : String(localized: "\(m) at \(visit.place.name), \(day).", comment: "Lunch at Marlow, 29 December.")
        return critics.say(visit) == .wrong ? String(localized: "Or you are. \(at)") : at
    }

    private func versus(_ v: Visit, _ a: Critics.Answer) -> some View {
        HStack(alignment: .top, spacing: 16) {
            side(String(localized: "You"), v.rating.word)
            side(String(localized: "The guides"), Critics.guides(a.lists.count))
        }
        .padding(20)
        .plate(Corner.shape(Corner.card))
    }
    private func side(_ who: String, _ said: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(who).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            Text(said).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: So far

    @ViewBuilder private func soFar(_ s: CriticsScore) -> some View {
        let rows = Self.rows(s)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("So far").typo(.section).foregroundStyle(Ember.ink).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    Hairline()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.0).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text(r.1).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true).padding(.vertical, 16)
                    .accessibilityElement(children: .combine)
                }
            }
        } else if store.visits.isEmpty {
            Text("Log somewhere you've been. If a guide has it too, you'll see who's right.").font(.system(.body)).foregroundStyle(Ember.ink2)
        } else if visit == nil, critics.failed || loaded && critics.spots(store).allSatisfy({ $0.lists != nil }) {
            Text(critics.failed ? "The lists didn't load. Check your connection and come back." : "None of your spots are on a best list yet. When one is, you'll see who's right.")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func rows(_ s: CriticsScore) -> [(String, String)] {
        var out: [(String, String)] = []
        if s.been > 0 {
            out.append((s.loved == 0 ? s.been == 1 ? String(localized: "The one you tried didn't win you over") : String(localized: "You loved none of their \(s.been)") : String(localized: "You loved \(s.loved) of their \(s.been)"),
                        String(localized: "Places on a best list that you've been to")))
        }
        if let t = s.toughest {
            let on = switch t.kind {
            case "coffee": String(localized: "You're toughest on cafés")
            case "bar": String(localized: "You're toughest on bars")
            default: String(localized: "You're toughest on restaurants")
            }
            out.append((on, String(localized: "You loved \(t.loved) of \(t.been)")))
        }
        if let a = s.unlisted.first {
            let more = s.unlisted.count - 2
            let names = s.unlisted.count == 1 ? a : more > 0 ? String(localized: "\(a), \(s.unlisted[1]) and \(more) more") : [a, s.unlisted[1]].formatted(.list(type: .and))
            out.append((String(localized: "Loved by you, on no list yet"), names))
        }
        return out
    }

    // MARK: Their picks, your verdicts

    /// Each listed place you've been to, the ones you disagree on first.
    @ViewBuilder private var theirs: some View {
        let all = Facts.spots(store.visits).filter { !(critics.answer($0.place)?.lists.isEmpty ?? true) }
            .sorted { $0.rating != $1.rating ? $0.rating.rawValue < $1.rating.rawValue : $0.place.name < $1.place.name }
        VStack(alignment: .leading, spacing: 0) {
            Text("Their picks, your verdicts").typo(.section).foregroundStyle(Ember.ink).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
            ForEach(all, id: \.key) { r in
                Hairline()
                NavigationLink(value: Route.place(r.place)) {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            Text(critics.answer(r.place)?.lists.first?.title ?? "").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RatingMark(rating: r.rating, size: 28)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(r.place.name), \(critics.answer(r.place)?.lists.first?.title ?? ""), \(r.rating.word)")
                }
                .buttonStyle(.row)
            }
        }
    }
}

/// Friends, before you have any: how your taste compares with the published lists, and the way to the whole page.
struct CriticsCard: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var critics = Critics.shared

    var body: some View {
        let rows = CriticsView.rows(CriticsScore(critics.spots(store)))
        VStack(alignment: .leading, spacing: 8) {
            Text("Nobody here to argue with? Take on the critics.").typo(.title).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(store.visits.isEmpty ? "Log somewhere you've been. If a guide has it too, you'll see who's right." : "Your verdicts beside the published best lists.")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if !store.visits.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if rows.isEmpty {
                        NavigationLink(value: Route.critics) { PlainRowLabel(title: String(localized: "You against the critics")) }.buttonStyle(.row)
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        if i > 0 { Hairline() }
                        NavigationLink(value: Route.critics) { PlainRowLabel(title: r.0, subtitle: r.1) }.buttonStyle(.row)
                    }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("critics.card")
        .task(id: store.visits.count) { await critics.learn(store.visits.map(\.place)) }
    }
}

/// Home, just starting: shown once a place you've logged is on a list.
struct CriticsRow: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var critics = Critics.shared
    var body: some View {
        let row = CriticsView.rows(CriticsScore(critics.spots(store))).first
        // Never an empty Group: with nothing in it, it wouldn't ask.
        VStack(alignment: .leading, spacing: 0) {
            if let row { NavigationLink(value: Route.critics) { PlainRowLabel(title: String(localized: "You against the critics"), subtitle: row.0) }.buttonStyle(.row).accessibilityIdentifier("critics.row") }
        }
        .task(id: store.visits.count) { await critics.learn(store.visits.map(\.place)) }
    }
}
#endif
