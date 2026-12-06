import SwiftUI
import MapKit

// MARK: - Design system (see the plan: type scale, 8pt spacing, Shophouse colours)

enum Theme {
    // Colour roles
    // Brand: Chilli
    static let primary = dynamic(light: 0xC21E2B, dark: 0xE0353D)      // chilli red: deep and cool, never carrot
    static let green = dynamic(light: 0x2F7D32, dark: 0x5CBF63)        // chilli stem green, the partner colour
    /// The deep green for big panels, the same in light and dark (the bright dark-mode green is for small marks only).
    static let deepGreen = Color(uiColor: UIColor(hex: 0x2F7D32))
    /// Avatar colours: the brand's reds, greens and browns, never a random hue.
    static let avatars: [UInt32] = [0xC21E2B, 0x2F7D32, 0x7A4A2E, 0x7C9A2E, 0x8E1B22, 0x5E554D, 0x3F6B4A, 0xA8452F]
    static func avatar(_ seed: Double) -> Color { Color(uiColor: UIColor(hex: avatars[min(avatars.count - 1, Int(seed * Double(avatars.count)))])) }
    static let peach = dynamic(light: 0xF6D5D1, dark: 0x3A1A1C)        // soft blush for quiet fills
    static let ink = dynamic(light: 0x1E1A16, dark: 0xF6EEE6)
    static let restaurant = dynamic(light: 0xC21E2B, dark: 0xE0353D)   // chilli, the brand's home turf
    static let coffee = dynamic(light: 0x7A4A2E, dark: 0x9A6446)       // dark roast
    static let bar = dynamic(light: 0x2F7D32, dark: 0x5CBF63)          // lime and jalapeño green
    static let onPrimary = Color.white

    static let ground = dynamic(light: 0xFFF5EA, dark: 0x0F0C0B)     // cream / charred black
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1D1716)
    static let fill = Color(uiColor: .tertiarySystemFill)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    // Spacing (8pt grid)
    static let margin: CGFloat = 20
    static let section: CGFloat = 32
    static let inside: CGFloat = 12
    static let cardPad: CGFloat = 16
    static let radius: CGFloat = 20
}

/// Type scale. Nothing smaller than 13pt; no letter-spaced capitals.
enum Typo {
    /// Brand display face (Bricolage Grotesque) for names, titles and big numbers. SF for everything else.
    static func display(_ size: CGFloat = 64) -> Font { .custom("BricolageDisplay-SemiBold", fixedSize: size) }
    static let largeTitle = display(34)
    static let title = display(24)
    static let stat = display(28)
    static let headline = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 17)
    static let secondary = Font.system(size: 15)
    static let caption = Font.system(size: 13)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Shared components

struct CardBox<Content: View>: View {
    var padding: CGFloat = Theme.cardPad
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Typo.display(22))
            Spacer()
            if let action { Text(action).font(Typo.secondary).foregroundStyle(Theme.primary) }
        }
    }
}

struct RoundIconButton: View {
    let icon: String
    let label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 40, height: 40)
                .background(Theme.card, in: Circle())
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        }
        .accessibilityLabel(label)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { if let icon { Image(systemName: icon) } }
                .font(Typo.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(Theme.onPrimary)
                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct SecondaryButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { if let icon { Image(systemName: icon) } }
                .font(Typo.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(Theme.primary)
                .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct TagChip: View {
    let text: String
    var color: Color = Theme.primary
    var selected = false
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(selected ? color : .primary)
            .background(selected ? color.opacity(0.15) : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? color.opacity(0.5) : .clear, lineWidth: 1))
            .animation(.snappy(duration: 0.2), value: selected)
            .sensoryFeedback(.selection, trigger: selected) { _, new in new }
    }
}

/// A rating shown as a colour dot and its word. No numbers, no emoji.
struct ScoreBadge: View {
    let rating: Rating
    var large = false
    init(score: Double, large: Bool = false) { rating = Rating(score: score); self.large = large }
    init(rating: Rating, large: Bool = false) { self.rating = rating; self.large = large }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(rating.color).frame(width: large ? 12 : 9, height: large ? 12 : 9)
            Text(rating.word).font(large ? .system(size: 20, weight: .semibold) : .system(size: 15, weight: .medium))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Stand-in for the user's photo: a soft tile in the experience colour.
struct PhotoTile: View {
    let experience: Experience
    var seed: Int = 0
    var corner: CGFloat = 14
    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(LinearGradient(colors: [experience.color.opacity(0.85), experience.color.opacity(0.55 + Double(seed % 3) * 0.1)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(experience.glyph(color: .white.opacity(0.92), paper: .clear).frame(width: 28, height: 28))
    }
}

/// Wraps chips onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing; rowH = max(rowH, size.height); maxX = max(maxX, x)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; rowH = max(rowH, size.height)
        }
    }
}

// MARK: - Stamps (the identity, used sparingly: earned moments and the stamp book)

/// An area stamp, earned with your first spot in a neighbourhood. Quiet on purpose:
/// a tinted tile, a dashed frame and a faint postmark ring. No perforations, no guilloche.
struct StampView: View {
    let area: String
    let cityName: String
    let date: String
    let experience: Experience
    var size: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            experience.glyph(paper: .clear).frame(width: size * 0.22, height: size * 0.22)
            Spacer(minLength: 0)
            Text(area).font(.system(size: max(15, size * 0.14), weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            Text(cityName).font(.system(size: max(13, size * 0.085)))
                .opacity(0.75).lineLimit(1).minimumScaleFactor(0.8)
            Text(date).font(.system(size: max(13, size * 0.085)))
                .opacity(0.6).lineLimit(1)
        }
        .foregroundStyle(experience.color)
        .padding(size * 0.11)
        .frame(width: size, height: size * 1.2, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.12, style: .continuous).fill(Theme.card)
                RoundedRectangle(cornerRadius: size * 0.12, style: .continuous).fill(experience.color.opacity(0.10))
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .strokeBorder(experience.color.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                    .padding(size * 0.045)
            }
        }
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Paints the status bar area so scrolled content never sits under the clock.
    func statusBarScrim() -> some View {
        // A zero-height inset whose background (which ignores safe areas by default) fills the status bar.
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(Theme.ground)
        }
    }
}

// MARK: - Motion

/// Buttons and cards give a little under your thumb.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

/// Rows and cards rise into place one after another.
struct StaggerIn: ViewModifier {
    let index: Int
    var step: Double = 0.05
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.25).delay(Double(min(index, 10)) * step)) { shown = true }
            }
    }
}

extension View {
    func staggerIn(_ index: Int, step: Double = 0.05) -> some View { modifier(StaggerIn(index: index, step: step)) }

    /// Cards ease in and settle as they scroll into view.
    func scrollReveal() -> some View {
        scrollTransition(.interactive, axis: .vertical) { c, phase in
            c.opacity(phase.isIdentity ? 1 : 0.55)
                .scaleEffect(phase.isIdentity ? 1 : 0.95)
                .offset(y: phase.value > 0 ? 18 * phase.value : 0)
        }
    }
}

/// A number that rolls up from zero the first time it shows.
struct CountUp: View {
    let value: Int
    var font: Font
    @State private var shown = 0
    var body: some View {
        Text("\(shown)").font(font)
            .contentTransition(.numericText(value: Double(shown)))
            .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.1)) { shown = value } }
            .onChange(of: value) { _, v in withAnimation(.snappy) { shown = v } }
    }
}
