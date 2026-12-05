import SwiftUI
import MapKit

// MARK: - Design system (see the plan: type scale, 8pt spacing, Shophouse colours)

enum Theme {
    // Colour roles
    static let primary = dynamic(light: 0x0F6E66, dark: 0x4FC2B4)      // Peranakan teal
    static let restaurant = dynamic(light: 0xC2593A, dark: 0xE8825F)   // terracotta
    static let coffee = dynamic(light: 0xC98A12, dark: 0xF0B94A)       // saffron
    static let bar = dynamic(light: 0x4B4FA8, dark: 0x8D92F0)          // night indigo
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x06201D)

    static let ground = dynamic(light: 0xF6F2EC, dark: 0x12110F)     // warm paper, not system grey
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1E1C19)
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
    static func display(_ size: CGFloat = 64) -> Font { .system(size: size, weight: .semibold).monospacedDigit() }
    static let largeTitle = Font.system(size: 34, weight: .bold)
    static let title = Font.system(size: 24, weight: .semibold)
    static let stat = Font.system(size: 28, weight: .semibold).monospacedDigit()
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
            Text(title).font(.system(size: 22, weight: .semibold))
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
        .buttonStyle(.plain)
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
        .buttonStyle(.plain)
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
    }
}

/// Score shown as a verdict word plus the number.
struct ScoreBadge: View {
    let score: Double
    var large = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(score, format: .number.precision(.fractionLength(1)))
                .font(large ? Typo.stat : .system(size: 17, weight: .semibold).monospacedDigit())
            Text(Verdict.word(score)).font(large ? Typo.secondary : Typo.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

enum Verdict {
    static func word(_ s: Double) -> String {
        switch s {
        case 9...: return "Obsessed"
        case 8..<9: return "Would go back"
        case 7..<8: return "Solid"
        case 5..<7: return "Meh"
        default: return "Never again"
        }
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
            .overlay(Image(systemName: experience.icon).font(.system(size: 22, weight: .medium)).foregroundStyle(.white.opacity(0.9)))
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
    var tilt: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: experience.icon).font(.system(size: size * 0.16, weight: .medium))
            Spacer(minLength: 0)
            Text(area).font(.system(size: max(15, size * 0.14), weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            Text("\(cityName) · \(date)").font(.system(size: max(13, size * 0.085)))
                .opacity(0.75).lineLimit(1).minimumScaleFactor(0.8)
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
        .overlay(alignment: .topTrailing) {
            Circle().strokeBorder(experience.color.opacity(0.3), lineWidth: 1.2)
                .overlay(Circle().strokeBorder(experience.color.opacity(0.2), lineWidth: 1).padding(size * 0.035))
                .frame(width: size * 0.34, height: size * 0.34)
                .padding(size * 0.1)
        }
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
        .rotationEffect(.degrees(tilt))
        .accessibilityElement(children: .combine)
    }
}
