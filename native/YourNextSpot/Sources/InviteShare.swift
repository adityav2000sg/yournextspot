import SwiftUI

/// "Bring a friend", done properly: a picture card (your numbers, your best spot, a scan code; never your photo) plus the
/// link, so it lands in WhatsApp or iMessage as something worth opening rather than a bare URL.
struct InviteShareLink<Label: View>: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ViewBuilder var label: () -> Label
    @State private var card: UIImage?

    private var first: String { session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "" }
    private var link: String { session.user?.inviteUrl ?? "" }
    private var message: String {
        let n = store.spotCount
        let lead = n >= 3 ? "I've logged \(n) spots on Chili" : "I'm logging every spot I eat and drink at on Chili"
        let code = session.user?.inviteCode.map { " (or add me with \($0))" } ?? ""
        return "\(lead). Add me and we can swap the good ones: \(link)\(code)"
    }

    var body: some View {
        Group {
            if let card {
                ShareLink(item: Image(uiImage: card), subject: Text("Join me on Chili"), message: Text(message),
                          preview: SharePreview("Join me on Chili", image: Image(uiImage: card)), label: label)
            } else {
                ShareLink(item: message, label: label)
            }
        }
        .task(id: "\(store.spotCount)-\(first)") { render() }
    }

    @MainActor private func render() {
        guard !link.isEmpty else { return }
        let best = store.visits.sorted { $0.rating.rawValue > $1.rating.rawValue || ($0.rating == $1.rating && $0.visitDate > $1.visitDate) }.first
        let view = InviteCard(name: first, spots: store.spotCount,
                              cities: store.cities.filter { !$0.id.isEmpty && store.spots(in: $0) > 0 }.count,
                              best: best.map { ($0.place.name, $0.rating.word) },
                              code: session.user?.inviteCode ?? "", link: link)
        let r = ImageRenderer(content: view)
        r.scale = 3
        card = r.uiImage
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
                Text(name.isEmpty ? "Come eat with me" : "\(name) wants you on Chili")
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
