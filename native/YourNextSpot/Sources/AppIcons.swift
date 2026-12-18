#if !APPCLIP
import SwiftUI

/// Home Screen icons in the card finishes: the same chili C, on Chili (the default), Night, Ember, Honey, Volt,
/// Emerald or Titanium. Picking one is instant; iOS shows its own little "changed the icon" alert.
struct AppIconPicker: View {
    struct Choice: Identifiable { let id: String?; let name: String; let preview: String; var key: String { id ?? "default" } }
    static let choices: [Choice] = [
        Choice(id: nil, name: String(localized: "Chili"), preview: "AppIcon"),
        Choice(id: "AppIcon-Night", name: String(localized: "Night"), preview: "AppIcon-Night"),
        Choice(id: "AppIcon-Ember", name: String(localized: "Ember"), preview: "AppIcon-Ember"),
        Choice(id: "AppIcon-Honey", name: String(localized: "Honey"), preview: "AppIcon-Honey"),
        Choice(id: "AppIcon-Volt", name: String(localized: "Volt"), preview: "AppIcon-Volt"),
        Choice(id: "AppIcon-Emerald", name: String(localized: "Emerald"), preview: "AppIcon-Emerald"),
        Choice(id: "AppIcon-Titanium", name: String(localized: "Titanium"), preview: "AppIcon-Titanium"),
    ]
    @State private var current: String? = UIApplication.shared.alternateIconName

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 14)], spacing: 16) {
            ForEach(Self.choices) { c in
                Button { pick(c) } label: {
                    VStack(spacing: 6) {
                        IconPreview(name: c.preview)
                            .frame(width: 64, height: 64)
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(current == c.id ? Ember.ember : .clear, lineWidth: 2.5).padding(-4)
                            }
                        Text(c.name).font(.system(.caption, weight: current == c.id ? .semibold : .regular))
                            .foregroundStyle(current == c.id ? Ember.ink : Ember.ink2)
                    }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(current == c.id ? .isSelected : [])
            }
        }
        .padding(.vertical, 8)
        .sensoryFeedback(.selection, trigger: current)
    }

    private func pick(_ c: Choice) {
        guard UIApplication.shared.supportsAlternateIcons, current != c.id else { return }
        UIApplication.shared.setAlternateIconName(c.id) { error in
            if error == nil { Task { @MainActor in current = c.id } }
        }
    }
}

/// App icon sets aren't loadable as images, so previews are drawn from the same finish the icon uses.
private struct IconPreview: View {
    let name: String
    private var stops: [UInt32] {
        switch name {
        case "AppIcon-Night": [0x4A0F08, 0x1A0807, 0x0B0807]
        case "AppIcon-Ember": [0xFF8A5C, 0xE5303F, 0x7A0E1A]
        case "AppIcon-Honey": [0xE09A2A, 0xA86210, 0x4A2A06]
        case "AppIcon-Volt": [0x8FC81F, 0x3F6E0A, 0x142603]
        case "AppIcon-Emerald": [0x3FA86E, 0x1E6B45, 0x0A2A1A]
        case "AppIcon-Titanium": [0x8A8078, 0x4A423C, 0x1C1816]
        default: [0x870E1D, 0x870E1D, 0x870E1D]
        }
    }
    var body: some View {
        GeometryReader { g in
            ZStack {
                RadialGradient(colors: stops.map(Ember.c), center: UnitPoint(x: 0.3, y: 0.1), startRadius: 0, endRadius: g.size.width * 1.05)
                Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(Ember.cream).padding(g.size.width * 0.24)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(color: Ember.shadow.opacity(0.2), radius: 6, y: 3)
    }
}
#endif
