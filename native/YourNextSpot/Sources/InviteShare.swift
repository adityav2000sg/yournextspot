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
        let countries = Set(store.visits.map(\.place.country).filter { !$0.isEmpty }).count
        let third = countries > 1 ? (countries, "countries")
            : { let n = Set(store.visits.filter { $0.rating == .obsessed }.map(\.place.id)).count; return (n, "Obsessed") }()
        let r = ImageRenderer(content: InviteCard(name: first, spots: store.spotCount, cities: Set(store.visits.map(\.place.cityKey)).count,
                                                  third: third, best: best, code: session.user?.inviteCode ?? ""))
        r.scale = 3
        return r.uiImage
    }
}

/// The picture Instagram gets: a full story, 1080 x 1920 (360 x 640 at 3x), so Stories never crops it. Everything sits
/// between Instagram's top bar (the top 260 px) and its reply bar (the bottom 360 px), which keep only the backdrop.
/// The middle 1080 x 1350 holds it all too, so a feed post shows the whole card. No QR: whoever sees a story is looking
/// at the same screen. The way in is the App Store and your code (and a Link sticker, with the link on the clipboard).
struct InviteCard: View {
    let name: String
    let spots: Int
    let cities: Int
    let third: (Int, String)
    let best: (String, String)?
    let code: String

    private let ink = Color(uiColor: UIColor(hex: 0xF6EEE6))
    private let red = Color(uiColor: UIColor(hex: 0xE0353D))
    private let bg = Color(uiColor: UIColor(hex: 0x0F0C0B))
    private let card = Color(uiColor: UIColor(hex: 0x1D1716))

    /// Instagram's own bars, in points at 3x.
    static let topSafe: CGFloat = 260 / 3
    static let bottomSafe: CGFloat = 360 / 3

    /// Old random codes are hard to read off a picture; only show the name-and-number kind.
    private var readableCode: Bool {
        code.count <= 11 && code.contains(where: \.isLetter) && code.last?.isNumber == true && code.prefix(2).allSatisfy(\.isLetter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFill().frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("chili").font(Typo.display(23)).foregroundStyle(ink)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(name.isEmpty ? "Come out with me" : "\(name) wants you on Chili")
                    .font(Typo.display(31)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Swap the spots worth going back to.")
                    .font(.system(size: 17)).foregroundStyle(ink.opacity(0.72))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                stat(spots, spots == 1 ? "spot" : "spots")
                let shownCities = max(cities, spots > 0 ? 1 : 0)
                stat(shownCities, shownCities == 1 ? "city" : "cities")
                stat(third.0, third.0 == 1 && third.1 == "countries" ? "country" : third.1)
            }
            if let best {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Top spot").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
                    Text(best.0).font(Typo.display(22)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(best.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(red)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 6) {
                Text("Get Chili on the App Store").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink.opacity(0.75))
                if readableCode {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Add me:").font(.system(size: 20, weight: .semibold)).foregroundStyle(ink.opacity(0.8))
                        Text(code).font(Typo.display(32)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
                    }
                } else if !name.isEmpty {
                    Text("Find \(name) on Chili").font(Typo.display(26)).foregroundStyle(ink)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(red.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(red.opacity(0.45), lineWidth: 1))
        }
        .padding(.horizontal, 26)
        .padding(.top, Self.topSafe + 12)
        // A clean band above Instagram's reply bar, where a Link sticker sits.
        .padding(.bottom, Self.bottomSafe + 30)
        .frame(width: 360, height: 640, alignment: .top)
        .background(
            ZStack(alignment: .topTrailing) {
                bg
                Circle().fill(red.opacity(0.32)).frame(width: 340).blur(radius: 100).offset(x: 130, y: -40)
                Circle().fill(red.opacity(0.18)).frame(width: 300).blur(radius: 110).offset(x: -200, y: 520)
            }
        )
        .environment(\.colorScheme, .dark)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    private func stat(_ v: Int, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(v)").font(Typo.display(28)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(.system(size: 14)).foregroundStyle(ink.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
