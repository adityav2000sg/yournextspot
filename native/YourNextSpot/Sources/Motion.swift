import SwiftUI

// MARK: - Motion: small things that make the app feel alive. All of it stands still with Reduce Motion.

extension View {
    /// For what's inside a ScrollView whose picture runs to the top of the screen: pulled down past the top, the page stays
    /// where it is, however it was opened. The picture used to grow, and out of a tile the same pull closed the page some of the
    /// time, with a black band over the picture on the way. Back and the swipe from the edge close it.
    func staysPut() -> some View { modifier(StaysPut()) }
}
private struct StaysPut: ViewModifier {
    @Environment(\.grewFromTile) private var grew
    func body(content: Content) -> some View {
        content.visualEffect { c, proxy in c.offset(y: -max(0, proxy.frame(in: .scrollView).minY)) }
            .background { if grew { PullStaysHere().accessibilityHidden(true) } }
    }
}

/// A tile value like "#3", "4×" or "12" counts up to its number; anything else ("New") just shows.
struct CountText: View {
    let text: String
    var font: Font
    @State private var shown: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    private var parts: (String, Int, String)? {
        guard let r = text.range(of: #"\d+"#, options: .regularExpression), let n = Int(text[r]),
              text[..<r.lowerBound].count <= 1 else { return nil }
        return (String(text[..<r.lowerBound]), n, String(text[r.upperBound...]))
    }

    var body: some View {
        if let (pre, n, post) = parts {
            Text("\(pre)\(shown ?? (still ? n : 0))\(post)").font(font)
                .contentTransition(.numericText(value: Double(shown ?? 0)))
                .onAppear { withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.15)) { shown = n } }
                .onChange(of: n) { _, v in withAnimation(Weight.settle) { shown = v } }
        } else {
            Text(text).font(font)
        }
    }
}

/// Pull-to-refresh with the chili mark: it grows and turns as you pull, spins while refreshing.
struct ChiliRefresh: View {
    let pull: CGFloat          // 0 … 1
    let refreshing: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(paused: !refreshing || still)) { ctx in
            let spin = refreshing && !still ? ctx.date.timeIntervalSinceReferenceDate * 360 : Double(pull) * 220
            Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
                .frame(height: 26)
                .foregroundStyle(Theme.primaryText)
                .rotationEffect(.degrees(spin.truncatingRemainder(dividingBy: 360)))
                .scaleEffect(0.5 + 0.5 * max(pull, refreshing ? 1 : 0))
                .opacity(Double(max(pull, refreshing ? 1 : 0)))
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}
