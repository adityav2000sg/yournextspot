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

    var body: some View {
        if let space, let id = sources?.last[route] {
            content().navigationTransition(.zoom(sourceID: id, in: space))
        } else {
            content()
        }
    }
}
