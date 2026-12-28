import SwiftUI

/// A person with no photo: their initial, set in Bricolage, on a lit duotone disc from the card finishes.
/// Replaces the flat letter-in-a-circle (Boss, 18 Dec: plain "J" avatars read cheap next to the cards).
/// The same person always gets the same finish (from their id's hue), in every mode.
struct Monogram: View {
    let initial: String
    let hue: Double
    var size: CGFloat = 40
    /// A thin ember ring, for the person a screen is about (Partner in crime, the taste match pair).
    var ring = false

    /// Light, mid and deep stops for each finish. Reds, honey, lime, emerald, wine, terracotta, champagne, graphite:
    /// all from the card finishes and kind colours, never blue or purple.
    private static let finishes: [(UInt32, UInt32, UInt32)] = [
        (0xE8606A, 0xB3202F, 0x5E0A16),   // Chili
        (0xFFD27A, 0xE09A2A, 0x8A5410),   // Honey
        (0xD9F57A, 0x7FB81A, 0x355A08),   // Volt
        (0x7FD9A0, 0x2F8F5B, 0x10432A),   // Emerald
        (0xE8798A, 0x8E1B32, 0x3A0712),   // Wine
        (0xFFB08A, 0xC8553A, 0x5E2114),   // Sunset
        (0xFFF0D2, 0xD8B47E, 0x7A5A2E),   // Champagne
        (0xC9BFB7, 0x6E625A, 0x2A2420),   // Titanium
    ]

    private var stops: (Color, Color, Color) {
        let f = Self.finishes[min(Self.finishes.count - 1, max(0, Int(hue * Double(Self.finishes.count))))]
        return (Ember.c(f.0), Ember.c(f.1), Ember.c(f.2))
    }
    /// Champagne and Volt are pale enough to want ink on them.
    private var darkText: Bool {
        let i = min(Self.finishes.count - 1, max(0, Int(hue * Double(Self.finishes.count))))
        return i == 6
    }

    var body: some View {
        let s = stops
        ZStack {
            Circle().fill(RadialGradient(stops: [.init(color: s.0, location: 0), .init(color: s.1, location: 0.5), .init(color: s.2, location: 1)],
                                         center: UnitPoint(x: 0.28, y: 0.15), startRadius: 0, endRadius: size * 1.05))
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.0), .black.opacity(0.18)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: max(0.75, size / 48))
            Text(initial.isEmpty ? "+" : initial)
                .font(.custom("BricolageDisplay-SemiBold", fixedSize: size * 0.46))
                .foregroundStyle(darkText ? Color(uiColor: UIColor(hex: 0x2A1A10)) : Color(uiColor: UIColor(hex: 0xFFF6EC)))
                .shadow(color: .black.opacity(darkText ? 0 : 0.25), radius: size * 0.02, y: size * 0.015)
                .offset(y: -size * 0.01)
        }
        .frame(width: size, height: size)
        .overlay {
            if ring { Circle().strokeBorder(Ember.yes, lineWidth: max(2, size / 22)).padding(-size * 0.09) }
        }
        .shadow(color: Ember.shadow.opacity(size >= 56 ? 0.2 : 0.12), radius: size * 0.1, y: size * 0.05)
        .accessibilityHidden(true)
    }
}

extension Monogram {
    /// The same hue the rest of the app gives this id or name (Friend.hue's formula).
    static func hue(for id: String) -> Double {
        Double(id.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % 1000) / 1000
    }
}

#if DEBUG
#Preview("Monograms") {
    let names = ["Javed", "Anousha", "Priya", "Mei", "Arjun", "Sam", "Lena", "Omar"]
    return VStack(spacing: 24) {
        HStack(spacing: 14) { ForEach(names, id: \.self) { Monogram(initial: String($0.prefix(1)), hue: Monogram.hue(for: $0), size: 40) } }
        HStack(spacing: 20) { ForEach(names.prefix(4), id: \.self) { Monogram(initial: String($0.prefix(1)), hue: Monogram.hue(for: $0), size: 72, ring: true) } }
    }
    .padding().background(Theme.ground)
}
#endif

/// Any place picture with no photo: the kind's mark, small and fine, in quiet ink on a breath of ink. No letters and no
/// blocks of colour, so a list of spots stays calm. Every such picture in the app is this one.
struct PlaceTile: View {
    let experience: Experience
    var corner: CGFloat = 14
    var icon = true

    init(place: Place, corner: CGFloat = 14) { self.init(experience: place.experience, corner: corner) }
    init(experience: Experience, corner: CGFloat = 14, icon: Bool = true) { self.experience = experience; self.corner = corner; self.icon = icon }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let side = min(40, max(13, s * 0.32))
            ZStack {
                Theme.ground
                Ember.wash
                if icon { ExperienceIcon(experience: experience, color: Ember.ink2).frame(width: side, height: side) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .clipShape(Corner.shape(corner))
        .accessibilityHidden(true)
    }
}

/// A place's whole name, never cut short: it wraps, steps its type down until its longest word fits on a line, and whatever
/// holds it grows.
struct FullName: View {
    let name: String
    let size: CGFloat
    var weight: Font.Weight = .semibold
    var display = false
    init(_ name: String, size: CGFloat, weight: Font.Weight = .semibold, display: Bool = false) {
        self.name = name; self.size = size; self.weight = weight; self.display = display
    }
    private var longest: String {
        let words = name.components(separatedBy: .whitespaces)
        return words.max { $0.count < $1.count } ?? name
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(1); line(0.88); line(0.78); line(0.68); line(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
    private func line(_ k: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            styled(longest, k).fixedSize().hidden().frame(height: 0)
            styled(name, k).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private func styled(_ t: String, _ k: CGFloat) -> some View {
        if display { Text(t).font(Typo.display(size * k)).tracking(-size * k * 0.03) } else { Text(t).scaledFont(size * k, weight, cap: 1.8) }
    }
}
