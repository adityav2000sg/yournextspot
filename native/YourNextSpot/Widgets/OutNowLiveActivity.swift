import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

/// The Lock Screen and Dynamic Island while you're out (see Shared/OutNow.swift). Ember Night on every phone: it's
/// the face other people see on the table.
struct OutNowLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OutNowAttributes.self) { ctx in
            OutNowLock(ctx: ctx)
                .activityBackgroundTint(Color(red: 0.043, green: 0.031, blue: 0.027))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    OutMark(kind: ctx.attributes.kind, size: 40).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        OutLine(ctx: ctx).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                        OutName(name: ctx.attributes.name, size: 19, long: 15)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if ctx.waiting == nil { OutVerdicts(ctx: ctx).padding(.top, 6) } else { OutCountdown(ctx: ctx).padding(.top, 6) }
                }
            } compactLeading: {
                OutMark(kind: ctx.attributes.kind, size: 22, glows: false)
            } compactTrailing: {
                if let v = ctx.state.verdict { Image(systemName: OutStyle.symbol(v)).foregroundStyle(OutStyle.colour(v)) }
                else if let at = ctx.waiting {
                    // Wide enough for "59:59" and no wider: a timer left to itself takes all the room there is.
                    Text(timerInterval: Date.now...at, countsDown: true).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .multilineTextAlignment(.trailing).frame(width: 42).foregroundStyle(OutStyle.ember)
                } else {
                    // A mark, never the name: there's room for about six letters beside the camera, and anything wider stretches the Island.
                    Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .semibold)).foregroundStyle(OutStyle.ember)
                        .accessibilityLabel(Text(ctx.attributes.name))
                }
            } minimal: {
                OutMark(kind: ctx.attributes.kind, size: 20, glows: false)
            }
            .keylineTint(OutStyle.ember)
            .widgetURL(URL(string: "yournextspot://place/\(ctx.attributes.placeID)"))
        }
    }
}

private struct OutNowLock: View {
    let ctx: ActivityViewContext<OutNowAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                OutMark(kind: ctx.attributes.kind, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    OutLine(ctx: ctx).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    OutName(name: ctx.attributes.name, size: 22, long: 17)
                }
                Spacer(minLength: 0)
                if ctx.state.verdict == nil, ctx.attributes.table == nil {
                    Text(ctx.attributes.since, style: .relative).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.trailing).frame(maxWidth: 80)
                }
            }
            if ctx.waiting == nil { OutVerdicts(ctx: ctx) } else { OutCountdown(ctx: ctx) }
        }
        .padding(16)
        .background(alignment: .topLeading) {
            // A low ember glow behind the mark.
            RadialGradient(colors: [OutStyle.ember.opacity(0.45), .clear], center: UnitPoint(x: 0.08, y: 0.15), startRadius: 0, endRadius: 220)
        }
    }
}

private extension ActivityViewContext where Attributes == OutNowAttributes {
    /// The table, while it's still to come. iOS draws this again at that time (its stale date), and then it's nil.
    var waiting: Date? { attributes.table.flatMap { state.verdict == nil && !isStale && $0 > .now ? $0 : nil } }
}

/// The small line over the name.
private struct OutLine: View {
    let ctx: ActivityViewContext<OutNowAttributes>
    var body: some View {
        if ctx.state.verdict != nil { Text("Logged") }
        else if ctx.waiting != nil { Text("Your table at \(ctx.attributes.clock ?? "")") }
        else { Text("How is it?") }
    }
}

/// The name on one line, or smaller on two when it's long. Never cut.
private struct OutName: View {
    let name: String
    let size: CGFloat, long: CGFloat
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(name).font(WEmber.display(size)).lineLimit(1)
            Text(name).font(WEmber.display(long)).lineLimit(2).minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
    }
}

/// How long until the table.
private struct OutCountdown: View {
    let ctx: ActivityViewContext<OutNowAttributes>
    var body: some View {
        if let at = ctx.waiting {
            HStack(alignment: .firstTextBaseline) {
                Text(timerInterval: Date.now...at, countsDown: true).font(WEmber.display(30)).monospacedDigit().foregroundStyle(.white)
                Spacer(minLength: 12)
                if !ctx.attributes.area.isEmpty {
                    Text(ctx.attributes.area).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }
}

/// Five verdicts in a row: tap one and it's logged. Once rated, the chosen one stays lit and the rest fade.
private struct OutVerdicts: View {
    let ctx: ActivityViewContext<OutNowAttributes>
    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...5, id: \.self) { v in
                let on = ctx.state.verdict == v
                Button(intent: OutNowVerdictIntent(placeID: ctx.attributes.placeID, verdict: v)) {
                    VStack(spacing: 4) {
                        Image(systemName: OutStyle.symbol(v)).font(.system(size: 15, weight: .bold))
                            .frame(width: 34, height: 34)
                            .background(OutStyle.colour(v), in: Circle())
                            .foregroundStyle(.white)
                        Text(OutStyle.word(v)).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(ctx.state.verdict == nil || on ? 1 : 0.25)
                }
                .buttonStyle(.plain)
                .disabled(ctx.state.verdict != nil)
            }
        }
    }
}

/// The Chili mark in its kind's finish, glowing.
private struct OutMark: View {
    let kind: String
    let size: CGFloat
    /// Off beside the camera, where iOS cuts the glow into a square.
    var glows = true
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: OutStyle.finish(kind), center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: size))
            .overlay(Image(uiImage: UIImage(named: "OutGlyph") ?? UIImage()).resizable().scaledToFit().padding(size * 0.24))
            .frame(width: size, height: size)
            .shadow(color: OutStyle.finish(kind)[1].opacity(glows ? 0.7 : 0), radius: glows ? size * 0.25 : 0)
    }
}

enum OutStyle {
    static let ember = Color(red: 0.94, green: 0.263, blue: 0.227)
    static func finish(_ kind: String) -> [Color] {
        switch kind {
        case "coffee": [Color(red: 1, green: 0.82, blue: 0.48), Color(red: 0.88, green: 0.60, blue: 0.16), Color(red: 0.43, green: 0.25, blue: 0.04)]
        case "bar": [Color(red: 0.85, green: 0.96, blue: 0.48), Color(red: 0.44, green: 0.66, blue: 0.06), Color(red: 0.12, green: 0.23, blue: 0.02)]
        default: [Color(red: 1, green: 0.54, blue: 0.36), Color(red: 0.90, green: 0.19, blue: 0.25), Color(red: 0.37, green: 0.04, blue: 0.08)]
        }
    }
    static func symbol(_ v: Int) -> String { ["xmark", "minus", "hand.thumbsup.fill", "arrow.uturn.backward", "heart.fill"][max(0, min(4, v - 1))] }
    static func colour(_ v: Int) -> Color {
        [Color(red: 0.42, green: 0.39, blue: 0.36), Color(red: 0.33, green: 0.49, blue: 0.15), Color(red: 0.60, green: 0.45, blue: 0.07),
         Color(red: 0.78, green: 0.20, blue: 0.16), Color(red: 0.56, green: 0.06, blue: 0.12)][max(0, min(4, v - 1))]
    }
    static func word(_ v: Int) -> String {
        [String(localized: "Never"), String(localized: "Meh"), String(localized: "Solid"), String(localized: "Go back"), String(localized: "Obsessed")][max(0, min(4, v - 1))]
    }
}
