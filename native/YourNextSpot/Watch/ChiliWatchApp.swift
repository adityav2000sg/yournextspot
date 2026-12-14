import SwiftUI
import WatchConnectivity

@main
struct ChiliWatchApp: App {
    @StateObject private var link = WatchLink.shared
    init() { WatchLink.shared.activate() }
    var body: some Scene {
        WindowGroup {
            WatchHome()
                .environmentObject(link)
                .tint(WatchEmber.ember)
        }
        // A new picture from the phone can wake the app in the background (for the complication).
        .backgroundTask(.watchConnectivity) { _ in
            await MainActor.run { WatchLink.shared.activate() }
            // Stay awake until what's on its way has arrived (ten seconds at most).
            for _ in 0..<20 where WCSession.default.hasContentPending {
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
