import SwiftUI

// MARK: - Sending a place to somebody

enum PlaceLink {
    /// The Reel or page it came from, or the place itself on Apple Maps, which opens on any phone.
    static func url(_ p: Place, _ link: URL?) -> URL {
        if let link { return link }
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: p.name)] + (p.lat == 0 && p.lng == 0 ? [] : [URLQueryItem(name: "ll", value: "\(p.lat),\(p.lng)")])
        return c.url ?? URL(string: "https://maps.apple.com/")!
    }
    /// "Osteria Nina, Italian restaurant in Duxton": the link alone doesn't say which place it's about.
    static func words(_ p: Place) -> String { "\(p.name), \(p.kindLine)" }
}

/// Under a place: send it on. To a friend, in your chat, or to anybody in any app as a link with its name.
struct SendRow: View {
    let place: Place
    var link: URL? = nil
    /// Sent to them in Chili.
    var sent: (Friend) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var chats = Chats.shared
    @State private var taps = 0

    /// Whoever you talk to most lately first, crews among them. A friend whose Chili is older isn't here: they'd see nothing.
    private var friends: [Friend] { chats.partners }

    var body: some View {
        let friends = friends
        Group {
            if friends.isEmpty {
                share { PlainRowLabel(title: String(localized: "Send it to someone")) }.buttonStyle(.row)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Send it to").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(friends) { f in
                                Button { taps += 1; chats.send(place, link: link, to: f); sent(f) } label: { tile(f.short) { ChatFace(chat: f, size: 60) } }
                                    .buttonStyle(.pressable)
                                    .accessibilityLabel("Send it to \(f.name)")
                            }
                            share {
                                tile(String(localized: "Not on Chili")) {
                                    Image(systemName: "square.and.arrow.up").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                                        .frame(width: 60, height: 60).background(Circle().fill(Ember.wash))
                                }
                            }
                            .buttonStyle(.pressable)
                        }
                        .padding(.horizontal, Theme.margin)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -Theme.margin)
                }
                .sensoryFeedback(.success, trigger: taps)
            }
        }
        .task { await chats.load() }
    }

    private func share(@ViewBuilder _ label: () -> some View) -> some View {
        ShareLink(item: PlaceLink.url(place, link), subject: Text(place.name), message: Text(PlaceLink.words(place)), label: label)
    }

    private func tile(_ name: String, @ViewBuilder _ face: () -> some View) -> some View {
        VStack(spacing: 8) {
            face()
            Text(name).font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ink).multilineTextAlignment(.center)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 76).contentShape(Rectangle())
    }
}

#if !APPCLIP
/// On a spot's page: go there with somebody. Opens your chat with them, with the place ready to send. Once there's a day, says which.
struct PlanRow: View {
    let place: Place
    @ObservedObject private var chats = Chats.shared
    @State private var choosing = false
    @State private var chosen: Friend?
    @State private var chat: Friend?
    /// The plan's own card, when there is one.
    @State private var card: String?

    var body: some View {
        if Chats.isOn, !chats.partners.isEmpty {
            let plan = chats.planned(place)
            Button {
                if let plan { card = plan.card.id; chat = plan.chat } else { choosing = true }
            } label: {
                if let plan {
                    PlainRowLabel(title: String(localized: "Your plan with \(plan.chat.short)"), subtitle: plan.card.day.map { ChatDay.words($0, plan.card.time, kind: place.experience) })
                } else {
                    PlainRowLabel(title: String(localized: "Make a plan with a friend"))
                }
            }
            .buttonStyle(.row).accessibilityIdentifier("place.plan")
            // The chat opens once the question is out of the way.
            .sheet(isPresented: $choosing, onDismiss: { if let f = chosen { chosen = nil; card = nil; chats.offer(place, to: f); chat = f } }) {
                PlanWithSheet(place: place) { chosen = $0; choosing = false }
            }
            .navigationDestination(item: $chat) { ChatView(friend: $0, at: card) }
        }
    }
}

/// Who to go with: whoever you talk to most lately first, crews among them.
private struct PlanWithSheet: View {
    let place: Place
    var pick: (Friend) -> Void
    @ObservedObject private var chats = Chats.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(chats.partners) { f in
                        Button { pick(f) } label: {
                            HStack(spacing: 16) {
                                ChatFace(chat: f, size: 44).accessibilityHidden(true)
                                Text(f.name).font(Typo.headline).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                EmberChevron()
                            }
                            .padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.row)
                        .lineBelow(f.id != chats.partners.last?.id)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground)
            .navigationTitle("Who's going with you?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }
}
#endif

/// From a spot's page: who to send it to.
struct SendPlaceSheet: View {
    let place: Place
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SnugSheet {
            VStack(alignment: .leading, spacing: 20) {
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }
                VStack(alignment: .leading, spacing: 4) {
                    FullName(place.name, step: .title).foregroundStyle(Ember.ink)
                    Text(place.kindLine).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                SendRow(place: place) { f in store.banner = String(localized: "Sent to \(f.short)"); dismiss() }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
