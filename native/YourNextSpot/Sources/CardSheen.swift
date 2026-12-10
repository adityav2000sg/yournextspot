import SwiftUI

// MARK: - Card sheen: a faint warm light drifting slowly across the Chili card, like a metal card catching the light.
// Flat: the card never leans or tilts. Still with Reduce Motion.

struct CardSheen: ViewModifier {
    var corner: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var phase = -0.6

    /// Amber into cream, barely there.
    private var colors: [Color] {
        let amber = Color(red: 1.00, green: 0.74, blue: 0.36)
        let cream = Color(red: 1.00, green: 0.95, blue: 0.86)
        return [.clear, amber.opacity(0.05), cream.opacity(0.10), amber.opacity(0.05), .clear]
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.9, height: g.size.height * 2.4)
                        .rotationEffect(.degrees(24))
                        .position(x: g.size.width * (0.5 + (still ? 0.15 : phase)), y: g.size.height * 0.5)
                        .blendMode(.softLight)
                }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { phase = 0.6 }
            }
    }
}

extension View {
    func cardSheen(corner: CGFloat = 16) -> some View { modifier(CardSheen(corner: corner)) }
}
