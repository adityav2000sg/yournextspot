import Foundation

// MARK: - A stop where Chili can't tell which place

/// You settled somewhere with several places to eat or drink around: a mall, a food court, a packed street. The nearest one
/// is usually the wrong one there, so no name is guessed. Chili asks whether you were out, and a tap opens the list to pick from.
struct Stop: Codable, Hashable {
    let lat: Double, lng: Double
    let at: Date
    /// The mall, market or terminal, when Apple's map names one.
    var area: String? = nil
}

/// When that question may be asked. Plain rules with nothing of the phone in them, so they can be checked off it.
enum StopRules {
    /// The same spot, as far as a phone indoors can tell.
    static let same: Double = 150
    /// How long Chili watches before it asks anywhere: long enough to have seen home and work.
    static let learning: TimeInterval = 3 * 86400

    /// Lunch or dinner. A stop at any other hour is far more often shopping, work or home.
    static func mealtime(hour: Int) -> Bool { (11..<15).contains(hour) || (18..<22).contains(hour) }

    static func metres(_ a: Stop, _ b: Stop) -> Double {
        let r = 6_371_000.0, p = Double.pi / 180
        let dLat = (b.lat - a.lat) * p, dLng = (b.lng - a.lng) * p
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * p) * cos(b.lat * p) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// - `seen`: every stop the phone noticed lately, this one or not.
    /// - `asked`: the stops this question went out for.
    /// - `quiet`: where the answer was "I wasn't at any of them".
    /// - `logged`: where and when visits were logged.
    static func mayAsk(_ s: Stop, seen: [Stop], asked: [Stop], quiet: [Stop], logged: [Stop], calendar: Calendar = .current) -> Bool {
        guard mealtime(hour: calendar.component(.hour, from: s.at)) else { return false }
        // Told once that nothing was eaten here: never again.
        if quiet.contains(where: { metres($0, s) <= same + 50 }) { return false }
        // One of these a day, and the same spot once a fortnight.
        if asked.contains(where: { abs(s.at.timeIntervalSince($0.at)) < 20 * 3600 }) { return false }
        if asked.contains(where: { metres($0, s) <= same && abs(s.at.timeIntervalSince($0.at)) < 14 * 86400 }) { return false }
        // Not before home and work have had time to show up.
        guard let first = seen.map(\.at).min(), s.at.timeIntervalSince(first) >= learning else { return false }
        // Somewhere you keep coming back to without logging anything: home, the office, the gym.
        let month = seen.filter { $0.at < s.at && s.at.timeIntervalSince($0.at) < 30 * 86400 && metres($0, s) <= same && !calendar.isDate($0.at, inSameDayAs: s.at) }
        let days = Set(month.map { calendar.startOfDay(for: $0.at) }).filter { day in
            !logged.contains { calendar.isDate($0.at, inSameDayAs: day) && metres($0, s) <= same + 100 }
        }
        return days.count < 2
    }
}

/// What the rules need, kept on this phone only.
enum Stops {
    /// Stands in for a place's id where one stop at a time is remembered.
    static let key = "somewhere"
    static let note = "dwell-" + key

    private static func read(_ k: String) -> [Stop] {
        UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode([Stop].self, from: $0) } ?? []
    }
    private static func write(_ k: String, _ list: [Stop], keep: Int) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(list.sorted { $0.at < $1.at }.suffix(keep))), forKey: k)
    }

    static var seen: [Stop] { read("stops.seen") }
    static var asked: [Stop] { read("stops.asked") }
    static var quiet: [Stop] { read("stops.quiet") }

    static func saw(_ s: Stop) { write("stops.seen", seen.filter { s.at.timeIntervalSince($0.at) < 40 * 86400 } + [s], keep: 200) }
    static func didAsk(_ s: Stop) { write("stops.asked", asked + [s], keep: 30) }
    /// Taken back before it arrived: you left within minutes.
    static func tookBack() { write("stops.asked", Array(asked.dropLast()), keep: 30) }
    /// "I wasn't at any of them": that spot is left alone from now on.
    static func leaveAlone(_ s: Stop) { write("stops.quiet", quiet + [s], keep: 60) }
}
