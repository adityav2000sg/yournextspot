import SwiftUI
import CoreMotion

// MARK: - Card sheen: a warm light that slides across the Chili card as you tilt the phone, like a metal card catching
// the light. It moves only with the phone, stops when the card is off-screen, and is static with Reduce Motion.

@MainActor
final class Tilt: ObservableObject {
    static let shared = Tilt()
    @Published private(set) var x: Double = 0     // -1 … 1, left/right
    @Published private(set) var y: Double = 0     // -1 … 1, towards/away
    private let motion = CMMotionManager()
    private var users = 0

    func start() {
        users += 1
        guard users == 1, motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            self.x = max(-1, min(1, g.x * 1.6))
            self.y = max(-1, min(1, (g.y + 0.6) * 1.6))
        }
    }
    func stop() {
        users = max(0, users - 1)
        if users == 0 { motion.stopDeviceMotionUpdates() }
    }
}

struct CardSheen: ViewModifier {
    var corner: CGFloat = 16
    @ObservedObject private var tilt = Tilt.shared
    @Environment(\.accessibilityReduceMotion) private var still

    /// One warm sheen for everyone: amber into cream. Subtle: a sheen, not a glare.
    private var colors: [Color] {
        let amber = Color(red: 1.00, green: 0.74, blue: 0.36)
        let cream = Color(red: 1.00, green: 0.95, blue: 0.86)
        return [.clear, amber.opacity(0.10), cream.opacity(0.22), amber.opacity(0.10), .clear]
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    let tx = still ? 0.15 : tilt.x, ty = still ? 0 : tilt.y
                    LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.9, height: g.size.height * 2.4)
                        .rotationEffect(.degrees(24 + ty * 10))
                        .position(x: g.size.width * (0.5 + tx * 0.75), y: g.size.height * (0.5 - ty * 0.2))
                        .blendMode(.softLight)
                }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // A slight 3D lean with the phone, like holding a real card.
            .rotation3DEffect(.degrees(still ? 0 : tilt.x * 4), axis: (x: 0, y: 1, z: 0))
            .rotation3DEffect(.degrees(still ? 0 : -tilt.y * 3), axis: (x: 1, y: 0, z: 0))
            .onAppear { if !still { Tilt.shared.start() } }
            .onDisappear { if !still { Tilt.shared.stop() } }
    }
}

extension View {
    func cardSheen(corner: CGFloat = 16) -> some View { modifier(CardSheen(corner: corner)) }
}
