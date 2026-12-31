import SwiftUI

// MARK: - Motion: small things that make the app feel alive. All of it stands still with Reduce Motion.

/// The picture at the top of a page fills the room when you pull the page down. Only ever put this on the picture: with the
/// name inside it, the words grew too.
private struct Stretch: ViewModifier {
    let height: CGFloat?
    let from: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        if let height, !still {
            content.visualEffect { c, proxy in c.scaleEffect(1 + max(0, proxy.frame(in: .scrollView).minY) / height, anchor: from) }
        } else { content }
    }
}

extension View {
    /// `from` is the point that stays where it is.
    func stretches(height: CGFloat?, from: UnitPoint = .bottom) -> some View { modifier(Stretch(height: height, from: from)) }
}

extension EnvironmentValues {
    /// How tall the picture at the top of this page is, when it stretches as the page is pulled down. Nil: it stays as it is.
    @Entry var stretchingHero: CGFloat? = nil
}

/// Clips the sides and the foot, and leaves the top open for a picture that stretches up.
struct OpenTop: Shape {
    func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX, y: r.minY - 2000, width: r.width, height: r.height + 2000)) }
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
