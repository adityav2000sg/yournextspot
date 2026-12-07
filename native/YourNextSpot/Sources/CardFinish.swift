import SwiftUI

// MARK: - Card finishes: one premium colour per eating type
// Like choosing a metal card's finish: rich, deep colours with a soft light in one corner, never loud.
// The same finish colours the Passport card and the Chili card. No purple.

struct CardFinish: Equatable {
    let top: Color       // the gradient's lighter corner
    let base: Color      // the card's colour
    let glow: Color      // the soft light in the bottom corner
    let ink: Color       // main text
    let sub: Color       // labels

    private static func c(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }
    private static let cream = c(0xFFF5EA), blush = c(0xF6D5D1)

    private static func dark(_ top: UInt32, _ base: UInt32, _ glow: UInt32, sub: UInt32 = 0xF2DCCB) -> CardFinish {
        CardFinish(top: c(top), base: c(base), glow: c(glow), ink: cream, sub: c(sub))
    }

    /// The finish for a type key from the server; the house burgundy until we know your type.
    static func of(_ key: String?) -> CardFinish {
        switch key {
        case "night": dark(0x1C2A48, 0x0E1628, 0x3B5B8C, sub: 0xC9D4EA)          // midnight navy
        case "brunch": dark(0x9A5238, 0x6E3424, 0xE0926A)                          // terracotta
        case "ritual": dark(0x5A4030, 0x2E2119, 0xA77B55)                          // espresso
        case "cafe": dark(0x8C5A2E, 0x5C3A1C, 0xD49A5C)                            // caramel
        case "cocktail": dark(0x6A1028, 0x3E0A18, 0xC0394E)                        // deep wine
        case "aesthete": CardFinish(top: c(0xF4ECDF), base: c(0xE4D7C3), glow: c(0xFFFFFF),
                                    ink: c(0x2A211B), sub: c(0x7A6A5C))            // champagne
        case "connoisseur": dark(0x2A2520, 0x12100E, 0xB8925A, sub: 0xD9C29A)      // black and gold
        case "street": dark(0xB3241E, 0x7E1512, 0xF0703A)                          // chili red
        case "gem": dark(0x175943, 0x0B3527, 0x3FA37A, sub: 0xCDE6DA)              // emerald
        case "explorer": dark(0x2C5038, 0x16301F, 0x6E9A62, sub: 0xD3E2CC)         // forest
        case "globetrotter": dark(0x14525C, 0x0A3138, 0x3E95A0, sub: 0xC9E3E6)     // ocean teal
        case "loyalist": dark(0x7A1E1A, 0x4A100E, 0xC4503A)                        // oxblood
        case "critic": dark(0x3B4350, 0x1F242C, 0x7D8797, sub: 0xD3D8E0)          // slate
        case "enthusiast": dark(0xB0521C, 0x7A340E, 0xF2964C)                      // burnt orange
        case "newcomer": dark(0x3A3A3D, 0x1F1F21, 0x8A8A90, sub: 0xDADADF)         // graphite
        default: CardFinish(top: c(0x6E0B17), base: c(0x8E0F1E), glow: c(0xE32B3B), ink: cream, sub: blush)  // house burgundy
        }
    }

    /// The card's background: the colour, a gentle diagonal, and a soft light in the corner.
    func background(endRadius: CGFloat = 220) -> some View {
        ZStack {
            LinearGradient(colors: [top, base], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [glow.opacity(0.45), .clear], center: .init(x: 0.9, y: 0.95), startRadius: 2, endRadius: endRadius)
        }
    }
}
