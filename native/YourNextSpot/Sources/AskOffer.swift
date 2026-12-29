import Foundation

// MARK: - When Ask may bring up Pro by itself
//
// Once an answer has been useful: they opened a place from it and came back. How often is ProTiming's say, shared with every
// other offer nobody tapped for. Pure: scripts/ask-offer-test.swift.

enum AskOffer {
    /// The moment they're back on the answer.
    struct Moment {
        /// It really answered something: not "I can't help", an allergy, "nothing found" or no signal.
        var answered: Bool
        /// It came with something Ask couldn't vouch for. That's no time to sell.
        var cautious: Bool
        /// They opened a place from this answer, not an earlier one.
        var opened: Bool
        /// Told in this visit to Chili that the free ones are gone, or shown the price for it.
        var limited: Bool
        /// ProNudge says one may come up at all.
        var allowed: Bool
        /// Their account and the prices were read while they were on the place's page. Later would land on them mid-sentence.
        var ready: Bool
        /// Asking something else already, or something is on top.
        var busy: Bool
    }

    static func shows(_ m: Moment) -> Bool {
        m.answered && !m.cautious && m.opened && !m.limited && m.allowed && m.ready && !m.busy
    }

    /// Back within five minutes, it's still the same visit to Chili, as in ProNudge.
    static func isNewVisit(away: Date?, now: Date) -> Bool { away.map { now.timeIntervalSince($0) > 300 } ?? false }
}
