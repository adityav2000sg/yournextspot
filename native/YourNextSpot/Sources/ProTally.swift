import SwiftUI

// MARK: - What Pro has done for you
//
// What someone really had from Chili Pro on this phone, for the film (ProFilm.swift). Counted only while they have Pro, each
// thing once. Kept per account, and never sent anywhere. Opens of their guide come from the server; only the ones since they
// went Pro count.

@MainActor
final class ProTally: ObservableObject {
    static let shared = ProTally()

    private struct Kept: Codable {
        var since = Date.now
        /// Outlet keys of the places picked for them.
        var picks: Set<String> = []
        /// Each trip's id with its cities, in the order they were planned.
        var trips: [Trip] = []
        var questions: Set<String> = [], asked = ""
        /// How often their guides had been opened when we first knew, and now.
        var opensBefore: Int?, opens = 0
    }
    private struct Trip: Codable { let id: String, cities: [String] }
    @Published private var kept = Kept()
    private var whose = ""

    private func change(_ f: (inout Kept) -> Void) {
        guard Pro.shared.active, !AppConfig.demo else { return }
        read()
        f(&kept)
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func picked(_ p: Place) { shared.change { $0.picks.insert(Outlet.key(p)) } }
    static func asked(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        shared.change { $0.questions.insert(q.lowercased()); $0.asked = q }
    }
    static func planned(_ id: String, cities: [String]) {
        shared.change { k in if !k.trips.contains(where: { $0.id == id }) { k.trips.append(Trip(id: id, cities: cities)) } }
    }
    /// How often all their guides have been opened, as the server says it.
    func guides(opened n: Int) { change { $0.opensBefore = min($0.opensBefore ?? n, n); $0.opens = n } }

    private var key: String { "pro.tally.\(Session.shared.user?.id ?? "phone")" }
    /// Another account signed in: its own counts.
    func read() {
        guard whose != key else { return }
        whose = key
        kept = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
    }

    // MARK: What there is to show

    struct Done: Equatable {
        var since = Date.now
        var picks = 0, went = 0
        /// The picks they went to and would go back to, best first.
        var loved: [String] = []
        /// How many of those there are, names shown or not.
        var lovedCount = 0
        var trips = 0, cities: [String] = []
        var questions = 0, asked = ""
        var opens = 0
        var isEmpty: Bool { picks == 0 && trips == 0 && questions == 0 && opens == 0 }
    }
    var done: Done {
        #if DEBUG
        // -proTally full, or quiet (one pick and nothing else), or none.
        switch Launch.value("-proTally") {
        case "full": return Done(since: .now - 6 * 86_400, picks: 31, went: 6, loved: ["Kinoya", "3Fils", "Orfali Bros", "Boca", "Trèsind Studio"], lovedCount: 5,
                                 trips: 2, cities: ["Tokyo", "Istanbul"], questions: 14, asked: "Somewhere quiet near DIFC, just the two of us", opens: 62)
        case "quiet": return Done(since: .now - 6 * 86_400, picks: 1)
        case "none": return Done()
        default: break
        }
        #endif
        var d = Done(since: kept.since, picks: kept.picks.count, trips: kept.trips.count, questions: kept.questions.count, asked: kept.asked,
                     opens: max(0, kept.opens - (kept.opensBefore ?? kept.opens)))
        // Somewhere they'd logged before it was picked is no find of ours.
        let from = Calendar.current.startOfDay(for: kept.since)
        let byPlace = Dictionary(grouping: Store.shared.visits.filter { kept.picks.contains(Outlet.key($0.place)) }, by: { Outlet.key($0.place) })
            .filter { $0.value.allSatisfy { $0.visitDate >= from } }
        let latest = byPlace.values.compactMap { $0.max { $0.visitDate < $1.visitDate } }
        let good = latest.filter { $0.rating.rawValue >= Rating.goBack.rawValue }.sorted { ($0.rating.rawValue, $0.visitDate) > ($1.rating.rawValue, $1.visitDate) }
        d.went = latest.count; d.lovedCount = good.count; d.loved = good.prefix(5).map(\.place.name)
        var seen = Set<String>()
        d.cities = kept.trips.reversed().flatMap(\.cities).filter { seen.insert($0.lowercased()).inserted }.prefix(3).map { $0 }
        return d
    }
}
