import WidgetKit
import SwiftUI
import AppIntents
import CoreLocation
import CoreText

// MARK: - Ember for widgets: char, a glow, hot text, Bricolage

enum WEmber {
    static func c(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    /// Night and day values, like the app's Ember tokens: widgets follow the system's mode.
    static func d(_ dark: UInt32, _ light: UInt32, _ a: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: a)
        })
    }
    static let char = d(0x0B0807, 0xFFF5EA)
    static let ink = d(0xF7EEE6, 0x1E1A16)
    static let ink2 = d(0xF7EEE6, 0x1E1A16, 0.64)
    static let ink3 = d(0xF7EEE6, 0x1E1A16, 0.42)
    static let link = d(0xFF8E7E, 0xA3172B)
    static let glow = c(0xF0433A)
    static let hot = LinearGradient(colors: [d(0xFFD9A0, 0xFF7A45), d(0xFF8E5E, 0xF0433A), d(0xF0433A, 0xA3172B)], startPoint: .top, endPoint: .bottom)
    static let fill = LinearGradient(colors: [c(0xFF6A3D), c(0xF0433A), c(0xB81E2A)], startPoint: .topLeading, endPoint: .bottomTrailing)

    private static let registered: Bool = {
        if let url = Bundle.main.url(forResource: "BricolageDisplay-SemiBold", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()
    static func display(_ size: CGFloat) -> Font {
        _ = registered
        return .custom("BricolageDisplay-SemiBold", fixedSize: size)
    }

    static func photo(_ name: String?) -> UIImage? {
        guard let name, let url = ChiliGroup.folder?.appendingPathComponent(name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Verdict heat for the little dot.
    static func heat(_ verdict: String?) -> Color {
        switch verdict {
        case "Obsessed": c(0xFF6A3D)
        case "Would go back": c(0xFF8E5E)
        case "Solid": c(0xFFB25E)
        default: ink3
        }
    }
}

/// The char ground with an ember glow from one corner.
private struct EmberGround: View {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WEmber.char
            Circle().fill(WEmber.glow.opacity(0.45)).frame(width: 220, height: 220).blur(radius: 60).offset(x: 70, y: 80)
        }
    }
}

// MARK: - One timeline for all three

struct FeedEntry: TimelineEntry {
    let date: Date
    let feed: WidgetFeed
    var nearest: WidgetSpot?
    var distance: CLLocationDistance?
}

struct FeedProvider: TimelineProvider {
    func placeholder(in context: Context) -> FeedEntry { FeedEntry(date: .now, feed: .sample, nearest: WidgetFeed.sample.hitList.first) }
    func getSnapshot(in context: Context, completion: @escaping (FeedEntry) -> Void) {
        completion(entry(context.isPreview ? .sample : (WidgetFeed.current ?? .sample)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FeedEntry>) -> Void) {
        // Tonight's pick changes with the hour: look again in an hour, or sooner when the app writes a new feed.
        let e = entry(WidgetFeed.current ?? .sample)
        completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(3600))))
    }
    private func entry(_ feed: WidgetFeed) -> FeedEntry {
        // Where the phone last was, if Chili may know: no fresh fix is asked for from a widget.
        let here = CLLocationManager().location
        let near = here.flatMap { h in
            feed.hitList.map { ($0, CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: h)) }.min { $0.1 < $1.1 }
        }
        return FeedEntry(date: .now, feed: feed, nearest: near?.0 ?? feed.hitList.first, distance: near?.1)
    }
}

// MARK: - Tonight's pick

struct TonightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "chili.tonight", provider: FeedProvider()) { e in TonightView(e: e) }
            .configurationDisplayName("Tonight's pick")
            .description("One spot for right now, from your hit list and your favourites.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

struct TonightView: View {
    let e: FeedEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let s = e.feed.tonight
        switch family {
        case .accessoryInline:
            Text(s.map { "\(e.feed.tonightKicker): \($0.name)" } ?? "Log a spot in Chili")
                .widgetURL(s?.url)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(e.feed.tonightKicker).font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text(s?.name ?? "Nothing yet").font(.system(size: 16, weight: .bold)).lineLimit(1)
                Text(s?.line ?? "Save spots to get picks").font(.system(size: 12)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
            .widgetURL(s?.url)
        default:
            ZStack(alignment: .bottomLeading) {
                if let img = WEmber.photo(s?.photo) {
                    Image(uiImage: img).resizable().scaledToFill()
                        .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.2), .init(color: WEmber.char.opacity(0.95), location: 1)],
                                                startPoint: .top, endPoint: .bottom))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.feed.tonightKicker).font(.system(size: 12, weight: .medium)).foregroundStyle(WEmber.ink2)
                    Text(s?.name ?? "Save a few spots").font(WEmber.display(family == .systemSmall ? 22 : 26))
                        .foregroundStyle(WEmber.ink).lineLimit(2).minimumScaleFactor(0.7)
                    Text(s?.line ?? "Chili picks one for right now.").font(.system(size: 12.5)).foregroundStyle(WEmber.ink2).lineLimit(2)
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .containerBackground(for: .widget) { EmberGround() }
            .widgetURL(s?.url)
        }
    }
}

// MARK: - Your top three

struct TopThreeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "chili.top3", provider: FeedProvider()) { e in TopThreeView(e: e) }
            .configurationDisplayName("Your top three")
            .description("Your three best spots, hottest first.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct TopThreeView: View {
    let e: FeedEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let top = e.feed.top
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(top.prefix(3).enumerated()), id: \.offset) { i, s in
                    Text("\(i + 1)  \(s.name)").font(.system(size: 13, weight: i == 0 ? .bold : .regular)).lineLimit(1)
                }
                if top.isEmpty { Text("Your top three show here").font(.system(size: 13)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        } else {
            VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
                Text("Your top three").font(.system(size: 12, weight: .medium)).foregroundStyle(WEmber.ink2)
                if top.isEmpty {
                    Text("Rate a few spots and your best show up here.").font(.system(size: 13)).foregroundStyle(WEmber.ink2)
                }
                ForEach(Array(top.prefix(3).enumerated()), id: \.offset) { i, s in
                    Link(destination: s.url ?? URL(string: "yournextspot://")!) {
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(WEmber.display(i == 0 ? 26 : 20))
                                .foregroundStyle(i == 0 ? AnyShapeStyle(WEmber.hot) : AnyShapeStyle(WEmber.ink3))
                                .frame(width: 18, alignment: .leading)
                            if family == .systemMedium, let img = WEmber.photo(s.photo) {
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(WEmber.ink).lineLimit(1)
                                if family == .systemMedium {
                                    Text(s.line).font(.system(size: 11.5)).foregroundStyle(WEmber.ink3).lineLimit(1)
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { EmberGround() }
        }
    }
}

// MARK: - The nearest spot on your hit list

struct NearestWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "chili.nearest", provider: FeedProvider()) { e in NearestView(e: e) }
            .configurationDisplayName("Closest on your hit list")
            .description("The spot you've been meaning to try that's nearest to you.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct NearestView: View {
    let e: FeedEntry
    @Environment(\.widgetFamily) private var family
    private var away: String? {
        e.distance.map { Measurement(value: $0, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)) }
    }
    var body: some View {
        let s = e.nearest
        switch family {
        case .accessoryInline:
            Text(s.map { "\($0.name)" + (away.map { ", \($0)" } ?? "") } ?? "Your hit list is empty").widgetURL(s?.url)
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "bookmark.fill").font(.system(size: 14, weight: .semibold)).widgetAccentable()
                Text(away ?? "–").font(.system(size: 12, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .containerBackground(.clear, for: .widget)
            .widgetURL(s?.url)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Closest on your hit list").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text(s?.name ?? "Nothing saved yet").font(.system(size: 16, weight: .bold)).lineLimit(1)
                if let away { Text(away + " away").font(.system(size: 12)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
            .widgetURL(s?.url)
        default:
            VStack(alignment: .leading, spacing: 4) {
                Text("Closest on your hit list").font(.system(size: 12, weight: .medium)).foregroundStyle(WEmber.ink2)
                Spacer(minLength: 0)
                if let away {
                    Text(away).font(WEmber.display(30)).foregroundStyle(WEmber.hot).lineLimit(1).minimumScaleFactor(0.6)
                }
                Text(s?.name ?? "Save a spot to try").font(.system(size: 15, weight: .semibold)).foregroundStyle(WEmber.ink).lineLimit(2)
                Text(s?.line ?? "It shows here when you're near.").font(.system(size: 12)).foregroundStyle(WEmber.ink3).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { EmberGround() }
            .widgetURL(s?.url)
        }
    }
}

// MARK: - Control Center and Lock Screen: Log a spot

struct LogSpotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "chili.log") {
            ControlWidgetButton(action: LogSpotControlIntent()) {
                Label("Log a spot", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Log a spot")
        .description("Open Chili ready to log where you are.")
    }
}
