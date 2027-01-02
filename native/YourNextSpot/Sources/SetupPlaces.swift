import SwiftUI

#if !APPCLIP
// MARK: - Places on offer in setup: ones to try near you, or your friend's favourites

/// A restaurant, a café and a bar nearby, each with who vouches for it (FirstPicks). Saving one puts it on your Hit list.
struct PicksStep: View {
    let city: String
    /// What was there when the page opened: saving one doesn't take its card away.
    @State private var picks: [FirstPicks.Pick]
    var next: () -> Void
    @EnvironmentObject private var store: Store
    @ObservedObject private var first = FirstPicks.shared

    init(city: String, picks: [FirstPicks.Pick], next: @escaping () -> Void) {
        self.city = city; _picks = State(initialValue: picks); self.next = next
    }

    private var saved: Bool { picks.contains { store.wantToGo.contains($0.place) } }

    var body: some View {
        SetupStepPage(title: city.isEmpty || picks.contains { $0.beside != nil } ? String(localized: "Places to try near you") : String(localized: "Places to try in \(locCity(city))"),
                  line: String(localized: "Save the ones you like to your Hit list.")) {
            ForEach(Array(picks.enumerated()), id: \.element.id) { i, p in
                SetupPlaceCard(place: p.place, where_: first.whereIs(p)) { Text(p.why).font(.system(.subheadline, weight: .semibold)) }
                    .accessibilityIdentifier("try.\(i)")
            }
        } foot: {
            PrimaryButton(title: saved ? String(localized: "Next") : String(localized: "Not now")) { next() }
                .accessibilityIdentifier("try.next")
        }
    }
}

/// You came on a friend's invite and you're in: their favourite places, to save any.
struct MetStep: View {
    let who: FriendSummary
    var done: () -> Void

    /// The best they've said about three places, one you can go to.
    static func places(_ s: FriendSummary) -> [FriendVisit] {
        var seen = Set<String>()
        return Array(FriendVisit.stillLoved(s.visits).filter { $0.sealed != true && !ClosedPlaces.shared.isClosed($0.place) && seen.insert(Outlet.key($0.place)).inserted }
            .sorted { $0.rating.rawValue > $1.rating.rawValue }.prefix(3))
    }

    var body: some View {
        let name = FirstName.of(who.friend.name)
        SetupStepPage(title: String(localized: "You and \(name) are friends now."), line: String(localized: "These are \(name)'s favourites. Save any you want to try.")) {
            ForEach(Array(Self.places(who).enumerated()), id: \.element.id) { i, v in
                SetupPlaceCard(place: v.place, from: name) { ScoreBadge(rating: v.rating, large: true) }
                    .accessibilityIdentifier("met.\(i)")
            }
        } foot: {
            PrimaryButton(title: String(localized: "Go to my map")) { done() }.accessibilityIdentifier("met.done")
        }
    }
}

/// A page of setup: what it is, one line of why, what's on it, and the button at the foot.
struct SetupStepPage<Content: View, Foot: View>: View {
    let title: String, line: String
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).typo(.large).foregroundStyle(Ember.ink).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text(line).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 12)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            foot.padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 8)
        }
    }
}

/// A place in its kind's colour. The whole card saves it, or takes it off again.
struct SetupPlaceCard<Why: View>: View {
    let place: Place
    /// "New Delhi · 27 km away", for one in the next city.
    var where_: String? = nil
    /// Whose place it is: the Hit list then says "From Priya".
    var from: String? = nil
    @ViewBuilder var why: Why
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let on = store.wantToGo.contains(place), shape = Corner.shape(Corner.card)
        Button { withAnimation(Weight.fade) { store.setHitList(place, on: !on); if !on, let from { WantReasons.shared.set(place.id, friend: from) } } } label: {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    FullName(place.name, step: .title).foregroundStyle(.white)
                    Text(place.kindLine).font(Typo.body).foregroundStyle(place.experience.lightText)
                    if let where_ { Text(where_).font(.subheadline).foregroundStyle(place.experience.lightText) }
                }
                let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 12))
                row {
                    why.foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 8) {
                        Image(systemName: on ? "bookmark.fill" : "bookmark").scaledFont(15, .semibold, cap: 1.35)
                        Text(on ? "Saved" : "Save").font(.system(.subheadline, weight: .semibold))
                    }
                    .foregroundStyle(on ? Theme.inkOnLight : .white)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(on ? Ember.cream : Ember.night.opacity(0.34), in: Capsule())
                    .fixedSize()
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { GeometryReader { g in KindLight(kind: place.experience, words: CGRect(x: 0, y: 16, width: g.size.width * 0.8, height: max(0, g.size.height - 32))) }.clipShape(shape) }
            .contentShape(shape)
        }
        .buttonStyle(HeavyPressStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: on) { _, new in new }
        .accessibilityElement(children: .combine)
        .accessibilityHint(on ? "Takes it off your Hit list" : "Saves it to your Hit list")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Alerts, only once you've asked somebody to join

/// What an alert looks like and when it comes, before iOS asks its own question.
struct AlertsStep: View {
    var done: () -> Void
    @State private var asking = false

    var body: some View {
        SetupStepPage(title: String(localized: "Want to know when they join?"), line: String(localized: "Chili can also tell you when a friend logs a place you went to together.")) {
            VStack(spacing: 8) {
                sample(String(localized: "Priya joined Chili"), String(localized: "You can see Priya's places now."), String(localized: "now"))
                sample(String(localized: "Dinner at Candlenut"), String(localized: "Priya says you were there. Add your rating?"), Date.now.addingTimeInterval(-3 * 86_400).formatted(.dateTime.weekday(.wide)))
            }
            .accessibilityElement(children: .combine)
        } foot: {
            VStack(spacing: 4) {
                PrimaryButton(title: String(localized: "Turn on alerts")) {
                    guard !asking else { return }
                    asking = true
                    Task { await Push.ask(); done() }
                }
                .accessibilityIdentifier("alerts.on")
                TextLink(title: String(localized: "Not now"), chevron: false) { done() }.frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("alerts.later")
            }
        }
    }

    private func sample(_ title: String, _ body: String, _ when: String) -> some View {
        HStack(spacing: 12) {
            Image("Look-AppIcon").resizable().scaledToFit().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))   // design-ok: an app icon's own corner
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                    Spacer(minLength: 0)
                    Text(when).font(.footnote).foregroundStyle(Ember.ink2)
                }
                Text(body).font(.subheadline).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .emberSurface(Corner.shape(Corner.card))
    }
}
#endif
