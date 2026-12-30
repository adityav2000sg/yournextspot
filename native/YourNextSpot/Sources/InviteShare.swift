import SwiftUI

/// "Bring a friend": your invite link itself, not a picture. Messages and WhatsApp show the invite page's rich preview;
/// tapping it opens Chili when it's installed (universal link) and the App Store when it isn't.
struct InviteShareLink<Label: View>: View {
    @EnvironmentObject var session: Session
    @ViewBuilder var label: () -> Label
    @State private var picking = false

    private var first: String { session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        if let s = session.user?.inviteUrl, let url = URL(string: s) {
            // Messages, WhatsApp and the rest get the link itself with the words: opens Chili (and the friend request)
            // if they have it, the App Store if not. Instagram can't take a link ("content currently unavailable"),
            // so it gets the invite card picture instead, with the QR code and your code on it.
            // Opens the story cards: swipe to pick one, then Share. Instagram gets the card (and the link on the
            // clipboard for a Link sticker); Messages, WhatsApp and the rest get the link and the words.
            Button { picking = true } label: { label() }
                .sensoryFeedback(.impact(weight: .light), trigger: picking)
                .sheetClearOfPull(isPresented: $picking) {
                    StoryShareSheet(url: url, text: String(localized: "Add me on Chili, where I keep my best restaurants, cafés and bars."),
                                    title: first.isEmpty ? String(localized: "Add me on Chili") : String(localized: "Add \(first) on Chili"))
                        .presentationDragIndicator(.visible)
                }
        } else {
            ShareLink(item: String(localized: "Add me on Chili, where I keep my best restaurants, cafés and bars. \(ShareLinks.appStore(.invite).absoluteString)"), label: label)
        }
    }
}
