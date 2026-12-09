import SwiftUI
import MapKit

// MARK: - Design system (see the plan: type scale, 8pt spacing, Shophouse colours)

enum Theme {
    // Colour roles
    // Brand: Chilli
    static let primary = dynamic(light: 0x8E0F1E, dark: 0xA3172B)      // burgundy chilli: buttons, links, the brand
    /// Chilli red for text, icons and links. The burgundy fill is too dark to read on charred black
    /// (about 2.5:1), so dark mode lifts text to a brighter red that clears 4.5:1 on the ground and on cards.
    static let primaryText = dynamic(light: 0x8E0F1E, dark: 0xF2606B)
    /// Red text on a surface that stays white in both modes.
    static let primaryOnWhite = Color(uiColor: UIColor(hex: 0x8E0F1E))
    static let green = dynamic(light: 0x2F7D32, dark: 0x35803D)        // chilli stem green, the partner colour
    /// The deep green for big panels, the same in light and dark (the bright dark-mode green is for small marks only).
    static let deepGreen = Color(uiColor: UIColor(hex: 0x2F7D32))
    /// Avatar colours: the brand's reds, greens and browns, never a random hue.
    static let avatars: [UInt32] = [0xC21E2B, 0x2F7D32, 0x7A4A2E, 0x7C9A2E, 0x8E1B22, 0x5E554D, 0x3F6B4A, 0xA8452F]
    static func avatar(_ seed: Double) -> Color { Color(uiColor: UIColor(hex: avatars[min(avatars.count - 1, Int(seed * Double(avatars.count)))])) }
    static let peach = dynamic(light: 0xF6D5D1, dark: 0x3A1A1C)        // soft blush for quiet fills
    static let ink = dynamic(light: 0x1E1A16, dark: 0xF6EEE6)
    static let restaurant = dynamic(light: 0xC21E2B, dark: 0xD42F38)   // chilli, the brand's home turf
    static let coffee = dynamic(light: 0x7A4A2E, dark: 0x7E4B31)       // dark roast
    static let bar = dynamic(light: 0x2F7D32, dark: 0x35803D)          // lime and jalapeño green
    static let onPrimary = Color.white
    /// Warnings ("Check this"): a warm amber that reads in both modes.
    static let amber = Color(uiColor: UIColor(hex: 0xD99A1E))
    static let amberText = dynamic(light: 0x8A5A00, dark: 0xF2B544)
    /// Dark text for surfaces that stay light in both modes (white pills, white buttons). Theme.ink turns white in dark mode.
    static let inkOnLight = Color(uiColor: UIColor(hex: 0x1E1A16))
    static var onWhite: Color { inkOnLight }
    // Contrast rule: every fill that carries white text (primary, restaurant, coffee, bar, green, the rating
    // colours) holds 4.5:1 or better in both modes; red text on the ground or a card uses primaryText.

    static let ground = dynamic(light: 0xFFF5EA, dark: 0x0F0C0B)     // cream / charred black
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1D1716)
    static let fill = Color(uiColor: .tertiarySystemFill)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    // Spacing (8pt grid)
    static let margin: CGFloat = 20
    static let section: CGFloat = 32
    /// Home: room above a titled section. Cards between sections sit `inside` apart.
    static let homeSection: CGFloat = 26
    static let inside: CGFloat = 12
    static let cardPad: CGFloat = 16
    static let radius: CGFloat = 20
}

/// Type scale. Nothing smaller than 13pt; no letter-spaced capitals.
enum Typo {
    /// Brand display face (Bricolage Grotesque) for names, titles and big numbers. SF for everything else.
    /// Grows with the iPhone's text size (Settings › Display › Text Size), held to the right scale for its size.
    static func display(_ size: CGFloat = 64) -> Font {
        .custom("BricolageDisplay-SemiBold", size: size, relativeTo: size >= 30 ? .largeTitle : size >= 22 ? .title : size >= 19 ? .title3 : .headline)
    }
    /// For posters and cards drawn at a fixed size (share images, the Wallet card): never scales.
    static func fixedDisplay(_ size: CGFloat) -> Font { .custom("BricolageDisplay-SemiBold", fixedSize: size) }
    static let largeTitle = display(34)
    static let title = display(24)
    static let stat = display(28)
    // The same sizes as before at the default setting, now following Dynamic Type.
    static let headline = Font.headline
    static let body = Font.body
    static let secondary = Font.subheadline
    static let caption = Font.footnote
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
            if let action { Text(action).font(Typo.secondary).foregroundStyle(Theme.primaryText) }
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
                .foregroundStyle(Theme.primaryText)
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
                .foregroundStyle(Theme.primaryText)
                .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct TagChip: View {
    let text: String
    var color: Color = Theme.primaryText
    var selected = false
    var body: some View {
        Text(text)
            .font(.system(.subheadline, weight: .medium))   // 15 pt, and grows with the reader's text size
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(selected ? color : .primary)
            .background(selected ? color.opacity(0.15) : Theme.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? color.opacity(0.5) : .clear, lineWidth: 1))
            .animation(.snappy(duration: 0.2), value: selected)
            .sensoryFeedback(.selection, trigger: selected) { _, new in new }
    }
}

/// A verdict's badge: its symbol in a filled roundel of its colour. The same mark everywhere a verdict shows.
struct RatingMark: View {
    let rating: Rating
    var size: CGFloat = 18
    /// For a surface already in the verdict's colour: a white roundel with the symbol in colour.
    var inverted = false
    var body: some View {
        Image(systemName: rating.symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(inverted ? rating.color : .white)
            .frame(width: size, height: size)
            .background(inverted ? Color.white : rating.color, in: Circle())
            .accessibilityHidden(true)
    }
}

/// A rating shown as its badge and its word. No numbers, no emoji.
struct ScoreBadge: View {
    let rating: Rating
    var large = false
    init(score: Double, large: Bool = false) { rating = Rating(score: score); self.large = large }
    init(rating: Rating, large: Bool = false) { self.rating = rating; self.large = large }
    var body: some View {
        HStack(spacing: 6) {
            RatingMark(rating: rating, size: large ? 24 : 18)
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
            let size = Self.size(s, width)
            if x + size.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing; rowH = max(rowH, size.height); maxX = max(maxX, x)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }
    /// A chip's natural size, unless it's wider than the row: then it wraps its own text inside the row.
    private static func size(_ s: LayoutSubview, _ width: CGFloat) -> CGSize {
        let natural = s.sizeThatFits(.unspecified)
        guard width.isFinite, natural.width > width else { return natural }
        return s.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = Self.size(s, bounds.width)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; rowH = max(rowH, size.height)
        }
    }
}

// MARK: - Stamps (the identity, used sparingly: earned moments and the stamp book)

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
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
    }
}

extension View {
    /// A Done button over the keyboard, for number pads that have no return key.
    func keyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .fontWeight(.semibold)
            }
        }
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
        // A fade only: shrinking or sliding made sections sit out of line with the ones above while you scrolled.
        scrollTransition(.interactive, axis: .vertical) { c, phase in
            c.opacity(phase.isIdentity ? 1 : 0.55)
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

// MARK: - TidyStack

/// A vertical stack that leaves no gap for a child with nothing to show.
/// A VStack still spaces around a card that draws nothing (an empty VStack, a TimelineView around an empty card),
/// which left holes on Home. Here a child of zero height takes no room and no spacing.
/// Children sit `spacing` apart; one can ask for more room above it with `.gapAbove(_:)`.
struct TidyStack: Layout {
    var spacing: CGFloat = Theme.inside

    private func heights(_ subviews: Subviews, width: CGFloat?) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let hs = heights(subviews, width: proposal.width)
        var y: CGFloat = 0
        var shown = false
        for (s, h) in zip(subviews, hs) where h > 0.5 {
            if shown { y += s[GapAbove.self] ?? spacing }
            y += h
            shown = true
        }
        return CGSize(width: proposal.width ?? 0, height: y)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let hs = heights(subviews, width: bounds.width)
        var y = bounds.minY
        var shown = false
        for (s, h) in zip(subviews, hs) {
            let visible = h > 0.5
            if visible && shown { y += s[GapAbove.self] ?? spacing }
            s.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
            if visible { y += h; shown = true }
        }
    }
}

private struct GapAbove: LayoutValueKey { static let defaultValue: CGFloat? = nil }

extension View {
    /// In a TidyStack: the room above this child, instead of the stack's spacing.
    func gapAbove(_ gap: CGFloat) -> some View { layoutValue(key: GapAbove.self, value: gap) }
}

// MARK: - Errors shown where you are

/// The app-wide "Something went wrong" alert, attached to a sheet too: an alert on the root can't show over a
/// sheet, so an error raised inside one used to wait, unseen, until the sheet closed.
private struct SessionErrors: ViewModifier {
    @ObservedObject private var session = Session.shared
    func body(content: Content) -> some View {
        content.alert("Something went wrong", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(session.error ?? "") }
    }
}

extension View {
    func sessionErrors() -> some View { modifier(SessionErrors()) }
}

// MARK: - Text that follows the reader's text size

extension View {
    /// SF at `size` points at the default text size, growing and shrinking with the iPhone's Text Size setting
    /// (and Dynamic Type in Control Centre). Growth is capped at `cap` times, so icons in fixed circles and
    /// labels on tight tiles stay inside their shapes at the largest accessibility sizes.
    func scaledFont(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default, cap: CGFloat = 2) -> some View {
        modifier(ScaledFont(base: size, weight: weight, design: design, cap: cap))
    }
}

private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let base: CGFloat, weight: Font.Weight, design: Font.Design, cap: CGFloat
    init(base: CGFloat, weight: Font.Weight, design: Font.Design, cap: CGFloat) {
        self.base = base; self.weight = weight; self.design = design; self.cap = cap
        // Each size grows like the text style it's closest to.
        let style: Font.TextStyle = base >= 30 ? .largeTitle : base >= 24 ? .title : base >= 20 ? .title2 : base >= 18 ? .title3
            : base >= 16 ? .body : base >= 14 ? .subheadline : base >= 12 ? .footnote : .caption2
        _size = ScaledMetric(wrappedValue: base, relativeTo: style)
    }
    func body(content: Content) -> some View {
        content.font(.system(size: min(size, base * cap), weight: weight, design: design))
    }
}
