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

    /// The one Chili card's colours (server: lib/cardColours2.ts): the card, its words, its quieter words, and the C.
    static let palette: [String: (UInt32, UInt32, UInt32, UInt32)] = [
        "newcomer": (0xF5E8DA, 0x211813, 0x7A6254, 0xFF6A4A),     // Spark
        "night": (0x060304, 0xFFF2EE, 0xCFA0A0, 0xFF4A62),        // Neon Noir
        "brunch": (0xF6CE94, 0x38200E, 0x80542A, 0xFF9A2A),       // Mimosa
        "ritual": (0x100905, 0xFBEFE2, 0xCDAC8C, 0xE0A25E),       // Crema
        "cafe": (0x140A03, 0xFFF5E8, 0xD9B78C, 0xFFAE2E),         // Honey
        "cocktail": (0x16030A, 0xFFF1EE, 0xDFA3A8, 0xFF6A5A),     // Negroni
        "aesthete": (0xEEE6DE, 0x211B18, 0x736862, 0xFFB07A),     // Opal
        "connoisseur": (0x080706, 0xF6EAD0, 0xB8A478, 0xE0BC68),  // Black Gold
        "street": (0x25030A, 0xFFF3EC, 0xE5A89C, 0xFF5A2E),       // Chili
        "gem": (0x02120B, 0xF0F8F0, 0x93C6A6, 0x4FD98A),          // Emerald
        "explorer": (0x090D04, 0xF7F6EA, 0xB9C79A, 0xA6E82E),     // Volt
        "globetrotter": (0x1A0504, 0xFFF3EA, 0xE2AC98, 0xFF7A4A), // Sunset
        "loyalist": (0x1C040B, 0xFFF2EA, 0xD8AC9C, 0xEBB496),     // Wine and Rose Gold
        "critic": (0x111113, 0xF5F4F2, 0xA9A8A6, 0xC6C6CC),       // Titanium
        "enthusiast": (0xA8240C, 0xFFF8EE, 0xFFD9BC, 0xFFD86A),   // Flare
    ]
    static let solidSub: [String: UInt32] = ["newcomer": 0x4A3A30, "brunch": 0x4E2F12, "aesthete": 0x47403C]
    /// First Edition: rose gold, words in deep chili. Only the people the server gives it to.
    static let firstEdition = CardFinish(top: c(0xE9BBA9), base: c(0xD4A192), glow: c(0xC21A28), ink: c(0x34090C), sub: c(0x3F0E12))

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
    /// One colour that says the type: its C's.
    static func dot(_ key: String) -> Color { c(palette[key]?.3 ?? 0x8A6E5E) }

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

    /// Our palette (the same as the Wallet card's), else the server's colours for a type we don't know, else burgundy.
    static func of(_ key: String?, card: Archetype.Card? = nil) -> CardFinish {
        if let key, let p = palette[key] { return make(c(p.0), c(p.1), c(p.2)) }
        if let card, let bg = hex(card.background) {
            // No ink from the server: cream on a dark card, near-black on a light one.
            let fg = hex(card.foreground) ?? (light(card.background) ? c(0x1E1A16) : cream)
            return make(bg, fg, hex(card.label) ?? fg.opacity(0.7))
        }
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
