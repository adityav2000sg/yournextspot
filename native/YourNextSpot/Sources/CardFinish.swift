import SwiftUI

// MARK: - Card finishes: one premium colour per eating type
// Like choosing a metal card's finish: rich, deep colours with a soft light in one corner, never loud.
// The same colours as the Wallet pass (the server sends them), on the Passport card and the Chili card.

struct CardFinish: Equatable {
    let top: Color       // the gradient's lighter corner
    let base: Color      // the card's colour
    let glow: Color      // the soft light in the bottom corner
    let ink: Color       // main text
    let sub: Color       // labels

    private static func c(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }
    private static let cream = c(0xFFF5EA), blush = c(0xF6D5D1)

    /// The server's palette (also on the Wallet pass), kept here for when we're offline. background, foreground, label.
    static let palette: [String: (UInt32, UInt32, UInt32)] = [
        "newcomer": (0xECE4D6, 0x2A1614, 0x80685C),      // Linen
        "night": (0x161214, 0xFFF5EA, 0xAA968C),         // Midnight
        "brunch": (0xE2CDA0, 0x302012, 0x7A5C38),        // Champagne
        "ritual": (0x342118, 0xFAECDC, 0xC4A082),        // Espresso
        "cafe": (0x925C32, 0xFFF4E6, 0xF4D4B2),          // Caramel
        "cocktail": (0x58121E, 0xFFF0E8, 0xDEA0A0),      // Oxblood
        "aesthete": (0xF4F1EC, 0x1E1A18, 0x7E7670),      // Porcelain
        "connoisseur": (0x141413, 0xECCE8C, 0xA89062),   // Black and Gold
        "street": (0xBA241E, 0xFFF4EC, 0xFFC8BA),        // Chili
        "gem": (0x164836, 0xF0F6EC, 0xA0C8AC),           // Emerald
        "explorer": (0x54562C, 0xF6F4E2, 0xCECCA0),      // Olive
        "globetrotter": (0xAC5232, 0xFFF2E8, 0xFCCCB4),  // Terracotta
        "loyalist": (0x681424, 0xFFF2EA, 0xE2A8AA),      // Burgundy
        "critic": (0x3A3836, 0xF4F2EE, 0xB2AEA8),        // Graphite
        "enthusiast": (0xE2A030, 0x2C1A0A, 0x704812),    // Marigold
    ]

    private static func make(_ bg: Color, _ fg: Color, _ label: Color) -> CardFinish {
        CardFinish(top: bg.mix(with: .white, by: 0.10), base: bg, glow: label, ink: fg, sub: label)
    }

    private static func light(_ s: String?) -> Bool {
        guard var t = s?.trimmingCharacters(in: .whitespaces) else { return false }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return false }
        let r = Double((v >> 16) & 0xFF), g = Double((v >> 8) & 0xFF), b = Double(v & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6
    }

    private static func hex(_ s: String?) -> Color? {
        guard var t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return c(v)
    }

    /// The server's card colours when it sends them, else our copy of its palette, else the house burgundy.
    static func of(_ key: String?, card: Archetype.Card? = nil) -> CardFinish {
        if let card, let bg = hex(card.background) {
            // No ink from the server: cream on a dark card, near-black on a light one.
            let fg = hex(card.foreground) ?? (light(card.background) ? c(0x1E1A16) : cream)
            return make(bg, fg, hex(card.label) ?? fg.opacity(0.7))
        }
        if let key, let p = palette[key] { return make(c(p.0), c(p.1), c(p.2)) }
        return CardFinish(top: c(0x6E0B17), base: c(0x8E0F1E), glow: c(0xE32B3B), ink: cream, sub: blush)
    }

    /// The card's background: the colour, a gentle diagonal, and a soft light in the corner.
    func background(endRadius: CGFloat = 220) -> some View {
        ZStack {
            LinearGradient(colors: [top, base], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [glow.opacity(0.45), .clear], center: .init(x: 0.9, y: 0.95), startRadius: 2, endRadius: endRadius)
        }
    }
}
