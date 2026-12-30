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
    static let changed = Notification.Name("chili.icon.changed")
    @State private var current: String? = UIApplication.shared.alternateIconName
    @ObservedObject private var pro = Pro.shared
    /// A locked one, up close.
    @State private var looking: Choice?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
        if lockedCount > 0 {
            HStack(spacing: 8) {
                Text("\(lockedCount) more with").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                ProPill()
            }
            .accessibilityElement(children: .combine)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(Self.choices) { c in
                Button { pick(c) } label: {
                    VStack(spacing: 8) {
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
                .accessibilityLabel(locked(c) ? "\(c.name), Chili Pro" : c.name)
                .accessibilityAddTraits(current == c.id ? .isSelected : [])
            }
        }
        }
        .padding(.vertical, 12)
        .sensoryFeedback(.selection, trigger: current)
        .sheet(item: $looking) { c in IconLook(choice: c) { pick(c) } }
    }

    /// The default is free. One you already had on before Pro stays yours for as long as you keep it.
    private func locked(_ c: Choice) -> Bool { c.id != nil && !pro.active && c.id != current }

    private var lockedCount: Int { Self.choices.count { locked($0) } }

    private func pick(_ c: Choice) {
        if locked(c) { looking = c; return }
        guard UIApplication.shared.supportsAlternateIcons, current != c.id else { return }
        UIApplication.shared.setAlternateIconName(c.id) { error in
            if error == nil { Task { @MainActor in current = c.id; NotificationCenter.default.post(name: Self.changed, object: nil) } }
        }
    }
}

/// A locked icon, big, before anyone's asked to pay for it.
private struct IconLook: View {
    let choice: AppIconPicker.Choice
    var onBought: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var offering = false
    @State private var bought = false
    var body: some View {
        VStack(spacing: 20) {
            HStack { IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }; Spacer() }
            IconPreview(name: choice.preview, corner: 32).frame(width: 136, height: 136).accessibilityHidden(true)
            HStack(spacing: 10) {
                Text(choice.name).typo(.section).foregroundStyle(Ember.ink)
                ProPill()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            EmberButton(title: String(localized: "Use it with Pro")) { offering = true }
        }
        .padding(Theme.margin)
        .background(Theme.ground)
        .presentationDetents([.medium, .large])
        .fullScreenCover(isPresented: $offering, onDismiss: { if bought { dismiss() } }) {
            ChiliProView(onBought: { bought = true; onBought() }, from: .settings)
        }
    }
}

/// The icon you're using now, big, on the welcome screen.
struct CurrentIcon: View {
    @State private var name = UIApplication.shared.alternateIconName
    var body: some View {
        IconPreview(name: name ?? "AppIcon", corner: 32).frame(width: 136, height: 136)
            .shadow(color: Ember.glow.opacity(0.45), radius: 34, y: 10)
            .accessibilityHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: AppIconPicker.changed)) { _ in
                withAnimation(Weight.fade) { name = UIApplication.shared.alternateIconName }
            }
    }
}

/// App icon sets aren't loadable as images, so previews are drawn from the same finish the icon uses.
private struct IconPreview: View {
    let name: String
    var corner: CGFloat = 15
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
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: Ember.shadow.opacity(0.2), radius: 6, y: 3)
    }
}
#endif
