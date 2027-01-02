import SwiftUI
import MapKit

// MARK: - Design system (see the plan: type scale, 8pt spacing, Shophouse colours)

enum Theme {
    // Colour roles
    // Brand: Chilli
    static let primary = dynamic(light: 0x8E0F1E, dark: 0xD0303D)   // Ember: the chili in the heat spectrum      // burgundy chilli: buttons, links, the brand
    /// Chilli red for text, icons and links. The burgundy fill is too dark to read on charred black
    /// (about 2.5:1), so dark mode lifts text to a brighter red that clears 4.5:1 on the ground and on cards.
    static let primaryText = dynamic(light: 0x8E0F1E, dark: 0xFF4438)   // Ember mark: never on something you tap
    /// Red text on a surface that stays white in both modes.
    static let primaryOnWhite = Color(uiColor: UIColor(hex: 0x8E0F1E))
    static let green = dynamic(light: 0x2F7D32, dark: 0x35803D)        // chilli stem green, the partner colour
    /// The deep green for big panels, the same in light and dark (the bright dark-mode green is for small marks only).
    static let deepGreen = Color(uiColor: UIColor(hex: 0x2F7D32))
    /// Avatar colours: the brand's reds, greens and browns, never a random hue.
    static let avatars: [UInt32] = [0xC21E2B, 0x2F7D32, 0x7A4A2E, 0x7C9A2E, 0x8E1B22, 0x5E554D, 0x3F6B4A, 0xA8452F]
    static func avatar(_ seed: Double) -> Color { Color(uiColor: UIColor(hex: avatars[min(avatars.count - 1, Int(seed * Double(avatars.count)))])) }
    static let peach = dynamic(light: 0xF6D5D1, dark: 0x3A1A1C)        // soft blush for quiet fills
    static let ink = dynamic(light: 0x1E1A16, dark: 0xF7EEE6)
    static let restaurant = dynamic(light: 0xC21E2B, dark: 0xD42F38)   // chilli, the brand's home turf
    static let coffee = dynamic(light: 0xE09A2A, dark: 0xF2A93B)       // honey
    static let coffeeText = dynamic(light: 0xA86A10, dark: 0xF2A93B)   // honey, deep enough to read on cream
    static let bar = dynamic(light: 0x6FA80F, dark: 0xB6F03C)          // electric lime
    static let barText = dynamic(light: 0x4E7A0A, dark: 0xB6F03C)      // lime, deep enough to read on cream
    static let onPrimary = Color.white
    /// Warnings ("Check this"): a warm amber that reads in both modes.
    static let amber = Color(uiColor: UIColor(hex: 0xD99A1E))
    static let amberText = dynamic(light: 0x8A5A00, dark: 0xF2B544)
    /// Dark text for surfaces that stay light in both modes (white pills, white buttons). Theme.ink turns white in dark mode.
    static let inkOnLight = Color(uiColor: UIColor(hex: 0x1E1A16))
    static var onWhite: Color { inkOnLight }
    // Contrast rule: every fill that carries white text (primary, restaurant, coffee, bar, green, the rating
    // colours) holds 4.5:1 or better in both modes; red text on the ground or a card uses primaryText.

    static let ground = dynamic(light: 0xFFF5EA, dark: 0x0B0807)     // Ember char     // cream / charred black
    static let card = dynamic(light: 0xFFFFFF, dark: 0x181211)
    static let fill = Color(uiColor: .tertiarySystemFill)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    // Spacing (8pt grid)
    static let margin: CGFloat = 20
    static let section: CGFloat = 32
    /// Home: room above a titled section. Cards between sections sit `inside` apart.
    static let homeSection: CGFloat = 24
    static let inside: CGFloat = 12
    /// Room at the foot of a scrolling page, so its last row clears the floating tab bar.
    static let clearTabBar: CGFloat = 120
    static let cardPad: CGFloat = 16
    static let radius = Corner.card
}

/// One of the six title sizes (docs/ember/SYSTEM.md). Each has its own cut of Bricolage, drawn for that size, and its own
/// tracking (BrandFace): `.typo(.title)` sets both, so nothing is ever squeezed by hand.
struct TypoStep: Hashable {
    let size: CGFloat
    var tracking: CGFloat { BrandFace.tracking(size) }
    fileprivate let style: Font.TextStyle

    /// A spot's name with no photo, one number on a screen.
    static let poster = TypoStep(size: 76, style: .largeTitle)
    /// The after-log line, a full-screen moment.
    static let hero = TypoStep(size: 56, style: .largeTitle)
    /// Tab titles, a name over a photo.
    static let large = TypoStep(size: 40, style: .largeTitle)
    /// A screen's title, a Passport statement.
    static let title = TypoStep(size: 30, style: .largeTitle)
    /// A section's heading.
    static let section = TypoStep(size: 24, style: .title)
    /// A group on a form or sheet, a small number.
    static let group = TypoStep(size: 20, style: .title3)

    /// Biggest first, for a name that steps down until it fits.
    static let all: [TypoStep] = [.poster, .hero, .large, .title, .section, .group]

    /// The font alone, for places that take a Font. Follows the reader's text size.
    var font: Font { .custom(BrandFace.name(for: size), size: size, relativeTo: style) }
}

/// Bricolage for names, titles and big numbers, in six steps; SF for everything else, at 17, 15, 13 and 11.
enum Typo {
    static let poster = TypoStep.poster, hero = TypoStep.hero, large = TypoStep.large
    static let title = TypoStep.title, section = TypoStep.section, group = TypoStep.group

    /// For art drawn at a fixed size (share posters, the Wallet card, Hot Takes, a letter in a disc): never scales, and
    /// wears the cut nearest its size. Everyday screens use `.typo(_:)`.
    static func fixedDisplay(_ size: CGFloat) -> Font { BrandFace.fixed(size) }

    /// Only for the Chili card's own parts (MetalCard, the Wallet card, the type cards), which are being redrawn elsewhere.
    static func display(_ size: CGFloat) -> Font { .custom(BrandFace.name(for: size), size: size, relativeTo: size >= 30 ? .largeTitle : size >= 24 ? .title : .title3) }

    static let headline = Font.headline
    static let body = Font.body
    static let secondary = Font.subheadline
    static let caption = Font.footnote
}

extension Text {
    /// A title step: its font and its tracking together. Stays a Text, so pieces can still be joined.
    func typo(_ s: TypoStep) -> Text { font(s.font).tracking(s.tracking) }
}

extension View {
    /// A title step: its font and its tracking together.
    func typo(_ s: TypoStep) -> some View { font(s.font).tracking(s.tracking) }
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
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            if let action { Text(action).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link) }
        }
    }
}

struct RoundIconButton: View {
    let icon: String
    let label: String
    var action: () -> Void
    var body: some View { IconCircle(icon: icon, label: label, action: action) }
}

/// The screen's main action, in Ember: an ember capsule that glows.
struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View { EmberButton(title: title, icon: icon, action: action) }
}

struct SecondaryButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View { GlassButton(title: title, icon: icon, height: 52, wide: true, action: action) }
}

/// A filter chip, in Ember (see Chip). `color` is kept for callers; the selected look is always solid white.
struct TagChip: View {
    let text: String
    var color: Color = Theme.primaryText
    var selected = false
    var body: some View { Chip(text: text, selected: selected) }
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
            .foregroundStyle(inverted ? rating.markInk : rating.on)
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
        HStack(spacing: 8) {
            RatingMark(rating: rating, size: large ? 24 : 18)
            Text(rating.word).scaledFont(large ? 17 : 15, large ? .semibold : .medium, cap: 1.6)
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
            .fill(Ember.wash)
            .overlay(experience.glyph(color: Ember.ink2).frame(width: 20, height: 20))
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

extension View {
    /// A full screen that is dark in both modes: its colours, and a white clock and battery to match.
    func alwaysDarkScreen() -> some View {
        environment(\.colorScheme, .dark).preferredColorScheme(.dark)
    }
    /// For a screen opened from an always-dark one: back to the look chosen in Profile. "nil" doesn't reset a
    /// presented screen, so System is resolved to the phone's own setting.
    func chosenAppearance() -> some View { modifier(ChosenAppearance()) }
}

/// A poster that is dark whatever look is chosen, shown straight in the app's own window (not over it, where
/// `alwaysDarkScreen` is enough): the clock and the signal bars go light with it.
struct PosterUp: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct AppLook: ViewModifier {
    let chosen: ColorScheme?
    @State private var poster = false
    func body(content: Content) -> some View {
        content.onPreferenceChange(PosterUp.self) { poster = $0 }
            .preferredColorScheme(poster ? .dark : chosen)
    }
}

private struct ChosenAppearance: ViewModifier {
    @AppStorage("appearance") private var appearance = 2
    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark
                                     : (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
    }
}

// MARK: - Motion

/// Buttons and cards give a little under your thumb, with a light tap, and settle back heavily.
struct PressableStyle: ButtonStyle {
    /// Light by default; ember-filled cards that are a screen's main action press heavier.
    var feel: SensoryFeedback = PressFeel.secondary
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.emberPressed, configuration.isPressed)
            .opacity(!enabled ? 0.45 : 1)
            .weightedPress(configuration.isPressed, feel: feel)
    }
}

/// The top of the number pad: a raised bar with a handle and Done, the same surface running on behind the keys. On the bare
/// ground nobody could see where the form ended and the keys began (Boss, 2 January 2027). Goes in the page's bottom inset
/// while a number is typed, in place of its button.
struct NumberPadBar: View {
    private func close() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
    var body: some View {
        HStack {
            Spacer()
            Button(action: close) {
                Text("Done").scaledFont(17, .semibold, cap: 1.6).foregroundStyle(Ember.selectedText)
                    .padding(.horizontal, 20).frame(minHeight: 44).background(Ember.selectedFill, in: Capsule())
            }
            .buttonStyle(.pressable)
        }
        .overlay(alignment: .top) { Capsule().fill(Ember.ink3).frame(width: 36, height: 5).accessibilityHidden(true) }
        .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 8)
        .background {
            let top = UnevenRoundedRectangle(topLeadingRadius: Corner.card, topTrailingRadius: Corner.card, style: .continuous)
            top.fill(Ember.deckA).overlay { top.strokeBorder(Ember.line) }
                .shadow(color: Ember.shadow.opacity(0.35), radius: 16, y: -4)
                .ignoresSafeArea(.all, edges: .bottom)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)   // Done is the button, not the whole bar
        // Pulled down by its handle, it goes, and only it: the sheet behind stays where it is.
        .highPriorityGesture(DragGesture(minimumDistance: 8).onChanged { if $0.translation.height > 16 { close() } })
        .padding(.top, 12)   // the number being typed stops clear of the bar, not against it
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
    static func pressable(_ feel: SensoryFeedback) -> PressableStyle { PressableStyle(feel: feel) }
}

/// Rows and cards fade in and settle one after another: a fade on the heavy spring, nothing slides.
struct StaggerIn: ViewModifier {
    let index: Int
    var step: Double = 0.05
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .onAppear {
                guard !shown else { return }
                withAnimation(Weight.settle.delay(Double(min(index, 10)) * step)) { shown = true }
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
    var step: TypoStep = .poster
    /// For the Hot Takes pages, drawn at their own size.
    var fixed: CGFloat? = nil
    @State private var shown = 0
    var body: some View {
        Text("\(shown)").font(fixed.map(Typo.fixedDisplay) ?? step.font).tracking(fixed == nil ? step.tracking : 0)
            .contentTransition(.numericText(value: Double(shown)))
            .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.1)) { shown = value } }
            .onChange(of: value) { _, v in withAnimation(Weight.settle) { shown = v } }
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

/// Text set to the narrowest width that keeps its number of lines, so a short last word never sits alone.
struct Balanced: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let full = v.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        guard let room = proposal.width, room.isFinite, room > 0 else { return full }
        var low = room / 2, high = min(full.width, room)
        guard low < high else { return full }
        while high - low > 2 {
            let mid = (low + high) / 2, s = v.sizeThatFits(ProposedViewSize(width: mid, height: nil))
            if s.height <= full.height + 0.5, s.width <= mid + 0.5 { high = mid } else { low = mid }
        }
        return CGSize(width: high.rounded(.up), height: full.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
