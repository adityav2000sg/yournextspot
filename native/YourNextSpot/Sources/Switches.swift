import Foundation

// MARK: - Turned off from the server, without an update
//
// GET /switches, no sign-in: { "switches": { "booking": false } }. Everybody gets it as Chili opens, signed in or not, and the
// last answer is kept for when there's no signal. A name that isn't in it, a server that doesn't know the page yet or an answer
// that can't be read leaves a feature as this version ships it.
//
// Only for turning off what broke, and back on what Apple has seen working in review (its rule 2.5.19): never to hide
// something new. What's read here is looked at again each time a page is drawn, so nobody's open page is pulled away.

enum Switches: String, CaseIterable {
    /// Ask takes bookings, and Book on a place's page does more than list ways to book (Tables.isOn).
    case booking
    /// Chats with friends and crews (Chats.isOn). The countries without chats stay without them whatever this says.
    case chats
    /// Photos from the past, looked through for places (PastFinds.on).
    case pastPlaces
    /// Dishes read from a place's own website (MenuReader.readsSites).
    case siteDishes
    /// Making and changing a trip (TripMakeView). Trips already made stay, and so does the Trips tab.
    case trips
    /// Pick for me: one place behind a door (SurpriseReveal). Find a spot and Pick with friends stay.
    case pickForMe

    /// As this version ships it.
    var normally: Bool { self != .siteDishes }
    var isOn: Bool { Self.decide(self, kept: UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Bool]) }

    static func decide(_ s: Switches, kept: [String: Bool]?) -> Bool {
        #if DEBUG
        // Tests: -off booking, as if the server had said so.
        if Launch.value("-off") == s.rawValue { return false }
        #endif
        return kept?[s.rawValue] ?? s.normally
    }

    private static let key = "switches"
    private struct Answer: Decodable { let switches: [String: Bool] }
    @MainActor private static var asked = Date.distantPast

    /// As Chili opens, and when it's come back to, at most every ten minutes.
    @MainActor static func load() async {
        guard !AppConfig.demo, Date.now.timeIntervalSince(asked) > 600 else { return }
        asked = .now
        guard let a: Answer = try? await API.call("GET", "/switches", timeout: 8) else { asked = .distantPast; return }   // no signal: asked again the next time
        let chatted = Switches.chats.isOn
        UserDefaults.standard.set(a.switches, forKey: key)
        if Switches.chats.isOn != chatted { await Chats.shared.countryChanged() }
    }
}
