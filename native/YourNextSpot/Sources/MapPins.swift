import SwiftUI

// MARK: - Pins on the full map

/// A pin that drops in once, when the map opens, and stays still.
struct DropPin<Content: View>: View {
    let delay: Double
    @ViewBuilder var content: Content
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        content
            .scaleEffect(shown || still ? 1 : 0.2, anchor: .bottom)
            .offset(y: shown || still ? 0 : -18)
            .opacity(shown || still ? 1 : 0)
            .onAppear {
                guard !shown else { return }
                withAnimation(Weight.settle.delay(delay)) { shown = true }
            }
    }
}
