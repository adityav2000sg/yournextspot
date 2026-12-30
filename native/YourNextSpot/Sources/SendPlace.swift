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

    /// Whoever you talk to most lately first, then by name. A friend whose Chili is older isn't here: they'd see nothing.
    private var friends: [Friend] {
        store.friends.filter { chats.canChat?.contains($0.id) == true }.sorted { a, b in
            let x = chats.rows[a.id]?.last.createdAt ?? .distantPast, y = chats.rows[b.id]?.last.createdAt ?? .distantPast
            return x != y ? x > y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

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
                                Button { taps += 1; chats.send(place, link: link, to: f); sent(f) } label: { tile(FirstName.of(f.name)) { Avatar(friend: f, size: 60) } }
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
                SendRow(place: place) { f in store.banner = String(localized: "Sent to \(FirstName.of(f.name))"); dismiss() }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
