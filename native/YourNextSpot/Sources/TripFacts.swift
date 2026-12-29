#if !APPCLIP
import Foundation

// MARK: - What a trip led to. Worked out here only, for Trips, the trip's own page and Passport.

extension Facts {
    /// The planned places they went to, each with their latest visit: the same place, from the day before the trip to the day
    /// after it, and not before it was planned. A visit counts once it's logged, like every other visit.
    static func went(_ t: BuiltTrip, _ vs: [Visit]) -> [String: Visit] {
        guard t.cancelled == nil else { return [:] }
        let from = max(TripDay(t.made, .current), t.first.adding(-1)), to = t.last.adding(1)
        let then = vs.filter { v in guard let d = TripDay(key: v.day ?? Visit.dayKey(v.visitDate)) else { return false }; return d >= from && d <= to }
        guard !then.isEmpty else { return [:] }
        var out: [String: Visit] = [:]
        for s in t.spots where out[s.id] == nil {
            out[s.id] = then.filter { v in
                v.place.id == s.id || (TripCalendar.km(v.place.lat, v.place.lng, s.lat, s.lng) < 0.25 && PlaceSearch.sameName(v.place.name, s.name))
            }.max { newer($1, $0) }
        }
        return out
    }
    /// How many different places a trip has planned.
    static func planned(_ t: BuiltTrip) -> Int { Set(t.spots.map(\.id)).count }
    /// Every place a trip sent them to, each once.
    static func sent(_ ts: [BuiltTrip], _ vs: [Visit]) -> Int { Set(ts.flatMap { went($0, vs).values.map { Outlet.key($0.place) } }).count }
}

extension TripDay {
    /// "2026-12-14", as visits keep their day.
    init?(key: String) {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        self.init(p[0], p[1], p[2])
    }
}
#endif
