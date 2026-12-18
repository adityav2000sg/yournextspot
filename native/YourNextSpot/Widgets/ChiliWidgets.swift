import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

@main
struct ChiliWidgets: WidgetBundle {
    var body: some Widget {
        NextSpotWidget()
        FriendFindsWidget()
        ShowdownLiveActivity()
        OutNowLiveActivity()
        LogSpotControl()
        LogSpotAccessory()
    }
}

/// Control Center, the Lock Screen and the Action button: one tap to Log it.
struct LogSpotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.adityavaidya.chili.log") {
            ControlWidgetButton(action: OpenLogItIntent()) {
                Label("Log a spot", systemImage: "fork.knife")
            }
        }
        .displayName("Log a spot")
        .description("Open Chili ready to log where you are.")
    }
}

/// A Lock Screen widget that opens Log it.
struct LogSpotAccessory: Widget {
    struct Entry: TimelineEntry { let date: Date }
    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.adityavaidya.chili.log.accessory", provider: Provider()) { _ in
            LogSpotAccessoryView()
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "yournextspot://log"))
        }
        .configurationDisplayName("Log a spot")
        .description("One tap to log where you are.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct LogSpotAccessoryView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "fork.knife").font(.system(size: 20, weight: .semibold))
            }
            .accessibilityLabel("Log a spot")
        case .accessoryInline:
            Label("Log a spot", systemImage: "fork.knife")
        default:
            HStack(spacing: 8) {
                Image(systemName: "fork.knife").font(.system(size: 18, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Log a spot").font(.system(.headline))
                    Text("Chili").font(.system(.caption))
                }
                Spacer(minLength: 0)
            }
        }
    }
}


/// The Showdown on the Lock Screen and in the Island, in Ember Night like Out at.
struct ShowdownLiveActivity: Widget {
    private static let emberDisc = RadialGradient(colors: OutStyle.finish("restaurant"), center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: 48)
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShowdownAttributes.self) { ctx in
            HStack(spacing: 14) {
                Text("VS").font(.custom("BricolageDisplay-SemiBold", size: 18)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(Self.emberDisc, in: Circle())
                    .shadow(color: OutStyle.ember.opacity(0.6), radius: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ctx.state.winner == nil ? "Chili Showdown · \(ctx.state.players) playing" : "The group has spoken")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    Text(ctx.state.winner ?? ctx.state.stage).font(.custom("BricolageDisplay-SemiBold", size: 21))
                        .foregroundStyle(.white).lineLimit(1)
                }
                Spacer(minLength: 0)
                if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                        .font(.system(size: 28, weight: .semibold).monospacedDigit()).foregroundStyle(OutStyle.ember)
                        .multilineTextAlignment(.trailing).frame(width: 80)
                }
            }
            .padding(16)
            .background(alignment: .leading) {
                RadialGradient(colors: [OutStyle.ember.opacity(0.4), .clear], center: UnitPoint(x: 0.08, y: 0.5), startRadius: 0, endRadius: 200)
            }
            .activityBackgroundTint(Color(red: 0.043, green: 0.031, blue: 0.027))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("VS").font(.custom("BricolageDisplay-SemiBold", size: 15)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(Self.emberDisc, in: Circle())
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.state.winner == nil ? "Showdown" : "Winner").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                        Text(ctx.state.winner ?? ctx.state.stage).font(.custom("BricolageDisplay-SemiBold", size: 18)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                        Text(timerInterval: Date.now...end, countsDown: true).font(.system(size: 17, weight: .semibold).monospacedDigit())
                            .foregroundStyle(OutStyle.ember).frame(width: 52, alignment: .trailing)
                    }
                }
            } compactLeading: {
                Text("VS").font(.custom("BricolageDisplay-SemiBold", size: 12)).foregroundStyle(OutStyle.ember)
            } compactTrailing: {
                if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().frame(width: 40).foregroundStyle(OutStyle.ember)
                } else {
                    Image(systemName: "flame.fill").foregroundStyle(OutStyle.ember)
                }
            } minimal: {
                Image(systemName: "flame.fill").foregroundStyle(OutStyle.ember)
            }
            .keylineTint(OutStyle.ember)
            .widgetURL(URL(string: "yournextspot://showdown/\(ctx.attributes.code)"))
        }
    }
}
