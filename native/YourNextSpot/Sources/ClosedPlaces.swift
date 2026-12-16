import SwiftUI

// MARK: - Closed for good (Q8). Anyone can say a place has shut for good; once two people have, it's closed for
// everyone. Closed places are dimmed in lists, skipped in picks (Explore, Surprise, the hit-list picks), and your own
// flag counts for you straight away.

@MainActor
final class ClosedPlaces: ObservableObject {
    static let shared = ClosedPlaces()

    /// Places two or more people say have closed (from the server, checked at most once a day each).
    @Published private(set) var closed: Set<String> = []
    /// Places you've said have closed.
    @Published private(set) var mine: Set<String> = []

    private struct Entry: Codable { var closed: Bool; var mine: Bool; var at: Date }
    private var cache: [String: Entry] = [:]
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("closed-places.json")
    private static let day: TimeInterval = 86_400
    private var checking = false

    init() {
        if let d = try? Data(contentsOf: Self.file), let c = try? JSONDecoder().decode([String: Entry].self, from: d) { cache = c }
        closed = Set(cache.filter { $0.value.closed }.keys)
        mine = Set(cache.filter { $0.value.mine }.keys)
        #if DEBUG
        // -closedDemo (with -demo): the first place on your hit list has closed for good, for screenshots.
        if AppConfig.demo, Launch.has("-closedDemo") { demoSeed = true }
        #endif
    }
    private var demoSeed = false

    func isClosed(_ p: Place) -> Bool { closed.contains(p.id) || mine.contains(p.id) }
    func isClosed(id: String) -> Bool { closed.contains(id) || mine.contains(id) }
    func saidClosed(_ p: Place) -> Bool { mine.contains(p.id) }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(cache) { try? d.write(to: Self.file, options: .atomic) }
    }

    func reset() {
        cache = [:]; closed = []; mine = []
        try? FileManager.default.removeItem(at: Self.file)
    }

    /// Every place you have on the phone (visits, hit list, lists), checked in batches; each at most once a day.
    func refresh(_ store: Store) async {
        if demoSeed, let p = store.wantToGo.first { closed.insert(p.id) }
        guard !AppConfig.demo, API.token != nil, !checking else { return }
        checking = true
        defer { checking = false }
        var keys = Set<String>()
        for v in store.visits { keys.insert(v.place.id) }
        for p in store.wantToGo { keys.insert(p.id) }
        for l in store.lists { for p in l.places { keys.insert(p.id) } }
        let now = Date.now
        let due = keys.filter { k in cache[k].map { now.timeIntervalSince($0.at) > Self.day } ?? true }.sorted()
        guard !due.isEmpty else { return }
        struct Body: Encodable { let keys: [String] }
        struct R: Decodable { let closed: [String]; let mine: [String]? }
        var start = 0
        while start < due.count {
            let batch = Array(due[start..<min(start + 200, due.count)])
            start += 200
            // A failed batch stays due and is tried again next time; nothing is marked closed on a guess.
            guard let r: R = try? await API.call("POST", "/places/closed/check", body: Body(keys: batch)) else { continue }
            let c = Set(r.closed), m = Set(r.mine ?? [])
            for k in batch { cache[k] = Entry(closed: c.contains(k), mine: m.contains(k), at: now) }
        }
        closed = Set(cache.filter { $0.value.closed }.keys)
        mine = Set(cache.filter { $0.value.mine }.keys)
        save()
    }

    /// "Closed for good?" from a place's menu. Counts for you at once, with Undo.
    func flag(_ p: Place) async {
        set(p.id, mine: true)
        Store.shared.offerUndo(String(localized: "Marked \(p.name) as closed for good")) { [weak self] in
            Task { await self?.unflag(p, quiet: true) }
        }
        guard !AppConfig.demo else { return }
        struct Body: Encodable { let key: String; let name: String; let applePlaceId: String?; let lat: Double?; let lng: Double? }
        struct R: Decodable { let closed: Bool }
        let ok = await Store.shared.saving(String(localized: "Couldn't save that.")) {
            let r: R = try await API.call("POST", "/places/closed", body: Body(key: p.id, name: p.name, applePlaceId: p.id, lat: p.lat, lng: p.lng))
            if r.closed { self.setClosed(p.id) }
        }
        if !ok { set(p.id, mine: false) }
    }

    /// It's still open after all: takes your flag back.
    func unflag(_ p: Place, quiet: Bool = false) async {
        set(p.id, mine: false)
        if !quiet { Store.shared.banner = String(localized: "Thanks. \(p.name) is back on.") }
        guard !AppConfig.demo else { return }
        let key = p.id
        let ok = await Store.shared.saving(String(localized: "Couldn't save that.")) {
            let _: API.Empty = try await API.call("DELETE", "/places/closed", query: ["key": key])
        }
        if ok {
            // Others may still say so: look again next time instead of guessing.
            cache[key]?.at = .distantPast
            save()
        } else {
            set(p.id, mine: true)
        }
    }

    private func set(_ key: String, mine on: Bool) {
        var e = cache[key] ?? Entry(closed: false, mine: false, at: .distantPast)
        e.mine = on
        cache[key] = e
        if on { mine.insert(key) } else { mine.remove(key) }
        save()
    }

    private func setClosed(_ key: String) {
        var e = cache[key] ?? Entry(closed: true, mine: true, at: .now)
        e.closed = true
        cache[key] = e
        closed.insert(key)
        save()
    }
}

/// "Closed for good", on a dimmed row.
struct ClosedForGoodLabel: View {
    var body: some View {
        Label("Closed for good", systemImage: "xmark.circle")
            .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink3)
            .accessibilityLabel("Closed for good")
    }
}
