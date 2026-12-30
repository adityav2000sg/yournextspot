import Foundation
import MapKit

/// Saved spots filed as restaurants whose name says café (bubble tea, gelato, a bakery) move to cafés once,
/// keeping their relative order at the end of the café ranking.
@MainActor
enum KindRepair {
    private static let doneKey = "kind-repair-2", pickedKey = "kind-picked"
    /// You said what a place is: it's never re-filed after that.
    static func picked(_ id: String) {
        let d = UserDefaults.standard
        d.set(Array(Set(d.stringArray(forKey: pickedKey) ?? []).union([id])), forKey: pickedKey)
    }
    /// A fresh install has nothing filed the old way. What comes down from the account may be a kind you chose yourself, so
    /// it's left alone.
    static func nothingToRepair() { UserDefaults.standard.set(true, forKey: doneKey) }
    static func run(_ store: Store) {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        UserDefaults.standard.set(true, forKey: doneKey)
        let picked = Set(UserDefaults.standard.stringArray(forKey: pickedKey) ?? [])
        let order = store.ranked(.restaurant).map(\.id)
        let wrong = store.places.filter { $0.experience == .restaurant && !picked.contains($0.id) }
            .map { ($0, KindHints.experience(name: $0.name, category: nil)) }
            .filter { $0.1 != .restaurant }
            .sorted { (order.firstIndex(of: $0.0.id) ?? .max) < (order.firstIndex(of: $1.0.id) ?? .max) }
        for (p, kind) in wrong { store.setExperience(kind, forPlace: p.id) }
    }
}
