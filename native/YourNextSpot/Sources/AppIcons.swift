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
        if lockedCount > 0, !pro.notSold {
            HStack(spacing: 8) {
                Text("\(lockedCount) more with").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                ProPill()
            }
            .accessibilityElement(children: .combine)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(Self.choices.filter { !pro.notSold || !locked($0) }) { c in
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

/// The icon you chose, as Chili opens. iOS's own launch screen is fixed when the app is built, so it shows only the C that
/// every icon shares (LaunchC); this puts the rest of the icon round it.
struct OpeningIcon: View {
    @State private var name = UIApplication.shared.alternateIconName
    /// The phone's own setting, like the launch screen, not Chili's.
    private var night: Bool { UIScreen.main.traitCollection.userInterfaceStyle == .dark }
    /// Two of them have a cream stem; the rest a green one.
    static func creamStem(_ name: String?) -> Bool { name == "AppIcon-Volt" || name == "AppIcon-Emerald" }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Image("Look-\(name ?? "AppIcon")").resizable().frame(width: 88, height: 88).clipShape(shape)
            // Night is nearly the colour of the dark ground: a fine edge keeps it an icon.
            .overlay { if night { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) } }
            .accessibilityHidden(!Self.held).accessibilityIdentifier("opening.icon")
    }
    /// UI tests: `-holdOpening` keeps it on screen to be looked at.
    static var held: Bool {
        #if DEBUG
        Launch.has("-holdOpening")
        #else
        false
        #endif
    }
}

/// The icon for a moment over Home, which is loading underneath and takes taps from the start.
struct OpeningLook: View {
    var done: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var gone = false
    var body: some View {
        LaunchLook().opacity(gone ? 0 : 1).allowsHitTesting(false)
            // Started in the background (a notification's buttons, a refresh): it waits until there's somebody to see it.
            .task(id: phase == .background) {
                guard phase != .background, !OpeningIcon.held else { return }
                // Only time it's really on screen counts: while Home is being put together nothing is drawn, and a plain
                // wait ran out before the icon had been seen. Two seconds at most, however slow the phone.
                var seen = Duration.zero, last = ContinuousClock.now
                let start = last
                while seen < .milliseconds(350), last - start < .seconds(2) {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard !Task.isCancelled else { return }
                    let now = ContinuousClock.now
                    seen += min(now - last, .milliseconds(34)); last = now
                }
                withAnimation(.easeOut(duration: 0.2)) { gone = true } completion: { done() }
            }
    }
}

/// App icon sets aren't loadable as images, so each has a small copy of its own picture (tools/logo/make.py makes them):
/// what you see here is exactly what lands on the Home Screen.
private struct IconPreview: View {
    let name: String
    var corner: CGFloat = 15
    var body: some View {
        Image("Look-\(name)").resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(color: Ember.shadow.opacity(0.2), radius: 6, y: 3)
    }
}
#endif
