import Foundation

/// A private count of how far first opens get: one more phone reached this screen. No account, no device id, nothing about
/// who or where; each screen is sent once per install and never waits, retries or shows an error.
enum SetupSteps {
    enum Step: String, CaseIterable { case opening, places, verdicts, reveal, picks, keep, username, share, shared, alerts, friends, done }
    private static let key = "firstOpen.counted"

    static func reached(_ step: Step) {
        guard !AppConfig.demo else { return }
        #if DEBUG
        // Test runs would drown the real numbers: only counted when pointed at another server.
        guard Launch.value("-api") != nil else { return }
        #endif
        var sent = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !sent.contains(step.rawValue) else { return }
        sent.append(step.rawValue)
        UserDefaults.standard.set(sent, forKey: key)
        // Not API.call: that would carry the sign-in along.
        var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native/setup-step"), timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpShouldHandleCookies = false
        req.httpBody = try? JSONEncoder().encode(["flow": "first-open", "step": step.rawValue])
        Task.detached(priority: .utility) { _ = try? await URLSession.shared.data(for: req) }
    }
}
