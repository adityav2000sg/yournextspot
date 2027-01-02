import SwiftUI

#if !APPCLIP
// MARK: - The first screen's three pages
//
// What Chili keeps, what friends show you, and where to go next. You turn them yourself; the way in is on every one.

enum OpeningScene: Int, CaseIterable, Identifiable {
    case keep, friends, go
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .keep: String(localized: "Never forget a good spot.")
        case .friends: String(localized: "See where your friends go.")
        case .go: String(localized: "Find somewhere good to go.")
        }
    }
    var line: String {
        switch self {
        case .keep: String(localized: "Keep every restaurant, café and bar you've been to, and what you thought of it.")
        case .friends: String(localized: "When a friend logs a place, you see it and how they rated it.")
        case .go: String(localized: "Places your friends and the guides like, in any city.")
        }
    }
}

/// The photo behind a page, into the night before the words begin.
struct OpeningPhoto: View {
    let scene: OpeningScene
    var body: some View {
        GeometryReader { g in
            let tall = scene == .friends ? g.size.height * 0.76 : g.size.height
            ZStack(alignment: .top) {
                Ember.night
                Image(scene == .friends ? "OpeningTable" : "OpeningDrink").resizable().scaledToFill()
                    .frame(width: g.size.width * (scene == .friends ? 1 : 1.18), height: tall, alignment: .top)
                    .frame(width: g.size.width, height: tall).clipped()
                // design-ok: night over the top for the clock, and under the words
                LinearGradient(stops: [.init(color: Ember.night.opacity(0.62), location: 0), .init(color: Ember.night.opacity(0), location: 0.2),
                                       .init(color: Ember.night.opacity(0), location: 0.3), .init(color: Ember.night.opacity(0.85), location: 0.58),
                                       .init(color: Ember.night, location: 0.74)], startPoint: .top, endPoint: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// What it looks like, on glass over the photo. An example: the people and places are made up.
struct OpeningExample: View {
    let scene: OpeningScene
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if scene == .friends {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Priya, last night").font(.subheadline).foregroundStyle(Ember.ink2)
                    Text(verbatim: "Candlenut").typo(.section).foregroundStyle(Ember.ink)
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ScoreBadge(rating: .goBack, large: true).foregroundStyle(Ember.ink)
                    Spacer(minLength: 0)
                    Text("Get the beef rendang").font(.subheadline).foregroundStyle(Ember.ink2)
                }
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "Jigger & Pony").typo(.section).foregroundStyle(Ember.ink)
                        Text("Bar in Tanjong Pagar").font(.subheadline).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 0)
                    ExperienceIcon(experience: .bar, color: .white).frame(width: 20, height: 20)
                        .frame(width: 44, height: 44).background(Experience.bar.flat, in: Corner.shape(Corner.small)).accessibilityHidden(true)
                }
                Text("Priya would go back").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(Corner.shape(Corner.card))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // a picture of the app: the words under it are what grows
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("An example: \(scene == .friends ? "Candlenut" : "Jigger & Pony")"))
    }
}
#endif
