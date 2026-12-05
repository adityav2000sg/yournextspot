import SwiftUI
import MapKit

/// Quiet, monochrome look. Colour is reserved for things that carry meaning.
enum Theme {
    static let ground = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let fill = Color(uiColor: .tertiarySystemFill)
    static let hairline = Color(uiColor: .separator)
    // Shophouse palette: Peranakan teal, terracotta, saffron.
    static let primary = dynamic(light: 0x0F6E66, dark: 0x4FC2B4)
    static let secondary = dynamic(light: 0xC2593A, dark: 0xE8825F)
    static let tertiary = dynamic(light: 0xD99A1E, dark: 0xF0B94A)
    /// Text on a primary-filled button: white in light mode, deep ink in dark.
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x06201D)
    /// Deep teal for the passport cover.
    static let ink = Color(hex: 0x0B4640)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    /// Figures: medium weight, tabular digits. Sturdy without shouting.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    static func verdict(_ s: Double) -> String {
        switch s {
        case 9...: return "Loved it"
        case 8..<9: return "Really good"
        case 7..<8: return "Good"
        case 5..<7: return "Fine"
        default: return "Not again"
        }
    }

    static func icon(for category: MKPointOfInterestCategory?) -> String {
        switch category {
        case .some(.cafe): return "cup.and.saucer"
        case .some(.bakery): return "birthday.cake"
        case .some(.nightlife), .some(.brewery), .some(.winery): return "wineglass"
        case .some(.foodMarket): return "basket"
        default: return "fork.knife"
        }
    }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.medium))
            .kerning(0.6)
            .foregroundStyle(.secondary)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let subtitle { Eyebrow(text: subtitle) }
                Text(title).font(.system(size: 32, weight: .semibold)).kerning(-0.6)
            }
            Spacer()
            trailing
        }
        .padding(.top, 8)
    }
}

struct CircleButton: View {
    let icon: String
    var label: String
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 36, height: 36)
                .background(Theme.card, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct Chip: View {
    let text: String
    var icon: String? = nil
    var selected = false
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.footnote) }
            Text(text)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14).padding(.vertical, 9)
        .foregroundStyle(selected ? Theme.onPrimary : .primary)
        .background(selected ? Theme.primary : Theme.card, in: Capsule())
    }
}

/// A score shown as a ring that fills toward 10, with the number inside.
struct ScoreRing: View {
    let score: Double
    var size: CGFloat = 40
    var line: CGFloat = 3
    var body: some View {
        ZStack {
            Circle().stroke(Theme.primary.opacity(0.15), lineWidth: line)
            Circle()
                .trim(from: 0, to: score / 10)
                .stroke(Theme.primary, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(score, format: .number.precision(.fractionLength(1)))
                .font(Theme.figure(size * 0.32, .semibold))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Score \(score, specifier: "%.1f") out of 10")
    }
}

/// Stand-in for the user's own photos until real ones exist.
struct PhotoTile: View {
    var shade: Double = 0.5
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(white: 0.62 + shade * 0.25))
            .overlay(Image(systemName: "photo").foregroundStyle(.white.opacity(0.8)))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}
