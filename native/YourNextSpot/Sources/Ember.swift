import SwiftUI

// MARK: - Ember (docs/ember/EMBER.md): Chili's design system from 1.3.1
//
// One heat spectrum (cream, saffron, orange, chili, wine, char). The hotter something is, the hotter its colour
// and the more it glows. Glass only floats (over the map and photos, the tab bar, notification-style rows).
// Every button is one of: EmberButton, GlassButton, RoundAction, IconCircle, Chip, Segment, CreamButton,
// TextLink, Row. Each has its own pressed state and haptic.

enum Ember {
    static func c(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }

    /// One token, two values: Ember Night (dark) and Ember Light, resolved by the trait collection. Views never
    /// check the scheme to pick a colour. `hc` values apply with Increase Contrast.
    static func d(_ dark: UIColor, _ light: UIColor, hcDark: UIColor? = nil, hcLight: UIColor? = nil) -> Color {
        Color(uiColor: UIColor { t in
            let hc = t.accessibilityContrast == .high
            if t.userInterfaceStyle == .dark { return hc ? (hcDark ?? dark) : dark }
            return hc ? (hcLight ?? light) : light
        })
    }
    private static func u(_ hex: UInt32, _ a: CGFloat = 1) -> UIColor { UIColor(hex: hex).withAlphaComponent(a) }
    private static let inkD: UInt32 = 0xF7EEE6, inkL: UInt32 = 0x1E1A16

    static let char = d(u(0x0B0807), u(0xFFF5EA))
    static let ink = d(u(inkD), u(inkL))
    static let ink2 = d(u(inkD, 0.62), u(inkL, 0.62), hcDark: u(inkD, 0.80), hcLight: u(inkL, 0.80))
    static let ink3 = d(u(inkD, 0.40), u(inkL, 0.42), hcDark: u(inkD, 0.62), hcLight: u(inkL, 0.62))
    static let line = d(u(0xFFECDC, 0.10), u(inkL, 0.10), hcDark: u(0xFFECDC, 0.18), hcLight: u(inkL, 0.18))
    /// A breath of ink, for tracks, empty bars and quiet fills.
    static let wash = d(u(inkD, 0.06), u(inkL, 0.06))
    static let kicker = d(u(0xFF4438), u(0xA3172B))
    /// Words and icons you can tap, and the tint of every page: ink. Red words read as "delete", so red is only for what deletes,
    /// removes or blocks (`.red`, Apple's own). The main button is still a red plate with cream words.
    static let link = ink
    /// The chili red for what isn't a button: the day that stands out, a count, a note that something's wrong.
    /// A true red at night, never a light one: lightened red turns pink, and there's no pink in Chili (Boss, 2 Jan 2027).
    static let mark = d(u(0xFF4438), u(0xA3172B))
    /// The tab you're on. Its glass lightens whatever it's given, so this is deeper than the red that shows (about FE443D).
    /// Lighter reds came out salmon. With Increase Contrast: cream.
    static let tab = d(u(0xE5261F), u(0xA3172B), hcDark: u(inkD))
    static let saffronText = d(u(0xFF4438), u(0xA3172B))
    static let emberHi = c(0xF0503A)
    /// The accent for small marks, ticks and switches: the same chili as `yes`, lifted at night so it reads on char.
    static let ember = d(u(0xE5403F), u(0xA3172B))
    static let emberLo = c(0xA3172B)
    static let glow = c(0xC81E33)
    static let wine = c(0x8E0F1E)
    static let bandA = c(0x3D0A10), bandB = c(0x86142A), bandC = c(0xB3202F)
    static let cream = c(0xFFF3E8)
    /// The night ground, on screens that are dark in both modes.
    static let night = c(0x0B0807)
    static let nightCard = c(0x1A1210)
    /// People's discs (Monogram): honey, a chili's stem, its dried husk, and the paper colour for letters on the dark ones.
    static let honey = c(0xE09A2A), stem = c(0x2F6B3C), husk = c(0x7A4A2E), paper = c(0xFFF5EA)
    /// "It adds up": the green of an open sign.
    static let good = d(u(0x8FC45A), u(0x2F6B3C))
    /// Selected chips: white with wine text at night, ink with cream text by day.
    static let selectedFill = d(u(0xFFFFFF), u(inkL))
    static let selectedText = d(u(0x2A060C), u(0xFFF5EA))
    /// Segment thumbs are white in both; their text is deep wine at night, ink by day.
    static let thumbText = d(u(0x2A060C), u(inkL))
    /// Behind a number pad and its Done: a step up from the page, in both looks.
    static let padGround = d(u(0x2B2320), u(0xE6DDCF))
    static let solidGlass = d(u(0x241A18), u(0xFFFFFF, 0.96))
    /// Drop shadows: black at night, warm brown by day (never grey).
    static let shadow = d(u(0x000000), u(0x3A2A14))
    /// Rank numerals and other ghost numbers.
    static let ghost = d(u(inkD, 0.25), u(inkL, 0.25))
    /// Deck backs behind a stack of photos.
    static let deckA = d(u(0x2A1A17), u(0xE9DFCF)), deckB = d(u(0x3A2420), u(0xDACDB8))
    /// The pressed highlight across a row.
    static let press = d(u(0xFFFFFF, 0.06), u(inkL, 0.05))
    /// Behind the clock on a spot's photo: dark at night, a cream veil by day, so the clock reads on any photo.
    static let clockVeil = d(u(0x000000, 0.45), u(0xFFF5EA, 0.78))
    static let spectrum: [Color] = [0xFFF1E2, 0xFFC46B, 0xFF6A3D, 0xE5303F, 0x8E0F1E, 0x3A0710].map(c)

    /// The ember fill: a radial light from the top-left.
    static var fill: RadialGradient {
        RadialGradient(stops: [.init(color: c(0xD23645), location: 0), .init(color: c(0xB3202F), location: 0.42), .init(color: c(0x7E0F20), location: 1)],
                       center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 260)
    }
    /// Only for the Hot Takes story pages and the year video. Everyday words and numbers are ink, or flat chili (`ember`).
    static var hotNight: LinearGradient {
        LinearGradient(stops: [.init(color: c(0xFFE3DA), location: 0), .init(color: c(0xFFB48E), location: 0.38),
                               .init(color: c(0xFF6A4C), location: 0.70), .init(color: c(0xEA3F38), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
    /// Only for the Hot Takes story pages. Everywhere else a special moment is flat chili (`yes`).
    static var band: LinearGradient {
        LinearGradient(colors: [bandA, bandB, bandC], startPoint: UnitPoint(x: 0.03, y: 0.24), endPoint: UnitPoint(x: 0.97, y: 0.76))
    }

    // Haptics
    static func impact(_ weight: SensoryFeedback.Weight) -> SensoryFeedback { .impact(weight: weight) }
}

// MARK: - Pressed state, shared by fills

private struct EmberPressedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True while the button this sits in is held down. Fills read it to dim their glow or lighten their glass.
    var emberPressed: Bool {
        get { self[EmberPressedKey.self] }
        set { self[EmberPressedKey.self] = newValue }
    }
}

// MARK: - Fills

/// The main action's fill in a shape: one flat chili and a tight, neutral shadow where it sits. No sheen and no red glow.
struct EmberFill<S: InsettableShape>: View {
    let shape: S
    var glow = true
    @Environment(\.emberPressed) private var pressed
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        shape.fill(Ember.yes)
            .brightness(pressed ? -0.05 : 0)
            .shadow(color: glow && enabled ? .black.opacity(pressed ? 0.1 : 0.16) : .clear, radius: pressed ? 2 : 5, y: pressed ? 1 : 3)
    }
}

/// Glass. At night: clear over imagery, warm-tinted (`dark`) on the char ground. By day: frosted white with ink on it,
/// a fine ink line and a warm shadow. Solid with Reduce Transparency.
struct GlassFill<S: InsettableShape>: View {
    let shape: S
    var dark = false
    var shadow = true
    @Environment(\.emberPressed) private var pressed
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if scheme == .light { day } else { night }
    }

    private var day: some View {
        Group {
            if solid {
                shape.fill(Ember.solidGlass)
            } else if #available(iOS 26, *) {
                Color.clear.glassEffect(.regular.tint(.white.opacity(0.62)), in: shape)
            } else {
                shape.fill(LinearGradient(colors: [.white.opacity(0.86), .white.opacity(0.66)], startPoint: .top, endPoint: .bottom))
                    .background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay(shape.strokeBorder(Ember.ink.opacity(0.06), lineWidth: 1))
        .overlay(shape.fill(Ember.ink.opacity(pressed ? 0.05 : 0)))
        .shadow(color: Ember.shadow.opacity(shadow ? 0.12 : 0), radius: 14, y: 10)
    }

    private var night: some View {
        Group {
            if solid {
                shape.fill(Ember.solidGlass)
            } else if #available(iOS 26, *) {
                Color.clear.glassEffect(dark ? .regular.tint(Ember.c(0x2C1F1D).opacity(0.6)) : .regular, in: shape)
            } else if dark {
                shape.fill(LinearGradient(colors: [Color(red: 44/255, green: 31/255, blue: 29/255).opacity(0.78),
                                                   Color(red: 24/255, green: 17/255, blue: 16/255).opacity(0.78)],
                                          startPoint: .top, endPoint: .bottom))
                    .background(.ultraThinMaterial, in: shape)
            } else {
                shape.fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom))
                    .background(.ultraThinMaterial, in: shape)
            }
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.16 : 0.30), .white.opacity(dark ? 0.08 : 0.10)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .overlay(shape.fill(.white.opacity(pressed ? 0.10 : 0)))
        .shadow(color: Ember.shadow.opacity(shadow ? (dark ? 0.5 : 0.35) : 0), radius: dark ? 20 : 15, y: dark ? 16 : 10)
        .environment(\.colorScheme, .dark)
    }
}

extension View {
    /// The ember fill behind this view.
    func emberFill<S: InsettableShape>(_ shape: S, glow: Bool = true) -> some View { background(EmberFill(shape: shape, glow: glow)) }
    /// Glass behind this view: clear over imagery, warm-tinted (`dark`) on the char ground.
    func glass<S: InsettableShape>(_ shape: S, dark: Bool = true, shadow: Bool = true) -> some View {
        background(GlassFill(shape: shape, dark: dark, shadow: shadow))
    }
    /// A soft red glow behind a hero. Never a hard edge.
    func aura(_ strength: Double = 0.45, size: CGFloat = 420) -> some View {
        background(alignment: .top) {
            RadialGradient(colors: [Ember.glow.opacity(strength), Ember.glow.opacity(strength * 0.3), .clear],
                           center: .center, startRadius: 0, endRadius: size / 2)
                .frame(width: size * 1.4, height: size)
                .offset(y: -size * 0.35)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
    /// Photo cards, wine bands and posters look the same in both modes: everything on them resolves to night.
    func sameInBothModes() -> some View { environment(\.colorScheme, .dark) }
    /// A small line beside a heading, in quiet ink. Never a colour: colour is for what you can tap and for verdicts.
    func kicker() -> some View { font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
}

// MARK: - Button styles

/// The one main action per screen: an ember capsule that glows.
struct EmberButtonStyle: ButtonStyle {
    var height: CGFloat = 52
    var wide = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(height >= 46 ? 17 : 15, .semibold, cap: 1.6)
            .foregroundStyle(enabled ? .white : Ember.ink3)   // design-ok: a button that is off
            .multilineTextAlignment(.center)
            .padding(.horizontal, height >= 46 ? 20 : 16).padding(.vertical, wide ? 8 : 0)   // two lines at large text keep off the edges
            .lineLimit(wide ? nil : 1)   // a small button never breaks in two
            .fixedSize(horizontal: !wide, vertical: false)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            // Nothing to press yet: a quiet wash, never a paler red.
            .background { if enabled { EmberFill(shape: Capsule()) } else { Capsule().fill(Ember.wash) } }
            .contentShape(Capsule())
            .environment(\.emberPressed, configuration.isPressed)
            .weightedPress(configuration.isPressed, feel: PressFeel.primary)
    }
}

/// Secondary actions: a glass capsule.
struct GlassButtonStyle: ButtonStyle {
    var height: CGFloat = 44
    var wide = false
    var dark = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(15, .semibold, cap: 1.6)
            .foregroundStyle(Ember.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, wide ? 8 : 0)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .glass(Capsule(), dark: dark, shadow: !dark)
            .contentShape(Capsule())
            .environment(\.emberPressed, configuration.isPressed)
            .opacity(enabled ? 1 : 0.45)
            .weightedPress(configuration.isPressed, feel: PressFeel.secondary)
    }
}

/// On ember bands: a cream capsule with deep-ember text.
struct CreamButtonStyle: ButtonStyle {
    var height: CGFloat = 46
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(17, .semibold, cap: 1.6)
            .foregroundStyle(Ember.emberLo)
            .padding(.horizontal, 20)
            .frame(minHeight: height)
            .background(Ember.cream, in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.45)
            .weightedPress(configuration.isPressed, feel: PressFeel.firm)
    }
}

/// Text buttons: ink, fades while pressed, a light tap going down.
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(Ember.link)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .weightedPress(configuration.isPressed, feel: PressFeel.secondary, shrink: false, darken: false)
    }
}

/// A tappable hairline row: no box, a faint highlight across it while pressed.
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(Ember.press.opacity(configuration.isPressed ? 1 : 0).padding(.horizontal, -Theme.margin))
            .weightedPress(configuration.isPressed, feel: PressFeel.row, shrink: false, darken: false)
    }
}

/// Circles (RoundAction and IconCircle): the same heavy settle, the tap set by the circle's weight.
struct CircleButtonStyle: ButtonStyle {
    var weight: SensoryFeedback.Weight = .light
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.emberPressed, configuration.isPressed)
            .opacity(enabled ? 1 : 0.45)
            .weightedPress(configuration.isPressed, feel: .impact(weight: weight))
    }
}

extension ButtonStyle where Self == EmberButtonStyle {
    static var ember: EmberButtonStyle { EmberButtonStyle() }
    static func ember(height: CGFloat, wide: Bool = false) -> EmberButtonStyle { EmberButtonStyle(height: height, wide: wide) }
}
extension ButtonStyle where Self == GlassButtonStyle {
    static var glass: GlassButtonStyle { GlassButtonStyle() }
    static func glass(height: CGFloat = 44, wide: Bool = false, dark: Bool = true) -> GlassButtonStyle { GlassButtonStyle(height: height, wide: wide, dark: dark) }
}
extension ButtonStyle where Self == CreamButtonStyle { static var cream: CreamButtonStyle { CreamButtonStyle() } }
extension ButtonStyle where Self == TextLinkStyle { static var textLink: TextLinkStyle { TextLinkStyle() } }
extension ButtonStyle where Self == RowStyle { static var row: RowStyle { RowStyle() } }
extension ButtonStyle where Self == CircleButtonStyle {
    static var circle: CircleButtonStyle { CircleButtonStyle() }
    static func circle(_ weight: SensoryFeedback.Weight) -> CircleButtonStyle { CircleButtonStyle(weight: weight) }
}

// MARK: - Buttons

struct EmberButton: View {
    let title: String
    var icon: String? = nil
    var height: CGFloat = 52
    var wide = true
    /// On its way: the same button, the same size and colour, turning. Never greyed out and back.
    var working = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title).multilineTextAlignment(.center) } icon: { if let icon { Image(systemName: icon) } }
                .opacity(working ? 0 : 1)
                .overlay { if working { ProgressView().tint(.white) } }
        }
        .buttonStyle(EmberButtonStyle(height: height, wide: wide))
        .allowsHitTesting(!working)
    }
}

struct GlassButton: View {
    let title: String
    var icon: String? = nil
    var height: CGFloat = 44
    var wide = false
    var dark = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title).multilineTextAlignment(.center) } icon: { if let icon { Image(systemName: icon) } }
        }
        .buttonStyle(GlassButtonStyle(height: height, wide: wide, dark: dark))
    }
}

struct CreamButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) { Label { Text(title).multilineTextAlignment(.center) } icon: { if let icon { Image(systemName: icon) } } }
            .buttonStyle(.cream)
    }
}

struct TextLink: View {
    let title: String
    var chevron = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            if chevron { LinkLabel(title: title) } else { Text(title).multilineTextAlignment(.center) }
        }
        .buttonStyle(.textLink)
    }
}

/// The words of a link and its chevron: the same size and the same gap wherever one leads somewhere.
struct LinkLabel: View {
    let title: String
    var body: some View {
        HStack(spacing: 4) {
            Text(title).multilineTextAlignment(.leading)
            Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35).accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// A row of round actions: every label at one size, the largest at which the longest still fits.
struct RoundLabels: ViewModifier {
    let labels: [String]
    var each: CGFloat = 86
    @ScaledMetric(relativeTo: .footnote) private var own: CGFloat = 13
    @State private var width: CGFloat = 0
    private var size: CGFloat {
        let size = min(own, 19.5)
        guard width > 0, !labels.isEmpty else { return size }
        let room = min(each, width / CGFloat(labels.count)) - 2, font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let longest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return longest > room ? max(10, size * room / longest) : size
    }
    func body(content: Content) -> some View {
        content.environment(\.roundLabel, size).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
extension EnvironmentValues { @Entry var roundLabel: CGFloat? = nil }

/// A round action with its label under it: ember for the main one, a quiet flat circle for the rest.
struct RoundAction: View {
    let icon: String
    let label: String
    var primary = false
    var size: CGFloat = 56
    var overImagery = false
    /// In a row of equal columns: gives way when the phone is too narrow for all of them.
    var column = false
    var action: () -> Void
    @Environment(\.roundLabel) private var shared
    @ScaledMetric(relativeTo: .footnote) private var own: CGFloat = 13
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(primary ? .white : Ember.ink)
                    .frame(width: size, height: size)
                    .background {
                        if primary { EmberFill(shape: Circle()) } else if overImagery { GlassFill(shape: Circle()) } else { Circle().fill(Ember.wash) }
                    }
                Text(label)
                    .font(.system(size: shared ?? min(own, 19.5), weight: .semibold))   // design-ok: one size along a row, the largest its longest word fits at
                    .foregroundStyle(Ember.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            // Wide enough for "Recommend" and "Directions": a zoom source clips to this frame.
            .frame(minWidth: column ? size : max(size + 30, 84), maxWidth: max(size + 30, 84))
            .contentShape(Rectangle())
        }
        .buttonStyle(CircleButtonStyle(weight: primary ? .medium : .light))
        .accessibilityLabel(label)
    }
}

/// A glass circle with an icon: search, plus, share, close, back, profile. `ember` for the hot one (Friends' plus).
struct IconCircle: View {
    let icon: String
    let label: String
    var size: CGFloat = 40
    var ember = false
    var overImagery = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            IconCircleLabel(icon: icon, size: size, ember: ember, overImagery: overImagery)
        }
        .buttonStyle(CircleButtonStyle(weight: ember ? .medium : .light))
        .accessibilityLabel(label)
    }
}

/// The look of an IconCircle, for a ShareLink or Menu label.
struct IconCircleLabel: View {
    let icon: String
    var size: CGFloat = 40
    var ember = false
    var overImagery = false
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(ember ? .white : Ember.ink)
            .frame(width: size, height: size)
            .background {
                if ember { EmberFill(shape: Circle()) } else { GlassFill(shape: Circle(), dark: !overImagery, shadow: overImagery) }
            }
            .contentShape(Circle())
            .tapTarget()
    }
}

/// A filter chip: glass; selected is solid white with deep wine text at night, ink with cream text by day.
struct Chip: View {
    let text: String
    var selected = false
    var overImagery = false
    var inset: CGFloat = 14
    var body: some View {
        Text(text)
            .font(.system(.subheadline, weight: .semibold))
            .padding(.horizontal, inset)
            .frame(minHeight: 34)
            .foregroundStyle(selected ? Ember.selectedText : Ember.ink)
            .background {
                if selected {
                    Capsule().fill(Ember.selectedFill)
                } else if overImagery {
                    GlassFill(shape: Capsule(), shadow: false)
                } else {
                    Capsule().fill(Ember.wash)
                }
            }
            .contentShape(Capsule())
            .tapTarget()
            .accessibilityAddTraits(selected ? .isSelected : [])
            .animation(Weight.fade, value: selected)
            .sensoryFeedback(.selection, trigger: selected) { _, new in new }
    }
}

/// Month / All time: a glass track with a white thumb that springs across.
struct Segment<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button { withAnimation(Weight.settle) { selection = value } } label: {
                    Text(title)
                        .font(.system(.footnote, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(selection == value ? Ember.thumbText : Ember.ink2)
                        .padding(.horizontal, 12).frame(minHeight: 30)
                        .background {
                            if selection == value {
                                Capsule().fill(Color.white).shadow(color: Ember.shadow.opacity(scheme == .light ? 0.12 : 0), radius: 4, y: 2)
                                    .matchedGeometryEffect(id: "thumb", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                        .tapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(4)
        .background { if scheme == .light { Capsule().fill(Ember.wash) } else { GlassFill(shape: Capsule(), dark: true, shadow: false) } }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A line of tabs: words on a hairline, the chosen one in ink with a rule under it. Something else can sit at the right.
struct LineTabs<T: Hashable, Trailing: View>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @ViewBuilder var trailing: Trailing
    @Namespace private var ns
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 0) { tabs.fixedSize(); Spacer(minLength: 16); trailing }
            VStack(alignment: .leading, spacing: 0) { trailing; tabs.fixedSize() }
            VStack(alignment: .leading, spacing: 0) { trailing; ScrollView(.horizontal, showsIndicators: false) { tabs } }
        }
        .background(alignment: .bottom) { Rectangle().fill(Ember.line).frame(height: 2) }
        .sensoryFeedback(.selection, trigger: selection)
    }
    private var tabs: some View {
        HStack(spacing: 20) {
            ForEach(options, id: \.0) { value, title in
                let on = selection == value
                Button { withAnimation(Weight.settle) { selection = value } } label: {
                    // Semibold keeps its room, so nothing moves when you choose.
                    Text(title).font(.system(.body, weight: .semibold)).lineLimit(1).fixedSize().hidden()
                        .overlay(alignment: .leading) {
                            Text(title).font(.system(.body, weight: on ? .semibold : .regular)).lineLimit(1).fixedSize().foregroundStyle(on ? Ember.ink : Ember.ink2)
                        }
                        .frame(minHeight: 48)
                        .overlay(alignment: .bottom) {
                            if on { Rectangle().fill(Ember.ink).frame(height: 2).matchedGeometryEffect(id: "rule", in: ns) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// One big line with attitude.
struct Poster: View {
    let line: String
    var step = TypoStep.title
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(line).typo(step).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A hairline between rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(Ember.line).frame(height: 1).accessibilityHidden(true) }
}

// MARK: - The sweep: surfaces, sheet close, list rows

extension View {
    /// A group of rows, or a small card, inside a screen: a plate that sits close to the page. Fields and controls
    /// you set are wells instead (see Plate).
    func emberSurface<S: InsettableShape>(_ shape: S) -> some View { background(PlateFill(shape: shape, low: true)) }
}

/// A sheet's close, for toolbars only: a glass circle with a cross (Liquid Glass's own close on iOS 26). Anywhere else iOS 26
/// draws it as the word, so use an IconCircle there.
struct CloseButton: View {
    var label = String(localized: "Close")
    let action: () -> Void
    @State private var taps = 0
    var body: some View {
        if #available(iOS 26, *) {
            // Ink, not the app's red: a close is never the main action.
            Button(role: .close) { taps += 1; action() }.accessibilityLabel(label)
                .tint(Ember.ink)
                .sensoryFeedback(.impact(weight: .light), trigger: taps)
        } else {
            Button(action: action) {
                Image(systemName: "xmark").scaledFont(14, .bold, cap: 1.35).foregroundStyle(Ember.ink)
                    .frame(width: 32, height: 32).glass(Circle(), shadow: false).tapTarget()
            }
            .buttonStyle(.circle)
            .accessibilityLabel(label)
        }
    }
}

/// Rows in a settings list: on char, separated by hairlines, no inset boxes.
let emberRow = Color.clear

extension View {
    /// Turns off iOS 26's soft blur under the navigation bar where content runs behind it (a photo, a map).
    @ViewBuilder func noTopEdgeEffect(_ hidden: Bool = true) -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(hidden, for: .top) } else { self }
    }
    /// The end of a page that scrolls under the tab bar. iOS shades that edge grey over a map, which looks like dirt on cream,
    /// and lets the words under the bar show through it, bent. The page's own ground is there instead, full by the bar's top.
    func groundTabEdge() -> some View {
        noBottomEdgeEffect().overlay {
            GeometryReader { g in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom).frame(height: 32)
                    // Solid, not nearly: at 96% a big heading is still a smudge in the glass, and a map a grey block.
                    Theme.ground.frame(height: g.safeAreaInsets.bottom)
                }
                .frame(width: g.size.width, height: g.size.height + g.safeAreaInsets.bottom)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    @ViewBuilder private func noBottomEdgeEffect() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .bottom) } else { self }
    }
    /// Under a button that stays at the bottom of a page: what scrolls beneath fades out before it reaches the button,
    /// never a hard cut and never a line. The one edge for every such button.
    func bottomGround() -> some View {
        background {
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom).frame(height: 24)
                Theme.ground
            }
            .padding(.top, -12).ignoresSafeArea().allowsHitTesting(false)
        }
    }

    /// A hard top edge: content scrolling under a bar is cut cleanly rather than fading through it.
    /// `on` false: no edge at all, for a page whose art runs up behind the bar until it's scrolled.
    func groundBar() -> some View {
        toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar).solidTopEdge()
    }
    @ViewBuilder func solidTopEdge(_ on: Bool = true) -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectStyle(.hard, for: .top).scrollEdgeEffectHidden(!on, for: .top) } else { self }
    }
}

// MARK: - Sheets as tall as what's in them

/// A short sheet: exactly as tall as its content, and it can still be pulled up when the text is very large.
/// The content scrolls inside it, so nothing is ever cut off.
struct SnugSheet<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @State private var height: CGFloat = 400
    var body: some View {
        ScrollView {
            content()
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { h in if h > 0 { height = h } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height), .large])
        .presentationBackground(Theme.ground)
    }
}

extension View {
    /// The same for a sheet with a title bar and a main button at the bottom: `content` is the height of what scrolls between them.
    func asTallAs(_ content: CGFloat) -> some View { presentationDetents([.height(content + 148), .large]) }
}

// MARK: - Fingers and first-time hints

extension View {
    /// At least a 44 pt square to tap, for small icons and pills, without moving anything: the extra room is
    /// invisible and lent back to the layout.
    func tapTarget(_ side: CGFloat = 44) -> some View { modifier(TapTarget(side: side)) }
}

private struct TapTarget: ViewModifier {
    let side: CGFloat
    @State private var size = CGSize(width: 44, height: 44)
    func body(content: Content) -> some View {
        let h = max(0, (side - size.width) / 2), v = max(0, (side - size.height) / 2)
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .padding(.horizontal, h).padding(.vertical, v)
            .contentShape(Rectangle())
            .padding(.horizontal, -h).padding(.vertical, -v)
    }
}

/// A one-line hint beside a control, shown the first time the control appears and never again (remembered in
/// UserDefaults as `hint.<key>`). Small and inline, not a popover. `-resetHints` brings them all back (DEBUG).
struct FirstUseHint: View {
    let key: String
    let text: String
    @State private var showing: Bool
    init(_ key: String, _ text: String) {
        self.key = key; self.text = text
        #if DEBUG
        if Launch.has("-resetHints") { UserDefaults.standard.removeObject(forKey: "hint." + key) }
        #endif
        _showing = State(initialValue: !UserDefaults.standard.bool(forKey: "hint." + key))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showing {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "hand.point.up.left.fill").foregroundStyle(Ember.ember).accessibilityHidden(true)
                    Text(text).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(.footnote, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .onAppear { UserDefaults.standard.set(true, forKey: "hint." + key) }
    }
}
