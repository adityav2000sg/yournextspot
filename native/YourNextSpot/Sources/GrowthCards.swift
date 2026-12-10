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
                        Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.secondary).frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Close")
                }
                Text("Log one restaurant, one café and one bar, and Chili starts to know your taste.")
                    .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(Experience.allCases) { e in
                    let ok = done(e)
                    Button { if !ok { onSearch(e) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: ok ? "checkmark" : e.icon).scaledFont(14, .bold, cap: 1.35)
                                .foregroundStyle(ok ? Theme.onPrimary : e.color)
                                .frame(width: 34, height: 34).background(ok ? Theme.primary : e.color.opacity(0.14), in: Circle())
                            Text(ok ? "\(e.single) logged" : prompt(e)).font(Typo.body).foregroundStyle(ok ? .secondary : Theme.ink)
                            Spacer()
                            if !ok { Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary) }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(ok)
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .transition(.opacity)
        }
    }

    private func prompt(_ e: Experience) -> String {
        switch e { case .restaurant: "The last good meal you had"; case .coffee: "Your go-to café"; case .bar: "The last bar worth a second round" }
    }
}

// MARK: - Bring three friends: two extra share-card colours, for good.

enum InviteReward {
    static let goal = 3
    @MainActor static var unlocked: Bool { UserDefaults.standard.bool(forKey: "reward.colours") || Store.shared.friends.count >= goal }
    @MainActor static func note() { if Store.shared.friends.count >= goal { UserDefaults.standard.set(true, forKey: "reward.colours") } }
}

struct InviteRewardCard: View {
    @EnvironmentObject var store: Store
    @AppStorage("reward.colours") private var got = false
    @AppStorage("reward.cardClosed") private var closed = false
    var body: some View {
        let n = min(store.friends.count, InviteReward.goal)
        if !closed {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(got || n >= InviteReward.goal ? "Colours unlocked" : "Bring \(InviteReward.goal) friends").font(Typo.headline)
                    Spacer()
                    if got || n >= InviteReward.goal {
                        Button { withAnimation(.easeOut(duration: 0.3)) { closed = true } } label: {
                            Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.secondary).frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("Close")
                    }
                }
                Text(got || n >= InviteReward.goal ? "Ember and Saffron are yours on every share card. Thanks for bringing people in."
                     : "When \(InviteReward.goal) friends are on Chili with you, your share cards get two new colours: Ember and Saffron.")
                    .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    ForEach(0..<InviteReward.goal, id: \.self) { i in
                        Capsule().fill(i < n ? Theme.primary : Theme.primary.opacity(0.15)).frame(height: 8)
                    }
                    Circle().fill(CardPaint.ember.fill(for: nil)).frame(width: 18, height: 18)
                    Circle().fill(CardPaint.saffron.fill(for: nil)).frame(width: 18, height: 18)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(n) of \(InviteReward.goal) friends")
                if n < InviteReward.goal {
                    InviteShareLink {
                        Text("Invite a friend").font(Typo.headline).foregroundStyle(Theme.onPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .onChange(of: store.friends.count, initial: true) { _, _ in InviteReward.note() }
            .transition(.opacity)
        }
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
                Text("chili").font(Typo.display(28))
            }
            Text("Rated on Chili").font(.system(size: 15, weight: .semibold)).opacity(0.8)
            Text(place.name).font(Typo.display(34)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.5)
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
            QRCode(text: ShareLinks.appStore?.absoluteString ?? AppConfig.apiBase.absoluteString)
                .frame(width: 150, height: 150)
                .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
