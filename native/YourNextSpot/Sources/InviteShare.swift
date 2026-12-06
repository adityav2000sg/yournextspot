import SwiftUI

/// "Bring a friend", done properly: a picture card (your face, your numbers, your best spot, a scan code) plus the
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
        return "\(lead). Add me and we can swap the good ones: \(link)"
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
        .task(id: "\(store.spotCount)-\(session.user?.avatarVersion ?? 0)-\(first)") { render() }
    }

    @MainActor private func render() {
        guard !link.isEmpty else { return }
        let best = store.visits.sorted { $0.rating.rawValue > $1.rating.rawValue || ($0.rating == $1.rating && $0.visitDate > $1.visitDate) }.first
        let photo = session.user.flatMap { AvatarStore.shared.image(for: $0.id, version: $0.avatarVersion) }
        let view = InviteCard(name: first, photo: photo, spots: store.spotCount,
                              cities: store.cities.filter { !$0.id.isEmpty }.count,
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
    let photo: UIImage?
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
            Group {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Text(String(name.prefix(1)).uppercased()).font(Typo.display(40)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(red)
                }
            }
            .frame(width: 84, height: 84).clipShape(Circle())
            .overlay(Circle().strokeBorder(red, lineWidth: 3))
            VStack(alignment: .leading, spacing: 6) {
                Text(name.isEmpty ? "Come eat with me" : "\(name) wants you on Chili")
                    .font(Typo.display(40)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.6)
                Text("Swap the spots worth going back to.").font(.system(size: 18)).foregroundStyle(ink.opacity(0.7))
            }
            HStack(spacing: 10) {
                stat("\(spots)", spots == 1 ? "spot" : "spots")
                stat("\(max(cities, spots > 0 ? 1 : 0))", cities == 1 ? "city" : "cities")
            }
            if let best {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Top spot").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
                    Text(best.0).font(Typo.display(24)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(best.1).font(.system(size: 15, weight: .semibold)).foregroundStyle(red)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            Spacer(minLength: 0)
            HStack(alignment: .center, spacing: 14) {
                QRCode(text: link).frame(width: 64, height: 64)
                    .padding(6).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scan or tap the link").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
                    if !code.isEmpty { Text("Friend code \(code)").font(.system(size: 14).monospaced()).foregroundStyle(ink.opacity(0.65)) }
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
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(Typo.display(30)).foregroundStyle(ink)
            Text(l).font(.system(size: 14)).foregroundStyle(ink.opacity(0.65))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
