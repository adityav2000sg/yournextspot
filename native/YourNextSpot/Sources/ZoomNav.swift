import SwiftUI

/// Opening a place, friend, list or the map grows the next page out of the tile you tapped, and going back
/// shrinks it into that tile again (you can also pull the page down to close it). Pages reached any other way
/// keep the ordinary push.
@MainActor final class ZoomSources {
    /// The tile each destination was last opened from. A place can be on screen twice (Lately and Your best),
    /// so every tile has its own id and the tap says which one it was.
    var last: [Route: UUID] = [:]
    /// The tile a sheet or full-screen page was last opened from by a tap ("recommend", "showdown"...).
    /// Cleared when that page closes, so one opened by a link or a notification never zooms from nowhere.
    var tile: String?
}

extension EnvironmentValues {
    @Entry var zoomSpace: Namespace.ID? = nil
    @Entry var zoomSources: ZoomSources? = nil
    /// This page grew out of a tile, so pulling it down closes it, unless it's one you pull to refresh (see PullStaysHere).
    @Entry var grewFromTile = false
}

/// A page that grew out of a tile closes when it's pulled down, and that beat pull to refresh: "Your spots" shut instead of
/// refreshing. On a page that refreshes, the pull that closes is switched off. The swipe back from the edge, the pinch and
/// the back button still close it. Should iOS ever name that pull differently, the page closes on a pull again, no worse.
struct PullStaysHere: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) {}

    final class Host: UIViewController {
        override func loadView() { let v = UIView(); v.isUserInteractionEnabled = false; view = v }
        // From the moment it starts to open: the page has only "appeared" once it's done growing, and a quick pull before
        // that still closed it. iOS adds the gesture somewhere along the way, so it's looked for a few times.
        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            off()
            for wait in [0, 0.05, 0.15, 0.3, 0.5, 0.8] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.off() } }
        }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); off() }
        private func off() {
            guard let nav = navigationController, nav.viewControllers.count > 1 else { return }
            var page: UIViewController = self
            while let p = page.parent, p !== nav { page = p }
            for g in page.view.gestureRecognizers ?? [] where g.name?.hasSuffix("ZoomInteractiveDismissSwipeDown") == true { g.isEnabled = false }
        }
    }
}

/// Pull a page down (or swipe it back) and let go halfway: the page stays, but its bar was left the way the tab behind it
/// wants it, hidden, and Back, share and save were gone until you opened it again. Back on screen, the page puts its bar back.
struct BarStays: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) {}

    final class Host: UIViewController {
        override func loadView() { let v = UIView(); v.isUserInteractionEnabled = false; view = v }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            put()
            // SwiftUI may still be settling the bar for the page that didn't come.
            DispatchQueue.main.async { [weak self] in self?.put() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.put() }
        }
        private func put() {
            // It says it's showing, but it's clear and the page has moved up under the clock.
            guard let nav = navigationController, nav.isNavigationBarHidden || nav.navigationBar.alpha < 1, nav.transitionCoordinator == nil else { return }
            var page: UIViewController = self
            while let p = page.parent, p !== nav { page = p }
            guard nav.topViewController === page else { return }
            // Already "shown", so showing it does nothing: off and on again.
            if !nav.isNavigationBarHidden { nav.setNavigationBarHidden(true, animated: false) }
            nav.setNavigationBarHidden(false, animated: false)
        }
    }
}

/// A NavigationLink whose page zooms out of it.
struct ZoomLink<Label: View>: View {
    let value: Route
    @ViewBuilder let label: () -> Label
    @Environment(\.zoomSpace) private var space
    @Environment(\.zoomSources) private var sources
    @State private var id = UUID()

    var body: some View {
        if let space, let sources {
            // No clip on the source: a rounded clip shaved the ends off text links ("By country…", "verdicts").
            // Tiles and photos round their own corners.
            NavigationLink(value: value, label: label)
                .matchedTransitionSource(id: id, in: space)
                .simultaneousGesture(TapGesture().onEnded { sources.last[value] = id })
        } else {
            NavigationLink(value: value, label: label)
        }
    }
}

extension View {
    /// Pages pushed inside a sheet slide in the ordinary way. Zooming there blinked the whole sheet out and popped
    /// it back in (Boss, on calendar bookings), going in and coming back.
    func plainPushes() -> some View { environment(\.zoomSpace, nil) }

    /// A tile that opens a sheet or full-screen page, which grows out of it (see zoomFrom).
    func zoomTile(_ key: String, corner: CGFloat = 20) -> some View { modifier(ZoomTile(key: key, corner: corner)) }
    /// A sheet or full-screen page that grows out of the tile with this key, when that tile is what was tapped.
    func zoomFrom(_ key: String) -> some View { modifier(ZoomFrom(key: key)) }
}

private struct ZoomTile: ViewModifier {
    let key: String, corner: CGFloat
    @Environment(\.zoomSpace) private var space
    @Environment(\.zoomSources) private var sources
    func body(content: Content) -> some View {
        if let space, let sources, corner == 0 {
            // No clip at all, for round actions whose labels and glow sit outside a tile.
            content
                .matchedTransitionSource(id: key, in: space)
                .simultaneousGesture(TapGesture().onEnded { sources.tile = key })
        } else if let space, let sources {
            content
                .matchedTransitionSource(id: key, in: space) { $0.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous)) }
                .simultaneousGesture(TapGesture().onEnded { sources.tile = key })
        } else {
            content
        }
    }
}

private struct ZoomFrom: ViewModifier {
    let key: String
    @Environment(\.zoomSpace) private var space
    @Environment(\.zoomSources) private var sources
    func body(content: Content) -> some View {
        if let space, let sources, sources.tile == key {
            content.navigationTransition(.zoom(sourceID: key, in: space))
                .onDisappear { if sources.tile == key { sources.tile = nil } }
        } else {
            content
        }
    }
}

/// The page for a route: zooms from the tile it was opened from, if there was one.
struct ZoomDestination<Content: View>: View {
    let route: Route
    @ViewBuilder let content: () -> Content
    @Environment(\.zoomSpace) private var space
    @Environment(\.zoomSources) private var sources

    /// The full map and a visit have their own buttons and no bar.
    private var hasBar: Bool { switch route { case .map, .mapAt, .visit: false; default: true } }

    var body: some View {
        if let space, let id = sources?.last[route] {
            content().background { if hasBar { BarStays().accessibilityHidden(true) } }.environment(\.grewFromTile, true).navigationTransition(.zoom(sourceID: id, in: space))
        } else {
            content()
        }
    }
}
