import SwiftUI
import CoreSpotlight
import StoreKit
import UniformTypeIdentifiers

// MARK: - Spotlight: your spots in iPhone search
// Every place you've been, and everything on your hit list, is findable from iPhone search
// (swipe down on the Home Screen, type "dumplings"). Tapping a result opens its place page in Chili.
// Built from what's already on the phone; nothing leaves it.

@MainActor
enum SpotlightIndex {
    private static let domain = "spots"
    private static var pending: Task<Void, Never>?
    /// What was last indexed, so an unchanged store isn't indexed again.
    private static var lastKey = ""

    /// Debounced: logging, rating and syncing can change the store several times in a second.
    static func refresh(_ store: Store) {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, !AppConfig.demo else { return }
            let items = makeItems(store)
            let key = items.map { $0.uniqueIdentifier + ($0.attributeSet.contentDescription ?? "") }.joined(separator: "|")
            guard key != lastKey else { return }
            lastKey = key
            let index = CSSearchableIndex.default()
            try? await index.deleteSearchableItems(withDomainIdentifiers: [domain])
            if !items.isEmpty { try? await index.indexSearchableItems(items) }
        }
    }

    /// Signing out or switching accounts: the old account's spots leave iPhone search too.
    static func clear() {
        pending?.cancel()
        lastKey = ""
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
    }

    private static func makeItems(_ store: Store) -> [CSSearchableItem] {
        var out: [CSSearchableItem] = []
        var seen = Set<String>()
        for p in store.visits.map(\.place) + store.wantToGo where seen.insert(p.id).inserted {
            let visits = store.visits(at: p)
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = p.name
            var bits: [String] = []
            if let last = visits.first {
                bits.append(last.rating.word)
                bits.append(visits.count == 1 ? "Been once" : "Been \(visits.count) times")
            } else {
                bits.append("On your hit list")
            }
            if let c = p.realCuisine { bits.append(c) }
            bits.append(p.area.isEmpty ? p.city : p.area)
            attrs.contentDescription = bits.filter { !$0.isEmpty }.joined(separator: " · ")
            attrs.keywords = [p.experience.name, p.realCuisine, p.area, p.city, "Chili"].compactMap { $0 }.filter { !$0.isEmpty }
            attrs.latitude = NSNumber(value: p.lat)
            attrs.longitude = NSNumber(value: p.lng)
            attrs.supportsNavigation = true
            out.append(CSSearchableItem(uniqueIdentifier: p.id, domainIdentifier: domain, attributeSet: attrs))
        }
        return out
    }
}

// MARK: - Asking for a rating, once, at a good moment
// Only after a visit you loved (Would go back or Obsessed), once you've logged 5 spots and had the app
// for 3 days, never twice in the same version. Apple also caps it at three times a year.

@MainActor
enum ReviewMoment {
    private static let firstSeenKey = "review.firstSeen"
    private static let askedVersionKey = "review.askedVersion"

    /// Call once at launch: remembers when the app was first opened.
    static func noteLaunch() {
        if UserDefaults.standard.object(forKey: firstSeenKey) == nil {
            UserDefaults.standard.set(Date.now, forKey: firstSeenKey)
        }
    }

    static func logged(_ visit: Visit, spots: Int) {
        guard !AppConfig.demo, visit.rating.rawValue >= Rating.goBack.rawValue, spots >= 5 else { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard UserDefaults.standard.string(forKey: askedVersionKey) != version else { return }
        let first = UserDefaults.standard.object(forKey: firstSeenKey) as? Date ?? .now
        guard Date.now.timeIntervalSince(first) > 3 * 86_400 else { return }
        UserDefaults.standard.set(version, forKey: askedVersionKey)
        // After the logging moment has had its say, not on top of it.
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
            AppStore.requestReview(in: scene)
        }
    }
}
