#if !APPCLIP
import Foundation

// MARK: - Counting the Chili Pro screen: opened, a free week started, bought, and from where
// A count on the server, never who. Nothing waits for it, nothing shows if it fails, and it isn't tried again.

enum ProFrom: String { case trip, picks, guide, ask, hottakes, setup, settings, open, answer, home, friends, receipt, list, filter, past, tab, calendar, other }

enum ProSeen {
    enum Did: String { case seen, trial, bought }
    private struct Body: Encodable { let from: String, did: String, first: Bool }

    @MainActor static func count(_ did: Did, from: ProFrom) {
        guard !AppConfig.demo, API.token != nil, let me = Session.shared.user?.id else { return }
        // The first time ever for this person on this phone, so people can be counted apart from visits.
        let key = "pro.seen.\(did.rawValue).\(me)"
        let first = !UserDefaults.standard.bool(forKey: key)
        UserDefaults.standard.set(true, forKey: key)
        Task { _ = try? await API.send("POST", "/pro/seen", body: Body(from: from.rawValue, did: did.rawValue, first: first)) }
    }
}
#endif
