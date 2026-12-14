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
                                .foregroundStyle(ok ? Theme.onPrimary : e.textColor)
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
            .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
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

    #if DEBUG
    /// -unlockLocked: the card shows its locked state with one friend, whatever the friends list says.
    static let debugLocked = Launch.has("-unlockLocked")
    #else
    static let debugLocked = false
    #endif

    @MainActor static var unlocked: Bool {
        if debugLocked { return false }
        return UserDefaults.standard.bool(forKey: "reward.colours") || Store.shared.friends.count >= goal
    }
    @MainActor static func note() {
        if !debugLocked, Store.shared.friends.count >= goal { UserDefaults.standard.set(true, forKey: "reward.colours") }
    }

    /// The friends who count towards the reward, first to join first (one, with -unlockLocked).
    @MainActor static func joined(_ store: Store) -> [Friend] {
        Array(store.friends.prefix(debugLocked ? 1 : goal))
    }

    /// What the colours get tried on: your latest logged spot, or a made-up one before you've logged any.
    @MainActor static func tryOn(_ store: Store) -> ShareCardContent {
        if let v = store.visits.max(by: { $0.visitDate < $1.visitDate }) {
            return ShareCardContent.make(place: v.place, visit: v, store: store)
        }
        let demo = Place(id: "reward-demo", name: "Your favourite spot", experience: .restaurant, cuisine: "", area: "Your city",
                         lat: 0, lng: 0)
        return ShareCardContent(place: demo, rating: .obsessed)
    }

    /// "Priya", "Priya and Arjun", "Priya, Arjun and Mei".
    static func names(_ friends: [Friend]) -> String {
        let n = friends.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        guard n.count > 1 else { return n.first ?? "" }
        return n.dropLast().joined(separator: ", ") + " and " + n.last!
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
        ShareCardView(content: content, paint: paint, link: ShareLinks.appStore ?? AppConfig.apiBase)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: Self.width(height), height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Bring three friends, and share cards get Ember and Saffron for good. Locked, it's a goal: three avatar slots and the
/// two cards waiting. Unlocked, it's the prize: the two cards, who earned them, and a way to use them now.
struct InviteRewardCard: View {
    @EnvironmentObject var store: Store
    @AppStorage("reward.colours") private var got = false
    @AppStorage("reward.cardClosed") private var closed = false
    /// The one-time reveal has played.
    @AppStorage("reward.revealed") private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var rise = false
    @State private var sheen: CGFloat = 0
    @State private var sheening = false
    @State private var cheer = 0
    @State private var trying: ShareCardContent?

    private static let cardHeight: CGFloat = 110
    private static let overlap: CGFloat = 12
    private let saffron = Ember.c(0xFFC46B)

    init() {
        #if DEBUG
        // -unlockReveal: the one-time reveal plays again (and the card comes back if Later hid it).
        // -unlockLocked: the locked card shows even if Later hid the unlocked one.
        if Launch.once("-unlockReveal") {
            UserDefaults.standard.set(false, forKey: "reward.revealed")
            UserDefaults.standard.set(false, forKey: "reward.cardClosed")
        }
        if InviteReward.debugLocked, Launch.once("-unlockLocked") { UserDefaults.standard.set(false, forKey: "reward.cardClosed") }
        #endif
    }

    private var isUnlocked: Bool {
        !InviteReward.debugLocked && (got || store.friends.count >= InviteReward.goal)
    }
    /// Unlocked, but the cards haven't sprung up yet.
    private var waiting: Bool { isUnlocked && !revealed && !rise }

    var body: some View {
        if !closed {
            Group {
                if isUnlocked { unlockedCard } else { lockedCard }
            }
            .onChange(of: store.friends.count, initial: true) { _, _ in InviteReward.note() }
            .fullScreenCover(item: $trying) { ShareComposer(content: $0, paint: .ember) }
            .transition(.opacity)
        }
    }

    // MARK: Unlocked

    private var unlockedCard: some View {
        let friends = InviteReward.joined(store)
        let stacked = typeSize.isAccessibilitySize
        let top = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        let buttons = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 18) {
            top {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Unlocked").font(.system(.subheadline, weight: .semibold)).foregroundStyle(saffron)
                    Text("Two new colours, yours for good").font(Typo.display(26)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                cards(dimmed: false)
            }
            if !friends.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: -10) {
                        ForEach(friends) { f in
                            Avatar(friend: f, size: 34).overlay(Circle().strokeBorder(Ember.bandA, lineWidth: 2))
                        }
                    }
                    .accessibilityHidden(true)
                    Text("For bringing \(InviteReward.names(friends)) to Chili.")
                        .font(.system(.subheadline, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            buttons {
                EmberButton(title: "Try them on a card", height: 48) { trying = InviteReward.tryOn(store) }
                GlassButton(title: "Later", height: 48, wide: stacked, dark: false) {
                    withAnimation(.easeOut(duration: 0.3)) { closed = true }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ember.band, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .sameInBothModes()
        .sensoryFeedback(.success, trigger: cheer)
        .onScrollVisibilityChange(threshold: 0.6) { if $0 { reveal() } }
    }

    /// Once ever, the first time the unlocked card is on screen: the cards spring up, one sheen crosses them, a success tap.
    /// With Reduce Motion they only fade in.
    private func reveal() {
        guard isUnlocked, !revealed, !rise else { return }
        rise = true
        revealed = true
        cheer += 1
        guard !still else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(520))
            sheen = 0
            sheening = true
            withAnimation(.easeInOut(duration: 0.9)) { sheen = 1 }
            try? await Task.sleep(for: .milliseconds(950))
            sheening = false
        }
    }

    /// The two cards side by side, a little overlapped, never tilted.
    private func cards(dimmed: Bool) -> some View {
        let content = InviteReward.tryOn(store)
        let h = Self.cardHeight
        return pair { i, paint in
            MiniShareCard(content: content, paint: paint, height: h)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                .offset(y: waiting && !still ? 44 : 0)
                .opacity(waiting ? 0 : 1)
                .animation(still ? .easeInOut(duration: 0.45) : .spring(duration: 0.6, bounce: 0.38).delay(Double(i) * 0.09), value: rise)
        }
        .overlay {
            if sheening {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .white.opacity(0.5), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(width: g.size.width * 0.7)
                        .offset(x: -g.size.width * 0.7 + sheen * g.size.width * 1.7)
                }
                .mask { pair { _, _ in RoundedRectangle(cornerRadius: 9, style: .continuous).frame(width: MiniShareCard.width(h), height: h) } }
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
            }
        }
        .saturation(dimmed ? 0.35 : 1)
        .opacity(dimmed ? 0.55 : 1)
        .overlay {
            if dimmed {
                Image(systemName: "lock.fill").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink)
                    .frame(width: 30, height: 30)
                    .background(Ember.char, in: Circle())
                    .overlay(Circle().strokeBorder(Ember.line, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(dimmed ? "Ember and Saffron card colours, locked" : "Ember and Saffron card colours")
    }

    private func pair<V: View>(@ViewBuilder _ make: @escaping (Int, CardPaint) -> V) -> some View {
        HStack(spacing: -Self.overlap) {
            make(0, .ember).zIndex(1)
            make(1, .saffron)
        }
    }

    // MARK: Locked

    private var lockedCard: some View {
        let friends = InviteReward.joined(store)
        let n = min(friends.count, InviteReward.goal)
        let stacked = typeSize.isAccessibilitySize
        let top = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return VStack(alignment: .leading, spacing: 18) {
            top {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Two card colours to unlock").font(Typo.display(22)).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ForEach(0..<InviteReward.goal, id: \.self) { i in
                            if i < friends.count {
                                Avatar(friend: friends[i], size: 36)
                            } else {
                                Circle().strokeBorder(Ember.ink3, lineWidth: 1.5).frame(width: 36, height: 36)
                            }
                        }
                    }
                    .accessibilityHidden(true)
                    Text("\(n) of \(InviteReward.goal) friends").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                cards(dimmed: true)
            }
            InviteShareLink {
                Label("Invite a friend", systemImage: "person.badge.plus")
            }
            .buttonStyle(EmberButtonStyle(height: 48))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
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
