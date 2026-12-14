import Foundation
#if !APPCLIP
import AppIntents
#endif

/// What the app, its widgets and the share extension pass each other, through the app group's folder.
/// Plain Foundation only: every target that shares this file can read it, the App Clip included (where the group
/// isn't there, so everything here quietly does nothing).
enum ChiliGroup {
    static let id = "group.com.adityavaidya.chili"
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }

    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let url = folder?.appendingPathComponent(name), let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let url = folder?.appendingPathComponent(name) else { return }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        if let data = try? e.encode(value) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - The widgets' feed, written by the app

struct WidgetSpot: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    /// "Bar · Bugis", or the reason for Tonight's pick.
    let line: String
    /// restaurant, coffee or bar.
    let kind: String
    /// "Obsessed", "Would go back"… or nil for one you haven't been to.
    let verdict: String?
    let lat: Double
    let lng: Double
    /// A JPEG in the group folder, when the app had a photo.
    let photo: String?

    /// Opens the spot's page in the app.
    var url: URL? {
        URL(string: "yournextspot://place/\(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)")
    }
}

struct WidgetFeed: Codable {
    static let file = "widget-feed.json"
    var tonight: WidgetSpot?
    var tonightKicker: String
    var top: [WidgetSpot]
    var hitList: [WidgetSpot]
    var city: String
    var updated: Date

    static var current: WidgetFeed? { ChiliGroup.read(WidgetFeed.self, file) }
    func save() { ChiliGroup.write(self, Self.file) }

    static let sample = WidgetFeed(
        tonight: WidgetSpot(id: "sample-1", name: "Burnt Ends", line: "Your top pick for a Friday", kind: "restaurant", verdict: "Obsessed", lat: 1.3053, lng: 103.8103, photo: nil),
        tonightKicker: "Tonight's pick",
        top: [
            WidgetSpot(id: "sample-1", name: "Burnt Ends", line: "Restaurant · Dempsey", kind: "restaurant", verdict: "Obsessed", lat: 1.3053, lng: 103.8103, photo: nil),
            WidgetSpot(id: "sample-2", name: "Atlas", line: "Bar · Bugis", kind: "bar", verdict: "Obsessed", lat: 1.3005, lng: 103.8590, photo: nil),
            WidgetSpot(id: "sample-3", name: "Tiong Bahru Bakery", line: "Café · Tiong Bahru", kind: "coffee", verdict: "Would go back", lat: 1.2840, lng: 103.8326, photo: nil),
        ],
        hitList: [WidgetSpot(id: "sample-4", name: "Candlenut", line: "Restaurant · Dempsey", kind: "restaurant", verdict: nil, lat: 1.3047, lng: 103.8094, photo: nil)],
        city: "Singapore", updated: .now)
}

// MARK: - Shared into Chili from another app, waiting for the app to put it on the Hit list

struct SharedSpot: Codable, Hashable {
    let name: String
    let lat: Double
    let lng: Double
    /// Apple Maps' identifier for it, when we found one.
    let mapItemID: String?
    /// Where it came from: "Google Maps", "Instagram"…
    let source: String
    let addedAt: Date
}

enum ShareInbox {
    private static let file = "share-inbox.json"
    static func append(_ s: SharedSpot) {
        var all = ChiliGroup.read([SharedSpot].self, file) ?? []
        all.append(s)
        ChiliGroup.write(all, file)
    }
    /// Everything waiting, and empties the inbox.
    static func drain() -> [SharedSpot] {
        let all = ChiliGroup.read([SharedSpot].self, file) ?? []
        if !all.isEmpty { ChiliGroup.write([SharedSpot](), file) }
        return all
    }
}

// MARK: - The Control Center and Lock Screen control: Log a spot

#if !APPCLIP
/// Opens Chili straight to search, ready to log. Runs in whichever process the system picks, so it leaves a note
/// in the group that the app reads as it comes forward.
struct LogSpotControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a spot"
    static var description = IntentDescription("Open Chili ready to log where you are.")
    static var openAppWhenRun = true
    static var isDiscoverable = false
    func perform() async throws -> some IntentResult {
        ChiliGroup.defaults?.set(Date.now.timeIntervalSince1970, forKey: "open.log")
        return .result()
    }
}
#endif
