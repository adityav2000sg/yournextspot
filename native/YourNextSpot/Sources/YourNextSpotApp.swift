import SwiftUI

@main
struct YourNextSpotApp: App {
    var body: some Scene {
        WindowGroup {
            RootView().tint(Theme.primary)
        }
    }
}

enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static func has(_ flag: String) -> Bool { args.contains(flag) }
    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

struct RootView: View {
    @State private var tab = Launch.value("-tab") ?? "spots"

    var body: some View {
        TabView(selection: $tab) {
            SpotsView()
                .tabItem { Label("Spots", systemImage: "list.bullet") }
                .tag("spots")
            PassportView()
                .tabItem { Label("Passport", systemImage: "book.closed") }
                .tag("passport")
        }
    }
}
