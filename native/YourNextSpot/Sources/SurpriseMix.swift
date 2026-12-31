import Foundation

// MARK: - Whose idea a surprise is. Pure: scripts/surprise-mix-test.swift.
//
// Most surprises are places nobody you know has been to and you haven't saved. A friend's favourite, or one off your own
// hit list, comes round about one time in five: never first, and never within three picks of the last one.

enum SurpriseMix {
    /// `history`: what the last picks were, newest first, true for one you or a friend already had. `roll`: 0 to 1.
    static func familiar(history: [Bool], roll: Double) -> Bool {
        history.count >= 3 && !history.prefix(3).contains(true) && roll < 0.5
    }

    static let key = "surprise.mix"
    static var history: [Bool] { UserDefaults.standard.array(forKey: key) as? [Bool] ?? [] }
    static func remember(familiar: Bool) { UserDefaults.standard.set(Array(([familiar] + history).prefix(6)), forKey: key) }
}
