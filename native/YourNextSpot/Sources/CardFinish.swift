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
        "newcomer": (0xF6E9DA, 0x1E1A16, 0x8A6E5E),      // Spark
        "night": (0x050304, 0xFFF5EA, 0xD6AAA5),         // Neon Noir
        "brunch": (0xF7C98E, 0x3A220E, 0x8C5C2E),        // Mimosa
        "ritual": (0x120A06, 0xFAECDC, 0xD6AA82),        // Crema
        "cafe": (0x1A0B02, 0xFFF4E6, 0xFFC478),          // Honey
        "cocktail": (0x150206, 0xFFF0E8, 0xF0A096),      // Negroni
        "aesthete": (0xEFE8E0, 0x1E1A18, 0x78706A),      // Opal
        "connoisseur": (0x060605, 0xECCE8C, 0xA89062),   // Black Gold
        "street": (0x4A0507, 0xFFF4EC, 0xFFBEAA),        // Chili
        "gem": (0x021009, 0xF0F6EC, 0x96DCAA),           // Emerald
        "explorer": (0x070A03, 0xF6F4E2, 0xC6E678),      // Volt
        "globetrotter": (0x1C0504, 0xFFF2E8, 0xFFBEA0),  // Sunset
        "loyalist": (0x22040C, 0xFFF2EA, 0xE8BEA0),      // Wine and Rose Gold
        "critic": (0x121213, 0xF4F2EE, 0xB2AEA8),        // Titanium
        "enthusiast": (0xC8280C, 0xFFF8EC, 0xFFD6B4),    // Flare
    ]

    /// The fifteen types, in the order the server lists them.
    static let typeKeys = ["newcomer", "night", "brunch", "ritual", "cafe", "cocktail", "aesthete", "connoisseur", "street", "gem",
                           "explorer", "globetrotter", "loyalist", "critic", "enthusiast"]
    /// Each type's name, its card's finish, and what earns it, in plain words. The rules are the server's
    /// (server/src/lib/archetype.ts): the strongest fit wins, and every type but the Newcomer needs 4+ visits.
    struct TypeInfo { let title: String; let finish: String; let earns: String }
    static let types: [String: TypeInfo] = [
        "newcomer": .init(title: String(localized: "The Newcomer"), finish: String(localized: "Spark"), earns: String(localized: "Your first few spots. Everyone starts here.")),
        "night": .init(title: String(localized: "The Night Owl"), finish: String(localized: "Neon Noir"), earns: String(localized: "4 in 10 of your visits are late nights or evening drinks.")),
        "brunch": .init(title: String(localized: "The Brunch Romantic"), finish: String(localized: "Mimosa"), earns: String(localized: "4 in 10 visits are breakfast or brunch, mostly food.")),
        "ritual": .init(title: String(localized: "The Morning Ritualist"), finish: String(localized: "Crema"), earns: String(localized: "4 in 10 visits are mornings, mostly for coffee.")),
        "cafe": .init(title: String(localized: "The Café Hopper"), finish: String(localized: "Honey"), earns: String(localized: "Half your visits are cafés, at three or more of them.")),
        "cocktail": .init(title: String(localized: "The Cocktail Scout"), finish: String(localized: "Negroni"), earns: String(localized: "4 in 10 of your visits are bars.")),
        "aesthete": .init(title: String(localized: "The Aesthete"), finish: String(localized: "Opal"), earns: String(localized: "The rooms you log are the beautiful ones.")),
        "connoisseur": .init(title: String(localized: "The Connoisseur"), finish: String(localized: "Black Gold"), earns: String(localized: "Your spots sit at the top of the price range.")),
        "street": .init(title: String(localized: "The Street Food Purist"), finish: String(localized: "Chili"), earns: String(localized: "3 in 10 visits are hawker stalls and street food.")),
        "gem": .init(title: String(localized: "The Gem Hunter"), finish: String(localized: "Emerald"), earns: String(localized: "3 in 10 of your spots are hidden gems.")),
        "explorer": .init(title: String(localized: "The Explorer"), finish: String(localized: "Volt"), earns: String(localized: "8+ spots, hardly ever the same one twice, across 8 areas.")),
        "globetrotter": .init(title: String(localized: "The Globetrotter"), finish: String(localized: "Sunset"), earns: String(localized: "Spots logged in 4 or more cities.")),
        "loyalist": .init(title: String(localized: "The Loyalist"), finish: String(localized: "Wine and Rose Gold"), earns: String(localized: "You go back to your favourites, again and again.")),
        "critic": .init(title: String(localized: "The Tough Critic"), finish: String(localized: "Titanium"), earns: String(localized: "8+ ratings, and your average is a hard one to please.")),
        "enthusiast": .init(title: String(localized: "The Enthusiast"), finish: String(localized: "Flare"), earns: String(localized: "8+ ratings, and half of them are Obsessed.")),
    ]

    /// A type's card colour as hex, from our copy of the palette.
    static func paletteHex(_ key: String) -> String? { palette[key].map { String(format: "#%06X", $0.0) } }
    /// One colour that says the type: the card itself when it's bright, its label colour when the card is near-black.
    static func dot(_ key: String) -> Color {
        guard let p = palette[key] else { return c(0x8A6E5E) }
        let r = Double((p.0 >> 16) & 0xFF), g = Double((p.0 >> 8) & 0xFF), b = Double(p.0 & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255 < 0.35 ? c(p.2) : c(p.0)
    }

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
