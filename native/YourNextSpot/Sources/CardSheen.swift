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

    private var colors: [Color] {
        let gold = Color(red: 1.0, green: 0.84, blue: 0.55)
        let orange = Color(red: 0.98, green: 0.52, blue: 0.18)
        let chili = Color(red: 0.95, green: 0.25, blue: 0.22)
        let cream = Color(red: 1.0, green: 0.95, blue: 0.86)
        switch heat {
        case ..<0.12: return [.clear, gold.opacity(0.08), cream.opacity(0.14), gold.opacity(0.08), .clear]
        case ..<0.34: return [.clear, gold.opacity(0.18), cream.opacity(0.30), gold.opacity(0.18), .clear]
        case ..<0.67: return [.clear, orange.opacity(0.22), gold.opacity(0.38), orange.opacity(0.22), .clear]
        default: return [.clear, chili.opacity(0.30), orange.opacity(0.40), cream.opacity(0.50), orange.opacity(0.40), chili.opacity(0.30), .clear]
        }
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
                        .blendMode(.plusLighter)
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
