import SwiftUI
import CoreText

/// The heading face, in one place. Chili's titles are Bricolage Grotesque, drawn six times over, once for each title size.
/// To change the face: put the new files in Resources/Fonts, change `family` here and the file names in project.yml.
/// No screen names a font.
enum BrandFace {
    static let family = "BricolageChili"
    static let drawn: [CGFloat] = [20, 24, 30, 40, 56, 76]
    /// Each cut's own tracking, by the size it's drawn for.
    static func tracking(_ drawnFor: CGFloat) -> CGFloat {
        switch drawnFor { case 76: -1.4; case 56: -0.9; case 40: -0.5; case 30: -0.2; default: 0 }
    }

    /// The cut drawn nearest this size.
    static func name(for size: CGFloat) -> String {
        let near = drawn.min { abs($0 - size) < abs($1 - size) } ?? 24
        return "\(family)\(Int(near))-SemiBold"
    }
    /// For art drawn at a fixed size: never scales.
    static func fixed(_ size: CGFloat) -> Font { .custom(name(for: size), fixedSize: size) }

    /// Registers the cuts this target carries. An extension carries only the ones it draws with.
    static func register() {
        for d in drawn {
            if let u = Bundle.main.url(forResource: name(for: d), withExtension: "ttf") { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
        }
    }
}
