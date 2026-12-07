import SwiftUI
import CoreMotion

// MARK: - Card sheen: a warm light that slides across the Chili card as you tilt the phone, like a metal card
// catching the light. The hotter your palate (how highly you rate, on average), the hotter the sheen: a pale gold glint
// for a mild palate, through orange, to a chili-red flare with a cream core for the most obsessed.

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

enum Palate {
    /// 0 (mild) … 1 (scorching), from the average of your verdicts. Mild until there are a few.
    @MainActor static func heat(_ store: Store) -> Double {
        let v = store.visits
        guard v.count >= 3 else { return 0.35 }
        let avg = Double(v.reduce(0) { $0 + $1.rating.rawValue }) / Double(v.count)   // 1 … 5
        return max(0, min(1, (avg - 2) / 2.6))
    }
}

struct CardSheen: ViewModifier {
    let heat: Double
    var corner: CGFloat = 16
    @ObservedObject private var tilt = Tilt.shared
    @Environment(\.accessibilityReduceMotion) private var still

    /// One clear colour per spice level, matching the Wallet pass: deep red, chili red, orange, amber, white-hot cream.
    private var colors: [Color] {
        let steps: [(Color, Double)] = [
            (Color(red: 0.55, green: 0.06, blue: 0.10), 0.35),   // Mild: deep red
            (Color(red: 0.90, green: 0.18, blue: 0.20), 0.40),   // Medium: chili red
            (Color(red: 0.98, green: 0.50, blue: 0.16), 0.45),   // Hot: orange
            (Color(red: 1.00, green: 0.74, blue: 0.28), 0.50),   // Extra Hot: amber
            (Color(red: 1.00, green: 0.96, blue: 0.86), 0.60),   // Reaper: white-hot cream
        ]
        let i = max(0, min(4, Int((heat * 4).rounded())))
        let (c, o) = steps[i]
        let core = i == 4 ? c : c.mix(with: Color(red: 1, green: 0.93, blue: 0.82), by: 0.25)
        // Subtle: a sheen, not a glare.
        return [.clear, c.opacity(o * 0.18), core.opacity(o * 0.38), c.opacity(o * 0.18), .clear]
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
    func cardSheen(heat: Double, corner: CGFloat = 16) -> some View { modifier(CardSheen(heat: heat, corner: corner)) }
}
