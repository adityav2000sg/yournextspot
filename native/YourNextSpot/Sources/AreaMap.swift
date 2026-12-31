#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - A city or an area, as a picture of its map
//
// Framed on the places someone went to there. Apple's name is at its foot, so nothing is laid over the bottom left, and it's
// never smaller than 160 across, where Apple would leave its name off. Kept in memory only, like every map.

struct AreaMap: View {
    let id: String
    let at: [CLLocationCoordinate2D]
    /// A whole city is drawn from further off: close in, Apple writes its name so large that the edge cuts it.
    var city = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @State private var drawn: UIImage?
    private static let kept: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 30_000_000; return c }()

    var body: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width.rounded(), height: g.size.height.rounded())
            let key = "\(id)|\(at.count)|\(Int(size.width))x\(Int(size.height))|\(scheme == .dark)"
            ZStack {
                Theme.ground
                Ember.wash
                if let image = drawn ?? Self.kept.object(forKey: key as NSString) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height, alignment: .bottomLeading).clipped().transition(.opacity)
                }
            }
            .task(id: key) {
                guard size.width > 40, size.height > 40, !at.isEmpty else { return }
                if let have = Self.kept.object(forKey: key as NSString) { drawn = have; return }
                for wait in [2.0, 8, 0] {
                    if let i = await Self.draw(at, size, city: city, dark: scheme == .dark, scale: scale) {
                        Self.kept.setObject(i, forKey: key as NSString, cost: Int(size.width * size.height * scale * scale * 4))
                        if !Task.isCancelled { withAnimation(Weight.fade) { drawn = i } }
                        return
                    }
                    if Task.isCancelled { return }
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private static func draw(_ at: [CLLocationCoordinate2D], _ size: CGSize, city: Bool, dark: Bool, scale: CGFloat) async -> UIImage? {
        let o = MKMapSnapshotter.Options()
        o.size = size
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = dark ? .dark : .light; $0.displayScale = min(3, scale) }
        let look = MKStandardMapConfiguration(elevationStyle: .flat)
        look.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = look
        var r = GuideMap.region(GuideLayout.framed(at.map { ($0.latitude, $0.longitude) }).map { at[$0] })
        let least = city ? 0.14 : 0.012
        r.span = .init(latitudeDelta: max(least, r.span.latitudeDelta), longitudeDelta: max(least, r.span.longitudeDelta))
        o.region = r
        return try? await MKMapSnapshotter(options: o).start().image
    }
}

/// A city or an area to tap: its map, and its name on Chili's red under it.
struct MapTile<End: View>: View {
    let id: String
    let at: [CLLocationCoordinate2D]
    let title: String
    var line: String? = nil
    var step: TypoStep = .title
    var map: CGFloat = 140
    var pro = false
    var city = false
    /// Two side by side: the end goes on the map, so the name has the whole width.
    var narrow = false
    @ViewBuilder var end: End

    var body: some View {
        VStack(spacing: 0) {
            AreaMap(id: id, at: at, city: city).frame(height: map)
                .overlay(alignment: .topTrailing) { if narrow { end.padding(12) } }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    FullName(title, step: step)
                    if let line { Text(line).font(.system(.subheadline)).opacity(0.88) }
                    if pro { ProPill() }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !narrow { end }
            }
            .foregroundStyle(Ember.paper).padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { KindLight(kind: .restaurant) }
        }
        .clipShape(Corner.shape(Corner.card)).contentShape(Corner.shape(Corner.card))
        .accessibilityElement(children: .combine)
    }
}

/// Two by two, each pair as tall as the taller one, and one left over takes the whole width. One above the other at the largest text sizes.
struct Pairs<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    @ViewBuilder let tile: (Item) -> Tile
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let across = typeSize.isAccessibilitySize ? 1 : 2
        VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: items.count, by: across)), id: \.self) { i in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(items[i..<min(i + across, items.count)]) { tile($0).frame(maxWidth: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Plays something.
struct PlayDisc: View {
    var side: CGFloat = 44
    /// On a map, where paper would be lost.
    var onMap = false
    var body: some View {
        Image(systemName: "play.fill").scaledFont(side * 0.4, .bold, cap: 1.2).foregroundStyle(onMap ? Ember.paper : Theme.inkOnLight)
            .frame(width: side, height: side).background(onMap ? Ember.yes : Ember.paper, in: Circle()).accessibilityHidden(true)
    }
}

extension Collection where Element == Visit {
    /// Where they were, for a map.
    var points: [CLLocationCoordinate2D] { compactMap { $0.place.hasStreet ? $0.place.coordinate : nil } }
}
#endif
