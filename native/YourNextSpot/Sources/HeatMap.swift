import SwiftUI
import MapKit

// MARK: - Map heat mode
// Where you eat most glows hottest, like a thermal camera, in chili colours only. Each place's heat comes from how
// often you've been and how recently. Pins drop in when the map opens; a spot you haven't seen on the map yet
// arrives with a short heat pulse.

enum Heat {
    /// What the heat measures.
    enum Metric: String, CaseIterable, Identifiable {
        case visits, loved, spend
        var id: String { rawValue }
        var title: String { switch self { case .visits: "Visits"; case .loved: "Loved"; case .spend: "Spend" } }
    }

    struct Sample { let coord: CLLocationCoordinate2D; let weight: Double; let place: Place }

    /// The last 12 months of visits, each worth less the longer ago it was (half-life about four months).
    @MainActor static func samples(_ visits: [Visit], metric: Metric) -> [Sample] {
        let since = Date.now.addingTimeInterval(-365 * 86_400)
        let home = metric == .spend ? MoneyData.make(Store.shared).home : ""
        return visits.compactMap { v in
            guard v.visitDate >= since else { return nil }
            if metric == .loved, v.rating.rawValue < Rating.goBack.rawValue { return nil }
            let days = max(0, Date.now.timeIntervalSince(v.visitDate) / 86_400)
            let recency = pow(0.5, days / 120)
            var w = 0.35 + 0.65 * recency
            if metric == .spend {
                guard let raw = v.answer("cost"), let m = Money.parse(raw), m.value > 0 else { return nil }
                let code = MoneyData.code(m.symbol, v.place.country)
                guard let conv = FXRates.shared.convert(m.value, from: code, to: home) else { return nil }
                w *= conv
            }
            return Sample(coord: v.place.coordinate, weight: w, place: v.place)
        }
    }

    /// The heat, one glow per neighbourhood. Each glow is a map annotation pinned to its own coordinate, so it moves
    /// with the map exactly, at any zoom and while scrolling. (The old version drew one picture over the whole screen
    /// in plain latitude and longitude; the map is Mercator, so far from the equator the glows landed hundreds of
    /// kilometres off their pins, and they trailed behind while you scrolled.)
    struct Grid {
        /// The busiest area's real count (visits, or the summed weight for spend).
        let top: Double
        /// Every area with heat, hottest first. The first three get labels.
        let areas: [Hot]
        var hot: [Hot] { Array(areas.prefix(3)) }
        struct Hot: Identifiable {
            let id: String
            let coord: CLLocationCoordinate2D
            /// 0...1 against the hottest area.
            let strength: Double
            let places: [(Place, Int)]
        }
    }

    static func grid(_ samples: [Sample]) -> Grid {
        let groups = Dictionary(grouping: samples) { $0.place.cityKey + "|" + ($0.place.areaName ?? $0.place.area) }
        let weights = groups.mapValues { $0.reduce(0) { $0 + $1.weight } }
        let maxW = weights.values.max() ?? 0
        guard maxW > 0 else { return Grid(top: 0, areas: []) }
        let areas: [Grid.Hot] = groups.map { key, ss in
            let w = weights[key] ?? 0
            let lat = ss.reduce(0) { $0 + $1.coord.latitude * $1.weight } / w
            let lng = ss.reduce(0) { $0 + $1.coord.longitude * $1.weight } / w
            var count: [String: (Place, Int)] = [:]
            for x in ss { count[x.place.id, default: (x.place, 0)].1 += 1 }
            return Grid.Hot(id: key, coord: .init(latitude: lat, longitude: lng), strength: w / maxW,
                            places: count.values.sorted { $0.1 > $1.1 })
        }.sorted { $0.strength > $1.strength }
        let top = Double(areas.first.map { $0.places.map(\.1).reduce(0, +) } ?? 0)
        return Grid(top: top, areas: areas)
    }

    /// Pins already shown on the map once; anything new gets the pulse.
    static var seenPins: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "map.seenPins") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "map.seenPins") }
    }
}

/// One area's heat: a soft thermal glow, bigger and whiter the more you've been. Lives inside the Map as an
/// annotation, so it sits exactly on its spots.
struct HeatGlow: View {
    let strength: Double
    var body: some View {
        let s = max(0.15, strength)
        Circle()
            .fill(RadialGradient(stops: [
                .init(color: HeatLayer.cream.opacity(s > 0.6 ? 0.95 : 0), location: 0),
                .init(color: HeatLayer.orange.opacity(0.4 + 0.5 * s), location: 0.22),
                .init(color: HeatLayer.chili.opacity(0.35 + 0.4 * s), location: 0.5),
                .init(color: HeatLayer.burgundy.opacity(0.3), location: 0.75),
                .init(color: .clear, location: 1),
            ], center: .center, startRadius: 0, endRadius: 50 + 60 * s))
            .frame(width: 100 + 120 * s, height: 100 + 120 * s)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The label over one of the three hottest areas. Tap for its spots.
struct HeatLabel: View {
    let hot: Heat.Grid.Hot
    let metric: Heat.Metric
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text(HeatOverlay.label(hot, metric)).font(.system(.caption, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.6), in: Capsule())
        }
        .buttonStyle(.plain)
        .offset(y: -34)
    }
}

enum HeatOverlay {
    static func area(_ h: Heat.Grid.Hot) -> String {
        Precinct.name(at: h.coord, street: nil)
            ?? Dictionary(grouping: h.places.map { $0.0.areaName ?? $0.0.area }.filter { !$0.isEmpty }, by: { $0 }).max { $0.value.count < $1.value.count }?.key
            ?? h.places.first?.0.city ?? "Here"
    }

    static func label(_ h: Heat.Grid.Hot, _ m: Heat.Metric) -> String {
        let n = h.places.map(\.1).reduce(0, +)
        return "\(area(h)) · \(n) \(n == 1 ? "visit" : "visits")"
    }
}

/// What the colours mean, with real numbers.
struct HeatLegend: View {
    let grid: Heat.Grid
    let metric: Heat.Metric
    /// The hottest spot's real count (the visits in the busiest area on screen), not the smoothed density.
    private var high: String {
        if metric == .spend { return "Most spent" }
        let n = Int(grid.top.rounded())
        return n > 1 ? "\(n) visits" : "More"
    }
    private var low: String { metric == .spend || Int(grid.top.rounded()) <= 1 ? "Less" : "1 visit" }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LinearGradient(colors: [HeatLayer.burgundy, HeatLayer.chili, HeatLayer.orange, HeatLayer.cream], startPoint: .leading, endPoint: .trailing)
                .frame(width: 150, height: 8).clipShape(Capsule())
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.system(.caption2, weight: .semibold)).frame(width: 150)
            Text("Last 12 months · recent counts more").font(.caption2).opacity(0.75)
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The spots in one hot area, most visited first.
struct HeatAreaSheet: View {
    let hot: Heat.Grid.Hot
    var body: some View {
        NavigationStack {
            List(hot.places, id: \.0.id) { p, n in
                ZoomLink(value: Route.place(p)) {
                    HStack(spacing: 12) {
                        PlaceThumb(place: p, size: CGSize(width: 96, height: 96), corner: 10).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink)
                            Text(p.subtitle).font(Typo.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(n)").font(Typo.headline).foregroundStyle(Theme.primaryText)
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle(HeatOverlay.area(hot))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

extension HeatLayer {
    static let cream = Color(red: 1.00, green: 0.95, blue: 0.84)
    static let orange = Color(red: 0.98, green: 0.52, blue: 0.18)
    static let chili = Color(red: 0.86, green: 0.16, blue: 0.20)
    static let burgundy = Color(red: 0.38, green: 0.04, blue: 0.10)
}

/// Namespace for the heat colours.
enum HeatLayer {}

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
    @Binding var metric: Heat.Metric
    var body: some View {
        HStack(spacing: 6) {
            toggle
            if on {
                Menu {
                    Picker("Show", selection: $metric) { ForEach(Heat.Metric.allCases) { Text($0.title).tag($0) } }
                } label: {
                    HStack(spacing: 4) {
                        Text(metric.title).font(.system(.subheadline, weight: .semibold))
                        Image(systemName: "chevron.down").scaledFont(10, .bold, cap: 1.35)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Theme.card, in: Capsule())
                    .padding(.vertical, 6).contentShape(Rectangle())
                }
                .accessibilityLabel("Heat shows \(metric.title)")
                .transition(.opacity)
            }
        }
    }
    private var toggle: some View {
        Button { withAnimation(.easeOut(duration: 0.3)) { on.toggle() } } label: {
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
