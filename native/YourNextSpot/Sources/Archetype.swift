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
        /// "Friday dinners", and the place you go back to most.
        var peak: String? = nil
        var goTo: String? = nil
        /// The order you repeat most ("flat white"), when there is one.
        var usual: String? = nil
        /// The card's colours, the same as on the Wallet pass (hex), and the art for the top of Passport (dark, light).
        struct Card: Decodable, Equatable {
            let name: String?; let background: String?; let foreground: String?; let label: String?
            var hero: String? = nil
            var heroLight: String? = nil
        }
        let card: Card?
        /// Creds: what the best-of lists say about you ("Certified bar snob"), strongest first. Part of the type's
        /// description, never a section of their own. Older servers don't send them.
        var creds: [Cred]? = nil

        /// Up to two titles, for one quiet line under the type: "Also: Certified bar snob, Star collector."
        var alsoLine: String? { Cred.also(creds, max: 2) }
    }

    /// One cred. Every field is optional on the wire; a bad one decodes to an empty title and is dropped.
    struct Cred: Decodable, Equatable, Hashable, Identifiable {
        struct ListRef: Decodable, Equatable, Hashable { let id: String; let title: String; let been: Int }
        let key: String
        let level: Int
        let title: String
        let fact: String
        let quip: String
        let count: Int
        let lists: [ListRef]
        var id: String { key }

        init(key: String, level: Int, title: String, fact: String, quip: String, count: Int, lists: [ListRef] = []) {
            self.key = key; self.level = level; self.title = title; self.fact = fact; self.quip = quip; self.count = count; self.lists = lists
        }
        private enum K: String, CodingKey { case key, level, title, fact, quip, count, lists }
        private struct LossyRef: Decodable {
            let value: ListRef?
            private enum K: String, CodingKey { case id, title, been }
            init(from decoder: Decoder) throws {
                guard let c = try? decoder.container(keyedBy: K.self), let id = try? c.decode(String.self, forKey: .id), !id.isEmpty
                else { value = nil; return }
                value = ListRef(id: id, title: (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "",
                                been: (try? c.decodeIfPresent(Int.self, forKey: .been)) ?? 0)
            }
        }
        init(from decoder: Decoder) throws {
            let c = try? decoder.container(keyedBy: K.self)
            key = (try? c?.decodeIfPresent(String.self, forKey: .key)) ?? ""
            level = (try? c?.decodeIfPresent(Int.self, forKey: .level)) ?? 1
            title = (try? c?.decodeIfPresent(String.self, forKey: .title)) ?? ""
            fact = (try? c?.decodeIfPresent(String.self, forKey: .fact)) ?? ""
            quip = (try? c?.decodeIfPresent(String.self, forKey: .quip)) ?? ""
            count = (try? c?.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            lists = ((try? c?.decodeIfPresent([LossyRef].self, forKey: .lists)) ?? []).compactMap(\.value)
        }

        /// The usable ones: a title to show, each family once.
        static func clean(_ creds: [Cred]?) -> [Cred] {
            var seen = Set<String>()
            return (creds ?? []).filter { !$0.title.isEmpty && seen.insert($0.key.isEmpty ? $0.title : $0.key).inserted }
        }
        static func also(_ creds: [Cred]?, max: Int) -> String? {
            let titles = clean(creds).prefix(max).map(\.title)
            return titles.isEmpty ? nil : String(localized: "Also: \(titles.joined(separator: ", ")).")
        }

        /// Demo creds, matching the demo lists in GuideProgress (Singapore's demo, or the worldwide one).
        static var demo: [Cred] { DemoSpots.singapore ? singaporeDemo : worldDemo }
        private static let worldDemo: [Cred] = [
            Cred(key: "coffee", level: 1, title: "Bean-curious", fact: "2 cafés off the best-of lists, all from Coffee worth the trip 2026.",
                 quip: "Instant is dead to you now.", count: 2,
                 lists: [.init(id: "world-coffee-2026", title: "Coffee worth the trip 2026", been: 2)]),
            Cred(key: "bars", level: 1, title: "Bar-curious", fact: "One bar off the best-of lists: Bar Benfiddich, Tokyo.",
                 quip: "The rest of the list has been warned.", count: 1,
                 lists: [.init(id: "asia-bars-2026", title: "Asia's 50 Best Bars 2026", been: 1)]),
        ]
        private static let singaporeDemo: [Cred] = [
            Cred(key: "bars", level: 3, title: "Certified bar snob", fact: "10 bars off the best-of lists, all from Asia's 50 Best Bars 2026.",
                 quip: "Bartenders greet you by your usual.", count: 10,
                 lists: [.init(id: "asia-bars-2026", title: "Asia's 50 Best Bars 2026", been: 10)]),
            Cred(key: "tables", level: 2, title: "Amuse-bouche regular", fact: "3 restaurants off the best-of lists, all from Asia's 50 Best Restaurants 2026.",
                 quip: "Small plates, big opinions.", count: 3,
                 lists: [.init(id: "asia-restaurants-2026", title: "Asia's 50 Best Restaurants 2026", been: 3)]),
            Cred(key: "coffee", level: 2, title: "Flat white pilgrim", fact: "3 cafés off the best-of lists, all from Singapore's best coffee 2026.",
                 quip: "You've said \"stone fruit\" about a drink. Out loud.", count: 3,
                 lists: [.init(id: "sg-coffee-2026", title: "Singapore's best coffee 2026", been: 3)]),
        ]
    }

    @Published private(set) var current: Archetype?
    /// Sign-out: the next account has its own type.
    func reset() { current = nil }

    @discardableResult
    func load() async -> Archetype? {
        #if DEBUG
        if AppConfig.demo {
            // Debug demo builds: a sample type, so the card and type screens can be checked without a server.
            if current == nil {
                current = Archetype(key: "explorer", title: "The Explorer", line: "Rarely the same place twice, always somewhere new.",
                                    mix: .init(restaurant: 0.6, coffee: 0.25, bar: 0.15),
                                    facts: ["12 spots in 10 areas", "7 of them new this year", "3 cities and counting"],
                                    peak: "Friday dinners", goTo: DemoSpots.place("cicheti").name,
                                    card: .init(name: "Volt", background: "#070A03", foreground: "#F6F4E2", label: "#C6E678",
                                                hero: AppConfig.apiBase.absoluteString + "/brand/cards/explorer-hero@3x.jpg",
                                                heroLight: AppConfig.apiBase.absoluteString + "/brand/cards/explorer-herolight@3x.jpg"),
                                    creds: Cred.demo)
            }
            return current
        }
        #endif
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

    var body: some View {
        Group {
            if let a = types.current {
                ZoomLink(value: Route.eatingType) { ArchetypeFace(a: a) }
                    .buttonStyle(.pressable)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: types.current)
        .task(id: store.spotCount) { await types.load() }
    }
}

/// The card itself: flat, never tilted, with a faint sheen.
struct ArchetypeFace: View {
    let a: Archetype
    var allFacts = false
    var body: some View {
        let f = CardFinish.of(a.key, card: a.card)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit().frame(height: 14)
                Text("Your eating type").font(.system(.caption, weight: .semibold))
                Spacer()
                if !allFacts { Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35) }
            }
            .foregroundStyle(f.sub)
            Text(a.title).font(Typo.display(30)).foregroundStyle(f.ink).fixedSize(horizontal: false, vertical: true)
            Text(a.line).font(Typo.secondary).foregroundStyle(f.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            if let m = a.mix { mixBar(m, ink: f.ink) }
            if !allFacts, let facts = a.facts, !facts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(facts.prefix(3), id: \.self) { fact in
                        Text(fact).font(Typo.caption).foregroundStyle(f.sub)
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { f.background() }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .cardSheen(corner: 30)
    }

    private func mixBar(_ m: Archetype.Mix, ink: Color) -> some View {
        let total = max(0.0001, m.restaurant + m.coffee + m.bar)
        let parts: [(String, Double, Color)] = [(String(localized: "Restaurants"), m.restaurant, ink), (String(localized: "Cafés"), m.coffee, ink.opacity(0.6)), (String(localized: "Bars"), m.bar, ink.opacity(0.3))]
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
                        Text("\(p.0) \(Int((p.1 / total * 100).rounded()))%").font(.system(.caption2, weight: .semibold)).foregroundStyle(ink.opacity(0.8))
                    }
                }
            }
        }
    }
}
typealias Archetype = ArchetypeStore.Archetype
typealias Cred = ArchetypeStore.Cred
