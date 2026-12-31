#if !APPCLIP
import SwiftUI

/// Trips are kept with the account, so a new phone has them. The phone's copy is the one people use; this only carries
/// changes up and other phones' changes down. The later change of a trip wins.
/// A table that came from the calendar never goes up: events stay on the phone they were read on.
extension BuiltTrips {
    private struct Up: Encodable { let changedAt: String; let trip: BuiltTrip }
    private struct Answer: Decodable { let trips: [Kept] }
    /// One trip as the account has it. One this version can't read is left alone, never taken for a deleted one.
    private struct Kept: Decodable {
        enum Copy { case trip(BuiltTrip), deleted, unreadable }
        let id: String, changedAt: Date, copy: Copy
        enum Keys: CodingKey { case id, changedAt, trip }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: Keys.self)
            id = try c.decode(String.self, forKey: .id)
            changedAt = try c.decode(Date.self, forKey: .changedAt)
            if try c.decodeNil(forKey: .trip) { copy = .deleted } else if let t = try? c.decode(BuiltTrip.self, forKey: .trip) { copy = .trip(t) } else { copy = .unreadable }
        }
    }

    /// Up first, then down. Safe to call as often as you like: one runs at a time, and a change made meanwhile goes round again.
    func sync() async {
        guard keeps, API.token != nil, let who = Session.shared.user?.id else { return }
        guard !syncing else { again = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            again = false
            guard await up(who), await down(who) else { return }
        } while again && Session.shared.user?.id == who
    }

    /// False when there's no point going on: no connection, a busy server, or someone else has signed in.
    private func up(_ who: String) async -> Bool {
        for (id, at) in gone(who) {
            guard await done({ let _: API.Empty = try await API.call("DELETE", "/me/trips/\(id)", query: ["changedAt": Self.stamp(at)]) }), Session.shared.user?.id == who else { return false }
            setGone(id, nil, who)
        }
        for id in waiting {
            guard let t = all.first(where: { $0.id == id }) else { waiting.remove(id); continue }
            guard await done({ let _: API.Empty = try await API.call("PUT", "/me/trips/\(id)", body: Up(changedAt: Self.stamp(t.at), trip: t.forAccount)) }), Session.shared.user?.id == who else { return false }
            // Changed again while it was on its way: it goes up once more.
            if all.first(where: { $0.id == id })?.at ?? t.at == t.at { waiting.remove(id) } else { again = true }
        }
        return true
    }
    /// Sent, or refused for good (asking again wouldn't change that; the phone keeps its copy).
    private func done(_ send: () async throws -> Void) async -> Bool {
        do { try await send(); return true } catch let e as APIError { if case .server = e { return !e.retryable }; return false } catch { return false }
    }

    private func down(_ who: String) async -> Bool {
        guard let a: Answer = try? await API.call("GET", "/me/trips"), Session.shared.user?.id == who else { return false }
        let mine = gone(who)
        var next = all
        for k in a.trips where !waiting.contains(k.id) && mine[k.id] == nil {
            let i = next.firstIndex { $0.id == k.id }
            switch k.copy {
            case .unreadable: continue
            case .deleted: if let i { next.remove(at: i) }
            case .trip(var t):
                t.changed = k.changedAt
                guard let i else { next.append(t); continue }
                // The stamp loses a thousandth or so on the way: the same change isn't a newer one.
                if k.changedAt > next[i].at.addingTimeInterval(0.01) { next[i] = t.withTables(of: next[i]) }
            }
        }
        if next != all { take(next) }
        return true
    }

    private static func stamp(_ d: Date) -> String { d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    // MARK: Deleted here, not yet there. Kept by account, so it still goes up after signing out and in again.

    private func key(_ who: String) -> String { "trips.gone." + who }
    func gone(_ who: String) -> [String: Date] { UserDefaults.standard.dictionary(forKey: key(who)) as? [String: Date] ?? [:] }
    func setGone(_ id: String, _ at: Date?, _ who: String) {
        var g = gone(who); g[id] = at
        if g.isEmpty { UserDefaults.standard.removeObject(forKey: key(who)) } else { UserDefaults.standard.set(g, forKey: key(who)) }
    }
    static func forgetGone(_ who: String) { UserDefaults.standard.removeObject(forKey: "trips.gone." + who) }
}

/// On signing in, on opening, and each time Chili comes back to the front.
struct TripSyncHook: ViewModifier {
    @ObservedObject private var session = Session.shared
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.task(id: "\(session.user?.id ?? "")|\(phase == .active)") { if phase == .active { await BuiltTrips.shared.sync() } }
    }
}

extension BuiltTrip {
    /// When it last changed.
    var at: Date { changed ?? cancelled ?? made }
    /// Without anything read from the calendar: no table, no event, and not that a place is close to one.
    var forAccount: BuiltTrip {
        var t = self
        t.days = days.map(\.withoutCalendar)
        return t
    }
    /// This trip as another phone changed it, with the tables this phone had on those days.
    func withTables(of mine: BuiltTrip) -> BuiltTrip {
        var t = self
        for i in t.days.indices {
            guard let was = mine.days.first(where: { $0.day == t.days[i].day }) else { continue }
            t.days[i].fixed = was.fixed
            for k in t.days[i].meals.indices { t.days[i].meals[k].near = was.meals.first { $0.id == t.days[i].meals[k].id && $0.at == t.days[i].meals[k].at }?.near }
            for m in was.meals where m.spot == nil && !t.days[i].meals.contains(where: { $0.slot == m.slot }) {
                // Where it sat in the day.
                let before = was.meals.prefix { $0 != m }.map(\.slot)
                let at = t.days[i].meals.lastIndex { before.contains($0.slot) }.map { $0 + 1 } ?? 0
                t.days[i].meals.insert(m, at: at)
            }
        }
        return t
    }
}
#endif
