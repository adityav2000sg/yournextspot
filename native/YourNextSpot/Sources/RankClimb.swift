import SwiftUI

/// What a log did, as one thing: the spot on its own card with its number, and the two it now sits between. A spot that
/// moved up climbs past the ones it beat, with a tap at each rung, and they say where they were.
struct RankResult: View {
    let place: Place
    let line: String
    /// Your ranking of this kind in this country, with the place in it.
    let ranked: [Place]
    /// Where it stood before this visit, from 0. Nil when it's new to the ranking.
    let stood: Int?
    let color: Color
    /// Words straight on the screen's colour.
    let ink: Color
    var photo: UIImage? = nil
    var go: Bool

    @Environment(\.accessibilityReduceMotion) private var still
    @State private var order: [String] = []
    @State private var landed = false
    @State private var started = false
    @Environment(\.dynamicTypeSize) private var type
    /// One column for every numeral, the big one included, so all the names start on one edge.
    private var column: CGFloat {
        let f = TypoStep.poster.uiFont(UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type)))
        return (1...3).map { ("\(lo + $0)" as NSString).size(withAttributes: [.font: f, .kern: TypoStep.poster.tracking]).width }.max().map { $0.rounded(.up) } ?? 44
    }

    private var at: Int { ranked.firstIndex { Outlet.same($0, place) } ?? 0 }
    private var others: [Place] { ranked.filter { !Outlet.same($0, place) } }
    /// The rungs shown: it and two neighbours, one above it when there's one.
    private var lo: Int { max(0, min(at - 1, others.count - 2)) }
    private var window: [Place] { Array(others.dropFirst(lo).prefix(2)) }
    private var moved: Bool { stood == nil ? at < ranked.count - 1 : stood! > at }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(order.enumerated()), id: \.element) { i, id in
                if id == place.id { card(lo + i + 1).zIndex(1).padding(.vertical, i == 0 ? 0 : 8) }
                else if let p = window.first(where: { $0.id == id }) { rung(p, lo + i + 1, last: i == order.count - 1) }
            }
        }
        .onAppear { setUp() }
        .onChange(of: go) { _, now in if now { Task { await climb() } } }
        .task { if go { await climb() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(place.name) goes in at number \(at + 1) of \(ranked.count)"))
    }

    private func card(_ n: Int) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Text("\(n)").typo(.poster).foregroundStyle(color).fixedSize().frame(width: column, alignment: .leading)
                .contentTransition(.numericText(value: Double(n)))
            VStack(alignment: .leading, spacing: 4) {
                FullName(place.name, step: .title).foregroundStyle(Theme.inkOnLight)
                Text(line).font(.system(.subheadline)).foregroundStyle(Theme.inkOnLight.opacity(0.68)).fixedSize(horizontal: false, vertical: true)
            }
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(Ember.paper, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
    }

    private func rung(_ p: Place, _ n: Int, last: Bool) -> some View {
        // Where it was: only for the ones this spot went past.
        let i = others.firstIndex { $0.id == p.id } ?? 0
        let was = landed && moved && i >= at && i < (stood ?? others.count) ? i + 1 : nil
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(n)").typo(.section).monospacedDigit().fixedSize().frame(width: column, alignment: .leading).padding(.trailing, 16)
                    .contentTransition(.numericText(value: Double(n)))
                Text(p.name).font(.system(.body, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let was {
                    Text("was \(Self.ordinal(was))").font(.system(.subheadline)).lineLimit(1).fixedSize().transition(.opacity)
                }
            }
            .padding(.vertical, 16)
            if !last { Rectangle().fill(ink.opacity(0.18)).frame(height: 1) }
        }
        .foregroundStyle(ink.opacity(0.92))
        .padding(.horizontal, 20)
    }

    private static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = .current
        return f.string(from: n as NSNumber) ?? "\(n)"
    }

    private func setUp() {
        guard order.isEmpty else { return }
        var w = window.map(\.id)
        // Reduce Motion, or it didn't move: it's simply in its place.
        if still || !moved { w.insert(place.id, at: min(w.count, at - lo)); order = w; landed = true; started = true } else { order = w + [place.id] }
    }

    private func climb() async {
        guard !started else { return }
        started = true
        try? await Task.sleep(for: .milliseconds(300))
        let tick = UIImpactFeedbackGenerator(style: .rigid)
        tick.prepare()
        while let i = order.firstIndex(of: place.id), i > at - lo {
            try? await Task.sleep(for: .milliseconds(170))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { order.swapAt(i, i - 1) }
            tick.impactOccurred(intensity: 0.7)
        }
        try? await Task.sleep(for: .milliseconds(180))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { landed = true }
        Haptics.ranked()
    }
}
