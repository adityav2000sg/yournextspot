import SwiftUI

#if !APPCLIP
// MARK: - Your guides: what's out, what you chose, and keeping the two in step

@MainActor
final class GuideStore: ObservableObject {
    static let shared = GuideStore()

    /// A guide people can open, as it was last sent.
    struct Out: Codable, Identifiable, Equatable {
        var city: String, country: String?, slug: String, url: String
        var live: Bool
        var intro: String?
        var places: [GuidePlace]
        var opens = 0
        var gets: Int?, saves: Int?
        /// Made where Pro isn't on sale: every place and photo stays in it.
        var whole: Bool?
        var id: String { slug }
    }
    private struct Saved: Codable { var owner: String?; var out: [Out] = []; var choices: [String: GuideChoices] = [:]; var known: Set<String> = [] }
    @Published private var saved: Saved { didSet { write() } }
    @Published private(set) var loaded = false

    private static var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("guides.json") }
    private init() { saved = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved() }
    private func write() {
        if let d = try? JSONEncoder().encode(saved) { try? d.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    /// Sign-out: what you chose for a guide is put aside for you, and back when you sign in again.
    func reset(parkFor id: String? = nil) {
        if !saved.choices.isEmpty { Parked.put(Self.file, for: id) }
        saved = Saved(); loaded = false; try? FileManager.default.removeItem(at: Self.file)
    }
    func back(for id: String) {
        guard let d = Parked.take(Self.file, for: id), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        saved.choices.merge(s.choices) { now, _ in now }
    }

    var out: [Out] { saved.out }
    func out(_ city: String) -> Out? { saved.out.first { $0.city.caseInsensitiveCompare(city) == .orderedSame } }
    func choices(_ city: String) -> GuideChoices { saved.choices[city] ?? GuideChoices() }
    func set(_ c: GuideChoices, _ city: String) { saved.choices[city] = c }

    /// By city, for the account (Kept.swift). Written the same way every time, so the same choices are the same text.
    var kept: [String: String] {
        guard !AppConfig.demo else { return [:] }
        return saved.choices.compactMapValues { c in
            guard c != GuideChoices(), let d = try? JSONEncoder().encode(c), var o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
            o["out"] = c.out.sorted()
            return (try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) }
        }
    }
    func take(_ v: String, for city: String) -> Bool {
        guard let c = try? JSONDecoder().decode(GuideChoices.self, from: Data(v.utf8)) else { return false }
        saved.choices[city] = c
        return true
    }

    // MARK: From your visits

    static func visits(_ city: String? = nil) -> [GuideVisit] {
        Store.shared.visits.filter { city == nil || $0.place.cityKey == city }.map { v in
            let p = v.place
            return GuideVisit(key: p.id, name: p.name, kind: p.experience.rawValue, cuisine: p.realCuisine, area: p.areaName ?? p.area, lat: p.lat, lng: p.lng,
                              verdict: v.rating.rawValue, when: v.visitDate, justMe: v.isJustMe, dishes: v.orderItems.map { ($0.name, $0.star) }, vibes: v.vibes.filter { VibeWords.isOccasion($0) || VibeWords.praise.contains($0) },
                              note: v.note, price: p.price.isEmpty ? nil : p.price.count, photoIds: v.photoFiles.compactMap(PhotoSync.shared.id) + testPhoto(v))
        }
    }
    /// The file on this phone behind a backed-up photo.
    static func file(_ id: String) -> String? {
        #if DEBUG
        if id == "test-photo" { return drawn }
        #endif
        return PhotoSync.shared.file(id)
    }
    #if DEBUG
    /// -guidePhotos: a drawn plate stands in for the photo on every visit, private ones too, where the server keeps none.
    private static let drawn = Photos.save(UIGraphicsImageRenderer(size: .init(width: 1200, height: 900)).image { c in
        UIColor(red: 0.45, green: 0.17, blue: 0.12, alpha: 1).setFill(); c.fill(.init(x: 0, y: 0, width: 1200, height: 900))   // design-ok: a test picture
        UIColor(red: 0.96, green: 0.91, blue: 0.84, alpha: 1).setFill(); c.cgContext.fillEllipse(in: .init(x: 300, y: 150, width: 600, height: 600))   // design-ok: a test picture
    })
    private static func testPhoto(_ v: Visit) -> [String] { Launch.has("-guidePhotos") ? ["test-photo"] : [] }
    #else
    private static func testPhoto(_ v: Visit) -> [String] { [] }
    #endif

    func draft(_ city: String) -> [GuidePlace] {
        var rank: [String: Int] = [:]
        for e in Experience.allCases { for (i, p) in Store.shared.ranked(e).enumerated() { rank[Outlet.key(p)] = i } }
        // Each outlet stands on its own here: the reader is going to one of them. Your ranking counts the brand.
        rank = Dictionary(Store.shared.visits.compactMap { v in rank[Outlet.key(v.place)].map { (v.place.id, $0) } }, uniquingKeysWith: { a, _ in a })
        return GuideDraft.places(Self.visits(city), choices(city), rank: rank)
    }
    /// Cities with enough to send, fullest first.
    static func cities() -> [String] {
        let good = Dictionary(grouping: Store.shared.visits.filter { !$0.isJustMe && $0.rating.rawValue >= GuideDraft.lowest && $0.place.cityKey != "Elsewhere" }, by: \.place.cityKey)
        return good.mapValues { Set($0.map(\.place.id)).count }.filter { $0.value >= 3 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    // MARK: The account

    private struct Mine: Decodable {
        struct G: Decodable { let city: String, country: String?, slug: String, live: Bool, intro: String?, url: String, opens: Int, gets: Int?, saves: Int?, whole: Bool?; let places: [GuidePlace] }
        let guides: [G]
    }
    func load() async {
        guard API.token != nil, !AppConfig.demo else { return }
        let who = Store.shared.owner
        guard let r: Mine = try? await API.call("GET", "/my-guides"), Store.shared.owner == who else { return }
        saved.out = r.guides.map { Out(city: $0.city, country: $0.country, slug: $0.slug, url: $0.url, live: $0.live, intro: $0.intro, places: $0.places, opens: $0.opens, gets: $0.gets, saves: $0.saves, whole: $0.whole) }
        for g in r.guides where saved.choices[g.city] == nil {
            // Made on another phone: the choices are read back off the guide itself.
            var c = GuideChoices()
            c.photos = g.places.contains { $0.photoId != nil }; c.intro = g.intro ?? ""; c.sequence = g.places.map(\.key)
            for p in g.places { if let n = p.note { c.lines[p.key] = n }; if let o = p.order { c.orders[p.key] = o } }
            saved.choices[g.city] = c
        }
        loaded = true
        await tidy()
    }

    enum Sent { case ok(URL), needsPro, failed(String) }
    private struct Body: Encodable { let city: String, country: String?, intro: String?, live: Bool, places: [GuidePlace], noShop: Bool? }
    private struct Made: Decodable { let slug: String, live: Bool, url: String, whole: Bool? }

    func send(_ city: String, _ places: [GuidePlace], live: Bool = true) async -> Sent {
        let c = choices(city), country = Store.shared.visits.first { $0.place.cityKey == city }?.place.country
        let intro = c.intro.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let (status, data) = try await API.sendReading("PUT", "/my-guides", body: Body(city: city, country: (country?.count == 2 ? country : nil) ?? out(city)?.country, intro: intro.isEmpty ? nil : String(intro.prefix(240)), live: live, places: places, noShop: Pro.shared.notSold ? true : nil))
            if status == 402 { return .needsPro }
            guard (200..<300).contains(status), let m = try? JSONDecoder().decode(Made.self, from: data), let url = URL(string: m.url) else {
                struct E: Decodable { let error: String }
                return .failed((try? JSONDecoder().decode(E.self, from: data))?.error ?? String(localized: "That didn't work. Try again."))
            }
            var o = out(city) ?? Out(city: city, country: country, slug: m.slug, url: m.url, live: m.live, places: places)
            o.slug = m.slug; o.url = m.url; o.live = m.live; o.places = places; o.whole = m.whole; o.intro = intro.isEmpty ? nil : intro
            saved.out.removeAll { $0.slug == m.slug }; saved.out.insert(o, at: 0)
            learn()
            return .ok(url)
        } catch { return .failed(String(localized: "No connection. Try again when you're back online.")) }
    }
    func stop(_ city: String) async -> Bool {
        guard let o = out(city), !o.places.isEmpty else { return true }
        // Without Pro there's one city: stopping frees it for another. What you chose stays on this phone.
        if !Pro.shared.works {
            guard let s = try? await API.send("DELETE", "/my-guides/\(o.slug)"), s < 300 else { return false }
            saved.out.removeAll { $0.slug == o.slug }
            return true
        }
        if case .ok = await send(city, o.places, live: false) { return true }
        return false
    }

    // MARK: In step

    private func learn() {
        let v = Self.visits()
        let k = saved.known.union(v.map(\.key)).union(v.flatMap(\.photoIds))
        if k != saved.known { saved.known = k }
    }
    private var tidying = false
    /// A visit deleted, turned to Just me, or with its photo taken off leaves the open page too. Offline, the next look does it.
    func tidy() async {
        guard !tidying, API.token != nil, !AppConfig.demo, !saved.out.isEmpty else { return }
        tidying = true; defer { tidying = false }
        for o in saved.out {
            let now = GuideDraft.trimmed(o.places, visits: Self.visits(), choices(o.city), known: saved.known)
            guard now != o.places else { continue }
            if now.isEmpty {
                if let s = try? await API.send("DELETE", "/my-guides/\(o.slug)"), s < 300 { saved.out.removeAll { $0.slug == o.slug } }
            } else { _ = await send(o.city, now, live: o.live) }
        }
        learn()
    }
    private var soon: Task<Void, Never>?
    /// Visits changed: a moment later, once, so an Undo in between costs nothing.
    func visitsChanged() {
        guard !saved.out.isEmpty else { return }
        soon?.cancel()
        soon = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { await tidy() } }
    }
}

// MARK: - Someone else's guide

struct GuideRef: Identifiable, Hashable { let id: String }

enum GuideLink {
    /// The token of yournextspot://guide/<token> or https://…/g/<token>; or "@name/city" for https://…/@name/city, the
    /// link people usually share. Either one opens it.
    static func token(_ url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme != "yournextspot", parts.count == 2, parts[0].hasPrefix("@"), (2...41).contains(parts[0].count), (1...80).contains(parts[1].count),
           parts[0].dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || "_.-".contains($0) }), parts[1].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) {
            return parts[0] + "/" + parts[1]
        }
        let t = url.scheme == "yournextspot" ? (url.host() == "guide" ? parts.first : nil) : (parts.first == "g" ? parts.dropFirst().first : nil)
        guard let t, t.count <= 40, t.count >= 8, t.allSatisfy({ $0.isHexDigit }) else { return nil }
        return t.lowercased()
    }
    static func find(_ text: String) -> URL? {
        guard let r = text.range(of: #"(https?://[^\s/]+/g/[a-f0-9]{8,40}|https?://[^\s/]+/@[\w.-]{1,40}/[\w-]{1,80}|yournextspot://guide/[a-f0-9]{8,40})"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[r]))
    }
    /// Opened or pasted before you were in: kept until you are.
    static func wait(_ url: URL) { if let t = token(url) { UserDefaults.standard.set(t, forKey: "guide.waiting") } }
    static func takeWaiting() -> String? {
        guard let t = UserDefaults.standard.string(forKey: "guide.waiting") else { return nil }
        UserDefaults.standard.removeObject(forKey: "guide.waiting")
        return t
    }
}
#endif
