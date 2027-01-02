import SwiftUI

// MARK: - Plate: what things are made of.
//
// Two materials, lit from above, and nothing between them:
// - a plate stands proud of the page: a fine highlight along its top edge, a tight shadow where it sits and a wide one under it.
//   For things you act on or pick up (a question, a card, a group you can tap).
// - quiet is flat: a breath of ink on whatever it's on, no edge and no shadow. For fields you fill and second-choice buttons.
//   Nothing is ever pressed in: an inner shadow on cream reads as a dent, not as depth.
// Corners come in four sizes, so everything on a screen nests.

enum Corner {
    /// Cards led by a photo or a question.
    static let hero: CGFloat = 30
    /// Cards and groups of rows.
    static let card: CGFloat = 24
    /// Controls and tiles inside a card.
    static let tile: CGFloat = 18
    /// Fields and small tiles.
    static let small: CGFloat = 14

    static func shape(_ r: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: r, style: .continuous) }
}

extension Ember {
    static let plateTop = d(UIColor(hex: 0x251B18), UIColor(hex: 0xFFFFFF))
    static let plateFoot = d(UIColor(hex: 0x1A1311), UIColor(hex: 0xFFFBF5))
    /// The plates waiting behind the front one, each a step further back.
    static let plateBack = d(UIColor(hex: 0x2B201D), UIColor(hex: 0xF6E9DD))
    static let plateBack2 = d(UIColor(hex: 0x211816), UIColor(hex: 0xEDDDCF))
    static let plateEdge = d(UIColor(white: 1, alpha: 0.15), UIColor(white: 1, alpha: 1), hcDark: UIColor(white: 1, alpha: 0.34))
    static let plateLine = d(UIColor(white: 1, alpha: 0.07), UIColor(hex: 0x3A2A14).withAlphaComponent(0.12),
                             hcDark: UIColor(white: 1, alpha: 0.22), hcLight: UIColor(hex: 0x3A2A14).withAlphaComponent(0.34))
    static let plateContact = d(UIColor(white: 0, alpha: 0.8), UIColor(hex: 0x3A2A14).withAlphaComponent(0.12))
    static let plateCast = d(UIColor(white: 0, alpha: 0.7), UIColor(hex: 0x3A2A14).withAlphaComponent(0.17))

    /// A tick: flat chili, so four in a list stay calm.
    static let yes = d(UIColor(hex: 0xB3202F), UIColor(hex: 0xA3172B))
    /// The ring around a cross.
    static let ring = d(UIColor(hex: 0xFFECDC).withAlphaComponent(0.24), UIColor(hex: 0x1E1A16).withAlphaComponent(0.2),
                        hcDark: UIColor(hex: 0xFFECDC).withAlphaComponent(0.6), hcLight: UIColor(hex: 0x1E1A16).withAlphaComponent(0.6))
}

/// A plate's surface, edge and shadows.
struct PlateFill<S: InsettableShape>: View {
    let shape: S
    /// 0 for the front plate, 1 and 2 for the ones waiting behind it.
    var depth = 0
    /// Close to the page: a smaller shadow, for groups of rows that aren't the thing to act on.
    var low = false
    var body: some View {
        shape
            .fill(depth == 0 ? AnyShapeStyle(LinearGradient(colors: [Ember.plateTop, Ember.plateFoot], startPoint: .top, endPoint: .bottom))
                  : AnyShapeStyle(depth == 1 ? Ember.plateBack : Ember.plateBack2))
            .shadow(color: Ember.plateContact, radius: 1.5, y: 1)
            .shadow(color: Ember.plateCast.opacity(low ? 0.6 : 1), radius: low ? 9 : 17, y: low ? 5 : 14)
            .overlay(shape.strokeBorder(Ember.plateLine, lineWidth: 1))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Ember.plateEdge, Ember.plateEdge.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.12)), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

extension View {
    /// Stands proud of the page.
    func plate<S: InsettableShape>(_ shape: S) -> some View { background(PlateFill(shape: shape)) }
    /// Flat, a breath of ink.
    func quiet<S: InsettableShape>(_ shape: S) -> some View { background(shape.fill(Ember.wash).accessibilityHidden(true)) }
}

/// What goes inside every Menu and contextMenu. iOS colours a menu's icons with the page's tint, so Chili's red icons stood beside
/// black words: here each icon is the colour of its words. One that deletes, removes or blocks is `role: .destructive` with
/// `.tint(.red)`, Apple's own red for both its word and its icon.
struct MenuItems<Items: View>: View {
    @ViewBuilder var items: Items
    var body: some View { items.tint(Color.primary) }
}

/// The quieter of two answers: a flat capsule, the same height as the main one.
struct QuietButtonStyle: ButtonStyle {
    var height: CGFloat = 52
    var tint = Ember.ink
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(17, .semibold, cap: 1.6)
            .foregroundStyle(tint)
            .lineLimit(2).minimumScaleFactor(0.8)
            .padding(.horizontal, 16).padding(.vertical, 8)   // two lines at large text keep off the edges
            .frame(maxWidth: .infinity, minHeight: height)
            .quiet(Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.45)
            .weightedPress(configuration.isPressed, feel: PressFeel.secondary)
    }
}

extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { QuietButtonStyle() } }

/// The icon at the start of a row: ink on a breath of ink. Red is kept for the one thing to press, so a list of rows stays calm.
struct IconTile: View {
    let icon: String
    var side: CGFloat = 38
    var glyph: CGFloat = 16
    var body: some View {
        Image(systemName: icon).scaledFont(glyph, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
            .frame(width: min(28, side), height: side)
            .accessibilityHidden(true)
    }
}

// MARK: - The verdict control

/// The five verdicts in the order the logging card slides: Never on the left, Obsessed on the right. They sit straight on
/// whatever holds them, with no tray and no blocks of colour. Pick one and its mark fills in while the others step back.
struct VerdictButtons: View {
    var picked: Rating?
    /// What they've said before, somewhere else: filled in, still to be tapped.
    var said: Rating? = nil
    var pick: (Rating) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Accessibility sizes get a row each, so every word is readable.
        let tall = typeSize.isAccessibilitySize
        let layout = tall ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(ByWidth())
        layout {
            ForEach(Rating.allCases) { r in
                Button { pick(r) } label: { face(r, tall: tall) }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(r.word)
                    .accessibilityAddTraits((picked ?? said) == r ? .isSelected : [])
            }
        }
        // The control as a whole, not each button: a disabled button fades, and the one you picked shouldn't.
        .allowsHitTesting(picked == nil)
        .animation(Weight.fade, value: picked)
    }

    private func face(_ r: Rating, tall: Bool) -> some View {
        let on = (picked ?? said) == r
        let layout = tall ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            // The same coloured marks as on the log form and everywhere a verdict shows, always with the word under it.
            RatingMark(rating: r, size: 44)
            // Bold keeps its room, so the row never shifts when you pick.
            Text(r.short).scaledFont(tall ? 17 : 13, .bold, cap: tall ? 1.4 : 1.2).opacity(0)
                .overlay { Text(r.short).scaledFont(tall ? 17 : 13, on ? .bold : .medium, cap: tall ? 1.4 : 1.2).foregroundStyle(Ember.ink) }
                .lineLimit(1).minimumScaleFactor(0.7)
            if tall { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, minHeight: tall ? 48 : 62)
        .opacity(on || (picked ?? said) == nil ? 1 : picked == nil ? 0.5 : 0.28)
        .contentShape(Rectangle())
    }
}

/// A row whose children get the room their words need, and an equal share of what's left. In equal columns "Obsessed" filled
/// its own and touched "Go back". Too little room for all: each gives up the same part, so none is smaller than the rest.
private struct ByWidth: Layout {
    private func widths(_ subviews: Subviews, in total: CGFloat) -> [CGFloat] {
        let own = subviews.map { $0.sizeThatFits(.unspecified).width }, all = own.reduce(0, +)
        guard all > 0 else { return own }
        return all > total ? own.map { $0 * total / all } : own.map { $0 + (total - all) / CGFloat(own.count) }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
        let total = proposal.width.map { $0.isFinite ? $0 : own } ?? own
        let w = widths(subviews, in: total)
        return CGSize(width: total, height: zip(subviews, w).map { $0.sizeThatFits(.init(width: $1, height: nil)).height }.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (s, w) in zip(subviews, widths(subviews, in: bounds.width)) {
            s.place(at: CGPoint(x: x, y: bounds.minY), proposal: .init(width: w, height: bounds.height))
            x += w
        }
    }
}

// MARK: - The question card

/// One question at a time about a spot: its photo leads, the name sits on the shade, and the answer is underneath.
/// Waiting on you and Been there? are both this, so they read as one thing. `behind` is how many more are waiting.
struct QuestionCard<Lead: View, Answer: View>: View {
    let place: Place
    let title: String
    let subtitle: String
    var behind = 0
    /// What tapping the photo does; nil opens the spot's page, which grows out of the photo.
    var openPhoto: (() -> Void)? = nil
    var photoHeight: CGFloat = 216
    @ViewBuilder var lead: Lead
    @ViewBuilder var answer: Answer

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let openPhoto { Button(action: openPhoto) { photo } } else { ZoomLink(value: Route.place(place)) { photo } }
            }
            // Photos never shrink under the thumb: this one only darkens.
            .buttonStyle(HeavyPressStyle(shrink: false))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(subtitle)")
            .accessibilityAddTraits(.isButton)
            VStack(alignment: .leading, spacing: 12) { answer }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 16)
        }
        .questionPlate(behind: behind)
    }

    private var photo: some View { PlaceHero(place: place, title: title, subtitle: subtitle, height: photoHeight) { lead } }
}

/// A spot's photo with its name on the shade.
struct PlaceHero<Lead: View>: View {
    let place: Place
    let title: String
    let subtitle: String
    var height: CGFloat = 216
    @ViewBuilder var lead: Lead
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @State private var wordsHeight: CGFloat = 0
    /// No photo, so the map of its street with the words on plain ground below it. Words on a photo are cream in both looks;
    /// on plain ground they follow the look, or half the card is black and half white by day. Nil until the picture has said.
    @State private var street: Bool?
    private var onStreet: Bool { street ?? (place.hasStreet && PlaceImages.shared.ready(place, size: Self.picture, credited: true) == nil) }
    private static var picture: CGSize { CGSize(width: 780, height: 480) }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            lead.padding(.bottom, 4)
            FullName(title, step: .large).foregroundStyle(onStreet ? Ember.ink : Ember.paper)
            Text(subtitle).scaledFont(15, cap: 1.5).foregroundStyle(onStreet ? Ember.ink2 : Ember.paper.opacity(0.9))
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
            .padding(.horizontal, 20).padding(.vertical, 16)
            // Taller when a long name in large text needs it: at a fixed height the top of the name was cut off.
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
            .fixedSize(horizontal: false, vertical: true)
            .background { Color.clear.overlay(PlaceThumb(place: place, size: Self.picture, corner: 0, hero: true, words: typeSize > .xLarge ? 0.2 : 0.3,
                                                               street: wordsHeight > 0 ? max(0, 1 - (wordsHeight + 28) / max(height, wordsHeight + 32)) : nil, credited: true, bothLooks: true)) }
            .clipped()
            .contentShape(Rectangle())
            .environment(\.colorScheme, onStreet ? scheme : .dark)
            .onPreferenceChange(StreetUp.self) { up in Task { @MainActor in if street != up { withAnimation(Weight.fade) { street = up } } } }
    }
}


/// A small button on a line of words: "Not yet", "Change". The shape says it can be tapped.
struct SmallPill: View {
    let title: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).scaledFont(13, .semibold, cap: 1.35).accessibilityHidden(true) }
            Text(title).font(.system(.subheadline, weight: .semibold))
        }
        .foregroundStyle(Ember.ink)
        .padding(.horizontal, 12).frame(minHeight: 32).background(Ember.ink.opacity(0.08), in: Capsule())
        .tapTarget()
    }
}

/// "How was it?" on the left, a way out ("I wasn't there") on the right.
struct QuestionLine: View {
    var question = String(localized: "How was it?")
    let decline: String
    var hidden = false
    var action: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(question).font(Typo.headline).foregroundStyle(Ember.ink)
            Spacer(minLength: 0)
            Button(action: action) {
                SmallPill(title: decline)
            }
            .buttonStyle(.pressable)
            .opacity(hidden ? 0 : 1)
            .disabled(hidden)
        }
        .padding(.horizontal, 8)
    }
}

extension View {
    /// The plate a question sits on, with the edges of up to two more behind it.
    func questionPlate(behind: Int) -> some View {
        let shape = Corner.shape(Corner.hero)
        let backs = min(2, max(0, behind))
        return clipShape(shape)
            // The photo's own top edge catches the light, as the plate's does.
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.1)), lineWidth: 1).allowsHitTesting(false))
            .background {
                ZStack(alignment: .bottom) {
                    if backs > 1 { PlateFill(shape: shape, depth: 2).frame(height: 90).padding(.horizontal, 24).offset(y: 20) }
                    if backs > 0 { PlateFill(shape: shape, depth: 1).frame(height: 90).padding(.horizontal, 12).offset(y: 10) }
                    PlateFill(shape: shape)
                }
            }
            .padding(.bottom, CGFloat(backs) * 10)
    }
}

extension AnyTransition {
    /// The next card comes up from behind the one you answered.
    @MainActor static var nextCard: AnyTransition {
        guard !UIAccessibility.isReduceMotionEnabled else { return .opacity }
        return .asymmetric(insertion: .scale(scale: 0.94, anchor: .bottom).combined(with: .opacity), removal: .opacity)
    }
}
