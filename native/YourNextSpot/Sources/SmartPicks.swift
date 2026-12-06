import Foundation
import SwiftUI

/// What you've told us about your taste, plus every "Not for me". Kept on the phone, sent with each Surprise.
@MainActor
final class TastePrefs: ObservableObject {
    static let shared = TastePrefs()
    enum Budget: String, CaseIterable { case everyday, mix, treat
        var title: String { switch self { case .everyday: "Everyday"; case .mix: "Bit of both"; case .treat: "Treat me" } }
    }
    enum Style: String, CaseIterable { case gems, mix, classics
        var title: String { switch self { case .gems: "Hidden gems"; case .mix: "Both"; case .classics: "The classics" } }
    }
    enum NotForMe: String, CaseIterable, Identifiable {
        case tooCasual, mall, cuisine, pricey, far
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tooCasual: "Too casual"; case .mall: "Mall food"; case .cuisine: "Not my cuisine"
            case .pricey: "Too pricey"; case .far: "Too far"
            }
        }
    }

    @AppStorage("taste.budget") var budget: Budget = .mix { willSet { objectWillChange.send() } }
    @AppStorage("taste.style") var style: Style = .mix { willSet { objectWillChange.send() } }
    @AppStorage("taste.newcomer") var newcomer = false { willSet { objectWillChange.send() } }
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
    struct Tags: Decodable { let setting: String; let priceTier: Int; let vibes: [String] }
    struct Ranked: Decodable { let key: String; let reason: String; let rating: Double?; let ratingCount: Int?; let tags: Tags? }

    private struct Cand: Encodable {
        let key, name: String; let lat, lng: Double; let kind, cuisine, area: String; let website: Bool
        init(_ p: Place, website: Bool = false) {
            key = p.id; name = p.name; lat = p.lat; lng = p.lng; kind = p.experience.rawValue
            cuisine = p.realCuisine ?? ""; area = p.area; self.website = website
        }
    }
    private struct Body: Encodable {
        struct Prefs: Encodable { let budget: String; let newcomer: Bool; let style: String }
        struct NotForMe: Encodable { let tooCasual, mall, pricey: Int; let cuisines: [String] }
        let city: String; let candidates: [Cand]; let loved: [Cand]; let disliked: [Cand]
        let prefs: Prefs; let notForMe: NotForMe; let rejected: [String]
    }
    private struct Out: Decodable { let picks: [Ranked] }

    static func rank(_ candidates: [(Place, Bool)], store: Store) async -> [Ranked]? {
        guard API.token != nil, !AppConfig.demo, !candidates.isEmpty else { return nil }
        // Your strongest opinions: the best-rated places you've been (one visit each), and the ones you didn't like.
        var seen = Set<String>()
        let byRating = store.visits.sorted { $0.rating.rawValue > $1.rating.rawValue || ($0.rating == $1.rating && $0.visitDate > $1.visitDate) }
        let loved = byRating.filter { $0.rating.rawValue >= Rating.goBack.rawValue && seen.insert($0.place.id).inserted }.prefix(8).map { Cand($0.place) }
        let disliked = byRating.reversed().filter { $0.rating.rawValue <= Rating.meh.rawValue && seen.insert($0.place.id).inserted }.prefix(6).map { Cand($0.place) }
        let t = TastePrefs.shared, c = t.counts
        let body = Body(city: candidates.first?.0.city ?? "", candidates: candidates.map { Cand($0.0, website: $0.1) },
                        loved: Array(loved), disliked: Array(disliked),
                        prefs: .init(budget: t.budget.rawValue, newcomer: t.newcomer, style: t.style.rawValue),
                        notForMe: .init(tooCasual: c.tooCasual, mall: c.mall, pricey: c.pricey, cuisines: c.cuisines),
                        rejected: Array(t.rejected))
        guard let out: Out = try? await API.call("POST", "/recs/rank", body: body), !out.picks.isEmpty else { return nil }
        return out.picks
    }
}
