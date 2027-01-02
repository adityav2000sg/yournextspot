import SwiftUI

// MARK: - A spot with no photo
//
// It shows the street it's on (StreetMap). Where that can't be (no coordinates, too low for a map with words over it, or a
// picture that's saved and sent), it wears its kind's colour, lit from the top right, all inside one hue.
// The light always ends before the words begin: `KindLight` pulls it in until the name and the line under it read 4.5:1
// or better, whatever the size of the picture. Thumbnails too small for a name get the flat colour and the kind's mark.

extension Experience {
    /// Top right to foot. The first two are light only; words sit on the last two.
    fileprivate var light: [Color] {
        let s: [UInt32] = switch self {
        case .restaurant: [0xD4384A, 0xB3202F, 0xA3172B, 0x7E0F20]
        case .coffee: [0xCE8A24, 0xBC7415, 0xA35F0C, 0x7C4406]
        case .bar: [0x7FAE22, 0x629217, 0x48740B, 0x2F5205]
        }
        return s.map(Ember.c)
    }
    /// The one flat colour, for a thumbnail. Cream reads 4.6:1 or better on it.
    var flat: Color { light[2] }
    /// The foot of the light: what a button bar at the bottom sits on, and words on cream.
    var deep: Color { light[3] }
    /// The line under the name.
    var lightText: Color { Ember.c(self == .restaurant ? 0xFFE3DC : self == .coffee ? 0xFFEBCB : 0xEAF5CF) }
}

/// The light itself. `words` is where the words are, in this view's own space.
struct KindLight: View {
    let kind: Experience
    var words: CGRect? = nil

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 0, size.height > 0 else { return }
            // An ellipse 1.2 wide by 1 high, from just above the top right corner.
            let c = CGPoint(x: size.width * 0.9, y: -size.height * 0.1), rx = size.width * 1.2, ry = size.height
            // The words' nearest point to the light, on the gradient's own 0 to 1.
            var pull: CGFloat = 1
            if let w = words, !w.isEmpty {
                let dx = max(0, max(w.minX - c.x, c.x - w.maxX)) / rx, dy = max(0, w.minY - c.y) / ry
                pull = min(1, (dx * dx + dy * dy).squareRoot() / 0.66)
            }
            let l = kind.light
            let g = Gradient(stops: [.init(color: l[0], location: 0), .init(color: l[1], location: 0.32 * pull),
                                     .init(color: l[2], location: 0.6 * pull), .init(color: l[3], location: 1)])
            ctx.translateBy(x: c.x, y: c.y)
            ctx.scaleBy(x: rx / ry, y: 1)
            let r = CGRect(x: -c.x * ry / rx, y: -c.y, width: size.width * ry / rx, height: size.height)
            ctx.fill(Path(r), with: .radialGradient(g, center: .zero, startRadius: 0, endRadius: ry))
        }
        .accessibilityHidden(true)
    }
}

/// How a spot's name is set over its light: the biggest step whose every word fits, in as few lines as it needs.
struct NameFit {
    enum Face { case step(TypoStep), text(CGFloat) }
    let face: Face
    let lines: [String]

    /// Titles first, then 17, 15 and 13. The last resort always fits by wrapping further, never by cutting.
    static func fit(_ name: String, from top: TypoStep, width: CGFloat, height: CGFloat, maxLines: Int, traits: UITraitCollection) -> NameFit {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty, width > 0 else { return NameFit(face: .step(top), lines: [name]) }
        var faces: [(Face, UIFont, CGFloat)] = TypoStep.all.filter { $0.size <= top.size }.map { (.step($0), $0.uiFont(traits), $0.tracking) }
        faces += [17, 15, 13].map { s in (.text(s), UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: s, weight: .semibold), compatibleWith: traits), 0) }
        var last = NameFit(face: .text(13), lines: words)
        for (face, font, tracking) in faces {
            func w(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font, .kern: tracking]).width.rounded(.up) + 1 }
            var lines: [String] = []
            for word in words {
                if let l = lines.last, w(l + " " + word) <= width { lines[lines.count - 1] = l + " " + word } else { lines.append(word) }
            }
            last = NameFit(face: face, lines: lines)
            if lines.count <= maxLines, words.allSatisfy({ w($0) <= width }), CGFloat(lines.count) * font.pointSize * Self.leading(font.pointSize) <= height { return last }
        }
        return last
    }
    /// Bigger type sits tighter.
    static func leading(_ size: CGFloat) -> CGFloat { size >= 56 ? 0.9 : size >= 30 ? 1.0 : 1.1 }
}

extension TypoStep {
    func uiFont(_ traits: UITraitCollection) -> UIFont {
        let base = UIFont(name: BrandFace.name(for: size), size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        return UIFontMetrics(forTextStyle: size >= 30 ? .largeTitle : size >= 24 ? .title1 : .title3).scaledFont(for: base, compatibleWith: traits)
    }
}

/// The name, line by line, so nothing is left to chance: no word is split and nothing ends in dots.
struct BigName: View {
    let name: String
    let fit: NameFit
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(fit.lines.enumerated()), id: \.offset) { _, l in
                styled(l).lineLimit(1).fixedSize().frame(height: height)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
    private var traits: UITraitCollection { UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type)) }
    private var height: CGFloat {
        let p: CGFloat = switch fit.face {
        case .step(let s): s.uiFont(traits).pointSize
        case .text(let s): UIFontMetrics(forTextStyle: .body).scaledValue(for: s, compatibleWith: traits)
        }
        return (p * NameFit.leading(p)).rounded()
    }
    @ViewBuilder private func styled(_ l: String) -> some View {
        switch fit.face {
        case .step(let s): Text(l).typo(s)
        case .text(let s): Text(l).scaledFont(s, .semibold)
        }
    }
}

/// A headline of a few words, set tight and never cut or broken mid-word, across whatever width it's given.
struct PosterText: View {
    let text: String
    let step: TypoStep
    init(_ text: String, step: TypoStep) { self.text = text; self.step = step }
    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 0
    var body: some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))
        BigName(name: text, fit: .fit(text, from: step, width: width > 0 ? width : UIScreen.main.bounds.width - Theme.margin * 2, height: .infinity, maxLines: 3, traits: traits))
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// A spot with no photo, at any size: its street, its name at the foot, and what and where it is.
struct KindLightArt: View {
    let place: Place
    /// The line under the name: "Italian restaurant in Keong Saik". Nil leaves it out.
    var detail: String? = nil
    /// Room kept clear at the top (status bar, the page's buttons) and at the foot (a card that overlaps).
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    /// A real photo: it goes behind the same words, which step down to 40 over it.
    var photo: UIImage? = nil
    /// Several, to swipe through under the same words.
    var album: HeroAlbum? = nil
    var credit: String? = nil
    /// Where a tap on the credit goes: the photo's own page.
    var creditPage: URL? = nil
    /// The biggest the name may be. Nil: worked out from the size of the picture.
    var step: TypoStep? = nil
    /// Room kept at the right of the line under the name, for something that overlaps there.
    var clearing: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.noStreet) private var noStreet
    @Environment(\.noName) private var noName
    @Environment(\.addsPhoto) private var addsPhoto

    @ViewBuilder private var creditLine: some View {
        if let credit {
            let words = Text(credit).scaledFont(11, .medium).foregroundStyle(Ember.paper.opacity(0.8))
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            if let creditPage { Link(destination: creditPage) { words.frame(minHeight: 44).contentShape(Rectangle()) }.padding(.vertical, -12) } else { words }
        }
    }

    var body: some View {
        GeometryReader { g in
            let small = g.size.width < 220, thumb = min(g.size.width, g.size.height) < 88
            let side: CGFloat = small ? 12 : 20
            let many = (album?.pages.count ?? 0) > 1, pictured = photo != nil || album != nil
            let foot: CGFloat = (small ? 12 : many ? 32 : 20) + bottomInset
            if thumb {
                if let photo { Image(uiImage: photo).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() } else { PinTile(kind: place.experience) }
            } else {
                let street = !pictured && !noStreet && place.hasStreet && g.size.height >= 160
                let width = g.size.width - side * 2
                let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))
                let below: CGFloat = (detail != nil || (credit != nil && !many)) && !small
                    ? (type.isAccessibilitySize ? max(48, min(160, g.size.height * 0.3)) : 48) : 0   // the line wraps in the largest text
                // The map keeps at least this much, and its pin its place under the buttons.
                let room = g.size.height - (street ? topInset + (topInset > 0 ? addsPhoto == nil ? 40 : 56 : 84) : topInset) - foot - below - (small ? 12 : 16)
                let asked: TypoStep = step ?? (small ? .group : g.size.width < 320 || pictured || street ? .large : .poster)
                let top: TypoStep = street && asked.size > TypoStep.large.size ? .large : asked   // no bigger than over a photo: it stays put when one comes
                let fit = NameFit.fit(place.name, from: top, width: width, height: room, maxLines: 3, traits: traits)
                let ink = street ? Ember.ink : Ember.paper
                let words = VStack(alignment: .leading, spacing: 12) {
                    if !noName { BigName(name: place.name, fit: fit).foregroundStyle(ink).background { if topInset > 0 { NameMeter() } }.allowsHitTesting(!many) }   // a swipe that starts on the name
                    if below > 0 {
                        HStack(alignment: .lastTextBaseline, spacing: 16) {
                            if let detail {
                                Text(detail).font(.system(.body)).foregroundStyle(street ? Ember.ink2 : pictured ? Ember.paper.opacity(0.9) : place.experience.lightText)
                                    .fixedSize(horizontal: false, vertical: true).allowsHitTesting(!many)
                            }
                            Spacer(minLength: clearing)
                            if !many { creditLine }
                        }
                    }
                }
                Group {
                    if street {
                        VStack(alignment: .leading, spacing: 0) {
                            StreetMap(place: place, topInset: topInset)
                                .overlay(alignment: .bottomTrailing) { if let addsPhoto { AddPhotoButton(action: addsPhoto).padding(.trailing, side).padding(.bottom, 12) } }
                            if !noName || below > 0 { words.padding(.horizontal, side).padding(.top, small ? 12 : 16).padding(.bottom, foot) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background { if topInset == 0 { Theme.card } }
                    } else {
                        NameOnLight(kind: place.experience, photo: photo, album: album, whole: credit != nil, side: side, foot: foot) { words }
                    }
                }
                // Whose photo it is comes and goes as you swipe. Beside the dots it has a line of its own, so the name never moves.
                .overlay(alignment: .bottom) {
                    if let album, many {
                        HStack(spacing: 16) {
                            HeroDots(count: album.pages.count, at: album.at)
                            Spacer(minLength: 0)
                            creditLine.padding(.vertical, -4)
                        }
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(height: 6)
                        .padding(.horizontal, side).padding(.bottom, 12 + bottomInset)
                    }
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// Where a spot has no photo, its page offers to add one, on the map that stands in for it.
    @Entry var addsPhoto: (() -> Void)? = nil
}

/// The big name has scrolled up to the page's round buttons: the page's solid bar takes over before they meet.
struct NameUnderBar: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct NameMeter: View {
    @State private var under = false
    var body: some View {
        let bar: CGFloat = UIScreen.main.bounds.height < 700 ? 72 : 112
        Color.clear.onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < bar } action: { under = $0 }
            .preference(key: NameUnderBar.self, value: under).accessibilityHidden(true)
    }
}

private struct AddPhotoButton: View {
    let action: () -> Void
    /// Scrolled up to the page's round buttons: it's gone before it slides under them.
    @State private var under = false
    var body: some View {
        let bar: CGFloat = UIScreen.main.bounds.height < 700 ? 84 : 126
        Button(action: action) {
            Label("Add photo", systemImage: "camera.fill")
                .scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink).lineLimit(1)
                .padding(.horizontal, 16).frame(minHeight: 36)
                .background { Capsule().fill(Theme.card).overlay { Capsule().strokeBorder(Ember.ink.opacity(0.12)) } }
                .tapTarget()
        }
        .buttonStyle(.pressable)
        .opacity(under ? 0 : 1).allowsHitTesting(!under).accessibilityHidden(under)
        .animation(Weight.fade, value: under)
        .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < bar } action: { under = $0 }
    }
}

/// Words at the foot of a light, with the light told where they are.
private struct NameOnLight<Words: View>: View {
    let kind: Experience
    let photo: UIImage?
    var album: HeroAlbum? = nil
    /// Somebody else's photo: at least two thirds of it shows, so a wide one sits at the top and runs out into the dark.
    var whole = false
    let side: CGFloat
    let foot: CGFloat
    @ViewBuilder var words: Words
    var body: some View {
        words
            .anchorPreference(key: WordsAt.self, value: .bounds) { $0 }
            .padding(.horizontal, side).padding(.bottom, foot)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .backgroundPreferenceValue(WordsAt.self) { a in
                GeometryReader { g in
                    let r = a.map { g[$0] }
                    Group {
                        if let album {
                            album.view(kind: kind, size: g.size, words: r?.minY)
                        } else if let photo {
                            LitPhoto(photo: photo, kind: kind, whole: whole, size: g.size, words: r?.minY)
                        } else {
                            KindLight(kind: kind, words: r)
                        }
                    }
                }
            }
    }
}

/// A photo that fills its place, dark enough at the foot for the words.
struct LitPhoto: View {
    let photo: UIImage
    let kind: Experience
    /// Somebody else's: see NameOnLight.
    var whole = false
    let size: CGSize
    /// Where the words start.
    let words: CGFloat?
    var body: some View {
        let shape = photo.size.width / max(1, photo.size.height)
        let tall = whole ? min(size.height, size.width * 1.5 / max(0.1, shape)) : size.height
        let short = tall < size.height - 1
        Image(uiImage: photo).resizable().scaledToFill().frame(width: size.width, height: tall).clipped()
            .overlay { PhotoShade(from: min(1, (words ?? size.height / 2) / max(1, tall))) }
            .mask { LinearGradient(stops: [.init(color: .black, location: short ? 0.66 : 1), .init(color: short ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom) }
            .frame(width: size.width, height: size.height, alignment: .top)
            // What it runs out into: the kind's own colour, deep enough for the name.
            .background { if short { LinearGradient(colors: [kind.flat, kind.deep], startPoint: .top, endPoint: .bottom) } }
    }
}
private struct WordsAt: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// The kind's flat colour and its mark, where there's no place yet.
struct KindFlat: View {
    let kind: Experience
    var body: some View {
        GeometryReader { g in
            Rectangle().fill(kind.flat).overlay {
                Image(systemName: kind.icon).font(.system(size: max(11, min(g.size.width, g.size.height) * 0.36), weight: .semibold))   // the mark grows with its square
                    .foregroundStyle(Ember.paper)
            }
        }
        .accessibilityHidden(true)
    }
}

extension Place {
    /// "Italian restaurant in Keong Saik": what and where, as you'd say it.
    var kindLine: String {
        let c = realCuisine.map(loc) ?? "", at = area.ifEmpty(city)
        // "Hawker in Chinatown", "Specialty coffee in Bukit Timah": these already say what they are.
        let whole = experience != .restaurant || ["hawker", "food", "house", "bakery", "pizzeria", "deli", "stall", "grill", "bistro", "diner", "brasserie", "trattoria", "izakaya"]
            .contains { realCuisine?.lowercased().contains($0) == true }
        if at.isEmpty { return c.ifEmpty(loc(experience.single)) }
        if c.isEmpty {
            switch experience {
            case .restaurant: return String(localized: "Restaurant in \(at)")
            case .coffee: return String(localized: "Café in \(at)")
            case .bar: return String(localized: "Bar in \(at)")
            }
        }
        return whole ? String(localized: "\(c) in \(at)") : String(localized: "\(c) restaurant in \(at)")
    }
}
