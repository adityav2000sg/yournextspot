import SwiftUI
import MapKit

/// One place on a small map of where somebody goes, and the page a tap on it opens.
struct WholePin: Identifiable {
    let place: Place
    /// "Loved it, 12 December", or who from the crew went.
    let line: String
    let route: Route
    /// A face instead of the kind of place, on a crew's map.
    var who: Friend? = nil
    var id: String { place.id }
}

extension View {
    /// A small map on a page is a picture. This is the way into it: tapped anywhere, it fills the screen, and every pin opens.
    func opensWhole(_ title: String, _ pins: [WholePin], _ start: MapCameraPosition) -> some View { modifier(OpensWhole(title: title, pins: pins, start: start)) }
}

private struct OpensWhole: ViewModifier {
    let title: String, pins: [WholePin], start: MapCameraPosition
    @State private var opened = false
    func body(content: Content) -> some View {
        Button { opened = true } label: {
            content.allowsHitTesting(false)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                        .frame(width: 44, height: 44).glass(Circle(), dark: false).padding(12)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("map.whole").accessibilityHint("Full screen")
        .fullScreenCover(isPresented: $opened) { WholeMapPage(title: title, pins: pins, start: start) }
    }
}

private struct WholeMapPage: View {
    let title: String, pins: [WholePin]
    @State private var camera: MapCameraPosition
    @State private var scale: Double = 0
    @State private var width: CGFloat = 0
    /// What was tapped: one place, or a few that stand on the same spot.
    @State private var picked: [String] = []
    @Environment(\.dismiss) private var dismiss
    init(title: String, pins: [WholePin], start: MapCameraPosition) { self.title = title; self.pins = pins; _camera = State(initialValue: start) }

    var body: some View {
        NavigationStack {
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                ForEach(PinBunch.make(pins.map(\.place), scale: scale) { _ in 32 }) { b in
                    Annotation(b.only?.name ?? "", coordinate: b.centre, anchor: .bottom) {
                        Button { tap(b) } label: { look(b).frame(minWidth: 44, minHeight: 44, alignment: .bottom).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(b.only?.name ?? b.voice).accessibilityIdentifier(b.only == nil ? "map.whole.several" : "map.whole.pin")
                    }
                    .annotationTitles(pins.count <= 24 ? .automatic : .hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll)).mapControlVisibility(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onMapCameraChange { c in if width > 0 { withAnimation(Weight.fade) { scale = c.rect.width / width } } }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !picked.isEmpty { card.transition(.opacity) } }
            .background(Theme.ground)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .appDestinations()
        }
    }

    @ViewBuilder private func look(_ b: PinBunch) -> some View {
        if let p = b.only {
            Group {
                if let who = pins.first(where: { $0.id == p.id })?.who {
                    FacePin(who: who)
                } else { StandingPin(face: .been(p.experience), size: 32) }
            }
            .scaleEffect(picked.contains(p.id) ? 1.2 : 1, anchor: .bottom)
        } else { StandingPin(face: .count(b.places.count), size: 32) }
    }

    private func tap(_ b: PinBunch) {
        if let p = b.only { withAnimation(Weight.fade) { picked = picked == [p.id] ? [] : [p.id] }; return }
        switch b.pick {
        case .several(let all): withAnimation(Weight.fade) { picked = all.map(\.id) }
        default: withAnimation(.smooth(duration: 0.6)) { picked = []; camera = .region(b.region) }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            ForEach(Array(pins.filter { picked.contains($0.id) }.prefix(4).enumerated()), id: \.element.id) { i, p in
                if i > 0 { Hairline() }
                NavigationLink(value: p.route) {
                    HStack(spacing: 16) {
                        PlaceThumb(place: p.place, size: CGSize(width: 150, height: 150), corner: 12).frame(width: 52, height: 52).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
                            if !p.line.isEmpty { Text(p.line).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        EmberChevron()
                    }
                    .padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("map.whole.open")
            }
        }
        .padding(.horizontal, Theme.margin).readableColumn().background(Theme.ground)
    }
}
