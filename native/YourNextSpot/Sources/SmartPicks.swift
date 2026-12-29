import CoreLocation
import Foundation
import SwiftUI

/// What you've told us about your taste, plus every "Not for me". Kept on the phone, sent with each Surprise.
@MainActor
final class TastePrefs: ObservableObject {
    static let shared = TastePrefs()
    enum Budget: String, CaseIterable { case everyday, mix, treat
        var title: String { switch self { case .everyday: String(localized: "Everyday"); case .mix: String(localized: "Bit of both"); case .treat: String(localized: "Treat me") } }
    }
    enum Style: String, CaseIterable { case gems, mix, classics
        var title: String { switch self { case .gems: String(localized: "Hidden gems"); case .mix: String(localized: "Both"); case .classics: String(localized: "The classics") } }
    }
    enum NotForMe: String, CaseIterable, Identifiable {
        case tooCasual, mall, cuisine, pricey, far
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tooCasual: String(localized: "Too casual"); case .mall: String(localized: "Mall food"); case .cuisine: String(localized: "Not my cuisine")
            case .pricey: String(localized: "Too pricey"); case .far: String(localized: "Too far")
            }
        }
    }

    @AppStorage("taste.budget") var budget: Budget = .mix { willSet { objectWillChange.send() } }
    @AppStorage("taste.style") var style: Style = .mix { willSet { objectWillChange.send() } }
    @AppStorage("taste.newcomer") var newcomer = false { willSet { objectWillChange.send() } }
    /// Good-looking, design-led places matter a lot (weighs the "Instagram factor" more).
    @AppStorage("taste.looks") var looks = true { willSet { objectWillChange.send() } }
    @AppStorage("taste.rejectedNames") private var rejectedNamesData = Data()
    /// Names behind "Not for me", so every outlet of that place stays hidden.
    var rejectedNames: [String] {
        get { (try? JSONDecoder().decode([String].self, from: rejectedNamesData)) ?? [] }
        set { rejectedNamesData = (try? JSONEncoder().encode(Array(newValue.suffix(200)))) ?? Data() }
    }
    @AppStorage("taste.notForMe") private var notForMeData = Data()
    @AppStorage("taste.rejected") private var rejectedData = Data()

    struct Counts: Codable { var tooCasual = 0, mall = 0, pricey = 0, far = 0; var cuisines: [String] = [] }
    var counts: Counts {
        get { (try? JSONDecoder().decode(Counts.self, from: notForMeData)) ?? Counts() }
        set { notForMeData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    var rejected: Set<String> {
        get { Set((try? JSONDecoder().decode([String].self, from: rejectedData)) ?? []) }
        set { rejectedData = (try? JSONEncoder().encode(Array(newValue.suffix(200)))) ?? Data() }
    }

    /// One tap on "Not for me": never show this place again, and lean the profile away from what was wrong.
    func notForMe(_ place: Place, because why: NotForMe) {
        var r = rejected; r.insert(place.id); rejected = r
        if !rejectedNames.contains(place.name) { rejectedNames += [place.name] }
        var c = counts
        switch why {
        case .tooCasual: c.tooCasual += 1
        case .mall: c.mall += 1
        case .pricey: c.pricey += 1
        case .far: c.far += 1
        case .cuisine: if let cz = place.realCuisine, !c.cuisines.contains(cz) { c.cuisines = Array((c.cuisines + [cz]).suffix(12)) }
        }
        counts = c
    }
}

/// Talks to our server's smart ranking. Returns nil when signed out, offline or switched off: the phone's own pick stands.
@MainActor
enum SmartPicks {
    struct Tags: Decodable { let setting: String; let priceTier: Int; let vibes: [String]; var aesthetic: Int? = nil; var bestFor: [String]? = nil }
    /// A recent write-up that mentions the place: shown as a small source chip that opens the article.
    struct Buzz: Decodable, Hashable { let line: String; let source: String; let title: String; let url: String; let publishedAt: String? }
    struct Google: Decodable { let priceLevel: String?; let openNow: Bool?; let mapsUri: String? }
    struct Ranked: Decodable {
        let key: String; let reason: String; let rating: Double?; let ratingCount: Int?; let tags: Tags?
        var signature: String? = nil; var buzz: Buzz? = nil; var google: Google? = nil
        /// Who vouches for it: a favourite of yours, a friend, a guide, the press, people with your taste.
        var vouch: Vouch? = nil
        /// A place the server's area search found that wasn't sent (key "g:<Google id>"), with `includeFound`.
        var place: Found? = nil
    }
    struct Found: Decodable, Hashable { let name: String; let lat: Double; let lng: Double; let kind: String }
    struct Vouch: Decodable, Hashable { let kind: String; let line: String; var source: String? = nil; var url: String? = nil }
    private struct Here: Encodable { let lat: Double; let lng: Double; let radius: Double }

    private struct Cand: Encodable {
        let key, name: String; let lat, lng: Double; let kind, cuisine, area: String; let website: Bool
        init(_ p: Place, website: Bool = false) {
            key = p.id; name = p.name; lat = p.lat; lng = p.lng; kind = p.experience.rawValue
            cuisine = p.realCuisine ?? ""; area = p.area; self.website = website
        }
    }
    private struct Body: Encodable {
        struct Prefs: Encodable { let budget: String; let newcomer: Bool; let style: String; let looks: String }
        struct NotForMe: Encodable { let tooCasual, mall, pricey: Int; let cuisines: [String] }
        let city: String; let candidates: [Cand]; let loved: [Cand]; let disliked: [Cand]
        let prefs: Prefs; let notForMe: NotForMe; let rejected: [String]
        let rejectedNames: [String]; let want: String; let occasion: String; let openNow: Bool
        /// Where you are and how far you'll go, so the server knows the range.
        var here: Here? = nil
        /// Explore: places the server finds around `here` can come back too.
        var includeFound: Bool? = nil
        /// Only picks with a vote behind them (or none at all): Explore's top pick and Surprise me.
        var strict: Bool? = nil
        /// Surprise me: never a place you've logged, and any of the best five vouched places can win (implies strict).
        var surprise: Bool? = nil
    }
    private struct Out: Decodable { let picks: [Ranked] }

    /// `want`: restaurant, coffee, bar, breakfast, brunch, lunch or dinner (empty for anything); `openNow` when the
    /// pick is for right now, so Google's closed-right-now places drop out.
    static func rank(_ candidates: [(Place, Bool)], store: Store, want: String = "", occasion: String = "", openNow: Bool = false, alsoSkip: [String] = [],
                     here: CLLocation? = nil, radius: Double? = nil, includeFound: Bool = false, strict: Bool = false, surprise: Bool = false,
                     alsoLoved: [Place] = []) async -> [Ranked]? {
        guard API.token != nil, !AppConfig.demo, !candidates.isEmpty else { return nil }
        // Your strongest opinions: the places you like best now, and the ones you don't.
        var seen = Set<String>()
        var brands = Set<String>()
        let last = store.visits.filter { brands.insert(Outlet.key($0.place)).inserted }   // newest first already
        let byRating = last.sorted { $0.rating != $1.rating ? $0.rating.rawValue > $1.rating.rawValue : Facts.newer($0, $1) }
        let loved = byRating.filter { $0.rating.rawValue >= Rating.goBack.rawValue && seen.insert($0.place.id).inserted }.prefix(8).map { Cand($0.place) }
        let disliked = byRating.reversed().filter { $0.rating.rawValue <= Rating.meh.rawValue && seen.insert($0.place.id).inserted }.prefix(6).map { Cand($0.place) }
        // Friends coming along: what they loved counts beside what you love, turn about.
        let mineLoved = Array(loved), theirs = alsoLoved.filter { seen.insert($0.id).inserted }.prefix(8).map { Cand($0) }
        let t = TastePrefs.shared, c = t.counts
        let body = Body(city: candidates.first?.0.city ?? "", candidates: candidates.map { Cand($0.0, website: $0.1) },
                        loved: theirs.isEmpty ? mineLoved : Array(mineLoved.prefix(6)) + theirs.prefix(6), disliked: Array(disliked),
                        prefs: .init(budget: t.budget.rawValue, newcomer: t.newcomer, style: t.style.rawValue, looks: t.looks ? "aesthetic" : "any"),
                        notForMe: .init(tooCasual: c.tooCasual, mall: c.mall, pricey: c.pricey, cuisines: c.cuisines),
                        rejected: Array(t.rejected) + alsoSkip, rejectedNames: t.rejectedNames, want: want, occasion: occasion, openNow: openNow,
                        here: here.map { Here(lat: ($0.coordinate.latitude * 1000).rounded() / 1000, lng: ($0.coordinate.longitude * 1000).rounded() / 1000, radius: min(40_000, max(100, radius ?? 1500))) },
                        includeFound: includeFound ? true : nil, strict: strict || surprise ? true : nil, surprise: surprise ? true : nil)
        guard let out: Out = try? await API.call("POST", "/recs/rank", body: body, timeout: 20) else { return nil }
        // Strict: an empty answer means nothing nearby has a vote, which is an answer, not a failure.
        if out.picks.isEmpty && !(strict || surprise) { return nil }
        return out.picks
    }
}
