import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

@main
struct ChiliWidgets: WidgetBundle {
    var body: some Widget {
        ShowdownLiveActivity()
        TonightWidget()
        TopThreeWidget()
        NearestWidget()
        LogSpotControl()
    }
}

private let chilli = Color(red: 0.898, green: 0.263, blue: 0.176)

struct ShowdownLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShowdownAttributes.self) { ctx in
            HStack(spacing: 14) {
                Text("VS").font(.system(size: 18, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(chilli, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(ctx.state.winner == nil ? "Chili Showdown · \(ctx.state.players) playing" : "The group has spoken")
                        .font(.system(size: 14)).foregroundStyle(Color(white: 0.4))
                    Text(ctx.state.winner ?? ctx.state.stage).font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color(red: 0.12, green: 0.1, blue: 0.09)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                        .font(.system(size: 28, weight: .semibold).monospacedDigit()).foregroundStyle(chilli)
                        .multilineTextAlignment(.trailing).frame(width: 80)
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 1, green: 0.96, blue: 0.92))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("VS").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(chilli, in: Circle())
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.state.winner == nil ? "Showdown" : "Winner").font(.system(size: 13)).foregroundStyle(.secondary)
                        Text(ctx.state.winner ?? ctx.state.stage).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                        Text(timerInterval: Date.now...end, countsDown: true).font(.system(size: 17, weight: .semibold).monospacedDigit())
                            .foregroundStyle(chilli).frame(width: 52, alignment: .trailing)
                    }
                }
            } compactLeading: {
                Text("VS").font(.system(size: 12, weight: .heavy)).foregroundStyle(chilli)
            } compactTrailing: {
                if ctx.state.winner == nil, let end = ctx.state.endsAt, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true).monospacedDigit().frame(width: 40).foregroundStyle(chilli)
                } else {
                    Image(systemName: "flame.fill").foregroundStyle(chilli)
                }
            } minimal: {
                Image(systemName: "flame.fill").foregroundStyle(chilli)
            }
            .widgetURL(URL(string: "yournextspot://showdown/\(ctx.attributes.code)"))
        }
    }
}
