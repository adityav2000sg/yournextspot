import SwiftUI

// MARK: - Ember (docs/ember/EMBER.md): Chili's design system from 1.3.1
//
// One heat spectrum (cream, saffron, orange, chili, wine, char). The hotter something is, the hotter its colour
// and the more it glows. Glass only floats (over the map and photos, the tab bar, notification-style rows).
// Every button is one of: EmberButton, GlassButton, RoundAction, IconCircle, Chip, Segment, CreamButton,
// TextLink, Row. Each has its own pressed state and haptic.

enum Ember {
    static func c(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }

    static let char = c(0x0B0807)
    static let ink = c(0xF7EEE6)
    static let ink2 = ink.opacity(0.62)
    static let ink3 = ink.opacity(0.40)
    static let line = Color(red: 1, green: 236 / 255, blue: 220 / 255).opacity(0.10)
    static let kicker = c(0xFF9A6E)
    static let link = c(0xFF8E7E)
    static let saffronText = c(0xFFC49A)
    static let emberHi = c(0xFF8A5C)
    static let ember = c(0xF0433A)
    static let emberLo = c(0xA3172B)
    static let glow = c(0xF0433A)
    static let wine = c(0x8E0F1E)
    static let bandA = c(0x3E0710), bandB = c(0x7A0D1C), bandC = c(0xB71C31)
    static let cream = c(0xFFF3E8)
    static let selectedText = c(0x2A060C)
    static let solidGlass = c(0x241A18)
    static let spectrum: [Color] = [0xFFF1E2, 0xFFC46B, 0xFF6A3D, 0xE5303F, 0x8E0F1E, 0x3A0710].map(c)

    /// The ember fill: a radial light from the top-left.
    static var fill: RadialGradient {
        RadialGradient(stops: [.init(color: emberHi, location: 0), .init(color: ember, location: 0.42), .init(color: emberLo, location: 1)],
                       center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 260)
    }
    /// Hot text: big numbers and poster accents.
    static var hot: LinearGradient {
        LinearGradient(stops: [.init(color: c(0xFFE6CF), location: 0), .init(color: c(0xFFB37A), location: 0.38),
                               .init(color: c(0xFF6A3D), location: 0.70), .init(color: c(0xE5303F), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
    /// Full-bleed wine bands, at 118°.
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

/// The ember fill in a shape, with its top highlight and glow. Halves its glow while pressed.
struct EmberFill<S: InsettableShape>: View {
    let shape: S
    var glow = true
    @Environment(\.emberPressed) private var pressed
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        shape.fill(Ember.fill)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
            .brightness(pressed ? -0.05 : 0)
            .shadow(color: Ember.glow.opacity(glow && enabled ? 0.45 : 0), radius: pressed ? 6.5 : 13, y: pressed ? 4 : 8)
    }
}

/// Glass. Over imagery it's clear; on the char ground (`dark`) it's tinted warm. Solid with Reduce Transparency.
struct GlassFill<S: InsettableShape>: View {
    let shape: S
    var dark = false
    var shadow = true
    @Environment(\.emberPressed) private var pressed
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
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
        .shadow(color: .black.opacity(shadow ? (dark ? 0.5 : 0.35) : 0), radius: dark ? 20 : 15, y: dark ? 16 : 10)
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
    /// Hot text, for giant numbers and poster accents.
    func hotText() -> some View { foregroundStyle(Ember.hot) }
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
    /// A small sentence-case kicker colour line above a poster line.
    func kicker() -> some View { font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker) }
}

// MARK: - Button styles

/// The one main action per screen: an ember capsule that glows.
struct EmberButtonStyle: ButtonStyle {
    var height: CGFloat = 52
    var wide = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: height >= 46 ? 17 : 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, height >= 46 ? 22 : 16)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .emberFill(Capsule())
            .contentShape(Capsule())
            .environment(\.emberPressed, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isPressed) { _, new in new && enabled }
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
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Ember.ink)
            .padding(.horizontal, 18)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: height)
            .glass(Capsule(), dark: dark, shadow: !dark)
            .contentShape(Capsule())
            .environment(\.emberPressed, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, new in new && enabled }
    }
}

/// On wine bands: a cream capsule with wine text.
struct CreamButtonStyle: ButtonStyle {
    var height: CGFloat = 46
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Ember.wine)
            .padding(.horizontal, 20)
            .frame(minHeight: height)
            .background(Ember.cream, in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isPressed) { _, new in new && enabled }
    }
}

/// Text buttons: link colour, fades while pressed.
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(Ember.link)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A tappable hairline row: no box, a faint highlight across it while pressed.
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(Color.white.opacity(configuration.isPressed ? 0.06 : 0).padding(.horizontal, -Theme.margin))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, new in new }
    }
}

/// Circles (RoundAction and IconCircle): a bouncier spring.
struct CircleButtonStyle: ButtonStyle {
    var weight: SensoryFeedback.Weight = .light
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.emberPressed, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(enabled ? 1 : 0.45)
            .animation(.spring(duration: 0.3, bounce: 0.55), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: weight), trigger: configuration.isPressed) { _, new in new && enabled }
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
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: { if let icon { Image(systemName: icon) } }
        }
        .buttonStyle(EmberButtonStyle(height: height, wide: wide))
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
            Label { Text(title) } icon: { if let icon { Image(systemName: icon) } }
        }
        .buttonStyle(GlassButtonStyle(height: height, wide: wide, dark: dark))
    }
}

struct CreamButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) { Label { Text(title) } icon: { if let icon { Image(systemName: icon) } } }
            .buttonStyle(.cream)
    }
}

struct TextLink: View {
    let title: String
    var chevron = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                if chevron { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)) }
            }
        }
        .buttonStyle(.textLink)
    }
}

/// A round action with its label under it: ember for the main one, glass for the rest.
struct RoundAction: View {
    let icon: String
    let label: String
    var primary = false
    var size: CGFloat = 56
    var overImagery = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(primary ? .white : Ember.ink)
                    .frame(width: size, height: size)
                    .background {
                        if primary { EmberFill(shape: Circle()) } else { GlassFill(shape: Circle(), dark: !overImagery) }
                    }
                Text(label)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Ember.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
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
    }
}

/// A filter chip: glass; selected is solid white with deep wine text.
struct Chip: View {
    let text: String
    var selected = false
    var overImagery = false
    var body: some View {
        Text(text)
            .font(.system(.subheadline, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .foregroundStyle(selected ? Ember.selectedText : Ember.ink)
            .background {
                if selected {
                    Capsule().fill(Color.white).shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                } else {
                    GlassFill(shape: Capsule(), dark: !overImagery, shadow: false)
                }
            }
            .contentShape(Capsule())
            .animation(.snappy(duration: 0.2), value: selected)
            .sensoryFeedback(.selection, trigger: selected) { _, new in new }
    }
}

/// Month / All time: a glass track with a white thumb that springs across.
struct Segment<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button { withAnimation(.spring(duration: 0.3, bounce: 0.3)) { selection = value } } label: {
                    Text(title)
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(selection == value ? Ember.selectedText : Ember.ink2)
                        .padding(.horizontal, 14).frame(minHeight: 30)
                        .background {
                            if selection == value {
                                Capsule().fill(Color.white).matchedGeometryEffect(id: "thumb", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(3)
        .glass(Capsule(), shadow: false)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A poster line: a small kicker, then one big Bricolage line with attitude.
struct Poster: View {
    var kicker: String? = nil
    let line: String
    var size: CGFloat = 36
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let kicker { Text(kicker).kicker() }
            Text(line).font(Typo.display(size)).tracking(-size * 0.03).foregroundStyle(Ember.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A hairline between rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(Ember.line).frame(height: 1).accessibilityHidden(true) }
}

// MARK: - The sweep: surfaces, sheet close, list rows

extension View {
    /// A quiet surface for a control or a small group inside a sheet: a breath of warmth on char and a fine line,
    /// never a white box. Sections themselves sit straight on char.
    func emberSurface<S: InsettableShape>(_ shape: S) -> some View {
        background(shape.fill(Ember.ink.opacity(0.045)))
            .overlay(shape.strokeBorder(Ember.line, lineWidth: 1).allowsHitTesting(false))
    }
}

/// A sheet's close: a glass circle with a cross (Liquid Glass's own close on iOS 26).
struct CloseButton: View {
    var label = "Close"
    let action: () -> Void
    @State private var taps = 0
    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close) { taps += 1; action() }.accessibilityLabel(label)
                .sensoryFeedback(.impact(weight: .light), trigger: taps)
        } else {
            Button(action: action) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Ember.ink)
                    .frame(width: 32, height: 32).glass(Circle(), shadow: false)
            }
            .buttonStyle(.circle)
            .accessibilityLabel(label)
        }
    }
}

/// Rows in a settings list: on char, separated by hairlines, no inset boxes.
let emberRow = Color.clear
