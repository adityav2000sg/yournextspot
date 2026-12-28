import SwiftUI

/// The Drop: on the Logged screen, the spot you just rated enters at the foot of your ranking and climbs past the
/// places it beat, one rung at a time, each with a tick, until it lands in its spot. The ranking is the point of
/// Chili, so its biggest moment is watching a new place earn its place. Only for a straight-in rank worth showing
/// (a good verdict, at least three others of the kind); a Meh never climbs.
struct RankClimb: View {
    let place: Place
    /// Your ranking of this kind in this country, with the new place in it.
    let ranked: [Place]
    /// The country it's ranked in, once there's more than one.
    var country: String? = nil
    /// Start when this turns true.
    var go: Bool
    var tint: Color = .white

    @Environment(\.accessibilityReduceMotion) private var still
    @State private var order: [String] = []
    @State private var landed = false
    @State private var started = false

    /// Where it lands (0-based), and the window of rungs shown around it: two above, two below where it starts.
    private var target: Int { ranked.firstIndex { Outlet.same($0, place) } ?? 0 }
    private var others: [Place] { ranked.filter { !Outlet.same($0, place) } }
    private var lo: Int { max(0, target - 2) }
    private var hi: Int { min(others.count, max(target + 2, lo + 4)) }
    private var byID: [String: Place] {
        var d: [String: Place] = [:]
        for p in ranked { d[p.id] = p }
        d[place.id] = place
        return d
    }

    static func worthShowing(rating: Rating, place: Place, ranked: [Place]) -> Bool {
        guard !VibeWords.low(rating), ranked.count >= 4, let i = ranked.firstIndex(where: { Outlet.same($0, place) }) else { return false }
        // Landing last isn't a climb.
        return i < ranked.count - 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(place.experience.rankingTitle.inCountry(country)).font(.system(.subheadline, weight: .semibold)).opacity(0.8)
                Spacer()
                Text(landed ? String(localized: "#\(target + 1) of \(ranked.count)") : " ")
                    .font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            VStack(spacing: 6) {
                ForEach(Array(order.enumerated()), id: \.element) { i, id in
                    if let p = byID[id] { rung(p, number: lo + i + 1, isNew: id == place.id) }
                }
            }
        }
        .padding(14)
        .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .onAppear { setUp() }
        .onChange(of: go) { _, now in if now { Task { await climb() } } }
        .task { if go { await climb() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(place.name) goes in at number \(target + 1) of \(ranked.count)"))
    }

    private func rung(_ p: Place, number: Int, isNew: Bool) -> some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.custom("BricolageDisplay-SemiBold", fixedSize: 22)).monospacedDigit()
                .frame(width: 30, alignment: .leading)
                .opacity(isNew ? 1 : 0.55)
                .contentTransition(.numericText(value: Double(number)))
            PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 10)
                .frame(width: 38, height: 38)
            Text(p.name).font(.system(.body, weight: isNew ? .bold : .medium)).lineLimit(4).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if isNew {
                Text(landed ? String(localized: "New") : String(localized: "Climbing"))
                    .font(.system(.caption, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.white, in: Capsule())
                    .foregroundStyle(Color(uiColor: UIColor(hex: 0x1E1A16)))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background {
            if isNew {
                RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(.white.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .white.opacity(landed ? 0.35 : 0.15), radius: landed ? 16 : 8)
            }
        }
        .scaleEffect(isNew && !landed ? 1.03 : 1)
        .zIndex(isNew ? 1 : 0)
        .opacity(isNew || started ? 1 : 0.0001)
    }

    private func setUp() {
        guard order.isEmpty else { return }
        let window = Array(others[lo..<hi]).map(\.id)
        // Reduce Motion: it's simply in its place.
        if still { var w = window; w.insert(place.id, at: min(w.count, target - lo)); order = w; landed = true; started = true; return }
        order = window + [place.id]
    }

    private func climb() async {
        guard !started, !still else { return }
        started = true
        try? await Task.sleep(for: .milliseconds(350))
        let steps = max(0, (hi - lo) - (target - lo))
        let tick = UIImpactFeedbackGenerator(style: .rigid)
        tick.prepare()
        for s in 0..<steps {
            // Quick at the bottom, slowing as it nears the top: it has to fight for the higher rungs.
            let wait = 150 + s * 45
            try? await Task.sleep(for: .milliseconds(wait))
            guard let i = order.firstIndex(of: place.id), i > 0 else { break }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { order.swapAt(i, i - 1) }
            tick.impactOccurred(intensity: min(1, 0.45 + 0.12 * Double(s)))
        }
        try? await Task.sleep(for: .milliseconds(220))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { landed = true }
        Haptics.ranked()
    }
}

extension Experience {
    /// The heading over the climb.
    var rankingTitle: String {
        switch self {
        case .coffee: String(localized: "Your cafés")
        case .bar: String(localized: "Your bars")
        default: String(localized: "Your restaurants")
        }
    }
}
