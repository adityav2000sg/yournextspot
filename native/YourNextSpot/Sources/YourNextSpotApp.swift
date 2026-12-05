import SwiftUI

@main
struct YourNextSpotApp: App {
    @AppStorage("appearance") private var appearance = 0
    init() { BrandFonts.register() }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(Store.shared)
                .tint(Theme.primary)
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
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

/// Where a navigation push can go.
enum Route: Hashable {
    case place(Place)
    case map
}

struct RootView: View {
    @State private var tab = Launch.value("-tab") ?? "home"
    @State private var onboarding = Launch.has("-onboarding")

    var body: some View {
        if Launch.has("-logos") {
            LogoBoardView()
        } else if let id = Launch.value("-board"), let d = BrandDirection.all.first(where: { $0.id == id }) {
            BrandBoardView(direction: d)
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "map", value: "home") { HomeView() }
            Tab("Friends", systemImage: "person.2", value: "friends") { FriendsView() }
            Tab("Passport", systemImage: "globe.europe.africa", value: "passport") { PassportView() }
        }
        .fullScreenCover(isPresented: $onboarding) { OnboardingView { onboarding = false } }
    }
}

/// Shared top bar: title on the left, search and profile on the right.
struct TopBar: View {
    @EnvironmentObject var store: Store
    let title: String
    var subtitle: String? = nil
    var cityMenu = false
    @Binding var showSearch: Bool
    @Binding var showProfile: Bool
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    BrandMark(direction: BrandDirection.all[0], size: 14, color: Theme.primary, cutout: Theme.ground)
                    if let subtitle { Text(subtitle).font(Typo.secondary).foregroundStyle(.secondary) }
                }
                if cityMenu {
                    Menu {
                        ForEach(store.cities) { c in
                            Button { withAnimation(.snappy) { store.cityID = c.id } } label: {
                                if c.id == store.cityID {
                                    Label("\(c.flag) \(c.name)", systemImage: "checkmark")
                                } else {
                                    Text("\(c.flag) \(c.name)")
                                }
                            }
                        }
                        Divider()
                        Button { showSearch = true } label: { Label("Somewhere new? Just search it", systemImage: "airplane") }
                    } label: {
                        HStack(spacing: 6) {
                            Text(title).font(Typo.largeTitle).foregroundStyle(.primary)
                            Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.primary)
                        }
                    }
                } else {
                    Text(title).font(Typo.largeTitle)
                }
            }
            Spacer()
            RoundIconButton(icon: "magnifyingglass", label: "Search and add") { showSearch = true }
            Button { showProfile = true } label: {
                Text("A").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.primary, in: Circle())
            }
            .accessibilityLabel("Profile")
        }
    }
}

extension View {
    /// Destinations every tab can push to.
    func appDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .place(let p): PlacePage(place: p)
            case .map: FullMapView()
            }
        }
    }
}
