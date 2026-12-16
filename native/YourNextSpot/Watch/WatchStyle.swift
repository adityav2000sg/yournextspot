import SwiftUI
import WatchKit

// MARK: - Ember on the wrist
//
// The phone's Ember Night palette on true black, the verdict colours from the phone (Rating.color), and
// Bricolage (bundled with the watch app) for names and the big number. Text scales with the watch's text size.

enum WatchEmber {
    static func c(_ hex: UInt32, _ a: Double = 1) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: a)
    }
    static let ink = c(0xF7EEE6)
    static let ink2 = c(0xF7EEE6, 0.62)
    static let ink3 = c(0xF7EEE6, 0.40)
    static let kicker = c(0xFF9A6E)
    static let ember = c(0xF0433A)
    static let emberHi = c(0xFF8A5C)
    static let emberLo = c(0xA3172B)
    static let wash = c(0xF7EEE6, 0.08)
    static let open = c(0x8FC45A)
    static var fill: LinearGradient { LinearGradient(colors: [emberHi, ember, emberLo], startPoint: .topLeading, endPoint: .bottomTrailing) }
    static var hot: LinearGradient {
        LinearGradient(stops: [.init(color: c(0xFFE6CF), location: 0), .init(color: c(0xFFB37A), location: 0.38),
                               .init(color: c(0xFF6A3D), location: 0.70), .init(color: c(0xE5303F), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// Bricolage, grown with the watch's text size.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .headline) -> Font {
        .custom("BricolageDisplay-SemiBold", size: size, relativeTo: style)
    }

    static func tap() { WKInterfaceDevice.current().play(.click) }
}

/// The five verdicts, as the phone's Rating has them (same raw values, words, symbols and colours).
enum Verdict: Int, CaseIterable, Identifiable {
    case never = 1, meh, solid, goBack, obsessed
    var id: Int { rawValue }
    /// Best first, as the phone's verdict buttons go.
    static let best: [Verdict] = [.obsessed, .goBack, .solid, .meh, .never]
    var short: String {
        switch self { case .never: String(localized: "Never"); case .meh: String(localized: "Meh"); case .solid: String(localized: "Solid"); case .goBack: String(localized: "Go back"); case .obsessed: String(localized: "Obsessed") }
    }
    var word: String {
        switch self { case .never: String(localized: "Never again"); case .meh: String(localized: "Meh"); case .solid: String(localized: "Solid"); case .goBack: String(localized: "Would go back"); case .obsessed: String(localized: "Obsessed") }
    }
    var symbol: String {
        switch self {
        case .never: "xmark"; case .meh: "minus"; case .solid: "hand.thumbsup.fill"; case .goBack: "arrow.uturn.backward"; case .obsessed: "heart.fill"
        }
    }
    var color: Color {
        switch self {
        case .never: WatchEmber.c(0x6B645C)
        case .meh: WatchEmber.c(0x557D27)
        case .solid: WatchEmber.c(0x9A7412)
        case .goBack: WatchEmber.c(0xC8332A)
        case .obsessed: WatchEmber.c(0x8E0F1E)
        }
    }
}

/// A row that dims a touch while pressed, with a click on the wrist.
struct PressRow: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
