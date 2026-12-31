import SwiftUI

// MARK: - Motion: small things that make the app feel alive. All of it stands still with Reduce Motion.

extension View {
    /// For what's inside a ScrollView whose picture runs to the top of the screen: pulled down past the top, the page stays
    /// where it is. The picture used to grow to fill the room, with its map and pin; without that, a gap opened above it.
    func staysPut() -> some View {
        visualEffect { c, proxy in c.offset(y: -max(0, proxy.frame(in: .scrollView).minY)) }
    }
}

/// Pulling a page down from its top does one thing: it closes the page, where the page came out of a tile. The list's own
/// give took the same pull half the time, so it's off while the page is at its top, and back once you've scrolled.
struct OnePull: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ v: Finder, context: Context) {}
    final class Finder: UIView {
        private var watch: NSKeyValueObservation?
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { return nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, watch == nil else { return }
            var up = superview
            while let v = up, !(v is UIScrollView) { up = v.superview }
            guard let list = up as? UIScrollView else { return }
            watch = list.observe(\.contentOffset, options: [.initial, .new]) { s, _ in
                MainActor.assumeIsolated {
                    let gives = s.contentOffset.y > -s.adjustedContentInset.top + 40
                    if s.bounces != gives { s.bounces = gives }
                }
            }
        }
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
