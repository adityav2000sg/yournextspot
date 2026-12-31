import SwiftUI

#if !APPCLIP
// MARK: - 7. Share your favourite places, once there's an account to share them from

/// The places you named in setup, sent to friends on your own invite link (server lib/three.ts). Whoever opens it sees
/// them, and is your friend once they've joined. The server switches this step off by itself (AccountUser.shareThree).
struct ShareThreeStep: View {
    let places: [Place]
    /// Shared or skipped: setup is over.
    var done: () -> Void
    @EnvironmentObject var session: Session
    @State private var busy = false
    @State private var shared = false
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

    /// The city, if they're all in one.
    static func city(_ places: [Place]) -> String? {
        let c = Set(places.map(\.city))
        return c.count == 1 ? c.first.flatMap { $0.isEmpty ? nil : locCity($0) } : nil
    }
    private var message: String {
        let city = Self.city(places)
        if places.count == 1 {
            return city.map { String(localized: "This is my favourite place in \($0). What's yours?") } ?? String(localized: "This is my favourite place. What's yours?")
        }
        return city.map { String(localized: "These are my favourite places in \($0). What are yours?") } ?? String(localized: "These are my favourite places. What are yours?")
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(places.count == 1 ? String(localized: "Share your favourite place") : String(localized: "Share your \(places.count) favourite places"))
                        .typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(places.count == 1 ? "Send it to 5 friends and ask for theirs." : "Send them to 5 friends and ask for theirs.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -8)
                    VStack(spacing: 8) { ForEach(places) { ThreeRow(place: $0) } }
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 8) {
                if hasWhatsApp {
                    PrimaryButton(title: String(localized: "Share on WhatsApp")) { send { text, _ in openWhatsApp(text) } }
                        .accessibilityIdentifier("shareWhatsApp")
                    SecondaryButton(title: String(localized: "Share another way")) { send(sheet) }
                        .accessibilityIdentifier("shareOther")
                } else {
                    PrimaryButton(title: String(localized: "Share")) { send(sheet) }
                        .accessibilityIdentifier("shareOther")
                }
                TextLink(title: shared ? String(localized: "Done") : String(localized: "Skip")) { done() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("shareDone")
            }
            .disabled(busy)
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
    }

    // MARK: Sending

    /// Makes the link the first time. Without a connection it's the plain invite, which still makes you friends.
    private func send(_ go: @escaping @MainActor (String, URL) -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            if link == nil, Connectivity.shared.online { link = await Self.makeLink(places) }   // with no signal it took six silent seconds to give up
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
        RichShare.present(image: ThreeStory.picture(places, title: storyTitle, code: session.user?.inviteCode ?? ""), url: url, text: text, title: storyTitle) { sent() }
    }

    private var storyTitle: String {
        let city = Self.city(places)
        if places.count == 1 { return city.map { String(localized: "My favourite place in \($0)") } ?? String(localized: "My favourite place") }
        return city.map { String(localized: "My favourite places in \($0)") } ?? String(localized: "My favourite places")
    }

    private func sent() {
        withAnimation(Weight.fade) { shared = true }
        SetupSteps.reached(.shared)
    }
}

/// One of them: its kind's colour, its name, and what and where it is.
private struct ThreeRow: View {
    let place: Place
    private var line: String {
        let area = place.areaName ?? place.area
        return [loc(place.experience.single), area.isEmpty ? locCity(place.city) : area].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    var body: some View {
        HStack(spacing: 16) {
            ExperienceIcon(experience: place.experience, color: .white).frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 4) {
                FullName(place.name).foregroundStyle(.white)
                Text(line).font(Typo.secondary).foregroundStyle(place.experience.lightText).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background { GeometryReader { g in KindLight(kind: place.experience, words: CGRect(x: 0, y: 16, width: g.size.width * 0.8, height: max(0, g.size.height - 32))) }.clipShape(Corner.shape(Corner.card)) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sharedPlace")
    }
}
#endif
