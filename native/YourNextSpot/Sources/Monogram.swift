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
        (0xFF8A5C, 0xE5303F, 0x7A0E1A),   // Chili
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
            // A soft sheen across the top, like the card's lacquer.
            Circle().fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)))
                .padding(size * 0.06).blur(radius: size * 0.04)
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
            if ring { Circle().strokeBorder(Ember.fill, lineWidth: max(2, size / 22)).padding(-size * 0.09) }
        }
        .shadow(color: s.1.opacity(size >= 56 ? 0.35 : 0.18), radius: size * 0.16, y: size * 0.06)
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

/// A small place picture with no photo yet: the place's first letter, big, on its kind's lit finish (chili for
/// restaurants, honey for cafés, lime for bars) with the kind's mark. Every row looks different, unlike the cook
/// still that used to repeat down a whole search list. Big heroes keep the animated scene.
struct PlaceTile: View {
    let place: Place
    var corner: CGFloat = 14

    private var stops: (UInt32, UInt32, UInt32) {
        switch place.experience {
        case .coffee: (0xFFD27A, 0xE09A2A, 0x6E3F0A)
        case .bar: (0xD9F57A, 0x6FA80F, 0x1F3A06)
        default: (0xFF8A5C, 0xE5303F, 0x5E0A14)
        }
    }
    /// The first letter or number of the first word that isn't "The". A sign on its own says nothing: "% Arabica" is an
    /// A, not a huge "%". Nil for a name with neither, which shows the kind's mark instead.
    static func letter(_ name: String) -> String? {
        let words = name.split(separator: " ").compactMap { w in w.first { $0.isLetter || $0.isNumber }.map { (String(w), $0) } }
        let w = words.count > 1 && words[0].0.lowercased() == "the" ? words[1] : words.first
        return w.map { String($0.1).uppercased() }
    }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let c = stops
            ZStack(alignment: .bottomTrailing) {
                RadialGradient(stops: [.init(color: Ember.c(c.0), location: 0), .init(color: Ember.c(c.1), location: 0.45), .init(color: Ember.c(c.2), location: 1)],
                               center: UnitPoint(x: 0.2, y: 0.05), startRadius: 0, endRadius: s * 1.25)
                let letter = Self.letter(place.name)
                Group {
                    if let letter {
                        Text(letter)
                            .font(.custom("BricolageDisplay-SemiBold", fixedSize: s * 0.78))
                            .offset(x: s * 0.06, y: s * 0.04)
                    } else {
                        Image("exp-\(place.experience.rawValue)").renderingMode(.template).resizable().scaledToFit().frame(width: s * 0.44, height: s * 0.44)
                    }
                }
                .foregroundStyle(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .blendMode(.overlay)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if s >= 44, letter != nil {
                    Image("exp-\(place.experience.rawValue)").renderingMode(.template).resizable().scaledToFit()
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: s * 0.2, height: s * 0.2)
                        .padding(s * 0.09)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}
