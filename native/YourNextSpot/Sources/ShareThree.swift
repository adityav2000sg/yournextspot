import SwiftUI

#if !APPCLIP
// MARK: - Add the people you eat with, once there's an account to send your places from

/// An invite on your own link, with the places you named in it (server lib/three.ts). Whoever opens it sees them, and is
/// your friend once they've joined. The server can switch the places off (AccountUser.shareThree): then it's the plain invite.
struct ShareThreeStep: View {
    let places: [Place]
    /// On to the next page. True: somebody has been asked.
    var done: (Bool) -> Void
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @State private var busy = false
    @State private var finding = false
    @Environment(\.dynamicTypeSize) private var type
    @State private var link: URL?

    /// WhatsApp's own list of chats, where several can be picked at once. Nil without WhatsApp on this phone.
    static func whatsApp(_ text: String) -> URL? {
        guard var c = URLComponents(string: "whatsapp://send") else { return nil }
        c.queryItems = [URLQueryItem(name: "text", value: text)]
        // A plus sign in a place's name would arrive as a space.
        let query = c.percentEncodedQuery ?? ""
        c.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
    private var hasWhatsApp: Bool { Launch.has("-whatsApp") || URL(string: "whatsapp://send").map(UIApplication.shared.canOpenURL) == true }

    private var message: String {
        switch places.count {
        case 0: String(localized: "I keep my favourite places on Chili. Add yours so I can see them too.")
        case 1: String(localized: "This is my favourite place. Add yours so I can see it too.")
        case 3: String(localized: "These are my three favourite places. Add yours so I can see them too.")
        default: String(localized: "These are my favourite places. Add yours so I can see them too.")
        }
    }

    var body: some View {
        SetupStepPage(title: String(localized: "Add the people you eat with"), line: String(localized: "You'll see where they go, and they'll see where you go.")) {
            if !type.isAccessibilitySize || places.isEmpty == false { preview }
        } foot: {
            VStack(spacing: 12) {
                if hasWhatsApp {
                    PrimaryButton(title: String(localized: "Invite on WhatsApp")) { send { text, _ in openWhatsApp(text) } }
                        .accessibilityIdentifier("shareWhatsApp")
                } else {
                    PrimaryButton(title: String(localized: "Invite a friend")) { send(sheet) }
                        .accessibilityIdentifier("shareOther")
                }
                SecondaryButton(title: String(localized: "Find friends already on Chili")) { finding = true }
                    .accessibilityIdentifier("findFriends")
                TextLink(title: String(localized: "Later"), chevron: false) { done(false) }
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, -4)
                    .accessibilityIdentifier("shareDone")
            }
        }
        // Somebody asked or added in there: that's the same as having sent one.
        .sheet(isPresented: $finding, onDismiss: { if !store.outgoing.isEmpty || !store.friends.isEmpty { done(true) } }) { AddFriendsSheet() }
    }

    /// The message as it lands: your places, then what it says.
    private var preview: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 8, topTrailingRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            Text("What they get").font(.subheadline).foregroundStyle(Ember.ink2)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Image("ChiliMark").renderingMode(.template).resizable().scaledToFit().foregroundStyle(Ember.cream).frame(height: 24)
                    Text(storyTitle).typo(.section).foregroundStyle(.white)
                    if !places.isEmpty {
                        VStack(alignment: .leading, spacing: 4) { ForEach(places) { Text($0.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white) } }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background { KindLight(kind: .restaurant).clipShape(Corner.shape(Corner.tile)) }
                Text(message).font(.subheadline).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).padding(12)
            }
            .padding(4)
            .background(Ember.plateTop, in: shape)
            .overlay(shape.strokeBorder(Ember.line, lineWidth: 1))
        }
        .padding(.leading, 48).padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sharedPlace")
    }

    // MARK: Sending

    /// Makes the link the first time. Without a connection it's the plain invite, which still makes you friends.
    private func send(_ go: @escaping @MainActor (String, URL) -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            if link == nil, !places.isEmpty, Connectivity.shared.online { link = await Self.makeLink(places) }   // with no signal it took six silent seconds to give up
            busy = false
            guard let url = link ?? session.user?.inviteUrl.flatMap(URL.init(string:)) else { return Store.shared.fail(APIError.busy) }
            go(message, url)
        }
    }

    static func makeLink(_ places: [Place]) async -> URL? {
        if AppConfig.demo { return URL(string: AppConfig.apiBase.absoluteString + "/invite/DEMO") }
        struct P: Encodable { let name: String, experience: String, cuisine: String, area: String, city: String }
        struct B: Encodable { let places: [P] }
        struct R: Decodable { let url: String }
        let b = B(places: places.map { p in
            P(name: String(p.name.prefix(80)), experience: p.experience.rawValue, cuisine: String(p.cuisine.prefix(40)), area: String((p.areaName ?? p.area).prefix(60)), city: String(p.city.prefix(60)))
        })
        let r: R? = try? await API.call("PUT", "/three", body: b, timeout: 6)
        return r.flatMap { URL(string: $0.url) }
    }

    private func openWhatsApp(_ text: String) {
        guard let url = link ?? session.user?.inviteUrl.flatMap(URL.init(string:)), let to = Self.whatsApp(text + "\n" + url.absoluteString) else { return }
        UIApplication.shared.open(to) { ok in
            // Not there after all: the share sheet has everything else.
            if ok { sent() } else { sheet(text, url) }
        }
    }

    private func sheet(_ text: String, _ url: URL) {
        RichShare.present(image: places.isEmpty ? nil : ThreeStory.picture(places, title: storyTitle, code: session.user?.inviteCode ?? ""), url: url, text: text, title: storyTitle) { sent() }
    }

    private var storyTitle: String {
        guard !places.isEmpty else { return String(localized: "Join me on Chili") }
        let me = (session.user?.displayName).map(FirstName.of) ?? ""
        if places.count == 1 { return me.isEmpty ? String(localized: "My favourite place") : String(localized: "\(me)'s favourite place") }
        return me.isEmpty ? String(localized: "My favourite places") : String(localized: "\(me)'s favourite places")
    }

    private func sent() {
        SetupSteps.reached(.shared)
        done(true)
    }
}
#endif
