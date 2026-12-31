import Foundation
import Security

/// The app group the app and its share extension both see. Plain Foundation only: every target that compiles
/// Shared can read this, and where the group isn't there (the App Clip, the widgets) it all quietly does nothing.
enum ChiliGroup {
    static let id = "group.com.adityavaidya.chili"
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
}

/// Something shared into Chili from another app: a TikTok, Instagram or any link, some text, or a screenshot.
/// The share extension drops it here; the app picks it up the next time it comes forward and finds the place.
struct SharedThing: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var url: String?
    var text: String?
    /// A JPEG in the group folder (a screenshot), by file name.
    var image: String?
    /// A friend whose face was tapped in the iPhone's share row, by id.
    var to: String? = nil
    var at = Date()
    /// Settled on the card itself, inside the other app: what to do, which place, and whose card it was. The app
    /// carries it out without asking again.
    var choice: Choice? = nil
    var place: SharedPlace? = nil
    var owner: String? = nil
    /// "From Instagram", in English, as the app keeps it.
    var source: String? = nil
    /// The message's id, the same on the card and in the app, so it can never arrive twice. `went`: the server has it.
    var message: String? = nil
    var went: Bool? = nil
    /// A Reel sent to @chili.app as a message: its id there, and the city its title names (ReelInbox).
    var reel: String? = nil
    var city: String? = nil

    enum Choice: String, Codable { case want, been, sent }
}

/// A place as the card knows it: what the server and the app need to make the same one.
struct SharedPlace: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    /// restaurant, coffee or bar.
    var kind: String
    var area: String
    var city: String
    var country: String
    var lat: Double, lng: Double
}

/// What the app leaves for the card: who you can send to and what you've already logged. No message, no visit, no address.
struct ShareCardFeed: Codable, Equatable {
    struct Person: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var first: String
        /// Which of the five discs (Monogram), and a small photo when they have one.
        var disc: Int
        var face: Data?
    }
    var owner: String
    var friends: [Person] = []
    /// Places you've been to: sending one of those doesn't say you want to go.
    var been: [String] = []
    var wants: [String] = []
    /// Where to look first for a name: the city Home shows.
    var lat: Double?, lng: Double?
    /// Which country's App Store this phone uses: chats aren't open in every one, and the server asks.
    var store: String? = nil
    /// Tests only: made-up places, and nothing is sent.
    var demo: Bool? = nil
    /// Tests only: a server on this Mac. A build people get never reads it.
    var local: String? = nil

    private static var url: URL? { ChiliGroup.folder?.appendingPathComponent("share-card.json") }
    static func read() -> ShareCardFeed? {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
    func save() {
        guard let url = Self.url, let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func wipe() { if let url { try? FileManager.default.removeItem(at: url) } }
}

/// The sign-in, where the share card can read it: a copy in the keychain under the app group, so the card can send a
/// place itself. Never in a file. Gone the moment you sign out.
enum ShareAccess {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.yournextspot.app.share-card",
                                              kSecAttrAccount as String: "token", kSecAttrAccessGroup as String: ChiliGroup.id]
    static func set(_ token: String?) {
        guard token != get() else { return }
        SecItemDelete(base as CFDictionary)
        guard let d = token?.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

enum ShareInbox {
    private static let file = "share-inbox.json"
    private static var inbox: URL? { ChiliGroup.folder?.appendingPathComponent(file) }

    static func read() -> [SharedThing] {
        guard let url = inbox, let data = try? Data(contentsOf: url) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode([SharedThing].self, from: data)) ?? []
    }

    private static func write(_ all: [SharedThing]) {
        guard let url = inbox else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        if let data = try? e.encode(all) { try? data.write(to: url, options: .atomic) }
    }

    /// From the extension. Keeps the last ten, so a forgotten pile never grows.
    @discardableResult
    static func append(url: String?, text: String?, imageData: Data?, to: String? = nil) -> Bool {
        guard let folder = ChiliGroup.folder else { return false }
        var thing = SharedThing(url: url, text: text)
        thing.to = to
        if let imageData {
            let name = "shared-\(thing.id).jpg"
            guard (try? imageData.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return false }
            thing.image = name
        }
        guard thing.url != nil || !(thing.text ?? "").isEmpty || thing.image != nil else { return false }
        var all = read()
        all.append(thing)
        // Only what hasn't been settled can be forgotten: a choice made on the card always reaches the app.
        let open = all.filter { $0.choice == nil }, old = Set(open.dropLast(10).map(\.id))
        for t in open where old.contains(t.id) { remove(imageOf: t) }
        write(all.filter { !old.contains($0.id) })
        return true
    }

    /// A choice made on the card. The same id again replaces it (sent, then "the server has it").
    @discardableResult
    static func put(_ thing: SharedThing) -> Bool {
        guard ChiliGroup.folder != nil else { return false }
        write(read().filter { $0.id != thing.id } + [thing])
        return read().contains { $0.id == thing.id }
    }
    /// The server has it. Nothing to do if the app has been and picked it up meanwhile.
    static func went(_ id: String) {
        guard var t = read().first(where: { $0.id == id }) else { return }
        t.went = true
        put(t)
    }
    static func take(_ id: String) { write(read().filter { $0.id != id }) }

    /// Everything waiting, oldest first, and empties the inbox (the images stay until `done`).
    static func drain() -> [SharedThing] {
        let all = read()
        if !all.isEmpty { write([]) }
        // Anything older than a week has gone stale: it was shared and forgotten.
        let fresh = all.filter { $0.choice != nil || $0.at.timeIntervalSinceNow > -7 * 86_400 }
        for old in all where !fresh.contains(old) { remove(imageOf: old) }
        return fresh
    }

    static func imageURL(_ thing: SharedThing) -> URL? { thing.image.flatMap { ChiliGroup.folder?.appendingPathComponent($0) } }

    static func remove(imageOf thing: SharedThing) {
        if let u = imageURL(thing) { try? FileManager.default.removeItem(at: u) }
    }
}
