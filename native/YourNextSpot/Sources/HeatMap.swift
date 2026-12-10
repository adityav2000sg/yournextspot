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

    /// One density grid over a region: each sample adds a soft kernel (about 350 m, or 6% of the view when zoomed out).
    struct Grid {
        static let n = 96
        let region: MKCoordinateRegion
        let image: CGImage?
        /// The value at the top of the scale (the 95th percentile of what's on screen).
        let top: Double
        let hot: [Hot]
        struct Hot: Identifiable { let id = UUID(); let coord: CLLocationCoordinate2D; let value: Double; let places: [(Place, Int)] }
    }

    static func grid(_ samples: [Sample], region: MKCoordinateRegion) -> Grid {
        let n = Grid.n
        let latSpan = region.span.latitudeDelta, lngSpan = region.span.longitudeDelta
        let minLat = region.center.latitude - latSpan / 2, maxLat = region.center.latitude + latSpan / 2
        let minLng = region.center.longitude - lngSpan / 2
        let mPerLat = 111_000.0, mPerLng = 111_000.0 * cos(region.center.latitude * .pi / 180)
        let spanM = max(latSpan * mPerLat, lngSpan * mPerLng)
        let sigma = max(250, max(350, spanM * 0.06)) / 2
        var cells = [Double](repeating: 0, count: n * n)
        let cellLat = latSpan / Double(n), cellLng = lngSpan / Double(n)
        let reachLat = Int(ceil(3 * sigma / mPerLat / cellLat)), reachLng = Int(ceil(3 * sigma / max(1, mPerLng) / cellLng))
        for s in samples {
            let cy = Int((maxLat - s.coord.latitude) / cellLat), cx = Int((s.coord.longitude - minLng) / cellLng)
            guard cy > -reachLat, cy < n + reachLat, cx > -reachLng, cx < n + reachLng else { continue }
            for y in max(0, cy - reachLat)...min(n - 1, cy + reachLat) {
                for x in max(0, cx - reachLng)...min(n - 1, cx + reachLng) {
                    let dLat = (maxLat - (Double(y) + 0.5) * cellLat - s.coord.latitude) * mPerLat
                    let dLng = (minLng + (Double(x) + 0.5) * cellLng - s.coord.longitude) * mPerLng
                    cells[y * n + x] += s.weight * exp(-(dLat * dLat + dLng * dLng) / (2 * sigma * sigma))
                }
            }
        }
        let lit = cells.filter { $0 > 0.01 }.sorted()
        guard !lit.isEmpty else { return Grid(region: region, image: nil, top: 0, hot: []) }
        let top = max(lit[min(lit.count - 1, Int(Double(lit.count) * 0.95))], 0.0001)

        // Pixels: transparent below 8%, then burgundy, chili, orange, cream.
        let stops: [(Double, (Double, Double, Double))] = [(0.08, (0.38, 0.04, 0.10)), (0.35, (0.86, 0.16, 0.20)), (0.7, (0.98, 0.52, 0.18)), (1.0, (1.0, 0.95, 0.84))]
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let v = min(1, cells[i] / top)
            guard v >= 0.08 else { continue }
            var c = stops[0].1
            for k in 1..<stops.count where v <= stops[k].0 || k == stops.count - 1 {
                let (a, ca) = stops[k - 1], (b, cb) = stops[k]
                let t = max(0, min(1, (v - a) / (b - a)))
                c = (ca.0 + (cb.0 - ca.0) * t, ca.1 + (cb.1 - ca.1) * t, ca.2 + (cb.2 - ca.2) * t)
                break
            }
            let alpha = min(0.85, 0.3 + 0.6 * v)
            px[i * 4] = UInt8(c.0 * alpha * 255); px[i * 4 + 1] = UInt8(c.1 * alpha * 255); px[i * 4 + 2] = UInt8(c.2 * alpha * 255)
            px[i * 4 + 3] = UInt8(alpha * 255)
        }
        let image = px.withUnsafeMutableBytes { buf -> CGImage? in
            CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }

        // The three hottest areas, each at least two kernels apart.
        var hot: [Grid.Hot] = []
        for i in cells.indices.sorted(by: { cells[$0] > cells[$1] }) {
            guard cells[i] >= top * 0.5, hot.count < 3 else { break }
            let c = CLLocationCoordinate2D(latitude: maxLat - (Double(i / n) + 0.5) * cellLat, longitude: minLng + (Double(i % n) + 0.5) * cellLng)
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            guard hot.allSatisfy({ CLLocation(latitude: $0.coord.latitude, longitude: $0.coord.longitude).distance(from: here) > sigma * 4 }) else { continue }
            var count: [String: (Place, Int)] = [:]
            for s in samples where CLLocation(latitude: s.coord.latitude, longitude: s.coord.longitude).distance(from: here) <= sigma * 2.5 {
                count[s.place.id, default: (s.place, 0)].1 += 1
            }
            guard !count.isEmpty else { continue }
            hot.append(.init(coord: c, value: cells[i], places: count.values.sorted { $0.1 > $1.1 }))
        }
        _ = minLat
        return Grid(region: region, image: image, top: top, hot: hot)
    }

    /// Pins already shown on the map once; anything new gets the pulse.
    static var seenPins: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "map.seenPins") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "map.seenPins") }
    }
}

/// Where you go most, as one density picture laid over the map (drawn from a grid, never one blob per pin).
struct HeatOverlay: View {
    let grid: Heat.Grid
    let proxy: MapProxy
    var metric: Heat.Metric
    var tapHot: (Heat.Grid.Hot) -> Void

    var body: some View {
        let r = grid.region
        let nw = CLLocationCoordinate2D(latitude: r.center.latitude + r.span.latitudeDelta / 2, longitude: r.center.longitude - r.span.longitudeDelta / 2)
        let se = CLLocationCoordinate2D(latitude: r.center.latitude - r.span.latitudeDelta / 2, longitude: r.center.longitude + r.span.longitudeDelta / 2)
        ZStack(alignment: .topLeading) {
            if let img = grid.image, let a = proxy.convert(nw, to: .local), let b = proxy.convert(se, to: .local), b.x > a.x, b.y > a.y {
                Image(decorative: img, scale: 1).resizable().interpolation(.high)
                    .frame(width: b.x - a.x, height: b.y - a.y)
                    .blur(radius: 4)
                    .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    .allowsHitTesting(false)
            }
            ForEach(grid.hot) { h in
                if let p = proxy.convert(h.coord, to: .local) {
                    Button { tapHot(h) } label: {
                        Text(Self.label(h, metric)).font(.system(.caption, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.black.opacity(0.6), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .position(x: p.x, y: p.y - 26)
                }
            }
        }
    }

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
        let n = max(1, grid.hot.first.map { $0.places.map(\.1).reduce(0, +) } ?? Int(grid.top.rounded()))
        return "\(n) \(n == 1 ? "visit" : "visits")"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LinearGradient(colors: [HeatLayer.burgundy, HeatLayer.chili, HeatLayer.orange, HeatLayer.cream], startPoint: .leading, endPoint: .trailing)
                .frame(width: 150, height: 8).clipShape(Capsule())
            HStack {
                Text(metric == .spend ? "Less" : "1 visit")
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
