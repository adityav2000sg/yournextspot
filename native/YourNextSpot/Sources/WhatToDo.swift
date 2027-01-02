import SwiftUI

#if !APPCLIP
/// What to do, in order, just above the button that does it. For the pages where part of it happens outside Chili.
struct WhatToDo: View {
    let steps: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)").font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(Ember.ink2)
                        .frame(minWidth: 16, alignment: .leading)
                    Text(s).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier("what.to.do")
    }
}

extension TabPerson {
    /// How this tab gets settled, from your side. Nothing once it's only up to them, or when it goes both ways.
    var steps: [String] {
        if theySay {
            return [String(localized: "Check that the money has reached you."), String(localized: "Tap “I got it”, and it's settled."), String(localized: "If it hasn't come, tap “Not yet”.")]
        }
        if youOwe {
            guard !allSaid else { return [] }
            let pay = String(localized: "Pay \(first) the way you usually do. Chili doesn't move money.")
            // Someone without Chili can't agree to it, so there your word settles it.
            return userId == nil ? [pay, String(localized: "Tap the button below, and it's settled.")]
                : [pay, String(localized: "Tap the button below."), String(localized: "It's settled once \(first) agrees.")]
        }
        guard owesYou else { return [] }
        return [String(localized: "Send \(first) the tab, to show what's left to pay."),
                String(localized: "\(first) pays you the way you usually do. Chili doesn't move money."),
                String(localized: "When it arrives, tap “\(first) has paid”.")]
    }
}
#endif
