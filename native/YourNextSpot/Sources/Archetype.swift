import SwiftUI

// MARK: - Your eating type
// The server reads your visits and names the kind of eater you are ("The Late-Night Regular"), with a line,
// your restaurant / café / bar mix and a few facts. Shown at the top of Passport, and on the front of the Wallet card.

@MainActor
final class ArchetypeStore: ObservableObject {
    static let shared = ArchetypeStore()

    struct Archetype: Decodable, Equatable {
        struct Mix: Decodable, Equatable { let restaurant: Double; let coffee: Double; let bar: Double }
        let key: String
        let title: String
        let line: String
        let mix: Mix?
        let facts: [String]?
        /// Spice level from distinct spots: Mild, Medium, Hot, Extra Hot, Reaper (index 0 … 4). Older servers don't send it.
        struct Level: Decodable, Equatable { let key: String; let name: String; let index: Int; let line: String?; let nextLine: String? }
        let level: Level?
    }

    @Published private(set) var current: Archetype?

    @discardableResult
    func load() async -> Archetype? {
        guard Session.shared.user != nil, !AppConfig.demo else { return nil }
        if let a: Archetype = try? await API.call("GET", "/me/archetype") { current = a }
        return current
    }
}

/// Passport's top card, in the Wallet card's look: dark wine, the type in the display face, the line, and the mix.
struct ArchetypeCard: View {
    @ObservedObject private var types = ArchetypeStore.shared
    @EnvironmentObject var store: Store

    static let wine = Color(red: 0.24, green: 0.04, blue: 0.08)
    static let chili = Color(red: 0.86, green: 0.16, blue: 0.20)
    static let caramel = Color(red: 0.78, green: 0.53, blue: 0.29)
    static let barWine = Color(red: 0.55, green: 0.10, blue: 0.20)
    private let blush = Color(red: 246 / 255, green: 213 / 255, blue: 209 / 255)
    /// The chili spice-level row is hidden while levels are being redesigned (not a chili contest).
    static let showLevel = false

    var body: some View {
        Group {
            if let a = types.current {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(height: 14)
                        Text("Your eating type").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(blush)
                    Text(a.title).font(Typo.display(30)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Text(a.line).font(Typo.secondary).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    if Self.showLevel, let l = a.level {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                HStack(spacing: 2) {
                                    ForEach(0..<5, id: \.self) { i in
                                        Image(systemName: "flame.fill").font(.system(size: 11, weight: .bold)).opacity(i <= l.index ? 1 : 0.3)
                                    }
                                }
                                Text("Spice level: \(l.name)").font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            if let next = l.nextLine, !next.isEmpty { Text(next).font(Typo.caption).foregroundStyle(blush) }
                        }
                    }
                    if let m = a.mix { mixBar(m) }
                    if let facts = a.facts, !facts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(facts.prefix(3), id: \.self) { f in
                                Text(f).font(Typo.caption).foregroundStyle(blush)
                            }
                        }
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        LinearGradient(colors: [Self.wine, Color(red: 0.36, green: 0.05, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        RadialGradient(colors: [Self.chili.opacity(0.45), .clear], center: .init(x: 0.9, y: 0.95), startRadius: 2, endRadius: 220)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                .cardSheen(heat: a.level.map { Double($0.index) / 4 } ?? Palate.heat(store), corner: 30)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy, value: types.current)
        .task(id: store.spotCount) { await types.load() }
    }

    private func mixBar(_ m: Archetype.Mix) -> some View {
        let total = max(0.0001, m.restaurant + m.coffee + m.bar)
        let parts: [(String, Double, Color)] = [("Restaurants", m.restaurant, Self.chili), ("Cafés", m.coffee, Self.caramel), ("Bars", m.bar, Self.barWine)]
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in
                        Capsule().fill(p.2).frame(width: max(4, (g.size.width - 4) * p.1 / total))
                    }
                }
            }
            .frame(height: 6)
            HStack(spacing: 12) {
                ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in
                    HStack(spacing: 4) {
                        Circle().fill(p.2).frame(width: 7, height: 7)
                        Text("\(p.0) \(Int((p.1 / total * 100).rounded()))%").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
        }
    }
}
typealias Archetype = ArchetypeStore.Archetype
