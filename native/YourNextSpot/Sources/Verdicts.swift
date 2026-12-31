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
            // Ember: one poster line, then each part straight on the page with a hairline between. No boxes.
            VStack(alignment: .leading, spacing: 20) {
                Poster(line: critic(vs))
                if kinds.count > 1 { pills }
                chartCard(vs, counts)
                spots(vs)
                if kind == nil, kinds.count > 1 { Hairline(); byKind }
                trend(vs)
                firstVisits(vs)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
            .readableColumn()
            .opacity(shown ? 1 : 0)
        }
        .background(Theme.ground)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .onAppear { withAnimation(Weight.fade) { shown = true } }
    }

    /// The poster line: what kind of critic these verdicts make you.
    private func critic(_ vs: [Visit]) -> String {
        guard !vs.isEmpty else { return String(localized: "Nothing judged yet") }
        return loc(Facts.critic((1...5).map { r in vs.count { $0.rating.rawValue == r } }))
    }

    // MARK: Kind pills

    private var pills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { withAnimation(Weight.settle) { kind = nil; locked = nil } } label: { Chip(text: String(localized: "Overall"), selected: kind == nil) }
                ForEach(kinds) { e in
                    Button { withAnimation(Weight.settle) { kind = e; locked = nil } } label: { Chip(text: e.name, selected: kind == e) }
                }
            }
        }
        .buttonStyle(.pressable)
    }

    // MARK: The chart

    private func chartCard(_ vs: [Visit], _ counts: [Int]) -> some View {
        let total = max(1, vs.count)
        return VStack(alignment: .leading, spacing: 12) {
            // The callout: what's under your finger, or the overall line when nothing is.
            Group {
                if let r = focus {
                    let c = counts[r.rawValue - 1]
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.word).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(c)").typo(.hero).contentTransition(.numericText()).foregroundStyle(r.pale ? Ember.ink : r.color)
                            Text(countWord(c, String(localized: "\(c) visits"))).font(Typo.headline)
                            Text(Double(c) / Double(total), format: .percent.precision(.fractionLength(0))).font(Typo.headline).foregroundStyle(Ember.ink2)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("All verdicts").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(vs.count)").typo(.hero).contentTransition(.numericText()).foregroundStyle(Ember.ember)
                            Text(countWord(vs.count, String(localized: "\(vs.count) visits"))).font(Typo.headline)
                        }
                    }
                }
            }
            .animation(Weight.fade, value: focus)

            Chart {
                ForEach(Rating.allCases) { r in
                    BarMark(x: .value("Verdict", r.short), y: .value("Visits", counts[r.rawValue - 1]))
                        .foregroundStyle(focus == nil || focus == r ? r.color : r.color.opacity(0.25))
                        .cornerRadius(8)
                        .annotation(position: .top, spacing: 8) {
                            let c = counts[r.rawValue - 1]
                            Text("\(c)").typo(.section).foregroundStyle(c == 0 ? Ember.ink2 : Ember.ink).monospacedDigit()
                        }
                }
            }
            .chartXScale(domain: Rating.allCases.map(\.short))
            // The number over each bar says it: no scale, no lines.
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(.footnote)).foregroundStyle(Ember.ink2) } }
            .frame(height: 220)
            .dynamicTypeSize(...DynamicTypeSize.large)   // five words side by side: any bigger and they touch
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
                                    withAnimation(Weight.settle) { locked = locked == r ? nil : r }
                                }
                            }
                        )
                }
            }
            .sensoryFeedback(.selection, trigger: focus)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Rating.allCases.map { "\($0.word): \(counts[$0.rawValue - 1])" }.joined(separator: ", "))

            Text(focus == nil ? "Hold and slide along the bars, or tap one to keep it." : locked != nil && scrubbed == nil ? "Tap the bar again to see everything." : " ")
                .font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .padding(.top, 4)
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
            let list = by.values.sorted { $0.last != $1.last ? $0.last > $1.last : ($0.place.name, $0.id) < ($1.place.name, $1.id) }
            VStack(alignment: .leading, spacing: 8) {
                Text("\(list.count) spots you called \(r.word)").kicker()
                if list.isEmpty {
                    Text("None yet.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                            ZoomLink(value: Route.place(s.place)) {
                                HStack(spacing: 12) {
                                    PlaceThumb(place: s.place, size: CGSize(width: 104, height: 104), corner: 12).frame(width: 52, height: 52)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(s.place.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                                        Text(s.place.kindLine)
                                            .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                                        Text([String(localized: "\(s.visits) visits"), MySpotsView.lastLine(s.last)].joined(separator: ", "))
                                            .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                                }
                                .padding(.vertical, 12).contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            if i < list.count - 1 { Hairline().padding(.leading, 16) }
                        }
                    }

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
            Text("By kind").kicker()
            ForEach(rows, id: \.0) { e, c, _ in
                let total = max(1, c.reduce(0, +))
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(e.name).font(Typo.secondary.weight(.semibold))
                        Spacer()
                        Text("\(c.reduce(0, +)) visits").font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                    GeometryReader { g in
                        let gaps = CGFloat(max(0, c.filter { $0 > 0 }.count - 1)) * 2
                        HStack(spacing: 4) {
                            ForEach(Rating.allCases) { r in
                                let n = c[r.rawValue - 1]
                                if n > 0 { Rectangle().fill(r.color).frame(width: max(3, (g.size.width - gaps) * CGFloat(n) / CGFloat(total))) }
                            }
                        }
                    }
                    .frame(height: 12)
                    .clipShape(Capsule())
                    // A verdict's colour never stands alone: its mark and count sit under the bar.
                    HStack(spacing: 16) {
                        ForEach(Rating.allCases) { r in
                            let n = c[r.rawValue - 1]
                            if n > 0 {
                                HStack(spacing: 4) {
                                    RatingMark(rating: r, size: 16)
                                    Text("\(n)").font(Typo.caption.monospacedDigit()).foregroundStyle(Ember.ink2)
                                }
                                .accessibilityElement(children: .ignore).accessibilityLabel("\(r.word), \(n)")
                            }
                        }
                    }
                }
            }
            if let generous, let harsh, generous.0 != harsh.0 {
                Text("Most generous with \(generous.0.name.lowercased()), harshest on \(harsh.0.name.lowercased()).")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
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
            // Months counted from the first: a name sits right under its dot, the last one too.
            let at = { (m: Date) in Double(Calendar.current.dateComponents([.month], from: points[0].0, to: m).month ?? 0) }
            VStack(alignment: .leading, spacing: 12) {
                Text("Your average, month by month").kicker()
                Chart(points, id: \.0) { p in
                    LineMark(x: .value("Month", at(p.0)), y: .value("Average", p.1))
                        .foregroundStyle(lead).interpolationMethod(.monotone)
                    PointMark(x: .value("Month", at(p.0)), y: .value("Average", p.1)).foregroundStyle(lead)
                }
                .chartYScale(domain: 1...5)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [1, 3, 5]) { v in
                        AxisValueLabel { if let i = v.as(Int.self), let r = Rating(rawValue: i) { Text(r.short) } }
                    }
                }
                // Every month with a point has its name under it: its first letter once there are too many to fit.
                .chartXScale(domain: -0.4...(at(points[points.count - 1].0) + 0.4))
                .chartXAxis {
                    AxisMarks(values: points.map { at($0.0) }) { v in
                        AxisValueLabel(anchor: .top) { if points.indices.contains(v.index) { Text(points[v.index].0, format: .dateTime.month(points.count > 6 ? .narrow : .abbreviated)) } }
                    }
                }
                .frame(height: 160)
                if let first = points.first, let last = points.last {
                    let delta = last.1 - first.1
                    Text(abs(delta) < 0.25 ? "Your ratings have stayed about the same." : delta > 0 ? "Your ratings have gone up." : "Your ratings have gone down.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
            }
            .padding(.top, 4)
            .overlay(alignment: .top) { Hairline().offset(y: -12) }
        }
    }

    // MARK: First visits

    @ViewBuilder private func firstVisits(_ vs: [Visit]) -> some View {
        let firsts = YearGoal.firsts(vs)
        if firsts.count >= 3 {
            let hits = firsts.filter { $0.rating == .goBack || $0.rating == .obsessed }.count
            let share = Double(hits) / Double(firsts.count)
            VStack(alignment: .leading, spacing: 8) {
                Text("First impressions").kicker()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(share, format: .percent.precision(.fractionLength(0))).typo(.hero).foregroundStyle(Ember.ember)
                    Text("of first visits were a Go back or Obsessed").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(share >= 0.5 ? "You'd go back to at least half of the places you tried." : "You'd go back to fewer than half of the places you tried.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Hairline().offset(y: -12) }
        }
    }
}
