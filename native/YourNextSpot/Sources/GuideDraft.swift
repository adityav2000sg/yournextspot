import Foundation

// MARK: - Your guide: one city, in your name. What goes in it, worked out from your own visits.
// No screens and no network here, so the rules about what may leave the phone can be tested on their own.

/// One place as the page shows it. Dates and who you were with have no field here, so they can't be sent.
struct GuidePlace: Codable, Hashable, Identifiable {
    var key: String, name: String, kind: String
    var cuisine: String?, area: String?
    var lat: Double?, lng: Double?
    var verdict: Int
    var order: String?, vibe: String?, note: String?
    var price: Int?
    var photoId: String?
    var id: String { key }
}

/// A visit, cut down to what a guide could use.
struct GuideVisit {
    var key: String, name: String, kind: String
    var cuisine: String?, area: String?
    var lat = 0.0, lng = 0.0
    var verdict: Int
    var when: Date
    var justMe = false
    var dishes: [(name: String, star: Bool)] = []
    var vibes: [String] = []
    var note = ""
    var price: Int? = nil
    /// Photos already backed up to the account, by their id there. Newest visit first, in the order they were added.
    var photoIds: [String] = []
}

/// What you've decided about one city's guide. Kept on this phone.
struct GuideChoices: Codable, Equatable {
    var photos = false
    var notes = false
    var intro = ""
    /// Taken out by hand: never back unless you start again.
    var out: Set<String> = []
    /// Your order, best first until you move something.
    var sequence: [String] = []
    /// What to order, in your words. Empty: nothing said.
    var orders: [String: String] = [:]
    /// Your line about a place, when it isn't your visit's note.
    var lines: [String: String] = [:]
}

enum GuideDraft {
    static let lowest = 3, freePlaces = 5
    private static func clip(_ s: String, _ n: Int) -> String { String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(n)) }
    private static func some(_ s: String) -> String? { s.isEmpty ? nil : s }

    /// The whole guide, best first. "Just me" visits are gone before anything else happens. A place whose latest verdict
    /// fell below Solid isn't one you'd send a friend to.
    static func places(_ visits: [GuideVisit], _ c: GuideChoices, rank: [String: Int] = [:]) -> [GuidePlace] {
        let open = Dictionary(grouping: visits.filter { !$0.justMe }, by: \.key)
        var all: [(GuidePlace, Date)] = []
        for (key, vs) in open where !c.out.contains(key) {
            let vs = vs.sorted { $0.when > $1.when }
            guard let last = vs.first, last.verdict >= lowest, let best = vs.map(\.verdict).max() else { continue }
            var p = GuidePlace(key: key, name: clip(last.name, 160), kind: last.kind, cuisine: last.cuisine.flatMap { some(clip($0, 60)) }, area: last.area.flatMap { some(clip($0, 80)) },
                               lat: last.lat == 0 ? nil : last.lat, lng: last.lng == 0 ? nil : last.lng, verdict: min(5, best))
            p.order = some(clip(c.orders[key] ?? dish(vs) ?? "", 120))
            p.vibe = vs.lazy.flatMap(\.vibes).first.map { clip($0, 60) }
            p.price = vs.lazy.compactMap(\.price).first.map { min(4, max(1, $0)) }
            // A line written for the guide is meant for it. A visit's own note goes only when notes are on.
            p.note = some(clip(c.lines[key] ?? (c.notes ? vs.lazy.map(\.note).first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "" : ""), 240))
            p.photoId = c.photos ? vs.lazy.flatMap(\.photoIds).first : nil
            all.append((p, last.when))
        }
        let place = Dictionary(c.sequence.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return all.sorted { a, b in
            switch (place[a.0.key], place[b.0.key]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): break
            }
            if a.0.verdict != b.0.verdict { return a.0.verdict > b.0.verdict }
            let ra = rank[a.0.key] ?? .max, rb = rank[b.0.key] ?? .max
            if ra != rb { return ra < rb }
            return a.1 != b.1 ? a.1 > b.1 : a.0.name < b.0.name
        }.map(\.0)
    }

    /// The one you starred, else the one you keep having.
    static func dish(_ vs: [GuideVisit]) -> String? {
        if let s = vs.lazy.flatMap(\.dishes).first(where: { $0.star && $0.name.count > 1 }) { return s.name }
        var n: [String: (name: String, times: Int)] = [:]
        for d in vs.flatMap(\.dishes) where d.name.count > 1 { n[d.name.lowercased(), default: (d.name, 0)].times += 1 }
        return n.values.max { $0.times != $1.times ? $0.times < $1.times : $0.name > $1.name }?.name
    }

    /// Exactly what is sent, and so exactly what anyone with the link can see. Without Pro: the first five, no photos.
    static func goesOut(_ all: [GuidePlace], pro: Bool) -> [GuidePlace] {
        pro ? Array(all.prefix(100)) : all.prefix(freePlaces).map { var p = $0; p.photoId = nil; return p }
    }

    /// A guide that's already out, brought in line with your visits. It only ever takes away: nothing you haven't seen
    /// in the guide appears on a page people can open, not a new place, nor a newer visit's photo, note or dish.
    /// `known`: places and photos this phone has had. On a new phone the visits arrive after the guide does, and a place
    /// that isn't here yet hasn't been deleted.
    static func trimmed(_ out: [GuidePlace], visits: [GuideVisit], _ c: GuideChoices, known: Set<String>) -> [GuidePlace] {
        let open = Dictionary(grouping: visits.filter { !$0.justMe }, by: \.key)
        let known = known.union(visits.map(\.key)).union(visits.flatMap(\.photoIds))
        return out.compactMap { was in
            guard let vs = open[was.key]?.sorted(by: { $0.when > $1.when }), let last = vs.first else { return known.contains(was.key) ? nil : was }
            guard last.verdict >= lowest else { return nil }
            var p = was
            p.verdict = min(5, vs.map(\.verdict).max() ?? was.verdict)
            if let i = was.photoId, known.contains(i), !vs.contains(where: { $0.photoIds.contains(i) }) { p.photoId = nil }
            if let n = was.note, c.lines[was.key].map({ clip($0, 240) }) != n, !vs.contains(where: { clip($0.note, 240) == n }) { p.note = nil }
            if let o = was.order, c.orders[was.key].map({ clip($0, 120) }) != o, !vs.contains(where: { $0.dishes.contains { clip($0.name, 120).lowercased() == o.lowercased() } }) { p.order = nil }
            if let w = was.vibe, !vs.contains(where: { $0.vibes.contains { clip($0, 60) == w } }) { p.vibe = nil }
            return p
        }
    }
}

/// How a guide is set out: the first three big, then two by two. A place with something said about it gets the whole width.
enum GuideLayout {
    static let first = 3
    enum Row: Equatable { case wide(GuidePlace), pair(GuidePlace, GuidePlace) }
    static func rows(_ places: [GuidePlace]) -> [Row] {
        var out: [Row] = [], wait: GuidePlace?
        for p in places {
            let wide = p.note != nil
            if let w = wait {
                if wide { out += [.wide(w), .wide(p)]; wait = nil } else { out.append(.pair(w, p)); wait = nil }
            } else if wide { out.append(.wide(p)) } else { wait = p }
        }
        if let w = wait { out.append(.wide(w)) }
        return out
    }

    /// The places the map is framed on. One a long way out of town would shrink the whole city to a dot, so it's left out of
    /// the frame (never off the guide): further than 15 km from the middle, and more than four times as far as most.
    static func framed(_ all: [(lat: Double, lng: Double)]) -> [Int] {
        guard all.count > 3 else { return Array(all.indices) }
        func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        let c = (middle(all.map(\.lat)), middle(all.map(\.lng)))
        let far = all.map { PastRules.metres(c, ($0.lat, $0.lng)) }, limit = max(15_000, middle(far) * 4)
        return all.indices.filter { far[$0] <= limit }
    }

    /// "Get the Brown crab", and never "Get the The usual".
    static func bare(_ order: String) -> String { order.replacingOccurrences(of: #"^the\s+"#, with: "", options: [.regularExpression, .caseInsensitive]) }
}
