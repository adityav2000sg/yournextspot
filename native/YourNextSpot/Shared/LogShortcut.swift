import AppIntents
import Foundation

/// "Log a spot" from Control Center, the Action button or a Lock Screen control. Lives in the app and the widgets, so
/// the control can name it; it runs in the app, which sets `handler` at launch.
struct OpenLogItIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a spot"
    static let description = IntentDescription("Open Chili ready to log the place you're at, or search for it.")
    static let openAppWhenRun = true
    @MainActor static var handler: (() -> Void)?

    @MainActor func perform() async throws -> some IntentResult {
        Self.handler?()
        return .result()
    }
}
