import SwiftUI
import PassKit

// MARK: - The Chili card in Apple Wallet
// The same card as in the app (MetalCard): the C in your type's light, your spots, your type, your name.
// Shown here as Wallet has it: the light card, also with Pro, whose solid one lives in the app.
// The server signs it (/me/pass). It shows up here only once the server has its Wallet certificate.

@MainActor
final class WalletCard: ObservableObject {
    static let shared = WalletCard()
    /// The card you're wearing.
    @Published private(set) var pass: PKPass?
    /// With First Edition there are two: this is the one you're not wearing. nil for everyone else.
    @Published private(set) var other: PKPass?
    var otherInWallet: Bool { other.map { PKPassLibrary().containsPass($0) } ?? false }
    @Published private(set) var loading = false
    private var lastSpots: Int {
        get { UserDefaults.standard.integer(forKey: "walletCard.spots") }
        set { UserDefaults.standard.set(newValue, forKey: "walletCard.spots") }
    }

    var canAdd: Bool { PKAddPassesViewController.canAddPasses() }
    /// Debug demo builds show the card row without a real pass, so its look can be checked.
    static var demoPreview: Bool {
        #if DEBUG
        AppConfig.demo
        #else
        false
        #endif
    }

    /// Sign-out: the card was the last person's.
    func reset() {
        pass = nil
        other = nil
        UserDefaults.standard.removeObject(forKey: "walletCard.inWallet")
        UserDefaults.standard.removeObject(forKey: "walletCard.spots")
        UserDefaults.standard.removeObject(forKey: "walletCard.type")
        UserDefaults.standard.removeObject(forKey: "walletCard.finish")
    }

    /// Already in Wallet? (Needs the pass type in the app's entitlements to see it; otherwise we just offer it.)
    /// Before the pass has loaded this launch, the last answer stands, so Passport doesn't show the card and then
    /// pull it away.
    var inWallet: Bool {
        guard let pass else { return UserDefaults.standard.bool(forKey: "walletCard.inWallet") }
        let yes = PKPassLibrary().containsPass(pass)
        if yes != UserDefaults.standard.bool(forKey: "walletCard.inWallet") { UserDefaults.standard.set(yes, forKey: "walletCard.inWallet") }
        return yes
    }

    func load() async {
        guard canAdd, Session.shared.user != nil, !loading else { return }
        loading = true
        defer { loading = false }
        guard CardWear.hasFirst else {
            other = nil
            pass = await Self.fetch()
            return
        }
        async let edition = Self.fetch(card: "first")
        async let type = Self.fetch(card: "type")
        let (e, t) = await (edition, type)
        let first = CardWear.worn(CardWear.choice, own: "") == CardWear.first
        pass = first ? e : t
        other = first ? t : e
    }

    private static func fetch(card: String? = nil) async -> PKPass? {
        let query = card.map { [URLQueryItem(name: "card", value: $0)] } ?? []
        guard let data = try? await API.data("/me/pass/2", query: query) else { return nil }
        return try? PKPass(data: data)
    }

    private var lastType: String {
        get { UserDefaults.standard.string(forKey: "walletCard.type") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "walletCard.type") }
    }

    private var lastFinish: String {
        get { UserDefaults.standard.string(forKey: "walletCard.finish") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "walletCard.finish") }
    }

    /// On app open: if your numbers or your eating type moved since the card was made, swap in a fresh one (same serial, no prompt).
    func refreshIfNeeded(spots: Int) async {
        guard canAdd, Session.shared.user != nil else { return }
        // Your eating type shows on the pass, so a new type means a fresh one, as do new numbers.
        let type = await ArchetypeStore.shared.load()?.key ?? lastType
        // So does the finish you picked, once the account has it.
        let finish = Self.look
        guard spots != lastSpots || type != lastType || finish != lastFinish else { return }
        await load()
        guard let pass else { return }
        let lib = PKPassLibrary()
        for p in [pass, other].compactMap({ $0 }) where lib.containsPass(p) { _ = lib.replacePass(with: p) }
        lastSpots = spots
        lastType = type
        lastFinish = finish
    }

    /// What the pass looks like: which drawing of the card, and the finish on it. A card with an older number in
    /// front is swapped the next time Chili opens: 2 was 1.3.6's drawing, 3 is "Usually out" naming a day, not "Sunday dinners".
    private static var look: String {
        let u = Session.shared.user
        return "3:" + (u?.edition == nil ? "" : "first:") + (u?.cardFinish ?? "")
    }

    func added() {
        UserDefaults.standard.set(true, forKey: "walletCard.inWallet")
        objectWillChange.send()
        lastSpots = Store.shared.spotCount
        if let k = ArchetypeStore.shared.current?.key { lastType = k }
        lastFinish = Self.look
    }
}

/// Profile's section: a preview of the card, and Apple's own Add to Apple Wallet button.
struct WalletCardSection: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ObservedObject private var card = WalletCard.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @State private var added = false

    var body: some View {
        Group {
            if let pass = card.pass {
                Section {
                    VStack(spacing: 14) {
                        if let a = types.current {
                            MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount, solid: false).frame(maxWidth: 260).frame(maxWidth: .infinity)
                        }
                        if added || card.inWallet {
                            Label("In your Wallet", systemImage: "checkmark.circle.fill").font(Typo.headline).foregroundStyle(Theme.ink)
                        } else {
                            AddPassToWalletButton([pass]) { ok in
                                if ok { added = true; card.added() }
                            }
                            .addPassToWalletButtonStyle(.black)
                            .frame(height: 48)
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                } header: { Text("Your Chili card") } footer: {
                    Text("Your eating type and spots, in Apple Wallet. It keeps itself up to date when you open Chili.")
                }
            }
        }
        .task(id: session.user?.id) { await card.load() }
    }
}

/// The Chili card, offered outside Profile: on Home once (closable for good), and on Your eating type.
struct WalletPromo: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ObservedObject private var card = WalletCard.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @AppStorage("walletPromo.closed") private var closed = false
    @State private var added = false
    /// On Home: a closable tile that goes once the card's in Wallet. Elsewhere: always there, and says so when it is.
    var onHome = false

    static func showsOnHome(_ card: WalletCard, signedIn: Bool) -> Bool {
        signedIn && card.pass != nil && card.canAdd && !card.inWallet && !UserDefaults.standard.bool(forKey: "walletPromo.closed")
    }

    var body: some View {
        if let pass = card.pass, card.canAdd, !(onHome && (closed || card.inWallet)) {
            VStack(alignment: .leading, spacing: 12) {
                if onHome {
                    HStack {
                        Text("Your Chili card").font(Typo.headline)
                        Spacer()
                        Button { withAnimation(.easeOut(duration: 0.3)) { closed = true } } label: {
                            Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.secondary).frame(width: 36, height: 36).tapTarget()
                        }
                        .accessibilityLabel("Close")
                    }
                    if let a = types.current {
                        MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount, solid: false).frame(maxWidth: 260).frame(maxWidth: .infinity)
                    }
                }
                if added || card.inWallet {
                    Label("In your Wallet", systemImage: "checkmark.circle.fill").font(Typo.secondary.weight(.semibold)).foregroundStyle(.secondary)
                } else {
                    Text(onHome ? "Your taste, in your Wallet. It keeps itself up to date."
                         : "Your card takes your eating type's colour, and keeps itself up to date.")
                        .font(Typo.secondary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    AddPassToWalletButton([pass]) { ok in
                        if ok { withAnimation(.easeOut(duration: 0.3)) { added = true }; card.added() }
                    }
                    .addPassToWalletButtonStyle(.black)
                    .frame(height: 48)
                }
            }
            .padding(onHome ? 16 : 0)
            .background { if onHome { GlassFill(shape: RoundedRectangle(cornerRadius: 24, style: .continuous), dark: true) } }
            .transition(.opacity)
        }
    }
}
