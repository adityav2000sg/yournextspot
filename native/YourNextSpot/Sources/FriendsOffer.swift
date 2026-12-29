#if !APPCLIP
import SwiftUI

// MARK: - 25% off the first year of Pro for bringing three new friends
//
// The server says whether it's on, how many have joined and whether there's still a place (how many is ours to know: Boss, never say it), and once it's earned
// gives a link of one's own to Apple's sheet, which shows the exact price. Chili can't know that price in every country, so it
// never writes one. A day it's shown is a day without a rating request (ProNudge): the two must never look like a trade.
// See it: -demo -friendsOffer 2 (joined so far), 3 for earned, or 4 for earned with no link yet.

@MainActor
final class FriendsOffer: ObservableObject {
    static let shared = FriendsOffer()
    struct State: Decodable, Equatable { var live: Bool, need: Int?, joined: Int?, left: Int?, redeemUrl: String? }
    @Published private var state: State?
    private var asked: Date?, whose: String?
    private init() {}

    func load() async {
        #if DEBUG
        if let n = Launch.value("-friendsOffer").flatMap(Int.init) {
            state = State(live: true, need: 3, joined: n, left: 61, redeemUrl: n == 3 ? "https://apps.apple.com/redeem" : nil); return
        }
        #endif
        guard !AppConfig.demo, API.token != nil, let me = Session.shared.user?.id else { state = nil; return }
        if whose == me, let asked, Date.now.timeIntervalSince(asked) < 60 { return }
        if whose != me { state = nil }
        whose = me; asked = .now
        if let s: State = try? await API.call("GET", "/me/invite-offer"), Session.shared.user?.id == me { state = s }
    }

    /// Theirs to use: Apple's sheet, at the lower price.
    var redeem: URL? { Pro.shared.active || state?.live != true ? nil : state?.redeemUrl.flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil } }
    /// Three have joined, but Apple's link for them isn't there yet: it's promised, and asked for again at the next opening.
    var coming: Bool { !Pro.shared.active && redeem == nil && state?.live == true && (state?.joined ?? 0) >= (state?.need ?? .max) }
    /// Any of it on screen.
    var shows: Bool { redeem != nil || coming || underway != nil }
    /// Still on the way: how many of how many, while there's a place left.
    var underway: (joined: Int, need: Int)? {
        guard !Pro.shared.active, let s = state, s.live, redeem == nil, let need = s.need, let joined = s.joined, let left = s.left, left > 0, joined < need else { return nil }
        return (joined, need)
    }
}

/// A small card for each friend who joined, and an empty place for each still to come.
struct FriendSlots: View {
    let joined: Int, need: Int
    var height: CGFloat = 42
    var body: some View {
        HStack(spacing: height / 6) {
            ForEach(0..<need, id: \.self) { i in
                let shape = RoundedRectangle(cornerRadius: height / 6, style: .continuous)
                Group {
                    if i < joined { CrispImage(name: "Card-\(["gem", "globetrotter", "street"][i % 3])-pro").clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 1)) }
                    else { shape.strokeBorder(Ember.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])) }
                }
                .frame(width: height * MetalCard.ratio, height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// At the top of Friends' invite card.
struct FriendsOfferRow: View {
    @ObservedObject private var offer = FriendsOffer.shared
    @ObservedObject private var pro = Pro.shared
    @State private var picking = false
    var body: some View {
        Group {
            if offer.redeem != nil {
                Button { picking = true } label: {
                    row(String(localized: "Three friends. A quarter off."), String(localized: "Your first year of Pro is 25% off. Pick it up here."), 3, 3)
                }
                .buttonStyle(.row).accessibilityIdentifier("friendsOffer.earned")
            } else if offer.coming {
                row(String(localized: "You've earned it."), String(localized: "Your 25% off is on its way."), 3, 3)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("friendsOffer.coming")
            } else if let o = offer.underway {
                row(String(localized: "\(o.need - o.joined) more friends and your first year of Pro is 25% off."),
                    String(localized: "Friends who are new to Chili count."), o.joined, o.need)
                    .accessibilityElement(children: .combine).accessibilityIdentifier("friendsOffer.underway")
            }
        }
        .onAppear { if offer.shows { ProNudge.shared.discountShown() } }
        .onChange(of: offer.shows) { _, on in if on { ProNudge.shared.discountShown() } }
        // The card around it asks the server (InviteLadder): with nothing to show yet, nothing here would ever appear and ask.
        .fullScreenCover(isPresented: $picking) { ChiliProView(from: .friends) }
    }
    private func row(_ title: String, _ line: String, _ joined: Int, _ need: Int) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(line).font(.system(.footnote)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            FriendSlots(joined: joined, need: need)
        }
        .padding(.vertical, 8).contentShape(Rectangle())
    }
}
#endif
