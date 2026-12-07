import SwiftUI

// MARK: - Motion: small things that make the app feel alive. All of it stands still with Reduce Motion.

/// A slow Ken Burns drift on a photo: a gentle zoom and pan, back and forth, over about twenty seconds.
struct KenBurns: ViewModifier {
    var on = true
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var drift = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(on && !still && drift ? 1.08 : 1.0, anchor: UnitPoint(x: 0.6, y: 0.4))
            .onAppear {
                guard on, !still else { return }
                withAnimation(.easeInOut(duration: 20).repeatForever(autoreverses: true)) { drift = true }
            }
    }
}

/// The place page's hero: it moves slower than the page as you scroll, and stretches when you pull down.
struct Parallax: ViewModifier {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        if still { content } else {
            content.visualEffect { c, proxy in
                let y = proxy.frame(in: .scrollView).minY
                return c
                    .scaleEffect(y > 0 ? 1 + y / height : 1, anchor: .bottom)
                    .offset(y: y > 0 ? 0 : -y * 0.35)
            }
        }
    }
}

extension View {
    func kenBurns(_ on: Bool = true) -> some View { modifier(KenBurns(on: on)) }
    func parallax(height: CGFloat) -> some View { modifier(Parallax(height: height)) }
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
                .onChange(of: n) { _, v in withAnimation(.snappy) { shown = v } }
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
