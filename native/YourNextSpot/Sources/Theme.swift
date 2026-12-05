import SwiftUI

/// Quiet, monochrome look. Colour is only used where it carries meaning.
enum Theme {
    static let ground = Color(uiColor: .systemBackground)
    static let raised = Color(uiColor: .secondarySystemBackground)
    static let hairline = Color(uiColor: .separator)

    /// Big numbers: light weight, tabular digits.
    static func figure(_ size: CGFloat) -> Font { .system(size: size, weight: .light).monospacedDigit() }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption)
            .kerning(0.6)
            .foregroundStyle(.secondary)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
}

/// Custom header in place of the heavy bold large title.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let subtitle { Eyebrow(text: subtitle) }
                Text(title).font(.system(size: 32, weight: .regular)).kerning(-0.5)
            }
            Spacer()
            trailing
        }
        .padding(.top, 8)
    }
}

struct Chip: View {
    let text: String
    var selected = false
    var body: some View {
        Text(text)
            .font(.subheadline)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
            .background(selected ? Color.primary : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Theme.hairline))
    }
}

/// Stand-in for the user's own photos until real ones exist.
struct PhotoTile: View {
    var shade: Double = 0.5
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(white: 0.55 + shade * 0.3))
            .overlay(Image(systemName: "photo").font(.body).foregroundStyle(.white.opacity(0.7)))
    }
}

struct ScoreText: View {
    let score: Double
    var size: CGFloat = 22
    var body: some View {
        Text(score, format: .number.precision(.fractionLength(1))).font(Theme.figure(size))
    }
}
