import SwiftUI

// MARK: - Pins on the full map
// Pins drop in when the map opens; a spot you haven't seen on the map yet arrives with a short pulse.

enum MapPins {
    /// Pins already shown on the map once; anything new gets the pulse.
    static var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "map.seenPins") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "map.seenPins") }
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
