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

    /// Already in Wallet? (Needs the pass type in the app's entitlements to see it; otherwise we just offer it.)
    var inWallet: Bool { pass.map { PKPassLibrary().containsPass($0) } ?? false }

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

    /// On app open: if your numbers or your eating type moved since the card was made, swap in a fresh one (same serial, no prompt).
    func refreshIfNeeded(spots: Int) async {
        guard canAdd, Session.shared.user != nil else { return }
        // Type and spice level both show on the pass, so either changing means a fresh one.
        let a = await ArchetypeStore.shared.load()
        let type = a.map { $0.key + "|" + ($0.level?.key ?? "") } ?? lastType
        guard spots != lastSpots || type != lastType else { return }
        await load()
        guard let pass else { return }
        let lib = PKPassLibrary()
        if lib.containsPass(pass) { _ = lib.replacePass(with: pass) }
        lastSpots = spots
        lastType = type
    }

    func added() {
        lastSpots = Store.shared.spotCount
        if let a = ArchetypeStore.shared.current { lastType = a.key + "|" + (a.level?.key ?? "") }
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
                        ChiliCardPreview(heat: Palate.heat(store), name: session.user?.displayName ?? "", spots: store.spotCount,
                                         cities: store.cities.filter { !$0.id.isEmpty }.count, code: session.user?.inviteCode ?? "")
                        if added || card.inWallet {
                            Label("In your Wallet", systemImage: "checkmark.circle.fill").font(Typo.headline).foregroundStyle(Theme.ink)
                        } else {
                            AddPassToWalletButton([pass]) { ok in
                                if ok { added = true; card.added() }
                            }
                            .addPassToWalletButtonStyle(.blackOutline)
                            .frame(height: 48)
                        }
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                } header: { Text("Your Chili card") } footer: {
                    Text("Friends scan the code to add you, right at the table. It keeps itself up to date when you open Chili.")
                }
            }
        }
        .task(id: session.user?.id) { await card.load() }
    }
}

/// What the Wallet card looks like, drawn in the app.
struct ChiliCardPreview: View {
    var heat: Double = 0.35
    let name: String
    let spots: Int
    let cities: Int
    let code: String
    private let burgundy = Color(red: 142 / 255, green: 15 / 255, blue: 30 / 255)
    private let cream = Color(red: 1, green: 245 / 255, blue: 234 / 255)
    private let blush = Color(red: 246 / 255, green: 213 / 255, blue: 209 / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(height: 18)
                    Text("Chili").font(Typo.display(18))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(cities == 1 ? "City" : "Cities").font(.system(size: 10, weight: .semibold)).foregroundStyle(blush)
                    Text("\(cities)").font(.system(size: 16, weight: .semibold))
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color(red: 0.43, green: 0.04, blue: 0.09), burgundy], startPoint: .leading, endPoint: .trailing)
                RadialGradient(colors: [Color(red: 0.89, green: 0.17, blue: 0.23).opacity(0.7), .clear], center: .init(x: 0.85, y: 0.9), startRadius: 2, endRadius: 140)
                VStack(alignment: .leading, spacing: 0) {
                    Text(spots == 1 ? "Spot rated" : "Spots rated").font(.system(size: 11, weight: .semibold)).foregroundStyle(blush)
                    Text("\(spots)").font(Typo.display(40)).contentTransition(.numericText())
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 92)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Name").font(.system(size: 10, weight: .semibold)).foregroundStyle(blush)
                    Text(name.isEmpty ? "You" : name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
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
        .cardSheen(heat: ArchetypeStore.shared.current?.level.map { Double($0.index) / 4 } ?? heat, corner: 16)
        .shadow(color: burgundy.opacity(0.35), radius: 14, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chili card: \(spots) spots rated in \(cities) cities")
    }
}
