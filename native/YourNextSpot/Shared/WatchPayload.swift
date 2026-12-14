import Foundation

// MARK: - What the phone and the Apple Watch say to each other
//
// The watch can't read the phone's storage, so the phone sends it everything it shows, over WatchConnectivity:
// the sign-in token, the meal waiting on a verdict, the hit list near you and the month's count. Plain Codable
// values, sent as JSON data, so both sides read the same shapes. Foundation only: this file builds for iOS
// (the app, the Clip, the widgets) and watchOS (the watch app and its complication).

enum WatchPayload {
    /// The app group the watch app and its complication share (the phone's own storage never reaches the watch).
    static let appGroup = "group.com.adityavaidya.chili"
    /// Keys in WatchConnectivity dictionaries.
    static let contextKey = "context", ratedKey = "rated", monthKey = "month"

    /// The whole picture, sent as the application context: the newest one replaces the last.
    struct Context: Codable, Equatable {
        /// The session token, or nil when signed out.
        var token: String?
        /// The API origin, e.g. https://server-production-86e3bd3e.up.railway.app
        var api: String
        /// The latest meal still waiting on a verdict.
        var rate: Pending?
        /// Hit-list spots near you: open now first, then nearest.
        var nearby: [Nearby]
        var month: Month

        static let empty = Context(token: nil, api: "", rate: nil, nearby: [], month: Month(spots: 0, key: ""))
    }

    /// One meal to rate. `key` is the visit's client key, chosen on the phone, so the phone and the server can't
    /// end up with two copies of it whichever way the verdict travels. `body` is the visit as the server takes it
    /// (PUT /api/native/visits/<key>), with the verdict left to fill in.
    struct Pending: Codable, Hashable {
        var key: String
        var name: String
        /// Restaurant, Café or Bar.
        var kind: String
        /// "Last night", "Sunday", "3 Dec".
        var when: String
        var body: Data
    }

    struct Nearby: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        /// Restaurant, Café or Bar.
        var kind: String
        var metres: Double?
        /// Open now, or nil when the phone doesn't know the hours.
        var open: Bool?
        /// "Opens at 17:00", when it opens later today.
        var opensAt: String?
        var lat: Double
        var lng: Double
    }

    /// Spots logged this month. `key` is the month ("2026-12"), so a count from last month shows as none.
    struct Month: Codable, Equatable {
        var spots: Int
        var key: String
        static func key(for date: Date = .now) -> String {
            let c = Calendar.current.dateComponents([.year, .month], from: date)
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        /// The count for this month: zero once the month has turned.
        var now: Int { key == Self.key() ? spots : 0 }
    }

    /// A verdict from the watch: 1 Never, 2 Meh, 3 Solid, 4 Go back, 5 Obsessed (the phone's Rating raw values).
    struct Rated: Codable, Equatable {
        var key: String
        var verdict: Int
    }

    static func encode<T: Encodable>(_ v: T) -> Data? { try? JSONEncoder().encode(v) }
    static func decode<T: Decodable>(_ t: T.Type, _ d: Any?) -> T? {
        guard let d = d as? Data else { return nil }
        return try? JSONDecoder().decode(t, from: d)
    }
}
