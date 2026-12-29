import SwiftUI
import PassKit

// MARK: - The Chili card in Apple Wallet
// Burgundy, your spots and cities, your go-to spot, and a QR friends scan to add you. Never your photo.
// The server signs it (/me/pass). It shows up here only once the server has its Wallet certificate.

@MainActor
final class WalletCard: ObservableObject {
    static let shared = WalletCard()
    @Published private(set) var pass: PKPass?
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
        guard let data = try? await API.data("/me/pass") else { pass = nil; return }
        pass = try? PKPass(data: data)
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
        let finish = Session.shared.user?.cardFinish ?? ""
        guard spots != lastSpots || type != lastType || finish != lastFinish else { return }
        await load()
        guard let pass else { return }
        let lib = PKPassLibrary()
        if lib.containsPass(pass) { _ = lib.replacePass(with: pass) }
        lastSpots = spots
        lastType = type
        lastFinish = finish
    }

    func added() {
        UserDefaults.standard.set(true, forKey: "walletCard.inWallet")
        objectWillChange.send()
        lastSpots = Store.shared.spotCount
        if let k = ArchetypeStore.shared.current?.key { lastType = k }
        lastFinish = Session.shared.user?.cardFinish ?? ""
    }
}

/// Profile's section: a preview of the card, and Apple's own Add to Apple Wallet button.
struct WalletCardSection: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ObservedObject private var card = WalletCard.shared
    @State private var added = false

    var body: some View {
        Group {
            if let pass = card.pass {
                Section {
                    VStack(spacing: 14) {
                        ChiliCardPreview(name: session.user?.displayName ?? "", spots: store.spotCount,
                                         cities: Set(store.visits.map(\.place.cityKey)).subtracting(["Elsewhere"]).count, code: session.user?.inviteCode ?? "",
                                         number: session.memberNumberText)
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

/// What the Wallet card looks like, drawn in the app.
struct ChiliCardPreview: View {
    let name: String
    let spots: Int
    let cities: Int
    let code: String
    /// "No. 0142", your founding number, under the name of the card.
    var number: String? = nil
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var pro = Pro.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    /// The finish you picked with Pro, else your eating type's (the house burgundy until we know it). Scoville is on
    /// the Passport card only, never the pass.
    private var f: CardFinish {
        guard let a = types.current else { return CardFinish.of(nil) }
        return CardWear.finish(finishKey == "scoville" ? a.key : CardWear.worn(finishKey, own: a.key), own: a.key, card: a.card)
    }
    private var burgundy: Color { f.base }
    private var cream: Color { f.ink }
    private var blush: Color { f.sub }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(height: 18)
                        Text("Chili").font(Typo.fixedDisplay(18))
                    }
                    if let number {
                        Text(number).font(.system(size: 10, weight: .semibold).monospacedDigit()).tracking(0.4).foregroundStyle(blush)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(cities == 1 ? "City" : "Cities").font(.system(size: 10, weight: .semibold)).foregroundStyle(blush)
                    Text("\(cities)").font(.system(size: 16, weight: .semibold))
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

            ZStack(alignment: .leading) {
                LinearGradient(colors: [f.top, f.base], startPoint: .leading, endPoint: .trailing)
                RadialGradient(colors: [f.glow.opacity(0.6), .clear], center: .init(x: 0.85, y: 0.9), startRadius: 2, endRadius: 140)
                VStack(alignment: .leading, spacing: 0) {
                    Text(spots == 1 ? "Spot rated" : "Spots rated").font(.system(size: 11, weight: .semibold)).foregroundStyle(blush)
                    Text("\(spots)").font(Typo.fixedDisplay(40)).contentTransition(.numericText())
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 92)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Name").font(.system(size: 10, weight: .semibold)).foregroundStyle(blush)
                    Text(name.isEmpty ? String(localized: "You") : name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
                Spacer()
                if !code.isEmpty {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Friend code").font(.system(size: 10, weight: .semibold)).foregroundStyle(blush)
                        Text(code).font(.system(size: 15, weight: .semibold))
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .foregroundStyle(cream)
        .background(burgundy, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .cardSheen(corner: 16)
        .shadow(color: burgundy.opacity(0.35), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([String(localized: "Chili card: \(spots) spots rated"), String(localized: "\(cities) cities")].joined(separator: ", "))
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }
}

/// The Chili card, offered outside Profile: on Home once (closable for good), and on Your eating type.
struct WalletPromo: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var store: Store
    @ObservedObject private var card = WalletCard.shared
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
                    ChiliCardPreview(name: session.user?.displayName ?? "", spots: store.spotCount,
                                     cities: Set(store.visits.map(\.place.cityKey)).subtracting(["Elsewhere"]).count, code: session.user?.inviteCode ?? "",
                                         number: session.memberNumberText)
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
