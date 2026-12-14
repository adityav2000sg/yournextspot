import WidgetKit
import SwiftUI

// MARK: - The watch face complication: spots this month
//
// The count comes from the watch app, which keeps the phone's latest picture in the shared app group. It resets
// to none on the 1st without waiting for the phone.

@main
struct ChiliWatchWidgets: WidgetBundle {
    var body: some Widget { MonthSpots() }
}

struct MonthSpots: Widget {
    struct Entry: TimelineEntry { let date: Date; let spots: Int }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now, spots: 7) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
            completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, spots: Self.spots()))
        }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            let cal = Calendar.current
            let next = cal.date(byAdding: .month, value: 1, to: cal.date(from: cal.dateComponents([.year, .month], from: .now)) ?? .now) ?? .now
            // Now, then none from the 1st; the app reloads this whenever the phone sends a new count.
            completion(Timeline(entries: [Entry(date: .now, spots: Self.spots()), Entry(date: next, spots: 0)], policy: .after(next)))
        }
        static func spots() -> Int {
            let d = UserDefaults(suiteName: WatchPayload.appGroup)
            return WatchPayload.decode(WatchPayload.Context.self, d?.data(forKey: "watch-context.v1"))?.month.now ?? 0
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.adityavaidya.chili.watch.month", provider: Provider()) { e in
            MonthSpotsView(entry: e)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Spots this month")
        .description("How many spots you've logged this month.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

private let ember = Color(red: 0xF0 / 255, green: 0x43 / 255, blue: 0x3A / 255)
private let kicker = Color(red: 1, green: 0x9A / 255, blue: 0x6E / 255)

private struct MonthSpotsView: View {
    let entry: MonthSpots.Entry
    @Environment(\.widgetFamily) private var family

    private var label: String { entry.spots == 1 ? "spot this month" : "spots this month" }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: -2) {
                        Text("\(entry.spots)").font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(ember)
                            .minimumScaleFactor(0.6)
                        Text("spots").font(.system(.caption2, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
                .widgetAccentable()
            case .accessoryCorner:
                Text("\(entry.spots)").font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(ember)
                    .widgetCurvesContent()
                    .widgetLabel { Text("Spots this month") }
            case .accessoryInline:
                Text("\(entry.spots) \(label)")
            default:
                HStack(spacing: 8) {
                    Text("\(entry.spots)").font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(ember)
                        .widgetAccentable()
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Chili").font(.system(.headline, design: .rounded)).foregroundStyle(kicker)
                        Text(label).font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityLabel("\(entry.spots) \(label)")
    }
}
