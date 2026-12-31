import SwiftUI

// MARK: - A year, and a month, as a calendar on a wall
//
// Where you went is told on the days themselves. A day you went somewhere wears that place's colour; while the calendar is
// being read, the days not reached yet are faint. The page, the headline over it and its count are always about the same days.

/// A day somebody went somewhere.
struct LitDay: Hashable {
    let day: Date
    let kind: Experience
}

private extension Calendar {
    /// The squares of a month: nil before the 1st, then each day.
    func squares(_ month: Date) -> [Int?] {
        guard let r = range(of: .day, in: .month, for: month), let first = dateInterval(of: .month, for: month)?.start else { return [] }
        let lead = (component(.weekday, from: first) - firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + r.map { Optional($0) }
    }
}

/// Twelve small months, three across, the size Apple's own year is.
struct YearPage: View {
    let year: Int
    let lit: [LitDay]
    /// Read back to here: days before it are faint. Nil: all of it has been read.
    var readTo: Date? = nil
    /// Tapped a day that's lit, or the nearest lit one in the month that was tapped.
    var tap: ((LitDay) -> Void)? = nil
    @ScaledMetric(relativeTo: .caption2) private var scale: CGFloat = 1
    private static let gap: CGFloat = 20, rowGap: CGFloat = 16, head: CGFloat = 22

    private var cal: Calendar { Calendar.current }
    private func month(_ m: Int) -> Date { cal.date(from: DateComponents(year: year, month: m)) ?? .now }

    var body: some View {
        // Drawn in one go: 365 small texts laid out one by one stutter while they're being read.
        Canvas { ctx, size in
            let w = (size.width - Self.gap * 2) / 3, cell = w / 7
            var y: CGFloat = 0
            for row in 0..<4 {
                for col in 0..<3 { draw(row * 3 + col + 1, at: CGPoint(x: CGFloat(col) * (w + Self.gap), y: y), width: w, cell: cell, in: &ctx) }
                y += Self.head + cell * 6 + Self.rowGap
            }
        }
        .modifier(YearShape(gap: Self.gap, rowGap: Self.rowGap, head: Self.head))
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { g in
                Color.clear.contentShape(Rectangle()).onTapGesture { p in if let d = hit(p, g.size) { tap?(d) } }
                    .allowsHitTesting(tap != nil)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(year)))
        .accessibilityValue(Text(verbatim: lit.filter { cal.component(.year, from: $0.day) == year }.map { $0.day.formatted(.dateTime.day().month(.wide)) }.joined(separator: ", ")))
    }

    private func draw(_ m: Int, at o: CGPoint, width: CGFloat, cell: CGFloat, in ctx: inout GraphicsContext) {
        let first = month(m)
        let last = cal.date(byAdding: .init(month: 1, day: -1), to: first) ?? first
        let faint = Ember.ink.opacity(0.26)
        let read = readTo.map { last >= cal.startOfDay(for: $0) } ?? true
        let name = Text(first.formatted(.dateTime.month(.abbreviated))).font(.system(size: 13, weight: .semibold)).foregroundStyle(read ? Ember.ink : faint)
        ctx.draw(name, at: CGPoint(x: o.x + 2, y: o.y), anchor: .topLeading)
        let kinds = Dictionary(lit.filter { cal.isDate($0.day, equalTo: first, toGranularity: .month) }.map { (cal.component(.day, from: $0.day), $0.kind) }, uniquingKeysWith: { a, _ in a })
        for (i, d) in cal.squares(first).enumerated() {
            guard let d else { continue }
            let c = CGPoint(x: o.x + cell * (CGFloat(i % 7) + 0.5), y: o.y + Self.head + cell * (CGFloat(i / 7) + 0.5))
            let there = readTo.map { r in (cal.date(byAdding: .day, value: d - 1, to: first) ?? first) >= cal.startOfDay(for: r) } ?? true
            if let k = kinds[d], there {
                let r = cell * 0.48   // two days side by side touch, and never overlap
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(k.flat))
                ctx.draw(Text(verbatim: "\(d)").font(.system(size: cell * 0.58, weight: .bold)).foregroundStyle(Ember.paper), at: c)   // design-ok: a picture of a year, read out as its lit days
            } else {
                ctx.draw(Text(verbatim: "\(d)").font(.system(size: cell * 0.62, weight: .medium)).foregroundStyle(there ? Ember.ink : faint), at: c)   // design-ok: a picture of a year, read out as its lit days
            }
        }
    }

    private func hit(_ p: CGPoint, _ size: CGSize) -> LitDay? {
        let w = (size.width - Self.gap * 2) / 3, cell = w / 7, h = Self.head + cell * 6 + Self.rowGap
        let m = min(3, max(0, Int(p.y / h))) * 3 + min(2, max(0, Int(p.x / (w + Self.gap)))) + 1
        let mine = lit.filter { cal.component(.year, from: $0.day) == year && cal.component(.month, from: $0.day) == m }
        guard mine.count > 1 else { return mine.first }
        let first = cal.squares(month(m)).prefix { $0 == nil }.count
        func at(_ l: LitDay) -> CGPoint {
            let i = first + cal.component(.day, from: l.day) - 1
            return CGPoint(x: CGFloat((m - 1) % 3) * (w + Self.gap) + cell * (CGFloat(i % 7) + 0.5), y: CGFloat((m - 1) / 3) * h + Self.head + cell * (CGFloat(i / 7) + 0.5))
        }
        return mine.min { hypot(at($0).x - p.x, at($0).y - p.y) < hypot(at($1).x - p.x, at($1).y - p.y) }
    }
}

/// What the colours on the year mean: only the kinds that are on it.
struct YearKey: View {
    let kinds: [Experience]
    var body: some View {
        FlowLayout(spacing: 16) {
            ForEach(kinds, id: \.self) { k in
                HStack(spacing: 8) {
                    Circle().fill(k.flat).frame(width: 12, height: 12)
                    Text(k.name).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// As tall as four rows of months are at this width.
private struct YearShape: ViewModifier {
    let gap: CGFloat, rowGap: CGFloat, head: CGFloat
    func body(content: Content) -> some View { OneShape(gap: gap, rowGap: rowGap, head: head) { content } }
    private struct OneShape: Layout {
        let gap: CGFloat, rowGap: CGFloat, head: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let w = proposal.width.map { $0.isFinite ? $0 : 362 } ?? 362
            return CGSize(width: w, height: (head + (w - gap * 2) / 21 * 6) * 4 + rowGap * 3)
        }
        func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: b.origin, proposal: .init(b.size))
        }
    }
}

/// One month, big enough to read, with the day in question lit. `short`: only that day's week.
struct MonthPage: View {
    let day: Date
    let kind: Experience
    var short = false
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 38

    var body: some View {
        let cal = Calendar.current, all = cal.squares(day), mine = cal.component(.day, from: day)
        let weeks = stride(from: 0, to: all.count, by: 7).map { Array(all[$0..<min($0 + 7, all.count)]) }.filter { !short || $0.contains(mine) }
        let names = cal.veryShortStandaloneWeekdaySymbols
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(names[(i + cal.firstWeekday - 1) % 7]).scaledFont(13, .medium, cap: 1.3).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        let d = i < week.count ? week[i] : nil, on = d == mine
                        ZStack {
                            if on { KindLight(kind: kind).clipShape(Circle()) }
                            if let d { Text(verbatim: "\(d)").scaledFont(17, on ? .semibold : .regular, cap: 1.3).foregroundStyle(on ? Ember.paper : Ember.ink2) }
                        }
                        .frame(width: min(side, 46), height: min(side, 46)).frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())))
    }
}

/// A day torn off a calendar: its month over its number.
struct DayLeaf: View {
    let day: Date
    var body: some View {
        VStack(spacing: 0) {
            Text(day.formatted(.dateTime.month(.abbreviated))).scaledFont(13, .semibold, cap: 1.2).foregroundStyle(Ember.mark)
            Text(day.formatted(.dateTime.day())).typo(.section).foregroundStyle(Ember.ink)
        }
        .lineLimit(1).fixedSize()
        .frame(minWidth: 52, minHeight: 56)
        .background(Ember.wash, in: Corner.shape(Corner.small))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.formatted(.dateTime.day().month(.wide).year())))
    }
}

/// A day in its place's colour, with its month and year: several side by side say "these days".
struct DayTile: View {
    let day: Date
    let kind: Experience
    var big = false
    /// Nil: only a picture. Otherwise whether you were there that day.
    var on: Bool? = nil
    var body: some View {
        VStack(spacing: 4) {
            Text(day.formatted(.dateTime.month(.abbreviated).year())).scaledFont(big ? 15 : 13, .semibold, cap: 1.2)
                .multilineTextAlignment(.center).minimumScaleFactor(0.87)
            Text(day.formatted(.dateTime.day())).typo(big ? .hero : .large).lineLimit(1)
            if let on { Image(systemName: on ? "checkmark" : "xmark").scaledFont(17, .bold, cap: 1.2).frame(height: 24).contentTransition(.symbolEffect(.replace)) }
        }
        .foregroundStyle(on == false ? Ember.ink2 : Ember.paper)
        .padding(.vertical, 12).padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: big ? 168 : 100)
        .background { if on == false { Ember.wash } else { KindLight(kind: kind) } }
        .clipShape(Corner.shape(big ? Corner.card : Corner.small))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.formatted(.dateTime.day().month(.wide).year())))
    }
}
