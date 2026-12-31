import SwiftUI

/// A place as one picture: its photo with the name on it, or its street over its kind's colour. No white under it and no
/// second card round it. The words start on one line at the left, and a long name takes the room it needs.
struct SpotTile<Lead: View>: View {
    let place: Place
    var line: String? = nil
    /// A second line, in bold: what to get.
    var strong: String? = nil
    var height: CGFloat = 252
    var step: TypoStep = .large
    /// On the top left corner: a verdict.
    @ViewBuilder var lead: Lead
    @State private var photo: UIImage?
    @State private var words: CGFloat = 0

    private static var side: CGFloat { 16 }
    private var pictureSize: CGSize { CGSize(width: 780, height: 560) }

    init(place: Place, line: String? = nil, strong: String? = nil, height: CGFloat = 252, step: TypoStep = .large, @ViewBuilder lead: () -> Lead) {
        self.place = place; self.line = line; self.strong = strong; self.height = height; self.step = step; self.lead = lead()
        _photo = State(initialValue: PlaceImages.shared.ready(place, size: CGSize(width: 780, height: 560)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        // A street needs some room over the words, a photo a little less.
        Color.clear.frame(height: 96)
        VStack(alignment: .leading, spacing: 4) {
            FullName(place.name, step: step)
            if let line { Text(line).font(.system(.subheadline)).opacity(0.88) }
            if let strong { Text(strong).font(.system(.body, weight: .semibold)) }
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
        .overlay(alignment: .topLeading) { lead.padding(12) }
        .clipShape(Corner.shape(Corner.hero))
        .contentShape(Corner.shape(Corner.hero))
        .accessibilityElement(children: .combine)
        .task(id: place.id) {
            guard let img = await PlaceImages.shared.image(for: place, item: nil, size: pictureSize), !Task.isCancelled else { return }
            if img !== photo { withAnimation(Weight.fade) { photo = img } }
        }
        .onReceive(PlaceImages.shared.changed) { id in
            guard id == place.id else { return }
            Task { let img = await PlaceImages.shared.image(for: place, item: nil, size: pictureSize); withAnimation(Weight.fade) { photo = img } }
        }
    }
}

extension SpotTile where Lead == EmptyView {
    init(place: Place, line: String? = nil, strong: String? = nil, height: CGFloat = 252, step: TypoStep = .large) {
        self.init(place: place, line: line, strong: strong, height: height, step: step) { EmptyView() }
    }
}
