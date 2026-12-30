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
        var title: String
        var line: String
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
        /// The server names the type in English: here in the app's language.
        var spoken: Self { var a = self; a.title = loc(title); a.line = loc(line); a.creds = creds?.map(\.spoken); return a }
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

        /// The server writes creds in English: here in the app's language. The fact is put together again from its parts;
        /// in English it stays as the server wrote it.
        var spoken: Cred {
            guard Bundle.main.preferredLocalizations.first?.hasPrefix("en") == false else { return self }
            let said: String = if key == "globe" {
                String(localized: "Best-of lists ticked in \(count) cities.")
            } else if count == 1, let at = fact.range(of: ": ") {
                // "One bar off the best-of lists: Bar Benfiddich, Tokyo."
                String(localized: "From the lists: \(String(fact[at.upperBound...].dropLast())).")
            } else if let top = lists.first, count > 1 {
                top.been >= count ? String(localized: "Spots: \(count), all from \(top.title).")
                    : String(localized: "Spots: \(count), \(top.been) of them from \(top.title).")
            } else { fact }
            return Cred(key: key, level: level, title: loc(title), fact: said, quip: loc(quip), count: count, lists: lists)
        }

        /// The usable ones: a title to show, each family once.
        static func clean(_ creds: [Cred]?) -> [Cred] {
            var seen = Set<String>()
            return (creds ?? []).filter { !$0.title.isEmpty && seen.insert($0.key.isEmpty ? $0.title : $0.key).inserted }
        }
        static func also(_ creds: [Cred]?, max: Int) -> String? {
            let titles = clean(creds).prefix(max).map(\.title)
            return titles.isEmpty ? nil : String(localized: "Also: \(titles.joined(separator: ", ").unbroken).")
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
            // Too few spots for a type yet.
            if Launch.early { return nil }
            // Debug demo builds: a sample type, so the card and type screens can be checked without a server.
            if current == nil {
                // Its facts are worked out from the demo's own visits, as the server does for a real person.
                let s = Store.shared, m = Facts.mix(s.visits).map { Double($0.visits) }, all = max(1, m.reduce(0, +))
                // -typeKey street -typeName "The Street Food Purist" -typeLine "…" shows another type; -typePlain leaves "Also:" out.
                let key = Launch.value("-typeKey") ?? "explorer"
                current = Archetype(key: key, title: Launch.value("-typeName") ?? "The Explorer",
                                    line: Launch.value("-typeLine") ?? "Rarely the same place twice, always somewhere new.",
                                    mix: .init(restaurant: m[0] / all, coffee: m[1] / all, bar: m[2] / all),
                                    facts: ["\(s.spotCount) spots in \(s.stamps.count) areas", "\(s.newSpots(in: Facts.thisYear).count) of them new this year", "\(s.cityCount) cities and counting"],
                                    peak: Facts.peak(s.visits)?.label, goTo: s.goTo?.name,
                                    card: .init(name: "Volt", background: "#070A03", foreground: "#F6F4E2", label: "#C6E678",
                                                hero: AppConfig.apiBase.absoluteString + "/brand/cards/\(key)-hero@3x.jpg",
                                                heroLight: AppConfig.apiBase.absoluteString + "/brand/cards/\(key)-herolight@3x.jpg"),
                                    creds: Launch.has("-typePlain") ? [] : Cred.demo).spoken
            }
            return current
        }
        #endif
        guard Session.shared.user != nil, !AppConfig.demo else { return nil }
        let who = Store.shared.owner
        if let a: Archetype = try? await API.call("GET", "/me/archetype"), Store.shared.owner == who { current = a.spoken }
        return current
    }
}

typealias Archetype = ArchetypeStore.Archetype
typealias Cred = ArchetypeStore.Cred
