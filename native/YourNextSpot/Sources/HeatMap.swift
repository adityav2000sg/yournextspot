import SwiftUI
import MapKit

// MARK: - Map heat mode
// Where you eat most glows hottest, like a thermal camera, in chili colours only. Each place's heat comes from how
// often you've been and how recently. Pins drop in when the map opens; a spot you haven't seen on the map yet
// arrives with a short heat pulse.

enum Heat {
    /// 0.35 … 1 per place: visits, each worth less the longer ago it was (half-life about four months).
    static func weights(_ visits: [Visit]) -> [(Place, Double)] {
        var byPlace: [String: (Place, Double)] = [:]
        for v in visits {
            let days = max(0, Date.now.timeIntervalSince(v.visitDate) / 86_400)
            let w = exp(-days / 180) + 0.15
            byPlace[v.place.id, default: (v.place, 0)].1 += w
        }
        let top = byPlace.values.map(\.1).max() ?? 1
        return byPlace.values.map { ($0.0, 0.35 + 0.65 * min(1, $0.1 / max(top, 0.0001))) }
    }

    /// Pins already shown on the map once; anything new gets the pulse.
    static var seenPins: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "map.seenPins") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "map.seenPins") }
    }
}

extension HeatLayer {
    static let cream = Color(red: 1.00, green: 0.95, blue: 0.84)
    static let orange = Color(red: 0.98, green: 0.52, blue: 0.18)
    static let chili = Color(red: 0.86, green: 0.16, blue: 0.20)
    static let burgundy = Color(red: 0.38, green: 0.04, blue: 0.10)
    static let ember = Color(red: 0.07, green: 0.02, blue: 0.03)

    /// A thermal ramp for one place: a hot place has a cream core, a cool one only reaches chili red.
    static func ramp(_ w: Double) -> Gradient {
        let core: Color = w > 0.8 ? cream : w > 0.55 ? orange : chili
        let mid: Color = w > 0.55 ? chili : burgundy
        return Gradient(stops: [
            .init(color: core.opacity(0.95), location: 0),
            .init(color: (w > 0.8 ? orange : mid).opacity(0.85), location: 0.22),
            .init(color: mid.opacity(0.7), location: 0.45),
            .init(color: burgundy.opacity(0.5), location: 0.7),
            .init(color: ember.opacity(0.0), location: 1),
        ])
    }
}

/// The glow itself, drawn over the map in screen space, from points the map proxy gives us.
struct HeatLayer: View {
    let points: [(CGPoint, Double)]
    var radius: CGFloat = 70
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        if Self.hasShader { shaded } else { fallback }
    }

    /// The app's compiled Metal library is there (it always should be); otherwise draw the ramp in SwiftUI.
    static let hasShader = Bundle.main.url(forResource: "default", withExtension: "metallib") != nil

    private var fallback: some View {
        Canvas { c, _ in
            // Coolest first, so the hottest cores sit on top; screen blending lets neighbours warm each other.
            c.blendMode = .screen
            for (p, w) in points.sorted(by: { $0.1 < $1.1 }) {
                let r = radius * (0.8 + 0.5 * w)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                c.fill(Path(ellipseIn: rect), with: .radialGradient(Self.ramp(w), center: p, startRadius: 0, endRadius: r))
            }
        }
        .blur(radius: 6)
        .allowsHitTesting(false)
    }

    private var shaded: some View {
        // Heat adds up where places cluster (plus-lighter), then the Metal shader maps it onto the thermal ramp.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { ctx in
            let t = still ? 0 : Float(ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000))
            Canvas { c, _ in
                c.blendMode = .plusLighter
                for (p, w) in points {
                    let r = radius * (0.8 + 0.5 * w)
                    let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                    c.fill(Path(ellipseIn: rect), with: .radialGradient(
                        Gradient(colors: [.white.opacity(0.6 * w), .white.opacity(0.25 * w), .clear]),
                        center: p, startRadius: 0, endRadius: r))
                }
            }
            .colorEffect(ShaderLibrary.thermal(.float(t)))
        }
        .allowsHitTesting(false)
    }
}

/// A pin that drops in, and for one you haven't seen on the map yet, gives off a heat pulse.
struct DropPin<Content: View>: View {
    let delay: Double
    let pulse: Bool
    @ViewBuilder var content: Content
    @State private var shown = false
    @State private var ring = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        content
            .scaleEffect(shown || still ? 1 : 0.2, anchor: .bottom)
            .offset(y: shown || still ? 0 : -18)
            .opacity(shown || still ? 1 : 0)
            .background {
                if pulse && !still {
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.98, green: 0.52, blue: 0.18).opacity(0.8), Color(red: 0.86, green: 0.16, blue: 0.2).opacity(0.4), .clear],
                                             center: .center, startRadius: 0, endRadius: 30))
                        .frame(width: 60, height: 60)
                        .scaleEffect(ring ? 2.6 : 0.3)
                        .opacity(ring ? 0 : 1)
                }
            }
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.45).delay(delay)) { shown = true }
                if pulse { withAnimation(.easeOut(duration: 1.1).delay(delay + 0.2)) { ring = true } }
            }
    }
}

/// The "Heat" capsule on the map.
struct HeatToggle: View {
    @Binding var on: Bool
    var body: some View {
        Button { withAnimation(.easeInOut(duration: 0.4)) { on.toggle() } } label: {
            HStack(spacing: 5) {
                Image(systemName: "flame.fill").font(.system(size: 12, weight: .bold))
                Text("Heat").font(.system(.subheadline, weight: .semibold))
            }
            .foregroundStyle(on ? .white : Theme.ink)
            .padding(.horizontal, 12).frame(height: 32)
            .background(on ? AnyShapeStyle(LinearGradient(colors: [Color(red: 0.86, green: 0.16, blue: 0.2), Color(red: 0.98, green: 0.52, blue: 0.18)], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Theme.card), in: Capsule())
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(weight: .light), trigger: on)
        .accessibilityLabel(on ? "Heat map on" : "Heat map off")
    }
}
