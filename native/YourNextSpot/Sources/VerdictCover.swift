import SwiftUI

// MARK: - The verdict's cover
//
// The finished card after a log (MomentView) and the card you share (ShareCardView) are the same picture: your photo with
// the verdict's word across it, standing behind the food where the iPhone can cut it out cleanly (FoodCut), and the
// verdict's own colour lit from the top right. Art: drawn at a fixed size, so the two always match.

extension Rating {
    /// Top right to foot, all inside one hue. Words read 4.5:1 or better on every one from the second on.
    fileprivate var lights: [Color] {
        let s: [UInt32] = switch self {
        case .never: [0x5E5650, 0x3F3833, 0x2B2622, 0x1B1714]
        case .meh: [0xFFF1D6, 0xF3DFB8, 0xE8CFA0, 0xD6B980]
        case .solid: [0xFFCB68, 0xF0B044, 0xE09A2A, 0xCC8318]
        case .goBack: [0xDB4638, 0xCF3A2F, 0xC8332A, 0xA3241D]
        case .obsessed: [0xC4203A, 0xA3142B, 0x8E0F1E, 0x6E0A17]
        }
        return s.map(Ember.c)
    }
    /// The colour itself, for words cut out of it: a button's label, the mark's symbol.
    var ground: Color { lights[2] }
    /// The foot of the light: what a button bar at the bottom sits on.
    var foot: Color { lights[3] }
    /// Words on it, and the roundel its symbol sits in.
    var onGround: Color { pale ? Theme.inkOnLight : Ember.paper }
}

/// A verdict's colour, lit. Or any one colour, when a card wears another.
struct VerdictLight: View {
    var rating: Rating?
    var paint: Color? = nil
    private var colours: [Color] {
        if let paint { return [paint.mix(with: .white, by: 0.14), paint.mix(with: .white, by: 0.05), paint, paint.mix(with: .black, by: 0.24)] }
        return (rating ?? .obsessed).lights
    }
    var body: some View {
        Canvas { ctx, size in
            guard size.width > 0, size.height > 0 else { return }
            // An ellipse 1.2 wide by 0.9 high, from just outside the top right corner.
            let c = CGPoint(x: size.width * 0.92, y: -size.height * 0.08), rx = size.width * 1.2, ry = size.height * 0.9, l = colours
            let g = Gradient(stops: [.init(color: l[0], location: 0), .init(color: l[1], location: 0.3), .init(color: l[2], location: 0.58), .init(color: l[3], location: 1)])
            ctx.translateBy(x: c.x, y: c.y)
            ctx.scaleBy(x: rx / ry, y: 1)
            let r = CGRect(x: -c.x * ry / rx, y: -c.y, width: size.width * ry / rx, height: size.height)
            ctx.fill(Path(r), with: .radialGradient(g, center: .zero, startRadius: 0, endRadius: ry))
        }
        .accessibilityHidden(true)
    }
}

/// The mark as big as the card, quietly, where there's no photo.
struct VerdictWatermark: View {
    let rating: Rating
    let side: CGFloat
    var body: some View {
        Image(systemName: rating.symbol).resizable().scaledToFit().fontWeight(.bold).foregroundStyle(rating.onGround.opacity(0.09))
            .frame(width: side, height: side).accessibilityHidden(true)
    }
}

/// The shape a picture was taken in, and what that means for a card.
enum PictureShape {
    /// Width over height. Never narrower than a phone's own upright photo, or wider than a film.
    static func ratio(_ i: UIImage) -> CGFloat { i.size.height > 0 ? min(1.78, max(0.75, i.size.width / i.size.height)) : 1 }
    /// Lying down: shown whole with the word above it, instead of cut to an upright one.
    static func wide(_ i: UIImage) -> Bool { ratio(i) > 1.15 }
}

/// One word across the width, as big as it goes.
struct CoverWord {
    let text: String
    let points: CGFloat, size: CGSize
    private let font: UIFont
    static func tracking(_ points: CGFloat) -> CGFloat { -0.035 * points }

    init(_ text: String, across width: CGFloat) {
        func measure(_ p: CGFloat) -> (UIFont, CGFloat) {
            let f = UIFont(name: BrandFace.name(for: 76), size: p) ?? .systemFont(ofSize: p, weight: .semibold)
            return (f, (text as NSString).size(withAttributes: [.font: f, .kern: Self.tracking(p)]).width)
        }
        let p = min(width * 0.37, 100 * width * 0.94 / max(1, measure(100).1)), (f, w) = measure(p)
        self.text = text; points = p; font = f; size = CGSize(width: w, height: f.capHeight)
    }
    /// The word with the top of its capitals at `y`, in the middle of `width`.
    func view(at y: CGFloat, in width: CGFloat) -> some View {
        Text(text).font(.custom(BrandFace.name(for: 76), fixedSize: points)).tracking(Self.tracking(points)).lineLimit(1).fixedSize()
            .position(x: width / 2 - Self.tracking(points) / -2, y: y - (font.ascender - font.capHeight) + font.lineHeight / 2)
    }
}

/// The photo with the verdict's word. An upright one fills it; a wide one is whole at the foot, with the word above it on the colour.
struct VerdictCover: View {
    let photo: UIImage
    var cut: FoodCut?
    let word: String
    let size: CGSize
    /// The highest and the lowest the top of the word's capitals may be.
    let band: ClosedRange<CGFloat>
    /// The word's colour on the verdict's own, for a wide photo.
    var ink: Color

    var body: some View {
        let w = CoverWord(word, across: size.width)
        Group {
            if PictureShape.wide(photo) {
                let tall = min(size.width / PictureShape.ratio(photo), size.height - band.lowerBound - w.size.height - 16)
                ZStack(alignment: .bottom) {
                    w.view(at: size.height - tall - 16 - w.size.height, in: size.width).foregroundStyle(ink)
                    fill(photo, CGSize(width: size.width, height: tall))
                }
            } else {
                let spot = cut?.spot(in: size, word: w.size, letters: word.count, band: band) ?? .init(y: band.lowerBound, behind: false)
                ZStack(alignment: .top) {
                    fill(photo, size)
                    // Under the word and the clock, not under the food.
                    LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.38), location: 0.6), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: min(size.height, spot.y + w.size.height + 110))
                    w.view(at: spot.y, in: size.width).foregroundStyle(Ember.paper)
                    if spot.behind, let cut { fill(UIImage(cgImage: cut.picture), size) }
                }
            }
        }
        .frame(width: size.width, height: size.height).clipped()
        .accessibilityElement().accessibilityLabel(word).accessibilityAddTraits(.isImage)
    }
    private func fill(_ image: UIImage, _ size: CGSize) -> some View {
        Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
    }
}
