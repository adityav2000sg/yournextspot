import SwiftUI

/// "Bring a friend": your invite link itself, not a picture. Messages and WhatsApp show the invite page's rich preview;
/// tapping it opens Chili when it's installed (universal link) and the App Store when it isn't.
struct InviteShareLink<Label: View>: View {
    @EnvironmentObject var session: Session
    @ViewBuilder var label: () -> Label

    private var first: String { session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        if let s = session.user?.inviteUrl, let url = URL(string: s) {
            // Messages, WhatsApp and the rest get the link itself with the words: opens Chili (and the friend request)
            // if they have it, the App Store if not. Instagram can't take a link ("content currently unavailable"),
            // so it gets the invite card picture instead, with the QR code and your code on it.
            RichShareButton(image: { card(url) }, url: url,
                            text: "Add me on Chili, where I keep my best restaurants, cafés and bars.",
                            title: first.isEmpty ? "Add me on Chili" : "Add \(first) on Chili", label: label)
        } else {
            ShareLink(item: "Add me on Chili, where I keep my best restaurants, cafés and bars. \(ShareLinks.appStore?.absoluteString ?? "")", label: label)
        }
    }

    @MainActor private func card(_ url: URL) -> UIImage? {
        let store = Store.shared
        let best = store.visits.filter { $0.rating == .obsessed }.first.map { ($0.place.name, $0.rating.word) }
        let r = ImageRenderer(content: InviteCard(name: first, spots: store.spotCount, cities: Set(store.visits.map(\.place.cityKey)).count,
                                                  best: best, code: session.user?.inviteCode ?? "", link: url.absoluteString))
        r.scale = 3
        return r.uiImage
    }
}

/// The picture itself: 1080 × 1350 at 3x, dark like the app, chili red accents.
struct InviteCard: View {
    let name: String
    let spots: Int
    let cities: Int
    let best: (String, String)?
    let code: String
    let link: String

    private let ink = Color(uiColor: UIColor(hex: 0xF6EEE6))
    private let red = Color(uiColor: UIColor(hex: 0xE0353D))
    private let bg = Color(uiColor: UIColor(hex: 0x0F0C0B))
    private let card = Color(uiColor: UIColor(hex: 0x1D1716))

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFill().frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text("chili").font(Typo.display(24)).foregroundStyle(ink)
                Spacer()
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6) {
                Text(name.isEmpty ? "Come out with me" : "\(name) wants you on Chili")
                    .font(Typo.display(40)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.6)
                Text("Swap the spots worth going back to.").font(.title3).foregroundStyle(ink.opacity(0.7))
            }
            HStack(spacing: 10) {
                stat("\(spots)", spots == 1 ? "spot" : "spots")
                let shownCities = max(cities, spots > 0 ? 1 : 0)
                stat("\(shownCities)", shownCities == 1 ? "city" : "cities")
            }
            if let best {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Top spot").font(.system(.footnote, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
                    Text(best.0).font(Typo.display(24)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(best.1).font(.system(.subheadline, weight: .semibold)).foregroundStyle(red)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 14) {
                QRCode(text: link).frame(width: 64, height: 64)
                    .padding(6).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scan or tap the link").font(.system(.subheadline, weight: .semibold)).foregroundStyle(ink)
                    // Old random codes are hard to read off a picture; only show the name-and-number kind.
                    if code.count <= 11, code.contains(where: \.isLetter), code.last?.isNumber == true, code.prefix(2).allSatisfy(\.isLetter) {
                        Text("or add me with \(code)").font(.system(.subheadline, weight: .semibold)).foregroundStyle(ink.opacity(0.7))
                    }
                }
                Spacer()
            }
        }
        .padding(28)
        .frame(width: 360, height: 450)
        .background(
            ZStack(alignment: .topTrailing) {
                bg
                Circle().fill(red.opacity(0.35)).frame(width: 320).blur(radius: 90).offset(x: 120, y: -120)
            }
        )
        .environment(\.colorScheme, .dark)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(Typo.display(30)).foregroundStyle(ink)
            Text(l).font(.subheadline).foregroundStyle(ink.opacity(0.65))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
