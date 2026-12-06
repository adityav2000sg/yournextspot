import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

@main
struct ChiliWidgets: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
        ShowdownLiveActivity()
    }
}

private extension TripAttributes {
    var tint: Color {
        Color(red: Double((colour >> 16) & 0xFF) / 255, green: Double((colour >> 8) & 0xFF) / 255, blue: Double(colour & 0xFF) / 255)
    }
    var icon: String {
        switch experience { case "coffee": "cup.and.saucer.fill"; case "bar": "wineglass.fill"; default: "fork.knife" }
    }
}

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { ctx in
            LockScreenTrip(a: ctx.attributes, s: ctx.state)
                .activityBackgroundTint(Color(red: 1, green: 0.96, blue: 0.92))
                .activitySystemActionForegroundColor(ctx.attributes.tint)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: ctx.attributes.icon).font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 40, height: 40).background(ctx.attributes.tint, in: Circle())
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ctx.state.arrived == nil ? "On your way to" : "Enjoy").font(.system(size: 13)).foregroundStyle(.secondary)
                        Text(ctx.attributes.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let t = ctx.state.arrived {
                        Text(t, style: .timer).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(ctx.attributes.tint)
                            .frame(width: 60, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if ctx.state.arrived == nil {
                        Button(intent: ArrivedIntent(placeID: ctx.attributes.placeID)) {
                            Label("I'm here", systemImage: "checkmark").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity)
                        }
                        .tint(ctx.attributes.tint)
                    } else {
                        Text("We'll ask how it was in a bit. Eat well.").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: ctx.attributes.icon).foregroundStyle(ctx.attributes.tint)
            } compactTrailing: {
                if let t = ctx.state.arrived {
                    Text(t, style: .timer).monospacedDigit().frame(width: 44).foregroundStyle(ctx.attributes.tint)
                } else {
                    Text(String(ctx.attributes.name.prefix(10))).font(.system(size: 13, weight: .semibold)).foregroundStyle(ctx.attributes.tint)
                }
            } minimal: {
                Image(systemName: ctx.attributes.icon).foregroundStyle(ctx.attributes.tint)
            }
            .widgetURL(URL(string: "yournextspot://place/\(ctx.attributes.placeID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")"))
        }
    }
}

struct LockScreenTrip: View {
    let a: TripAttributes
    let s: TripAttributes.ContentState
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: a.icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 48, height: 48).background(a.tint, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(s.arrived == nil ? "On your way to" : "You're at").font(.system(size: 14)).foregroundStyle(Color(white: 0.4))
                Text(a.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color(red: 0.12, green: 0.1, blue: 0.09)).lineLimit(1)
                if !a.area.isEmpty { Text(a.area).font(.system(size: 14)).foregroundStyle(Color(white: 0.4)).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if let t = s.arrived {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(t, style: .timer).font(.system(size: 22, weight: .semibold).monospacedDigit()).foregroundStyle(a.tint)
                        .multilineTextAlignment(.trailing)
                    Text("and counting").font(.system(size: 13)).foregroundStyle(Color(white: 0.4))
                }
            } else {
                Button(intent: ArrivedIntent(placeID: a.placeID)) {
                    Text("I'm here").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(a.tint)
            }
        }
        .padding(16)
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
