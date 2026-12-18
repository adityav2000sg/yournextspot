import ActivityKit
import AppIntents
import Foundation

/// "Out at": while you're at a spot, the Dynamic Island holds a glowing Chili mark, and the Lock Screen offers the
/// five verdicts. One tap logs it and the activity bows out with your word on it. Started by the app when you open a
/// place you're standing in (Live Activities can only start in the foreground); ends on a verdict, on logging it any
/// other way, or after four hours.
struct OutNowAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 1-5 once rated (Rating's raw value); nil while you're still there.
        var verdict: Int?
    }
    let placeID: String
    let name: String
    let area: String
    /// "restaurant", "coffee" or "bar": picks the finish.
    let kind: String
    let since: Date
}

/// A verdict tapped on the Lock Screen or in the expanded Island. Runs in the app's process (LiveActivityIntent),
/// which logs it through the hook the app sets at launch.
struct OutNowVerdictIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Give it a verdict"
    static var isDiscoverable = false
    @Parameter(title: "Place") var placeID: String
    @Parameter(title: "Verdict") var verdict: Int

    init() {}
    init(placeID: String, verdict: Int) { self.placeID = placeID; self.verdict = verdict }

    func perform() async throws -> some IntentResult {
        await OutNowBridge.rate(placeID, verdict)
        return .result()
    }
}

/// Set by the app; nil in the widget extension, which never runs the intent.
enum OutNowBridge {
    @MainActor static var onRate: ((String, Int) async -> Void)?
    @MainActor static func rate(_ id: String, _ v: Int) async {
        if let onRate { await onRate(id, v) }
        // Show the word for a moment, then go.
        for a in Activity<OutNowAttributes>.activities where a.attributes.placeID == id {
            await a.update(ActivityContent(state: .init(verdict: v), staleDate: nil))
            await a.end(ActivityContent(state: .init(verdict: v), staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(8)))
        }
    }
}
