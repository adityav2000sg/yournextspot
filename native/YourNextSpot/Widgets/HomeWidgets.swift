import WidgetKit
import SwiftUI
import CoreLocation
import CoreText

// MARK: - Ember on the Home Screen: char by night, cream by day, Bricolage names

enum WEmber {
    private static func d(_ dark: UInt32, _ light: UInt32, _ a: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: a)
        })
    }
    static let char = d(0x0B0807, 0xFFF5EA)
    static let ink = d(0xF7EEE6, 0x1E1A16)
    static let ink2 = d(0xF7EEE6, 0x1E1A16, 0.68)
    static let kicker = d(0xFF9A9A, 0xA3172B)
    static let ember = LinearGradient(colors: [Color(red: 0.824, green: 0.212, blue: 0.271), Color(red: 0.702, green: 0.125, blue: 0.184), Color(red: 0.494, green: 0.059, blue: 0.125)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let registered: Void = {
        if let u = Bundle.main.url(forResource: "BricolageDisplay-SemiBold", withExtension: "ttf") { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
    }()
    static func display(_ size: CGFloat) -> Font { _ = registered; return .custom("BricolageDisplay-SemiBold", fixedSize: size) }
    static func photo(_ name: String?) -> UIImage? { name.flatMap { ChiliGroup.folder?.appendingPathComponent($0).path }.flatMap(UIImage.init(contentsOfFile:)) }
    static func icon(_ kind: String) -> String { kind == "bar" ? "wineglass.fill" : kind == "coffee" ? "cup.and.saucer.fill" : "fork.knife" }
}

struct FeedEntry: TimelineEntry { let date: Date; let feed: WidgetFeed; var metres: [String: Double] = [:] }

struct FeedProvider: TimelineProvider {
    func placeholder(in context: Context) -> FeedEntry { FeedEntry(date: .now, feed: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (FeedEntry) -> Void) { completion(context.isPreview ? FeedEntry(date: .now, feed: .sample) : entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FeedEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(3600))))
    }
    /// Nearest of the first few when the phone already knows where it is. A widget never asks for your location.
    private func entry() -> FeedEntry {
        var feed = WidgetFeed.current ?? WidgetFeed(), metres: [String: Double] = [:]
        if let here = CLLocationManager().location {
            for s in feed.next { metres[s.id] = CLLocation(latitude: s.lat, longitude: s.lng).distance(from: here) }
            feed.next = Array(feed.next.prefix(6)).sorted { (metres[$0.id] ?? .infinity) < (metres[$1.id] ?? .infinity) }
        }
        return FeedEntry(date: .now, feed: feed, metres: metres)
    }
}

private struct Tile: View {
    let spot: WidgetSpot
    var body: some View {
        if let img = WEmber.photo(spot.photo) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill())
        } else {
            ZStack { WEmber.ember; Image(systemName: WEmber.icon(spot.kind)).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white) }
        }
    }
}

// MARK: Your next spot

struct NextSpotWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.adityavaidya.chili.next", provider: FeedProvider()) { NextSpotView(e: $0) }
            .configurationDisplayName("Your next spot")
            .description("The spot on your hit list that suits right now.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

struct NextSpotView: View {
    let e: FeedEntry
    @Environment(\.widgetFamily) private var family
    private func away(_ s: WidgetSpot) -> String? {
        e.metres[s.id].flatMap { $0 < 100_000 ? Measurement(value: $0, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)) : nil }
    }
    var body: some View {
        Group {
            if let s = e.feed.next.first { family == .systemSmall ? AnyView(small(s)) : AnyView(medium(s)) } else { empty }
        }
        .containerBackground(for: .widget) { WEmber.char }
    }
    /// Photo edge to edge, the name on a dark foot that holds white text whatever the picture.
    private func small(_ s: WidgetSpot) -> some View {
        Tile(spot: s)
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .init(x: 0.5, y: 0.25), endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your next spot").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    Text(s.name).font(WEmber.display(20)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                    Text(away(s) ?? s.line).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                .padding(14)
            }
            .overlay(alignment: .topTrailing) { if let c = s.credit { Text(c).font(.system(size: 9, weight: .medium)).foregroundStyle(.white).shadow(radius: 2).padding(12) } }
            .clipped()
            .widgetURL(s.url)
            .accessibilityElement(children: .combine)
    }
    private func medium(_ s: WidgetSpot) -> some View {
        HStack(spacing: 0) {
            Tile(spot: s).frame(width: 140)
                .overlay(alignment: .bottomTrailing) { if let c = s.credit { Text(c).font(.system(size: 9, weight: .medium)).foregroundStyle(.white).shadow(radius: 2).padding(8) } }
                .clipped()
            VStack(alignment: .leading, spacing: 3) {
                Text("Your next spot").font(.system(size: 13, weight: .semibold)).foregroundStyle(WEmber.kicker)
                Text(s.name).font(WEmber.display(22)).foregroundStyle(WEmber.ink).lineLimit(2).minimumScaleFactor(0.7)
                Text([s.line, away(s)].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(WEmber.ink2).lineLimit(2)
                Spacer(minLength: 4)
                if let n = e.feed.next.dropFirst().first, let u = n.url {
                    Link(destination: u) {
                        Text("Or \(n.name)").font(.system(size: 13, weight: .semibold)).foregroundStyle(WEmber.ink).lineLimit(1)
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .widgetURL(s.url)
    }
    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "bookmark.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(WEmber.kicker)
            Spacer(minLength: 0)
            Text("Nothing saved yet").font(WEmber.display(19)).foregroundStyle(WEmber.ink)
            Text("Save a spot to your hit list and it shows up here.").font(.system(size: 12)).foregroundStyle(WEmber.ink2)
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: Friends' latest finds

struct FriendFindsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.adityavaidya.chili.finds", provider: FeedProvider()) { FriendFindsView(e: $0) }
            .configurationDisplayName("Friends' latest finds")
            .description("Where your friends have been lately, and what they thought.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FriendFindsView: View {
    let e: FeedEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let finds = e.feed.finds.prefix(family == .systemSmall ? 2 : 3)
        VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 7) {
            Text(family == .systemSmall ? "Friends' finds" : "Friends' latest finds").font(.system(size: 13, weight: .semibold)).foregroundStyle(WEmber.kicker).lineLimit(1)
            if finds.isEmpty {
                Spacer(minLength: 0)
                Text("Quiet so far").font(WEmber.display(19)).foregroundStyle(WEmber.ink)
                Text("Friends' spots land here as they log them.").font(.system(size: 12)).foregroundStyle(WEmber.ink2)
            }
            ForEach(Array(finds.enumerated()), id: \.offset) { _, s in
                Link(destination: s.url ?? URL(string: "yournextspot://")!) {
                    HStack(spacing: 10) {
                        if family == .systemMedium { Tile(spot: s).frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(WEmber.ink).lineLimit(1)
                            Text([s.who, s.verdict].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(WEmber.ink2).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { WEmber.char }
        // A small widget has one tap target: the newest find.
        .widgetURL(finds.first?.url)
    }
}
