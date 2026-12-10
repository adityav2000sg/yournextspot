import SwiftUI
import Charts

/// Your verdicts, opened from Passport's critic card: the spread, scrubbable like Health's steps, the spots behind
/// each bar, and how your taste differs by kind and over time.
struct VerdictsView: View {
    @EnvironmentObject var store: Store
    @State var kind: Experience?
    /// The bar under your finger while you scrub, or the one you tapped to lock.
    @State private var scrubbed: Rating?
    @State private var locked: Rating?
    @State private var shown = false

    init(kind: Experience? = nil) { _kind = State(initialValue: kind) }

    private var visits: [Visit] { store.visits.filter { kind == nil || $0.place.experience == kind } }
    private var focus: Rating? { scrubbed ?? locked }
    private var kinds: [Experience] { Experience.allCases.filter { e in store.visits.contains { $0.place.experience == e } } }
    private var lead: Color { kind?.color ?? Theme.primary }

    var body: some View {
        let vs = visits
        let counts = Rating.allCases.map { r in vs.filter { $0.rating == r }.count }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if kinds.count > 1 { pills }
                chartCard(vs, counts)
                spots(vs)
                if kind == nil, kinds.count > 1 { byKind }
                trend(vs)
                firstVisits(vs)
            }
            .padding(.horizontal, 16).padding(.bottom, 32)
            .opacity(shown ? 1 : 0)
        }
        .background(Theme.ground)
        .navigationTitle("Your verdicts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
    }

    // MARK: Kind pills

    private var pills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { kind = nil; locked = nil } } label: { TagChip(text: "Overall", color: Theme.primary, selected: kind == nil) }
                ForEach(kinds) { e in
                    Button { withAnimation(.snappy) { kind = e; locked = nil } } label: { TagChip(text: e.name, color: e.color, selected: kind == e) }
                }
            }
        }
        .buttonStyle(.pressable)
    }

    // MARK: The chart

    private func chartCard(_ vs: [Visit], _ counts: [Int]) -> some View {
        let total = max(1, vs.count)
        return VStack(alignment: .leading, spacing: 10) {
            // The callout: what's under your finger, or the overall line when nothing is.
            Group {
                if let r = focus {
                    let c = counts[r.rawValue - 1]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.word).font(Typo.secondary.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(c)").font(Typo.display(40)).contentTransition(.numericText()).foregroundStyle(r.color)
                            Text(c == 1 ? "visit" : "visits").font(Typo.headline)
                            Text(Double(c) / Double(total), format: .percent.precision(.fractionLength(0))).font(Typo.headline).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All verdicts").font(Typo.secondary.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(vs.count)").font(Typo.display(40)).contentTransition(.numericText()).foregroundStyle(lead)
                            Text(vs.count == 1 ? "visit" : "visits").font(Typo.headline)
                        }
                    }
                }
            }
            .animation(.snappy(duration: 0.2), value: focus)

            Chart {
                ForEach(Rating.allCases) { r in
                    BarMark(x: .value("Verdict", r.short), y: .value("Visits", counts[r.rawValue - 1]))
                        .foregroundStyle(focus == nil || focus == r ? r.color : r.color.opacity(0.25))
                        .cornerRadius(8)
                }
            }
            .chartXScale(domain: Rating.allCases.map(\.short))
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine(); AxisValueLabel() } }
            .frame(height: 220)
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(
                            // Press and hold, then slide: the bar under the finger lights up.
                            LongPressGesture(minimumDuration: 0.2)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { value in
                                    guard case .second(true, let drag?) = value else { return }
                                    let x = drag.location.x - (proxy.plotFrame.map { g[$0].origin.x } ?? 0)
                                    if let s: String = proxy.value(atX: x), let r = Rating.allCases.first(where: { $0.short == s }), r != scrubbed {
                                        scrubbed = r
                                    }
                                }
                                .onEnded { _ in scrubbed = nil }
                        )
                        .simultaneousGesture(
                            SpatialTapGesture().onEnded { t in
                                let x = t.location.x - (proxy.plotFrame.map { g[$0].origin.x } ?? 0)
                                if let s: String = proxy.value(atX: x), let r = Rating.allCases.first(where: { $0.short == s }) {
                                    withAnimation(.snappy) { locked = locked == r ? nil : r }
                                }
                            }
                        )
                }
            }
            .sensoryFeedback(.selection, trigger: focus)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Rating.allCases.map { "\($0.word): \(counts[$0.rawValue - 1])" }.joined(separator: ", "))

            Text(focus == nil ? "Press and hold to scrub. Tap a bar to keep it." : locked != nil && scrubbed == nil ? "Tap the bar again to see everything." : " ")
                .font(Typo.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    // MARK: The spots behind the bar

    private struct Spot: Identifiable { let id: String; var place: Place; var visits: Int; var last: Date }

    @ViewBuilder private func spots(_ vs: [Visit]) -> some View {
        if let r = focus {
            var by: [String: Spot] = [:]
            let _ = vs.filter { $0.rating == r }.forEach { v in
                let k = Outlet.key(v.place)
                if var s = by[k] { s.visits += 1; if v.visitDate > s.last { s.last = v.visitDate; s.place = v.place }; by[k] = s }
                else { by[k] = Spot(id: k, place: v.place, visits: 1, last: v.visitDate) }
            }
            let list = by.values.sorted { $0.last > $1.last }
            VStack(alignment: .leading, spacing: 8) {
                Text(list.count == 1 ? "1 spot you called \(r.word)" : "\(list.count) spots you called \(r.word)").font(Typo.headline)
                if list.isEmpty {
                    Text("None yet.").font(Typo.secondary).foregroundStyle(.secondary)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                            ZoomLink(value: Route.place(s.place)) {
                                HStack(spacing: 12) {
                                    PlaceThumb(place: s.place, size: CGSize(width: 104, height: 104), corner: 12).frame(width: 52, height: 52)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(s.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                                        Text([s.place.experience.single, (s.place.areaName ?? s.place.area).ifEmpty(s.place.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                                        Text([s.visits > 1 ? "\(s.visits) visits" : "1 visit", MySpotsView.lastLine(s.last)].joined(separator: " · "))
                                            .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 10).contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            if i < list.count - 1 { Divider().padding(.leading, 64) }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: By kind

    private var byKind: some View {
        let rows = kinds.map { e -> (Experience, [Int], Double) in
            let vs = store.visits.filter { $0.place.experience == e }
            let c = Rating.allCases.map { r in vs.filter { $0.rating == r }.count }
            let avg = vs.isEmpty ? 0 : Double(vs.map(\.rating.rawValue).reduce(0, +)) / Double(vs.count)
            return (e, c, avg)
        }
        let rated = rows.filter { $0.1.reduce(0, +) >= 3 }
        let generous = rated.max { $0.2 < $1.2 }
        let harsh = rated.min { $0.2 < $1.2 }
        return VStack(alignment: .leading, spacing: 12) {
            Text("By kind").font(Typo.headline)
            ForEach(rows, id: \.0) { e, c, _ in
                let total = max(1, c.reduce(0, +))
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(e.name).font(Typo.secondary.weight(.semibold))
                        Spacer()
                        Text("\(c.reduce(0, +)) visits").font(Typo.caption).foregroundStyle(.secondary)
                    }
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(Rating.allCases) { r in
                                let n = c[r.rawValue - 1]
                                if n > 0 { Rectangle().fill(r.color).frame(width: max(3, (g.size.width - 8) * CGFloat(n) / CGFloat(total))) }
                            }
                        }
                    }
                    .frame(height: 12)
                    .clipShape(Capsule())
                }
            }
            if let generous, let harsh, generous.0 != harsh.0 {
                Text("Most generous with \(generous.0.name.lowercased()), harshest on \(harsh.0.name.lowercased()).")
                    .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    // MARK: Over time

    @ViewBuilder private func trend(_ vs: [Visit]) -> some View {
        let cal = Calendar.current
        let start = cal.date(byAdding: .month, value: -11, to: cal.date(from: cal.dateComponents([.year, .month], from: .now))!)!
        let months = (0..<12).compactMap { cal.date(byAdding: .month, value: $0, to: start) }
        let points = months.compactMap { m -> (Date, Double)? in
            let inM = vs.filter { cal.isDate($0.visitDate, equalTo: m, toGranularity: .month) }
            guard !inM.isEmpty else { return nil }
            return (m, Double(inM.map(\.rating.rawValue).reduce(0, +)) / Double(inM.count))
        }
        if points.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your average, month by month").font(Typo.headline)
                Chart(points, id: \.0) { p in
                    LineMark(x: .value("Month", p.0, unit: .month), y: .value("Average", p.1))
                        .foregroundStyle(lead).interpolationMethod(.monotone)
                    PointMark(x: .value("Month", p.0, unit: .month), y: .value("Average", p.1)).foregroundStyle(lead)
                }
                .chartYScale(domain: 1...5)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [1, 3, 5]) { v in
                        AxisGridLine()
                        AxisValueLabel { if let i = v.as(Int.self), let r = Rating(rawValue: i) { Text(r.short) } }
                    }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
                .frame(height: 160)
                if let first = points.first, let last = points.last {
                    let delta = last.1 - first.1
                    Text(abs(delta) < 0.25 ? "Steady. You know what you like." : delta > 0 ? "Getting kinder. Or eating better." : "Getting pickier. Standards rising.")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    // MARK: First visits

    @ViewBuilder private func firstVisits(_ vs: [Visit]) -> some View {
        let firsts = Dictionary(grouping: vs, by: { Outlet.key($0.place) }).values.compactMap { $0.min { $0.visitDate < $1.visitDate } }
        if firsts.count >= 3 {
            let hits = firsts.filter { $0.rating == .goBack || $0.rating == .obsessed }.count
            let share = Double(hits) / Double(firsts.count)
            VStack(alignment: .leading, spacing: 6) {
                Text("First impressions").font(Typo.headline)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(share, format: .percent.precision(.fractionLength(0))).font(Typo.display(36)).foregroundStyle(lead)
                    Text("of first visits were a Go back or Obsessed").font(Typo.secondary).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(share >= 0.5 ? "You pick well before you even sit down." : "Plenty of maybes. That's what second visits are for.")
                    .font(Typo.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }
}
