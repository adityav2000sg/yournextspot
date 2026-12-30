import Foundation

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
        for old in all.dropLast(10) { remove(imageOf: old) }
        write(Array(all.suffix(10)))
        return true
    }

    /// Everything waiting, oldest first, and empties the inbox (the images stay until `done`).
    static func drain() -> [SharedThing] {
        let all = read()
        if !all.isEmpty { write([]) }
        // Anything older than a week has gone stale: it was shared and forgotten.
        let fresh = all.filter { $0.at.timeIntervalSinceNow > -7 * 86_400 }
        for old in all where !fresh.contains(old) { remove(imageOf: old) }
        return fresh
    }

    static func imageURL(_ thing: SharedThing) -> URL? { thing.image.flatMap { ChiliGroup.folder?.appendingPathComponent($0) } }

    static func remove(imageOf thing: SharedThing) {
        if let u = imageURL(thing) { try? FileManager.default.removeItem(at: u) }
    }
}
