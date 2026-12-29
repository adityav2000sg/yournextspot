import SwiftUI

/// The friends whose name you might be typing, in one row that scrolls sideways. A tap finishes the name for you.
/// Takes no room at all when nobody fits.
struct FriendBubbles: View {
    @Binding var text: String
    /// Only people you've been out with, where anyone else could find nothing.
    var beenOutWith = false
    @EnvironmentObject private var store: Store
    @State private var picks = 0

    /// Friends who fit what's typed so far.
    static func fitting(_ text: String, _ store: Store, beenOutWith: Bool = false) -> [Friend] {
        guard let last = text.last, !last.isWhitespace else { return [] }
        let people = names(store, beenOutWith: beenOutWith)
        let byId = Dictionary(store.friends.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return FriendTyping.matches(text, people).compactMap { byId[$0] }
    }

    private static func names(_ store: Store, beenOutWith: Bool) -> [FriendTyping.Name] {
        // Tagged as friends, or by a name typed before they were one.
        var n: [String: Int] = [:]
        let byName = Dictionary(store.friends.map { (FriendTyping.fold($0.name), $0.id) }, uniquingKeysWith: { a, _ in a })
        for v in store.visits { for id in Set(v.withIds + v.with.compactMap { byName[FriendTyping.fold($0)] }) { n[id, default: 0] += 1 } }
        return store.friends.filter { !beenOutWith || n[$0.id] != nil }
            .map { .init(id: $0.id, name: $0.name, username: $0.username, together: n[$0.id] ?? 0) }
    }

    var body: some View {
        let friends = Self.fitting(text, store, beenOutWith: beenOutWith)
        if !friends.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(friends) { f in
                        Button {
                            text = FriendTyping.finish(text, with: f.id, Self.names(store, beenOutWith: beenOutWith))
                            picks += 1
                        } label: {
                            HStack(spacing: 8) {
                                Avatar(friend: f, size: 32)
                                Text(f.name).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).fixedSize()
                            }
                            .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8).frame(minHeight: 48)
                            .quiet(Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("friend.bubble")
                        .accessibilityHint("Adds their name")
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            // Back to the first person each time the letters change.
            .id(friends.map(\.id))
            // A tap on a name never puts the keyboard away.
            .scrollDismissesKeyboard(.never)
            .transition(.opacity)
            .sensoryFeedback(.selection, trigger: picks)
        }
    }
}
