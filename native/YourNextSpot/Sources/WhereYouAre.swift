import Foundation

/// Which place you're at, when you tap Log it. A wrong pin is worse than one more tap, so it's only named when there's no
/// real doubt. Plain rules with nothing of the phone in them: scripts/where-test.sh checks them.
enum WhereYouAre {
    struct Near: Equatable {
        let id: String
        let metres: Double
        /// One you've logged or saved: first when Chili has to ask.
        var known = false
        /// A booking there about now, or a stay Chili has already noticed.
        var expected = false
    }
    enum Guess: Equatable {
        /// This one, and the ones it could be instead.
        case sure(String, others: [String])
        case which([String])
        case none
    }

    /// `accuracy`: how far off the phone says it may be, in metres.
    static func guess(_ near: [Near], accuracy: Double) -> Guess {
        let off = max(0, accuracy), reach = min(150, 75 + off)
        let there = near.filter { $0.metres <= reach }.sorted { ($0.metres, $0.id) < ($1.metres, $1.id) }
        guard let first = there.first else { return .none }
        let asked = Array((there.filter(\.known) + there.filter { !$0.known }).map(\.id).prefix(6))
        func sure(_ id: String) -> Guess { .sure(id, others: Array(there.map(\.id).filter { $0 != id }.prefix(3))) }
        let expected = there.filter(\.expected)
        if expected.count == 1 { return sure(expected[0].id) }
        // The phone itself isn't sure which street it's on.
        guard off <= 65 else { return .which(asked) }
        guard there.count > 1 else { return first.metres <= 60 ? sure(first.id) : .which(asked) }
        // Two doors down is too close to call. It has to be the nearest by more than the phone could be wrong.
        return first.metres <= 45 && there[1].metres - first.metres >= max(25, off) ? sure(first.id) : .which(asked)
    }

    /// The day a place starts on. There now, it's now. Picked in the small hours or the morning from somewhere else, a
    /// restaurant or a bar was last night. It's written out on the card and can be changed.
    static func day(now: Date, there: Bool, evenings: Bool, calendar: Calendar = .current) -> Date {
        guard !there, evenings, calendar.component(.hour, from: now) < 11,
              let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
              let night = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: yesterday) else { return now }
        return night
    }
}
