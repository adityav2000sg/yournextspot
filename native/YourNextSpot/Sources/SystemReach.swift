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
            try? await index.deleteSearchableItems(withDomainIdentifiers: [domain, listDomain])
            if !items.isEmpty { try? await index.indexSearchableItems(items) }
            // "Show my best Japanese": Siri learns the cuisines you've actually logged.
            ChiliShortcuts.updateAppShortcutParameters()
        }
    }

    /// Lists are found by name too; their ID is "list:<id>", which a tap turns into yournextspot://mylist/<id>.
    private static let listDomain = "lists"
    static let listPrefix = "list:"


    /// Signing out or switching accounts: the old account's spots leave iPhone search too.
    static func clear() {
        pending?.cancel()
        lastKey = ""
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain, listDomain]) { _ in }
    }

    private static func makeItems(_ store: Store) -> [CSSearchableItem] {
        var out: [CSSearchableItem] = []
        var seen = Set<String>()
        // Each place's visits, newest first, in one pass (store.visits is already newest first): thousands of visits
        // shouldn't mean thousands of scans.
        var byPlace: [String: [Visit]] = [:]
        for v in store.visits { byPlace[v.place.id, default: []].append(v) }
        for p in store.visits.map(\.place) + store.wantToGo where seen.insert(p.id).inserted {
            let visits = byPlace[p.id] ?? []
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = p.name
            var bits: [String] = []
            if let last = visits.first {
                // The verdict and the day: "Obsessed · Sat 14 Mar · Been 3 times".
                bits.append(last.rating.word)
                bits.append(last.date)
                if visits.count > 1 { bits.append(String(localized: "Been \(visits.count) times")) }
                attrs.contentModificationDate = last.visitDate
            } else {
                bits.append(String(localized: "On your hit list"))
            }
            if let c = p.realCuisine { bits.append(loc(c)) }
            bits.append(p.area.isEmpty ? p.city : p.area)
            attrs.contentDescription = bits.filter { !$0.isEmpty }.joined(separator: " · ")
            attrs.keywords = [p.experience.name, p.realCuisine, p.area, p.city, "Chili"].compactMap { $0 }.filter { !$0.isEmpty }
            attrs.latitude = NSNumber(value: p.lat)
            attrs.longitude = NSNumber(value: p.lng)
            attrs.supportsNavigation = true
            out.append(CSSearchableItem(uniqueIdentifier: p.id, domainIdentifier: domain, attributeSet: attrs))
        }
        for l in store.lists where !l.places.isEmpty {
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = l.name
            let names = l.places.prefix(3).map(\.name).joined(separator: ", ")
            attrs.contentDescription = String(localized: "\(l.places.count) spots") + " · " + names
            attrs.keywords = ["list", "Chili"] + l.places.prefix(20).map(\.name)
            out.append(CSSearchableItem(uniqueIdentifier: listPrefix + l.id, domainIdentifier: listDomain, attributeSet: attrs))
        }
        return out
    }
}

