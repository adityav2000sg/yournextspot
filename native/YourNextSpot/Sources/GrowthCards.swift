import SwiftUI

// MARK: - Your first three: a guided start for a new account, one of each kind of spot.

struct FirstThreeCard: View {
    @EnvironmentObject var store: Store
    @AppStorage("firstThree.closed") private var closed = false
    @State private var leaving = false
    var onSearch: (Experience) -> Void

    private func done(_ e: Experience) -> Bool { store.visits.contains { $0.place.experience == e } }

    var body: some View {
        let count = Experience.allCases.filter(done).count
        if !closed, !leaving, store.visits.count < 6, count < 3 {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Your first three").font(Typo.headline)
                    Spacer()
                    Text("\(count) of 3").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                    Button { withAnimation(.easeOut(duration: 0.3)) { leaving = true } completion: { closed = true } } label: {
                        Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink2).frame(width: 36, height: 36).tapTarget()
                    }
                    .accessibilityLabel("Close")
                }
                Text("Log one restaurant, one café and one bar, and Chili starts to know your taste.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                ForEach(Experience.allCases) { e in
                    let ok = done(e)
                    Button { if !ok { onSearch(e) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ok ? "checkmark" : e.icon).scaledFont(14, .bold, cap: 1.35)
                                .foregroundStyle(ok ? Theme.onPrimary : e.textColor)
                                .frame(width: 34, height: 34).background(ok ? Theme.primary : e.color.opacity(0.14), in: Circle())
                            Text(ok ? logged(e) : prompt(e)).font(Typo.body).foregroundStyle(ok ? .secondary : Theme.ink)
                            Spacer()
                            if !ok { Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ink3) }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(ok)
                }
            }
            .padding(16)
            .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .transition(.opacity)
        }
    }

    private func logged(_ e: Experience) -> String {
        switch e { case .restaurant: String(localized: "Restaurant logged"); case .coffee: String(localized: "Café logged"); case .bar: String(localized: "Bar logged") }
    }
    private func prompt(_ e: Experience) -> String {
        switch e { case .restaurant: String(localized: "The last good meal you had"); case .coffee: String(localized: "Your go-to café"); case .bar: String(localized: "The last bar worth a second round") }
    }
}

// MARK: - Bring three friends: two extra share-card colours, for good.

enum InviteReward {
    static let goal = 3

    #if DEBUG
    /// -unlockLocked: the card shows its locked state with one friend, whatever the friends list says.
    static let debugLocked = Launch.has("-unlockLocked")
    #else
    static let debugLocked = false
    #endif

    @MainActor static var unlocked: Bool {
        if debugLocked { return false }
        return UserDefaults.standard.bool(forKey: "reward.colours") || Store.shared.friends.count >= goal || InviteLadder.isFounder || InviteLadder.count >= InviteLadder.colours
    }
    @MainActor static func note() {
        if !debugLocked, Store.shared.friends.count >= goal || InviteLadder.isFounder || InviteLadder.count >= InviteLadder.colours { UserDefaults.standard.set(true, forKey: "reward.colours") }
    }

    /// The friends who count towards the reward, first to join first (one, with -unlockLocked).
    @MainActor static func joined(_ store: Store) -> [Friend] {
        Array(store.friends.prefix(debugLocked ? 1 : goal))
    }

    /// What the colours get tried on: your latest logged spot, or a made-up one before you've logged any.
    @MainActor static func tryOn(_ store: Store) -> ShareCardContent {
        if let v = store.visits.filter({ !$0.isJustMe }).max(by: { $0.visitDate < $1.visitDate }) {
            return ShareCardContent.make(place: v.place, visit: v, store: store)
        }
        let demo = Place(id: "reward-demo", name: String(localized: "Your favourite spot"), experience: .restaurant, cuisine: "", area: String(localized: "Your city"),
                         lat: 0, lng: 0)
        return ShareCardContent(place: demo, rating: .obsessed)
    }

    /// "Priya", "Priya and Arjun", "Priya, Arjun and Mei".
    static func names(_ friends: [Friend]) -> String {
        let n = friends.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        guard n.count > 1 else { return n.first ?? "" }
        return String(localized: "\(n.dropLast().joined(separator: ", ")) and \(n.last!)")
    }
}

/// A real share card, drawn small: the reward itself.
struct MiniShareCard: View {
    let content: ShareCardContent
    let paint: CardPaint
    var height: CGFloat = 110
    static func width(_ height: CGFloat) -> CGFloat { height * 360 / 640 }
    var body: some View {
        let s = height / 640
        ShareCardView(content: content, paint: paint, link: ShareLinks.appStore(.shareCard))
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: Self.width(height), height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - A table card for the venue: "Rated on Chili", with a QR code to get the app.

struct VenueTableCard: View {
    let place: Place
    let rating: Rating?
    private let wine = Color(uiColor: UIColor(hex: 0x6E0F1C))
    private let cream = Color(uiColor: UIColor(hex: 0xFFF5EA))

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                Image("Logo").resizable().scaledToFill().frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text("chili").font(Typo.fixedDisplay(28))
            }
            Text("Rated on Chili").font(.system(size: 15, weight: .semibold)).opacity(0.8)
            Text(place.name).font(Typo.fixedDisplay(34)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.5)
            if let rating {
                HStack(spacing: 8) {
                    RatingMark(rating: rating, size: 20)
                    Text(rating.word).font(.system(size: 17, weight: .bold))
                }
                .foregroundStyle(Color(uiColor: UIColor(hex: 0x1E1A16)))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(cream, in: Capsule())
            }
            Spacer(minLength: 0)
            QRCode(text: ShareLinks.appStore(.venue).absoluteString)
                .frame(width: 150, height: 150)
                .padding(12).background(.white, in: RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            Text("Scan to keep your own list of the best restaurants, cafés and bars.")
                .font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center).opacity(0.85)
        }
        .foregroundStyle(cream)
        .padding(30)
        .frame(width: 360, height: 504)    // A6 proportions, printed at 3x
        .background(wine)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    @MainActor static func image(_ p: Place, rating: Rating?) -> UIImage? {
        let r = ImageRenderer(content: VenueTableCard(place: p, rating: rating))
        r.scale = 4
        return r.uiImage
    }
}
