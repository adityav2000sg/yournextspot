import SwiftUI

// MARK: - One bar for each day, month or time of day
//
// The chart is always the same height. The most fills it and the rest are to that scale, so three visits and sixty take
// the same room. The number is over its bar; none at all is a thin line.

struct CountBar: View {
    let n: Int, top: Int
    var tint = Ember.yes
    let height: CGFloat
    var corner: CGFloat = 10
    var body: some View {
        RoundedRectangle(cornerRadius: n == 0 ? 2 : min(corner, 6 + height * CGFloat(n) / CGFloat(max(1, top)) / 4), style: .continuous)
            .fill(n == 0 ? AnyShapeStyle(Ember.ink.opacity(0.16)) : AnyShapeStyle(tint))
            .frame(height: n == 0 ? 4 : max(8, height * CGFloat(n) / CGFloat(max(1, top))))
    }
    /// A bar that isn't the busiest.
    /// Ink, not a weaker red: half a red is pink on cream.
    static var quiet: Color { Ember.ink.opacity(0.28) }
}

struct CountBars: View {
    let counts: [Int]
    let names: [String]
    /// For VoiceOver: "Visits by day", and each name in full.
    let label: String
    var full: [String]? = nil
    var on: (Int) -> Bool = { _ in false }
    var height: CGFloat = 150
    /// What each bar opens. Without it the whole chart is one picture.
    var open: ((Int) -> Route)? = nil
    @State private var grown = false

    var body: some View {
        let top = max(1, counts.max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(counts.indices, id: \.self) { i in
                if let open, counts[i] > 0 {
                    NavigationLink(value: open(i)) { bar(i, top) }.buttonStyle(.pressable)
                        .accessibilityLabel("\((full ?? names)[i]), \(counts[i])").accessibilityHint("Shows those visits")
                } else { bar(i, top) }
            }
        }
        .frame(minHeight: height + 60, alignment: .bottom)   // the same while the bars grow
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear { withAnimation(Weight.settle) { grown = true } }
        .modifier(OnePicture(label: open == nil ? label : nil, value: counts.indices.map { "\((full ?? names)[$0]), \(counts[$0])" }.joined(separator: "; ")))
    }

    private func bar(_ i: Int, _ top: Int) -> some View {
        VStack(spacing: 8) {
            Text(verbatim: "\(counts[i])").typo(.group).monospacedDigit().foregroundStyle(counts[i] == 0 ? Ember.ink2 : Ember.ink).fixedSize()
            CountBar(n: grown ? counts[i] : 0, top: top, tint: on(i) ? Ember.yes : CountBar.quiet, height: height)
            Text(names[i]).scaledFont(13, on(i) ? .semibold : .regular, cap: 1.25).foregroundStyle(on(i) ? Ember.ink : Ember.ink2).lineLimit(1).fixedSize()
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    /// One element for VoiceOver when nothing in the chart opens.
    private struct OnePicture: ViewModifier {
        let label: String?, value: String
        func body(content: Content) -> some View {
            if let label { content.accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(value) }
            else { content.accessibilityElement(children: .contain) }
        }
    }
}
