import SwiftUI

/// A place as one picture: its photo with the name on it, or its street over its kind's colour. No white under it and no
/// second card round it. The words start on one line at the left, and a long name takes the room it needs.
struct SpotTile<Lead: View>: View {
    let place: Place
    var line: String? = nil
    /// A second line, in bold: what to get.
    var strong: String? = nil
    /// Somebody's own words about it.
    var quote: String? = nil
    var height: CGFloat = 252
    var step: TypoStep = .large
    /// Only this photo, or none: a page other people see never picks one of yours by itself.
    var given: TilePhoto? = nil
    /// Over the name: a verdict. On the picture it would cover the pin.
    @ViewBuilder var lead: Lead
    @State private var photo: UIImage?
    @State private var words: CGFloat = 0

    private static var side: CGFloat { 16 }
    private var pictureSize: CGSize { CGSize(width: 780, height: 560) }

    init(place: Place, line: String? = nil, strong: String? = nil, quote: String? = nil, height: CGFloat = 252, step: TypoStep = .large, given: TilePhoto? = nil, @ViewBuilder lead: () -> Lead) {
        self.place = place; self.line = line; self.strong = strong; self.quote = quote; self.height = height; self.step = step; self.given = given; self.lead = lead()
        _photo = State(initialValue: given == nil ? PlaceImages.shared.ready(place, size: CGSize(width: 780, height: 560)) : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        // A street needs some room over the words, a photo a little less.
        Color.clear.frame(height: 96)
        VStack(alignment: .leading, spacing: 4) {
            lead.padding(.bottom, 4)
            FullName(place.name, step: step)
            if let line { Text(line).font(.system(.subheadline)).opacity(0.88) }
            if let strong { Text(strong).font(.system(.body, weight: .semibold)) }
            if let quote { Text(verbatim: "\u{201C}\(quote)\u{201D}").font(.system(.body)).padding(.top, 4) }
        }
        .foregroundStyle(Ember.paper).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        .padding(Self.side)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .background {
            GeometryReader { g in
                let foot = max(0, g.size.height - words)
                if let photo {
                    Color.clear.overlay(Image(uiImage: photo).resizable().scaledToFill())
                        .overlay { PhotoShade(from: foot / max(1, g.size.height)) }
                } else if place.hasStreet, words > 0 {
                    VStack(spacing: 0) {
                        StreetMap(place: place).frame(height: foot)
                        KindLight(kind: place.experience)
                    }
                } else {
                    KindLight(kind: place.experience)
                }
            }
        }
        .clipShape(Corner.shape(Corner.hero))
        .contentShape(Corner.shape(Corner.hero))
        .accessibilityElement(children: .combine)
        .task(id: given) {
            guard let given else { return }
            var img: UIImage?
            if let f = given.local { img = await Task.detached { PhotoCache.large(f) }.value }
            else if let u = given.remote, let (d, _) = try? await URLSession.shared.data(from: u) { img = await Task.detached { UIImage(data: d)?.preparingForDisplay() }.value }
            if !Task.isCancelled { withAnimation(Weight.fade) { photo = img } }
        }
        .task(id: place.id) {
            guard given == nil else { return }
            guard let img = await PlaceImages.shared.image(for: place, item: nil, size: pictureSize), !Task.isCancelled else { return }
            if img !== photo { withAnimation(Weight.fade) { photo = img } }
        }
        .onReceive(PlaceImages.shared.changed) { id in
            guard given == nil, id == place.id else { return }
            Task { let img = await PlaceImages.shared.image(for: place, item: nil, size: pictureSize); withAnimation(Weight.fade) { photo = img } }
        }
    }
}

extension SpotTile where Lead == EmptyView {
    init(place: Place, line: String? = nil, strong: String? = nil, quote: String? = nil, height: CGFloat = 252, step: TypoStep = .large, given: TilePhoto? = nil) {
        self.init(place: place, line: line, strong: strong, quote: quote, height: height, step: step, given: given) { EmptyView() }
    }
}

/// The photo a page was given for a place: off this phone, or off the web.
struct TilePhoto: Equatable { var local: String? = nil, remote: URL? = nil }

/// A verdict on a picture: its mark and its words on paper, so it reads over a photo and over a street.
struct VerdictPill: View {
    let rating: Rating
    var more: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            RatingMark(rating: rating, size: 26)
            Text([rating.word, more].compactMap { $0 }.joined(separator: ", ")).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.inkOnLight)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
        .background(Ember.paper, in: Corner.shape(Corner.tile))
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
