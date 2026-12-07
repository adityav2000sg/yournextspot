import SwiftUI

// MARK: - Home that changes with the day
// Morning, lunch, golden hour, evening and late night each get their own colours and a line, with a slow drifting
// gradient behind the header. On top, a touch of the weather outside: faint rain, a heat haze, a few stars late at night.
// With Reduce Motion it's the same colours, standing still.

enum DayPart: CaseIterable {
    case morning, lunch, golden, evening, late

    static func at(_ h: Int) -> DayPart {
        switch h {
        case 5..<11: .morning
        case 11..<16: .lunch
        case 16..<19: .golden
        case 19..<23: .evening
        default: .late
        }
    }
    static var now: DayPart { at(Calendar.current.component(.hour, from: .now)) }

    var line: String {
        switch self {
        case .morning: "Coffee first"
        case .lunch: "Lunch is calling"
        case .golden: "Golden hour"
        case .evening: "Where's dinner?"
        case .late: "Late-night cravings"
        }
    }

    /// Two warm colours per part. Chili family only: cream, honey, amber, chili red, wine.
    func colors(dark: Bool) -> [Color] {
        func c(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }
        switch self {
        case .morning: return dark ? [c(0x5A3A22), c(0x3A2418)] : [c(0xFFE7CF), c(0xFFF4E6)]
        case .lunch: return dark ? [c(0x5C4314), c(0x3B2A10)] : [c(0xFFE19A), c(0xFFF1D2)]
        case .golden: return dark ? [c(0x6E3414), c(0x4A1C10)] : [c(0xFFC08A), c(0xFFDDB8)]
        case .evening: return dark ? [c(0x5E1220), c(0x34090F)] : [c(0xF6C2BB), c(0xFBE0DA)]
        case .late: return dark ? [c(0x2A0A12), c(0x150508)] : [c(0xE9D5D2), c(0xF4E8E4)]
        }
    }
}

struct DaySky: View {
    @ObservedObject private var weather = WeatherPicks.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    var part: DayPart = .now

    var body: some View {
        let cols = part.colors(dark: scheme == .dark)
        ZStack {
            if still {
                LinearGradient(colors: cols, startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate / 14
                    LinearGradient(colors: cols,
                                   startPoint: UnitPoint(x: 0.5 + 0.5 * cos(t), y: 0.2 * sin(t)),
                                   endPoint: UnitPoint(x: 0.5 - 0.5 * cos(t), y: 1))
                        .overlay(RadialGradient(colors: [cols[0].opacity(0.9), .clear],
                                                center: UnitPoint(x: 0.5 + 0.35 * sin(t * 0.7), y: 0.25), startRadius: 0, endRadius: 260))
                }
            }
            Ambience(part: part, weather: weather.now, still: still, dark: scheme == .dark)
        }
        // Fade into the page so the cards below sit on the usual ground.
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Rain streaks, heat haze or stars. Faint by design: it's a feeling, not a weather app.
private struct Ambience: View {
    let part: DayPart
    let weather: WeatherNow?
    let still: Bool
    let dark: Bool

    var body: some View {
        if let w = weather, w.raining {
            layer { c, size, t in rain(&c, size, t) }
        } else if let w = weather, w.hot, part != .late {
            layer { c, size, t in haze(&c, size, t) }.blur(radius: 14)
        } else if part == .late {
            layer { c, size, t in stars(&c, size, t) }
        }
    }

    private func layer(_ draw: @escaping (inout GraphicsContext, CGSize, Double) -> Void) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { ctx in
            let t = still ? 0 : ctx.date.timeIntervalSinceReferenceDate
            Canvas { c, size in draw(&c, size, t) }
        }
    }

    private func rain(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let ink: Color = dark ? .white.opacity(0.18) : Color(red: 0.35, green: 0.2, blue: 0.2).opacity(0.14)
        for i in 0..<34 {
            let seed = Double(i) * 0.6180339
            let x0: Double = (seed.truncatingRemainder(dividingBy: 1)) * Double(size.width + 60) - 30
            let speed: Double = 0.55 + 0.25 * (Double(i % 5) / 5)
            let y: Double = ((t * speed + seed * 3).truncatingRemainder(dividingBy: 1)) * Double(size.height + 40) - 20
            var p = Path()
            p.move(to: CGPoint(x: x0 + y * 0.12, y: y))
            p.addLine(to: CGPoint(x: x0 + y * 0.12 + 3, y: y + 16))
            c.stroke(p, with: .color(ink), lineWidth: 1)
        }
    }

    private func haze(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<5 {
            let seed = Double(i) * 1.3
            let y: Double = Double(size.height) * (0.35 + 0.12 * Double(i)) + sin(t * 0.9 + seed) * 6
            let rect = CGRect(x: -40 + sin(t * 0.5 + seed) * 30, y: y, width: Double(size.width) + 80, height: 26)
            c.fill(Path(ellipseIn: rect), with: .color(Color(red: 1, green: 0.7, blue: 0.4).opacity(0.10)))
        }
    }

    private func stars(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let ink: Color = dark ? Color(red: 1, green: 0.95, blue: 0.88) : Color(red: 0.56, green: 0.06, blue: 0.12)
        for i in 0..<14 {
            let a = Double(i) * 0.7548776, b = Double(i) * 0.5698403
            let x: Double = (a.truncatingRemainder(dividingBy: 1)) * Double(size.width)
            let y: Double = (b.truncatingRemainder(dividingBy: 1)) * Double(size.height) * 0.6
            let twinkle: Double = 0.35 + 0.35 * (1 + sin(t * 1.3 + Double(i) * 2.1)) / 2
            let r: Double = i % 4 == 0 ? 1.6 : 1.0
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(ink.opacity(twinkle * (dark ? 1 : 0.5))))
        }
    }
}
